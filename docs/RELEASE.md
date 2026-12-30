# Release checklist — v1.0

- [x] Freeze the tested v5.0.6 carrier; pin revised launcher with new path and unused WinPE bundles removed.
- [x] Reported physical boot: Hiren, Mint, Kali, Veeam.
- [x] Public product branding and versioned UEFI entry.
- [x] Local EXE build and embedded resource self-test.
- [x] ISO icon embedded and license viewer; upstream license files collected.
- [x] Payload inventory and exact three boot-script diffs generated.
- [x] 24 offline tests passed (six GNU awk runtime tests skipped).
- [x] New/legacy path-selection fixtures passed; all 43 collected upstream notice resources verified byte-for-byte; normal and compact layout render passed.
- [x] Upstream tag checkouts acquired; candidate source archives retained locally. Three unused GRUBFM WinPE bundles excluded from the revised EFI launcher.
- [x] BaoNMT reported successful testing of the revised v1.0 path/launcher build; precise regression matrix not supplied.
- [x] Clean source-only ZIP expanded into isolated staging; reconstructed carrier and launcher matched pinned hashes, EXE compiled and backend self-test passed. No boot assets included in the source-only ZIP.
- [ ] Verify fresh v1.0 Install, F12 boot and Uninstall on an actual machine.
- [ ] Regression test all ISO files in the Windows test VM.
- [ ] Windows Setup source access and full installation to a disposable target.
- [ ] More physical hardware (AMD, SATA, multiple NVMe, varied UEFI firmware).
- [ ] Validate 100–200% DPI and small windows on interactive desktops.
- [ ] Execute the six AWK runtime tests on a supported environment.
- [x] BaoNMT approved GPL-3.0-or-later for original project code; LICENSE and COPYRIGHT.md added.
- [ ] Assemble complete corresponding source and license notices for redistributed upstream components, including modified scripts and build instructions. Verify exact source revisions; upstream links alone are not a completed compliance audit.
- [ ] Decide code-signing approach (currently unsigned).
- [ ] Review files to be committed for private logs, ISO media, machine identifiers, credentials and binaries.
- [ ] Create GitHub repository and release only after owner approval.

The upstream tags are collected; the audit remains blocked on exact transitive source and asset redistribution permissions, including the Microsoft Boot Manager inside the Ventoy carrier. See `docs/SOURCE_COMPLIANCE.md` and the component register. Do not publish the combined EXE yet. A source-only publication is an alternative; see `docs/BUILD.md`. The release process and repository publication are controlled by BaoNMT.
