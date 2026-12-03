#!/usr/bin/env bash
set -euo pipefail

lock=${1:?environment lock path required}
snapshot=https://snapshot.ubuntu.com/ubuntu/20261201T000000Z
rm -f /etc/apt/sources.list
rm -f /etc/apt/sources.list.d/*
cat > /etc/apt/sources.list <<EOF
deb $snapshot noble main universe restricted multiverse
deb $snapshot noble-updates main universe restricted multiverse
deb $snapshot noble-security main universe restricted multiverse
EOF

export DEBIAN_FRONTEND=noninteractive
apt-get -o Acquire::Check-Valid-Until=false update
apt-get install -y --no-install-recommends ca-certificates curl git python3
python3 - "$lock" <<'PY'
import hashlib
import json
from pathlib import Path
import sys

data = json.loads(Path(sys.argv[1]).read_text())
expected = {
    "noble": "cdb2f31d809f589719a53c6ad15f255b27569c4059542ada282aaa21b8e164b0",
    "noble-security": "927d52a440c7358163a310eba0f2ded8cb52868bfa1f104180e3bb0224a0b6aa",
    "noble-updates": "a3e91752c97f7f9e2848494c1799ac5b06762ac7217956ec790844b1567e3226",
}
assert data["schema"] == 1
assert data["apt_snapshot"] == "20261201T000000Z"
assert data["apt_snapshot_base_url"] == "https://snapshot.ubuntu.com/ubuntu/20261201T000000Z"
assert data["inrelease_sha256"] == expected
assert set(data["components"]) == {"main", "universe", "restricted", "multiverse"}
assert data["bootstrap_packages"] == ["ca-certificates", "curl", "git", "python3"]
assert data["build_user"] == {"name": "air6builder", "uid": 1001, "gid": 1001}
files = list(Path("/var/lib/apt/lists").glob("*InRelease"))
for suite, digest in expected.items():
    matches = [p for p in files if hashlib.sha256(p.read_bytes()).hexdigest() == digest]
    if len(matches) != 1:
        raise SystemExit("PUBLIC_RC_APT_SNAPSHOT_INRELEASE_MISMATCH:" + suite)
print("PUBLIC_RC_SIGNED_APT_SNAPSHOT_METADATA_HASHES_PASS")
PY

mapfile -t packages < <(python3 - "$lock" <<'PY'
import json
from pathlib import Path
import sys
for name in json.loads(Path(sys.argv[1]).read_text())["build_packages"]:
    print(name)
PY
)
apt-get install -y --no-install-recommends "${packages[@]}"
rm -rf /var/lib/apt/lists/*

if getent passwd 1001 >/dev/null || getent group 1001 >/dev/null; then
  echo 'PUBLIC_RC_BUILD_USER_ID_COLLISION' >&2
  exit 1
fi
groupadd --gid 1001 air6builder
useradd --uid 1001 --gid 1001 --create-home --shell /bin/bash air6builder
install -d -o 1001 -g 1001 -m 0755 /tmp/sbat6-native-repro-build
