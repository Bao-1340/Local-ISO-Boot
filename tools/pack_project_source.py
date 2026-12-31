"""Pack only reviewed project paths. Copyright (c) 2026 BaoNMT; GPL-3.0-or-later.

Packages project source and build tools; upstream dependencies are obtained separately.
"""
from pathlib import Path
import hashlib
import argparse
import re
import zipfile

ROOT = Path(__file__).resolve().parents[1]
TOP = ('LICENSE', 'COPYRIGHT.md', 'README.md', 'CHANGELOG.md', 'THIRD_PARTY_NOTICES.md',
       'Build.ps1', 'Build-v2.ps1', 'Build-v3.ps1', '.gitignore', '.gitattributes')
DIRS = ('src', 'tests', 'tools', 'docs', 'licenses', 'vendor')
ALLOWED = {'.cs', '.ps1', '.py', '.sh', '.manifest', '.md', '.txt', '.json', '.ico', '.tsv', '.patch'}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--edition", choices=("v1", "v2", "v3"), default="v2")
    args = parser.parse_args()
    version = "1.0" if args.edition == "v1" else re.search(r"\$version='([0-9.]+)'", (ROOT / f"Build-{args.edition}.ps1").read_text()).group(1)
    files = [ROOT / x for x in TOP]
    for folder in DIRS:
        for path in (ROOT / folder).rglob('*'):
            rel = path.relative_to(ROOT)
            if any(x in ('cache', '__pycache__', '.git') for x in rel.parts):
                continue
            if path.is_file() and path.suffix.lower() in ALLOWED:
                files.append(path)
    dist = ROOT / 'dist'
    out = dist / f'LocalISOBoot_v{version}_ProjectSource.zip'
    exe = dist / f'LocalISOBoot_v{version}.exe'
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
    (dist / f'SHA256SUMS_v{version}_SOURCE.txt').write_text(sums, encoding='ascii')
    print(f'{out.name}: {len(files)} files; project source and build tools')
    print(sums)


if __name__ == '__main__':
    main()
