#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
"""Tests for the fixed public RC build environment fingerprint."""
import importlib.util
import json
from pathlib import Path
import unittest

ROOT = Path(__file__).resolve().parents[1]
spec = importlib.util.spec_from_file_location(
    "public_rc_environment",
    ROOT / "tools/build/fingerprint_public_rc_environment.py",
)
fingerprint_module = importlib.util.module_from_spec(spec)
spec.loader.exec_module(fingerprint_module)


class PublicRcBuildEnvironmentTests(unittest.TestCase):
    def test_snapshot_bootstrap_retries_transient_fetch_failures(self):
        script = (ROOT / "scripts/setup-public-rc-build-environment.sh").read_text()
        self.assertGreaterEqual(script.count("Acquire::Retries=5"), 5)
        self.assertIn("immutable snapshot service can transiently return CDN 5xx", script)

    def test_locked_environment_fingerprint_is_stable(self):
        lock = ROOT / "config/public-rc-build-environment.json"
        first = fingerprint_module.fingerprint(lock)
        second = fingerprint_module.fingerprint(lock)
        self.assertEqual(first, second)
        self.assertEqual(first["lock_sha256"], fingerprint_module.sha256(lock))
        self.assertEqual(len(first["environment_sha256"]), 64)
        self.assertGreater(first["installed_package_count"], 0)

    def test_lock_pins_snapshot_and_base_image(self):
        lock = json.loads((ROOT / "config/public-rc-build-environment.json").read_text())
        self.assertEqual(lock["apt_snapshot"], "20261201T000000Z")
        self.assertRegex(lock["oci_base_image"], r"@sha256:[0-9a-f]{64}$")
        self.assertRegex(lock["bootstrap_ca"]["deb_sha256"], r"^[0-9a-f]{64}$")
        self.assertRegex(lock["bootstrap_ca"]["root_certificate_sha256"], r"^[0-9a-f]{64}$")
        self.assertEqual(set(lock["inrelease_sha256"]),
                         {"noble", "noble-security", "noble-updates"})


if __name__ == "__main__":
    unittest.main()
