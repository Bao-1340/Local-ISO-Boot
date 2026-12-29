"""Add stock Ventoy auto-F2 plugin to the working v4.0.2 GPT image.
Only FAT32 data partition metadata and file content are modified.
No EFI executable or GPT sector changes, no host disk access.
"""
import hashlib, json, pathlib, struct
from build_gpt_image import START, EFI_START, END, SECTOR, verify_gpt

ROOT=pathlib.Path(__file__).resolve().parents[2]/"vendor/cache"
BASE=ROOT/"Ventoy_1.1.19_GPT.img"
OUT=ROOT/"Ventoy_1.1.19_GPT_AutoF2.img"
EXPECTED="45d66a1a82b71994fe4d65f648158d707c2ffcd36054c915c23315b11f4e372d"
CONFIG={"control":[{"VTOY_DEFAULT_IMAGE":"F2>"}]}

def sha(b):return hashlib.sha256(b).hexdigest()

def entry(name,attr,cluster,size=0,ntcase=0):
    assert len(name)==11
    e=bytearray(32);e[:11]=name;e[11]=attr;e[12]=ntcase
    struct.pack_into("<H",e,20,cluster>>16)
    struct.pack_into("<HI",e,26,cluster&65535,size)
    return e

def checksum(alias):
    c=0
    for x in alias:c=(((c&1)<<7)+(c>>1)+x)&255
    return c

def lfn(name,alias):
    encoded=(name+"\0").encode("utf-16le")
    assert len(encoded)<=26
    encoded=encoded.ljust(26,b"\xff")
    e=bytearray(32);e[0]=0x41;e[11]=0x0f;e[13]=checksum(alias)
    e[1:11]=encoded[:10];e[14:26]=encoded[10:22];e[28:32]=encoded[22:]
    return e

def build():
    original=BASE.read_bytes();assert sha(original)==EXPECTED
    verify_gpt(original)
    data_start=START*SECTOR; data_end=EFI_START*SECTOR
    v=bytearray(original[data_start:data_end])
    ss,spc,res,nf=struct.unpack_from("<HBHB",v,11)
    fatsecs=struct.unpack_from("<I",v,36)[0]
    assert (ss,spc,res,nf)==(512,1,32,2)
    data=(res+nf*fatsecs)*ss
    def addr(c):return data+(c-2)*ss*spc
    root=addr(2)
    assert v[root:root+11]==b"Ventoy     " and not any(v[root+32:root+512])
    content=(json.dumps(CONFIG,indent=2)+"\n").encode()
    assert len(content)<ss
    alias=b"VENTOY~1JSO"
    # Root directory cluster 2, ventoy directory cluster 3, file cluster 4.
    v[root+32:root+64]=entry(b"VENTOY     ",0x10,3,ntcase=8)
    directory=addr(3);file=addr(4)
    assert not any(v[directory:file+ss])
    v[directory:directory+32]=entry(b".          ",0x10,3)
    v[directory+32:directory+64]=entry(b"..         ",0x10,0)
    v[directory+64:directory+96]=lfn("ventoy.json",alias)
    v[directory+96:directory+128]=entry(alias,0x20,4,len(content))
    v[file:file+len(content)]=content
    for fat in (res*ss,(res+fatsecs)*ss):
        assert struct.unpack_from("<II",v,fat+12)==(0,0)
        struct.pack_into("<II",v,fat+12,0x0fffffff,0x0fffffff)
    for info in (1*ss,7*ss):
        free,nxt=struct.unpack_from("<II",v,info+488)
        assert nxt==3 and free>2
        struct.pack_into("<II",v,info+488,free-2,5)
    # Independent read-back of directory and file chain, including LFN checksum.
    d=v[directory+64:directory+96];a=v[directory+96:directory+128]
    assert d[0]==0x41 and d[11]==15 and checksum(a[:11])==d[13]
    name=(d[1:11]+d[14:26]+d[28:32]).decode("utf-16le").split("\0")[0]
    assert name=="ventoy.json"
    cluster,size=struct.unpack_from("<HI",a,26)
    assert cluster==4 and json.loads(v[addr(cluster):addr(cluster)+size])==CONFIG
    assert v[res*ss:(res+fatsecs)*ss]==v[(res+fatsecs)*ss:(res+2*fatsecs)*ss]
    output=original[:data_start]+v+original[data_end:]
    assert len(output)==len(original)
    assert output[:data_start]==original[:data_start] and output[data_end:]==original[data_end:]
    verify_gpt(output)
    info=json.loads(BASE.with_suffix(".json").read_text())
    info.update(mode="GPT stock EFI, official Ventoy auto-F2 control plugin",image_sha256=sha(output),
                source_image_sha256=EXPECTED,plugin_path="/ventoy/ventoy.json",plugin=CONFIG)
    if OUT.exists() or OUT.with_suffix(".json").exists():raise FileExistsError(OUT)
    OUT.write_bytes(output); OUT.with_suffix(".json").write_text(json.dumps(info,indent=2)+"\n")
    assert sha(OUT.read_bytes())==info["image_sha256"]
    print(json.dumps(info,indent=2))
if __name__=="__main__":build()
