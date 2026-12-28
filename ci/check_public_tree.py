#!/usr/bin/env python3
"""Reject accidental plaintext mirrors before loading signing secrets."""
from pathlib import PurePosixPath
import re
import subprocess

FIXED = {
    ".github/workflows/private-source-build.yml", ".gitignore", "README.md",
    "build.json", "ci/upload-cert.pem", "ci/build-private.sh", "ci/install-godot.sh",
    "ci/payload.py", "ci/test_payload.py", "ci/check_public_tree.py",
    "ci/test_public_tree.py",
}


def check_paths(files):
    for file in files:
        assert file in FIXED or re.fullmatch(r"payload/source\.zip\.cms\.part-\d{3}", file), \
            "Unexpected public tracked file; review privately before pushing"
        assert ".." not in PurePosixPath(file).parts


def main():
    files = subprocess.check_output(["git", "ls-files", "-z"]).decode().split("\0")
    check_paths(filter(None, files))
    print("PASS: public tracked tree contains builder files and ciphertext only")


if __name__ == "__main__":
    main()
