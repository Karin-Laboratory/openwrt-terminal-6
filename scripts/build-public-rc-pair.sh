#!/usr/bin/env bash
set -euo pipefail
trap 'rc=$?; printf "PUBLIC_PAIR_ERROR line=%s status=%s command=%q\\n" "$LINENO" "$rc" "$BASH_COMMAND" >&2' ERR
# This entry point is the public-source reproducibility path only. Refuse
# legacy owner/reference inputs instead of accidentally switching into the
# private-reference branch below.
for private_input in SBAT6_P25_BOOT_V2_CONFIG \
                     SBAT6_P25_DTB_SECTION_PREFIX \
                     SBAT6_P25_REFERENCE_AUDIT; do
  if test -n "${!private_input:-}"; then
    echo "PUBLIC_PAIR_BLOCKED_PRIVATE_REFERENCE_INPUT: $private_input" >&2
    exit 1
  fi
done
export TZ=UTC
export LANG=C.UTF-8
export LC_ALL=C.UTF-8
export SOURCE_DATE_EPOCH=0
umask 022
build_started_epoch="$(date +%s)"
pin=5799d2da76998be50432b0a3325b42713b4b619b
# Independent workers must compile from the same absolute path: a random
# mktemp directory can enter debug paths and generated metadata. Separate
# GitHub-hosted runner instances have isolated filesystems; fail closed if
# this path unexpectedly exists rather than reusing stale bytes.
work=/tmp/sbat6-native-repro-build
if ! mkdir -- "$work"; then
  echo 'P25_P26_REPRO_WORKSPACE_NOT_CLEAN' >&2
  exit 1
fi
trap 'rm -rf -- "$work"' EXIT
environment_json="$work/build-environment.json"
build_environment_sha256="$(python3 tools/build/fingerprint_public_rc_environment.py \
  --lock config/public-rc-build-environment.json \
  --output "$environment_json")"
[[ "$build_environment_sha256" =~ ^[0-9a-f]{64}$ ]]
export AIR6_BUILD_ENV_SHA256="$build_environment_sha256"
runner_image="$(python3 - config/public-rc-build-environment.json <<'PY'
import json
import sys
lock = json.load(open(sys.argv[1], encoding="utf-8"))
print(lock["oci_base_image"] + ";apt-snapshot=" + lock["apt_snapshot"])
PY
)"
echo "PUBLIC_RC_BUILD_ENVIRONMENT_SHA256=$build_environment_sha256"
if ! git clone --no-checkout --filter=blob:none \
    https://github.com/openwrt/openwrt.git "$work/openwrt" \
    2>"$work/source-clone.stderr"; then
  echo 'PUBLIC_OPENWRT_SOURCE_CLONE_FAILED' >&2
  sed -n '1,80p' "$work/source-clone.stderr" >&2
  exit 1
fi
echo 'PUBLIC_OPENWRT_SOURCE_CLONE_PASS'
if ! git -C "$work/openwrt" fetch --depth=1 origin "$pin" \
    2>"$work/source-fetch.stderr"; then
  echo 'PUBLIC_OPENWRT_PINNED_FETCH_FAILED' >&2
  sed -n '1,80p' "$work/source-fetch.stderr" >&2
  exit 1
fi
echo 'PUBLIC_OPENWRT_PINNED_FETCH_PASS'
if ! git -C "$work/openwrt" checkout --detach "$pin" \
    2>"$work/source-checkout.stderr"; then
  echo 'PUBLIC_OPENWRT_PINNED_CHECKOUT_FAILED' >&2
  sed -n '1,80p' "$work/source-checkout.stderr" >&2
  exit 1
fi
echo 'PUBLIC_OPENWRT_PINNED_CHECKOUT_PASS'
checked_out_pin="$(git -C "$work/openwrt" rev-parse HEAD)"
if [[ "$checked_out_pin" != "$pin" ]]; then
  echo "PUBLIC_OPENWRT_CHECKOUT_IDENTITY_MISMATCH expected=$pin actual=$checked_out_pin" >&2
  exit 1
fi
# OpenWrt's top-level make recalculates SOURCE_DATE_EPOCH from the Git
# checkout unless both REVISION and SOURCE_DATE_EPOCH arrive as environment
# variables. Pin the shallow-checkout revision and epoch before *every* make
# invocation so kernel.mk cannot replace the epoch with the commit timestamp.
openwrt_revision="$(TOPDIR="$work/openwrt" bash "$work/openwrt/scripts/getver.sh")"
expected_openwrt_revision="r1-${pin:0:10}"
echo "PUBLIC_OPENWRT_SOURCE_REVISION=$openwrt_revision"
if [[ "$openwrt_revision" != "$expected_openwrt_revision" ]]; then
  echo "PUBLIC_OPENWRT_REVISION_MISMATCH expected=$expected_openwrt_revision actual=$openwrt_revision" >&2
  exit 1
fi
export REVISION="$openwrt_revision"
export SOURCE_DATE_EPOCH=0
echo "PUBLIC_OPENWRT_EFFECTIVE_REVISION=$REVISION"
echo "PUBLIC_OPENWRT_EFFECTIVE_SOURCE_DATE_EPOCH=$SOURCE_DATE_EPOCH"
python3 tools/build/stage_mt6990_subtarget.py \
  --tree "$work/openwrt" --report "$work/staging-report.json"
# This public RC disables all package signing. OpenWrt's default base-files
# recipe nevertheless embeds an ephemeral random local APK key in unsigned
# builds. Apply the narrow source patch that omits it unless signed packages
# are enabled; never substitute a deterministic signing key or private key.
# Stage MT6990 first because the staging gate intentionally requires an exact
# clean upstream checkout; the RC patch is a separate, pinned source delta.
git -C "$work/openwrt" apply --check \
  "$GITHUB_WORKSPACE/patches/public-rc/0001-base-files-install-apk-key-only-for-signed-packages.patch"
git -C "$work/openwrt" apply \
  "$GITHUB_WORKSPACE/patches/public-rc/0001-base-files-install-apk-key-only-for-signed-packages.patch"
echo 'PUBLIC_RC_UNSIGNED_APK_KEY_PATCH_APPLIED'
cat > "$work/openwrt/.config" <<'EOF'
CONFIG_TARGET_mediatek=y
CONFIG_TARGET_mediatek_mt6990=y
CONFIG_PACKAGE_busybox=y
CONFIG_PACKAGE_procd=y
CONFIG_PACKAGE_ubus=y
CONFIG_PACKAGE_uci=y
CONFIG_PACKAGE_netifd=y
CONFIG_PACKAGE_dropbear=y
# CONFIG_SIGNED_PACKAGES is not set
# CONFIG_SIGN_EACH_PACKAGE is not set
EOF
umask 022
make -C "$work/openwrt" defconfig
grep -qx 'CONFIG_TARGET_mediatek_mt6990=y' "$work/openwrt/.config"
# The kernel-less package gate must not inherit MediaTek GPIO/LED
# modules or generic router offload modules from parent defaults.
for pkg in kmod-gpio-button-hotplug kmod-leds-gpio kmod-nft-offload; do
  if grep -qE "^CONFIG_PACKAGE_${pkg}=[ym]$" "$work/openwrt/.config"; then
    echo "Unexpected kernel-coupled default in userspace-only build: $pkg" >&2
    exit 1
  fi
done
for pkg in busybox procd ubus uci netifd dropbear; do
  grep -qx "CONFIG_PACKAGE_${pkg}=y" "$work/openwrt/.config" || {
    echo "Missing selected native package: $pkg" >&2
    exit 1
  }
done
# Build OpenWrt's actual host tools, cross-toolchain and target
# packages; no target/install, image recipe, signer or flash step.
make -C "$work/openwrt" -j2 tools/install
make -C "$work/openwrt" -j2 toolchain/install
# The actual OpenWrt procd dependency closure reaches package/kernel/linux
# even without selected kmod defaults. Build the native MT6990 kernel
# first rather than hiding or bypassing its dependency. This is still
# a generic source-stage Image, NOT an Air6-matched DTS/AP firmware.
# Preserve the actual Kbuild failure in hosted logs if a choice or
# driver dependency still blocks the matching native kernel.
make -C "$work/openwrt" -j2 V=s target/linux/compile
if ! find "$work/openwrt/build_dir" -type f \
    -path '*/linux-mediatek_mt6990/linux-*/arch/arm64/boot/Image' \
    -size +0c -print -quit | grep -q .; then
  echo "Native MT6990 kernel Image was not produced" >&2
  exit 1
fi
echo 'PUBLIC_MT6990_NATIVE_KERNEL_IMAGE_BUILD_PASS'
# Now build the real package dependency closure with matching
# OpenWrt kernel headers/modules metadata. No target/install.
make -C "$work/openwrt" -j2 \
  package/system/procd/compile \
  package/network/config/netifd/compile
package_dir="$work/openwrt/bin/packages"
test -d "$package_dir"
for pkg in procd netifd; do
  if ! find "$package_dir" -type f \
      \( -name "${pkg}-*.apk" -o -name "${pkg}_*.ipk" \) \
      -print -quit | grep -q .; then
    echo "Missing actual compiled OpenWrt package: $pkg" >&2
    exit 1
  fi
done
echo 'PUBLIC_MT6990_REAL_OPENWRT_PROCD_NETIFD_PACKAGES_PASS'
echo 'NONINSTALLABLE_PACKAGES_ONLY_NO_DEVICE_PROFILE_NO_SIGNING'
# Close the next material gap: compile the actual first-boot tools
# from the same pinned OpenWrt toolchain, not a synthetic rootfs.
# Do NOT run target/install, build a Device profile or sign an index.
if grep -q '^CONFIG_SIGNED_PACKAGES=y$' "$work/openwrt/.config"; then
  echo 'Package signing unexpectedly enabled' >&2
  exit 1
fi
if grep -q '^CONFIG_SIGN_EACH_PACKAGE=y$' "$work/openwrt/.config"; then
  echo 'Per-package signing unexpectedly enabled' >&2
  exit 1
fi
make -C "$work/openwrt" -j2 \
  package/base-files/compile \
  package/utils/busybox/compile \
  package/system/ubus/compile \
  package/system/uci/compile \
  package/network/services/dropbear/compile
# OpenWrt's rules.mk places nonshared packages (e.g. Dropbear)
# under bin/targets/<board>/<subtarget>/packages, while other
# packages can live in bin/packages. Both are real build outputs.
# Do not mistake a repository-path assumption for a compile failure.
for pkg in busybox ubus uci dropbear; do
  if ! find "$work/openwrt/bin/packages" \
      "$work/openwrt/bin/targets/mediatek/mt6990/packages" \
      -type f \( -name "${pkg}-*.apk" -o -name "${pkg}_*.ipk" \) \
      -print -quit | grep -q .; then
    echo "Missing compiled OpenWrt package: $pkg" >&2
    find "$work/openwrt/bin" -type f \
      \( -name '*.apk' -o -name '*.ipk' \) -print | sort | tail -60 >&2
    exit 1
  fi
done
echo 'PUBLIC_MT6990_FIRST_BOOT_PACKAGES_BUILD_PASS'
# OpenWrt package/install populates only a staging root directory.
# Unlike target/install it cannot produce a device boot/flash image.
# CONFIG_SIGNED_PACKAGES=n prevents package-index signing.
# OpenWrt package ownership must be captured at install time, not
# reconstructed by blanket chown after staging. Keep fakeroot's
# inode metadata in this ephemeral job for packing and verification.
command -v fakeroot >/dev/null || { echo 'P26_BLOCKED_FAKEROOT_UNAVAILABLE' >&2; exit 1; }
# The previous native run failed inside package/install with only
# OpenWrt's generic make error. Preserve the real first failing
# command and stderr in this same run; do not retry a blind build.
# OpenWrt invokes host fakeroot inside package/install. Reuse the
# outer fakeroot daemon so APK ownership metadata survives for p26.
host_fakeroot="$work/openwrt/staging_dir/host/bin/fakeroot"
test -x "$host_fakeroot"
mv "$host_fakeroot" "$host_fakeroot.original"
cat > "$host_fakeroot" <<'FAKEROOT_WRAPPER'
#!/bin/sh
if [ -n "${FAKEROOTKEY:-}" ]; then
  # OpenWrt may invoke fakeroot with -i/-s state options. The
  # outer daemon already owns this metadata, so strip only known
  # fakeroot options before executing the nested command.
  while [ "$#" -gt 0 ]; do
    case "$1" in
      -i|-s|-b) [ "$#" -ge 2 ] || exit 2; shift 2 ;;
      -u|-l) shift ;;
      --) shift; break ;;
      -*) echo "P26_BLOCKED_FAKEROOT_WRAPPER_UNKNOWN_OPTION: $1" >&2; exit 2 ;;
      *) break ;;
    esac
  done
  [ "$#" -gt 0 ] || { echo "P26_BLOCKED_FAKEROOT_WRAPPER_NO_COMMAND" >&2; exit 2; }
  exec "$@"
fi
exec "${0}.original" "$@"
FAKEROOT_WRAPPER
chmod 0755 "$host_fakeroot"
fakeroot -s "$work/p26-fakeroot.state" -- make -C "$work/openwrt" -j1 V=s package/install
mv "$host_fakeroot.original" "$host_fakeroot"
test -s "$work/p26-fakeroot.state"
rootfs="$(find "$work/openwrt/build_dir" -maxdepth 3 \
  -type d -name 'root-mediatek' -print -quit)"
test -n "$rootfs" && test -d "$rootfs"
for executable in bin/busybox sbin/procd sbin/netifd \
                  sbin/ubusd sbin/uci usr/sbin/dropbear; do
  test -s "$rootfs/$executable" || {
    echo "Missing real staged rootfs executable: $executable" >&2
    exit 1
  }
done
# A generic OpenWrt root password may initially be empty. Lock it
# in this ephemeral research stage; SSH must not autostart before
# owner-specific public-key provisioning in a separate process.
# Re-enter the saved package/install fakeroot metadata namespace for
# the shadow edit. Writing outside fakeroot can replace the inode and
# lose the target UID/GID tracked by the package installer.
fakeroot -i "$work/p26-fakeroot.state" -s "$work/p26-fakeroot.state" -- python3 - "$rootfs/etc/shadow" <<'PY'
from pathlib import Path
import sys
path = Path(sys.argv[1])
if not path.is_file() or path.is_symlink():
    raise SystemExit("No safe /etc/shadow in staged rootfs")
lines = path.read_text().splitlines()
found = 0
for index, line in enumerate(lines):
    fields = line.split(":")
    if fields[0] == "root":
        if len(fields) < 2:
            raise SystemExit("Malformed root shadow record")
        fields[1] = "!"
        lines[index] = ":".join(fields)
        found += 1
if found != 1:
    raise SystemExit("Expected exactly one root shadow record")
# Preserve the installed inode: pathlib.write_text() truncates in place,
# but use an explicit descriptor to avoid accidental replacement during
# future refactors. Fakeroot metadata is keyed to this inode.
with path.open("r+", encoding="utf-8") as handle:
    handle.seek(0)
    handle.write("\n".join(lines) + "\n")
    handle.truncate()
print("SBAT6_ROOT_PASSWORD_LOCKED_IN_EPHEMERAL_STAGE")
PY
find "$rootfs/etc/rc.d" -maxdepth 1 -name '*dropbear*' \
  -type l -delete
if find "$rootfs" -type f -path '*/lib/firmware/*' \
    -print -quit | grep -q .; then
  echo 'Unexpected firmware payload in rights-pending rootfs' >&2
  exit 1
fi
# Exercise actual native OpenWrt procd -> ubus -> netifd -> Linux
# bridge in the SAME native Image on isolated QEMU virt. Stage the
# already reviewed research-only boot policy in this ephemeral
# rootfs; the source tree and package archives remain untouched.
# No NIC, DHCP server, NAT, SSH listener, credentials or radio.
test ! -e "$rootfs/etc/rc.d/S10netifd"
test ! -L "$rootfs/etc/rc.d/S10netifd"
test ! -L "$rootfs/etc/config/network"
install -D -m 0755 "$GITHUB_WORKSPACE/config/sbat6-stage/etc/rc.d/S10netifd" \
  "$rootfs/etc/rc.d/S10netifd"
install -D -m 0644 "$GITHUB_WORKSPACE/config/sbat6-stage/etc/config/network" \
  "$rootfs/etc/config/network"
test -x "$rootfs/etc/rc.d/S10netifd"
grep -Fq "config interface 'loopback'" "$rootfs/etc/config/network"
echo 'PUBLIC_MT6990_NATIVE_QEMU_NETIFD_BRIDGE_BOOT_POLICY_STAGED'
tar --sort=name --mtime='@0' --owner=0 --group=0 \
  --numeric-owner -C "$rootfs" -czf "$work/sbat6-rootfs-stage.tar.gz" .
test -s "$work/sbat6-rootfs-stage.tar.gz"
sha256sum "$work/sbat6-rootfs-stage.tar.gz"
echo 'PUBLIC_MT6990_NONINSTALLABLE_ROOTFS_STAGE_BUILD_PASS'
# Same-run provenance is generated from the actual installed APK database.
# This is a private intermediate receipt, not proof of p26 manufacture.
python3 - "$rootfs" "$work" "$pin" <<'PY'
import hashlib
import json
from pathlib import Path
import sys
root, work, pin = Path(sys.argv[1]), Path(sys.argv[2]), sys.argv[3]
database = root / "lib/apk/db/installed"
if not database.is_file() or database.is_symlink():
    raise SystemExit("P26_BLOCKED_REAL_INSTALLED_PACKAGE_DB_MISSING")
raw = database.read_bytes()
if not raw:
    raise SystemExit("P26_BLOCKED_EMPTY_INSTALLED_PACKAGE_DB")
packages = sorted(set(
    line[2:].strip() for line in raw.decode("utf-8").splitlines()
    if line.startswith("P:") and line[2:].strip()
))
required = {"base-files", "busybox", "procd", "ubus", "uci",
            "netifd", "dropbear"}
if not required.issubset(packages):
    raise SystemExit("P26_BLOCKED_INSTALLED_PACKAGE_INVENTORY_INCOMPLETE:"
                     + ",".join(sorted(required - set(packages))))
record = {
    "openwrt_commit": pin,
    "source_built": True,
    "package_install": True,
    "packages": packages,
    "feeds": {},
    "installed_db_sha256": hashlib.sha256(raw).hexdigest(),
    "workflow_checkout_sha": __import__("os").environ["GITHUB_SHA"],
    "provenance_scope": "SAME_RUN_EPHEMERAL_NATIVE_PACKAGE_INSTALL",
}
(work / "p26-source-receipt.json").write_text(
    json.dumps(record, sort_keys=True, indent=2) + "\n")
print("P26_SAME_RUN_PACKAGE_INSTALL_RECEIPT_READY",
      len(packages), record["installed_db_sha256"])
PY
# Pre-pack A/B diagnostic: isolate filesystem drift from SquashFS drift.
# Aggregate hashes only; no rootfs payloads or paths are published.
fakeroot -i "$work/p26-fakeroot.state" -- python3 - "$rootfs" <<'PY'
import hashlib
import os
import stat
import sys
from pathlib import Path
root = Path(sys.argv[1])
stable = hashlib.sha256()
with_times = hashlib.sha256()
# Separate content drift from mode/owner/link drift without logging paths.
content_only = hashlib.sha256()
metadata_only = hashlib.sha256()
count = 0
for base, dirs, files in os.walk(root, followlinks=False):
    dirs.sort()
    files.sort()
    for name in ([None] if Path(base) == root else []) + sorted(dirs + files):
        path = Path(base) if name is None else Path(base) / name
        info = path.lstat()
        kind = stat.S_IFMT(info.st_mode)
        if kind not in (stat.S_IFREG, stat.S_IFDIR, stat.S_IFLNK):
            raise SystemExit("P26_REPRO_UNSUPPORTED_FILE_TYPE")
        fields = [("." if name is None else path.relative_to(root).as_posix()), str(kind),
                  str(stat.S_IMODE(info.st_mode)), str(info.st_uid),
                  str(info.st_gid)]
        if stat.S_ISLNK(info.st_mode):
            fields.append(os.readlink(path))
        elif stat.S_ISREG(info.st_mode):
            digest = hashlib.sha256()
            with path.open("rb") as stream:
                for chunk in iter(lambda: stream.read(1048576), b""):
                    digest.update(chunk)
            fields.append(digest.hexdigest())
        row = ("\0".join(fields) + "\n").encode("utf-8", "surrogateescape")
        stable.update(row)
        with_times.update(row)
        # Preserve path identity in both projections to detect swaps.
        identity = fields[0].encode("utf-8", "surrogateescape") + b"\0"
        metadata_only.update(identity + ("\0".join(fields[1:5]) + "\n").encode("utf-8", "surrogateescape"))
        content_only.update(identity + ("\0".join(fields[5:]) + "\n").encode("utf-8", "surrogateescape"))
        with_times.update((str(info.st_mtime_ns) + "\n").encode())
        count += 1
print("PUBLIC_P26_PREPACK_TREE_ENTRY_COUNT=" + str(count))
print("PUBLIC_P26_PREPACK_TREE_CONTENT_METADATA_SHA256=" + stable.hexdigest())
print("PUBLIC_P26_PREPACK_TREE_CONTENT_ONLY_SHA256=" + content_only.hexdigest())
print("PUBLIC_P26_PREPACK_TREE_METADATA_ONLY_SHA256=" + metadata_only.hexdigest())
print("PUBLIC_P26_PREPACK_TREE_WITH_MTIME_SHA256=" + with_times.hexdigest())
PY
# Deterministic path-hash buckets locate content drift without logging paths.
# Run under the same fakeroot state as the aggregate pre-pack check.
fakeroot -i "$work/p26-fakeroot.state" -- python3 "$GITHUB_WORKSPACE/tools/build/repro_buckets.py" \
  "$rootfs" --manifest-output "$work/p26-tree-manifest.json"
# Produce an ephemeral real p26 from THIS job's actual package/install
# root, then independently read back its full 128 MiB and filesystem.
# No Actions artifact, cache, release, signing, or device interaction.
# Extract Ubuntu's packaged squashfs-tools without root privileges.
# Reuse native tools if present; keep all binaries inside this job.
if ! command -v mksquashfs >/dev/null || ! command -v unsquashfs >/dev/null; then
  mkdir -p "$work/squashfs-deb" "$work/squashfs-tools"
  (cd "$work/squashfs-deb" && apt download squashfs-tools)
  deb="$(find "$work/squashfs-deb" -maxdepth 1 -name 'squashfs-tools_*.deb' -print -quit)"
  test -n "$deb" && test -s "$deb"
  dpkg-deb -x "$deb" "$work/squashfs-tools"
  export PATH="$work/squashfs-tools/usr/bin:$PATH"
fi
command -v mksquashfs
command -v unsquashfs
test -x "$GITHUB_WORKSPACE/tools/build/pack_p26_rootfs.py" || \
  test -f "$GITHUB_WORKSPACE/tools/build/pack_p26_rootfs.py"
install -d -m 0700 "$work/private-p26"
fakeroot -i "$work/p26-fakeroot.state" -- python3 "$GITHUB_WORKSPACE/tools/build/pack_p26_rootfs.py" \
  --rootfs "$rootfs" \
  --source-receipt "$work/p26-source-receipt.json" \
  --output "$work/private-p26/packed"
test "$(stat -c %s "$work/private-p26/packed/rootfs_a.p26")" -eq 134217728
if test -e "$rootfs/etc/apk/keys/public-key.pem"; then
  echo 'Unsigned P26 unexpectedly contains generated local APK trust key' >&2
  exit 1
fi
python3 "$GITHUB_WORKSPACE/tools/build/public_p26_diagnostics.py" \
  "$rootfs" --output "$work/p26-diagnostics.json"
echo 'PUBLIC_P26_REPRO_DIAGNOSTICS_READY'
fakeroot -i "$work/p26-fakeroot.state" -- python3 "$GITHUB_WORKSPACE/tools/build/verify_p26_independent.py" \
  --rootfs "$rootfs" \
  --p26 "$work/private-p26/packed/rootfs_a.p26" \
  --squashfs "$work/private-p26/packed/rootfs.squashfs" \
  --producer-receipt "$work/private-p26/packed/p26-receipt.json" \
  --attestation "$work/private-p26/packed/p26-independent-attestation.json"
python3 - "$work/private-p26/packed/p26-receipt.json" \
  "$work/private-p26/packed/p26-independent-attestation.json" <<'PY'
import hashlib
import json
from pathlib import Path
import re
import sys
source, independent = map(Path, sys.argv[1:])
producer = json.loads(source.read_text())
verified = json.loads(independent.read_text())
digest = producer.get("p26_sha256")
if (not isinstance(digest, str) or re.fullmatch(r"[0-9a-f]{64}", digest) is None
        or verified.get("p26_sha256") != digest
        or verified.get("producer_receipt_sha256") != hashlib.sha256(source.read_bytes()).hexdigest()
        or producer.get("status") != "P26_PACKED_AWAIT_INDEPENDENT_FS_READBACK"
        or verified.get("status") != "P26_INDEPENDENT_FS_READBACK_VERIFIED"
        or verified.get("verification") != "INDEPENDENT_FULL_PARTITION_AND_EXTRACTED_METADATA"
        or type(producer.get("partition_bytes")) is not int
        or producer["partition_bytes"] != 134217728
        or type(verified.get("partition_bytes")) is not int
        or verified["partition_bytes"] != 134217728
        or verified.get("signed") is not False
        or verified.get("hardware") != "NONE"):
    raise SystemExit("P26_BLOCKED_SAME_RUN_ATTESTATION_MISMATCH")
print("PUBLIC_P26_ATTESTED_SAME_RUN_READBACK_PASS", digest)
PY
echo 'PUBLIC_MT6990_REAL_SOURCE_BUILT_P26_INDEPENDENT_READBACK_PASS'
echo 'LIMIT: ephemeral unsigned p26 only; no physical boot, Wi-Fi, signing or distribution'
# Build an external diagnostic PID1 cpio with the SAME pinned
# OpenWrt cross-toolchain as the native MT6990 kernel Image.
# It is not a procd boot test or a device-installable image.
# The previous native run built Image/rootfs successfully, then
# failed silently in this new gate. Resolve only the actual MT6990
# kernel directory and report each failed prerequisite explicitly.
kernel="$work/openwrt/build_dir/target-aarch64_cortex-a55_musl/linux-mediatek_mt6990/linux-6.18.60"
if ! test -s "$kernel/arch/arm64/boot/Image"; then
  echo "Missing native MT6990 Image at $kernel" >&2
  exit 1
fi
for required in CONFIG_ARCH_MEDIATEK=y CONFIG_BLK_DEV_INITRD=y; do
  if ! grep -qx "$required" "$kernel/.config"; then
    echo "Native kernel config lacks $required" >&2
    grep -E '^(# )?CONFIG_(ARCH_MEDIATEK|BLK_DEV_INITRD)' "$kernel/.config" >&2 || true
    exit 1
  fi
done
echo 'PUBLIC_MT6990_NATIVE_KERNEL_CONFIG_FOR_PID1_PASS'
compiler="$(find "$work/openwrt/staging_dir" -maxdepth 4 \
  -name 'aarch64-openwrt-linux-musl-gcc' -print -quit)"
if ! test -n "$compiler" || ! test -x "$compiler"; then
  echo 'Missing native OpenWrt AArch64 musl cross compiler' >&2
  find "$work/openwrt/staging_dir" -maxdepth 4 -name '*-gcc' -print >&2
  exit 1
fi
cross="$(dirname "$compiler")/aarch64-openwrt-linux-musl-"
if ! test -x "${cross}ld"; then
  echo "Missing matching AArch64 linker: ${cross}ld" >&2
  exit 1
fi
echo 'PUBLIC_MT6990_NATIVE_PID1_TOOLCHAIN_READY'
"$compiler" -nostdlib -ffreestanding -fno-builtin \
  -fno-stack-protector -fno-pic -static -O2 -no-pie \
  -Wl,-e,_start -Wl,--build-id=none \
  -o "$work/air6-init.elf" \
  "$GITHUB_WORKSPACE/scripts/air6-diagnostic-init.c"
python3 - "$work/air6-init.elf" "$work/air6-initramfs.cpio" <<'PY'
import importlib.util
from pathlib import Path
import sys
spec = importlib.util.spec_from_file_location(
    "air6_cpio", Path("scripts/build-minimal-arm64-initramfs.py").resolve())
mod = importlib.util.module_from_spec(spec)
spec.loader.exec_module(mod)
elf = Path(sys.argv[1]).read_bytes()
mod.validate_elf(elf)
raw = mod.make_archive(elf)
assert raw.startswith(b"070701") and b"TRAILER!!!" in raw
Path(sys.argv[2]).write_bytes(raw)
print("PUBLIC_MT6990_NATIVE_DIAGNOSTIC_PID1_CPIO_BUILD_PASS")
PY
test -s "$work/air6-initramfs.cpio"
# Reuse the exact public GPL-labelled MT6990 DTS inputs already
# compiled by arm64-image-build.yml. Rights review stays pending.
donor=https://raw.githubusercontent.com/13179415360/openwrt-mt6990-lg6851f/a40df9a5afb46716dea799acea69f17480df4d82
fetch_checked() {
  local url="$1" dest="$2" expected="$3"
  curl --fail --silent --show-error --location --retry 3 \
    --max-time 90 "$url" -o "$dest"
  test "$(git hash-object "$dest")" = "$expected" || {
    echo "Pinned MT6990 DT input mismatch: $dest" >&2; exit 1;
  }
}
test ! -e "$kernel/arch/arm64/boot/dts/mediatek/mt6990.dtsi"
fetch_checked "$donor/target/linux/mediatek/patches-6.18/969-arm64-dts-mediatek-add-mt6990-soc.patch" \
  "$work/mt6990-soc.patch" 4f24ec8183c5495a312ec5f1109164d7b770a770
mkdir -p "$kernel/include/dt-bindings/clock" "$kernel/include/dt-bindings/power"
fetch_checked "$donor/target/linux/mediatek/files-6.18/include/dt-bindings/clock/mt6990-clk.h" \
  "$kernel/include/dt-bindings/clock/mt6990-clk.h" eea7fbe58a5d5b7357c5ddb83eff6ffb74b3801a
fetch_checked "$donor/target/linux/mediatek/files-6.18/include/dt-bindings/power/mt6990-power.h" \
  "$kernel/include/dt-bindings/power/mt6990-power.h" c221b322fb437683d052ec4241a33afaecb33979
python3 - "$work/mt6990-soc.patch" "$kernel/arch/arm64/boot/dts/mediatek/mt6990.dtsi" <<'PY'
from pathlib import Path
import sys
lines = Path(sys.argv[1]).read_text().splitlines()
start = next((i for i, s in enumerate(lines) if s.startswith("@@ -0,0 +1,")), None)
if start is None:
    raise SystemExit("Pinned MT6990 SoC patch lacks expected new-file hunk")
body = [s[1:] for s in lines[start + 1:] if s.startswith("+")]
if len(body) < 400 or not body[0].startswith("// SPDX-License-Identifier:"):
    raise SystemExit("Unexpected MT6990 SoC DTSI")
Path(sys.argv[2]).write_text("\n".join(body) + "\n")
PY
for dts in mt6990-air-terminal-6.dts mt6990-air-terminal-6-ethernet-test.dts; do
  test ! -e "$kernel/arch/arm64/boot/dts/mediatek/$dts"
  cp "$GITHUB_WORKSPACE/board/$dts" \
    "$kernel/arch/arm64/boot/dts/mediatek/$dts"
done
cat >> "$kernel/arch/arm64/boot/dts/mediatek/Makefile" <<'EOF'
# Air6 compile-only candidate DTBs, not device image recipes.
dtb-$(CONFIG_ARCH_MEDIATEK) += mt6990-air-terminal-6.dtb
dtb-$(CONFIG_ARCH_MEDIATEK) += mt6990-air-terminal-6-ethernet-test.dtb
EOF
PATH="$(dirname "$compiler"):$PATH" \
  make -C "$kernel" ARCH=arm64 CROSS_COMPILE="$cross" -j2 dtbs
for dtb in mt6990-air-terminal-6.dtb mt6990-air-terminal-6-ethernet-test.dtb; do
  dtbpath="$kernel/arch/arm64/boot/dts/mediatek/$dtb"
  test -s "$dtbpath"
  python3 - "$dtbpath" <<'PY'
from pathlib import Path
import sys
blob = Path(sys.argv[1]).read_bytes()
assert blob[:4] == bytes.fromhex("d00dfeed"), "not a DTB"
assert b"softbank,air-terminal-6\x00" in blob
assert b"mediatek,mt7531\x00" in blob
print("PUBLIC_MT6990_NATIVE_AIR6_DTB_CONTENT_PASS", sys.argv[1])
PY
done
sha256sum "$kernel/arch/arm64/boot/Image" \
  "$kernel/arch/arm64/boot/dts/mediatek/mt6990-air-terminal-6.dtb" \
  "$kernel/arch/arm64/boot/dts/mediatek/mt6990-air-terminal-6-ethernet-test.dtb" \
  "$work/air6-initramfs.cpio"
echo 'PUBLIC_MT6990_SAME_OPENWRT_KERNEL_IMAGE_AIR6_DTBS_PID1_BUILD_PASS'
echo 'LIMIT: external diagnostic PID1, no procd boot; DTB driver/clock/genpd/radio not integrated'
# Material next stage: archive the ACTUAL OpenWrt package/install
# rootfs as a procd-PID1 initramfs, not the freestanding diagnostic
# ELF. It shares the native kernel toolchain/package build above.
# No target/install, image recipe, signing, upload or device access.
python3 - "$rootfs" "$work/air6-procd-initramfs.cpio" <<'PY'
import importlib.util
import os
from pathlib import Path
import stat
import struct
import sys

root, output = Path(sys.argv[1]), Path(sys.argv[2])
if not root.is_dir() or root.is_symlink() or output.exists():
    raise SystemExit("Unsafe procd initramfs staging paths")
for name in ("sbin/procd", "sbin/netifd", "sbin/ubusd",
             "bin/busybox", "etc/shadow", "lib/ld-musl-aarch64.so.1"):
    path = root / name
    if not path.exists() or not path.is_file():
        raise SystemExit("Missing procd runtime dependency: " + name)
init = root / "sbin/init"
if not init.is_symlink() and not init.is_file():
    raise SystemExit("Native rootfs lacks /sbin/init (procd PID1)")
if init.is_symlink() and os.readlink(init) not in (
        "procd", "/sbin/procd", "sbin/procd"):
    raise SystemExit("Unexpected /sbin/init link: " + os.readlink(init))
if (root / "init").exists() or (root / "init").is_symlink():
    raise SystemExit("Refusing to overwrite existing /init")
# Diagnose the actual staged package bytes, not the toolchain name.
# The previous native run reached this gate but rejected procd;
# preserve the AArch64 requirement and expose only public ELF metadata.
for name in ("sbin/init", "sbin/procd", "sbin/netifd", "sbin/ubusd"):
    path = root / name
    blob = path.read_bytes()[:64]
    ident = blob[:6].hex()
    machine = (struct.unpack_from("<H", blob, 18)[0]
               if len(blob) >= 20 else None)
    print("NATIVE_ROOTFS_ELF_METADATA", name,
          "ident=" + ident, "machine=" + str(machine),
          "symlink=" + str(path.is_symlink()),
          "size=" + str(path.stat().st_size))
    if ident != "7f454c460201" or machine != 183:
        raise SystemExit("Non-AArch64 native executable: " + name)
shadow = (root / "etc/shadow").read_text().splitlines()
if sum(line.startswith("root:!:") for line in shadow) != 1:
    raise SystemExit("root password is not locked")
if any((root / "etc/rc.d").glob("*dropbear*")):
    raise SystemExit("Dropbear autostart is not disabled")
if any((root / "lib/firmware").rglob("*")) if (
        root / "lib/firmware").exists() else False:
    raise SystemExit("Radio firmware unexpectedly present")
spec = importlib.util.spec_from_file_location(
    "air6_newc", Path("scripts/build-minimal-arm64-initramfs.py").resolve())
mod = importlib.util.module_from_spec(spec)
spec.loader.exec_module(mod)
entries = {}
for path in root.rglob("*"):
    name = path.relative_to(root).as_posix()
    info = path.lstat()
    if stat.S_ISDIR(info.st_mode):
        payload = b""
    elif stat.S_ISLNK(info.st_mode):
        payload = os.fsencode(os.readlink(path))
    elif stat.S_ISREG(info.st_mode):
        payload = path.read_bytes()
    else:
        raise SystemExit("Unsupported rootfs special file: " + name)
    entries[name] = (info.st_mode, payload, 0, 0)
for name in ("dev", "proc", "sys"):
    entries.setdefault(name, (stat.S_IFDIR | 0o755, b"", 0, 0))
for name, major, minor, perms in (
        ("dev/console", 5, 1, 0o600), ("dev/null", 1, 3, 0o666)):
    entries.setdefault(name, (stat.S_IFCHR | perms, b"", major, minor))
entries["init"] = (stat.S_IFLNK | 0o777, b"sbin/init", 0, 0)
archive = bytearray()
for ino, name in enumerate(sorted(entries), 1):
    mode, payload, major, minor = entries[name]
    archive += mod.newc_entry(name, mode, payload, ino, major, minor)
archive += mod.newc_entry("TRAILER!!!", 0, ino=len(entries) + 1)
if len(archive) > 256 * 1024 * 1024:
    raise SystemExit("Procd initramfs exceeds 256 MiB safety limit")
output.write_bytes(archive)
print("PUBLIC_MT6990_NATIVE_PROCD_PID1_INITRAMFS_BUILD_PASS",
      "entries=" + str(len(entries)), "bytes=" + str(len(archive)))
PY
test -s "$work/air6-procd-initramfs.cpio"
sha256sum "$work/air6-procd-initramfs.cpio"
# Integrate actual MT6990 analog PHY and IFRAO clock providers into
# the SAME native OpenWrt 6.18.60 kernel that embeds procd below.
# This reuses the pinned GPL-labelled source/patches already built
# in the separate upstream v6.18 Image job; no private binaries.
# No Device profile, firmware payload, signer or artifact upload.
bash "$GITHUB_WORKSPACE/scripts/stage-native-mt6990-phy-ifrao.sh" "$kernel"
"$kernel/scripts/config" --file "$kernel/.config" \
  --enable ARCH_MEDIATEK --enable MFD_SYSCON \
  --enable GENERIC_PHY --enable COMMON_CLK_MEDIATEK \
  --enable PHY_MTK_MT6990_SGMII \
  --enable COMMON_CLK_MT6990_IFRAO_AIR6_RESEARCH \
  --enable IPV6 --enable BRIDGE --disable HSR \
  --enable NET_DSA --enable NET_DSA_MT7530 \
  --enable NET_DSA_MT7530_MDIO \
  --enable NET_VENDOR_MEDIATEK --enable NET_MEDIATEK_SOC \
  --enable PCS_MTK_LYNXI \
  --enable ARM_AMBA --enable TTY \
  --enable SERIAL_AMBA_PL011 --enable SERIAL_AMBA_PL011_CONSOLE \
  --enable DEVTMPFS --enable DEVTMPFS_MOUNT \
  --enable TMPFS --enable PROC_FS --enable SYSFS \
  --enable BINFMT_ELF --enable UNIX
# Material kernel/userspace integration: rebuild this SAME native
# MT6990 OpenWrt Image with the real procd PID1 cpio embedded by
# Kbuild. This is a separate ephemeral research Image, never an
# OpenWrt Device profile, LK payload, flashable or signed firmware.
base_image_sha="$(sha256sum "$kernel/arch/arm64/boot/Image" | cut -d' ' -f1)"
test -s "$kernel/scripts/config"
"$kernel/scripts/config" --file "$kernel/.config" \
  --set-str INITRAMFS_SOURCE "$work/air6-procd-initramfs.cpio"
PATH="$(dirname "$compiler"):$PATH" \
  make -C "$kernel" ARCH=arm64 CROSS_COMPILE="$cross" olddefconfig
grep -Fx "CONFIG_INITRAMFS_SOURCE=\"$work/air6-procd-initramfs.cpio\"" \
  "$kernel/.config"
grep -qx 'CONFIG_BLK_DEV_INITRD=y' "$kernel/.config"
PATH="$(dirname "$compiler"):$PATH" \
  make -C "$kernel" ARCH=arm64 CROSS_COMPILE="$cross" -j2 Image
test -s "$kernel/usr/initramfs_data.o"
test -s "$kernel/arch/arm64/boot/Image"
# Require real built-in objects, not only requested Kconfig symbols.
for option in PHY_MTK_MT6990_SGMII \
              COMMON_CLK_MT6990_IFRAO_AIR6_RESEARCH \
              NET_DSA_MT7530_MDIO NET_MEDIATEK_SOC PCS_MTK_LYNXI; do
  grep -qx "CONFIG_$option=y" "$kernel/.config" || {
    echo "Native MT6990 kernel did not select $option" >&2
    exit 1
  }
done
for object in \
  drivers/phy/mediatek/phy-mtk-mt6990-sgmii.o \
  drivers/clk/mediatek/clk-mt6990-ifrao.o \
  drivers/net/dsa/mt7530.o \
  drivers/net/dsa/mt7530-mdio.o \
  drivers/net/pcs/pcs-mtk-lynxi.o \
  drivers/net/ethernet/mediatek/mtk_eth_soc.o; do
  test -s "$kernel/$object" || {
    echo "Native same-kernel Ethernet/clock object missing: $object" >&2
    exit 1
  }
done
echo 'PUBLIC_MT6990_NATIVE_PHY_IFRAO_SAME_PROCD_IMAGE_KBUILD_PASS'
embedded_image_sha="$(sha256sum "$kernel/arch/arm64/boot/Image" | cut -d' ' -f1)"
if [[ "$embedded_image_sha" == "$base_image_sha" ]]; then
  echo 'Embedded-procd Image unchanged after Kbuild: reject stale output' >&2
  exit 1
fi
sha256sum "$kernel/usr/initramfs_data.o" \
  "$kernel/arch/arm64/boot/Image"
echo 'PUBLIC_MT6990_SAME_KERNEL_EMBEDDED_PROCD_PID1_IMAGE_BUILD_PASS'
# Boot this exact native OpenWrt Image (with its real procd rootfs)
# under QEMU virt. No Air6 DTB is passed: virt uses QEMU-generated
# DT and PL011 console. Require real PID1, netifd and bridge runtime.
# Execute QEMU inside the already locked, unprivileged build container.
# The guest has no network device; the container has no capabilities,
# no-new-privileges, a read-only rootfs and a bounded process count.
for option in SERIAL_AMBA_PL011 SERIAL_AMBA_PL011_CONSOLE \
              DEVTMPFS PROC_FS SYSFS BINFMT_ELF; do
  grep -qx "CONFIG_${option}=y" "$kernel/.config" || {
    echo "QEMU virt guest requires CONFIG_${option}=y" >&2
    exit 1
  }
done
command -v qemu-system-aarch64 >/dev/null
status=0
timeout --signal=TERM --kill-after=5s 120s qemu-system-aarch64 \
  -machine virt -cpu cortex-a57 -accel tcg -m 1024 -smp 2 \
  -display none -serial stdio -monitor none -nic none -no-reboot \
  -kernel "$kernel/arch/arm64/boot/Image" \
  -append "console=ttyAMA0 loglevel=7 panic=1 init=/init sbat6.qemu_bridge_smoke=1" \
  >"$work/native-procd-boot.log" 2>&1 || status=$?
tail -n 120 "$work/native-procd-boot.log"
if [[ "$status" -ne 0 && "$status" -ne 124 ]]; then
  echo "NATIVE_QEMU_PROCD_BOOT_FAIL: QEMU exit $status" >&2
  exit 1
fi
if grep -Eq "Kernel panic|Failed to execute /init" "$work/native-procd-boot.log"; then
  echo "NATIVE_QEMU_PROCD_BOOT_FAIL: kernel could not start PID1" >&2
  exit 1
fi
grep -Fq "Run /init as init process" "$work/native-procd-boot.log" || {
  echo "NATIVE_QEMU_PROCD_BOOT_FAIL: kernel PID1 handoff missing" >&2
  exit 1
}
grep -Eq "procd: - (early|init) -" "$work/native-procd-boot.log" || {
  echo "NATIVE_QEMU_PROCD_BOOT_FAIL: procd runtime evidence missing" >&2
  exit 1
}
echo PUBLIC_MT6990_NATIVE_SAME_IMAGE_QEMU_PROCD_PID1_BOOT_PASS
# Do not mistake a kernel/procd boot for an operational AP userspace.
for marker in SBAT6_PROCD_NETIFD_REGISTERED \
              SBAT6_NETIFD_PROCESS_STABLE_RUNTIME_PASS \
              SBAT6_NETIFD_EMPTY_BRIDGE_RUNTIME_PASS; do
  grep -Fq "$marker" "$work/native-procd-boot.log" || {
    echo "NATIVE_QEMU_NETIFD_BRIDGE_FAIL: missing $marker" >&2
    exit 1
  }
done
echo PUBLIC_MT6990_NATIVE_SAME_IMAGE_QEMU_NETIFD_BRIDGE_RUNTIME_PASS
echo "LIMIT: QEMU virt empty bridge only; no NIC, Air6 DTB, Ethernet traffic, radio or hardware proof"
echo 'LIMIT: QEMU virt cannot establish Air6 bootloader/DTB/AP compatibility'
echo 'LIMIT: native procd QEMU virt boot only; Air6 device boot not tested'
echo 'LIMIT: no device boot, signing, installable image, private material or rights approval'
# RC14 public translation: a *separate* Air6 first-stage initramfs,
# sourced only from this job's native BusyBox/runtime and verified P26.
# The QEMU procd smoke Image above remains a distinct artifact.
sh -n "$GITHUB_WORKSPACE/tools/boot/air6_first_stage.sh"
# The source checkout is mounted read-only in the isolated container. Compile
# in memory so syntax validation cannot try to create __pycache__ there.
python3 -c 'import pathlib,sys; p=pathlib.Path(sys.argv[1]); compile(p.read_text(encoding="utf-8"), str(p), "exec")' \
  "$GITHUB_WORKSPACE/tools/build/build_air6_first_stage.py"
python3 "$GITHUB_WORKSPACE/tools/build/build_air6_first_stage.py" \
  --rootfs "$rootfs" \
  --p26 "$work/private-p26/packed/rootfs_a.p26" \
  --output "$work/air6-first-stage-initramfs.cpio"
test -s "$work/air6-first-stage-initramfs.cpio"
# The following must be available *built in*, not as unavailable
# modules in the initial ramdisk (the first stage does not modprobe).
"$kernel/scripts/config" --file "$kernel/.config" \
  --enable EXT4_FS --enable SQUASHFS --enable SQUASHFS_XZ \
  --enable OVERLAY_FS --enable CRYPTO_SHA256 \
  --enable MMC --enable MMC_BLOCK --enable BLK_DEV_INITRD \
  --enable INITRAMFS_COMPRESSION_XZ
PATH="$(dirname "$compiler"):$PATH" \
  make -C "$kernel" ARCH=arm64 CROSS_COMPILE="$cross" olddefconfig
for option in EXT4_FS SQUASHFS SQUASHFS_XZ OVERLAY_FS \
              MMC MMC_BLOCK BLK_DEV_INITRD INITRAMFS_COMPRESSION_XZ; do
  grep -qx "CONFIG_$option=y" "$kernel/.config" || {
    echo "P25_BLOCKED_MISSING_FIRST_STAGE_BUILTIN_$option" >&2
    exit 1
  }
done
"$kernel/scripts/config" --file "$kernel/.config" \
  --set-str INITRAMFS_SOURCE "$work/air6-first-stage-initramfs.cpio"
PATH="$(dirname "$compiler"):$PATH" \
  make -C "$kernel" ARCH=arm64 CROSS_COMPILE="$cross" olddefconfig
PATH="$(dirname "$compiler"):$PATH" \
  make -C "$kernel" ARCH=arm64 CROSS_COMPILE="$cross" -j2 Image
test -s "$kernel/usr/initramfs_data.o"
gzip -n -9 -c "$kernel/arch/arm64/boot/Image" > "$work/air6-native-Image.gz"
python3 "$GITHUB_WORKSPACE/tools/boot/verify_kernel_initramfs.py" \
  --object "$kernel/usr/initramfs_data.o" \
  --vmlinux "$kernel/vmlinux" \
  --image "$kernel/arch/arm64/boot/Image" \
  --kernel-gz "$work/air6-native-Image.gz" \
  --cpio "$work/air6-first-stage-initramfs.cpio" \
  --compression xz
sha256sum "$work/air6-first-stage-initramfs.cpio" \
  "$kernel/arch/arm64/boot/Image"
echo 'PUBLIC_AIR6_FIRST_STAGE_KERNEL_IMAGE_SOURCE_BUILT_PASS'
# Preserve the failing command/line when the next P25 stage exits
# before it can print its own blocker marker. No binary disclosure.
trap 'rc=$?; echo "PUBLIC_PAIR_POST_KERNEL_FAILURE line=$LINENO status=$rc command=$BASH_COMMAND" >&2' ERR
echo 'PUBLIC_PAIR_POST_KERNEL_STAGE_ENTER'
# Unsigned P25 only when the caller supplies both a validated exact
# boot-v2 configuration and the separately hash-pinned DTB prefix.
# Neither private config nor vendor prefix is stored in this repo.
: > "$work/air6-native-empty-ramdisk"
native_dtb="$kernel/arch/arm64/boot/dts/mediatek/mt6990-air-terminal-6.dtb"
# The legacy owner-reference path needs the native 6.18.60 DTB.
# The default public path builds its own 6.18.63 DTB instead.
if test -n "${SBAT6_P25_BOOT_V2_CONFIG:-}" && \
   test -n "${SBAT6_P25_DTB_SECTION_PREFIX:-}" && \
   test -n "${SBAT6_P25_REFERENCE_AUDIT:-}"; then
  test -s "$native_dtb" || { echo "P25_BLOCKED_NATIVE_REFERENCE_DTB_MISSING" >&2; exit 1; }
  test -f "$SBAT6_P25_BOOT_V2_CONFIG"
  test -f "$SBAT6_P25_DTB_SECTION_PREFIX"
  test -f "$SBAT6_P25_REFERENCE_AUDIT"
  python3 "$GITHUB_WORKSPACE/tools/boot/verify_p25_profile_provenance.py" \
    --config "$SBAT6_P25_BOOT_V2_CONFIG" \
    --prefix "$SBAT6_P25_DTB_SECTION_PREFIX" \
    --audit-receipt "$SBAT6_P25_REFERENCE_AUDIT" \
    --public-dtb "$native_dtb"
  echo 'PUBLIC_P25_REFERENCE_PROFILE_CONSISTENCY_ONLY_PASS'
  install -d -m 0700 "$work/private-p25"
  p25="$work/private-p25/boot_a.unsigned.p25"
  python3 "$GITHUB_WORKSPACE/tools/boot/pack_p25_unsigned_v2.py" \
    --kernel "$work/air6-native-Image.gz" \
    --ramdisk "$work/air6-native-empty-ramdisk" \
    --dtb "$native_dtb" \
    --dtb-prefix "$SBAT6_P25_DTB_SECTION_PREFIX" \
    --config "$SBAT6_P25_BOOT_V2_CONFIG" --output "$p25"
  python3 "$GITHUB_WORKSPACE/tools/boot/verify_p25_independent.py" \
    --p25 "$p25" --kernel "$work/air6-native-Image.gz" \
    --ramdisk "$work/air6-native-empty-ramdisk" --dtb "$native_dtb" \
    --dtb-prefix "$SBAT6_P25_DTB_SECTION_PREFIX" \
    --config "$SBAT6_P25_BOOT_V2_CONFIG"
  python3 "$GITHUB_WORKSPACE/tools/build/verify_unsigned_pair.py" \
    --p25 "$p25" --kernel "$work/air6-native-Image.gz" \
    --ramdisk "$work/air6-native-empty-ramdisk" \
    --dtb "$native_dtb" --config "$SBAT6_P25_BOOT_V2_CONFIG" \
    --dtb-prefix "$SBAT6_P25_DTB_SECTION_PREFIX" \
    --p26 "$work/private-p26/packed/rootfs_a.p26" \
    --producer "$work/private-p26/packed/p26-receipt.json" \
    --independent "$work/private-p26/packed/p26-independent-attestation.json" \
    --cpio "$work/air6-first-stage-initramfs.cpio" \
    --initramfs-object "$kernel/usr/initramfs_data.o" \
    --vmlinux "$kernel/vmlinux" \
    --image "$kernel/arch/arm64/boot/Image" \
    --out "$work/private-p25/unsigned-p25-p26-pair.json"
  echo 'PUBLIC_AIR6_SOURCE_P25_P26_FIRST_STAGE_PAIR_BYTE_IDENTITY_PASS'
elif test -n "${SBAT6_P25_BOOT_V2_CONFIG:-}" && \
     test -n "${SBAT6_P25_DTB_SECTION_PREFIX:-}"; then
  echo 'P25_BLOCKED_OWNER_REFERENCE_AUDIT_RECEIPT_UNAVAILABLE'
  printf '%s\n' '## P25 manufacture status' '' \
    'BLOCKED: reference boot-v2 evidence receipt is missing.' \
    'Header observations and prefix rights remain separate gates.' \
    >> "$GITHUB_STEP_SUMMARY"
elif test -n "${SBAT6_P25_BOOT_V2_CONFIG:-}"; then
  echo 'P25_BLOCKED_RC14_DTB_SECTION_PREFIX_UNAVAILABLE'
  printf '%s\n' '## P25 manufacture status' '' \
    'BLOCKED: external DTB section prefix input is missing.' \
    'No candidate P25 or P25/P26 pair receipt was produced.' \
    >> "$GITHUB_STEP_SUMMARY"
else
  # Default PUBLIC path. Debian PR #14's pinned 17-blob, Linux
  # 6.18.63 kernel/NETSYS/PCS/MT7531 and DTB are built locally
  # in this SAME workspace, with this run's P26-bound first-stage.
  # Existing OpenWrt packer, readback and pair verifier remain the
  # source of acceptance; no private reference/prefix is consumed.
  # Reuse this job’s source-built matching OpenWrt toolchain.
  # Public security policy forbids privileged shell in this workflow.
  if ! command -v "$compiler" >/dev/null; then
    echo 'PUBLIC_PAIR_BLOCKED_OPENWRT_COMPILER_UNAVAILABLE' >&2
    exit 1
  fi
  for tool in "${cross}gcc" "${cross}ld"; do
    if ! test -x "$tool"; then
      echo "PUBLIC_PAIR_BLOCKED_CROSS_TOOL_UNAVAILABLE: $tool" >&2
      exit 1
    fi
  done
  # tools/install does not guarantee dtc is selected by the native
  # package dependency closure. Build the pinned OpenWrt host dtc
  # explicitly before the public Debian DTB staging step.
  # The pinned OpenWrt tree does not expose tools/dtc/install as
  # an independently callable make target. Build the host dtc from
  # the already source-built kernel's Kbuild host tools instead.
  PATH="$(dirname "$compiler"):$PATH" \
    make -C "$kernel" ARCH=arm64 CROSS_COMPILE="$cross" scripts/dtc/dtc
  host_dtc="$kernel/scripts/dtc/dtc"
  if ! test -x "$host_dtc"; then
    echo "PUBLIC_PAIR_BLOCKED_HOST_DTC_UNAVAILABLE: $host_dtc" >&2
    exit 1
  fi
  bash -n "$GITHUB_WORKSPACE/scripts/manufacture-public-openwrt-p25-from-debian14.sh"
  echo 'PUBLIC_PAIR_PUBLIC_TOOLCHAIN_PREFLIGHT_PASS'
  echo 'REBUILD_SCOPE=E 6.18.63 real public kernel plus same-run source-built P26'
  echo 'REUSE_PROOF=only same-job verified P26 bytes and first-stage CPIO'
  echo 'CACHE_DECISION=no firmware/outputs cached or uploaded'
  start_epoch="$(date +%s)"
  AIR6_CROSS_COMPILE="$cross" PATH="$(dirname "$host_dtc"):$(dirname "$compiler"):$PATH" \
    bash "$GITHUB_WORKSPACE/scripts/manufacture-public-openwrt-p25-from-debian14.sh" \
      "$work/public-source-61863-p25" \
      "$work/air6-first-stage-initramfs.cpio" \
      "$work/private-p26/packed/rootfs_a.p26" \
      "$work/private-p26/packed/p26-receipt.json" \
      "$work/private-p26/packed/p26-independent-attestation.json"
  echo "PUBLIC_OSS_PAIR_ELAPSED_SECONDS=$(($(date +%s) - start_epoch))"
  python3 -c 'import json,sys; r=json.load(open(sys.argv[1], encoding="utf-8")); k=("p25_sha256","p26_sha256","bound_initramfs_sha256","kernel_image_sha256","initramfs_object_sha256","p25_config_sha256"); assert_all=all(isinstance(r.get(x),str) and len(r[x])==64 for x in k); assert assert_all, "invalid pair metadata"; print("PUBLIC_PAIR_REPRO_METADATA="+json.dumps({x:r[x] for x in k},sort_keys=True,separators=(",",":")))' "$work/public-source-61863-p25/unsigned-pair/same-run-p25-p26-receipt.json"
  echo "PUBLIC_PAIR_REPRO_SOURCE_SHA=$GITHUB_SHA"
  echo "PUBLIC_PAIR_REPRO_RUN_ID=$GITHUB_RUN_ID"
  echo "PUBLIC_PAIR_REPRO_RUN_ATTEMPT=$GITHUB_RUN_ATTEMPT"
  echo "PUBLIC_PAIR_REPRO_RUNNER_NAME=$RUNNER_NAME"
  echo 'PUBLIC_OPENWRT_UNSIGNED_P25_P26_SAME_WORKSPACE_REAL_BUILD_PASS'
  echo 'LIMIT: no device LK boot, physical C/A unit, signing or distribution'
fi
echo 'LIMIT: Air6 bootloader acceptance and hardware cold boot NOT verified'

: "${AIR6_BUILD_ID:?A or B build identity is required}"
runner_host="$(hostname)"
test -n "$runner_host"
runner_host_hash="$(printf '%s' "$runner_host" | sha256sum | cut -c1-16)"
runner_identity="${RUNNER_NAME}:container-host-${runner_host_hash}"
squashfs_version="$(mksquashfs -version 2>&1 | head -n 1)"
compiler_version="$("$compiler" -dumpfullversion)"
pair_dir="$work/public-source-61863-p25/unsigned-pair"
pair_receipt="$pair_dir/same-run-p25-p26-receipt.json"
p25="$pair_dir/boot_a.unsigned.p25"
p26="$work/private-p26/packed/rootfs_a.p26"
build_receipt="$work/independent-build-receipt.json"
python3 "$GITHUB_WORKSPACE/tools/build/create_public_pair_receipt.py" \
  --pair-receipt "$pair_receipt" \
  --p26-tree-manifest "$work/p26-tree-manifest.json" \
  --p25 "$p25" --p26 "$p26" \
  --source-commit "$GITHUB_SHA" --openwrt-commit "$pin" \
  --build-id "$AIR6_BUILD_ID" --runner-name "$runner_identity" \
  --runner-image "$runner_image" --compiler-version "$compiler_version" \
  --openwrt-revision "$REVISION" --p26-diagnostics "$work/p26-diagnostics.json" \
  --squashfs-version "$squashfs_version" \
  --repo-root "$GITHUB_WORKSPACE" > "$build_receipt"
receipt_json="$(cat "$build_receipt")"
test -n "$receipt_json"
if test -n "${GITHUB_OUTPUT:-}"; then
  printf 'receipt_json=%s\n' "$receipt_json" >> "$GITHUB_OUTPUT"
fi
echo "PUBLIC_PAIR_BUILD_RECEIPT=$receipt_json"
echo "PUBLIC_PAIR_BUILD_ELAPSED_SECONDS=$(($(date +%s) - build_started_epoch))"
echo 'LIMIT: receipt only; no firmware artifact, signing, distribution or device writes'
