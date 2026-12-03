#!/usr/bin/env bash
set -euo pipefail

lock=${1:?environment lock path required}
rm -f /etc/apt/sources.list
rm -f /etc/apt/sources.list.d/*
cat > /etc/apt/sources.list <<EOF
deb http://archive.ubuntu.com/ubuntu noble main
EOF

export DEBIAN_FRONTEND=noninteractive
# The pinned Ubuntu OCI base intentionally has no CA bundle. Bootstrap one
# root certificate from Ubuntu's signed apt index over HTTP. The Release
# signature authenticates Packages; the fixed .deb hash and extracted root
# hash below then pin the exact bootstrap bytes before using HTTPS.
# The immutable snapshot service can transiently return CDN 5xx responses.
# Retry transport failures without changing the pinned origin or package bytes.
apt-get -o Acquire::Retries=5 update
mkdir -p /tmp/public-rc-ca-bootstrap
(cd /tmp/public-rc-ca-bootstrap && apt-get -o Acquire::Retries=5 download ca-certificates=20240203)
mapfile -t ca_packages < <(find /tmp/public-rc-ca-bootstrap -maxdepth 1 \
  -type f -name 'ca-certificates_20240203_all.deb' -print)
if [[ ${#ca_packages[@]} -ne 1 ]]; then
  echo 'PUBLIC_RC_CA_BOOTSTRAP_PACKAGE_COUNT' >&2
  exit 1
fi
printf '%s  %s\n' \
  641de77d8f142cfd62a1a6f964ba67b20754d3337c480efb529d086075a06c9a \
  "${ca_packages[0]}" | sha256sum --check --status || {
    echo 'PUBLIC_RC_CA_BOOTSTRAP_PACKAGE_SHA256_MISMATCH' >&2; exit 1;
  }
dpkg-deb --extract "${ca_packages[0]}" /tmp/public-rc-ca-bootstrap/extracted-rootfs
root_certificate=/tmp/public-rc-ca-bootstrap/extracted-rootfs/usr/share/ca-certificates/mozilla/ISRG_Root_X1.crt
test -s "$root_certificate"
printf '%s  %s\n' \
  22b557a27055b33606b6559f37703928d3e4ad79f110b407d04986e1843543d1 \
  "$root_certificate" | sha256sum --check --status || {
    echo 'PUBLIC_RC_CA_BOOTSTRAP_ROOT_SHA256_MISMATCH' >&2; exit 1;
  }
install -D -m 0644 "$root_certificate" /etc/ssl/certs/ca-certificates.crt

snapshot=https://snapshot.ubuntu.com/ubuntu/20261201T000000Z
cat > /etc/apt/sources.list <<EOF
deb $snapshot noble main universe restricted multiverse
deb $snapshot noble-updates main universe restricted multiverse
deb $snapshot noble-security main universe restricted multiverse
EOF
apt-get -o Acquire::Retries=5 -o Acquire::Check-Valid-Until=false update

verify_inrelease() {
  local suite="$1" expected="$2" actual
  mapfile -t matches < <(find /var/lib/apt/lists -maxdepth 1 -type f \
    -name "*_${suite}_InRelease" -print)
  if [[ ${#matches[@]} -ne 1 ]]; then
    echo "PUBLIC_RC_APT_SNAPSHOT_INRELEASE_COUNT:$suite" >&2
    return 1
  fi
  actual=$(sha256sum "${matches[0]}" | cut -d' ' -f1)
  if [[ "$actual" != "$expected" ]]; then
    echo "PUBLIC_RC_APT_SNAPSHOT_INRELEASE_SHA256_MISMATCH:$suite" >&2
    return 1
  fi
}
verify_inrelease noble cdb2f31d809f589719a53c6ad15f255b27569c4059542ada282aaa21b8e164b0
verify_inrelease noble-security 927d52a440c7358163a310eba0f2ded8cb52868bfa1f104180e3bb0224a0b6aa
verify_inrelease noble-updates a3e91752c97f7f9e2848494c1799ac5b06762ac7217956ec790844b1567e3226
echo 'PUBLIC_RC_SIGNED_APT_SNAPSHOT_METADATA_HASHES_PASS'

# Install Python from the already hash-verified snapshot; only now parse the
# machine-readable lock and compare it to the bootstrap/snapshot constants.
apt-get -o Acquire::Retries=5 install -y --no-install-recommends python3
python3 - "$lock" <<'PY'
import json
from pathlib import Path
import sys
data = json.loads(Path(sys.argv[1]).read_text())
assert data["schema"] == 1
assert data["apt_snapshot"] == "20261201T000000Z"
assert data["apt_snapshot_base_url"] == "https://snapshot.ubuntu.com/ubuntu/20261201T000000Z"
assert data["inrelease_sha256"] == {
    "noble": "cdb2f31d809f589719a53c6ad15f255b27569c4059542ada282aaa21b8e164b0",
    "noble-security": "927d52a440c7358163a310eba0f2ded8cb52868bfa1f104180e3bb0224a0b6aa",
    "noble-updates": "a3e91752c97f7f9e2848494c1799ac5b06762ac7217956ec790844b1567e3226",
}
assert set(data["components"]) == {"main", "universe", "restricted", "multiverse"}
assert data["bootstrap_ca"] == {
    "package": "ca-certificates", "version": "20240203",
    "deb_sha256": "641de77d8f142cfd62a1a6f964ba67b20754d3337c480efb529d086075a06c9a",
    "root_certificate": "ISRG_Root_X1.crt",
    "root_certificate_sha256": "22b557a27055b33606b6559f37703928d3e4ad79f110b407d04986e1843543d1",
}
assert data["build_user"] == {"name": "air6builder", "uid": 1001, "gid": 1001}
PY

mapfile -t packages < <(python3 - "$lock" <<'PY'
import json
from pathlib import Path
import sys
for name in json.loads(Path(sys.argv[1]).read_text())["build_packages"]:
    print(name)
PY
)
apt-get -o Acquire::Retries=5 install -y --no-install-recommends ca-certificates curl git "${packages[@]}"
rm -rf /var/lib/apt/lists/*

if getent passwd 1001 >/dev/null || getent group 1001 >/dev/null; then
  echo 'PUBLIC_RC_BUILD_USER_ID_COLLISION' >&2
  exit 1
fi
groupadd --gid 1001 air6builder
useradd --uid 1001 --gid 1001 --create-home --shell /bin/bash air6builder
install -d -o 1001 -g 1001 -m 0755 /tmp/sbat6-native-repro-build
