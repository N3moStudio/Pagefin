#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p build
xcodebuild -version
xcrun swiftc -O Pagefin/Core/PaperEdges.swift scripts/corners/main.swift -o build/corner-check
build/corner-check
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
base="$PWD/build/Pagefin-$(date +%s)"
export NSUnbufferedIO=YES
target=(-project Pagefin.xcodeproj -scheme Pagefin -configuration Debug
  -destination "platform=iOS Simulator,id=$device,arch=$(uname -m)"
  -parallel-testing-enabled NO)
collect_attachments() {
  if [[ -d "$base.xcresult" ]]; then
    xcrun xcresulttool export attachments --path "$base.xcresult" --output-path build/screenshots || true
  fi
  if [[ -d "$base-dark.xcresult" ]]; then
    xcrun xcresulttool export attachments --path "$base-dark.xcresult" --output-path build/screenshots/dark || true
  fi
}
trap collect_attachments EXIT
# Only change simulator settings on the disposable CI runner.
if [[ "${GITHUB_ACTIONS:-}" == true ]]; then
  xcrun simctl bootstatus "$device" -b
  xcrun simctl ui "$device" appearance light
fi
# A manual development run cannot produce the main branch release artifact.
if [[ "${GITHUB_EVENT_NAME:-}" == workflow_dispatch && "${GITHUB_REF:-}" == refs/heads/feature/* && "${PAGEFIN_TEST_SUITE:-}" == private-web ]]; then
  xcodebuild test "${target[@]}" -resultBundlePath "$base.xcresult" \
    -only-testing:PagefinTests/PrivateWebPolicyTests \
    -only-testing:PagefinTests/PrivateWebTests \
    -only-testing:PagefinTests/PrivateWebFaceIDTests \
    -only-testing:PagefinTests/PrivateProfileTests \
    -only-testing:PagefinTests/FaceIDPreferenceTests \
    -only-testing:PagefinTests/PINPauseTests \
    -only-testing:PagefinUITests/AppearanceTests/testSettingsSpacingChoices \
    -only-testing:PagefinUITests/PrivateWebUITests 2>&1 | tee build/xcodebuild.log
  grep -Fq 'testSettingsSpacingChoices]' build/xcodebuild.log
  grep -Fq 'testLockedWebProfilesAndBackgroundReturn]' build/xcodebuild.log
  grep -Fq 'testSharedPostReturnsToDraftAndBackgroundRetiresBothPages]' build/xcodebuild.log
  grep -Fq 'testTimedFaceIDCancellationRetryAndPINOnly]' build/xcodebuild.log
  grep -Fq 'testPromptCompletionChecksExpiryAndRollbackAcrossReopen]' build/xcodebuild.log
  grep -Fq 'testPINIsPersistentAndSecondSetupCannotReplaceIt]' build/xcodebuild.log
  grep -Fq 'testIsolatedCookiesAndImmediateScreenRemoval]' build/xcodebuild.log
  exit 0
fi
xcodebuild test "${target[@]}" -resultBundlePath "$base.xcresult" 2>&1 | tee build/xcodebuild.log
if [[ "${GITHUB_ACTIONS:-}" == true ]]; then
  xcrun simctl ui "$device" appearance dark
  xcodebuild test-without-building "${target[@]}" -resultBundlePath "$base-dark.xcresult" \
    -only-testing:PagefinUITests/AppearanceTests/testSystemContrast 2>&1 | tee build/dark-mode.log
  collect_attachments
  trap - EXIT
  # Require the real rendered backgrounds to follow both simulator settings.
  for tab in Library Tools Settings; do
    grep -Fq "Light $tab" build/screenshots/manifest.json
    grep -Fq "Dark $tab" build/screenshots/dark/manifest.json
  done
fi
