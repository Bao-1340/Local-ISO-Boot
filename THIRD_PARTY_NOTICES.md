# Third-party notices

LocalISO Boot is an independent project by BaoNMT, not an official Ventoy or GRUBFM product.

| Component | Version | Upstream source |
| --- | --- | --- |
| Ventoy | 1.1.19 | https://github.com/ventoy/Ventoy/tree/v1.1.19 |
| GRUB2 File Manager | 7.4.0 | https://github.com/a1ive/grub2-filemanager/tree/v7.4.0 |

Ventoy-authored code is GPLv3-or-later; its distribution includes other open-source projects with their own notices. See https://www.ventoy.net/en/doc_license.html and the upstream `License` directory. GRUBFM's upstream license file and its embedded component notices must be retained; see https://github.com/a1ive/grub2-filemanager/blob/v7.4.0/LICENSE.

Local modifications by BaoNMT (2026-12-29 and 2026-12-30) are in `src/boot`: synthetic GPT/FAT carrier construction, automatic browser configuration, patched GRUBFM init script, exclusion of unused GRUBFM WinPE bundles, and Ventoy Linux handoff. The handoff is identified as GPL-3.0-or-later in its original source header. The complete GPLv3 text is included as `LICENSE` and is available at https://www.gnu.org/licenses/gpl-3.0.txt. The upstream notices from both pinned tags are preserved in `licenses/upstream/` and shown in the app's license viewer.

Before distributing binaries, assemble the exact corresponding source, the original license texts and notices for all included components, and the changes and build instructions required to reproduce the distribution. See `docs/SOURCE_COMPLIANCE.md` and the payload inventories. This file is a provenance notice, not a completed third-party license inventory or authorization to redistribute.
