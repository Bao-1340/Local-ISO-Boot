# Corresponding-source audit - LocalISO Boot v1.0

**Status: BLOCKED for public binary distribution.** The original project is
licensed GPL-3.0-or-later. This does not certify the embedded payload's licenses.

## Binary identity

The launcher and carrier are the exact development v5.0.6 payload tested on
physical hardware; see `docs/BUILD.md` and the pinned vendor manifests. This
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

1. Fetch the upstream source trees and recursively pinned submodules with
   `powershell -File tools/Collect-UpstreamSource.ps1`. This only collects the
   candidate upstream repositories; it does not declare the license audit done.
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

The current execution environment cannot resolve `github.com`; both upstream
Git requests failed. No source checkout or full license review was performed.
The local `ProjectSource_PENDING` archive is **not** corresponding source and
must not be presented as such on a public release. Keep the binary release as a
draft until the above review is complete.

## References

- https://www.gnu.org/licenses/gpl-3.0.html (in particular sections 1, 4-6)
- https://www.ventoy.net/en/doc_license.html
- https://www.ventoy.net/en/doc_composition.html
- https://github.com/ventoy/Ventoy/tree/v1.1.19
- https://github.com/a1ive/grub2-filemanager/tree/v7.4.0
