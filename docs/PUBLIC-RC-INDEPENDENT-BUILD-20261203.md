# Public RC independent P25/P26 build gate (2026-12-03)

This change adds two isolated source builds and compares their small receipts.
It does not publish image bytes, sign images, or write to hardware.

## Workflow

- `.github/workflows/public-rc-independent-reproducibility.yml` starts A and B
  as separate GitHub-hosted jobs from the same commit.
- `.github/workflows/public-rc-pair-build-runner.yml` runs the same clean build
  script in each job. The script rejects the legacy private-reference
  environment inputs so they cannot silently select an alternate build path.
- Each runner creates a receipt only after the existing P25/P26 validators and
  full-size image readback checks pass. The receipt contains sizes, SHA-256
  digests, source/toolchain/environment identities, and safety flags. A hashed
  host identity avoids putting the raw runner hostname into logs. It is a job
  output, not a downloadable artifact.
- The comparison job rejects mismatched input identities, toolchain identity,
  P25/P26 bytes, or same-run verification receipts. It also requires distinct
  runner identities. A successful comparison establishes repeatability for
  these exact inputs; it does not establish licensing clearance, LK acceptance,
  or hardware behavior.

## Runtime policy

The former project goal of completing the build within 60 minutes is withdrawn.
Builds are allowed to use the available runtime and their measured duration is
reported; no compilation stage is skipped or replaced with an old image to meet
that goal. GitHub Actions currently limits one job to six hours, which remains
the platform ceiling for the hosted workflow ([workflow syntax](https://docs.github.com/en/actions/reference/workflows-and-actions/workflow-syntax)).
The prior one-run P25/P26 build took 2h19m20s, so A/B wall time is expected to
be longer than an hour but both jobs run in parallel. Command-level timeouts
remain only around the QEMU smoke boot, where they bound a potentially hung
guest rather than the source build.

## Publication and hardware gates

No image artifact upload is implemented here. The source catalog still has
pending rights reviews, and the requested device features are not established
by this hosted build. Firmware artifact publication, signing, and device tests
remain separate blocked gates. Do not treat a receipt-comparison pass as an
RC release or as hardware acceptance.
