# Public RC candidate known issues

| ID | Area | Status | Evidence / next action |
| --- | --- | --- | --- |
| RC-01 | Source redistribution rights | BLOCKED | All 121 catalog entries remain UNKNOWN; close item-specific authorship/provenance and notice review. |
| RC-02 | Complete target build | BLOCKED | Current build is an engineering package/rootfs and P25/P26 path, not a fully supported OpenWrt Air6 product image; complete the kernel/DT/runtime closure. |
| RC-03 | First boot and management | BLOCKED | Root is locked in staged P26 and Dropbear autostart is removed. No owner provisioning implementation or device acceptance. |
| RC-04 | WAN/firewall policy | NOT TESTED | No connected target; verify allowed and denied interfaces on isolated hardware. |
| RC-05 | Wi-Fi | NOT TESTED for current build | Firmware/legal basis, calibration, PHY registration, RF/regulatory and client tests are not established by Run #19. |
| RC-06 | Modem | NOT TESTED for current build | Full rights-cleared runtime, SIM/APN and data path are absent from current acceptance. |
| RC-07 | A/B fallback/rescue | BLOCKED | LK retry and safe third-party recovery are not verified. |
| RC-08 | Public release governance | NOT TESTED | Review branch/ruleset settings, workflow permissions, historical public records and disclosure processes. |
| RC-09 | Reproducibility on audit-doc commit | NOT RUN | Run #19 covers `4b71725`; this change is documentation only, so build inputs are unchanged. Re-run documentation checks after commit; do not call the new commit A/B-built. |

P25/P26 hashes in the build matrix identify ephemeral CI outputs; they are not downloadable or approved flash images.
