from datetime import datetime, timezone, timedelta
from pathlib import Path
from tempfile import TemporaryDirectory
import json
import unittest

from meridian_background import ZONE, slot_for, tick


class ScheduleTests(unittest.TestCase):
    def setUp(self):
        temp = TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.home = Path(temp.name)
        self.now = datetime(2026, 12, 17, 8, 30, tzinfo=ZONE)
        self.calls = []

    def check(self, delta, code):
        self.now += timedelta(minutes=delta)

        def run():
            self.calls.append(code)
            return code, "test"

        tick(self.home, clock=lambda: self.now, runner=run)

    def test_beijing_boundaries(self):
        for minutes, day, hour in [(-1,16,17),(0,17,8),(539,17,8),(540,17,17)]:
            slot = slot_for(self.now.astimezone(timezone.utc)+timedelta(minutes=minutes))
            self.assertEqual(slot, datetime(2026,12,day,hour,30,tzinfo=ZONE))

    def test_repeat_and_catch_up(self):
        self.check(0,0)
        self.check(20,0)
        self.check(60*48,0)
        self.check(1,0)
        self.assertEqual(self.calls,[0,0])

    def test_busy_and_retries(self):
        for delay, code in [(0,2),(1,1),(19,1),(1,3),(20,4),(30,1)]:
            self.check(delay,code)
        self.assertEqual(self.calls,[2,1,3,4])
        self.check(540,0)
        self.assertEqual(self.calls[-1],0)
        self.assertEqual(json.loads((self.home/"status.json").read_text())["attempts"],1)

    def test_pause_then_resume(self):
        flag = self.home / "paused"
        flag.touch()
        self.check(0,0)
        self.assertEqual(self.calls,[])
        flag.unlink()
        self.check(10,0)
        self.assertEqual(self.calls,[0])
