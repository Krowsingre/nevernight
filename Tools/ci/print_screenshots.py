#!/usr/bin/env python3
"""Prints UI-test screenshots from an exported xcresult into the build log as
base64 JPEG between markers, so reviewers without GitHub access to artifacts
can still recover them from the public log.

Usage: print_screenshots.py <exported attachments folder>
"""
import base64
import json
import subprocess
import sys
from pathlib import Path


def main() -> int:
    folder = Path(sys.argv[1])
    manifest = json.loads((folder / "manifest.json").read_text())
    count = 0
    for test in manifest:
        for item in test.get("attachments", []):
            name = item.get("suggestedHumanReadableName", "")
            path = folder / item.get("exportedFileName", "")
            if not path.exists() or not name.startswith(("iPhone-", "iPad-")):
                continue
            if path.suffix.lower() not in (".png", ".jpg", ".jpeg", ".heic"):
                print(f"===TEXT-BEGIN {name}===")
                print(path.read_text(errors="replace"))
                print(f"===TEXT-END {name}===")
                continue
            jpeg = folder / (path.stem + ".jpg")
            subprocess.run(["sips", "-s", "format", "jpeg", "-s", "formatOptions", "62", "-Z", "1100",
                            str(path), "--out", str(jpeg)], check=True, capture_output=True)
            data = base64.b64encode(jpeg.read_bytes()).decode()
            clean = name.rsplit("_", 1)[0] if name.count("_") and name.split("_")[-1][:1].isdigit() else name
            print(f"===SCREENSHOT-BEGIN {clean}===")
            for i in range(0, len(data), 120):
                print(data[i:i + 120])
            print(f"===SCREENSHOT-END {clean}===")
            count += 1
    print(f"Printed {count} screenshots")
    return 0


if __name__ == "__main__":
    sys.exit(main())
