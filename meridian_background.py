"""Run at most one daily update per Beijing time slot, plus bounded retries."""
from datetime import datetime, timedelta
import fcntl
import json
import os
from pathlib import Path
import subprocess
import sys
from zoneinfo import ZoneInfo

ROOT = Path(__file__).resolve().parent
HOME = Path.home() / "Library/Application Support/Meridian"
ZONE = ZoneInfo("Asia/Shanghai")


def slot_for(now):
    local = now.astimezone(ZONE)
    evening = local.replace(hour=17, minute=30, second=0, microsecond=0)
    morning = evening.replace(hour=8)
    if local >= evening:
        return evening
    return morning if local >= morning else evening - timedelta(days=1)


def due(previous, now):
    slot = slot_for(now).isoformat()
    if previous.get("slot", "") < slot:
        return True
    if previous["slot"] > slot or previous.get("code") == 0 or previous["attempts"] >= 3:
        return False
    delay = 1200 if previous.get("code") != 2 else 60
    return now.timestamp() >= previous["timestamp"] + delay


def update():
    try:
        proc = subprocess.run([sys.executable, "-u", str(ROOT/"meridian_002.py")],
                              cwd=ROOT, timeout=600, stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                              encoding="utf-8", errors="replace",
                              env=dict(os.environ, MERIDIAN_BACKGROUND="1", PYTHONUTF8="1"))
        return proc.returncode, proc.stdout
    except (OSError, subprocess.TimeoutExpired) as exc:
        return 124, str(exc)


def save(path, state):
    tmp = path.with_suffix(".tmp")
    tmp.write_text(json.dumps(state, ensure_ascii=False), encoding="utf-8")
    tmp.replace(path)


def tick(home=HOME, force=False, clock=lambda: datetime.now(ZONE), runner=update):
    home.mkdir(parents=True, exist_ok=True)
    if (home/"paused").exists() and not force:
        return 0
    path = home / "status.json"
    with (home/"schedule.lock").open("a") as lock:
        try:
            fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
        except BlockingIOError:
            return 0
        try:
            previous = json.loads(path.read_text())
        except (FileNotFoundError, json.JSONDecodeError):
            previous = {}
        now = clock()
        if not force and not due(previous, now):
            return 0
        slot = slot_for(now).isoformat()
        count = previous["attempts"] if previous.get("slot") == slot else 0
        state = dict(slot=slot, attempts=count+1, timestamp=now.timestamp(), code=None)
        save(path, state)
        code, output = runner()
        end = clock()
        if code == 2:  # Foreground updater owns the download lock.
            state["attempts"] = count
        state.update(finished=end.astimezone(ZONE).strftime("%m-%d %H:%M"),
                     timestamp=end.timestamp(), code=code)
        log = home / "updates.log"
        if log.exists() and log.stat().st_size > 2_000_000:
            log.replace(home/"updates.previous.log")
        with log.open("a", encoding="utf-8") as f:
            print(f"\n{now.isoformat(timespec='seconds')}  slot={slot}  attempt={count+1}", file=f)
            print(output.rstrip(), file=f)
            print(f"{end.isoformat(timespec='seconds')}  exit={code}", file=f)
        save(path, state)
        return code


if __name__ == "__main__":
    sys.exit(tick(force="--force" in sys.argv))
