#!/usr/bin/env python3
"""Names every visible text without a German translation. Run it from the root of the repository."""
import json
import sys

missing = []
for path in ("YTZero/Localizable.xcstrings", "ShareExtension/Localizable.xcstrings"):
    for key, entry in json.load(open(path))["strings"].items():
        if entry.get("shouldTranslate", True) and "de" not in entry.get("localizations", {}):
            missing.append(f"{path}: {key!r}")
print("\n".join(missing) or "All texts are translated.")
sys.exit(bool(missing))
