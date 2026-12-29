#!/usr/bin/env bash
# Transport only: never prints or uploads signing material or plaintext source.
set -euo pipefail
umask 077
stage() { printf '%s\n' "$1" > "$RUNNER_TEMP/ios-stage"; }
stage "restore transport key"
mkdir -p "$SECURE"
python3 - <<'PY'
import os, base64
from pathlib import Path
p=Path(os.environ["SECURE"])
for name, file in (("UPLOAD_KEYSTORE_B64", "upload.keystore"), ("KEY_PROPERTIES_B64", "key.properties")):
    assert os.environ[name]
    (p/file).write_bytes(base64.b64decode(os.environ[name]))
PY
unset UPLOAD_KEYSTORE_B64 KEY_PROPERTIES_B64
python3 - <<'PY'
import os
from pathlib import Path
p = Path(os.environ["SECURE"])
props = {}
for line in (p/"key.properties").read_text().splitlines():
    if line.strip() and not line.lstrip().startswith(("#", "!")):
        key, value = line.split("=", 1)
        props[key.strip()] = value.strip()
for field, filename in (("storePassword", "store-pass"), ("keyAlias", "alias")):
    assert props[field]
    (p/filename).write_text(props[field])
(p/"key-pass").write_text(props.get("keyPassword") or props["storePassword"])
PY
KEY_ALIAS="$(cat "$SECURE/alias")"
stage "verify transport certificate and ciphertext"
keytool -exportcert -keystore "$SECURE/upload.keystore" -storepass:file "$SECURE/store-pass" \
  -alias "$KEY_ALIAS" -file "$SECURE/upload-cert.der"
ACTUAL="$(openssl x509 -inform DER -in "$SECURE/upload-cert.der" -noout -fingerprint -sha256 | cut -d= -f2 | tr -d ':' | tr 'A-F' 'a-f')"
test "$ACTUAL" = "286c4760f1801269550fe40658e6255c96107713690d0e4353cbe76bccee8ffd"
python3 - <<'PY'
import hashlib, json, os, re
from pathlib import Path
m=json.loads(Path("ios-build.json").read_text())
assert m["schema"] == 1 and re.fullmatch("[0-9a-f]{40}", m["source_commit"])
h=hashlib.sha256()
with (Path(os.environ["SECURE"])/"source.cms").open("wb") as out:
    for i,x in enumerate(m["parts"]):
        assert x["file"] == f"source.cms.part-{i:03d}"
        b=(Path("payload")/x["file"]).read_bytes()
        assert len(b)==x["bytes"] and hashlib.sha256(b).hexdigest()==x["sha256"]
        h.update(b);out.write(b)
assert h.hexdigest()==m["encrypted_sha256"]
PY
keytool -importkeystore -noprompt -srckeystore "$SECURE/upload.keystore" \
  -srcstorepass:file "$SECURE/store-pass" -srckeypass:file "$SECURE/key-pass" -srcalias "$KEY_ALIAS" \
  -destkeystore "$SECURE/upload.p12" -deststoretype PKCS12 -deststorepass:file "$SECURE/store-pass" \
  -destkeypass:file "$SECURE/store-pass"
openssl pkcs12 -in "$SECURE/upload.p12" -passin file:"$SECURE/store-pass" -nocerts -nodes -out "$SECURE/upload-private.pem"
openssl cms -decrypt -binary -inform DER -in "$SECURE/source.cms" \
  -recip ci/upload-cert.pem -inkey "$SECURE/upload-private.pem" -out "$SECURE/envelope.zip"
rm -f "$SECURE/upload-private.pem" "$SECURE/upload.p12" "$SECURE/upload.keystore" \
  "$SECURE/key.properties" "$SECURE/store-pass" "$SECURE/key-pass" "$SECURE/alias" "$SECURE/source.cms"
stage "extract private build inputs"
python3 - <<'PY'
import os, stat, zipfile
from pathlib import Path, PurePosixPath
r=Path(os.environ["SECURE"])
with zipfile.ZipFile(r/"envelope.zip") as z:
    assert set(z.namelist()) == {"source.zip", "build-task.sh"}
    z.extractall(r)
with zipfile.ZipFile(r/"source.zip") as z:
    seen=set()
    for i in z.infolist():
        p=PurePosixPath(i.filename)
        assert not p.is_absolute() and ".." not in p.parts and "\\" not in i.filename
        assert stat.S_IFMT(i.external_attr >> 16) != stat.S_IFLNK
        if i.is_dir(): continue
        rel=PurePosixPath(*p.parts[1:])
        assert rel.parts and rel.as_posix() not in seen
        seen.add(rel.as_posix())
        dest=r/"source"/rel
        dest.parent.mkdir(parents=True,exist_ok=True)
        dest.write_bytes(z.read(i))
        dest.chmod(0o700 if (i.external_attr >> 16) & 0o111 else 0o600)
(r/"build-task.sh").chmod(0o700)
PY
rm -f "$SECURE/envelope.zip" "$SECURE/source.zip"
stage "build unsigned iOS app"
cd "$SECURE/source"
cp "$SECURE/build-task.sh" "$IOS_OUTPUT/build-task.sh"
stage "build complete"
