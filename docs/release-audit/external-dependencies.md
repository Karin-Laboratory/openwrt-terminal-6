# External build/runtime dependencies

| Dependency | Identity in current build | Use and status | Rights/distribution status |
| --- | --- | --- | --- |
| OpenWrt source | `openwrt/openwrt` commit `5799d2da76998be50432b0a3325b42713b4b619b` | Shallow-fetch, stage target changes, build tools/kernel/packages and rootfs inputs | Upstream source licensing is not a blanket review of Air6 patches or the resulting image. |
| Ubuntu build container | OCI digest `sha256:168a88cc61bdd95c8f871e3903d4e0a525e340c2b28a70dadd6d1503ecc7c391` | Fixed host tools/build environment | Container is a build dependency, not packaged in P25/P26. |
| Ubuntu apt snapshot | `https://snapshot.ubuntu.com/ubuntu/20261201T000000Z` with pinned InRelease hashes | Build utilities and verification tools | Effective inventory is included in receipts; each distributed component still has its own license obligations. |
| Pinned OpenWrt feeds | `packages`, `luci`, `routing`, `telephony`, `video` revisions in `config/feeds.lock` | Source-only proposed lock/preflight; not all are installed in the present independent build | Canonical remote verification and package-level rights review remain open. |
| MT6990 SoC source snippets | Public pinned donor patch/header blob IDs verified by build scripts | Transient syntax/source checks only; no full donor checkout | Exact provenance is documented in `docs/PROVENANCE.md`; do not mirror vendor binaries or other donor content. |
| Linux kernel/board integration | Limited pinned headers/patch context and independently authored board sources | Incomplete for a supported Air6 kernel/DT product image | Full rights-cleared MT6990 kernel, bindings, clocks/reset/PHY and driver dependency closure is missing. |
| Wi-Fi firmware/calibration | Not included in catalogued public build inputs | Not built/tested for hardware in Run #19 | Redistribution and regulatory conditions unresolved; calibration remains device-specific and excluded. |
| Modem runtime/firmware | Not included in catalogued public build inputs | No complete modem runtime build | Rights-cleared runtime and redistribution basis missing; no NR/IPv6 claim. |
| Signing / OEM trust | No signing keys or signature operations in workflow | Out of scope | Must remain private; lawful SDK/trust boundary and release signing process are separate and unresolved. |

Run #19 records the actual effective environment and package closure for both independent jobs. Its success means the same recorded engineering inputs yielded byte-identical ephemeral images; it does not supply redistributable copies of excluded dependencies or clear a firmware release.
