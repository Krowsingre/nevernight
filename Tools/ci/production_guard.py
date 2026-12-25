#!/usr/bin/env python3
"""RG-16: the Production build may contain no test policies and no placeholder content.

Usage: production_guard.py [path/to/Everlight.app]

Checks:
1. No Swift source compiled into the app or the engine declares or uses a
   `TestPolicy` outside a `#if !PRODUCTION` block. From Phase 1 the engine's
   own RulesConfig check also runs as a test in the Production configuration.
2. If an app bundle is given, no text resource inside it contains the marker
   "PLACEHOLDER".
Debug and Internal Beta builds are not checked: there, test policies and
placeholder content are allowed and listed in Diagnostics (plan §2.6).
"""
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
SOURCE_DIRS = [ROOT / "App/Everlight/Sources", ROOT / "Packages/EverlightCore/Sources"]
TEXT_SUFFIXES = {".json", ".strings", ".txt", ".plist", ".md"}


def sources_with_test_policies() -> list[str]:
    found = []
    for directory in SOURCE_DIRS:
        for path in sorted(directory.rglob("*.swift")):
            excluded_depth = 0
            for number, line in enumerate(path.read_text().splitlines(), 1):
                stripped = line.strip()
                if re.match(r"#if\s+!PRODUCTION\b", stripped):
                    excluded_depth += 1
                elif stripped.startswith("#if") and excluded_depth:
                    excluded_depth += 1
                elif stripped.startswith("#endif") and excluded_depth:
                    excluded_depth -= 1
                elif "TestPolicy" in line and not excluded_depth and not stripped.startswith("//"):
                    found.append(f"{path.relative_to(ROOT)}:{number}")
    return found


def placeholder_resources(app: Path) -> list[str]:
    found = []
    for path in sorted(app.rglob("*")):
        if path.is_file() and path.suffix in TEXT_SUFFIXES:
            try:
                if "PLACEHOLDER" in path.read_text(errors="ignore"):
                    found.append(str(path.relative_to(app)))
            except OSError:
                continue
    return found


def main() -> int:
    errors = [f"TestPolicy in Production source: {where}" for where in sources_with_test_policies()]
    if len(sys.argv) > 1:
        app = Path(sys.argv[1])
        if not app.is_dir():
            errors.append(f"app bundle not found: {app}")
        else:
            errors += [f"placeholder content in Production bundle: {where}" for where in placeholder_resources(app)]
    for error in errors:
        print(f"ERROR: {error}")
    if not errors:
        print("Production guard passed")
    return 1 if errors else 0


if __name__ == "__main__":
    sys.exit(main())
