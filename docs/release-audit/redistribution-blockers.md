# Redistribution blockers — 2026-12-04

## Current decision

Do not publish a downloadable OpenWrt RC firmware image from this candidate. The independent A/B build is repeatable for its fixed inputs, but rights, complete product inputs, device behavior, and public-release security remain separate and unresolved.

## Blockers

| Blocker | Evidence in current tree | What resolves it |
| --- | --- | --- |
| 121 source entries have pending rights review | [`config/source-catalog.json`](../../config/source-catalog.json), [`rights-matrix.csv`](rights-matrix.csv), [`docs/PROVENANCE.md`](../PROVENANCE.md) | Establish authorship/authority, exact upstream ancestry, notices and compatibility per material included in a proposed source or image distribution; otherwise exclude/redesign. |
| Complete MT6990 kernel/DT/driver source and rights-cleared dependencies absent | `missing_dependencies` in source catalog; [`docs/BUILD-CONTRACT.md`](../BUILD-CONTRACT.md) | Identify and lawfully source the complete base/kernel dependencies and provide a buildable, reviewed source closure. |
| Complete OpenWrt target build/rootfs not established | Current CI intentionally avoids `target/install` and device profile packaging; run #19 is an ephemeral pair build | Complete a supported target/profile build with pinned inputs and a full package/source/license inventory. |
| Vendor/Radio firmware rights unresolved or unavailable | Current source build rejects firmware payloads; Wi-Fi and modem components remain outside the rights-cleared source set | Obtain redistribution permission or use a lawful user-supplied acquisition path; preserve calibration and regulatory boundaries. |
| Modem runtime not established | Source catalog missing dependency `modem-runtime`; technical status | Rights-cleared runtime and package source, followed by separately verified LTE/NR/IPv6 capabilities. |
| Wi-Fi 7 firmware/behavior not established | Source catalog missing dependency `wifi7`; hardware status docs | Lawful firmware source/distribution basis and separate 2.4/5/6 GHz, EHT/MLO, regulatory and client acceptance. |
| Secure management provisioning is design-only for future device images | [`docs/AP-FIRST-SSH-PROVISIONING.md`](../AP-FIRST-SSH-PROVISIONING.md) | Implement key provisioning, unique host keys, interface binding and no-listener-before-provisioning in a full image; test on isolated hardware. |
| Fallback and rescue incomplete | Source catalog missing dependency `fallback`; release gates | Independently demonstrate boot retry/fallback and a safe rescue path on target hardware. |
| General A775 hardware acceptance absent in this session | Host exposes only QEMU tablet and no UART device; see hardware results | Run the read-only acceptance plan on an identified A775, then request separate written approval for any write trial with verified backups and rollback. |
| Broader repository/security governance not audited here | `docs/RELEASE-GATES.md` enumerates repository settings, PR/Issue/log, and disclosure checks | Complete the administrative and historical-content review with evidence before release. |

The existing Alpha3 RC16 release is historical and separate. Its existence does not clear any blocker for this candidate or prove this candidate is an installable general release.
