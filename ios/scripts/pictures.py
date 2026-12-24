#!/usr/bin/env python3
"""Takes the screenshots out of a test result: pictures.py <result.xcresult> <folder>"""
import json
import pathlib
import re
import subprocess
import sys
import tempfile

result, folder = sys.argv[1], pathlib.Path(sys.argv[2])
folder.mkdir(parents=True, exist_ok=True)
with tempfile.TemporaryDirectory() as raw:
    subprocess.run(["xcrun", "xcresulttool", "export", "attachments", "--path", result, "--output-path", raw], check=True)
    for test in json.loads((pathlib.Path(raw) / "manifest.json").read_text()):
        for attachment in test["attachments"]:
            source = pathlib.Path(raw) / attachment["exportedFileName"]
            if source.suffix != ".png":  # what Xcode adds itself when a test fails
                continue
            # Xcode adds "_0_<UUID>" to the name given in the test.
            name = re.sub(r"_\d+_[0-9A-F-]{36}(?=\.)", "", attachment["suggestedHumanReadableName"])
            (folder / name).write_bytes(source.read_bytes())
            print(name)
