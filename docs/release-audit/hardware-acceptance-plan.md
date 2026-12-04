# A775 hardware acceptance plan (read-only stage)

## Preconditions

Use an identified A775 unit and an isolated management/test LAN. Record unit identity privately; publish only a sanitized label. Confirm UART and recovery path. Before any write trial, obtain separate explicit approval, verify the exact P25/P26 assets and PARTNAMEs, take and independently hash full required backups, and document a tested rollback path. This plan itself authorizes no write, format, slot change, reboot, or radio transmission.

## Read-only baseline

Capture timestamp, model/board, firmware/slot, boot-control readout, kernel/cmdline, PARTNAME/size/UUID mapping, mount table, free space, dmesg errors, modules, interfaces, links, routes and firewall configuration. Store raw identifiers/logs privately and publish only redacted summaries.

Example read-only Linux checks (adapt only to the verified shell and available utilities):

```sh
uname -a
cat /proc/cmdline
cat /proc/partitions
cat /proc/mounts
dmesg | tail -n 300
ip -br link
ip -br addr
ip route
iw phy
lsmod
find /sys/bus/platform/devices -maxdepth 2 -type l -name driver -print
```

Do not issue block writes, `fsck -y`, partition tools, boot-control setters, or unknown MMIO/GPIO operations in this stage.

## Acceptance sequence after a separately approved trial

1. **Identity/integrity:** independently fetch candidate from its approved private location; verify exact size/SHA and source/manifest linkage.
2. **Boot/storage:** UART continuity; kernel/PID1/rootfs; PARTNAME-based storage identification; no MMC timeout, I/O or filesystem errors; preserve fallback slot.
3. **Ethernet:** identify each physical port separately; link, ARP, bidirectional ping and bounded TCP transfer. Interface registration alone is not PASS.
4. **Management/security:** on isolated LAN, confirm intended credential provisioning, authorized login, denied unauthorized login, device-unique host key, firewall and WAN isolation.
5. **Wi-Fi:** first check PHY/firmware/calibration without transmission. Any RF test requires its own legal/regulatory approval and isolated test setup.
6. **Modem/USB/GNSS/KVM:** report each layer (device detected, driver, API, real traffic/data); do not infer real function from enumeration.
7. **Persistence/fallback:** only with separate authorization, test one controlled reboot and recovery. Verify A/B state and preserve private logs.

For every step report PASS/FAIL/BLOCKED/NOT TESTED, exact evidence, first failure point, and cleanup/recovery result.
