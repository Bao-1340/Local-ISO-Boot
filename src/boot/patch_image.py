import pathlib, sys, struct, lzma, json
ROOT=pathlib.Path(__file__).resolve().parent
from prepare_engine import entries, pack, sha
from build_gpt_image import verify_gpt
CACHE=ROOT.parents[1]/'vendor/cache'
BASE=CACHE/'Ventoy_1.1.19_GPT_AutoF2.img'
OUT=CACHE/'Ventoy_1.1.19_GPT_Local.img'
EXPECTED='16af869aba70352199e77ed059f9340c692481a16c227a0a8cd10c85119fa9a4'
START=133120*512
END=START+65536*512
class Fat:
    def __init__(self,b):
        self.b=bytearray(b)
        self.ss,self.spc,self.res,self.nf=struct.unpack_from('<HBHB',b,11)
        self.roots=struct.unpack_from('<H',b,17)[0]
        self.fs=struct.unpack_from('<H',b,22)[0]
        assert (self.ss,self.spc,self.res,self.nf,self.roots,self.fs)==(512,1,1,2,512,254)
        self.root=(self.res+self.nf*self.fs)*512
        self.data=self.root+self.roots*32
        self.maxcluster=(len(b)-self.data)//512+1
        self.fat=self.res*512
        assert self.b[self.fat:self.fat+self.fs*512]==self.b[self.fat+self.fs*512:self.root]
    def get(self,c): return struct.unpack_from('<H',self.b,self.fat+c*2)[0]
    def set(self,c,v):
        for i in range(2): struct.pack_into('<H',self.b,self.fat+i*self.fs*512+c*2,v)
    def addr(self,c): return self.data+(c-2)*512
    def chain(self,c):
        out=[]
        while c<0xfff8:
            assert 2<=c<=self.maxcluster and c not in out
            out.append(c); c=self.get(c)
        return out
    def directory(self,c=None):
        offsets=range(self.root,self.data,32) if c is None else (self.addr(k)+i for k in self.chain(c) for i in range(0,512,32))
        for a in offsets:
            n=self.b[a:a+11]
            if n[0]==0: break
            if n[0]==229 or self.b[a+11]==15: continue
            yield bytes(n),a
    def find(self,name,c=None): return next(a for n,a in self.directory(c) if n==name)
    def first(self,a): return struct.unpack_from('<H',self.b,a+26)[0]
    def read(self,a):
        size=struct.unpack_from('<I',self.b,a+28)[0]
        return b''.join(self.b[self.addr(c):self.addr(c)+512] for c in self.chain(self.first(a)))[:size]
    def replace(self,a,content):
        old=self.chain(self.first(a)); needed=(len(content)+511)//512
        free=[c for c in range(2,self.maxcluster+1) if self.get(c)==0]
        new=(old+free)[:needed]; assert len(new)==needed
        for c in old: self.set(c,0)
        for i,c in enumerate(new):
            self.set(c,new[i+1] if i+1<len(new) else 0xffff)
            self.b[self.addr(c):self.addr(c)+512]=content[i*512:(i+1)*512].ljust(512,b'\0')
        struct.pack_into('<HI',self.b,a+26,new[0],len(content))
        assert self.read(a)==content
    def files(self,c=None,prefix=''):
        out={}
        for n,a in self.directory(c):
            if n.startswith(b'.') or self.b[a+11]&8: continue
            name=prefix+n.decode('ascii')
            if self.b[a+11]&16: out.update(self.files(self.first(a),name+'/'))
            else:
                size=struct.unpack_from('<I',self.b,a+28)[0]
                out[name]=sha(self.read(a)) if size else sha(b'')
        return out
def patch_named(items,name,fn):
    hits=[n for n,h,v in items if n.lstrip('./')==name]
    assert len(hits)==1,(name,hits)
    return [(n,h,fn(v) if n==hits[0] else v) for n,h,v in items]
def xz_patch(v,fn):
    d=lzma.LZMADecompressor(); raw=d.decompress(v)
    assert d.eof and not d.unused_data
    return lzma.compress(fn(raw),check=d.check,preset=6)
def main():
    original=BASE.read_bytes(); assert sha(original)==EXPECTED
    verify_gpt(original)
    fat=Fat(original[START:END]); before=fat.files()
    ventoy=fat.first(fat.find(b'VENTOY     '))
    a=fat.find(b'VENTOY~1CPI',ventoy)
    outer=entries(fat.read(a))
    print('outer:',[n for n,h,v in outer])
    def inner_patch(raw):
        inner=entries(raw)
        def lib_patch(v):
            t=v.decode()
            print('available funcs:',[x for x in t.splitlines() if '()' in x and '{' in x])
            branches={
                'get_ventoy_disk_name':'if bao_prepare; then echo /dev/baovtoy; else echo unknown; fi; return 0',
                'wait_for_usb_disk_ready':'bao_wait; return $?',
                'check_usb_disk_ready':'bao_prepare; return $?',
                'not_ventoy_disk':'bao_prepare; case "$1" in baovtoy|baovtoy2|/dev/baovtoy|/dev/baovtoy2) return 1;; esac; return 0',
                'is_inotify_ventoy_part':'bao_prepare; case "$1" in baovtoy2|/dev/baovtoy2) return 0;; esac; return 1',
                'ventoy_udev_disk_common_hook':'bao_prepare; return $?',
                'create_ventoy_device_mapper':'bao_prepare; return $?',
                'ventoy_copy_device_mapper':'bao_prepare; return $?',
                'ventoy_create_wrapper_dm':'return 1',
                'create_ventoy_wrapper_device_mapper':'return 1',
                'ventoy_swap_device':'return 1',
                'ventoy_extract_vtloopex':'return 1',
                'set_ventoy_hook_finish':'bao_prepare && echo 1 > "$VTOY_PATH/hook_finish"; return $?',
                'ventoy_mount_iso_part':'return 1',
                'ventoy_create_dev_ventoy_part':'bao_prepare; return $?',
                'ventoy_remove_all_dm':'return 0',
            }
            import re
            for name,code in branches.items():
                pat=r'(?m)^'+name+r'\s*\(\)\s*\{'
                t,n=re.subn(pat,lambda m:m.group(0)+'\n    if bao_local_mode; then '+code+'; fi\n',t)
                assert n==1,(name,n)
            return (t+'\n'+(ROOT/'local_handoff.sh').read_text()+'\n').encode()
        inner=patch_named(inner,'hook/ventoy-hook-lib.sh',lib_patch)
        return pack(inner)
    outer=patch_named(outer,'ventoy/hook.cpio.xz',lambda v:xz_patch(v,inner_patch))
    def chain_patch(raw):
        t=raw.decode()
        assert t.count("$BUSYBOX_PATH/umount /proc")==1
        marker='# Step 5'
        assert t.count(marker)==1
        worker="""
# BaoNMT: detect local source as soon as Linux discovers physical disks.
if [ "$($BUSYBOX_PATH/hexdump -n 5 -s 455 -e '5/1 "%02x"' "$VTOY_PATH/ventoy_os_param" 2>>"$VTOY_PATH/local-handoff.log")" = "01ca8a5604" ]; then
    echo "BaoNMT v5.0.6: early handoff worker scheduled" >>"$VTOY_PATH/local-handoff.log"
    "$BUSYBOX_PATH/sh" -c '. /ventoy/hook/ventoy-hook-lib.sh; bao_wait' >>"$VTOY_PATH/local-handoff.log" 2>&1 &
fi

"""
        return t.replace("$BUSYBOX_PATH/umount /proc",worker+"$BUSYBOX_PATH/umount /proc",1).encode()
    outer=patch_named(outer,'ventoy/ventoy_chain.sh.xz',lambda v:xz_patch(v,chain_patch))
    new_cpio=pack(outer)
    assert [(n,v) for n,h,v in entries(new_cpio)]==[(n,v) for n,h,v in outer]
    fat.replace(a,new_cpio)
    after=Fat(fat.b).files()
    assert before.keys()==after.keys()
    changed=[n for n in before if before[n]!=after[n]]
    assert changed==['VENTOY     /VENTOY~1CPI'],changed
    output=original[:START]+fat.b+original[END:]
    assert output[:START]==original[:START] and output[END:]==original[END:]
    verify_gpt(output)
    manifest=json.loads(BASE.with_suffix('.json').read_text())
    manifest.update(mode='experimental local Linux read-only handoff',source_image_sha256=EXPECTED,image_sha256=sha(output),changed_files=changed,efi_sha256=sha(fat.b))
    OUT.parent.mkdir(exist_ok=True)
    OUT.write_bytes(output); OUT.with_suffix('.json').write_text(json.dumps(manifest,indent=2)+'\n')
    print('output:',OUT,manifest['image_sha256'],'cpio',len(new_cpio))
if __name__=='__main__': main()

