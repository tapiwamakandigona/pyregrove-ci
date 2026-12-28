#!/usr/bin/env bash
# All output from this file stays in a temporary private log, never an artifact.
set -euo pipefail
umask 077
ROOT="$PWD"
SECURE="$(mktemp -d "$RUNNER_TEMP/pyregrove.XXXXXX")"
export SECURE
trap 'rm -rf "$SECURE"' EXIT
stage() { printf '%s\n' "$1" > "$RUNNER_TEMP/pyregrove-stage"; }
stage "restore existing signing secrets"
test -n "$UPLOAD_KEYSTORE_B64" && test -n "$KEY_PROPERTIES_B64"
printf '%s' "$UPLOAD_KEYSTORE_B64" | base64 -d > "$SECURE/upload.keystore"
printf '%s' "$KEY_PROPERTIES_B64" | base64 -d > "$SECURE/key.properties"
unset UPLOAD_KEYSTORE_B64 KEY_PROPERTIES_B64
python3 - <<'PY'
import os
from pathlib import Path
root = Path(os.environ["SECURE"])
props = {}
for line in (root/"key.properties").read_text().splitlines():
    if line.strip() and not line.lstrip().startswith(("#", "!")):
        key, value = line.split("=", 1)
        props[key.strip()] = value.strip()
for field, filename in (("storePassword", "store-pass"), ("keyAlias", "alias")):
    value = props[field]
    assert value
    (root/filename).write_text(value)
(root/"key-pass").write_text(props.get("keyPassword") or props["storePassword"])
PY
KEY_ALIAS="$(cat "$SECURE/alias")"
stage "check existing upload key certificate"
keytool -exportcert -keystore "$SECURE/upload.keystore" -storepass:file "$SECURE/store-pass" \
  -alias "$KEY_ALIAS" -file "$SECURE/upload-cert.der"
ACTUAL="$(openssl x509 -inform DER -in "$SECURE/upload-cert.der" -noout -fingerprint -sha256 | cut -d= -f2 | tr -d ':' | tr 'A-F' 'a-f')"
test "$ACTUAL" = "$EXPECTED_CERT_SHA256"
CERT="$(openssl x509 -in ci/upload-cert.pem -noout -fingerprint -sha256 | cut -d= -f2 | tr -d ':' | tr 'A-F' 'a-f')"
test "$CERT" = "$EXPECTED_CERT_SHA256"
stage "verify and decrypt build payload"
python3 ci/payload.py assemble "$SECURE/source.cms"
# Convert either JKS or PKCS12 using the existing secret; no new signing key is generated.
keytool -importkeystore -noprompt -srckeystore "$SECURE/upload.keystore" \
  -srcstorepass:file "$SECURE/store-pass" -srckeypass:file "$SECURE/key-pass" -srcalias "$KEY_ALIAS" \
  -destkeystore "$SECURE/upload.p12" -deststoretype PKCS12 -deststorepass:file "$SECURE/store-pass" \
  -destkeypass:file "$SECURE/store-pass"
openssl pkcs12 -in "$SECURE/upload.p12" -passin file:"$SECURE/store-pass" -nocerts -nodes -out "$SECURE/upload-private.pem"
openssl cms -decrypt -binary -inform DER -in "$SECURE/source.cms" \
  -recip ci/upload-cert.pem -inkey "$SECURE/upload-private.pem" -out "$SECURE/source.zip"
rm -f "$SECURE/upload-private.pem" "$SECURE/upload.p12" "$SECURE/source.cms"
python3 ci/payload.py extract "$SECURE/source.zip" "$SECURE/source"
export EXPECTED_CODE="$(python3 -c 'import json; print(json.load(open("build.json"))["version_code"])')"
VERSION="$(python3 -c 'import json; print(json.load(open("build.json"))["version"])')"
SLUG="pyregrove-$VERSION-$EXPECTED_CODE"
export XDG_DATA_HOME="$SECURE/test-data"
mkdir -p "$XDG_DATA_HOME/godot"
ln -s "$HOME/.local/share/godot/export_templates" "$XDG_DATA_HOME/godot/export_templates"
cd "$SECURE/source"
stage "Godot import"
godot --headless --path . --import
stage "Compatibility self-tests at 960x432 and 1280x720"
for size in 960x432 1280x720; do
  timeout 600 xvfb-run -a godot --path . --rendering-method gl_compatibility \
    --resolution "$size" --audio-driver Dummy -- --selftest > "$SECURE/selftest-$size.log" 2>&1
  ! grep -q '^SCRIPT ERROR:' "$SECURE/selftest-$size.log"
  grep -q '^SELFTEST' "$SECURE/selftest-$size.log"
done
stage "export Android App Bundle"
mkdir -p android/build out
unzip -q "$HOME/.local/share/godot/export_templates/4.8.stable/android_source.zip" -d android/build
godot --version > android/.build_version
chmod +x android/build/gradlew
# Export unsigned first; jarsigner below supports distinct store and key passwords.
python3 - <<'PY'
from pathlib import Path
p=Path("export_presets.cfg")
s=p.read_text()
assert s.count("package/signed=true") == 1
p.write_text(s.replace("package/signed=true", "package/signed=false"))
PY
godot --headless --path . --export-release Android "$PWD/out/export.aab"
python3 - <<'PY'
import zipfile,re
with zipfile.ZipFile("out/export.aab") as src, zipfile.ZipFile("out/unsigned.aab","w") as dst:
    for item in src.infolist():
        if not re.fullmatch(r"META-INF/(MANIFEST\.MF|[^/]+\.(SF|RSA|DSA|EC))",item.filename,re.I):
            dst.writestr(item,src.read(item))
PY
stage "sign and validate final AAB"
jarsigner -keystore "$SECURE/upload.keystore" -storepass:file "$SECURE/store-pass" \
  -keypass:file "$SECURE/key-pass" -digestalg SHA-256 -sigalg SHA256withRSA \
  -signedjar "out/$SLUG.aab" out/unsigned.aab "$KEY_ALIAS"
export BUNDLETOOL="$RUNNER_TEMP/bundletool.jar"
python3 tools/release_validate.py "out/$SLUG.aab"
stage "build universal APK and verify upload certificate"
java -jar "$BUNDLETOOL" build-apks --bundle="out/$SLUG.aab" --output="$SECURE/game.apks" \
  --mode=universal --ks="$SECURE/upload.keystore" --ks-pass=file:"$SECURE/store-pass" \
  --key-pass=file:"$SECURE/key-pass" --ks-key-alias="$KEY_ALIAS"
unzip -p "$SECURE/game.apks" universal.apk > "out/$SLUG.apk"
APKSIGNER="$ANDROID_HOME/build-tools/36.1.0/apksigner"
"$APKSIGNER" verify --verbose --print-certs "out/$SLUG.apk" > "$SECURE/apk-cert.txt"
python3 - <<'PY'
import os,re,json
from pathlib import Path
text=(Path(os.environ["SECURE"])/"apk-cert.txt").read_text()
found=re.findall(r"Signer #\d+ certificate SHA-256 digest: ([0-9a-fA-F]+)",text)
assert found == [os.environ["EXPECTED_CERT_SHA256"]], "APK upload certificate mismatch"
report_path=next(Path("out").glob("*.validation.json"))
report=json.loads(report_path.read_text())
report["apk_upload_sha256"]=found[0]
report["apk_signature_verified"]=True
report_path.write_text(json.dumps(report,indent=2)+"\n")
PY
stage "publish allowlisted signed deliverables"
mkdir -p "$ROOT/deliverables"
cp "out/$SLUG.apk" "out/$SLUG.aab" "out/$SLUG.validation.json" "$ROOT/deliverables/"
cd "$ROOT/deliverables"
sha256sum "$SLUG.apk" "$SLUG.aab" > "$SLUG.sha256"
stage "all checks passed"
