"""Register or remove only the current user's Meridian scheduler."""
from pathlib import Path
import os
import plistlib
import subprocess
import sys

BASE = Path.home() / "Library"
HOME = BASE / "Application Support/Meridian"
APP = HOME / "Meridian 信号.app"
LABEL = "local.meridian.daily"
PLIST = BASE / "LaunchAgents" / (LABEL + ".plist")
DOMAIN = f"gui/{os.getuid()}"


def launch(*args, check=True):
    return subprocess.run(["/bin/launchctl", *args], check=check,
                          stdout=subprocess.DEVNULL, stderr=None if check else subprocess.DEVNULL)


def main(command):
    if command not in ("enable", "disable"):
        raise SystemExit("usage: manage.py enable|disable")
    if command == "enable" and not APP.is_dir():
        raise SystemExit("请先运行 script/background/build.sh")
    job = f"{DOMAIN}/{LABEL}"
    if launch("print", job, check=False).returncode == 0:
        launch("bootout", job)
    if command == "disable":
        if PLIST.exists():
            PLIST.replace(HOME / (LABEL + ".disabled"))
        return
    # Calendar triggers are local time. Regular checks also cover timezone changes and retries.
    spec = dict(Label=LABEL, RunAtLoad=True, LimitLoadToSessionType="Aqua",
                ProgramArguments=["/usr/bin/open", "-g", "-n", "-W", str(APP), "--args", "--tick"],
                StartInterval=600, StartCalendarInterval=[dict(Hour=h, Minute=30) for h in (8,17)],
                StandardErrorPath=str(HOME/"launch.log"), StandardOutPath=str(HOME/"launch.log"))
    PLIST.parent.mkdir(parents=True, exist_ok=True)
    tmp = PLIST.with_suffix(".tmp")
    tmp.write_bytes(plistlib.dumps(spec))
    tmp.replace(PLIST)
    launch("enable", job)
    launch("bootstrap", DOMAIN, str(PLIST))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) == 2 else "")
