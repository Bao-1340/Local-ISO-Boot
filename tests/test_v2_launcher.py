import hashlib
import pathlib
import subprocess
import sys
import unittest

ROOT = pathlib.Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / 'src' / 'boot'))
from prepare_engine import entries, OFFSET, BASE
import lzma

class V2LauncherTests(unittest.TestCase):
    def test_carrier_pinned(self):
        p=ROOT/'vendor/cache/Ventoy_1.1.19_GPT_Local.img'
        if not p.exists(): self.skipTest('Pinned carrier not present')
        self.assertEqual(hashlib.sha256(p.read_bytes()).hexdigest(),'f456212eb28bcf9403124779b5f418b457656f187a720a6b349897fcb8826423')
    def test_launcher_config(self):
        p=ROOT/'_release_stage/launcher-v2.efi'
        if not p.exists(): self.skipTest('Build staging launcher not present')
        pe=p.read_bytes()
        self.assertEqual(hashlib.sha256(pe).hexdigest(),'46e169e4d97d8cc2cead62883305d581c29aa4d79fc67d3391f9e605145a5afc')
        init={n:v for n,h,v in entries(lzma.LZMADecompressor().decompress(pe[OFFSET:]))}[BASE+'init.sh'].decode()
        self.assertIn('source "${cmdpath}/engine.cfg"',init)
        self.assertIn('search --no-floppy --fs-uuid --set=bao_disk "${bao_uuid}"',init)
        self.assertIn('if [ ! -f "(${bao_disk})${bao_path}" ]',init)
        self.assertNotIn('search --no-floppy --file --set=bao_disk',init)
        self.assertIn('map --mem --type=HD --first --no_g4d --no_vt --nb',init)

if __name__=='__main__': unittest.main()
