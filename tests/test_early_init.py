from pathlib import Path
import sys,lzma,unittest
sys.path.insert(0,str(Path(__file__).resolve().parents[1]/'src/boot'))
from patch_image import Fat,OUT,START,END,entries
@unittest.skipUnless(OUT.is_file(),"carrier not prepared")
class EarlyInitTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        f=Fat(OUT.read_bytes()[START:END]);a=f.find(b'VENTOY~1CPI',f.first(f.find(b'VENTOY     ')))
        o={n:v for n,h,v in entries(f.read(a))}
        cls.chain=lzma.decompress(o['ventoy/ventoy_chain.sh.xz']).decode()
        inner={n:v for n,h,v in entries(lzma.decompress(o['ventoy/hook.cpio.xz']))}
        cls.lib=inner['hook/ventoy-hook-lib.sh'].decode()
    def test_chain_no_early_dev_redirect(self):
        worker=self.chain.split('# BaoNMT: detect local source',1)[1].split('$BUSYBOX_PATH/umount /proc',1)[0]
        self.assertNotIn('/dev/null',worker)
        self.assertIn('early handoff worker scheduled',worker)
        self.assertIn('bao_wait',worker)
    def test_local_detection_no_early_dev_redirect(self):
        mode=self.lib.split('bao_local_mode() {',1)[1].split('\n}',1)[0]
        self.assertNotIn('/dev/null',mode)
    def test_meta_validation_uses_fixed_hex(self):
        block=self.lib.split('bao_check_metadata() {',1)[1].split('\n}',1)[0]
        self.assertIn('512/1',block)
        self.assertIn('bao_sum+0x$bao_pair',block)
        self.assertNotIn('$BUSYBOX_PATH/stat',block)
        self.assertNotIn('$BUSYBOX_PATH/awk',block)
        self.assertIn('actual byte checksum remainder=',block)
    def test_map_waits_for_device_filesystems(self):
        prepare=self.lib.split('bao_prepare() {',1)[1].split('\n}',1)[0]
        guard=prepare.index('if [ ! -c /dev/null ]')
        self.assertIn('[ ! -d /sys/block ]',prepare)
        self.assertIn('[ ! -r /proc/devices ]',prepare)
        self.assertLess(guard,prepare.index('2>/dev/null'))
        self.assertLess(guard,prepare.index('bao_resolve || exit 1'))
if __name__=='__main__':unittest.main()
