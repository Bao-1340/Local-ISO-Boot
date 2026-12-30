"""Compare the binary inventory to exact tracked blobs (not proof of corresponding source)."""
from pathlib import Path
import collections
import csv
import hashlib
import subprocess

ROOT = Path(__file__).resolve().parents[1]
AUDIT = ROOT / 'vendor/audit'
UPSTREAM = ROOT / '_release_stage/upstream'

def main():
    by_hash = collections.defaultdict(list)
    pins = {'Ventoy': 'ddea24e438671d4ce84e2223ae050ad9f5e0766c',
            'grub2-filemanager': 'cba50f363763c4639e2bf059335f656ddccf5f0c'}
    for name, pin in pins.items():
        repo = UPSTREAM / name
        assert subprocess.check_output(['git', '-C', str(repo), 'rev-parse', 'HEAD']).decode().strip() == pin
        assert not subprocess.check_output(['git', '-C', str(repo), 'status', '--porcelain'])
        paths = subprocess.check_output(['git', '-C', str(repo), 'ls-files', '-z']).decode('utf-8').split('\0')
        for rel in filter(None, paths):
            path = repo / rel
            if path.is_file() and not path.is_symlink():
                with path.open('rb') as f:
                    h = hashlib.sha256()
                    for block in iter(lambda: f.read(1048576), b''):
                        h.update(block)
                    digest = h.hexdigest()
                by_hash[digest].append(name + '/' + rel)
    with (AUDIT / 'payload-inventory.tsv').open(encoding='utf-8', newline='') as f:
        rows = list(csv.DictReader(f, delimiter='\t'))
    count = 0
    with (AUDIT / 'upstream-blob-matches.tsv').open('w', encoding='utf-8', newline='') as f:
        w = csv.writer(f, delimiter='\t', lineterminator='\n')
        w.writerow(['container_path', 'sha256', 'exact_tracked_blob_matches'])
        for row in rows:
            matches = by_hash.get(row['sha256'], []) if int(row['bytes']) else []
            if matches:
                count += 1
            w.writerow([row['container_path'], row['sha256'], '; '.join(matches)])
    print(f'{count}/{len(rows)} inventory records exactly match nonempty tracked checkout files. Not source verification.')

if __name__ == '__main__':
    main()
