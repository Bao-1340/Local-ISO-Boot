"""Repack the pinned launcher for v2 without changing the Ventoy carrier.
Only the embedded GRUB script changes; the actual path/UUID are supplied by
an installer-owned configuration file adjacent to the EFI image.
"""
import prepare_launcher as base

old = '''set bao_path="/LocalISOBoot/ventoy.img";
echo "BaoNMT BootLocalISO v5.0.6 - direct Ventoy GRUB";
if search --no-floppy --file --set=bao_disk "${bao_path}"; then'''
new = '''echo "LocalISO Boot v2.0 - direct Ventoy GRUB";
set bao_path="";
set bao_uuid="";
if [ -f "${cmdpath}/engine.cfg" ]; then
  source "${cmdpath}/engine.cfg";
fi;
if [ -z "${bao_path}" -o -z "${bao_uuid}" ]; then
  echo "ERROR: Missing engine configuration. Run Repair in Windows.";
  getkey;
  exit;
fi;
if search --no-floppy --fs-uuid --set=bao_disk "${bao_uuid}"; then
  if [ ! -f "(${bao_disk})${bao_path}" ]; then
    echo "ERROR: Configured Ventoy image absent. Run Repair in Windows.";
    getkey;
    exit;
  fi;'''
assert base.INIT.count(old) == 1
base.INIT = base.INIT.replace(old, new)
if __name__ == '__main__':
    base.main()
