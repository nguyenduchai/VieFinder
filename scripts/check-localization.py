#!/usr/bin/env python3
"""Check that every string in Localizable.xcstrings has a Vietnamese translation."""
import json
import pathlib
import sys

path = pathlib.Path(__file__).resolve().parent.parent / "VieFinder" / "Localizable.xcstrings"
catalog = json.loads(path.read_text(encoding="utf-8"))
strings = catalog["strings"]
missing, stale = [], []
for key, entry in strings.items():
    if entry.get("shouldTranslate") is False:
        continue
    if entry.get("extractionState") == "stale":
        stale.append(key)
    unit = entry.get("localizations", {}).get("vi", {})
    has_value = "stringUnit" in unit or "variations" in unit
    if not has_value or unit.get("stringUnit", {}).get("state") == "new":
        missing.append(key)

print(f"Localization: {len(strings)} keys, {len(missing)} missing Vietnamese, {len(stale)} stale")
for key in missing[:20]:
    print(f"  missing vi: {key!r}")
for key in stale[:20]:
    print(f"  stale: {key!r}")
sys.exit(1 if missing or stale else 0)
