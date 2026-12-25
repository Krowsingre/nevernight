#!/usr/bin/env python3
"""RG-16: the Production build may contain no test policies and no placeholder content.

Usage: production_guard.py [--report] [path/to/Everlight.app]

Checks:
1. No Swift source in the app or the engine selects a test policy
   (`.testPolicy(`) outside a `#if !PRODUCTION` or `#if DEBUG` block. The type itself may
   exist; only choosing one for a rule is refused.
2. No app source uses `PlaceholderContent` outside a `#if !PRODUCTION` block.
3. If an app bundle is given, no text resource inside it contains the marker
   "PLACEHOLDER".

--report prints the findings and exits 0. Ordinary builds run in this mode,
because rules v1 still runs five open owner decisions as test policies; the
release workflow runs strict, so nothing ships until they are decided.
Debug and Internal Beta builds allow test policies and placeholder content
and list them in Diagnostics (plan §2.6).
"""
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
SOURCE_DIRS = [ROOT / "App/Everlight/Sources", ROOT / "Packages/EverlightCore/Sources"]
TEXT_SUFFIXES = {".json", ".strings", ".txt", ".plist", ".md"}


def unguarded_uses(directories: list[Path], pattern: str) -> list[str]:
    found = []
    for directory in directories:
        for path in sorted(directory.rglob("*.swift")):
            excluded_depth = 0
            for number, line in enumerate(path.read_text().splitlines(), 1):
                stripped = line.strip()
                if re.match(r"#if\s+(!PRODUCTION|DEBUG)\b", stripped):
                    excluded_depth += 1
                elif stripped.startswith("#if") and excluded_depth:
                    excluded_depth += 1
                elif stripped.startswith("#endif") and excluded_depth:
                    excluded_depth -= 1
                elif re.search(pattern, line) and not excluded_depth and not stripped.startswith("//"):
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
    arguments = [a for a in sys.argv[1:] if a != "--report"]
    report_only = "--report" in sys.argv[1:]
    errors = [f"test policy selected in Production source: {where}"
              for where in unguarded_uses(SOURCE_DIRS, r"(?<!case )\.testPolicy\(")]
    errors += [f"placeholder content used in Production source: {where}"
               for where in unguarded_uses([ROOT / "App/Everlight/Sources"], r"\bPlaceholderContent\b")]
    if arguments:
        app = Path(arguments[0])
        if not app.is_dir():
            errors.append(f"app bundle not found: {app}")
        else:
            errors += [f"placeholder content in Production bundle: {where}" for where in placeholder_resources(app)]
    label = "NOTE" if report_only else "ERROR"
    for error in errors:
        print(f"{label}: {error}")
    if not errors:
        print("Production guard passed")
    elif report_only:
        print(f"Production guard: {len(errors)} findings (report only; the release workflow refuses them)")
    return 0 if report_only or not errors else 1


if __name__ == "__main__":
    sys.exit(main())
