# v1.0 local validation

- Executable SHA-256: b15d6c3c98245fdb7f07a01875be3576590a68d8752b833386f491b3abb0fba4
- Boot payload hashes identical to development 5.0.6.
- Reconstructed patched carrier from the pinned AutoF2 image: exact SHA-256 match.
- Embedded resource/backend smoke test: pass.
- Recovery-state fixtures for legacy v5, v5.0.6 and v1.0: pass (no firmware writes).
- Offline suite: 24 passed, 6 AWK runtime tests skipped (Windows sandbox).
- Normal and compact WinForms layout checks: pass. Offscreen RichTextBox screenshot rendering is unsupported, so actual colored log rendering and other DPI settings still need interactive checks.
- Hardware boot status: four images reported working with development 5.0.6. New installer branding and entry creation have not been boot-tested.

