#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
"""Conservative read-only scanner for source-publication candidates.

--history inspects the checked-out commit and its ancestors (the PR merge
commit in GitHub Actions). --all-refs broadens that to all locally available
Git refs for an explicit repository-wide audit. Neither mode inspects
unreachable Git objects, remote PR/Issue conversations, Actions logs, external
archives or licenses. Results contain only category and escaped path, never
matched secret bytes.
"""
from pathlib import Path, PurePosixPath
import argparse
import hashlib
import re
import subprocess
import sys

ROOT = Path(__file__).resolve().parents[2]
MAX_SIZE = 300_000
MAX_COMMITS = 20_000
BLOCK_EXT = {
    ".img", ".bin", ".dtb", ".dtbo", ".cpio", ".pem", ".key", ".p12",
    ".pfx", ".ko", ".o", ".so", ".zip", ".tar", ".gz", ".sqlite",
}
BLOCK_FILES = {"id_rsa", "id_ed25519", "authorized_keys", "kernel.config"}
RULES = {
    "private key header": re.compile(
        # Include encrypted PKCS#8 and OpenPGP secret-key armor, not only
        # unencrypted PEM/OpenSSH key blocks. Do not log matching bytes.
        b"-----BEGIN " +
        rb"(?:(?:OPENSSH |RSA |EC |DSA |ENCRYPTED )?PRIVATE KEY|PGP PRIVATE KEY BLOCK)-----"
    ),
    "cloud access token": re.compile(
        rb"(?:gh[pousr]_[A-Za-z0-9_]{30,}|github_pat_[A-Za-z0-9_]{20,}|AKIA[0-9A-Z]{16}|xox[baprs]-[A-Za-z0-9-]{20,})"
    ),
    "device login endpoint": re.compile(
        b"(?:root|admin)" + b"@" + rb"(?:\d{1,3}\.){3}\d{1,3}"
    ),
    "private network endpoint": re.compile(
        rb"(?<![0-9])(?:192\.168\.\d{1,3}\.\d{1,3}|10\.\d{1,3}\.\d{1,3}\.\d{1,3}|172\.(?:1[6-9]|2\d|3[01])\.\d{1,3}\.\d{1,3})(?![0-9])"
    ),
    "internal build directory": re.compile(
        rb"/(?:home|root|mnt)/[A-Za-z0-9_.+-]+/"
    ),
    "embedded boot command line": re.compile(
        rb'CONFIG_CMDLINE\s*=\s*"[^"\n]{15,}"'
    ),
    # Indented assignments can carry secrets too. Horizontal whitespace
    # prevents a preceding newline from acting as an export prefix.
    "potential embedded credential": re.compile(
        rb"(?m)^[ \t]*(?:export[ \t]+)?(?:API_KEY|ACCESS_TOKEN|PASSWORD|PASSWD|CLIENT_SECRET|PRIVATE_KEY)[ \t]*=[ \t]*['\"]?[^'\"\s#]{8,}"
    ),
}

# Public, generic runtime mountpoints used by the synthetic first-stage tests.
# These are not developer workspace roots. Keep this allowlist exact: paths
# such as /mnt/<user>/..., /home/<user>/... and /root/<user>/... remain blocked.
SAFE_PUBLIC_MOUNTPOINTS = {
    b"/mnt/air6/",
    b"/mnt/p43/",
    b"/mnt/p44/",
}

def git(*args: str) -> bytes:
    return subprocess.run(
        ["git", *args], cwd=ROOT, check=True,
        stdout=subprocess.PIPE, stderr=subprocess.PIPE
    ).stdout

def scan(path: str, payload: bytes, findings: set) -> None:
    item = PurePosixPath(path)
    if item.name.lower() in BLOCK_FILES or item.suffix.lower() in BLOCK_EXT:
        findings.add((path, "restricted artifact filename/type"))
    if len(payload) > MAX_SIZE:
        findings.add((path, "large file requires manual inspection"))
        return
    if b"\x00" in payload:
        findings.add((path, "binary content requires manual inspection"))
        return
    for category, pattern in RULES.items():
        matches = list(pattern.finditer(payload))
        if category == "internal build directory":
            matches = [match for match in matches
                       if match.group(0) not in SAFE_PUBLIC_MOUNTPOINTS]
        if matches:
            findings.add((path, category))

def safe_path_label(path_raw: bytes, findings: set) -> str:
    """Inspect Git path metadata without revealing a sensitive filename.

    Filenames are public Git tree data too. A credential in a directory or
    basename is otherwise missed when only blob contents are inspected.
    """
    categories = {
        category for fragment in (path_raw, *path_raw.split(b"/"))
        for category, pattern in RULES.items() if pattern.search(fragment)
    }
    if not categories:
        return path_raw.decode("utf-8", errors="backslashreplace")
    label = "@path/" + hashlib.sha256(path_raw).hexdigest()[:12]
    for category in categories:
        findings.add((label, "path metadata: " + category))
    return label


def scan_tracked_path(path: str, label: str, payload: bytes, findings: set) -> None:
    """Retain original filename/type checks but redact sensitive path labels."""
    local = set()
    scan(path, payload, local)
    findings.update((label, category) for _, category in local)


def history_findings(findings: set, all_refs: bool = False) -> int:
    """Scan path/blob PAIRS, not only blob IDs: same blob may have risky alias."""
    if git("rev-parse", "--is-shallow-repository").strip() != b"false":
        raise ValueError("shallow clone: cannot certify reachable history")
    # Git replace refs can change what rev-list/cat-file appear to traverse.
    # Reject them before object traversal in both modes. For the default PR
    # gate, scope is HEAD ancestry so unrelated branch/PR refs cannot inject
    # unrelated historical findings into this candidate's result.
    refs = [ref for ref in git("for-each-ref", "--format=%(refname)", "refs").splitlines() if ref]
    ref_set = set(refs)
    if len(refs) != len(ref_set):
        raise ValueError("duplicate Git ref metadata")
    if any(ref.startswith(b"refs/replace/") for ref in refs):
        raise ValueError("replace ref: history cannot be certified")
    if all_refs:
        # Ref names are public metadata but are not commit/tree/blob contents.
        # Inspect them without echoing the names: a ref itself may contain a token.
        # Lightweight tags and annotated tags can point outside commit history,
        # so the repository-wide mode also verifies and scans those objects.
        for ref in refs:
            if not ref.startswith(b"refs/"):
                raise ValueError("unsupported ref: history cannot be certified")
            opaque_path = "@ref/" + hashlib.sha256(ref).hexdigest()[:12]
            scan(opaque_path, ref, findings)
        seen = set()
        for row in git("for-each-ref",
                       "--format=%(refname)%00%(objecttype)%00%(*objecttype)",
                       "refs").splitlines():
            parts = row.split(b"\x00")
            if len(parts) != 3:
                raise ValueError("malformed Git ref metadata")
            ref, obj_type, peeled_type = parts
            if ref not in ref_set or ref in seen:
                raise ValueError("Git refs changed during audit")
            seen.add(ref)
            if not (obj_type == b"commit" or
                    (obj_type == b"tag" and peeled_type == b"commit")):
                raise ValueError("non-commit Git ref: history cannot be certified")
        if seen != ref_set:
            raise ValueError("Git refs changed during audit")
        commits = [c for c in git("rev-list", "--all").splitlines() if c]
    else:
        head_type = git("cat-file", "-t", "HEAD").strip()
        if head_type != b"commit":
            raise ValueError("HEAD is not a commit")
        commits = [c for c in git("rev-list", "HEAD").splitlines() if c]
    if len(commits) > MAX_COMMITS:
        raise ValueError("commit safety limit exceeded; manual audit needed")
    pairs = set()
    scanned = 0
    for commit in commits:
        commit_sha = commit.decode("ascii")
        scan("@commit/" + commit_sha[:12], git("cat-file", "commit", commit_sha), findings)
        scanned += 1
        # NUL-delimited file paths avoid newline, tab and whitespace ambiguity.
        for entry in git("ls-tree", "-r", "-z", commit.decode("ascii")).split(b"\x00"):
            if not entry:
                continue
            meta, sep, path_raw = entry.partition(b"\t")
            if not sep:
                raise ValueError("malformed Git tree entry")
            mode, kind, sha_raw = meta.split(b" ")
            path = path_raw.decode("utf-8", errors="backslashreplace")
            label = safe_path_label(path_raw, findings)
            if kind != b"blob":
                findings.add((label, "gitlink or unsupported object requires review"))
                continue
            if mode == b"120000":
                findings.add((label, "symlink requires manual review"))
            sha = sha_raw.decode("ascii")
            if (sha, path) in pairs:
                continue
            pairs.add((sha, path))
            size = int(git("cat-file", "-s", sha))
            if size > MAX_SIZE:
                findings.add((label, "oversized historical blob"))
                continue
            scan_tracked_path(path, label, git("cat-file", "blob", sha), findings)
            scanned += 1
    # Annotated tag objects may be pointed to by ANY Git ref namespace,
    # not just refs/tags (e.g. a custom ref retained after tag deletion).
    # Their messages are public reachable metadata outside commit trees.
    for row in (git("for-each-ref", "--format=%(objectname) %(objecttype)", "refs").splitlines()
                if all_refs else []):
        ref_sha, sep, ref_type = row.partition(b" ")
        if not sep:
            raise ValueError("malformed tag reference")
        if ref_type == b"tag":
            label = ref_sha.decode("ascii")
            scan("@tag/" + label[:12], git("cat-file", "tag", label), findings)
            scanned += 1
    return scanned

def current_findings(findings: set) -> int:
    scanned = 0
    for path_raw in git("ls-files", "-z").split(b"\x00"):
        if not path_raw:
            continue
        path = path_raw.decode("utf-8", errors="backslashreplace")
        label = safe_path_label(path_raw, findings)
        location = ROOT / path
        if not location.is_file() or location.is_symlink():
            findings.add((label, "tracked file absent or symlink"))
            continue
        scan_tracked_path(path, label, location.read_bytes(), findings)
        scanned += 1
    return scanned

def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--history", action="store_true")
    parser.add_argument("--all-refs", action="store_true",
                        help="with --history, scan all local refs instead of HEAD ancestry")
    args = parser.parse_args()
    if args.all_refs and not args.history:
        parser.error("--all-refs requires --history")
    findings = set()
    try:
        scanned = history_findings(findings, all_refs=args.all_refs) if args.history else current_findings(findings)
    except (subprocess.CalledProcessError, ValueError, OSError) as exc:
        print(f"BLOCKED: unable to complete Git audit ({type(exc).__name__})", file=sys.stderr)
        return 2
    for path, category in sorted(findings):
        # repr escapes control characters in paths; matched secret values are never shown.
        print(f"BLOCKED: {ascii(path)}: {category}")
    print(f"Scanned={scanned}; findings={len(findings)}")
    print("LIMITS: remote PR/Issue text, CI logs, forks, unreachable Git objects, old copies, rights")
    return 1 if findings else 0

if __name__ == "__main__":
    sys.exit(main())
