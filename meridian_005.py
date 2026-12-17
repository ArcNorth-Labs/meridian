"""Meridian 005. Daily close decisions, simulated next-open fills. No order routing."""
from contextlib import closing
from datetime import date, datetime, timedelta, timezone
from pathlib import Path
from statistics import stdev, mean
from zoneinfo import ZoneInfo
import json
import math
import sqlite3
import sys

ROOT = Path(__file__).resolve().parent / "data"
SCHEMA = """
CREATE TABLE IF NOT EXISTS runs (
 id INTEGER PRIMARY KEY, created TEXT NOT NULL, mode TEXT NOT NULL, active INTEGER NOT NULL,
 config TEXT NOT NULL, state TEXT NOT NULL, first_date TEXT NOT NULL, source TEXT NOT NULL
);
CREATE TABLE IF NOT EXISTS ledger (
 run_id INTEGER NOT NULL REFERENCES runs(id), day TEXT NOT NULL,
 open REAL, close REAL, signal TEXT, cash REAL, units REAL, equity REAL, benchmark REAL,
 drawdown REAL, action TEXT, price REAL, quantity REAL, cost REAL, pnl REAL,
 fast REAL, slow REAL, recorded TEXT NOT NULL,
 PRIMARY KEY(run_id,day)
) WITHOUT ROWID;
CREATE TABLE IF NOT EXISTS comparisons (
 run_id INTEGER PRIMARY KEY REFERENCES runs(id), results TEXT NOT NULL
);
CREATE TABLE IF NOT EXISTS signal_outbox (
 run_id INTEGER NOT NULL, day TEXT NOT NULL, title TEXT NOT NULL, body TEXT NOT NULL,
 sent TEXT, PRIMARY KEY(run_id,day),
 FOREIGN KEY(run_id,day) REFERENCES ledger(run_id,day)
);
"""
NAMES = {"hold": "买入持有", "monthly": "按月定投", "ma": "单均线", "cross": "双均线"}


def encode(obj):
    return json.dumps(obj, allow_nan=False, ensure_ascii=False, separators=(",", ":"))


def connect(folder):
    db = sqlite3.connect(folder / "strategies.sqlite3", timeout=15)
    db.row_factory = sqlite3.Row
    db.execute("PRAGMA foreign_keys=ON")
    db.executescript(SCHEMA)
    return db


def validate(config):
    if config["strategy"] not in NAMES:
        raise ValueError("未知策略")
    for key, low, high in [("capital", 1, 1e12), ("fee", 0, 10), ("slip", 0, 10),
                           ("monthly", 0.01, 100), ("fast", 1, 2000), ("slow", 2, 2000)]:
        value = config[key]
        if type(value) not in (float, int) or not low <= value <= high:
            raise ValueError("资金、成本或策略参数超出范围")
    if any(type(config[k]) is not int for k in ("fast", "slow")):
        raise ValueError("均线周期必须是整数")
    if config["strategy"] == "cross" and config["fast"] >= config["slow"]:
        raise ValueError("短均线周期必须小于长均线周期")


def window(c):
    return c["slow"] if c["strategy"] in ("ma", "cross") else 1


def initial(c, history):
    return dict(cash=c["capital"], units=0, base=0, basis=0, peak=c["capital"],
                closes=history[-(window(c)-1):] if window(c) > 1 else [],
                last="", month="", target=False)


def step(c, s, bar):
    """Use only yesterday's state at the open, then observe today's close."""
    day, opening, close = bar
    if day <= s["last"] or not all(math.isfinite(x) and x > 0 for x in (opening, close)):
        raise ValueError("行情日期或价格异常")
    fee, slip = c["fee"]/100, c["slip"]/100
    action = "—"
    price = quantity = cost = pnl = None
    monthly = c["strategy"] == "monthly"
    if s["last"]:
        if not s["base"]:
            s["base"] = c["capital"] / (opening * (1+slip) * (1+fee))
        buy = s["target"] and not s["units"]
        if monthly:
            buy = s["cash"] > 0 and s["month"] != day[:7]
        if buy:
            budget = min(s["cash"], c["capital"]*c["monthly"]/100) if monthly else s["cash"]
            action, price = "买入", opening*(1+slip)
            quantity = budget / (price*(1+fee))
            s["basis"] += budget
            s["units"] += quantity
            s["cash"] -= budget
            if s["cash"] < c["capital"]*1e-12:
                s["cash"] = 0
            s["month"] = day[:7]
        elif s["units"] and not s["target"] and not monthly:
            action, price, quantity = "卖出", opening*(1-slip), s["units"]
            proceeds = price*quantity*(1-fee)
            pnl = proceeds-s["basis"]
            s["cash"] += proceeds
            s["units"] = s["basis"] = 0
        if quantity is not None:
            cost = quantity*(abs(price-opening)+price*fee)

    s["last"] = day
    history = s["closes"]
    history.append(close)
    del history[:-window(c)]
    fast = slow = None
    if c["strategy"] in ("ma", "cross"):
        if len(history) < window(c):
            raise ValueError("均线预热不足，请推迟起始日期或缩短周期")
        slow = math.fsum(history)/len(history)
        fast = close if c["strategy"] == "ma" else math.fsum(history[-c["fast"]:])/c["fast"]
        s["target"] = fast > slow
    else:
        s["target"] = True
    if monthly:
        signal = ("资金已投完" if not s["cash"] else
                  ("次日开盘首投" if not s["month"] else "等待下月首个开盘"))
    elif s["target"]:
        signal = "继续持有" if s["units"] else "次日开盘买入"
    else:
        signal = "次日开盘卖出" if s["units"] else "保持空仓"
    equity = s["cash"] + s["units"]*close
    s["peak"] = max(s["peak"], equity)
    return dict(day=day, open=opening, close=close, signal=signal, cash=s["cash"],
                units=s["units"], equity=equity, benchmark=s["base"]*close or c["capital"],
                drawdown=equity/s["peak"]-1, action=action, price=price, quantity=quantity,
                cost=cost, pnl=pnl, fast=fast, slow=slow)


def metrics(rows, capital):
    if not rows:
        return {}
    returns = [b["equity"]/a["equity"]-1 for a,b in zip(rows,rows[1:])]
    pnl = [r["pnl"] for r in rows if r["pnl"] is not None]
    gains, losses = [x for x in pnl if x>0], [-x for x in pnl if x<0]
    total = rows[-1]["equity"]/capital-1
    benchmark = rows[-1]["benchmark"]/capital-1
    days = (date.fromisoformat(rows[-1]["day"])-date.fromisoformat(rows[0]["day"])).days
    dd = min(r["drawdown"] for r in rows)
    longest = current = 0
    for r in rows:
        current = current+1 if r["drawdown"] < 0 else 0
        longest = max(current,longest)
    result = dict(total=total, benchmark=benchmark, excess=total-benchmark, worst=dd,
                  costs=sum(r["cost"] or 0 for r in rows), trades=sum(r["action"]!="—" for r in rows),
                  closed=len(pnl), underwater=longest)
    if days >= 365:
        result["annual"] = (1+total)**(365.2425/days)-1
        if dd < 0:
            result["calmar"] = result["annual"]/-dd
    if len(returns) >= 2:
        sigma = stdev(returns)
        downside = math.sqrt(mean(min(x,0)**2 for x in returns))
        result["volatility"] = sigma*math.sqrt(252)
        if sigma:
            result["sharpe"] = mean(returns)/sigma*math.sqrt(252)
        if downside:
            result["sortino"] = mean(returns)/downside*math.sqrt(252)
    if pnl:
        result["win"] = len(gains)/len(pnl)
    if gains and losses:
        result["payoff"] = mean(gains)/mean(losses)
    return result


def prices(folder, code):
    with closing(sqlite3.connect((folder/"meridian.sqlite3").resolve().as_uri()+"?mode=ro",
                                 uri=True, timeout=10)) as db:
        data = db.execute("SELECT time,open,close,source,timezone FROM daily WHERE code=? ORDER BY time",
                          (code,)).fetchall()
    if not data:
        raise ValueError("所选指数没有日线数据")
    return data[-1][3], data[-1][4], [r[:3] for r in data]


def queue_signal(db, rid, c, row, recurring):
    kind = c["strategy"]
    name = {"ma": f"MA{c['slow']}", "cross": f"MA{c['fast']}/{c['slow']}"}.get(kind, NAMES[kind])
    action = {"次日开盘买入": "买入", "次日开盘卖出": "卖出", "次日开盘首投": "首投"}.get(row["signal"])
    if action:
        title = f"模拟{action}信号"
        detail = f"收盘 {row['close']:,.2f}，下一交易日开盘模拟{action}"
    elif recurring and kind == "monthly" and row["action"] == "买入":
        title = "模拟定投成交"
        detail = f"本月已模拟买入，成交点位 {row['price']:,.2f}"
    else:
        return
    db.execute("INSERT INTO signal_outbox(run_id,day,title,body) VALUES (?,?,?,?)",
               (rid, row["day"], f"{title} · {c['code']} · {name}",
                f"账户 #{rid} · {row['day']}\n{detail}"))


def append(db, rid, c, state, bars, now, *, paper=False):
    for bar in bars:
        recurring = bool(state["month"])
        r = step(c, state, bar)
        db.execute("""INSERT INTO ledger VALUES
        (:rid,:day,:open,:close,:signal,:cash,:units,:equity,:benchmark,:drawdown,
         :action,:price,:quantity,:cost,:pnl,:fast,:slow,:recorded)""",
                   dict(r,rid=rid,recorded=now.isoformat(timespec="seconds")))
        if paper:
            queue_signal(db, rid, c, r, recurring)
    db.execute("UPDATE runs SET state=? WHERE id=?", (encode(state),rid))


def create(folder, config, mode, now):
    c = dict(config)
    validate(c)
    src, zone, data = prices(folder, c["code"])
    if mode == "paper":
        local = now.astimezone(ZoneInfo(zone))
        # A new account must never trade a price that was known at creation.
        cutoff = 16 if zone == "Asia/Shanghai" else 17
        start = local.date() + timedelta(days=int(local.hour >= cutoff))
        start = max(start,date.fromisoformat(data[-1][0])+timedelta(days=1))
        c["start"], c["end"] = start.isoformat(), ""
        bars = []
    elif mode == "backtest":
        if date.fromisoformat(c["start"]) >= date.fromisoformat(c["end"]):
            raise ValueError("结束日期必须晚于起始日期")
        bars = [b for b in data if c["start"] <= b[0] <= c["end"]]
        if len(bars) < 2:
            raise ValueError("区间内至少需要两个交易日")
    else:
        raise ValueError("未知运行模式")
    prior = [r[2] for r in data if r[0] < c["start"]]
    if len(prior) < window(c)-1:
        raise ValueError("预热日线不足，请推迟起始日期或缩短均线周期")
    state = initial(c,prior)
    if mode == "backtest":
        state["warmup"] = prior[-199:]
    state["anchor"] = data[-1][0] if mode == "paper" else ""
    with closing(connect(folder)) as db, db:
        rid = db.execute("""INSERT INTO runs(created,mode,active,config,state,first_date,source)
                            VALUES (?,?,?,?,?,?,?)""",
                         (now.isoformat(timespec="seconds"),mode,mode=="paper",encode(c),
                          encode(state),c["start"],src)).lastrowid
        append(db,rid,c,state,bars,now)
    return rid


def advance(folder=ROOT, now=None):
    """Append new observations only. Never backfill a decision into an existing ledger."""
    now = now or datetime.now(timezone.utc)
    if not (folder/"strategies.sqlite3").exists():
        return 0
    errors, count = [], 0
    with closing(connect(folder)) as db:
        ids = [r[0] for r in db.execute("SELECT id FROM runs WHERE active=1 AND mode='paper'")]
        for rid in ids:
            try:
                with db:
                    db.execute("BEGIN IMMEDIATE")
                    run = db.execute("SELECT * FROM runs WHERE id=? AND active=1",(rid,)).fetchone()
                    if run is None:
                        continue
                    c, state = json.loads(run["config"]), json.loads(run["state"])
                    source, zone, data = prices(folder,c["code"])
                    if source != run["source"]:
                        raise ValueError("主数据源变更，暂停追加")
                    local = now.astimezone(ZoneInfo(zone))
                    cutoff = 16 if zone == "Asia/Shanghai" else 17
                    through = (local.date()-timedelta(days=int(local.hour < cutoff))).isoformat()
                    if not state["last"]:
                        extra = [r[2] for r in data if state["anchor"] < r[0] < c["start"]]
                        state["closes"].extend(extra)
                    bars = [b for b in data if b[0] > state["last"] and c["start"] <= b[0] <= through]
                    if bars:
                        append(db,rid,c,state,bars,now,paper=True)
                count += len(bars)
            except (ValueError,sqlite3.Error) as exc:
                errors.append(f"#{rid} {exc}")
    if errors:
        raise ValueError("，".join(errors))
    return count


def comparison(folder, run, rows):
    """Replay fixed alternatives against the exact same in-sample prices."""
    with closing(connect(folder)) as db, db:
        rid = run["id"]
        saved = db.execute("SELECT results FROM comparisons WHERE run_id=?", (rid,)).fetchone()
        if saved:
            return json.loads(saved[0])
        config = run["config"]
        state = json.loads(db.execute("SELECT state FROM runs WHERE id=?", (rid,)).fetchone()[0])
        prior = state.get("warmup")
        if prior is None:
            # Backtests saved before comparison support did not retain the warm-up tape.
            prior = [r[2] for r in prices(folder, config["code"])[2] if r[0] < rows[0]["day"]][-199:]
        bars = [(r["day"], r["open"], r["close"]) for r in rows]
        results = []
        for n in [0, 20, 60, 120, 200]:
            if n > len(prior)+1:
                continue
            c = dict(config, strategy="ma" if n else "hold", slow=n or 2)
            account = initial(c,prior)
            trial = [step(c,account,b) for b in bars]
            results.append(dict(period=n, stats=metrics(trial,c["capital"])))
        db.execute("INSERT OR IGNORE INTO comparisons VALUES (?,?)", (rid,encode(results)))
        return results


def request(req, folder=ROOT):
    action = req["action"]
    selected = req.get("id")
    if action in ("backtest","paper"):
        selected = create(folder,req["config"],action,datetime.now(timezone.utc))
    elif action == "archive":
        with closing(connect(folder)) as db, db:
            db.execute("UPDATE runs SET active=0 WHERE id=? AND mode='paper'",(selected,))
    elif action != "load":
        raise ValueError("未知操作")
    with closing(connect(folder)) as db:
        db.execute("BEGIN")
        runs = [dict(id=r["id"],created=r["created"],mode=r["mode"],active=bool(r["active"]),
                     source=r["source"],config=json.loads(r["config"]))
                for r in db.execute("SELECT * FROM runs ORDER BY id DESC")]
        selected = next((r for r in runs if r["id"]==selected),runs[0] if runs else None)
        rows = [] if not selected else [dict(r) for r in db.execute(
            "SELECT * FROM ledger WHERE run_id=? ORDER BY day",(selected["id"],))]
    alternatives = comparison(folder,selected,rows) if selected and selected["mode"]=="backtest" else []
    return dict(runs=runs, selected=selected, rows=rows, alternatives=alternatives,
                stats=metrics(rows,selected["config"]["capital"]) if rows else {})


if __name__ == "__main__":
    try:
        print(encode(request(json.load(sys.stdin))))
    except Exception as exc:
        print(encode(dict(error=str(exc))))
        sys.exit(1)
