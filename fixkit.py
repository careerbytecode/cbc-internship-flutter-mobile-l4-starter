"""Tools for fixing (plain Python 3; your app stays Dart): patch one exact piece of code, and run the user reports
(reports.dart) with the Dart SDK, so a fix is really in. Needs the Dart SDK (see book4_data.py)."""
import os, shutil, subprocess, sys

ROOT = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, ROOT)
import book4_data as V


def patch(path, old, new):
    """Replace the buggy code (old) with the fix (new) in one file. Safe to run twice."""
    p = os.path.join(ROOT, path); s = open(p, encoding="utf-8").read()
    if new in s:
        return "already fixed"
    if old not in s:
        return "the code was changed by hand: fix it yourself, then run the report"
    open(p, "w", encoding="utf-8").write(s.replace(old, new, 1))
    return "fixed"


def my_set():
    try:
        return int(open(os.path.join(ROOT, "my_set.txt")).read().strip())
    except (OSError, ValueError):
        return 1


def run_reports(ids=()):
    """Run reports.dart (it imports your lib/*.dart) with the Dart SDK. Returns (exit code, output lines)."""
    os.chdir(ROOT)
    V.write_data(my_set())
    exe = shutil.which("dart")
    if not exe:
        sys.exit("No Dart SDK found: open the repo in GitHub Codespaces or install Dart (https://dart.dev/get-dart), then run again.")
    r = subprocess.run([exe, "--disable-analytics", "run", "reports.dart"] + list(ids), capture_output=True, text=True, timeout=180)
    if r.returncode not in (0, 1):
        print(r.stdout.strip()); print(r.stderr.strip())
        sys.exit("Dart stopped with an error. Fix the line it names, then run again.")
    return r.returncode, r.stdout.splitlines()


def report_ok(rid):
    """True when user report rid behaves right now."""
    return run_reports([rid])[0] == 0


def reports():
    """The 10 reports as (id, what the user wrote, is it a real bug?)."""
    out = []
    for line in run_reports(["--list"])[1]:
        rid, kind, said = line.split(" | ", 2)
        out.append((rid, said, kind == "real"))
    return out
