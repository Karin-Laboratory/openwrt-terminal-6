#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
"""Create a small, non-binary receipt for an independently built P25/P26 pair."""
import argparse
import hashlib
import json
import os
from pathlib import Path
import re
import subprocess
import sys

P25_BYTES = 33_554_432
P26_BYTES = 134_217_728
PAIR_STATUS = "UNSIGNED_PAIR_BYTE_IDENTITIES_VERIFIED"
DIGEST_FIELDS = (
    "p25_sha256", "p26_sha256", "p25_config_sha256",
    "bound_initramfs_sha256", "initramfs_object_sha256",
    "kernel_image_sha256", "p26_independent_receipt_sha256",
)


def sha256(path: Path) -> str:
    digest = hashlib.sha256()
    with path.open("rb") as stream:
        for block in iter(lambda: stream.read(1024 * 1024), b""):
            digest.update(block)
    return digest.hexdigest()


def fail(condition: bool, reason: str) -> None:
    if not condition:
        raise ValueError(reason)


def create(args) -> dict:
    p25 = Path(args.p25)
    p26 = Path(args.p26)
    pair_path = Path(args.pair_receipt)
    pair = json.loads(pair_path.read_text(encoding="utf-8"))
    fail(pair.get("schema") == 1 and pair.get("status") == PAIR_STATUS,
         "PAIR_RECEIPT_STATUS")
    fail(pair.get("signed") is False and pair.get("device_writes") is False
         and pair.get("public_binary") is False, "PAIR_SAFETY_FLAGS")
    fail(p25.is_file() and p25.stat().st_size == P25_BYTES, "P25_SIZE")
    fail(p26.is_file() and p26.stat().st_size == P26_BYTES, "P26_SIZE")
    hashes = {"p25_sha256": sha256(p25), "p26_sha256": sha256(p26)}
    for field in DIGEST_FIELDS:
        value = hashes.get(field, pair.get(field))
        fail(isinstance(value, str) and re.fullmatch(r"[0-9a-f]{64}", value),
             "PAIR_DIGEST_" + field.upper())
        hashes[field] = value
    fail(pair["p25_sha256"] == hashes["p25_sha256"], "P25_PAIR_RECEIPT_IDENTITY")
    fail(pair["p26_sha256"] == hashes["p26_sha256"], "P26_PAIR_RECEIPT_IDENTITY")
    fail(re.fullmatch(r"[0-9a-f]{40}", args.source_commit) is not None,
         "SOURCE_COMMIT")
    fail(re.fullmatch(r"[0-9a-f]{40}", args.openwrt_commit) is not None,
         "OPENWRT_COMMIT")
    fail(isinstance(args.openwrt_revision, str)
         and re.fullmatch(r"[A-Za-z0-9.+_-]{1,64}", args.openwrt_revision),
         "OPENWRT_REVISION")
    fail(args.build_id in {"A", "B"}, "BUILD_ID")
    for name, value in (("runner_name", args.runner_name),
                        ("runner_image", args.runner_image),
                        ("compiler_version", args.compiler_version),
                        ("squashfs_version", args.squashfs_version)):
        fail(isinstance(value, str) and 0 < len(value) <= 256
             and "\n" not in value and "\r" not in value,
             name.upper())

    root = Path(args.repo_root)
    actual_commit = subprocess.check_output(
        ["git", "rev-parse", "HEAD"], cwd=root, text=True
    ).strip()
    fail(actual_commit == args.source_commit, "CHECKOUT_COMMIT")
    tracked_inputs = (
        "config/source-catalog.json", "config/feeds.lock",
        "config/public-rc-build-environment.json",
        ".github/workflows/public-rc-pair-build-runner.yml",
        "docker/public-rc-build/Dockerfile",
        "scripts/setup-public-rc-build-environment.sh",
        "scripts/build-public-rc-pair.sh",
        "scripts/manufacture-public-openwrt-p25-from-debian14.sh",
        "patches/public-rc/0001-base-files-install-apk-key-only-for-signed-packages.patch",
        "tools/boot/pack_p25_unsigned_v2.py",
        "tools/build/pack_p26_rootfs.py",
        "tools/build/verify_p26_independent.py",
        "tools/build/verify_unsigned_pair.py",
        "tools/build/repro_buckets.py",
        "tools/build/public_p26_diagnostics.py",
        "tools/build/fingerprint_public_rc_environment.py",
        "tools/build/create_public_pair_receipt.py",
    )
    input_files = {name: sha256(root / name) for name in tracked_inputs}
    tree_manifest_path = Path(args.p26_tree_manifest)
    tree_entries = json.loads(tree_manifest_path.read_text(encoding="utf-8"))
    fail(isinstance(tree_entries, list) and len(tree_entries) <= 100_000,
         "P26_TREE_MANIFEST_SCHEMA")
    previous = None
    for row in tree_entries:
        fail(isinstance(row, dict) and set(row) ==
             {"path", "kind", "mode", "uid", "gid", "mtime_ns", "sha256"},
             "P26_TREE_ENTRY_SCHEMA")
        path = row["path"]
        fail(isinstance(path, str) and path and "\n" not in path
             and "\r" not in path and not path.startswith("/")
             and ".." not in Path(path).parts,
             "P26_TREE_PATH")
        fail(previous is None or previous < path, "P26_TREE_ORDER")
        previous = path
        fail(row["kind"] in {"file", "directory", "symlink"},
             "P26_TREE_KIND")
        for field in ("mode", "uid", "gid", "mtime_ns"):
            fail(type(row[field]) is int and row[field] >= 0,
                 "P26_TREE_" + field.upper())
        digest = row["sha256"]
        if row["kind"] == "directory":
            fail(digest is None, "P26_TREE_DIRECTORY_DIGEST")
        else:
            fail(isinstance(digest, str)
                 and re.fullmatch(r"[0-9a-f]{64}", digest) is not None,
                 "P26_TREE_ENTRY_DIGEST")
    fail(re.fullmatch(r"[0-9a-f]{64}",
                      os.environ.get("AIR6_BUILD_ENV_SHA256", ""))
         is not None, "BUILD_ENVIRONMENT_SHA256")
    build_environment_sha256 = os.environ["AIR6_BUILD_ENV_SHA256"]
    input_identity = {
        "schema": 1,
        "source_commit": args.source_commit,
        "openwrt_commit": args.openwrt_commit,
        "openwrt_revision": args.openwrt_revision,
        "runner_image": args.runner_image,
        "build_environment_sha256": build_environment_sha256,
        "compiler_version": args.compiler_version,
        "squashfs_version": args.squashfs_version,
        "source_date_epoch": "0",
        "kbuild_build_timestamp": "Thu Jan  1 00:00:00 UTC 1970",
        "kbuild_build_user": "openwrt",
        "kbuild_build_host": "reproducible",
        "input_sha256": input_files,
    }
    diagnostics_path = Path(args.p26_diagnostics)
    diagnostics = json.loads(diagnostics_path.read_text(encoding="utf-8"))
    fail(diagnostics.get("schema") == 1 and
         diagnostics.get("status") == "UNSIGNED_P26_METADATA_DIAGNOSTICS",
         "P26_DIAGNOSTICS_SCHEMA")
    fail(diagnostics.get("generated_local_apk_key_present") is False,
         "P26_LOCAL_APK_KEY_PRESENT")
    input_bytes = json.dumps(input_identity, sort_keys=True, separators=(",", ":")).encode()
    receipt = {
        "schema": 1,
        "status": PAIR_STATUS,
        "build_id": args.build_id,
        "source_commit": args.source_commit,
        "openwrt_commit": args.openwrt_commit,
        "openwrt_revision": args.openwrt_revision,
        "build_input_sha256": hashlib.sha256(input_bytes).hexdigest(),
        "input_sha256": input_files,
        "runner_image": args.runner_image,
        "build_environment_sha256": build_environment_sha256,
        "runner_name": args.runner_name,
        "compiler_version": args.compiler_version,
        "squashfs_version": args.squashfs_version,
        "p25_bytes": P25_BYTES,
        "p26_bytes": P26_BYTES,
        "pair_receipt_sha256": sha256(pair_path),
        "p26_tree_entries": tree_entries,
        "p26_diagnostics": diagnostics,
        **hashes,
        "signed": False,
        "device_writes": False,
        "public_binary": False,
    }
    return receipt


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--pair-receipt", required=True)
    parser.add_argument("--p26-tree-manifest", required=True)
    parser.add_argument("--p25", required=True)
    parser.add_argument("--p26", required=True)
    parser.add_argument("--source-commit", required=True)
    parser.add_argument("--openwrt-commit", required=True)
    parser.add_argument("--openwrt-revision", required=True)
    parser.add_argument("--build-id", required=True)
    parser.add_argument("--runner-name", required=True)
    parser.add_argument("--runner-image", required=True)
    parser.add_argument("--compiler-version", required=True)
    parser.add_argument("--squashfs-version", required=True)
    parser.add_argument("--p26-diagnostics", required=True)
    parser.add_argument("--repo-root", default=".")
    args = parser.parse_args()
    try:
        print(json.dumps(create(args), sort_keys=True, separators=(",", ":")))
    except (OSError, ValueError, json.JSONDecodeError, TypeError) as exc:
        print("PAIR_BUILD_RECEIPT_BLOCKED:", type(exc).__name__, file=sys.stderr)
        return 2
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
