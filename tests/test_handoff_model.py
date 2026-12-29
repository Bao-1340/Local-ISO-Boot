import struct,unittest
from dataclasses import replace
from pathlib import Path
from handoff_model import *

MAGIC=b"test magic ABI!!"
class ResolveTests(unittest.TestCase):
    def setUp(self):
        self.raw=bytearray(512)
        self.raw[:16]=MAGIC
        self.raw[17:33]=bytes(range(16))
        struct.pack_into("<QHH",self.raw,33,512*100000,3,1)
        self.raw[45:45+len(b"/ISO/Test Linux.iso")]=b"/ISO/Test Linux.iso"
        struct.pack_into("<Q",self.raw,429,4096)
        self.raw[455]=1
        self.raw[456:460]=SYNTHETIC_SIGNATURE
        self.raw[481:485]=b"abcd"
        self.raw[16]=(-sum(self.raw))%256
        self.p=parse_param(bytes(self.raw),MAGIC)
        mbr=bytearray(512);mbr[384:400]=self.p.disk_guid;mbr[440:444]=b"abcd";mbr[510:512]=b"\x55\xaa"
        self.part=Partition(3,2048,80000)
        self.disk=Disk("nvme0n1",512*100000,bytes(mbr),512,(self.part,))
    def test_source(self):
        self.assertEqual(resolve_source(self.p,[self.disk]),(self.disk,self.part))
    def test_duplicate(self):
        with self.assertRaises(ValueError):resolve_source(self.p,[self.disk,self.disk])
    def test_wrong_disk(self):
        with self.assertRaises(ValueError):resolve_source(self.p,[])
    def test_zero_signature_gpt(self):
        p=replace(self.p,source_signature=bytes(4))
        mbr=bytearray(self.disk.sector0);mbr[440:444]=bytes(4)
        d=replace(self.disk,sector0=bytes(mbr),gpt=True)
        self.assertEqual(resolve_source(p,[d]),(d,self.part))
        with self.assertRaises(ValueError):resolve_source(p,[d,d])
        with self.assertRaises(ValueError):resolve_source(p,[replace(d,gpt=False)])
    def test_zero_identifier_with_nonzero_signature(self):
        p=replace(self.p,disk_guid=bytes(16))
        mbr=bytearray(self.disk.sector0);mbr[384:400]=bytes(16)
        d=replace(self.disk,sector0=bytes(mbr))
        self.assertEqual(resolve_source(p,[d]),(d,self.part))
    def test_both_zero_unique_gpt_candidate(self):
        p=replace(self.p,disk_guid=bytes(16),source_signature=bytes(4))
        mbr=bytearray(self.disk.sector0);mbr[384:400]=bytes(16);mbr[440:444]=bytes(4)
        d=replace(self.disk,sector0=bytes(mbr),gpt=True)
        self.assertEqual(resolve_source(p,[d]),(d,self.part))
        with self.assertRaises(ValueError):resolve_source(p,[d,d])
        with self.assertRaises(ValueError):resolve_source(p,[replace(d,gpt=False)])
    def test_same_mbr_different_size(self):
        d=replace(self.disk,size_bytes=self.disk.size_bytes*2)
        self.assertEqual(resolve_source(self.p,[d,self.disk]),(self.disk,self.part))
    def test_4kn_rejected(self):
        with self.assertRaises(ValueError):resolve_source(self.p,[replace(self.disk,logical_sector_bytes=4096)])
    def test_runtime_metadata_padded(self):
        self.assertEqual(validate_runtime_parameter(bytes(self.raw)+bytes(1536),MAGIC),self.p)
    def test_runtime_metadata_truncated(self):
        with self.assertRaises(ValueError):validate_runtime_parameter(bytes(self.raw[:511]),MAGIC)
    def test_runtime_metadata_invalid_magic(self):
        raw=bytearray(self.raw); raw[0]^=1; raw[16]=0; raw[16]=(-sum(raw))%256
        with self.assertRaises(ValueError):validate_runtime_parameter(bytes(raw),MAGIC)
    def test_runtime_metadata_wrong_sum(self):
        raw=bytearray(self.raw);raw[100]^=1
        with self.assertRaises(ValueError):validate_runtime_parameter(bytes(raw),MAGIC)
    def test_checksum(self):
        self.raw[100]^=1
        with self.assertRaises(ValueError):parse_param(bytes(self.raw),MAGIC)
    def test_extents(self):
        self.assertTrue(validate_linear_extents(self.p,self.disk,self.part,[(0,4,3000),(4,4,9000)]))
    def test_bounds(self):
        with self.assertRaises(ValueError):validate_linear_extents(self.p,self.disk,self.part,[(0,8,1)])
    def test_gap(self):
        with self.assertRaises(ValueError):validate_linear_extents(self.p,self.disk,self.part,[(1,8,3000)])
    def test_binary_fragmented(self):
        data=struct.pack("<IIQQIIQQ",0,0,3000,3003,1,1,9000,9003)
        self.assertEqual(decode_binary_map(data,self.part,4096),[(0,4,3000),(4,4,9000)])
    def test_binary_bounds(self):
        for data in [struct.pack("<IIQQ",0,1,1,8),struct.pack("<IIQQ",1,2,3000,3007),struct.pack("<IIQQ",0,1,3000,3011),b"x"]:
            with self.assertRaises(ValueError):decode_binary_map(data,self.part,4096)
    def test_two_equal_size_nvme_disks(self):
        p=replace(self.p,disk_size=512110190592,part_id=1,source_signature=bytes(4),disk_guid=bytes(16))
        mbr=bytearray(512);mbr[510:512]=b"\x55\xaa"
        zero=Disk("nvme1n1",p.disk_size,bytes(mbr),512,(Partition(1,2048,997140480),),True)
        mbr[440:444]=bytes.fromhex("11223344")
        other=Disk("nvme0n1",p.disk_size,bytes(mbr),512,(Partition(1,2048,204800),),True)
        self.assertEqual(resolve_source(p,[other,zero]),(zero,zero.partitions[0]))
    def test_signature_matches_current_image(self):
        p=Path(__file__).resolve().parents[1]/"vendor/cache/Ventoy_1.1.19_GPT_AutoF2.img"
        if not p.is_file(): self.skipTest("carrier not prepared")
        with p.open("rb") as f:self.assertEqual(f.read(512)[440:444],SYNTHETIC_SIGNATURE)
if __name__=="__main__":unittest.main(verbosity=2)
