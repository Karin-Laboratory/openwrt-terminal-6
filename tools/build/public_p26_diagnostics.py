#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
"""Summarize APK rootfs metadata drift without exposing file contents."""
import argparse
import gzip
import hashlib
import json
from pathlib import Path
import tarfile


def sha256_bytes(data: bytes) -> str:
    return hashlib.sha256(data).hexdigest()


def installed_packages(root: Path) -> list[dict]:
    path = root / "lib/apk/db/installed"
    raw = path.read_bytes()
    rows = []
    for block in raw.decode("utf-8").strip().split("\n\n"):
        fields = {}
        for line in block.splitlines():
            if len(line) >= 2 and line[1] == ":":
                fields.setdefault(line[0], []).append(line[2:])
        names = fields.get("P", [])
        if len(names) != 1 or not names[0]:
            raise ValueError("APK_INSTALLED_DB_PACKAGE_NAME")
        rows.append({
            "name": names[0],
            "version": fields.get("V", [None])[0],
            "checksum": fields.get("C", [None])[0],
            "stanza_sha256": sha256_bytes(block.encode("utf-8")),
        })
    rows.sort(key=lambda row: row["name"])
    if len({row["name"] for row in rows}) != len(rows):
        raise ValueError("APK_INSTALLED_DB_DUPLICATE_PACKAGE")
    return rows


def scripts_archive(root: Path) -> dict:
    path = root / "lib/apk/db/scripts.tar.gz"
    if not path.is_file():
        return {"present": False, "sha256": None, "gzip_mtime": None,
                "members": []}
    raw = path.read_bytes()
    if len(raw) < 10 or raw[:2] != b"\x1f\x8b":
        raise ValueError("APK_SCRIPTS_GZIP_HEADER")
    # The gzip MTIME field is a common nondeterministic source; record it
    # explicitly along with tar member metadata and content digests.
    gzip_mtime = int.from_bytes(raw[4:8], "little")
    members = []
    with gzip.open(path, "rb") as stream:
        with tarfile.open(fileobj=stream, mode="r:") as archive:
            for member in archive.getmembers():
                digest = None
                if member.isfile():
                    body = archive.extractfile(member)
                    if body is None:
                        raise ValueError("APK_SCRIPT_MEMBER_UNREADABLE")
                    digest_obj = hashlib.sha256()
                    for chunk in iter(lambda: body.read(1024 * 1024), b""):
                        digest_obj.update(chunk)
                    digest = digest_obj.hexdigest()
                members.append({
                    "name": member.name,
                    "kind": ("file" if member.isfile() else
                             "directory" if member.isdir() else "other"),
                    "mode": member.mode,
                    "uid": member.uid,
                    "gid": member.gid,
                    "mtime": int(member.mtime),
                    "size": member.size,
                    "sha256": digest,
                })
    return {"present": True, "sha256": sha256_bytes(raw),
            "gzip_mtime": gzip_mtime, "members": members}


def inspect(root: Path) -> dict:
    if not root.is_dir():
        raise ValueError("P26_DIAGNOSTICS_ROOTFS")
    local_key = root / "etc/apk/keys/public-key.pem"
    if local_key.exists() or local_key.is_symlink():
        raise ValueError("UNSIGNED_LOCAL_APK_KEY_PRESENT")
    return {
        "schema": 1,
        "status": "UNSIGNED_P26_METADATA_DIAGNOSTICS",
        "generated_local_apk_key_present": False,
        "apk_installed_packages": installed_packages(root),
        "apk_scripts_archive": scripts_archive(root),
    }


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("rootfs", type=Path)
    parser.add_argument("--output", required=True, type=Path)
    args = parser.parse_args()
    try:
        result = inspect(args.rootfs)
        args.output.write_text(json.dumps(result, sort_keys=True, separators=(",", ":"))
                               + "\n", encoding="utf-8")
    except (OSError, ValueError, UnicodeError, tarfile.TarError) as exc:
        print("P26_METADATA_DIAGNOSTICS_BLOCKED:", type(exc).__name__)
        return 1
    print("P26_APK_INSTALLED_PACKAGE_COUNT=" +
          str(len(result["apk_installed_packages"])))
    print("P26_APK_SCRIPTS_MEMBER_COUNT=" +
          str(len(result["apk_scripts_archive"]["members"])))
    print("P26_APK_SCRIPTS_GZIP_MTIME=" +
          str(result["apk_scripts_archive"]["gzip_mtime"]))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
