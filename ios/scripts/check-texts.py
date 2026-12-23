#!/usr/bin/env python3
"""Every text a person sees exists in German and English, and every key in the code exists: checks *.xcstrings against *.swift."""
import json
import pathlib
import re
import sys

ios = pathlib.Path(__file__).resolve().parent.parent
problems = []
texts = json.loads((ios / "Shared/Localizable.xcstrings").read_text())["strings"]
info = json.loads((ios / "App/InfoPlist.xcstrings").read_text())["strings"]
for name, entry in {**texts, **info}.items():
    for language in ("de", "en"):
        if language not in entry.get("localizations", {}):
            problems.append(f"{name}: no text in {language}")

code = "\n".join(p.read_text() for d in ("App", "Shared", "Share") for p in sorted((ios / d).rglob("*.swift")))
prefixes = sorted({k.split(".")[0] for k in texts})
used = set()
for literal in re.findall(r'"((?:%s)\.(?:[^"\\]|\\\([^"]*?\))*)"' % "|".join(prefixes), code):
    key = re.sub(r"\\\(.*?\)+$", "%", literal)
    match = next((k for k in texts if re.sub(r"%(lld|@)", "%", k) == key), None)
    if match:
        used.add(match)
    elif re.fullmatch(r"[a-z]+(\.[A-Za-z]+)+( %)?", key) and not key.startswith(("lock.", "document.")) and not re.search(r"\.(json|data|fill)$", key):
        problems.append(f"{key}: used in the code, but not in Localizable.xcstrings")
problems += [f"{k}: no longer used" for k in texts if k not in used]
print("\n".join(problems) or f"{len(texts) + len(info)} texts, complete in German and English.")
sys.exit(bool(problems))
