import sqlite3
import unittest
from pathlib import Path
from tempfile import TemporaryDirectory

from meridian_002 import Series
from meridian_003 import DATABASE, sync


class DatabaseTests(unittest.TestCase):
    def setUp(self):
        folder = TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.root = Path(folder.name)
        self.specs = [Series("CSI300", "沪深300", "000300", "Asia/Shanghai", 16, source=s)
                      for s in ("akshare_sina", "csindex")]
        for spec in self.specs:
            (self.root / spec.path).parent.mkdir()
            self.write(spec, 11)
        self.assertEqual(sync(self.root, self.specs), (2, 2))
        self.db = sqlite3.connect(self.root / DATABASE)
        self.addCleanup(self.db.close)

    def write(self, spec, close):
        (self.root / spec.path).write_text(
            "Date,Open,High,Low,Close,Volume\n"
            f"2025-04-09,10,12,9,{close},\n", encoding="utf-8")

    def test_repeat_and_correction(self):
        self.assertEqual(sync(self.root, self.specs), (2, 0))
        self.write(self.specs[0], 12)
        self.assertEqual(sync(self.root, self.specs), (2, 1))
        self.assertEqual(self.db.execute("SELECT close, volume FROM daily").fetchall(), [(12, None)])
        self.assertEqual(self.db.execute("SELECT count(*) FROM history").fetchone()[0], 2)

    def test_bad_row_rolls_back_all_series(self):
        self.write(self.specs[0], 12)
        self.write(self.specs[1], 15)
        with self.assertRaises(sqlite3.IntegrityError):
            sync(self.root, self.specs)
        self.assertEqual(self.db.execute("SELECT close FROM daily").fetchone(), (11,))
        self.assertEqual(self.db.execute("SELECT count(*) FROM sync_log").fetchone(), (2,))

    def test_failed_source_stays_unchanged(self):
        for spec in self.specs:
            self.write(spec, 12)
        report = [dict(file=str(self.specs[0].path), status="error", error="timeout")]
        self.assertEqual(sync(self.root, self.specs, report), (2, 1))
        self.assertEqual(self.db.execute("SELECT close FROM daily").fetchone(), (11,))
        self.assertEqual(self.db.execute("SELECT error FROM sync_log WHERE status='error'").fetchone(),
                         ("timeout",))


if __name__ == "__main__":
    unittest.main()
