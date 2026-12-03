# Air6 public RC build project status (2026-12-03)

This document starts the requested reproducible public RC build project. It is
an implementation status record, not a firmware release announcement. The
only firmware outputs in scope are unsigned P25 (32 MiB) and P26 (128 MiB).
No signing, hardware write, or Release publication is authorized by this
project record.

## Baseline inspected

- Current public `main`: `c345f199f2bb00c63ec4dd5d91a39df01852fbf7`
  (`docs: record 2026-11-21 external Air6 GitHub repository survey`).
- The local checkout was clean before this project branch was created.
- The source catalog has 75 entries; all 75 say `rights_review=pending`.
  This is a label inventory, not a legal conclusion. The normal catalog check
  passes, while `verify_source_catalog.py --public-source` correctly fails
  closed on those pending entries.
- Feed-lock syntax/selection validation passes. It does not establish source
  rights, firmware rights, or a complete build.
- The catalog's six declared build/release dependency gaps are: complete
  rights-cleared MT6990 kernel/DT/driver inputs; pinned OpenWrt feeds/rootfs
  with an independent clean build; rights-cleared Wi-Fi runtime and verified
  EHT/MLO; rights-cleared modem runtime with NR/IPv6 evidence; verified LK
  retry/rescue; and vendor signing trust/SDK rights (signing remains out of
  this unsigned RC scope).
- Existing workflow policy check passes and currently rejects build-output
  uploads. Existing public build jobs do not publish P25/P26 artifacts.
- The original local history scan examined 1,561 commit/blob records and
  reported only three generic test/runtime mount points (`/mnt/air6`,
  `/mnt/p43`, `/mnt/p44`). The project branch narrowed that false-positive
  exception to those exact strings while still rejecting arbitrary developer
  paths. Local current-tree and reachable-ref checks passed.
- PR #241's first hosted source-check run exposed a scope mismatch: the
  checkout used `fetch-depth: 0`, so `git rev-list --all` traversed other
  fetched pull-request refs as well as the PR merge commit. The scanner then
  reported six historic RFC1918/device-endpoint findings in files absent from
  the candidate's ancestry. The log identifies the categories and paths, but
  does not establish whether each old occurrence is sensitive; no values are
  repeated here. Rewriting or suppressing those unrelated histories would be
  inappropriate for this PR. The CI gate is being changed to scan the checked
  out merge commit and its ancestors; `--all-refs` remains available for an
  explicit broader audit and can still report those other-ref findings.

## Relevant open work

| PR | State at inspection | What is actually established | Still missing |
|---|---|---|---|
| [#216](https://github.com/Karin-Laboratory/openwrt-terminal-6/pull/216) | Open, Draft; head `aeb50ef15a4824bf8c87331b55459fd2b15ed85a` | At build commit `86d875801e420ce970fdb62e5942b490dec21252`, run [#43938848355](https://github.com/Karin-Laboratory/openwrt-terminal-6/actions/runs/43938848355) built and independently read back an unsigned P25/P26 pair in one workspace: P25 `33,554,432` bytes, SHA-256 `2d973adcdaf6ff2254a8208cf1d2aef2acdb47444d1d9e029f9e0a09b8dbb61a`; P26 `134,217,728` bytes, SHA-256 `a980e7c57ba48efce768c2b34b552fdc2062d11b9314ea9877cc164520931bfd`. | This is one build, not independent A/B reproducibility. The successful job ran about 2 h 19 min 20 s (22:18:54Z to 00:38:14Z); it did not retain or publish binaries. Air6 physical boot, two-port traffic, Wi-Fi, distribution rights and general-public recovery remain unproven. |
| [#239](https://github.com/Karin-Laboratory/openwrt-terminal-6/pull/239) | Open, Draft; head `6b00bdd05c3afa8396493bb1df51a0a20518c365` | Adds an offline newc comparison tool for ordering and metadata/payload drift. | Synthetic local tests are not actual independent image reproduction or CI proof. |
| [#240](https://github.com/Karin-Laboratory/openwrt-terminal-6/pull/240) | Open, Draft; head `18dad112afcae70b8b18bd01f17333aff09f7864` | Adds validation for newc CRC/checksum metadata and synthetic regressions. | PR description reports CI not yet run; reconcile its dependency chain before integration. |
| [#236–#238](https://github.com/Karin-Laboratory/openwrt-terminal-6/pull/236) | Open, Draft | Add full image readback, inode-reuse rejection, bounded reads and regression tests. | CI and actual independent image comparison remain pending in the PR records. |
| [#234](https://github.com/Karin-Laboratory/openwrt-terminal-6/pull/234) | Open, Draft | Fixes hard-coded Linux build-directory discovery with a local synthetic check. | Full hosted workflow and image manufacture are not established by that check. |
| [#127](https://github.com/Karin-Laboratory/openwrt-terminal-6/pull/127) | Open, Draft | Earlier P26 packer and synthetic tests; later #216 reports actual P26 manufacture. | Review the newer producer as the integration point; do not repeat the old synthetic-only path. |

The pair-build workflow in #216 is not on `main`. The mainline workflows still
cover source checks, selected OpenWrt/kernel/package stages and generic QEMU
smokes; they do not manufacture the requested release pair. Do not combine a
PASS from a PR head with a different main commit and call it a mainline build.

## Functional and publication gaps

- **Ethernet:** public DTS and NETSYS/SGMII candidates are incomplete or
  explicitly experimental. A full Air6 two-port mapping, each port's PHY/PCS
  link, bidirectional traffic, simultaneous traffic and reboot recovery are
  not proven by QEMU or source compilation.
- **Wi-Fi:** public main does not contain redistributable MT7996 firmware or
  device calibration data. The current public status explicitly lacks the
  firmware/EEPROM inputs needed to claim 2.4, 5 or 6 GHz operation. Do not
  substitute another device's blobs or place unlicensed material in an
  artifact.
- **Source and binary rights:** all 75 catalog reviews are pending; the catalog
  is not a copyright or redistribution clearance. Radio firmware/calibration
  rights are separately unresolved. A public image must remain blocked until
  its actual source and binary inputs have documented compatible rights.
- **Hardware/security:** public Air6 boot, both Ethernet ports, all Wi-Fi
  bands, DHCP/bridging isolation, root key-only SSH, first-boot host-key
  generation, and persistence have not passed the requested acceptance tests.
- **History:** the PR scanner covers the checked-out merge commit and its
  ancestors; `--all-refs` covers locally fetched refs when intentionally run.
  Neither mode inspects PR/Issue text, Actions logs, forks, unreachable
  objects, or rights. Those remain separate review items.

## Build and artifact architecture

The requested rule forbids uploading any build artifact before independent A/B
byte identity, yet A and B run on separate ephemeral GitHub-hosted machines.
To honor both requirements without sharing images or using caches, the planned
workflow is:

1. A and B independently build from the same immutable source/config input on
   separate GitHub-hosted runners. Each emits only a small, non-secret JSON
   receipt (source/config/toolchain identities, image sizes and SHA-256) as job
   outputs; no firmware bytes leave either runner.
2. A comparison job checks exact source/config/input identity and complete
   P25/P26 sizes and SHA-256 equality. It also runs structural and pair
   verification against the receipts.
3. Only after comparison and publication/hardware gates pass, a third clean
   hosted job rebuilds the pair, requires its actual bytes to match both
   accepted A/B digests, runs independent readback/structural checks, and then
   uploads the **final** unsigned candidate Artifact. This avoids an
   intermediate image upload, cache, secret, or self-hosted runner.

This adds a third full build. The previous 60-minute target has been removed
by the owner; future runs will report measured duration rather than omit or
reuse required compilation to fit a time budget.

## Work started on this branch

- Narrowed the PR history gate to the checked-out candidate's ancestry after
  hosted CI showed that all fetched PR refs polluted a candidate-specific
  result. Added a separate `--all-refs` mode and a synthetic regression test;
  historical private-endpoint findings remain reportable in that broader mode.
- Kept the existing publication scanner enabled and did not rewrite Git
  history.
- Next implementation order: reconcile the #216 producer with the current
  main base; integrate and run #236–#240 readback/newc diagnostics; freeze
  build-container and host dependency inputs; build the A/B/third-build
  workflow behind fail-closed rights/hardware gates; then address the actual
  Ethernet/Wi-Fi blockers without importing private binaries.

Current status: `SAME_WORKSPACE_PAIR=PASS` (PR #216 evidence only),
`INDEPENDENT_AB_REPRODUCTION=NOT_TESTED`,
`PUBLIC_ARTIFACT=BLOCKED`, `ETHERNET_HARDWARE=NOT_TESTED`,
`WIFI_2G_5G_6G=BLOCKED`, `DISTRIBUTION_RIGHTS=BLOCKED`.
