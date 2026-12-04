#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
"""Synthetic tests for independent unsigned P25/P26 build receipts."""
import argparse
import hashlib
import importlib.util
import json
import os
from pathlib import Path
import subprocess
import tempfile
import unittest
import unittest.mock

ROOT = Path(__file__).resolve().parents[1]


def load(name, path):
    spec = importlib.util.spec_from_file_location(name, ROOT / path)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


create_receipt = load("public_pair_receipt", "tools/build/create_public_pair_receipt.py")
compare_receipts = load("public_pair_compare", "tools/build/compare_public_pair_receipts.py")


def fake_record(build_id="A", runner="runner-a"):
    digest_fields = ("p25_config_sha256", "bound_initramfs_sha256",
                     "initramfs_object_sha256", "kernel_image_sha256",
                     "p26_independent_receipt_sha256")
    digests = {field: ("a" if i % 2 else "b") * 64
               for i, field in enumerate(digest_fields)}
    record = {
        "schema": 1,
        "status": "UNSIGNED_PAIR_BYTE_IDENTITIES_VERIFIED",
        "build_id": build_id,
        "source_commit": "c" * 40,
        "openwrt_commit": "d" * 40,
        "openwrt_revision": "r1-5799d2da76",
        "build_input_sha256": "e" * 64,
        "input_sha256": {name: hashlib.sha256(name.encode()).hexdigest()
                          for name in compare_receipts.INPUT_FILES},
        "runner_image": "ubuntu@sha256:fixed;apt-snapshot=20261201T000000Z",
        "build_environment_sha256": "6" * 64,
        "runner_name": runner,
        "compiler_version": "14.2.0",
        "squashfs_version": "mksquashfs version 4.6.1",
        "p25_bytes": compare_receipts.P25_BYTES,
        "p26_bytes": compare_receipts.P26_BYTES,
        "pair_receipt_sha256": "1" * 64,
        "p25_sha256": "2" * 64,
        "p26_sha256": "3" * 64,
        "p25_config_sha256": digests["p25_config_sha256"],
        "bound_initramfs_sha256": digests["bound_initramfs_sha256"],
        "initramfs_object_sha256": digests["initramfs_object_sha256"],
        "kernel_image_sha256": digests["kernel_image_sha256"],
        "p26_independent_receipt_sha256": digests["p26_independent_receipt_sha256"],
        "p26_tree_entries": [
            {"path": ".", "kind": "directory", "mode": 0o755,
             "uid": 0, "gid": 0, "mtime_ns": 0, "sha256": None},
            {"path": "etc", "kind": "directory", "mode": 0o755,
             "uid": 0, "gid": 0, "mtime_ns": 0, "sha256": None},
            {"path": "etc/example", "kind": "file", "mode": 0o644,
             "uid": 0, "gid": 0, "mtime_ns": 0, "sha256": "4" * 64},
        ],
        "p26_diagnostics": {
            "schema": 1,
            "status": "UNSIGNED_P26_METADATA_DIAGNOSTICS",
            "generated_local_apk_key_present": False,
            "apk_installed_packages": [],
            "apk_scripts_archive": {"present": False, "sha256": None,
                                     "gzip_mtime": None, "members": []},
        },
        "signed": False,
        "device_writes": False,
        "public_binary": False,
    }
    _refresh_build_input(record)
    return record


def _refresh_build_input(record):
    identity = {
        "schema": 1,
        "source_commit": record["source_commit"],
        "openwrt_commit": record["openwrt_commit"],
        "openwrt_revision": record["openwrt_revision"],
        "runner_image": record["runner_image"],
        "build_environment_sha256": record["build_environment_sha256"],
        "compiler_version": record["compiler_version"],
        "squashfs_version": record["squashfs_version"],
        "source_date_epoch": "0",
        "kbuild_build_timestamp": "Thu Jan  1 00:00:00 UTC 1970",
        "kbuild_build_user": "openwrt",
        "kbuild_build_host": "reproducible",
        "input_sha256": record["input_sha256"],
    }
    record["build_input_sha256"] = hashlib.sha256(
        json.dumps(identity, sort_keys=True, separators=(",", ":")).encode()
    ).hexdigest()


class PairReceiptTests(unittest.TestCase):
    def test_public_build_explicitly_disables_both_package_signing_modes(self):
        script = (ROOT / "scripts/build-public-rc-pair.sh").read_text()
        config = script.split('cat > "$work/openwrt/.config" <<\'EOF\'\n', 1)[1].split("\nEOF\n", 1)[0]
        self.assertIn("# CONFIG_SIGNED_PACKAGES is not set", config)
        self.assertIn("# CONFIG_SIGN_EACH_PACKAGE is not set", config)

    def test_readonly_workspace_python_syntax_check_does_not_write_bytecode(self):
        script = (ROOT / "scripts/build-public-rc-pair.sh").read_text()
        self.assertIn('compile(p.read_text(encoding="utf-8"), str(p), "exec")', script)
        self.assertNotIn("python3 -m py_compile", script)

    def test_pinned_linux_source_clone_retries_without_changing_identity(self):
        script = (ROOT / "scripts/manufacture-public-openwrt-p25-from-debian14.sh").read_text()
        self.assertIn('if src.count(clone_block) != 1:', script)
        self.assertIn('src = src.replace(clone_block, retry_clone_block)', script)
        self.assertIn('for attempt in 1 2 3 4 5;', script)
        self.assertIn('sleep $((attempt * 15))', script)
        self.assertIn('https://github.com/gregkh/linux.git', script)
        self.assertIn('https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git', script)
        self.assertIn("PUBLIC_PAIR_BLOCKED_LINUX_SOURCE_CLONE", script)

    def test_build_entry_rejects_private_reference_inputs(self):
        for variable in (
            "SBAT6_P25_BOOT_V2_CONFIG",
            "SBAT6_P25_DTB_SECTION_PREFIX",
            "SBAT6_P25_REFERENCE_AUDIT",
        ):
            with self.subTest(variable=variable):
                result = subprocess.run(
                    ["bash", "scripts/build-public-rc-pair.sh"], cwd=ROOT,
                    env={**os.environ, variable: "/private/input"},
                    text=True, capture_output=True, check=False,
                )
                self.assertEqual(result.returncode, 1)
                self.assertIn("PUBLIC_PAIR_BLOCKED_PRIVATE_REFERENCE_INPUT",
                              result.stderr)

    def test_accepts_exact_independent_unsigned_pair(self):
        a = fake_record("A", "runner-a")
        b = fake_record("B", "runner-b")
        result = compare_receipts.compare(a, b)
        self.assertEqual(result["status"],
                         "INDEPENDENT_UNSIGNED_PAIR_REPRODUCIBILITY_PASS")
        self.assertFalse(result["artifact_uploaded"])
        self.assertFalse(result["signed"])

    def test_p25_and_p26_hashes_must_match(self):
        a = fake_record("A", "runner-a")
        b = fake_record("B", "runner-b")
        b["p26_sha256"] = "9" * 64
        result = compare_receipts.compare(a, b)
        self.assertEqual(result["status"],
                         "INDEPENDENT_UNSIGNED_PAIR_REPRODUCIBILITY_FAIL")
        self.assertIn("p26_sha256", result["differing_fields"])

    def test_all_build_inputs_and_runner_image_must_match(self):
        a = fake_record("A", "runner-a")
        b = fake_record("B", "runner-b")
        b["input_sha256"]["config/source-catalog.json"] = "9" * 64
        b["runner_image"] = "ubuntu@sha256:other;apt-snapshot=20261201T000000Z"
        b["build_environment_sha256"] = "7" * 64
        _refresh_build_input(b)
        result = compare_receipts.compare(a, b)
        self.assertIn("input_sha256", result["differing_fields"])
        self.assertIn("runner_image", result["differing_fields"])

    def test_same_runner_is_not_independent(self):
        result = compare_receipts.compare(fake_record("A", "same"),
                                          fake_record("B", "same"))
        self.assertIn("runner_name_not_independent", result["differing_fields"])

    def test_content_difference_reports_exact_public_rootfs_path(self):
        a = fake_record("A", "runner-a")
        b = fake_record("B", "runner-b")
        b["p26_tree_entries"][-1]["sha256"] = "5" * 64
        result = compare_receipts.compare(a, b)
        self.assertIn("p26_tree_entries", result["differing_fields"])
        self.assertEqual(result["p26_tree_difference_count"], 1)
        self.assertEqual(result["p26_tree_differences"][0]["path"],
                         "etc/example")
        self.assertEqual(result["p26_tree_differences"][0]["changed"],
                         ["sha256"])

    def test_p26_tree_mtime_only_drift_is_diagnostic_not_repro_failure(self):
        a = fake_record("A", "runner-a")
        b = fake_record("B", "runner-b")
        b["p26_tree_entries"][-1]["mtime_ns"] = 123456789
        result = compare_receipts.compare(a, b)
        self.assertEqual(result["status"],
                         "INDEPENDENT_UNSIGNED_PAIR_REPRODUCIBILITY_PASS")
        self.assertNotIn("p26_tree_entries", result["differing_fields"])
        self.assertEqual(result["p26_tree_difference_count"], 0)
        self.assertEqual(result["p26_tree_mtime_only_difference_count"], 1)
        self.assertEqual(result["p26_tree_mtime_only_difference_paths"],
                         ["etc/example"])

    def test_rejects_signed_or_written_receipt(self):
        record = fake_record()
        record["signed"] = True
        with self.assertRaisesRegex(ValueError, "RECEIPT_SAFETY_FLAGS"):
            compare_receipts.decode(json.dumps(record), "A")

    def test_rejects_wrong_partition_size(self):
        record = fake_record()
        record["p25_bytes"] -= 1
        with self.assertRaisesRegex(ValueError, "P25_SIZE"):
            compare_receipts.decode(json.dumps(record), "A")

    def test_create_receipt_checks_real_pair_bytes_and_manifest(self):
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            p25, p26 = root / "p25.img", root / "p26.img"
            with p25.open("wb") as stream:
                stream.truncate(create_receipt.P25_BYTES)
            with p26.open("wb") as stream:
                stream.truncate(create_receipt.P26_BYTES)
            pair = {
                "schema": 1,
                "status": create_receipt.PAIR_STATUS,
                "signed": False,
                "device_writes": False,
                "public_binary": False,
            }
            for field in create_receipt.DIGEST_FIELDS:
                pair[field] = hashlib.sha256(field.encode()).hexdigest()
            pair["p25_sha256"] = create_receipt.sha256(p25)
            pair["p26_sha256"] = create_receipt.sha256(p26)
            pair_path = root / "pair.json"
            pair_path.write_text(json.dumps(pair), encoding="utf-8")
            tree_path = root / "tree.json"
            tree_path.write_text(json.dumps([
                {"path": ".", "kind": "directory", "mode": 0o755,
                 "uid": 0, "gid": 0, "mtime_ns": 0, "sha256": None}
            ]), encoding="utf-8")
            args = argparse.Namespace(
                pair_receipt=str(pair_path), p26_tree_manifest=str(tree_path),
                p25=str(p25), p26=str(p26),
                source_commit=subprocess.check_output(
                    ["git", "rev-parse", "HEAD"], cwd=ROOT, text=True).strip(),
                openwrt_commit="d" * 40,
                openwrt_revision="r1-5799d2da76",
                build_id="A", runner_name="runner-a",
                runner_image="ubuntu@sha256:fixed;apt-snapshot=20261201T000000Z",
                compiler_version="14.2.0", squashfs_version="squashfs 4.6.1",
                p26_diagnostics=str(root / "diagnostics.json"),
                repo_root=str(ROOT),
            )
            (root / "diagnostics.json").write_text(json.dumps({
                "schema": 1,
                "status": "UNSIGNED_P26_METADATA_DIAGNOSTICS",
                "generated_local_apk_key_present": False,
                "apk_installed_packages": [],
                "apk_scripts_archive": {"present": False, "sha256": None,
                                         "gzip_mtime": None, "members": []},
            }), encoding="utf-8")
            with unittest.mock.patch.dict(os.environ, {"AIR6_BUILD_ENV_SHA256": "6" * 64}):
                result = create_receipt.create(args)
            self.assertEqual(result["p25_bytes"], create_receipt.P25_BYTES)
            self.assertEqual(result["p26_bytes"], create_receipt.P26_BYTES)
            self.assertEqual(result["p25_sha256"], create_receipt.sha256(p25))
            self.assertEqual(len(result["build_input_sha256"]), 64)
            self.assertFalse(result["public_binary"])


if __name__ == "__main__":
    unittest.main()
