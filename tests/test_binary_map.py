from pathlib import Path
import os,re,struct,subprocess,unittest,shutil
SRC=(Path(__file__).resolve().parents[1]/'src/boot/local_handoff.sh').read_text()
AWK=shutil.which('awk') or next((Path(p).parent/'usr/bin/awk.exe' for p in os.environ['PATH'].split(os.pathsep) if (Path(p).parent/'usr/bin/awk.exe').is_file()),None)
if AWK:
    try:
        probe=subprocess.run([str(AWK),'BEGIN {exit 0}'],capture_output=True)
        if probe.returncode: AWK=None
    except OSError: AWK=None
CODE=SRC.split('bao_build_table() {',1)[1].split("-v chunks=",1)[1].split("'",2)[1]
@unittest.skipUnless(AWK,'GNU awk unavailable')
class BinaryMapTests(unittest.TestCase):
    def run_map(self, chunks, iso_bytes=8192):
        data=''.join(struct.pack('<IIQQ',*c).hex()+'\n' for c in chunks)
        return subprocess.run([str(AWK),'-v','p=/dev/nvme1n1p1','-v','st=2048','-v','n=100000','-v',f'bytes={iso_bytes}','-v',f'chunks={len(chunks)}',CODE],input=data,text=True,capture_output=True)
    def test_fragmented(self):
        r=self.run_map([(0,1,3000,3007),(2,3,8000,8007)])
        self.assertEqual(r.returncode,0,r.stderr)
        self.assertEqual(r.stdout.splitlines(),['0 8 linear /dev/nvme1n1p1 952','8 8 linear /dev/nvme1n1p1 5952'])
    def test_wrong_offset(self):
        self.assertNotEqual(self.run_map([(0,3,1,16)]).returncode,0)
    def test_gap(self):
        self.assertNotEqual(self.run_map([(0,1,3000,3007),(3,4,8000,8007)]).returncode,0)
    def test_short(self):
        self.assertNotEqual(self.run_map([(0,1,3000,3007)]).returncode,0)
    def test_final_rounding(self):
        r=self.run_map([(0,3,3000,3015)],iso_bytes=7680)
        self.assertEqual(r.returncode,0,r.stderr)
        self.assertEqual(r.stdout.strip(),'0 15 linear /dev/nvme1n1p1 952')
    def test_wrong_length(self):
        self.assertNotEqual(self.run_map([(0,3,3000,3019)]).returncode,0)
if __name__=='__main__': unittest.main()
