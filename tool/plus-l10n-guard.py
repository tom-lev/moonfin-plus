#!/usr/bin/env python3
"""Moonfin+: takes broken translations out of the copy being built, so one bad line in the official project's translations
(made on a website, merged unchecked) can't stop our build. The app shows English for a line that was taken out.
Usage: tool/plus-l10n-guard.py [flutter]     exit 1 when something else is wrong."""
import json
import re
import subprocess
import sys

flutter = sys.argv[1] if len(sys.argv) > 1 else "flutter"
for _ in range(6):
    r = subprocess.run([flutter, "gen-l10n"], capture_output=True, text=True)
    if r.returncode == 0:
        sys.exit(0)
    bad = set(re.findall(r"\[(app_\w+\.arb):(\w+)\] ICU \w+ Error", r.stdout + r.stderr))
    bad = {(f, k) for f, k in bad if f != "app_en.arb"}
    if not bad:
        print((r.stdout + r.stderr)[-3000:])
        sys.exit(1)
    for name, key in sorted(bad):
        path = f"lib/l10n/{name}"
        with open(path, encoding="utf-8") as f:
            data = json.load(f)
        data.pop(key, None)
        data.pop("@" + key, None)
        with open(path, "w", encoding="utf-8") as f:
            json.dump(data, f, ensure_ascii=False, indent=4)
        print(f"taken out: {name} {key}")
sys.exit(1)
