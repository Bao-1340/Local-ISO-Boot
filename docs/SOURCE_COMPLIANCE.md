# Corresponding-source audit - LocalISO Boot v1.0

**Status: BLOCKED for public binary distribution.** The original project is
licensed GPL-3.0-or-later. This does not certify the embedded payload's licenses.

## Binary identity

The carrier is the exact development v5.0.6 payload tested on
physical hardware; see `docs/BUILD.md` and the pinned vendor manifests. The
launcher was repacked with the new `LocalISOBoot` path and the unused GRUBFM
WinPE bundles excluded (see below); BaoNMT reports the revised build boots
successfully. The precise ISO-by-ISO regression results were not supplied. This
release includes the whole carrier, including executable and data files not used
by the current UEFI x64 entry. The compliance scope is all distributed contents,
not merely the files executed on one machine.

## Completed local work

- Project license, copyright and dated modification notices; original icon and
  editable icon generator; installer license viewer.
- Exact version pins and hashes for the binary inputs and final boot payloads.
- Local build and reconstruction scripts for the modified artifacts.
- Recreated the original synthetic GPT carrier from the local Ventoy 1.1.19
  Windows release assets and matched its pinned SHA-256. This verifies the
  binary inputs, not the upstream corresponding source.
- `vendor/audit/` contains inventories of the payload's FAT and CPIO contents,
  hashes and unified diffs of the exact altered boot scripts; these are initial
  evidence for the audit, not a complete component/source mapping.

## Outstanding upstream work

Ventoy 1.1.19 and GRUB2 File Manager 7.4.0 are assembled from multiple projects.
The source of every covered binary must be matched to its exact revision and
build configuration, including modified GRUB, EFI utilities, Linux initramfs
tools, Windows utilities, other embedded binaries and assets. Review license
notices for images, fonts and non-code assets as well. Some components may not
be covered by the GPL, and their individual terms must be respected.

1. Candidate source trees fetched and verified against the local tag commits:
   Ventoy `ddea24e438671d4ce84e2223ae050ad9f5e0766c` and GRUBFM
   `cba50f363763c4639e2bf059335f656ddccf5f0c`. Both checkouts were clean and
   have no submodules. The 43 upstream notices are preserved in
   `licenses/upstream/`; pinned checkout archives remain under `_release_stage/`.
2. Inspect both upstream build scripts, source archives and license directories;
   identify exact additional source inputs, patches, build instructions, and
   license texts. Cross-reference each embedded file against the inventories.
   For modules and archives with further nested components, inspect recursively.
3. Verify that the sources correspond to the actual release binaries, not just
   a similarly named current branch. If upstream source is missing, obtain it
   from upstream or replace the component and re-test the boot engine.
4. Assemble the project source, exact upstream source and notices, plus complete
   build/install scripts, into the final corresponding-source archive. A source
   link may be used where the applicable license permits it, only if equivalent
   access to the required exact source is maintained and clearly provided next
   to the binary. The GPL and ordinary project ZIP alone are not sufficient.
5. Review the completed inventory and license obligations, including any
   redistribution restrictions on non-GPL assets. Publish the binary alongside
   free access to the verified corresponding source and required license texts.

## Concrete audit findings (2026-12-30)

- GRUBFM's `update_grub2.sh` obtains a mutable `a1ive/grub` latest binary
  archive. The version string directly extracted from the pinned EFI is
  `2.05-20210104-ea502952d`. This identifies a concrete candidate commit prefix
  but the full object ID, source checkout and build configuration are not yet
  verified. The source checkout therefore does not provide all corresponding
  source for the launcher.
- The original GRUBFM `arch/x64/wimboot.xz` contains `bootmgfw.efi`, verified
  locally as Microsoft Boot Manager 10.0.17763.1 with a valid Microsoft Windows
  signature. Redistribution permission was not established. The repacker now
  omits this archive and the unused `explorer.xz` and `install.xz` WinPE helper
  bundles; the direct Ventoy chainloader does not invoke them. This is a
  deliberate reduction of distributed contents, not a completed audit.
- Ventoy `DOC/BuildVentoyFromSource.txt` and `BLOB_List.md` document multiple
  source dependencies outside the checkout, e.g. GRUB 2.04, EDK2 stable201911,
  BusyBox versions/configurations, device-mapper and external EFI binaries.
  Several precompiled binaries are tracked in the checkout; copying the repo
  does not substitute for their corresponding source.
- Ventoy `License/license-logo.txt` identifies a logo under CC BY-NC-SA 3.0.
  The exact graphical assets and their redistribution terms still require
  review, separately from the GPL code.
- The tested Ventoy carrier still contains `VENTOY/common_bootmgr.xz` (FAT
  short name `COMMON~1XZ`). The exact compressed SHA-256 is
  `74a06cc743aad7d069d15f5f45442ea892210c36a909bfec8e190c42721cc19d`,
  which matches the pinned Ventoy checkout. The decompressed Windows PE file
  identifies Microsoft Corporation / Boot Manager version 10.0.18362.329,
  copyright Microsoft. No redistribution grant for this particular binary
  was established. This is independent of the GPL dependency audit; no claim
  is made that the upstream distributor is violating any license. Do not
  remove this component from the validated carrier without a boot regression
  and review of Windows/WinPE behavior.
- `vendor/audit/component-source-register.tsv` records the actual evidence,
  candidate source versions and outstanding source/license checks by component.
- `tools/Collect-DependencyCandidates.ps1` is an optional network-enabled
  collection helper for exact-prefix GRUB and documented base source archives.
  It records hashes of candidate downloads, never executes them, and does
  not resolve missing build configurations or Microsoft redistribution rights.
- `vendor/audit/upstream-blob-matches.tsv` matches payload hashes to checkout
  files. Binary matches establish origin evidence only, not source completeness.

The initial network blocker was resolved by the owner fetching the two tags.
The current execution environment still cannot resolve `github.com` for
additional downloads. The remaining blockers are exact dependency sources and
redistribution rights, including the Microsoft binary in the Ventoy carrier.
The local `ProjectSource_PENDING` archive is **not** corresponding source and
must not be presented as such on a public release. Keep the binary release as a
draft until the above review is complete.

## Publication options

The project's own source may be prepared for a source-only release separately
from the combined executable. The build helper `tools/Build-FromLocalRelease.ps1`
reconstructs the exact pinned boot payload locally from independently obtained
upstream releases; it does not ship those binaries or fetch them from a mirror.
The release archive excludes local executable, EFI, disk-image, archive and
upstream cache files. The original project license and notices are included.
Do not call this source-only archive the complete Corresponding Source of the
combined binary. A public all-in-one EXE still needs the remaining audit and
permissions, or a separately designed and validated distribution that does not
redistribute the questionable components.

## References

- https://www.gnu.org/licenses/gpl-3.0.html (in particular sections 1, 4-6)
- https://www.ventoy.net/en/doc_license.html
- https://www.ventoy.net/en/doc_composition.html
- https://github.com/ventoy/Ventoy/tree/v1.1.19
- https://github.com/a1ive/grub2-filemanager/tree/v7.4.0
