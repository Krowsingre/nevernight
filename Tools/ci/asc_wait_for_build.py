#!/usr/bin/env python3
"""Waits until App Store Connect has processed an uploaded build (plan §2.4).

Usage: asc_wait_for_build.py <bundle-id> <build-number>
Environment: ASC_KEY_ID, ASC_ISSUER_ID, ASC_KEY_PATH (path to the .p8 key).

Exits 0 when the build's processing state is VALID, and 1 if it is FAILED or
INVALID, or if it has not appeared after the time limit.
Requires: pyjwt, cryptography (installed by the workflow).
"""
import json
import os
import sys
import time
import urllib.parse
import urllib.request

import jwt

API = "https://api.appstoreconnect.apple.com/v1"
TIME_LIMIT_SECONDS = 45 * 60
POLL_SECONDS = 60


def token() -> str:
    now = int(time.time())
    return jwt.encode(
        {"iss": os.environ["ASC_ISSUER_ID"], "iat": now, "exp": now + 15 * 60, "aud": "appstoreconnect-v1"},
        open(os.environ["ASC_KEY_PATH"]).read(),
        algorithm="ES256",
        headers={"kid": os.environ["ASC_KEY_ID"], "typ": "JWT"},
    )


def get(path: str, params: dict) -> dict:
    url = f"{API}{path}?{urllib.parse.urlencode(params)}"
    request = urllib.request.Request(url, headers={"Authorization": f"Bearer {token()}"})
    with urllib.request.urlopen(request, timeout=60) as response:
        return json.load(response)


def main() -> int:
    bundle_id, build_number = sys.argv[1], sys.argv[2]
    apps = get("/apps", {"filter[bundleId]": bundle_id})["data"]
    if not apps:
        print(f"ERROR: no App Store Connect app with bundle id {bundle_id}")
        return 1
    app_id = apps[0]["id"]
    deadline = time.time() + TIME_LIMIT_SECONDS
    while time.time() < deadline:
        builds = get("/builds", {"filter[app]": app_id, "filter[version]": build_number, "limit": 1})["data"]
        if builds:
            state = builds[0]["attributes"].get("processingState")
            print(f"Build {build_number}: {state}")
            if state == "VALID":
                return 0
            if state in ("FAILED", "INVALID"):
                return 1
        else:
            print(f"Build {build_number} not visible yet")
        time.sleep(POLL_SECONDS)
    print("ERROR: build did not finish processing in time")
    return 1


if __name__ == "__main__":
    sys.exit(main())
