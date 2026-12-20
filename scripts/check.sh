#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
repo_root=$PWD

python3 scripts/check-boundaries.py

simulator_id=${SIMULATOR_ID:-$(python3 - <<'PY'
import json, subprocess
devices = json.loads(subprocess.check_output(["xcrun", "simctl", "list", "devices", "available", "--json"]))["devices"]
candidates = [d for runtime, group in devices.items() if ".iOS-" in runtime and int(runtime.split(".iOS-")[-1].split("-")[0]) >= 27
              for d in group if d.get("isAvailable") and d["name"].startswith("iPhone") and "Duo" not in d["name"]]
if not candidates:
    raise SystemExit("Requires an installed iOS 27 or newer iPhone simulator")
device = sorted(candidates, key=lambda d: (d["name"] != "iPhone 18 Pro", d["state"] != "Booted", d["name"], d["udid"]))[0]
print(device["udid"])
PY
)}

mkdir -p build/ci

xcodebuild test -scheme FrontAM-Package \
  -destination "platform=iOS Simulator,id=$simulator_id" \
  -derivedDataPath "$repo_root/build/ci/PackageDerivedData" \
  -parallel-testing-enabled NO \
  CODE_SIGNING_ALLOWED=NO 2>&1 | tee build/ci/package-tests.log

(cd Examples/FrontAMShowcase && xcodegen generate && \
  xcodebuild build -project FrontAMShowcase.xcodeproj -scheme FrontAMShowcase \
  -sdk iphonesimulator -destination 'generic/platform=iOS Simulator' \
  -derivedDataPath "$repo_root/build/ci/ShowcaseDerivedData" \
  CODE_SIGNING_ALLOWED=NO) 2>&1 | tee build/ci/showcase-build.log
