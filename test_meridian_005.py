from contextlib import closing
import sqlite3
import unittest
from datetime import datetime, timezone
from pathlib import Path
from tempfile import TemporaryDirectory

import meridian_005 as m


def at(day, hour=23):
    return datetime.fromisoformat(day).replace(hour=hour,tzinfo=timezone.utc)


class TradingTests(unittest.TestCase):
    def setUp(self):
        self.temp = TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.folder = Path(self.temp.name)
        self.db = sqlite3.connect(self.folder/"meridian.sqlite3")
        self.addCleanup(self.db.close)
        self.db.execute("CREATE TABLE daily(code,time PRIMARY KEY,open,close,source,timezone)")
        self.insert([("2025-01-27",9,9),("2025-01-28",10,10)])
        self.c = dict(code="NDX",strategy="ma",slow=3,fast=2,capital=1000,monthly=30,
                      fee=0.05,slip=0.05,start="2025-01-29",end="2025-02-07")
        self.bars = [("2025-01-29",11,11),("2025-01-30",12,8),("2025-01-31",7,7),
                     ("2025-02-03",9,12),("2025-02-04",13,15),("2025-02-05",16,17)]

    def insert(self, bars):
        with self.db:
            self.db.executemany("INSERT INTO daily VALUES ('NDX',?,?,?,'yahoo','America/New_York')",bars)

    def rows(self, rid):
        result = m.request(dict(action="load",id=rid),self.folder)
        return [{k:v for k,v in r.items() if k not in ("run_id","recorded")} for r in result["rows"]]

    def create(self, mode, c=None):
        return m.create(self.folder,c or self.c,mode,at("2025-01-29",12))

    def test_same_ledger(self):
        papers = {}
        for strategy in m.NAMES:
            papers[strategy] = self.create("paper",dict(self.c,strategy=strategy))
        self.insert(self.bars[:2])
        self.assertEqual(m.advance(self.folder,at("2025-01-30",15)),4)
        self.assertEqual(m.advance(self.folder,at("2025-01-30")),4)
        self.assertEqual(m.advance(self.folder,at("2025-01-30")),0)
        self.insert(self.bars[2:])
        self.assertEqual(m.advance(self.folder,at("2025-02-05")),16)
        for strategy, rid in papers.items():
            other = self.create("backtest",dict(self.c,strategy=strategy))
            self.assertEqual(self.rows(rid),self.rows(other))
        self.assertEqual([r["day"] for r in self.rows(papers["monthly"]) if r["quantity"]],
                         ["2025-01-30","2025-02-03"])
        for r in self.rows(papers["hold"]):
            self.assertAlmostEqual(r["equity"],r["benchmark"])

    def test_timing_and_cost(self):
        self.insert(self.bars)
        rows = self.rows(self.create("backtest"))
        self.assertEqual(rows[0]["action"],"—")
        self.assertEqual(rows[0]["signal"],"次日开盘买入")
        self.assertEqual(rows[1]["action"],"买入")
        self.assertAlmostEqual(rows[1]["price"],12*1.0005)
        self.assertAlmostEqual(rows[1]["units"],1000/(12*1.0005**2))
        self.assertEqual(rows[2]["action"],"卖出")
        self.assertAlmostEqual(rows[2]["cash"],rows[1]["units"]*7*0.9995**2)
        self.assertAlmostEqual(rows[2]["pnl"],rows[2]["cash"]-1000)
        self.assertTrue(all(r["cash"]>=0 and r["units"]>=0 for r in rows))

    def test_freeze_and_archive(self):
        rid = self.create("paper")
        self.insert(self.bars[:2])
        m.advance(self.folder,at("2025-01-30"))
        original = self.rows(rid)
        with self.db:
            self.db.execute("UPDATE daily SET close=1000")
        self.insert(self.bars[2:3])
        m.advance(self.folder,at("2025-01-31"))
        self.assertEqual(self.rows(rid)[:2],original)
        self.assertEqual(self.rows(rid)[2]["slow"],(11+8+7)/3)
        m.request(dict(action="archive",id=rid),self.folder)
        self.insert(self.bars[3:])
        self.assertEqual(m.advance(self.folder,at("2025-02-05")),0)
        self.assertEqual(len(self.rows(rid)),3)

    def test_after_close_stale_feed(self):
        rid = m.create(self.folder,self.c,"paper",at("2025-01-29"))
        self.insert(self.bars[:2])
        m.advance(self.folder,at("2025-01-30"))
        self.assertEqual([r["day"] for r in self.rows(rid)],["2025-01-30"])
        self.assertEqual(self.rows(rid)[0]["action"],"—")

    def test_invalid_inputs(self):
        self.insert(self.bars)
        for changes in [dict(slow=200),dict(fee=-1),dict(strategy="cross",fast=4),
                        dict(capital=float("nan")),dict(start="2026-01-01")]:
            with self.assertRaises(ValueError):
                self.create("backtest",dict(self.c,**changes))

    def test_rollback(self):
        rid = self.create("paper")
        self.insert([self.bars[0],("2025-01-30",-12,9)])
        with self.assertRaises(ValueError):
            m.advance(self.folder,at("2025-01-31"))
        self.assertEqual(self.rows(rid),[])
        with closing(m.connect(self.folder)) as db:
            self.assertEqual(db.execute("SELECT count(*) FROM signal_outbox").fetchone()[0], 0)

    def test_comparison_uses_same_prices_and_fees(self):
        from datetime import date, timedelta
        start = date(2024,1,1)
        self.insert([((start+timedelta(days=i)).isoformat(),8+i%6,10+i%4) for i in range(250)])
        self.insert(self.bars)
        rid = self.create("backtest",dict(self.c,slow=200))
        result = m.request(dict(action="load",id=rid),self.folder)
        self.assertEqual([x["period"] for x in result["alternatives"]],[0,20,60,120,200])
        self.assertEqual(result["stats"],result["alternatives"][-1]["stats"])
        self.assertAlmostEqual(result["stats"]["benchmark"],result["alternatives"][0]["stats"]["total"])
        with self.db:
            self.db.execute("UPDATE daily SET close=500")
        self.assertEqual(m.request(dict(action="load",id=rid),self.folder),result)

    def test_signal_outbox(self):
        ma = self.create("paper")
        monthly = self.create("paper", dict(self.c, strategy="monthly"))
        self.insert(self.bars)
        self.create("backtest")
        for _ in range(2):
            m.advance(self.folder, at("2025-02-05"))
        with closing(sqlite3.connect(self.folder/"strategies.sqlite3")) as db:
            events = db.execute("SELECT run_id,day,title,body FROM signal_outbox WHERE sent IS NULL ORDER BY run_id,day").fetchall()
        self.assertEqual([(rid,day,title.split(" · ")[0]) for rid,day,title,_ in events], [
            (ma,"2025-01-29","模拟买入信号"),(ma,"2025-01-30","模拟卖出信号"),
            (ma,"2025-02-03","模拟买入信号"),(monthly,"2025-01-29","模拟首投信号"),
            (monthly,"2025-02-03","模拟定投成交")])
        self.assertTrue(all(day in body for _,day,_,body in events))
