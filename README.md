# LocalISO Boot

**Boot ISO images directly from a local drive — without a USB stick.**

LocalISO Boot is a Windows utility by **BaoNMT** that adds a dedicated UEFI boot option. It starts a bundled Ventoy-based environment and opens the file browser, so you can select an ISO from an internal drive without preparing removable media.

**Current local development version: v3.0.0 (test candidate, not published).** The new dashboard automatically verifies installation, gates reboot on verified health, and simplifies navigation. The boot engine remains v2.0. See [v3 guide](docs/V3.md), [v3 release notes](docs/releases/v3.0.0.md) and [v2 baseline](docs/releases/v2.0.9.md). This is a community utility, not an official Ventoy product.

## Features

- Independent UEFI boot entry: `LocalISO Boot v2.0` (stable boot-engine version).
- Single portable Windows executable, English by default, Vietnamese available.
- One-time restart directly into Local ISO Boot or select it from the firmware boot menu.
- Browse ISO files directly in Ventoy (auto-F2); no USB or copying the full selected ISO to RAM by the local Linux mapping path.
- Choose or move engine storage to an eligible internal drive. Browse ISOs from the boot menu itself.
- Automatic installation status, gated reboot, Check EFI, Install, Uninstall, Repair, Backup, Restore and log export.
- Settings with Setting History; Help with About and boot menu hotkeys.
- No partition resizing, formatting, or replacement of Windows Boot Manager.
- Small EFI footprint: approximately 7.3 MiB for the launcher; 11.3 MiB free required including reserve.

## Requirements

| Component | Requirement |
| --- | --- |
| Operating system | Windows 10 or 11, x64 |
| Firmware | UEFI, GPT system disk, Secure Boot already disabled |
| EFI partition | FAT32, at least 11.3 MiB free for a fresh install |
| Engine storage | Fixed internal NTFS volume on GPT, fully decrypted, at least 113 MiB free |
| Permissions | Administrator |
| Recovery | A current backup and working Windows recovery media |

The utility never disables Secure Boot or BitLocker. It does not support legacy BIOS, ARM64, encrypted engine volumes, or unverified 4Kn ISO source mapping. Firmware behavior varies across manufacturers.

## Getting started

1. Back up important data and make sure Windows recovery media is available.
2. Build the local `LocalISOBoot_v3.0.0.exe` test candidate or obtain the matching executable from a verified release. Approve the Windows elevation prompt.
3. Review the automatically checked installation status on Overview. Click **Check EFI** if further detail is needed.
4. Choose an eligible engine storage drive. If v1 is already installed, v2 installs alongside it; remove v1 with its matching installer only after testing v2.
5. Click **Install** and wait for the verification result.
6. Once the status is verified as installed, click **Boot to Local ISO Boot Menu**, or restart and open the firmware boot menu using the key for your laptop (see below).
7. Select **LocalISO Boot v2.0**, browse to an ISO and choose its boot mode.

To remove the utility, start the EXE, click **Uninstall**, and check the log. The installer removes only the verified managed entry and files; it does not remove your ISO files.

Do not format or overwrite the disk/partition holding a running ISO. A Windows or Linux installer may need a separate target disk, especially when the source is on the disk being modified.

### Boot menu keys for popular laptops

Restart the computer and press the appropriate key as soon as the manufacturer's logo appears. Select **LocalISO Boot v2.0** from the one-time UEFI boot menu, then press Enter.

| Manufacturer / series | One-time boot menu | Notes |
| --- | --- | --- |
| Dell (Latitude, Inspiron, XPS, Alienware) | `F12` | [Dell support](https://www.dell.com/support/kbdoc/en-us/000126121/access-uefi-bios-system-setup-from-windows-on-your-dell-system) |
| HP (EliteBook, ProBook, Pavilion, Envy, OMEN) | `Esc`, then `F9` | Startup Menu -> Boot Device Options. [HP support](https://support.hp.com/in-en/document/ish_6930187-6931079-16) |
| Lenovo (ThinkPad, ThinkBook, IdeaPad, Legion) | `F12` or `Fn+F12` | Some IdeaPad models also have a Novo button. [Lenovo support](https://support.lenovo.com/us/en/solutions/ht104668/) |
| ASUS (VivoBook, Zenbook, TUF, ROG) | `Esc` | From full shutdown, hold Esc while powering on; alternatively, use Boot Menu (`F8` on supported UEFI screens). [ASUS support](https://www.asus.com/global/support/faq/1013017/) |
| Acer (Aspire, Swift, Nitro, Predator) | `F12` | Some models require enabling F12 Boot Menu in firmware setup (`F2`). [Acer support](https://community.acer.com/en/kb/articles/563-why-cant-i-get-the-f12-boot-menu-to-work-on-my-notebook-or-netbook) |
| MSI (Modern, Prestige, Katana, Raider) | `F11` | Tap repeatedly at startup. [MSI support](https://www.msi.com/support/technical_details/NB_OS_USB_Device_Detection) |
| Toshiba / Dynabook (Satellite, Tecra, Portégé) | `F12` | Model-dependent. [Dynabook support](https://support.dynabook.com/support/viewContentDetail?contentId=403623) |

The keys above are typical, not a guarantee for every model or firmware revision. If a hotkey is missed, try restarting again, using the built-in keyboard, or holding `Fn` with the relevant function key. The firmware setup may also offer a one-time Boot Override option. Do not change the UEFI boot mode or permanent boot order just to select LocalISO Boot. If the entry is missing, return to Windows and run **Check EFI**.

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

These results describe reaching a usable environment, not a completed OS installation or restore operation. The v1.0 installer embeds the tested disk image and a launcher revised to find it in `%SystemDrive%\LocalISOBoot`. BaoNMT reported successful testing of this revised build on 2026-12-30; individual ISO regression details were not supplied. No universal ISO compatibility is claimed.

## How it works

```text
UEFI boot menu
   -> GRUBFM EFI launcher (EFI System Partition)
   -> Ventoy carrier image (selected NTFS volume)
   -> Ventoy file browser (local ISO)
   -> image boot / read-only Linux device-mapper handoff
```

Only the approximately 97 MiB synthetic Ventoy carrier is mapped into RAM; selected ISO images are not copied wholesale into RAM by the local Linux handoff. Certain boot modes and operating systems may use additional memory.

The installer records ownership of the boot entry, installed file hashes and the ESP identity. It appends its entry to the existing boot order, rather than replacing the default. If ownership or hashes do not match, it stops rather than forcibly overwriting them.

## Source and local build

See [Building from source](docs/BUILD.md) for exact dependency versions, reproducible image preparation, and build commands. See [Architecture and recovery](docs/ARCHITECTURE.md) for the lifecycle and diagnostic details.

```text
src/v3/app/       Current Windows Forms interface and assembly metadata
src/v3/installer/ Current PowerShell entry point and startup probe
src/v2/app/       Preserved v2 Windows Forms interface
src/v2/installer/ Preserved v2 installer and shared engine/native UEFI API wrapper
src/app/         Legacy v1 interface
src/installer/   Legacy v1 installer
src/boot/        Boot image construction, GRUB launcher and Linux handoff
tests/           Offline checks and resolver/extent reference model
tools/           Dependency preparation
vendor/          Dependency manifests (binary cache excluded from Git)
docs/            Build, recovery and release documentation
dist/            Current local build outputs (excluded from Git)
_archive/        Local rollback artifacts (excluded from Git)
_release_stage/  Local dependency and release verification (excluded from Git)
```

## Credits and licensing

| Role | Credit |
| --- | --- |
| Project concept, development and testing | **BaoNMT** |
| Technical implementation and coding | **Codex 6.2 Sol** |

BaoNMT leads the project design, development direction and real-world validation. Codex 6.2 Sol assists with implementation, debugging, build automation and documentation.

The boot environment incorporates [Ventoy](https://github.com/ventoy/Ventoy) and [GRUB2 File Manager](https://github.com/a1ive/grub2-filemanager). Their original projects retain their respective copyrights and licenses. See [third-party notices](THIRD_PARTY_NOTICES.md) and [release checklist](docs/RELEASE.md).

Original LocalISO Boot contributions are licensed under **GPL-3.0-or-later**. See [LICENSE](LICENSE) and [Copyright](COPYRIGHT.md). Upstream components retain their original licenses. The app provides a license viewer; the original ISO-file icon is part of this project and its editable generator is in `tools/`.

The project source archive contains LocalISO Boot source and build tools. Upstream dependencies are obtained separately as described in [Building from source](docs/BUILD.md).

## Validation status

V3.0.0 was built locally on 2026-12-31. Embedded self-test, offline regression, mocked startup probe and 32 layout snapshots passed; 7 Python tests were skipped. Real installation, reboot, firmware and DPI acceptance are pending. See [v3 validation](docs/V3.md).

BaoNMT reported successful use of v2.0.7. v2.0.9 is a maintenance candidate; the boot payload is unchanged. On 2026-12-30 a fresh build and embedded backend self-test passed, along with 26 Python tests (six skipped without GNU awk) and six PowerShell suites. See [v2 build and validation](docs/V2.md) for the remaining hardware acceptance tests. The v1 compatibility results above do not imply universal v2 ISO compatibility.
