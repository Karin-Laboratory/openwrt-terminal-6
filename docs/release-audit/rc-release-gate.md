# Public RC release gate

**Decision: BLOCKED.** Keep PR #242 Draft. Do not publish firmware assets, sign, tag, or merge as a release action.

| Gate | Status | Evidence / remaining work |
| --- | --- | --- |
| Source identity and host tests | PASS | Exact baseline commit, catalog identity check, 418 host tests. |
| Independent A/B build | PASS for baseline commit | Run #19; identical P25/P26 hashes and receipts. |
| Public source rights review | BLOCKED | 121 entries remain UNKNOWN; no blanket clearance. |
| Complete firmware source/dependency closure | BLOCKED | Full MT6990 kernel/DT/driver closure, full supported device target and rights-cleared firmware/runtime absent. |
| Artifact authenticity/provenance | PARTIAL | Build receipts exist; no release signing or signed public provenance decision. |
| First-boot credentials | BLOCKED for device release | Current P26 stage locks root and removes Dropbear autostart; future secure provisioning design remains unimplemented. |
| WAN/management isolation | NOT TESTED | No target management runtime/network tests in this session. |
| Boot/fallback and rescue | BLOCKED | LK retry, rescue path and third-party recovery not independently proven. |
| Hardware A775 acceptance | NOT TESTED | No A775 hardware or UART attached to this execution host. |
| RF/regulatory acceptance | NOT TESTED | No radio transmit/association tests; rights and certifications are separate. |
| Historical public content/admin security review | NOT TESTED | Release-gates document lists unreviewed settings, all historical PR/Issue/log content and disclosure workflow checks. |

The independent build is a useful engineering milestone, not a public RC release decision. Reassess only after blockers are resolved and the actual proposed artifact and source scope are fixed.
