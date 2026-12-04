#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
"""Privacy-minimizing rootfs drift diagnostics for independent CI builds."""
import hashlib
import json
import os
import stat
import sys
from pathlib import Path


def tree_entries(root: Path):
    """Return a deterministic, content-free manifest for rootfs entries.

    Paths and metadata are public OpenWrt rootfs structure. File contents are
    represented only by SHA-256; no file bytes or symlink targets are emitted.
    """
    rows = []
    for base, dirs, files in os.walk(root, followlinks=False):
        dirs.sort()
        files.sort()
        for name in ([None] if Path(base) == root else []) + sorted(dirs + files):
            path = Path(base) if name is None else Path(base) / name
            rel = '.' if name is None else path.relative_to(root).as_posix()
            info = path.lstat()
            kind = stat.S_IFMT(info.st_mode)
            if kind not in (stat.S_IFREG, stat.S_IFDIR, stat.S_IFLNK):
                raise ValueError('unsupported filesystem entry')
            if stat.S_ISLNK(info.st_mode):
                payload_hash = hashlib.sha256(os.fsencode(os.readlink(path))).hexdigest()
                kind_name = 'symlink'
            elif stat.S_ISREG(info.st_mode):
                digest = hashlib.sha256()
                with path.open('rb') as stream:
                    for chunk in iter(lambda: stream.read(1024 * 1024), b''):
                        digest.update(chunk)
                payload_hash = digest.hexdigest()
                kind_name = 'file'
            else:
                payload_hash = None
                kind_name = 'directory'
            rows.append({
                'path': rel,
                'kind': kind_name,
                'mode': stat.S_IMODE(info.st_mode),
                'uid': info.st_uid,
                'gid': info.st_gid,
                'mtime_ns': info.st_mtime_ns,
                'sha256': payload_hash,
            })
    rows.sort(key=lambda row: row['path'])
    return rows


def fingerprints(root: Path, bucket_count: int = 32):
    if bucket_count < 2 or bucket_count & (bucket_count - 1):
        raise ValueError('bucket_count must be a power of two')
    content = [hashlib.sha256() for _ in range(bucket_count)]
    metadata = [hashlib.sha256() for _ in range(bucket_count)]
    counts = [0] * bucket_count
    kind_values = {'file': stat.S_IFREG, 'directory': stat.S_IFDIR,
                   'symlink': stat.S_IFLNK}
    for row in tree_entries(root):
        rel = row['path']
        identity = rel.encode('utf-8', 'surrogateescape') + b'\0'
        index = int.from_bytes(hashlib.sha256(identity).digest()[:4], 'big') % bucket_count
        meta = '\0'.join(map(str, (kind_values[row['kind']], row['mode'],
                                     row['uid'], row['gid']))).encode() + b'\n'
        payload = (row['sha256'] or '').encode()
        content[index].update(identity + payload + b'\n')
        metadata[index].update(identity + meta)
        counts[index] += 1
    return [(i, counts[i], content[i].hexdigest(), metadata[i].hexdigest()) for i in range(bucket_count)]


def main():
    args = sys.argv[1:]
    if not args or len(args) > 3:
        raise SystemExit('usage: repro_buckets.py ROOTFS [--manifest-output FILE]')
    root = Path(args[0])
    if len(args) == 3 and args[1] == '--manifest-output':
        Path(args[2]).write_text(json.dumps(tree_entries(root), sort_keys=True,
                                              separators=(',', ':')) + '\n',
                                 encoding='utf-8')
    elif len(args) != 1:
        raise SystemExit('usage: repro_buckets.py ROOTFS [--manifest-output FILE]')
    for i, count, content, metadata in fingerprints(root):
        print(f'PUBLIC_P26_REPRO_BUCKET_{i:02d}=count:{count},content:{content},metadata:{metadata}')


if __name__ == '__main__':
    main()
