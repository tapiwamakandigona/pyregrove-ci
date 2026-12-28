import hashlib
import json
import os
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch
import zipfile
import payload

PIN = "a" * 64
PACKAGE = "com.tsorostudios.pyregrove"


class PayloadBoundaryTests(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.before = Path.cwd()
        os.chdir(self.tmp.name)
        self.env = patch.dict(os.environ, EXPECTED_CERT_SHA256=PIN, EXPECTED_PACKAGE=PACKAGE)
        self.env.start()
        self.manifest = {
            "schema": 1, "source_commit": "b" * 40, "package": PACKAGE,
            "version": "2.4.0", "version_code": 241, "upload_cert_sha256": PIN,
            "encrypted_sha256": hashlib.sha256(b"FAKE CIPHERTEXT").hexdigest(),
            "parts": [{"file": "source.zip.cms.part-000", "bytes": 15,
                       "sha256": hashlib.sha256(b"FAKE CIPHERTEXT").hexdigest()}],
        }
        Path("build.json").write_text(json.dumps(self.manifest))

    def tearDown(self):
        self.env.stop()
        os.chdir(self.before)
        self.tmp.cleanup()

    def fixture_zip(self, extra=None):
        with zipfile.ZipFile("fixture.zip", "w") as z:
            for name in payload.FILES:
                value = "FAKE resource"
                if name == "export_presets.cfg":
                    value = f'package/unique_name="{PACKAGE}"\nversion/name="2.4.0"\nversion/code=241\n'
                z.writestr(name, value)
            if extra:
                z.writestr(extra, "FAKE private content")

    def test_valid_game_only_archive(self):
        self.fixture_zip()
        payload.extract("fixture.zip", "game")
        self.assertTrue(Path("game/project.godot").is_file())

    def test_listing_and_path_traversal_are_rejected(self):
        for index, extra in enumerate(("store/listing.md", "../escape", "/absolute", "scripts/../secret",
                                       "scripts/key.keystore", "scripts\\escape")):
            with self.subTest(extra=extra):
                self.fixture_zip(extra)
                with self.assertRaises(AssertionError):
                    payload.extract("fixture.zip", f"game-{index}")

    def test_encrypted_chunk_integrity(self):
        Path("payload").mkdir()
        p = Path("payload/source.zip.cms.part-000")
        p.write_bytes(b"FAKE CIPHERTEXT")
        self.manifest["parts"][0]["bytes"] = len(p.read_bytes())
        Path("build.json").write_text(json.dumps(self.manifest))
        payload.assemble("combined")
        self.assertEqual(Path("combined").read_bytes(), b"FAKE CIPHERTEXT")
        p.write_bytes(b"CHANGED")
        with self.assertRaises(AssertionError):
            payload.assemble("rejected")

    def test_wrong_identity_is_rejected(self):
        self.manifest["package"] = "not.the.live.package"
        Path("build.json").write_text(json.dumps(self.manifest))
        with self.assertRaises(AssertionError):
            payload.metadata()


if __name__ == "__main__":
    unittest.main()
