from pathlib import Path
import argparse, hashlib, sys

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0,str(ROOT/'src/boot'))
import build_gpt_image, add_auto_browse, patch_image

def check(path, digest):
    if not path.is_file() or hashlib.sha256(path.read_bytes()).hexdigest()!=digest:
        raise SystemExit(f'Unexpected/missing dependency output: {path}')

def main():
    p=argparse.ArgumentParser(description='Prepare the pinned LocalISO Boot carrier, entirely in files.')
    p.add_argument('--ventoy-release',required=True,type=Path)
    a=p.parse_args()
    cache=ROOT/'vendor/cache'; cache.mkdir(parents=True,exist_ok=True)
    gpt=cache/'Ventoy_1.1.19_GPT.img'
    if not gpt.exists(): build_gpt_image.build(a.ventoy_release,gpt)
    check(gpt,'45d66a1a82b71994fe4d65f648158d707c2ffcd36054c915c23315b11f4e372d')
    if not add_auto_browse.OUT.exists(): add_auto_browse.build()
    check(add_auto_browse.OUT,'16af869aba70352199e77ed059f9340c692481a16c227a0a8cd10c85119fa9a4')
    if not patch_image.OUT.exists(): patch_image.main()
    check(patch_image.OUT,'f456212eb28bcf9403124779b5f418b457656f187a720a6b349897fcb8826423')
    print('Pinned Ventoy carrier verified.')
if __name__=='__main__': main()
