#!/usr/bin/env python3
"""RG-15: each build configuration names the right iCloud container.

Checks project.yml and the entitlements files against plan §2.5 and §2.6:
Debug and InternalBeta use the staging container, Production uses the release
container, and the Info.plist container setting matches the entitlements.
Exits non-zero on any mismatch.
"""
import plistlib
import sys
from pathlib import Path

import yaml

ROOT = Path(__file__).resolve().parents[2]
STAGING = "iCloud.com.krowsingre.everlight.staging"
RELEASE = "iCloud.com.krowsingre.everlight"
EXPECTED = {
    "Debug": (STAGING, "development"),
    "InternalBeta": (STAGING, "production"),
    "Production": (RELEASE, "production"),
}


def main() -> int:
    spec = yaml.safe_load((ROOT / "project.yml").read_text())
    configs = spec["targets"]["Everlight"]["settings"]["configs"]
    errors = []
    if set(spec["configs"]) != set(EXPECTED):
        errors.append(f"project configs are {sorted(spec['configs'])}, expected {sorted(EXPECTED)}")
    for name, (container, aps) in EXPECTED.items():
        settings = configs.get(name, {})
        if settings.get("EVERLIGHT_CLOUDKIT_CONTAINER") != container:
            errors.append(f"{name}: EVERLIGHT_CLOUDKIT_CONTAINER is "
                          f"{settings.get('EVERLIGHT_CLOUDKIT_CONTAINER')!r}, expected {container!r}")
        path = settings.get("CODE_SIGN_ENTITLEMENTS")
        if not path:
            errors.append(f"{name}: no CODE_SIGN_ENTITLEMENTS")
            continue
        entitlements = plistlib.loads((ROOT / path).read_bytes())
        containers = entitlements.get("com.apple.developer.icloud-container-identifiers")
        if containers != [container]:
            errors.append(f"{name}: entitlements containers are {containers!r}, expected [{container!r}]")
        if entitlements.get("aps-environment") != aps:
            errors.append(f"{name}: aps-environment is {entitlements.get('aps-environment')!r}, expected {aps!r}")
        if entitlements.get("com.apple.developer.icloud-services") != ["CloudKit"]:
            errors.append(f"{name}: icloud-services must be ['CloudKit']")
    for error in errors:
        print(f"ERROR: {error}")
    if not errors:
        print("Entitlements check passed for", ", ".join(EXPECTED))
    return 1 if errors else 0


if __name__ == "__main__":
    sys.exit(main())
