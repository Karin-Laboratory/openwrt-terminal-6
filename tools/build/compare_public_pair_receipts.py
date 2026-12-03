#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
"""Compare two independent unsigned Air6 P25/P26 build receipts."""
import argparse
import hashlib
import json
import os
import re
import sys

P25_BYTES = 33_554_432
P26_BYTES = 134_217_728
HEX64 = re.compile(r"[0-9a-f]{64}")
COMPARE_FIELDS = (
    "source_commit", "openwrt_commit", "build_input_sha256", "input_sha256",
    "runner_image", "compiler_version", "squashfs_version",
    "p25_bytes", "p26_bytes", "p25_sha256", "p26_sha256",
    "p25_config_sha256", "bound_initramfs_sha256",
    "initramfs_object_sha256", "kernel_image_sha256",
    "p26_independent_receipt_sha256", "pair_receipt_sha256",
)
INPUT_FILES = (
    "config/source-catalog.json", "config/feeds.lock",
    "scripts/build-public-rc-pair.sh",
    "scripts/manufacture-public-openwrt-p25-from-debian14.sh",
    "tools/boot/pack_p25_unsigned_v2.py",
    "tools/build/pack_p26_rootfs.py",
    "tools/build/verify_p26_independent.py",
    "tools/build/verify_unsigned_pair.py",
    "tools/build/repro_buckets.py",
    "tools/build/create_public_pair_receipt.py",
)


def decode(value: str, expected_id: str) -> dict:
    record = json.loads(value)
    if not isinstance(record, dict) or record.get("schema") != 1:
        raise ValueError("RECEIPT_SCHEMA")
    if record.get("status") != "UNSIGNED_PAIR_BYTE_IDENTITIES_VERIFIED":
        raise ValueError("RECEIPT_STATUS")
    if record.get("build_id") != expected_id:
        raise ValueError("BUILD_ID_" + expected_id)
    if record.get("signed") is not False or record.get("device_writes") is not False \
            or record.get("public_binary") is not False:
        raise ValueError("RECEIPT_SAFETY_FLAGS")
    for field in ("p25_sha256", "p26_sha256", "build_input_sha256",
                  "pair_receipt_sha256", "p25_config_sha256",
                  "bound_initramfs_sha256", "initramfs_object_sha256",
                  "kernel_image_sha256", "p26_independent_receipt_sha256"):
        if not isinstance(record.get(field), str) or not HEX64.fullmatch(record[field]):
            raise ValueError("DIGEST_" + field.upper())
    if type(record.get("p25_bytes")) is not int or record["p25_bytes"] != P25_BYTES:
        raise ValueError("P25_SIZE")
    if type(record.get("p26_bytes")) is not int or record["p26_bytes"] != P26_BYTES:
        raise ValueError("P26_SIZE")
    for field in ("source_commit", "openwrt_commit"):
        value = record.get(field)
        if not isinstance(value, str) or not re.fullmatch(r"[0-9a-f]{40}", value):
            raise ValueError("IDENTITY_" + field.upper())
    for field in ("runner_name", "runner_image", "compiler_version", "squashfs_version"):
        value = record.get(field)
        if not isinstance(value, str) or not value or "\n" in value or "\r" in value:
            raise ValueError("IDENTITY_" + field.upper())
    input_hashes = record.get("input_sha256")
    if not isinstance(input_hashes, dict) or set(input_hashes) != set(INPUT_FILES):
        raise ValueError("INPUT_SHA256_SCHEMA")
    for name, value in input_hashes.items():
        if not isinstance(value, str) or not HEX64.fullmatch(value):
            raise ValueError("INPUT_SHA256_VALUE")
    entries = record.get("p26_tree_entries")
    if not isinstance(entries, list) or len(entries) > 100_000:
        raise ValueError("P26_TREE_MANIFEST_SCHEMA")
    previous = None
    for row in entries:
        if not isinstance(row, dict) or set(row) != {
            "path", "kind", "mode", "uid", "gid", "sha256"
        }:
            raise ValueError("P26_TREE_ENTRY_SCHEMA")
        path = row["path"]
        if (not isinstance(path, str) or not path or "\n" in path or "\r" in path
                or path.startswith("/") or ".." in path.split("/")
                or (previous is not None and previous >= path)):
            raise ValueError("P26_TREE_PATH_ORDER")
        previous = path
        if row["kind"] not in {"file", "directory", "symlink"}:
            raise ValueError("P26_TREE_KIND")
        if any(type(row[field]) is not int or row[field] < 0
               for field in ("mode", "uid", "gid")):
            raise ValueError("P26_TREE_METADATA")
        digest = row["sha256"]
        if row["kind"] == "directory":
            if digest is not None:
                raise ValueError("P26_TREE_DIRECTORY_DIGEST")
        elif not isinstance(digest, str) or not HEX64.fullmatch(digest):
            raise ValueError("P26_TREE_ENTRY_DIGEST")
    input_identity = {
        "schema": 1,
        "source_commit": record["source_commit"],
        "openwrt_commit": record["openwrt_commit"],
        "runner_image": record["runner_image"],
        "compiler_version": record["compiler_version"],
        "squashfs_version": record["squashfs_version"],
        "source_date_epoch": "0",
        "kbuild_build_timestamp": "Thu Jan  1 00:00:00 UTC 1970",
        "kbuild_build_user": "openwrt",
        "kbuild_build_host": "reproducible",
        "input_sha256": input_hashes,
    }
    canonical = json.dumps(input_identity, sort_keys=True, separators=(",", ":")).encode()
    if hashlib.sha256(canonical).hexdigest() != record["build_input_sha256"]:
        raise ValueError("BUILD_INPUT_IDENTITY")
    return record


def compare(a: dict, b: dict) -> dict:
    differences = [field for field in COMPARE_FIELDS if a.get(field) != b.get(field)]
    if a.get("runner_name") == b.get("runner_name"):
        differences.append("runner_name_not_independent")
    if a.get("build_id") != "A" or b.get("build_id") != "B":
        differences.append("build_id_order")
    entries_a = {row["path"]: row for row in a["p26_tree_entries"]}
    entries_b = {row["path"]: row for row in b["p26_tree_entries"]}
    tree_diff = []
    for path in sorted(set(entries_a) | set(entries_b)):
        left, right = entries_a.get(path), entries_b.get(path)
        if left == right:
            continue
        if left is None:
            changed = ["added"]
        elif right is None:
            changed = ["removed"]
        else:
            changed = [key for key in ("kind", "mode", "uid", "gid", "sha256")
                       if left[key] != right[key]]
        tree_diff.append({
            "path": path,
            "changed": changed,
            "build_a": left,
            "build_b": right,
        })
    if tree_diff:
        differences.append("p26_tree_entries")
    return {
        "schema": 1,
        "status": "INDEPENDENT_UNSIGNED_PAIR_REPRODUCIBILITY_PASS" if not differences
                  else "INDEPENDENT_UNSIGNED_PAIR_REPRODUCIBILITY_FAIL",
        "build_a_runner": a["runner_name"],
        "build_b_runner": b["runner_name"],
        "p25_bytes": a["p25_bytes"],
        "p25_sha256": a["p25_sha256"],
        "p26_bytes": a["p26_bytes"],
        "p26_sha256": a["p26_sha256"],
        "build_input_sha256": a["build_input_sha256"],
        "differing_fields": differences,
        "p26_tree_difference_count": len(tree_diff),
        "p26_tree_differences": tree_diff,
        "artifact_uploaded": False,
        "signed": False,
        "device_writes": False,
    }


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--output", required=True)
    args = parser.parse_args()
    try:
        a = decode(os.environ["AIR6_BUILD_A_RECEIPT"], "A")
        b = decode(os.environ["AIR6_BUILD_B_RECEIPT"], "B")
        result = compare(a, b)
        with open(args.output, "w", encoding="utf-8") as stream:
            json.dump(result, stream, sort_keys=True, indent=2)
            stream.write("\n")
    except (KeyError, OSError, ValueError, json.JSONDecodeError, TypeError) as exc:
        print("PAIR_COMPARISON_BLOCKED:", type(exc).__name__, file=sys.stderr)
        return 2
    print(json.dumps(result, sort_keys=True, separators=(",", ":")))
    return 0 if result["status"] == "INDEPENDENT_UNSIGNED_PAIR_REPRODUCIBILITY_PASS" else 1


if __name__ == "__main__":
    raise SystemExit(main())
