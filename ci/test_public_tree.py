from pathlib import Path
import unittest

import check_public_tree


class PublicTreeTests(unittest.TestCase):
    def test_builder_and_ciphertext_are_allowed(self):
        check_public_tree.check_paths(
            [*check_public_tree.FIXED, "payload/source.zip.cms.part-000"])

    def test_source_listing_and_signing_files_are_rejected(self):
        for path in (
            "lib/game/game.dart", "scripts/game.gd", "project.godot",
            "assets/levels/level.txt", "store/PLAY_STORE_LISTING.md",
            "docs/store/play-listing.md", "HANDOFF.md",
            "android/signing/upload.keystore", "android/key.properties",
            "ci/upload-private.pem", ".github/workflows/ci.yml",
        ):
            with self.subTest(path=path), self.assertRaises(AssertionError):
                check_public_tree.check_paths([path])

    def test_payload_names_must_be_exact(self):
        for path in (
            "payload/source.zip", "payload/source.zip.cms",
            "payload/source.zip.cms.part-0", "payload/../source.zip.cms.part-000",
            "/payload/source.zip.cms.part-000", "payload/source.zip.cms.part-000.py",
        ):
            with self.subTest(path=path), self.assertRaises(AssertionError):
                check_public_tree.check_paths([path])

    def test_signed_build_uses_push_not_pull_request_events(self):
        workflow = (Path(__file__).resolve().parent.parent /
                    ".github/workflows/private-source-build.yml").read_text()
        self.assertIn('branches: ["main", "build/**"]', workflow)
        self.assertNotIn("pull_request:", workflow)
        self.assertNotIn("pull_request_target:", workflow)
        self.assertNotIn("deploy-pages", workflow)
        self.assertNotIn("git push", workflow)


if __name__ == "__main__":
    unittest.main()
