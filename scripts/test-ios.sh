#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p build
xcodebuild -version
device="${SIMULATOR_ID:-}"
if [[ -z "$device" ]]; then
  device=$(xcrun simctl list devices available --json | python3 -c '
import json, re, sys
choices = []
for runtime, devices in json.load(sys.stdin)["devices"].items():
    match = re.search(r"\.iOS-(\d+)-(\d+)", runtime)
    if not match or int(match[1]) < 26:
        continue
    for device in devices:
        if device["name"].startswith("iPhone"):
            choices.append((int(match[1]) == 26, int(match[1]), int(match[2]),
                            device["name"] in ("iPhone 17", "iPhone 16"), device["udid"]))
if not choices:
    sys.exit("Install an iOS 26 or newer iPhone simulator in Xcode.")
print(max(choices)[-1])
')
fi
echo "Testing on $device"
result="$PWD/build/Pagefin-$(date +%s).xcresult"
export NSUnbufferedIO=YES
trap 'if [[ -d "$result" ]]; then xcrun xcresulttool export attachments --path "$result" --output-path build/screenshots --only-failures false 2>/dev/null || xcrun xcresulttool export attachments --path "$result" --output-path build/screenshots || true; fi' EXIT
xcodebuild test -project Pagefin.xcodeproj -scheme Pagefin -configuration Debug \
  -destination "platform=iOS Simulator,id=$device" \
  -parallel-testing-enabled NO -resultBundlePath "$result" \
  2>&1 | tee build/xcodebuild.log
