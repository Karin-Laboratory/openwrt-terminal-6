# Public source scope for the Air6 RC candidate

**Review baseline:** `4b7172539ca4f59c70b3abc35c70302c35f64812` (PR #242 head before this audit-only documentation commit).

## Scope

The repository source catalog covers 121 code, test, build, board and documentation inputs. This review found no flashable firmware payload represented among those catalog entries. That statement is limited to the catalog and current repository source tree; it is not a statement about transitive build dependencies or historical Releases.

The exact per-path inventory and content SHA-256 values are [`rights-matrix.csv`](rights-matrix.csv). Its decisions remain UNKNOWN pending rights evidence. The public repository already contains the source; this document does not retroactively clear that publication or approve additional distribution.

| Class | Current candidate treatment |
| --- | --- |
| A. Source code | Keep only the current source inputs under review; do not claim every entry rights-cleared. GPL-derived driver patches and the MIT/GPL project files remain subject to the matrix findings. |
| B. Build scripts, configuration, patches | Source-only build/check material is present. Per-file origin and authority remain unverified where catalogued as pending. |
| C. Source requiring notices/conditions | GPL-2.0-only patches/transformer/DTS materials and MIT files require their applicable notices and terms; exact rights closure is still pending. |
| D. Non-redistributable binaries | No OEM firmware, modem, Wi-Fi, calibration, LK/preloader or signing payload is part of the approved source catalog. They must not be added absent clear rights. |
| E. Hold for review | All 121 catalog rows remain UNKNOWN in the audit matrix. Missing dependencies are separately listed in `redistribution-blockers.md`. |
| F. Generated/intermediate files | P25/P26 outputs are ephemeral CI products; no image, cache or Actions artifact is published by the independent workflow. Do not commit transient output or private runner state. |

## Reproduction boundary

Run #19 builds unsigned P25/P26 using ephemeral GitHub-hosted runners and returns compact receipts. It does not provide a public download. The workflow checks package/source input identities and full-size readback during the job, then discards firmware bytes. It deliberately does not build a complete supported device profile, sign, flash, or publish artifacts.

The current run therefore establishes reproducibility for the recorded pipeline and inputs only. It does not establish that every transitive input can be publicly redistributed, that an OEM binary is authorized for redistribution, or that the resulting pair is a safe general-purpose A775 image.

If a future public build needs excluded material, either use a lawful public source/binary, document a user-supplied acquisition flow that does not redistribute it, or block that product build until rights are confirmed. Renaming, repackaging or embedding a restricted binary does not make it distributable.
