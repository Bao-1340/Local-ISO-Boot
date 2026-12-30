"""Pin and repack GRUBFM init to boot the adjacent Ventoy IMG.
No EFI executable code, sections or module layout are modified.
Drop unused GRUBFM WinPE bundles (one includes Microsoft Boot Manager).
"""
import pathlib
import sys
import lzma
import struct
from prepare_engine import UPSTREAM, OFFSET, MODULE_SIZE, BASE, sha, entries, pack

INIT = '''# BaoNMT v5.0.6 UEFI x64: separate mapping and Ventoy GRUB.
set pager=0;
cat --set=modlist ${prefix}/insmod.lst;
for module in ${modlist}; do insmod ${module}; done;
terminal_output console;
set bao_path="/LocalISOBoot/ventoy.img";
echo "BaoNMT BootLocalISO v5.0.6 - direct Ventoy GRUB";
if search --no-floppy --file --set=bao_disk "${bao_path}"; then
  set bao_image="(${bao_disk})${bao_path}";
  echo "[1] Mount GPT disk without auto boot: ${bao_image}";
  if map --mem --type=HD --first --no_g4d --no_vt --nb "${bao_image}"; then
    echo "[2] Locate mapped VTOYEFI by FAT UUID D163-042C";
    ls;
    if search --no-floppy --fs-uuid --set=bao_efi d163-042c; then
      echo "[3] VTOYEFI: (${bao_efi})";
      if [ -f "(${bao_efi})/EFI/BOOT/grubx64_real.efi" ]; then
        echo "[4] Chainload stock Ventoy GRUB, bypass shim";
        if chainloader "(${bao_efi})/EFI/BOOT/grubx64_real.efi"; then
          echo "[5] Starting Ventoy GRUB";
          boot;
          echo "ERROR: Ventoy GRUB returned.";
        else
          echo "ERROR: Direct EFI chainloader failed.";
        fi;
      else
        echo "ERROR: Ventoy GRUB file missing on VTOYEFI.";
      fi;
    else
      echo "ERROR: Mapped VTOYEFI is not visible to GRUB.";
    fi;
  else
    echo "ERROR: RAM disk mapping failed.";
  fi;
else
  echo "ERROR: Ventoy image not found.";
fi;
echo "Press any key to return to firmware.";
getkey;
exit;
'''


def main():
    src, dst = map(pathlib.Path, sys.argv[1:3])
    pe = src.read_bytes()
    if sha(pe) != UPSTREAM or struct.unpack_from('<II', pe, OFFSET-8) != (1, MODULE_SIZE):
        raise ValueError('Unexpected upstream binary or module layout')
    d = lzma.LZMADecompressor(); raw = d.decompress(pe[OFFSET:]); span = MODULE_SIZE - 8
    used = len(pe) - OFFSET - len(d.unused_data)
    if not d.eof or used > span or any(pe[OFFSET+used:OFFSET+span]) or d.check != lzma.CHECK_CRC64:
        raise ValueError('Unexpected XZ stream')
    original = entries(raw)
    target = BASE + 'init.sh'
    assert sum(n == target for n, h, v in original) == 1
    # Keep the original notice in init; unused WinPE helpers are not needed by
    # the direct Ventoy chainloader and must not be redistributed by this app.
    prev = next(v for n,h,v in original if n == target)
    notice = prev.split(b'set pager=0;',1)[0]
    replacement = notice + INIT.encode()
    excluded = {BASE + name for name in ('wimboot.xz', 'explorer.xz', 'install.xz')}
    assert excluded <= {n for n,h,v in original}, 'Unexpected WinPE bundle layout'
    changed = [(n,h,replacement if n == target else v) for n,h,v in original if n not in excluded]
    compressed = lzma.compress(pack(changed), check=d.check, preset=9|lzma.PRESET_EXTREME)
    if len(compressed) > span:
        raise ValueError('Repacked init does not fit pinned module')
    new = pe[:OFFSET] + compressed + bytes(span-len(compressed)) + pe[OFFSET+span:]
    assert new[:OFFSET] == pe[:OFFSET] and new[OFFSET+span:] == pe[OFFSET+span:] and len(new) == len(pe)
    actual = {n:v for n,h,v in entries(lzma.LZMADecompressor().decompress(new[OFFSET:]))}
    assert actual == {n:v for n,h,v in changed}
    dst.write_bytes(new)
    print('Launcher SHA256:', sha(new), 'XZ module:', len(compressed), '/', span)


if __name__ == '__main__':
    main()
