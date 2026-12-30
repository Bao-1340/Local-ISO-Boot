# v1.0 local validation

- Executable SHA-256: 72b3433d27649adfa0526daF64bbe158ef689c882c782a3c34e860b6bc0f4dac
- Carrier hash identical to development 5.0.6; launcher hash changed to c28a2458c64bdd4aed6f7bcabdc1f7458cfa7ee88c74e96ae776ff711841d365 (new data path and removal of unused GRUBFM WinPE bundles).
- Reconstructed patched carrier from the pinned AutoF2 image: exact SHA-256 match.
- Embedded resource/backend smoke test: pass.
- Previous recovery-state fixtures for legacy v5, v5.0.6 and v1.0: pass (no firmware writes). New offline directory-selection tests: fresh, legacy, ambiguous and new existing path pass.
- All 43 upstream notices were compared byte-for-byte to embedded resources: pass.
- Offline suite: 24 passed, 6 AWK runtime tests skipped (Windows sandbox).
- Normal and compact WinForms layout checks: pass. Offscreen RichTextBox screenshot rendering is unsupported, so actual colored log rendering and other DPI settings still need interactive checks.
- Hardware boot status: four images reported working with development 5.0.6. On 2026-12-30 BaoNMT reported the revised v1.0 build with the new folder path and trimmed EFI launcher working. Detailed per-ISO regression results for the revised build were not supplied.
- Source-only packaging test: extracted an independent project ZIP with no cached payloads and rebuilt using the pinned original Ventoy and GRUBFM release inputs. Both boot payload hashes matched, and EXE/backend self-test passed. The tested EXE in `dist/` was not replaced.

