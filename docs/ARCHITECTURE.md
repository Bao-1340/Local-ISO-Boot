# Architecture and recovery

## Storage convention

The public firmware label is **LocalISO Boot v1.0**. New installations store `ventoy.img` and `state.json` under `%SystemDrive%\LocalISOBoot` (normally `C:\LocalISOBoot`). The EFI path remains `\EFI\BaoNMTBootLocalISO_v5\launcher.efi` for recovery compatibility and the installer can still verify/uninstall legacy installations in `%SystemDrive%\BaoNMT_BootLocalISO_v5`. Do not manually rename an installed folder: uninstall first, then install the renamed build. If both data paths exist, the installer refuses changes. The carrier is byte-for-byte identical to the tested development image; the launcher has the new image path and must be boot-tested again. Boot-stage messages may still show the internal engineering revision 5.0.6.

The state record holds the saved EFI option bytes, partition ID, file SHA-256 checksums and original boot order. v1.0 reads legacy v5 states and the versioned v1.0 label. It deliberately does not overwrite a previous install in place.

## Boot sequence

The GRUBFM EFI module mounts the synthetic GPT carrier and chainloads its Ventoy GRUB. Unused GRUBFM WinPE helper archives are excluded; Windows/WinPE boot responsibility remains with Ventoy. A Ventoy control configuration enters the browser. During Linux boot, the patched initramfs worker reads the validated runtime metadata, finds the matching physical disk and partition, creates bounded read-only linear extents, and exposes the ISO mapper. A zero protective-MBR identity is accepted only for one matching GPT candidate and a validated ISO descriptor. Ambiguous candidates are refused.

The handoff does not require copying the whole selected ISO into RAM. It does not implement arbitrary ISO compatibility; supported OS images still need a compatible Ventoy path and storage drivers. 

## Troubleshooting

- First use Check EFI and review the exact detected platform, entry and hash status.
- If the installer refuses ownership or detects changed files, preserve the recovery state and stop. Do not delete Boot#### entries manually without positively identifying ownership.
- EFI errors: check available space, UEFI mode and existing encryption status. Do not disable security controls merely to troubleshoot.
- Linux boot timeout: capture META, SOURCE, TABLE, MAPPER and TIMEOUT lines. The initramfs detail log is `/ventoy/local-handoff.log`.
- Windows application session logs: `%LOCALAPPDATA%\LocalISOBoot\Logs`.
- Keep Windows recovery media and backup available. If the tool entry fails, select Windows Boot Manager directly in the firmware boot menu.
