#!/usr/bin/env python3
"""Phase 0 content check.

The real content validator is a Swift tool built on EverlightCore in Phase 1
(plan §4.1). In Phase 0 this only confirms that the Content folders exist and
that every JSON file in them parses.
"""
import json
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
REQUIRED = [ROOT / "Content/schema", ROOT / "Content/placeholder"]


def main() -> int:
    errors = [f"missing folder: {p.relative_to(ROOT)}" for p in REQUIRED if not p.is_dir()]
    files = sorted((ROOT / "Content").rglob("*.json"))
    for path in files:
        try:
            json.loads(path.read_text())
        except (OSError, json.JSONDecodeError) as error:
            errors.append(f"{path.relative_to(ROOT)}: {error}")
    for error in errors:
        print(f"ERROR: {error}")
    if not errors:
        print(f"Content check passed ({len(files)} JSON files)")
    return 1 if errors else 0


if __name__ == "__main__":
    sys.exit(main())
