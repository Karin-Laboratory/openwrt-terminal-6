#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
"""Hash the locked container's effective OS and installed package inventory."""
import argparse
import hashlib
import json
from pathlib import Path
import subprocess


def sha256(path: Path) -> str:
    digest = hashlib.sha256()
    with path.open("rb") as stream:
        for chunk in iter(lambda: stream.read(1024 * 1024), b""):
            digest.update(chunk)
    return digest.hexdigest()


def fingerprint(lock: Path) -> dict:
    packages = subprocess.check_output(
        ["dpkg-query", "-W", "-f=${binary:Package}\t${Version}\t${db:Status-Status}\n"],
        text=True,
    ).splitlines()
    packages = sorted(row for row in packages if row.endswith("\tinstalled"))
    if not packages or any("\n" in row or "\r" in row for row in packages):
        raise ValueError("PACKAGE_INVENTORY")
    os_release = {}
    for line in Path("/etc/os-release").read_text().splitlines():
        if "=" in line:
            key, value = line.split("=", 1)
            os_release[key] = value.strip('"')
    record = {
        "schema": 1,
        "os_release": os_release,
        "architecture": subprocess.check_output(["dpkg", "--print-architecture"], text=True).strip(),
        "lock_sha256": sha256(lock),
        "installed_package_count": len(packages),
        "installed_packages_sha256": hashlib.sha256("\n".join(packages).encode()).hexdigest(),
    }
    canonical = json.dumps(record, sort_keys=True, separators=(",", ":")).encode()
    record["environment_sha256"] = hashlib.sha256(canonical).hexdigest()
    return record


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--lock", required=True, type=Path)
    parser.add_argument("--output", required=True, type=Path)
    args = parser.parse_args()
    try:
        record = fingerprint(args.lock)
        args.output.write_text(json.dumps(record, sort_keys=True, indent=2) + "\n")
    except (OSError, subprocess.CalledProcessError, ValueError) as exc:
        raise SystemExit("PUBLIC_RC_ENVIRONMENT_FINGERPRINT_BLOCKED:" + type(exc).__name__)
    print(record["environment_sha256"])
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
