"""Meridian 003 | 将本地行情同步到 SQLite，保留不同来源、周期与时间戳。"""
import csv
import math
import sqlite3
from contextlib import closing
from datetime import date, datetime, timezone
from pathlib import Path

DATABASE = "meridian.sqlite3"
SCHEMA = """
CREATE TABLE IF NOT EXISTS series (
    id INTEGER PRIMARY KEY,
    code TEXT NOT NULL,
    name TEXT NOT NULL,
    source TEXT NOT NULL,
    ticker TEXT NOT NULL,
    interval TEXT NOT NULL,
    timezone TEXT NOT NULL,
    UNIQUE (code,source,interval)
);
CREATE TABLE IF NOT EXISTS bars (
    series_id INTEGER NOT NULL REFERENCES series(id),
    time TEXT NOT NULL,
    open REAL NOT NULL CHECK(open > 0),
    high REAL NOT NULL,
    low REAL NOT NULL CHECK(low > 0),
    close REAL NOT NULL CHECK(close > 0),
    adj_close REAL,
    volume INTEGER CHECK(volume >= 0),
    CHECK(high >= max(open,close) AND low <= min(open,close)),
    PRIMARY KEY(series_id,time)
) WITHOUT ROWID;
CREATE TABLE IF NOT EXISTS sync_log (
    id INTEGER PRIMARY KEY,
    synced_utc TEXT NOT NULL,
    series_id INTEGER NOT NULL REFERENCES series(id),
    status TEXT NOT NULL,
    rows_read INTEGER NOT NULL,
    rows_changed INTEGER NOT NULL,
    error TEXT
);
CREATE VIEW IF NOT EXISTS history AS
    SELECT s.code,s.name,s.source,s.ticker,s.interval,s.timezone,
           b.time,b.open,b.high,b.low,b.close,b.adj_close,b.volume
    FROM series s JOIN bars b ON b.series_id=s.id;
CREATE VIEW IF NOT EXISTS daily AS
    SELECT * FROM history WHERE interval='1d'
    AND source=CASE WHEN code='CSI300' THEN 'akshare_sina' ELSE 'yahoo' END;
"""
UPSERT = """
INSERT INTO bars (series_id,time,open,high,low,close,adj_close,volume)
VALUES (?,?,?,?,?,?,?,?)
ON CONFLICT(series_id,time) DO UPDATE SET
    open=excluded.open,high=excluded.high,low=excluded.low,close=excluded.close,
    adj_close=excluded.adj_close,volume=excluded.volume
WHERE (open,high,low,close,adj_close,volume) IS NOT
      (excluded.open,excluded.high,excluded.low,excluded.close,excluded.adj_close,excluded.volume)
"""


def read_rows(path, series_id, interval):
    previous = ""
    with path.open(encoding="utf-8-sig", newline="") as file:
        for row in csv.DictReader(file):
            if interval == "1d":
                stamp = date.fromisoformat(row["Date"]).isoformat()
            else:
                stamp = datetime.fromisoformat(row["Datetime"]).isoformat(" ")
            if stamp <= previous:
                raise ValueError(f"{path.name} 日期重复或乱序 {stamp}")
            previous = stamp
            prices = tuple(float(row[key]) for key in ("Open", "High", "Low", "Close"))
            adj = float(row["Adj Close"]) if row.get("Adj Close") else None
            if not all(map(math.isfinite, prices)) or (adj is not None and not math.isfinite(adj)):
                raise ValueError(f"{path.name} 价格异常 {stamp}")
            volume = int(row["Volume"]) if row["Volume"] else None
            yield series_id, stamp, *prices, adj, volume
    if not previous:
        raise ValueError(f"{path.name} 没有行情")


def sync(folder, specs, report=None):
    """单次提交全部有效文件。采集失败的序列保持上次入库数据。"""
    statuses = {r["file"]: r for r in (report or [])}
    now = datetime.now(timezone.utc).isoformat(timespec="seconds")
    changed = 0
    with closing(sqlite3.connect(folder / DATABASE, timeout=10)) as db:
        db.execute("PRAGMA foreign_keys=ON")
        db.executescript(SCHEMA)
        with db:
            db.execute("BEGIN IMMEDIATE")
            for spec in specs:
                info = statuses.get(str(spec.path), {})
                status = info.get("status", "local")
                sid, = db.execute("""
                    INSERT INTO series(code,name,source,ticker,interval,timezone)
                    VALUES (?,?,?,?,?,?) ON CONFLICT(code,source,interval)
                    DO UPDATE SET name=excluded.name,ticker=excluded.ticker,timezone=excluded.timezone
                    RETURNING id""", (spec.key, spec.name, spec.source, spec.ticker,
                                      spec.interval, spec.zone)).fetchone()
                count = updates = 0
                if status != "error":
                    batch = list(read_rows(folder / spec.path, sid, spec.interval))
                    count = len(batch)
                    if "rows" in info and info["rows"] != count:
                        raise ValueError(f"{spec.path} 与采集结果条数不符")
                    updates = db.executemany(UPSERT, batch).rowcount
                    changed += updates
                db.execute("""INSERT INTO sync_log
                    (synced_utc,series_id,status,rows_read,rows_changed,error)
                    VALUES (?,?,?,?,?,?)""", (now, sid, status, count, updates, info.get("error")))
            total, = db.execute("SELECT count(*) FROM bars").fetchone()
    return total, changed


if __name__ == "__main__":
    from meridian_002 import SERIES
    total, changed = sync(Path(__file__).resolve().parent / "data", SERIES)
    print(f"SQLite 共 {total:,} 条，本次新增或修订 {changed:,} 条")
