#!/usr/bin/env python3
"""Says why the app has stopped in the simulator: reason and the first lines of the thread at fault, from macOS' own reports."""
import json
import pathlib

for report in sorted(pathlib.Path.home().glob("Library/Logs/DiagnosticReports/**/Ablago*.ips")):
    crash = json.loads(report.read_text().split("\n", 1)[1])
    print(f"CRASH {report.name}: {crash.get('exception')} {crash.get('termination')} {crash.get('asi')}")
    thread = crash["threads"][crash.get("faultingThread", 0)]
    print("  queue:", thread.get("queue") or thread.get("name"))
    for frame in thread["frames"][:25]:
        image = crash["usedImages"][frame["imageIndex"]].get("name", "?")
        print(f"  {image}: {frame.get('symbol', hex(frame['imageOffset']))} {frame.get('sourceFile', '')}:{frame.get('sourceLine', '')}")
