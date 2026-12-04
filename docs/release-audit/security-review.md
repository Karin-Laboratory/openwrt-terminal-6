# RC security review

## Scope and decision

Review covers the current unsigned engineering build path and its documented future management design. It does not establish production security. **Device-security acceptance is NOT TESTED; downloadable firmware release remains BLOCKED.**

## Source-observed safeguards

- P25/P26 workflow requires unsigned package mode and checks package-signing options are disabled. It does not invoke a signer.
- The ephemeral staged P26 rootfs sets the root shadow password field to locked (`!`) and deletes Dropbear init symlinks. No default SSH login is intentionally enabled in this research stage.
- The QEMU smoke guest runs without an external NIC, DHCP, NAT, SSH listener, credentials, or radio. This is isolated process/boot testing, not an Air6 network security test.
- The standalone diagnostic PID1 C source prints a banner and sleeps; it contains no network, flash, or recovery operation. This is a limited diagnostic artifact, not the target's full management system.
- The workflow uses `contents: read`, pinned checkout action, separate ephemeral GitHub-hosted jobs, no firmware artifact upload/cache/release, and a read-only build-source mount. Static policy check and current CI passed.

## Not established

- No real A775 device, UART or target network was visible on the current host. There was no hardware test.
- No first-boot management identity, SSH key provisioning, unique host key generation, durable secret storage, allowed-interface binding, WAN firewall rule, Wi-Fi management isolation or authentication test was performed.
- The AP-first SSH document is a design proposal, not implemented device behavior. It calls for fail-closed key provisioning and device-local host keys before a listener starts.
- A locked root password and disabled Dropbear startup in a build stage are not equivalent to a tested production access policy.
- No test demonstrated WAN TCP/22 rejection, management UI isolation, no unauthenticated access, DHCP-client addressing or persistence after reboot.
- CI policy scanners do not prove GitHub organization settings, branch protection, historical PR/Issue/Actions log cleanliness, or full supply-chain trust.

## Required security acceptance before a device release

1. Fix the supported image configuration and its source/dependency closure.
2. Implement owner-controlled provisioning that fails closed without valid credentials; generate unique host keys on-device and bind SSH only to the approved management network.
3. On an isolated A775, verify authorized-key login, rejection of password/unauthenticated login as configured, WAN management denial, Wi-Fi management policy, firewall behavior and ordinary reboot persistence.
4. Exercise recovery and A/B fallback without relying on an untested slot assumption.
5. Review the exact binary SBOM, source correspondence, notices, and repository/workflow permissions for the candidate release.
