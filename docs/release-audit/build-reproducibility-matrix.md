# Build reproducibility and dependency matrix

## Current run evidence

The current code/build baseline at review start was commit `4b7172539ca4f59c70b3abc35c70302c35f64812`, PR #242. GitHub Actions Run [#47214930791, run 19](https://github.com/Karin-Laboratory/openwrt-terminal-6/actions/runs/47214930791) completed successfully on that exact commit. Two isolated GitHub-hosted Ubuntu 24.04 workers produced independent receipts and the comparison passed.

| Input/output or check | Pin/evidence | Result | Limit |
| --- | --- | --- | --- |
| Repository source | `4b7172539ca4f59c70b3abc35c70302c35f64812` | PASS | The current audit-doc commit changes documentation only; it was not the subject of Run #19. |
| OpenWrt source | `5799d2da76998be50432b0a3325b42713b4b619b` | PASS in both clean jobs | Does not provide a complete Air6-specific board/profile source closure. |
| Build container | `ubuntu@sha256:168a88cc61bdd95c8f871e3903d4e0a525e340c2b28a70dadd6d1503ecc7c391` | Pinned | Identity is build provenance, not a vendor-rights decision. |
| Ubuntu package snapshot | `20261201T000000Z`; signed InRelease SHA-256 values in `config/public-rc-build-environment.json` | PASS in both jobs | Dependencies are frozen for this build environment; package licensing still needs distribution review. |
| OpenWrt configuration | generated from fixed script; `SOURCE_DATE_EPOCH=0`, `REVISION=r1-5799d2da76`, UTC/C locale | PASS | Only the configured engineering target/selected packages; no signed package index. |
| OpenWrt feed lock | five Git revisions in `config/feeds.lock` | Lock check PASS | Canonical Git remote reachability and all package rights are not independently proven by lock validation. |
| P25 | 33,554,432 bytes; SHA-256 `60505572891f6556d7f7cd5213b7b9deac8c02a64ae6a3f9c91259dca7b0e87b` | A/B byte-identical; readback PASS | Ephemeral unsigned engineering output; not an approved release image. |
| P26 | 134,217,728 bytes; SHA-256 `54bf4da0ffa4a6bcb7ed7129f7c6305e0b21008efeca9637eddf555ab6b557cf` | A/B byte-identical; filesystem readback PASS | Ephemeral unsigned engineering output; not a complete supported product rootfs. |
| Receipt comparison | same fixed source/toolchain/environment and pair hashes | PASS; 0 effective tree/package diffs | Five staging mtime-only differences are recorded diagnostically; SquashFS normalizes timestamps. |
| Host regression tests | `python3 -m unittest discover -s tests -v` | 418 tests PASS (2026-12-04) | Host tests do not establish target runtime or hardware behavior. |
| Head CI | Runs `47214930396`, `47214930128`, `47214930254`, `47214930269`, `47214930791` | All PASS on baseline commit | Existing runs apply to the baseline commit, not this subsequent docs-only audit commit. |
| Source-rights gate | `python3 tools/build/verify_source_catalog.py --public-source` | Expected FAIL: 121 pending entries | This checks declared labels, not law; all remain UNKNOWN in the matrix. |
| Build-completeness gate | `--public-build` | BLOCKED by missing inputs/complete target build | Not an installable or release-complete build. |

## Build process boundary

The workflow performs source acquisition, package compilation/install into an ephemeral staging root, P26 packing/readback, first-stage integration and QEMU smoke checks. It does not run an OEM updater, sign an image, upload a firmware artifact, create a Release, or access a device. It builds a real package/rootfs staging set, but the repository explicitly treats this as noninstallable engineering work pending a complete target, rights, security and hardware gates.

This audit commit only adds `docs/release-audit/*`. The Run #19 code/build inputs are unchanged; the docs-only commit is not represented as a new A/B rebuild.
