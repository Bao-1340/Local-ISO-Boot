# Release checklist — v1.0

- [x] Freeze the tested v5.0.6 boot payload (exact image and launcher SHA-256).
- [x] Reported physical boot: Hiren, Mint, Kali, Veeam.
- [x] Public product branding and versioned UEFI entry.
- [x] Local EXE build and embedded resource self-test.
- [x] ISO icon embedded; three license resources present; normal and compact window layout checks passed.
- [x] Payload inventory and exact three boot-script diffs generated.
- [x] 24 offline tests passed (six GNU awk runtime tests skipped).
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

The upstream source audit is still blocked (GitHub DNS access unavailable in the execution environment). Do not publish the EXE yet. The release process and repository publication are controlled by BaoNMT.
