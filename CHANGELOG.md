# Changelog

## v3.0.0 (local test candidate) - 2026-12-31

- Automatically verify existing managed installation at startup and display prominent color-coded status.
- Hide the reboot action and show a disabled instruction until the installation is verified healthy.
- Remove ISO Library and Diagnostics from the main GUI; retain engine checks and CLI troubleshooting.
- Move Boot Request history to Settings as Setting History, add flag icons for EN/VI, and add Help with About and How to boot.
- Keep the v2.0 engine, data paths, EFI label, carrier and launcher unchanged.
- Build, embedded self-test, mocked probe and layout checks passed; physical firmware/reboot validation and publication pending.

## v2.0.9 (release candidate)

- Simplify author credits and public documentation; keep third-party notices and source references.
- No changes to boot or installer behavior.
- Organize release notes, source packaging and local build artifacts; preserve historical rollback files.
- Fresh build and offline regression verified on 2026-12-30; full firmware/ISO acceptance and distribution review remain pending.

## v2.0.8 (local release candidate)

- Avoid decompressing the 97 MiB carrier for read-only operations; retain embedded and installed image integrity checks.
- Make history logging failures nonfatal; isolate boot-name validation to applicable commands.
- Correct staged image recovery after a successful rename.
- Refresh documentation and source packaging for v2. No EFI payload change.

## v2.0.7 (local test candidate)

- Clarify the one-time reboot action in English and Vietnamese: boot to the Local ISO Boot menu. No boot-engine changes.

## v2.0.6 (local test candidate)

- Give public engine files read-only browsing access without relaxing write protection or exposing private state.
- Repair Explorer-generated current-user ACL drift in the verified owned engine tree before Repair, Move or Uninstall.
- Reject foreign write grants, unknown content, modified images and multiply-linked images. Add ACL drift fixtures.

## v2.0.5 (local test candidate)

- Validate the engine root before writing installation state; repair ACLs only on empty roots with trusted ownership.
- Recover incomplete installations; attempt verified rollback on new installation failure, preserving state if unsafe.
- Verify fresh EFI file writes and clean failed writes without overwriting existing files.
- Add fault-injection tests and translated recovery messages.

## v2.0.4 (local test candidate)

- Remove the empty protected engine root after Uninstall or Move.
- Allow safe empty-folder cleanup on the selected drive after older uninstalls; no firmware changes in cleanup-only mode.
- Retain user files, nonempty folders and recovery backups.

## v2.0.3 (local test candidate)

- Group drive selection, Check EFI, Install and Uninstall in the dashboard.
- Remove the GUI Upgrade v1 action and version suffix from Uninstall; Repair remains in Firmware.
- Give more room to activity messages; preserve the existing boot engine and CLI.

## v2.0.2 (local test candidate)

- English default, live English/Vietnamese language switch and localized activity log.
- Preserve detailed technical logs for export.
- Restore native readable drive selector and retain existing EFI engine/state.


## v2.0.1 (local test candidate)

- Graphite dark UI across all five screens, neutral secondary actions, green Boot Now, dark diagnostic panel.
- UI-only update; no changes to EFI entry, carrier, installer state or firmware behavior.

## 1.0 — 2026-12-29

- Public product name: LocalISO Boot; author: BaoNMT.
- Versioned F12 entry and single-file EXE.
- Responsive installer layout, wrapped log lines and visible diagnostic status.
- Clean source structure, build instructions, dependency provenance and test matrix.
- Original multi-resolution ISO file icon, GPL-3.0-or-later project licensing and in-app license viewer.
- Preserved the exact v5.0.6 Ventoy carrier; new installations use `%SystemDrive%\LocalISOBoot` with a matching launcher path. Legacy install recovery is retained; boot revalidation is pending.
- Legacy v5 recovery-state compatibility retained; uninstall before reinstalling.

Previous development releases are preserved in a local archive and are not part of the Git source tree.
