# Build from source

## Prerequisites

- Windows 10/11 x64 with native .NET Framework 4.x compiler and Windows PowerShell 5.1.
- Python 3.10+ on PATH (the local v1.0 build used Python 3.15.3).
- GRUB2 File Manager 7.4.0, English package, extracted `grubfmx64.efi`.
- Ventoy 1.1.19 Linux release, extracted to a directory containing `boot/boot.img`, `boot/core.img.xz`, `ventoy/version`, and `ventoy/ventoy.disk.img.xz`.

Obtain the exact release dependencies from their original projects; see `vendor/README.md`. The binaries are excluded from Git. Do not use a different version without reviewing the patch ABI and updating the pinned hashes.

## Prepare the build inputs

For a clean source-only checkout, obtain the pinned upstream archives from the
original projects, extract them locally, then run the local-build helper:

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\tools\Build-FromLocalRelease.ps1 -VentoyRelease "D:\Downloads\ventoy-1.1.19" -GrubFmEfi "D:\Downloads\grubfmx64.efi"
```

It validates the original GRUBFM hash and reconstructs the pinned carrier
before building and self-testing the installer. No firmware configuration is
changed. Dependencies are obtained separately from their original projects.

Copy the upstream unmodified GRUBFM EFI into `vendor/cache/grubfmx64.efi`, then run:

```powershell
python tools/prepare_boot.py --ventoy-release "D:\Downloads\ventoy-1.1.19"
```

The preparation tool creates a synthetic GPT carrier file, applies the auto-F2 config, and patches only the Linux hook archive. It does not open a physical disk. It verifies the generated carrier against the reviewed v5.0.6 image hash.

Existing validated cache inputs can be reused. The pinned hashes for this path revision are:

| Artifact | SHA-256 |
| --- | --- |
| Upstream GRUBFM EFI | 23630439fce90a2df0fd5fbc745cca07e9a871c5015bca307aecac2b3c449fb9 |
| Patched launcher (v1) | c28a2458c64bdd4aed6f7bcabdc1f7458cfa7ee88c74e96ae776ff711841d365 |
| Patched launcher (v2/v3) | 46e169e4d97d8cc2cead62883305d581c29aa4d79fc67d3391f9e605145a5afc |
| Patched Ventoy carrier | f456212eb28bcf9403124779b5f418b457656f187a720a6b349897fcb8826423 |

## Build

Run from the repository root:

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\Build-v3.ps1
```

Use `-Edition v3` with the local-build helper to build v3 from the pinned inputs. For v2, use `Build-v2.ps1` or `-Edition v2` (helper default). For v1, use `Build.ps1` or `-Edition v1`.

The script verifies and embeds the assets, compiles the UI, and executes a backend resource self-test without touching firmware. Output: `dist/LocalISOBoot_v3.0.0.exe` for v3. A same-version executable is never silently overwritten; archive it explicitly before rebuilding.

The Windows installer and file icon are original project contributions. To regenerate the multi-resolution icon, run `powershell.exe -NoProfile -ExecutionPolicy Bypass -File tools/New-AppIcon.ps1`. The checked-in ICO is used by default. See `docs/SOURCE_COMPLIANCE.md` for the additional requirements when distributing a binary.

## Tests

```powershell
python -m unittest discover -s tests -p "test_*.py" -v
```

The AWK integration tests require an operational GNU awk. A skip is not a pass; run them on a suitable Linux environment before declaring full coverage. The model and archive inspection tests do not boot a real OS.

To exercise the UI layout without installation:

```powershell
.\dist\LocalISOBoot_v3.0.0.exe --layout-test .\dist\layout-preview-v3.0.0
```

For v3 startup detection fixtures, run `powershell.exe -NoProfile -ExecutionPolicy Bypass -File tests/test_v3_probe.ps1`. To package original project source after a verified build, run `python tools/pack_project_source.py --edition v3`.

Check normal/compact windows and test on real 100%, 125%, 150% and 200% display scales. Run real install/uninstall and image tests on snapshot-backed VMs and supported hardware before shipping.
