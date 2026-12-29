import struct
import hashlib

SECTOR = 512
START = 2048
DATA_SECTORS = 131072  # 64 MiB, enough clusters for FAT32 at 512 bytes/cluster
EFI_SECTORS = 65536
EFI_START = START + DATA_SECTORS
TOTAL = EFI_START + EFI_SECTORS


def digest(data):
    return hashlib.sha256(data).hexdigest()


def make_fat32():
    reserved, nfats, sectors_per_cluster = 32, 2, 1
    fat_sectors = 1
    while True:
        clusters = (DATA_SECTORS - reserved - nfats * fat_sectors) // sectors_per_cluster
        needed = (4 * (clusters + 2) + SECTOR - 1) // SECTOR
        if needed <= fat_sectors:
            break
        fat_sectors = needed
    assert 65525 <= clusters < 0x0FFFFFF5
    volume = bytearray(DATA_SECTORS * SECTOR)
    boot = bytearray(SECTOR)
    boot[:11] = b'\xeb\x58\x90MSWIN4.1'
    struct.pack_into('<HBHBHHBHHHII', boot, 11, SECTOR, sectors_per_cluster, reserved, nfats, 0, 0, 0xF8, 0, 63, 255, START, DATA_SECTORS)
    struct.pack_into('<IHHIHH', boot, 36, fat_sectors, 0, 0, 2, 1, 6)
    struct.pack_into('<BBBI', boot, 64, 0x80, 0, 0x29, 0xB4012026)
    boot[71:82] = b'Ventoy     '
    boot[82:90] = b'FAT32   '
    boot[510:512] = b'\x55\xaa'
    fsinfo = bytearray(SECTOR)
    struct.pack_into('<I', fsinfo, 0, 0x41615252)
    struct.pack_into('<III', fsinfo, 484, 0x61417272, clusters - 1, 3)
    struct.pack_into('<I', fsinfo, 508, 0xAA550000)
    for lba, block in ((0, boot), (1, fsinfo), (6, boot), (7, fsinfo)):
        volume[lba * SECTOR:(lba + 1) * SECTOR] = block
    for lba in (reserved, reserved + fat_sectors):
        struct.pack_into('<III', volume, lba * SECTOR, 0x0FFFFFF8, 0xFFFFFFFF, 0x0FFFFFFF)
    root = (reserved + nfats * fat_sectors) * SECTOR
    volume[root:root + 11] = b'Ventoy     '
    volume[root + 11] = 8
    return volume


