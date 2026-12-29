#!/usr/bin/env bash
set -euo pipefail
flutter config --no-analytics
# The pinned Flutter repo has no ios/ directory. Generate the standard host only.
host="$(mktemp -d "$RUNNER_TEMP/emberdelve-ios-host.XXXXXX")"
flutter create --platforms=ios --project-name=emberdelve --org=com.tsorostudios "$host"
cp -R "$host/ios" ./ios
rm -rf "$host"
python3 - <<'PY'
from pathlib import Path
p=Path("ios/Runner.xcodeproj/project.pbxproj")
s=p.read_text()
import re
s=re.sub(r"IPHONEOS_DEPLOYMENT_TARGET = [^;]+;", "IPHONEOS_DEPLOYMENT_TARGET = 15.5;", s)
p.write_text(s)
PY
# Flutter 3.44 resolves every iOS plugin here through Swift Package Manager.
# Do not add a second CocoaPods integration to the generated host.
flutter pub get --enforce-lockfile
flutter build ios --release --no-codesign --no-pub --build-name=0.202.0 --build-number=226
mkdir -p "$IOS_OUTPUT/Payload"
cp -R build/ios/iphoneos/Runner.app "$IOS_OUTPUT/Payload/"
python3 - <<'PY'
import hashlib,json,os,plistlib,subprocess
from pathlib import Path
r=Path(os.environ["IOS_OUTPUT"]); app=r/"Payload/Runner.app"
m=plistlib.loads((app/"Info.plist").read_bytes())
assert m["CFBundleIdentifier"]=="com.tsorostudios.emberdelve",m["CFBundleIdentifier"]
assert m["CFBundleShortVersionString"]=="0.202.0"
assert m["CFBundleVersion"]=="226"
assert (app/m["CFBundleExecutable"]).is_file()
assert not (app/"_CodeSignature").exists()
(r/"ios-validation.json").write_text(json.dumps(dict(source_commit="cefc223538de4ce9e3d7cdee97dbacd3896a1f49",bundle_id=m["CFBundleIdentifier"],version=m["CFBundleShortVersionString"],build=m["CFBundleVersion"],unsigned=True,physical_device_tested=False),indent=2))
PY
(cd "$IOS_OUTPUT" && zip -qr emberdelve-0.202.0-226-unsigned.ipa Payload)
rm -rf "$IOS_OUTPUT/Payload"
shasum -a 256 "$IOS_OUTPUT/emberdelve-0.202.0-226-unsigned.ipa" > "$IOS_OUTPUT/ios.sha256"
