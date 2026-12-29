# LocalISO Boot

**Boot ISO images directly from a local drive — without a USB stick.**

LocalISO Boot is a Windows utility by **BaoNMT** that adds a dedicated UEFI boot option. It starts a bundled Ventoy-based environment and opens the file browser, so you can select an ISO from an internal drive without preparing removable media.

> **v1.0** is the first named release, based on the v5.0.6 development engine tested on physical hardware. This is a community utility, not an official Ventoy product.

## Features

- Independent, versioned UEFI boot entry: `LocalISO Boot v1.0`.
- Single portable Windows executable with Check EFI, Install and Uninstall.
- Browse existing ISO files directly in the Ventoy environment (auto-F2).
- No partition resizing, formatting, or replacement of Windows Boot Manager.
- Color-coded diagnostic log with persistent session logs.
- Read-only Linux ISO sector mapping, with disk/partition and extent validation.
- Small EFI footprint: approximately 7.3 MiB for the launcher; the installer requires about 11.3 MiB free including reserve.

## Requirements

| Component | Requirement |
| --- | --- |
| Operating system | Windows 10 or 11, x64 |
| Firmware | UEFI, GPT system disk, Secure Boot already disabled |
| EFI partition | FAT32, at least 11.3 MiB free for a fresh install |
| Windows volume | NTFS, fully decrypted, at least 113 MiB free |
| Permissions | Administrator |
| Recovery | A current backup and working Windows recovery media |

The utility never disables Secure Boot or BitLocker. It does not support legacy BIOS, ARM64, encrypted Windows system volumes, or unverified 4Kn ISO source mapping. Firmware behavior varies across manufacturers.

## Getting started

1. Back up important data and make sure Windows recovery media is available.
2. Run `LocalISOBoot_v1.0.exe`. Approve the Windows elevation prompt.
3. Click **Check EFI** and review the result.
4. If upgrading from a v5 development build, click **Uninstall** first, then **Check EFI** again.
5. Click **Install** and wait for the verification result.
6. Restart and open the firmware boot menu (often F12, F8 or Esc, depending on the PC).
7. Select **LocalISO Boot v1.0**, browse to an ISO and choose its boot mode.

To remove the utility, start the EXE, click **Uninstall**, and check the log. The installer removes only the verified managed entry and files; it does not remove your ISO files.

Do not format or overwrite the disk/partition holding a running ISO. A Windows or Linux installer may need a separate target disk, especially when the source is on the disk being modified.

## Compatibility

The development engine was reported booting successfully on an ASUS laptop with two NVMe drives on 2026-12-29:

| Image | Physical hardware boot |
| --- | --- |
| Hiren's BootCD PE | Pass |
| Linux Mint | Pass |
| Kali Linux | Pass |
| Veeam Recovery Media | Pass |
| Windows 10/11 installation | Pending |
| Other distributions and rescue images | Pending |

These results describe reaching a usable environment, not a completed OS installation or restore operation. The v1.0 installer embeds the exact tested launcher and disk image; its packaging and layout have been checked separately. No universal ISO compatibility is claimed.

## How it works

```text
UEFI boot menu
   -> GRUBFM EFI launcher (EFI System Partition)
   -> Ventoy carrier image (Windows NTFS volume)
   -> Ventoy file browser (local ISO)
   -> image boot / read-only Linux device-mapper handoff
```

Only the approximately 97 MiB synthetic Ventoy carrier is mapped into RAM; selected ISO images are not copied wholesale into RAM by the local Linux handoff. Certain boot modes and operating systems may use additional memory.

The installer records ownership of the boot entry, installed file hashes and the ESP identity. It appends its entry to the existing boot order, rather than replacing the default. If ownership or hashes do not match, it stops rather than forcibly overwriting them.

## Source and local build

See [Building from source](docs/BUILD.md) for exact dependency versions, reproducible image preparation, and build commands. See [Architecture and recovery](docs/ARCHITECTURE.md) for the lifecycle and diagnostic details.

```text
src/app/         Windows Forms interface and assembly metadata
src/installer/   PowerShell installer and native UEFI API wrapper
src/boot/        Boot image construction, GRUB launcher and Linux handoff
tests/           Offline checks and resolver/extent reference model
tools/           Dependency preparation
vendor/          Dependency manifests (binary cache excluded from Git)
docs/            Build, recovery and release documentation
dist/            Local executable output (excluded from Git)
```

## Credits and licensing

| Role | Credit |
| --- | --- |
| Project concept, development and testing | **BaoNMT** |
| Technical implementation and coding | **Codex 6.2 Sol** |

BaoNMT leads the project design, development direction and real-world validation. Codex 6.2 Sol assists with implementation, debugging, build automation and documentation.

The boot environment incorporates [Ventoy](https://github.com/ventoy/Ventoy) and [GRUB2 File Manager](https://github.com/a1ive/grub2-filemanager). Their original projects retain their respective copyrights and licenses. See [third-party notices](THIRD_PARTY_NOTICES.md) and [release checklist](docs/RELEASE.md).

Original LocalISO Boot contributions are licensed under **GPL-3.0-or-later**. See [LICENSE](LICENSE) and [Copyright](COPYRIGHT.md). Upstream components retain their original licenses. The app provides a license viewer; the original ISO-file icon is part of this project and its editable generator is in `tools/`.

Public redistribution of the embedded executable is pending completion of the [corresponding-source and license-notice audit](docs/SOURCE_COMPLIANCE.md). The GitHub-generated source archive alone does not include the upstream components.
