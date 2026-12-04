# Public RC source-rights review — 2026-12-04

## Decision

**Firmware redistribution: BLOCKED.** The catalog has 121 source/test/build entries. The current catalog supplies a Git blob identity, an origin label, a declared license, and `rights_review=pending`; it does not establish copyright ownership, contributor authority, permission for copied material, or permission to redistribute a complete firmware image. This review therefore leaves every catalog row `UNKNOWN`. No row was promoted based only on an SPDX label, a successful build, or the fact that the repository is already public.

This is a bounded evidence review, not a legal opinion. It covered the catalog and exact files at baseline commit [`4b7172539ca4f59c70b3abc35c70302c35f64812`](https://github.com/Karin-Laboratory/openwrt-terminal-6/tree/4b7172539ca4f59c70b3abc35c70302c35f64812), `README.md`, `CONTRIBUTING.md`, `LICENSES/`, [`docs/PROVENANCE.md`](../PROVENANCE.md), [`docs/RIGHTS-REVIEW-20261030.md`](../RIGHTS-REVIEW-20261030.md), build and release policy documents, and the P25/P26 build sources. Per-file path, catalog declaration, Git blob ID, SHA-256, evidence links, reason, and required follow-up are in [`rights-matrix.csv`](rights-matrix.csv).

## Inventory and outcomes

| Decision | Entries |
| --- | ---: |
| CLEAR | 0 |
| CONDITIONAL | 0 |
| BLOCKED | 0 catalogued source files individually classified as legally blocked |
| UNKNOWN | 121 |

There are **6 additional missing technical dependencies** in the catalog, outside its 121 file rows: signing/trust integration, complete rights-cleared MT6990 kernel/DT/driver source, complete OpenWrt userland/feed/rootfs build, Wi-Fi firmware and verified Wi-Fi 7 behavior, modem runtime, and verified A/B fallback. These are release blockers; their presence in `missing_dependencies` does not imply that the components are redistributable or that they are all legally blocked. See [`redistribution-blockers.md`](redistribution-blockers.md).

Declared entry totals (not legal findings): 109 MIT / `independent-original`; 4 GPL-2.0-only / `independent-original`; 4 GPL-2.0-only / `modified-gpl-parent-derived`; 2 GPL-2.0-only / `linux-v6.18-derived`; 1 GPL-2.0-only / `research-board-overlay`; 1 GPL-2.0-only / `research-transformer`.

## Evidence review by source class

### Claimed independent original (113 entries)

The catalog declares 109 MIT and 4 GPL-2.0-only files as `independent-original`. The file bytes and repository history can be inspected, and the repository includes MIT and GPL-2.0 text. The existing provenance record explicitly says an `independent-original` label is not conclusive evidence of copyright ownership, including for AI-assisted material. No per-entry author/contributor rights statement or complete third-party-content review was found. **Decision: UNKNOWN.**

### Linux v6.18-derived patches (2 entries)

The repository identifies these as GPL-2.0-only Linux v6.18 driver patches and retains GPL text. That identifies an intended license family and upstream target, but the audit did not establish the exact parent source blob, all copied lines, the new patch authorship/authority, or final upstream disposition. The patch origin is not an endorsement by Linux maintainers. **Decision: UNKNOWN.**

### Modified GPL parent derivatives (4 entries)

The catalog and provenance describe these as changes against a modified GPL parent kernel. The exact parent source and complete derivation chain are not contained in this public repository. A GPL declaration cannot substitute for identifying that parent or verifying the rights of the people who authored the delta. **Decision: UNKNOWN.**

### Research transformer (1 entry)

The provenance says the Python transformer embeds GPL-derived driver helper code and is conservatively marked GPL-2.0-only. The embedded source's precise parent/line mapping and contribution authority are not yet fully established. **Decision: UNKNOWN.**

### Research board overlay (1 entry)

The provenance says the overlay was copied byte-for-byte from `Karin-Laboratory/archive-openwrt-terminal-6-v1` and marked GPL-2.0-only. A public source location and license label are evidence of provenance, not by themselves proof of the full permission chain for that archived work. **Decision: UNKNOWN.**

## Copyright and license conditions observed

- The repository has [`LICENSES/MIT.txt`](../../LICENSES/MIT.txt) and [`LICENSES/GPL-2.0`](../../LICENSES/GPL-2.0), but no blanket statement makes every catalogued file MIT-licensed.
- MIT-covered copies require retaining the applicable copyright and permission notice. The rights holder for each catalogued file still needs to be established.
- GPL-2.0 obligations depend on the actual covered work and distribution. Preserve notices and provide the corresponding source or valid offer where required; exact scope needs a qualified review for the actual distributed image.
- A source-file license does **not** grant redistribution rights for OEM firmware, calibration, signing material, proprietary runtime, or unrelated files incorporated into a firmware image.
- SPDX strings and Git blob IDs are identity/metadata evidence, not proof of ownership, license grant, or legal compliance.

## Review boundary and next actions

This audit did not inspect private contributor agreements, external author correspondence, all historical public PR/Issue/Actions contents, repository administrative settings, every transitive package license, or OEM agreements. Those remain distinct checks. For each entry intended for a source release, obtain an item-specific rights/provenance confirmation or exclude/redesign it; preserve notices. For any binary distribution, separately enumerate the actual image SBOM, all embedded package notices and sources, vendor permissions, and legal review. Do not turn `rights_review` to `approved` automatically.
