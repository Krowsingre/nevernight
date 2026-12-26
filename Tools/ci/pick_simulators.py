#!/usr/bin/env python3
"""Prints the newest available iPhone and iPad simulator IDs as shell variables.

Simulator names change with every Xcode release, so CI picks them at run time.
Output (for `eval`): IPHONE_SIM=<udid> IPAD_SIM=<udid>
"""
import json
import subprocess
import sys


def runtime_version(key: str) -> tuple:
    # e.g. com.apple.CoreSimulator.SimRuntime.iOS-18-2
    tail = key.rsplit(".", 1)[-1]
    if not tail.startswith("iOS-"):
        return ()
    return tuple(int(part) for part in tail[4:].split("-") if part.isdigit())


def main() -> int:
    data = json.loads(subprocess.check_output(["xcrun", "simctl", "list", "devices", "available", "-j"]))
    best = {"iPhone": None, "iPad": None}
    for runtime, devices in data["devices"].items():
        version = runtime_version(runtime)
        if not version:
            continue
        for device in devices:
            for family in best:
                if device["name"].startswith(family):
                    candidate = (version, device["name"], device["udid"])
                    if best[family] is None or candidate[:2] > best[family][:2]:
                        best[family] = candidate
    missing = [family for family, value in best.items() if value is None]
    if missing:
        print(f"echo 'No available simulator for: {missing}' >&2; exit 1")
        return 1
    for family, (version, name, udid) in best.items():
        print(f"echo 'Using {family}: {name} (iOS {'.'.join(map(str, version))})' >&2")
    print(f"IPHONE_SIM={best['iPhone'][2]}")
    print(f"IPAD_SIM={best['iPad'][2]}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
