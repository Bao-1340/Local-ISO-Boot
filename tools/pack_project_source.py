"""Pack only reviewed project paths. Copyright (c) 2026 BaoNMT; GPL-3.0-or-later.

This is an INCOMPLETE source archive until the upstream audit is completed.
"""
from pathlib import Path
import hashlib
import zipfile

ROOT = Path(__file__).resolve().parents[1]
TOP = ('LICENSE', 'COPYRIGHT.md', 'README.md', 'CHANGELOG.md', 'THIRD_PARTY_NOTICES.md',
       'Build.ps1', '.gitignore', '.gitattributes')
DIRS = ('src', 'tests', 'tools', 'docs', 'licenses', 'vendor')
ALLOWED = {'.cs', '.ps1', '.py', '.sh', '.manifest', '.md', '.txt', '.json', '.ico', '.tsv', '.patch'}


def main():
    files = [ROOT / x for x in TOP]
    for folder in DIRS:
        for path in (ROOT / folder).rglob('*'):
            rel = path.relative_to(ROOT)
            if any(x in ('cache', '__pycache__', '.git') for x in rel.parts):
                continue
            if path.is_file() and path.suffix.lower() in ALLOWED:
                files.append(path)
    dist = ROOT / 'dist'
    out = dist / 'LocalISOBoot_v1.0_ProjectSource_PENDING.zip'
    exe = dist / 'LocalISOBoot_v1.0.exe'
    if out.exists():
        raise FileExistsError(out)
    if not exe.is_file():
        raise FileNotFoundError(exe)
    with zipfile.ZipFile(out, 'x', compression=zipfile.ZIP_DEFLATED, compresslevel=9) as z:
        for path in sorted(files):
            if path.is_symlink():
                raise ValueError(f'Unexpected symlink: {path}')
            z.write(path, 'LocalISOBoot/' + path.relative_to(ROOT).as_posix())
    with zipfile.ZipFile(out) as z:
        assert z.testzip() is None
        assert len(z.namelist()) == len(files)
    sums = ''.join(f'{hashlib.sha256(p.read_bytes()).hexdigest()}  {p.name}\n' for p in (exe, out))
    (dist / 'SHA256SUMS_PENDING.txt').write_text(sums, encoding='ascii')
    print(f'{out.name}: {len(files)} files; upstream source audit PENDING')
    print(sums)


if __name__ == '__main__':
    main()
