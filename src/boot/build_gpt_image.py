"""Create a file-only Ventoy GPT disk using the local 1.1.19 release assets.

Replicates the layout and boot-area writes documented in VentoyWorker.sh,
using FAT32 instead of default exFAT on the empty data partition. The stock
VTOYEFI is byte-for-byte unchanged. Never opens a real disk or formats a volume.
"""
import argparse, hashlib, json, lzma, pathlib, struct, sys, uuid, zlib
from fat32 import make_fat32, START, DATA_SECTORS, EFI_START, EFI_SECTORS, SECTOR

END=EFI_START+EFI_SECTORS
TOTAL=END+33
LAST=TOTAL-1
EXPECTED_EFI='3fa7895d8128cd9965e674c8eeb01737d20e3271ee3f9888e2715840139b6d4f'

def sha(b): return hashlib.sha256(b).hexdigest()
def crc(b): return zlib.crc32(b)&0xffffffff

def entry(kind, identity, first, last, label):
    return uuid.UUID(kind).bytes_le+identity.bytes_le+struct.pack('<QQQ',first,last,0)+label.encode('utf-16le').ljust(72,b'\0')

def header(current, other, table, table_crc, disk_id):
    h=bytearray(512)
    struct.pack_into('<8sIIIIQQQQ16sQIII',h,0,b'EFI PART',0x10000,92,0,0,current,other,34,END-1,disk_id.bytes_le,table,128,128,table_crc)
    struct.pack_into('<I',h,16,crc(h[:92]))
    return h

def verify_gpt(raw):
    for location, other, table in ((1,LAST,2),(LAST,1,LAST-32)):
        h=bytearray(raw[location*512:(location+1)*512]); assert h[:8]==b'EFI PART'
        stored=struct.unpack_from('<I',h,16)[0]; struct.pack_into('<I',h,16,0); assert crc(h[:92])==stored
        assert struct.unpack_from('<QQ',h,24)==(location,other)
        assert struct.unpack_from('<Q',h,72)[0]==table
        entries=raw[table*512:(table+32)*512]; assert crc(entries)==struct.unpack_from('<I',h,88)[0]
        assert struct.unpack_from('<QQ',entries,32)==(START,EFI_START-1)
        assert struct.unpack_from('<QQ',entries,160)==(EFI_START,END-1)
    assert raw[2*512:34*512]==raw[(LAST-32)*512:LAST*512]

def build(release, output):
    version=(release/'ventoy/version').read_text().strip(); assert version=='1.1.19'
    boot=(release/'boot/boot.img').read_bytes(); core=lzma.decompress((release/'boot/core.img.xz').read_bytes())
    efi=lzma.decompress((release/'ventoy/ventoy.disk.img.xz').read_bytes())
    assert len(boot)==512 and boot[-2:]==b'\x55\xaa' and len(core)==2047*512
    assert sha(efi)==EXPECTED_EFI
    # Stable, unique IDs for this experimental image. They are not host disk IDs.
    disk_id=uuid.UUID('c344165a-06c3-4eea-a77b-56d44e1040b1')
    id1=uuid.UUID('8f32c6b1-09d1-480a-b8d3-4b86ba602ff1'); id2=uuid.UUID('a93cbde2-d695-4150-868b-d3f93f70c094')
    vt_id=uuid.UUID('0d5144a5-32a9-490a-a020-3561ca8a5604')
    mbr=bytearray(boot); mbr[92]=0x22; mbr[384:400]=vt_id.bytes; mbr[440:444]=vt_id.bytes[-4:]
    mbr[446:510]=struct.pack('<B3sB3sII',0,b'\x00\x02\x00',0xee,b'\xff\xff\xff',1,LAST)+bytes(48)
    gpt=(entry('EBD0A0A2-B9E5-4433-87C0-68B6B72699C7',id1,START,EFI_START-1,'Ventoy')+
         entry('C12A7328-F81F-11D2-BA4B-00A0C93EC93B',id2,EFI_START,END-1,'VTOYEFI')).ljust(128*128,b'\0')
    raw=bytearray(TOTAL*SECTOR)
    raw[:512]=mbr; raw[512:1024]=header(1,LAST,2,crc(gpt),disk_id); raw[1024:34*512]=gpt
    raw[34*512:START*512]=core[:2014*512]; raw[17908]=0x23
    raw[START*512:EFI_START*512]=make_fat32(); raw[EFI_START*512:END*512]=efi
    raw[(LAST-32)*512:LAST*512]=gpt; raw[LAST*512:]=header(LAST,1,LAST-32,crc(gpt),disk_id)
    verify_gpt(raw); assert raw[384:400]==vt_id.bytes and sha(raw[EFI_START*512:END*512])==EXPECTED_EFI
    if output.exists() or output.with_suffix('.json').exists(): raise FileExistsError('GPT probe already exists')
    output.write_bytes(raw)
    manifest={'version':version,'mode':'GPT whole disk firmware mapping; stock Ventoy EFI','image_sha256':sha(raw),'image_bytes':len(raw),'efi_sha256':sha(efi),'boot_sha256':sha(boot),'core_sha256':sha(core),'disk_uuid':str(disk_id),'ventoy_disk_uuid':str(vt_id),'efi_start':EFI_START,'efi_sectors':EFI_SECTORS}
    output.with_suffix('.json').write_text(json.dumps(manifest,indent=2)+'\n')
    print(json.dumps(manifest,indent=2))

if __name__=='__main__':
    p=argparse.ArgumentParser(description=__doc__);p.add_argument('--release',required=True,type=pathlib.Path);p.add_argument('--output',required=True,type=pathlib.Path);a=p.parse_args();build(a.release,a.output)
