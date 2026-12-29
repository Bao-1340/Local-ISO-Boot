"""Verify actual GRUBFM 7.4.0 map option descriptors, not string presence.

Pinned upstream ELF module contains relocated struct grub_arg_option records.
The 'disk' text is an argument label at +24, not a long option at +0.
"""
import pathlib, struct, hashlib, sys

EXPECTED='23630439fce90a2df0fd5fbc745cca07e9a871c5015bca307aecac2b3c449fb9'

def main(path):
    b=path.read_bytes()
    assert hashlib.sha256(b).hexdigest()==EXPECTED
    marker=b.index(b"Don't boot virtual disk.")
    e=b[b.rfind(b'\x7fELF',0,marker):]
    shoff=struct.unpack_from('<Q',e,40)[0]; z,n,_=struct.unpack_from('<HHH',e,58)
    sh=[struct.unpack_from('<IIQQQQIIQQ',e,shoff+i*z) for i in range(n)]
    assert e[sh[12][4]:sh[12][4]+sh[12][5]]==b'map\x00'
    syms=[struct.unpack_from('<IBBHQQ',e,sh[13][4]+i*24) for i in range(sh[13][5]//24)]
    r={}
    for i in range(sh[4][5]//24):
        o,info,a=struct.unpack_from('<QQq',e,sh[4][4]+i*24)
        _,_,_,s,v,_=syms[info>>32]
        if s in (5,6):r[o]=e[sh[s][4]+v+a:].split(b'\0',1)[0].decode()
    options={}
    for o in range(0xa0,0x258,0x28):
        name=r[o]; short=chr(e[sh[3][4]+o+8]); options[name]=r.get(o+24)
        print(f'--{name} {"-"+short if short != chr(0) else ""}: {r.get(o+16)}; arg: {r.get(o+24)}')
    assert 'disk' not in options and options['eltorito']=='disk' and options['unmap']=='disk'
    assert all(name in options for name in ('mem','type','first','no_g4d','no_vt','nb'))

if __name__=='__main__': main(pathlib.Path(sys.argv[1]))
