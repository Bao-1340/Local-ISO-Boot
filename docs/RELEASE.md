# Release checklist - v2.0.9 candidate

## Local validation

- [x] Fresh v2.0.9 build on 2026-12-30, embedded resource/backend self-test and unchanged pinned launcher/carrier hashes.
- [x] Offline regression rerun on 2026-12-30: 26 Python tests passed, six GNU awk tests skipped; six PowerShell suites passed (including ACL, rollback, cleanup, ISO library and release review).
- [x] Render five pages in English and Vietnamese at two window sizes.
- [x] Check reduced extraction, reject carrier omission for mutating commands, nonfatal history write failure and staged-image recovery.
- [x] Owner reported v2.0.7 working; no claim of an exhaustive v2.0.9 hardware or ISO matrix.
- [ ] Validate fresh Install, Check, Boot to Local ISO Boot Menu, F12, Repair, Move, Backup/Restore and Uninstall on snapshot-backed Win10/11, including physical hardware and varied storage layouts.
- [ ] Test full Windows installation on disposable target, varied Linux/rescue ISO and GUI 100-200% DPI.
- [ ] Run six skipped GNU awk tests in supported environment.
- [ ] Decide code signing; executable currently unsigned.

## Publication

- Source-only archive excludes local binary cache, ISO files, executable builds, private logs and temporary project history. GitHub-generated source archives are original project source, not complete upstream corresponding source.
- Build locally using separately obtained pinned inputs; see [BUILD.md](BUILD.md).
- Include applicable copyright and license notices; follow the component licenses for distribution. Binary publication remains gated on confirming corresponding-source availability and third-party redistribution rights, including Microsoft Boot Manager in the carrier.
- Keep previous releases and tags for rollback rather than replacing published artifacts. See [v2.0.9 release notes](releases/v2.0.9.md). Release notes should distinguish the app version (v2.0.9) from the stable engine/F12 label (v2.0).
- Owner controls GitHub push and release. No automatic publication from Build-v2.ps1.

See the previous v1 checklist in Git history and [validation](VALIDATION.md) for the original test baseline.
