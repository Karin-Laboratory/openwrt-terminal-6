# Publication and firmware distribution are separate milestones

## Owner-requested public unsigned RC Artifact path (2026-12-03)

The owner has requested a manually dispatched public workflow that produces
unsigned P25/P26 Actions Artifacts after all declared gates pass. This is a
conditional policy change under implementation, not a claim that the current
main branch can publish a valid RC. Existing workflows remain no-upload and
the static policy checker remains active. No Artifact may be uploaded before
the independent A/B comparison and final clean rebuild have verified byte
identity. The new path must also fail closed on unresolved distribution
rights, missing firmware inputs, incomplete hardware/security acceptance or
any structural/image mismatch. Current gate results are recorded in the
[public RC project audit](PUBLIC-RC-BUILD-PROJECT-20261203.md).

> **Current 2026-11-04 distinction:** [Unsigned p25/p26 development](MAINLINE-P25-P26-POLICY.md) may proceed locally and in ephemeral CI. These are **distribution/device-release conditions**, not an authorization gate for writing or testing code. Public PRs require rights for the source disclosed; generated binaries must not be published by routine public CI through artifacts, caches, Releases or registries. Before any later binary distribution, provide corresponding source and notices required by the actual component licenses, whether signed or unsigned.


## Historical source-only gates versus actual RC16 publication (2026-11-13)

On **2026-11-11**, the maintainer published the [Alpha3 RC16 experimental pre-release](https://github.com/Karin-Laboratory/openwrt-terminal-6/releases/tag/sba6d-nora2-rc16-20261110-r1), containing signed P25 and paired P26 images. Therefore the historical statements below saying there is no firmware release or that such images must not be distributed are **older policy/gate positions**, not descriptions of current asset availability. Their technical and compliance concerns **remain open**; the owner-authorized release **does not certify** their completion.

The public source-mainline CI policy remains source-only for its ordinary build workflow, separately from the specific manually published RC16 binary pair. The pre-release is not a validated general installation path: P44 is required, the P43/P44 tool is not bundled, stock SSH persistence and complete third-party rollback are not established, and the separately validated developer P44 LAN/SSH fix is not in the released pair. Start at [START-HERE](../START-HERE.ja.md) and inspect the release notes before considering any device changes.

Current track-by-track integration and self-hosted build evidence: [engineering status 2026-10-27](ENGINEERING-STATUS-20261027.md). Pending runs are not counted as PASS.

For the dated branch-tip, GitHub-conversation and source-equivalent ARM64 build review, see [2026-10-27 additional audit](PREPUBLICATION-REF-AND-BUILD-AUDIT-20261027.md). It is limited in scope and does not clear these gates.

The source-only rights-label subgate is `python3 tools/build/verify_source_catalog.py --public-source`; it is expected to **FAIL** while attribution/redistribution reviews are PENDING. This subgate does not require unfinished firmware features, but a PASS would not supersede the independent security and rights checklist below.

<!-- source-catalog-inventory: inputs=75; pending=75 -->

For the AP-first management release gate, see [key-only first-boot SSH policy](AP-FIRST-SSH-PROVISIONING.md). Public isolated QEMU CI is intentionally credential-free; release-capable private builds must separately validate owner public-key provisioning, unique device host keys, management isolation and recovery before any signer/flash decision.

## Source repository visibility: Public since 2026-10-27

The maintainer elected to make this source-only repository Public on 2026-10-27. The following remain ongoing audit and remediation responsibilities; Public status **does not establish that every item has been cleared**:

- Every reachable Git object/commit/branch/tag and tracked file in **this** new-history repo contains only approved source and no private build-host endpoints, secrets, firmware images, exploitable unpublished vulnerability details or restricted third-party material.
- All PR/Issue text, reviews, Actions run logs/artifacts and old URL redirects are reviewed; an automated repository scanner does not cover those.
- Source and patch copyright, licenses, known third-party provenance, and contributor rights are checked per file.
- Any vendor security findings are coordinated confidentially; technical disclosure is evaluated separately from general OpenWrt source publication.
- GitHub branch protection, approved workflows, Actions permissions and private vulnerability reporting are configured.
- No home/self-hosted privileged runner is automatically targeted by external PRs; public PR CI uses isolated runners with minimal permissions.
- README capabilities and test status match reproducible evidence.

A prior experimental distribution exists outside this repository. Do not assume changing GitHub visibility can revoke or repair already distributed archives.

## Flashable firmware release: blocked even after source publication

Do **not** provide device-installable firmware, signed images, recovery commands or A/B write procedures until:

- Validated device revision, pinning of complete build inputs and legal runtime/firmware sources.
- Credential-secure first boot; no preconfigured shared or blank administrative password.
- Authenticated artifact provenance and reproducible release manifest.
- Proven cold-boot and failure/retry fallback, with a safe rescue process independently reviewed.
- Kernel/userland, Ethernet, Wi-Fi and modem stability, plus appropriate regulatory requirements.
- Separate verification of LTE, 5G NR, IPv6 and Wi-Fi 7 EHT/MLO before making each claim.

The lack of a firmware release is **not** a failure of source-only upstream research.

## CI trust boundary

Use GitHub-hosted, short-lived runners for public source tests and ephemeral unsigned build jobs. No SDK keys, device access, preserved private build paths, firmware signers, shell access to home infrastructure or secret-backed upload actions are authorized in public PR workflows.

## Queued trusted-runner safety condition (2026-10-27)

The clean repository's self-hosted source build was restricted to **manual workflow_dispatch + main + Private** after numerous push-triggered jobs queued without a registered runner. Any **previously queued jobs** created under the old trigger require review and cancellation where applicable, even though the repository has already become Public. Confirm real GitHub Actions queue/runner settings; this document does not certify that historical jobs are cleared. The review must be based on real administrative settings and completed records; the user-owned archived v2 runner's PASS does not establish clean-repo assignment.

## Follow-up after source-only hosted CI recovered (2026-10-30)

- The previously queued self-hosted runs [#40442794789](https://github.com/Karin-Laboratory/openwrt-terminal-6/actions/runs/40442794789) and [#40443522118](https://github.com/Karin-Laboratory/openwrt-terminal-6/actions/runs/40443522118) have since ended with **cancelled** status. These cancellations are not successful ARM64 builds. The Actions run list reports zero `queued` and zero `in_progress` runs as of this checkpoint; it does not establish the state of private runner registration or the repository's administrative settings.
- [GitHub-hosted PR run #40984659074](https://github.com/Karin-Laboratory/openwrt-terminal-6/actions/runs/40984659074) and [main push #40984791183](https://github.com/Karin-Laboratory/openwrt-terminal-6/actions/runs/40984791183) succeeded **with recorded test steps**, including current-history scanning. The original hosted-runner execution blockage (Issue #3) is resolved.
- **Still open in Issue #2:** manual inspection of repository settings, branch/ruleset protections, confidential reporting, source authorship/redistribution rights (catalog snapshot **75** source/test/build entries, all `rights_review=pending`; see [current catalog](../config/source-catalog.json) and [review breakdown](RIGHTS-REVIEW-20261030.md)), PR/Issue and Actions-log content, and coordinated confidential disclosures. Host CI cannot substitute for these reviews. **Firmware release remains NO-GO.**
