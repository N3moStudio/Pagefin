#!/bin/bash
# Package the unsigned device Release output only after the simulator job succeeds.
set -euo pipefail
cd "$(dirname "$0")/.."
app="${1:?Provide the path to the device Release Pagefin.app}"
test -d "$app"
grep -Eq '\*\* TEST (EXECUTE )?SUCCEEDED \*\*' build/xcodebuild.log
grep -Eq "Test Case .* passed \(" build/xcodebuild.log
xcrun lipo "$app/Pagefin" -verify_arch arm64
stage=$(mktemp -d)
trap 'rm -rf "$stage"' EXIT
mkdir "$stage/Payload"
ditto --norsrc --noextattr "$app" "$stage/Payload/Pagefin.app"
(cd "$stage" && /usr/bin/zip -qry -y Pagefin.ipa Payload)

python3 - "$stage/Pagefin.ipa" <<'PY'
from pathlib import Path
import hashlib
import plistlib
import re
import stat
import sys
import zipfile

source = Path(sys.argv[1])
base = "Payload/Pagefin.app/"
with zipfile.ZipFile(source) as z:
    if z.testzip() is not None:
        sys.exit("Damaged IPA archive")
    for name in z.namelist():
        if name != "Payload/" and not name.startswith(base):
            sys.exit("Unexpected entry outside the app")
        if ".." in Path(name).parts or name.endswith(".xctest/") or "XCTest" in name:
            sys.exit("Unexpected path or test content")
    info = plistlib.loads(z.read(base + "Info.plist"))
    expected = {
        "CFBundleIdentifier": "studio.n3mo.Pagefin",
        "CFBundleExecutable": "Pagefin",
        "CFBundlePackageType": "APPL",
        "CFBundleSupportedPlatforms": ["iPhoneOS"],
        "UIDeviceFamily": [1],
    }
    for key, value in expected.items():
        if info.get(key) != value:
            sys.exit(f"Unexpected {key} in device build: {info.get(key)}")
    if base + "embedded.mobileprovision" in z.namelist() or base + "_CodeSignature/CodeResources" in z.namelist():
        sys.exit("Expected an unsigned device build")
    extension = base + "PlugIns/PagefinWidgets.appex/"
    widget = plistlib.loads(z.read(extension + "Info.plist"))
    assert widget["CFBundleIdentifier"] == info["CFBundleIdentifier"] + ".widgets"
    assert widget["CFBundleVersion"] == info["CFBundleVersion"]
    assert widget["NSExtension"]["NSExtensionPointIdentifier"] == "com.apple.widgetkit-extension"
    assert z.getinfo(extension + "PagefinWidgets").file_size > 0
    assert ["pagefin"] in [e["CFBundleURLSchemes"] for e in info["CFBundleURLTypes"]]
    assert "NSFaceIDUsageDescription" not in info and info["NSSupportsLiveActivities"]
    assert len(info["UIApplicationShortcutItems"]) == 2
    share = base + "PlugIns/PagefinShare.appex/"
    ext = plistlib.loads(z.read(share + "Info.plist"))
    assert ext["CFBundleIdentifier"] == info["CFBundleIdentifier"] + ".share"
    assert ext["CFBundleVersion"] == info["CFBundleVersion"]
    assert ext["NSExtension"]["NSExtensionPointIdentifier"] == "com.apple.share-services"
    assert z.getinfo(share+"PagefinShare").file_size>0
    binary = z.getinfo(base + "Pagefin")
    if not (binary.external_attr >> 16) & stat.S_IXUSR or binary.file_size == 0:
        sys.exit("Missing executable or lost execute permission")
    version = info["CFBundleShortVersionString"]
    build = info["CFBundleVersion"]
    if not all(re.fullmatch(r"[0-9]+(?:\.[0-9]+)*", x) for x in (version, build)):
        sys.exit("Unexpected app version")
output = Path("build/ipa")
output.mkdir(parents=True, exist_ok=True)
file = output / f"Pagefin-{version}-{build}-unsigned.ipa"
data = source.read_bytes()
file.write_bytes(data)
checksum = hashlib.sha256(data).hexdigest()
file.with_suffix(".ipa.sha256").write_text(f"{checksum}  {file.name}\n")
print(f"Verified {file.name} for iPhoneOS {info.get('MinimumOSVersion')}+, arm64")
print(f"SHA-256 {checksum}")
PY
