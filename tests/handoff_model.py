"""Read-only reference resolver for local-ISO Ventoy handoff (not boot code).

Uses the packed 512-byte Ventoy OS parameter ABI and modelled disk inventory.
Never opens devices or calls dmsetup; Linux port must obtain inventory read-only
from sysfs and validated sector zero, and check the extents against geometry.
"""
from dataclasses import dataclass
import struct
from pathlib import PurePosixPath

# Do not assume the magic from a guessed value: supply the real known magic
# verified by the installed tool in integration. The model verifies the full
# 16-byte expected magic and byte-sum checksum before decoding.
SYNTHETIC_SIGNATURE=bytes.fromhex("ca8a5604") # image bytes, not uint32 text

@dataclass(frozen=True)
class Params:
    guid:bytes
    disk_guid:bytes
    disk_size:int
    part_id:int
    fs_type:int
    iso_path:str
    iso_size:int
    vlnk:bool
    boot_disk_signature:bytes
    source_signature:bytes

def parse_param(data:bytes, expected_magic:bytes)->Params:
    if len(data)!=512 or len(expected_magic)!=16 or data[:16]!=expected_magic or sum(data)%256:
        raise ValueError("invalid parameter structure")
    disk_size,part_id,fs_type=struct.unpack_from("<QHH",data,33)
    path=data[45:429].split(b"\0",1)[0].decode("utf-8",errors="strict")
    size=struct.unpack_from("<Q",data,429)[0]
    if not path.startswith("/") or ".." in PurePosixPath(path).parts or not size or part_id<1:
        raise ValueError("invalid image path or partition")
    return Params(data[:16],data[17:33],disk_size,part_id,fs_type,path,size,
                  data[455]==1,data[456:460],data[481:485])

@dataclass(frozen=True)
class Partition:
    number:int
    start512:int
    count512:int

@dataclass(frozen=True)
class Disk:
    name:str
    size_bytes:int
    sector0:bytes
    logical_sector_bytes:int
    partitions:tuple[Partition,...]
    gpt:bool=False

def resolve_source(p:Params, disks:list[Disk], local_signature:bytes=SYNTHETIC_SIGNATURE):
    # This mode must never run against a normal physical Ventoy install.
    if not p.vlnk or p.boot_disk_signature!=local_signature:
        raise ValueError("not local-ISO handoff")
    if not p.disk_size:
        raise ValueError("missing reliable source identity")
    matches=[]
    for d in disks:
        if d.logical_sector_bytes!=512 or len(d.sector0)<512 or d.sector0[510:512]!=b"\x55\xaa":
            continue
        if p.source_signature==bytes(4) and not d.gpt:
            continue
        if d.size_bytes!=p.disk_size or d.sector0[440:444]!=p.source_signature:
            continue
        # Ventoy disk GUID uses bytes 0x180..0x18f, not GPT disk GUID.
        if d.sector0[384:400]!=p.disk_guid:
            continue
        part=[v for v in d.partitions if v.number==p.part_id]
        if len(part)!=1:continue
        v=part[0]
        if v.start512<1 or v.count512<1 or (v.start512+v.count512)*512>d.size_bytes:
            continue
        matches.append((d,v))
    if len(matches)!=1:
        raise ValueError(f"source identity ambiguous or absent: {len(matches)} matches")
    # Weak zero identity still requires media verification before mapper creation.
    return matches[0]

def validate_linear_extents(p:Params, d:Disk, part:Partition, extents:list[tuple[int,int,int]]):
    """Model normalized Linux dm linear extents: (image_lba512,length,physical_lba512).
    Not a parser for Ventoy binary chunks: actual units and overlays must be
    normalized and independently validated before applying to dmsetup.
    """
    if d.logical_sector_bytes!=512:
        raise ValueError("4Kn not validated in this reference")
    cursor=0
    for img,n,src in extents:
        if img!=cursor or n<=0 or src<part.start512 or src+n>part.start512+part.count512:
            raise ValueError("noncontiguous logical coverage or physical range invalid")
        cursor+=n
    if cursor!=(p.iso_size+511)//512:
        raise ValueError("extent coverage differs from ISO size")
    return True

def decode_binary_map(raw:bytes, part:Partition, iso_size:int):
    if not raw or len(raw)%24 or len(raw)>16777216:
        raise ValueError("invalid chunk structure")
    want=(iso_size+511)//512
    cursor=0
    out=[]
    chunks=list(struct.iter_unpack("<IIQQ",raw))
    for i,(a,b,x,y) in enumerate(chunks):
        length=y-x+1
        img=(b-a+1)*4
        if a*4!=cursor or b<a or y<x or x<part.start512 or y>=part.start512+part.count512 or cursor>=want:
            raise ValueError("invalid chunk geometry")
        remaining=want-cursor
        if i==len(chunks)-1 and remaining<=length and length-remaining<=3 and remaining<=img and img-remaining<=3:
            length=remaining
        elif length!=img or length>remaining:
            raise ValueError("invalid chunk length")
        out.append((cursor,length,x))
        cursor+=length
    if cursor!=want or not want:
        raise ValueError("invalid coverage")
    return out

def validate_runtime_parameter(data:bytes, expected_magic:bytes):
    if len(data)<512:
        raise ValueError("truncated OS parameter")
    return parse_param(data[:512], expected_magic)
