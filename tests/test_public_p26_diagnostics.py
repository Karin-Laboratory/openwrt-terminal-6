#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
"""Tests for private APK rootfs reproducibility diagnostics."""
import gzip
import importlib.util
import io
from pathlib import Path
import tarfile
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[1]
spec = importlib.util.spec_from_file_location(
    "public_p26_diagnostics", ROOT / "tools/build/public_p26_diagnostics.py")
diagnostics = importlib.util.module_from_spec(spec)
spec.loader.exec_module(diagnostics)


class PublicP26DiagnosticsTests(unittest.TestCase):
    def test_reports_package_checksums_and_script_archive_without_contents(self):
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            db = root / "lib/apk/db/installed"
            db.parent.mkdir(parents=True)
            db.write_text("P:base-files\nV:1\nC:Q1abcdef\n\nP:busybox\nV:2\nC:Q1fedcba\n",
                          encoding="utf-8")
            archive = root / "lib/apk/db/scripts.tar.gz"
            stream = io.BytesIO()
            with tarfile.open(fileobj=stream, mode="w") as tar:
                payload = b"public synthetic script\n"
                info = tarfile.TarInfo("base-files.post-install")
                info.size = len(payload)
                info.mtime = 0
                tar.addfile(info, io.BytesIO(payload))
            archive.write_bytes(gzip.compress(stream.getvalue(), mtime=0))

            result = diagnostics.inspect(root)
            self.assertFalse(result["generated_local_apk_key_present"])
            self.assertEqual([row["name"] for row in result["apk_installed_packages"]],
                             ["base-files", "busybox"])
            self.assertEqual(result["apk_installed_packages"][0]["checksum"], "Q1abcdef")
            self.assertEqual(result["apk_scripts_archive"]["members"][0]["sha256"],
                             diagnostics.sha256_bytes(payload))
            self.assertNotIn("public synthetic script", str(result))

    def test_rejects_generated_local_key_in_unsigned_rootfs(self):
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            (root / "lib/apk/db").mkdir(parents=True)
            (root / "lib/apk/db/installed").write_text("P:base-files\nV:1\n")
            key = root / "etc/apk/keys/public-key.pem"
            key.parent.mkdir(parents=True)
            key.write_text("synthetic public key")
            with self.assertRaisesRegex(ValueError, "UNSIGNED_LOCAL_APK_KEY_PRESENT"):
                diagnostics.inspect(root)


if __name__ == "__main__":
    unittest.main()
