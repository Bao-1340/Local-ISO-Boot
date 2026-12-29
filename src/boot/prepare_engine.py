"""Rebuild only the pinned GRUBFM embedded CPIO/XZ script module.

No PE executable code, module headers, section sizes or relocation data are
modified. Repack must fit the existing aligned module and pass round-trip checks.
The result is experimental until boot-tested in a VM.
"""
import hashlib
import lzma
import pathlib
import re
import struct
import sys

UPSTREAM = '23630439fce90a2df0fd5fbc745cca07e9a871c5015bca307aecac2b3c449fb9'
BASE = 'boot/grubfm/'
OFFSET = 3995960  # assert pinned original and GRUB module header below
MODULE_SIZE = 3657736


def sha(data):
    return hashlib.sha256(data).hexdigest()


def entries(raw):
    out, p = [], 0
    while raw[p:p+6] == b'070701':
        h = [int(raw[p+6+i*8:p+14+i*8], 16) for i in range(13)]
        n = h[11]
        name = raw[p+110:p+110+n-1].decode('utf-8')
        start = (p+110+n+3) & ~3
        data = raw[start:start+h[6]]
        p = (start+h[6]+3) & ~3
        out.append((name, h, data))
        if name == 'TRAILER!!!':
            if any(raw[p:]):
                raise ValueError('Nonzero CPIO trailer padding')
            return out
    raise ValueError('Invalid newc CPIO')


def pack(items):
    out = bytearray()
    for name, hdr, data in items:
        n = name.encode()+b'\0'
        h = hdr.copy(); h[6] = len(data); h[11] = len(n)
        out += b'070701'+b''.join(f'{v:08X}'.encode() for v in h)+n
        out += bytes((-len(out)) % 4); out += data
        out += bytes((-len(out)) % 4)
    out += bytes((-len(out)) % 512)
    return bytes(out)


