"""Meridian 002 | 下载六个市场指数的历史行情，按来源和频率分开保存。"""
import argparse
import json
import os
import subprocess
import sys
import time
from dataclasses import dataclass
from datetime import datetime, timedelta, timezone
from pathlib import Path
from tempfile import NamedTemporaryFile
from zoneinfo import ZoneInfo

import pandas as pd
import requests
import yfinance as yf

ROOT = Path(__file__).resolve().parent
CSI_URL = "https://www.csindex.com.cn/csindex-home/perf/index-perf"
OHLC = ["Open", "High", "Low", "Close"]


@dataclass(frozen=True)
class Series:
    key: str
    name: str
    ticker: str
    zone: str
    ready_hour: int  # 交易所当地整点，给收盘数据预留发布时间
    interval: str = "1d"
    source: str = "yahoo"

    @property
    def path(self):
        return Path(self.source) / f"{self.key}_{self.interval}.csv"


SERIES = [
    Series("NDX", "纳斯达克100", "^NDX", "America/New_York", 17),
    Series("GSPC", "标普500", "^GSPC", "America/New_York", 17),
    Series("DJI", "道琼斯工业平均", "^DJI", "America/New_York", 17),
    Series("CSI300", "沪深300", "000300.SS", "Asia/Shanghai", 16),
    Series("HSI", "恒生指数", "^HSI", "Asia/Hong_Kong", 17),
    Series("N225", "日经225", "^N225", "Asia/Tokyo", 17),
    Series("CSI300", "沪深300", "000300.SS", "Asia/Shanghai", 16, "1h"),
    Series("CSI300", "沪深300", "000300", "Asia/Shanghai", 16, source="csindex"),
    Series("CSI300", "沪深300", "sh000300", "Asia/Shanghai", 16, source="akshare_sina"),
]


def fetch_yahoo(spec, previous):
    ticker = yf.Ticker(spec.ticker)
    if spec.interval == "1h":
        window = {"period": "2y"}
    elif previous.empty:
        # 明确指定起点，以覆盖标普500在 Yahoo 上最早的记录。
        window = {"start": "1900-01-01"}
    else:
        # 多取两周，覆盖延迟发布或近期更正的记录。
        window = {"start": (previous.index.max() - timedelta(days=14)).date().isoformat()}
    data = ticker.history(**window, interval=spec.interval, auto_adjust=False,
                          actions=False, keepna=True, timeout=25)
    if data.empty:
        raise ValueError("Yahoo 未返回行情")
    meta = ticker.history_metadata
    if meta.get("symbol") != spec.ticker or meta.get("instrumentType") != "INDEX":
        raise ValueError("Yahoo 返回标的与请求不一致")
    data.index = data.index.tz_convert(spec.zone).tz_localize(None)
    return data[OHLC + ["Adj Close", "Volume"]]


def fetch_csindex(spec, now):
    # 从基日开始取，避免接口在任意区间起点生成非交易日记录。
    params = {"indexCode": spec.ticker, "startDate": "20041231",
              "endDate": now.astimezone(ZoneInfo(spec.zone)).strftime("%Y%m%d")}
    response = requests.get(CSI_URL, params=params, timeout=30)
    response.raise_for_status()
    result = response.json()
    if not result.get("success") or not result.get("data"):
        raise ValueError("中证指数未返回行情")
    data = pd.DataFrame(result["data"])
    if not data["indexCode"].eq(spec.ticker).all():
        raise ValueError("中证指数代码不匹配")
    data.index = pd.to_datetime(data["tradeDate"], format="%Y%m%d")
    return data.rename(columns={"open": "Open", "high": "High", "low": "Low",
                                "close": "Close", "tradingVol": "Volume"})[OHLC + ["Volume"]]


def fetch_sina(spec):
    import akshare as ak

    data = ak.stock_zh_index_daily(symbol=spec.ticker)
    if data.empty:
        raise ValueError("AKShare 新浪财经未返回行情")
    data.index = pd.to_datetime(data["date"])
    return data.rename(columns=str.title)[OHLC + ["Volume"]]


def completed_rows(data, spec, now):
    local = now.astimezone(ZoneInfo(spec.zone))
    last = local.date() if local.hour >= spec.ready_hour else local.date() - timedelta(days=1)
    # 小时线也只保留已结束的交易日。不前向填充休市日或缺价记录。
    data = data.loc[data.index.date <= last].dropna(subset=OHLC).copy()
    if data.empty:
        raise ValueError("没有已收盘且四价齐全的记录")
    if spec.interval == "1d":
        data.index = data.index.normalize()
    data.index.name = "Date" if spec.interval == "1d" else "Datetime"
    # 保留价格有效的交易日。负成交量没有业务含义，不能猜测其实际值。
    data["Volume"] = data["Volume"].mask(data["Volume"] < 0).astype("Int64")
    return data.sort_index()


def validate(data):
    if data.index.hasnans or not data.index.is_unique or not data.index.is_monotonic_increasing:
        raise ValueError("时间戳缺失、重复或未排序")
    prices = data[OHLC]
    invalid = (prices.isna().any(axis=1) | (prices <= 0).any(axis=1)
               | (prices == float("inf")).any(axis=1)
               | (data.High < prices.max(axis=1)) | (data.Low > prices.min(axis=1))
               | (data.Volume < 0))
    if invalid.any():
        raise ValueError(f"行情异常，首条出现在 {data.index[invalid][0]}")


def merge(previous, fresh):
    validate(fresh)
    if previous.empty:
        return fresh
    validate(previous)
    if not previous.columns.equals(fresh.columns) or previous.index.name != fresh.index.name:
        raise ValueError("新旧文件字段不一致")
    if fresh.index.max() < previous.index.max():
        raise ValueError("返回行情落后于本地，保留原文件")
    return pd.concat([previous.loc[~previous.index.isin(fresh.index)], fresh]).sort_index()


def save_csv(data, path, **options):
    path.parent.mkdir(parents=True, exist_ok=True)
    with NamedTemporaryFile(dir=path.parent, delete=False) as tmp:
        temp = Path(tmp.name)
    try:
        data.to_csv(temp, **options)
        temp.replace(path)
    finally:
        temp.unlink(missing_ok=True)


def update(spec, folder, now, full):
    path = folder / spec.path
    old = (pd.read_csv(path, index_col=0, parse_dates=[0], dtype={"Volume": "Int64"})
           if path.exists() else pd.DataFrame())
    for attempt in range(3):
        try:
            if spec.source == "csindex":
                raw = fetch_csindex(spec, now)
            elif spec.source == "akshare_sina":
                raw = fetch_sina(spec)
            else:
                raw = fetch_yahoo(spec, pd.DataFrame() if full else old)
            break
        except Exception:
            if attempt == 2:
                raise
            time.sleep(2 ** (attempt + 1))
    # Yahoo 的沪深300可能只给当天的盘中报价，这时继续沿用上次收盘数据。
    local = now.astimezone(ZoneInfo(spec.zone))
    if (not old.empty and local.hour < spec.ready_hour
            and (raw.index.date == local.date()).all()):
        validate(old)
        old.attrs["added"] = 0
        return old
    data = merge(old, completed_rows(raw, spec, now))
    save_csv(data, path, float_format="%.6f")
    data.attrs["added"] = len(data) - len(old)
    return data


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--full", action="store_true", help="重新请求全部可用历史并与本地合并")
    parser.add_argument("--events", action="store_true", help="向 Mac 更新应用发送逐项进度")
    args = parser.parse_args()
    if sys.platform == "darwin":
        import fcntl
        (ROOT / ".cache").mkdir(exist_ok=True)
        lock = (ROOT / ".cache" / "update.lock").open("a")
        try:
            fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
        except BlockingIOError:
            print("已有更新任务正在运行，请等它完成。", file=sys.stderr)
            return 2

    def emit(spec, state, **details):
        if args.events:
            event = dict(id=str(spec.path), name=spec.name, source=spec.source,
                         interval=spec.interval, state=state, **details)
            print("MERIDIAN " + json.dumps(event, ensure_ascii=False), flush=True)

    for spec in SERIES:
        emit(spec, "waiting")
    folder = ROOT / "data"
    yf.set_tz_cache_location(str(ROOT / ".cache" / "yfinance"))
    yf.config.debug.hide_exceptions = False
    now = datetime.now(timezone.utc)
    report = []
    failed = False
    for spec in SERIES:
        emit(spec, "running")
        label = f"{spec.name} ({spec.source} {spec.interval})"
        row = dict(name=spec.name, symbol=spec.ticker, source=spec.source,
                   interval=spec.interval, timezone=spec.zone, file=str(spec.path),
                   checked_utc=now.isoformat(timespec="seconds"))
        try:
            data = update(spec, folder, now, args.full)
            first, last = data.index[0].date(), data.index[-1].date()
            limited = spec.key == "CSI300" and spec.source == "yahoo" and spec.interval == "1d"
            status = "limited" if limited else "ok"
            row.update(status=status, start=first, end=last, rows=len(data),
                       missing_volume=int(data.Volume.isna().sum()))
            note = "（Yahoo 可用日线有限）" if limited else ""
            emit(spec, status, end=str(last), added=data.attrs["added"])
            if not args.events:
                print(f"{label}  {first} 至 {last}  {len(data):,} 条{note}", flush=True)
        except Exception as exc:
            failed = True
            row.update(status="error", error=str(exc))
            emit(spec, "error", error=str(exc))
            if not args.events:
                print(f"{label} 更新失败，未覆盖原文件：{exc}", file=sys.stderr)
        report.append(row)
    save_csv(pd.DataFrame(report), folder / "summary.csv", index=False, encoding="utf-8-sig")
    try:
        from meridian_003 import sync
        total, changed = sync(folder, SERIES, report)
        if args.events:
            print(f"SQLITE {total:,} 条，新增或修订 {changed:,} 条", flush=True)
        else:
            print(f"SQLite 共 {total:,} 条，新增或修订 {changed:,} 条")
    except Exception as exc:
        print(f"SQLite 同步失败，CSV 已保留。{exc}", file=sys.stderr)
        return 3
    try:
        from meridian_005 import advance
        added = advance(folder)
        print(f"PAPER 前向模拟新增 {added} 条账户日记录", flush=True)
    except Exception as exc:
        print(f"行情已入库，模拟账户更新失败。{exc}", file=sys.stderr)
        return 4
    helper = Path.home() / "Library/Application Support/Meridian/Meridian 信号.app"
    if added and sys.platform == "darwin" and not os.getenv("MERIDIAN_BACKGROUND") and helper.exists():
        try:
            subprocess.run(["/usr/bin/open", "-g", "-n", str(helper), "--args", "--notify"],
                           timeout=15, check=True)
        except (OSError, subprocess.SubprocessError) as exc:
            print(f"提醒已保存，等待后台重试。{exc}", file=sys.stderr)
    return int(failed)


if __name__ == "__main__":
    sys.exit(main())
