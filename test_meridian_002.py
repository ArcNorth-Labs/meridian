"""离线测试。运行 python3 -m unittest -v test_meridian_002"""
import unittest
from datetime import datetime, timezone
from pathlib import Path
from tempfile import TemporaryDirectory
from unittest.mock import patch

import pandas as pd

import meridian_002 as m


class HistoryTests(unittest.TestCase):
    def setUp(self):
        self.now = datetime(2026, 12, 17, 8, tzinfo=timezone.utc)
        self.sse = next(s for s in m.SERIES if s.source == "csindex")
        self.data = pd.DataFrame(
            [[10, 12, 9, 11, 134], [11, 12, 8, 10, 100]],
            columns=m.OHLC + ["Volume"],
            index=pd.date_range("2026-12-16", periods=2, name="Date"),
        )

    def test_local_cutoff_and_missing_prices(self):
        before = self.now.replace(hour=7)
        self.assertEqual(len(m.completed_rows(self.data, self.sse, before)), 1)
        self.assertEqual(len(m.completed_rows(self.data, self.sse, self.now)), 2)
        self.data.loc["2026-12-17", "Close"] = float("nan")
        self.assertEqual(len(m.completed_rows(self.data, self.sse, self.now)), 1)

    def test_negative_volume_keeps_price(self):
        self.data.loc["2026-12-16", "Volume"] = -1
        clean = m.completed_rows(self.data, self.sse, self.now)
        self.assertTrue(pd.isna(clean.Volume.iloc[0]))
        self.assertEqual(clean.Close.iloc[0], 11)

    def test_overlap_corrects_one_day(self):
        fresh = self.data.tail(1).copy()
        fresh["Close"] = 9
        merged = m.merge(self.data, fresh)
        self.assertEqual(merged.Close.tolist(), [11, 9])
        pd.testing.assert_frame_equal(merged, m.merge(merged, fresh))

    def test_duplicate_and_stale_response(self):
        with self.assertRaises(ValueError):
            m.merge(self.data, pd.concat([self.data, self.data]))
        with self.assertRaises(ValueError):
            m.merge(self.data, self.data.head(1))

    def test_bad_download_keeps_last_file(self):
        with TemporaryDirectory() as folder:
            path = Path(folder) / self.sse.path
            m.save_csv(self.data, path)
            original = path.read_bytes()
            with patch.object(m, "fetch_csindex", return_value=self.data.assign(High=2)):
                with self.assertRaises(ValueError):
                    m.update(self.sse, Path(folder), self.now, False)
            self.assertEqual(original, path.read_bytes())


if __name__ == "__main__":
    unittest.main()
