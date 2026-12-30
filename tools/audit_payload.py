"""Read-only boot payload audit. Copyright (c) 2026 BaoNMT; GPL-3.0-or-later."""
import difflib
import gzip
import hashlib
import lzma
import pathlib
import sys
import tempfile

ROOT = pathlib.Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / 'src/boot'))
import patch_image as p
import prepare_engine as e
import prepare_launcher as launcher


def sha(data):
    return hashlib.sha256(data).hexdigest()


def unpack(data):
    if data.startswith(b'\xfd7zXZ\0'):
        return lzma.decompress(data)
    if data.startswith(b'\x1f\x8b'):
        return gzip.decompress(data)
    return data


def inventory(prefix, data, rows, depth=0):
    rows.append((prefix, len(data), sha(data)))
    if depth >= 8:
        raise ValueError('Archive nesting exceeds review limit')
    expanded = unpack(data)
    if expanded is not data:
        inventory(prefix + '!decompressed', expanded, rows, depth + 1)
    elif data.startswith(b'070701'):
        for name, header, content in e.entries(data):
            if name != 'TRAILER!!!':
                inventory(prefix + '!' + name, content, rows, depth + 1)


def fat_files(fat, cluster=None, prefix=''):
    for name, offset in fat.directory(cluster):
        if name.startswith(b'.') or fat.b[offset + 11] & 8:
            continue
        short = prefix + name.decode('ascii')
        if fat.b[offset + 11] & 16:
            yield from fat_files(fat, fat.first(offset), short + '/')
        else:
            size = int.from_bytes(fat.b[offset + 28:offset + 32], 'little')
            yield short, fat.read(offset) if size else b''


def cpio_map(data):
    return {n: b for n, _, b in e.entries(data)}


def hook_scripts(image):
    fat = p.Fat(image[p.START:p.END])
    sub = fat.first(fat.find(b'VENTOY     '))
    outer = cpio_map(fat.read(fat.find(b'VENTOY~1CPI', sub)))
    hook = cpio_map(lzma.decompress(outer['ventoy/hook.cpio.xz']))
    lib = next(data for name, data in hook.items() if name.lstrip('./') == 'hook/ventoy-hook-lib.sh')
    return {'ventoy-hook-lib.sh': lib,
            'ventoy_chain.sh': lzma.decompress(outer['ventoy/ventoy_chain.sh.xz'])}


def main():
    target = ROOT / 'vendor/audit'
    target.mkdir(parents=True, exist_ok=True)
    original = (ROOT / 'vendor/cache/grubfmx64.efi').read_bytes()
    assert sha(original) == e.UPSTREAM
    image = p.OUT.read_bytes()
    assert sha(image) == 'f456212eb28bcf9403124779b5f418b457656f187a720a6b349897fcb8826423'
    base = p.BASE.read_bytes()
    assert sha(base) == p.EXPECTED
    original_cpio = cpio_map(lzma.LZMADecompressor().decompress(original[e.OFFSET:]))
    with tempfile.TemporaryDirectory() as d:
        out = pathlib.Path(d) / 'launcher.efi'
        sys.argv = ['prepare_launcher.py', str(ROOT / 'vendor/cache/grubfmx64.efi'), str(out)]
        launcher.main()
        patched = out.read_bytes()
    assert sha(patched) == 'c28a2458c64bdd4aed6f7bcabdc1f7458cfa7ee88c74e96ae776ff711841d365'
    changed_cpio = cpio_map(lzma.LZMADecompressor().decompress(patched[e.OFFSET:]))
    before, after = hook_scripts(base), hook_scripts(image)
    before['grubfm-init.sh'] = original_cpio[e.BASE + 'init.sh']
    after['grubfm-init.sh'] = changed_cpio[e.BASE + 'init.sh']
    for name in before:
        delta = difflib.diff_bytes(difflib.unified_diff, before[name].splitlines(keepends=True),
                                    after[name].splitlines(keepends=True),
                                    ('upstream/' + name).encode(), ('BaoNMT/' + name).encode())
        (target / (name + '.patch')).write_bytes(b''.join(delta))
    rows = []
    entries = e.entries(lzma.LZMADecompressor().decompress(patched[e.OFFSET:]))
    for name, _, content in entries:
        if name != 'TRAILER!!!':
            inventory('GRUBFM!' + name, content, rows)
    fat = p.Fat(image[p.START:p.END])
    for name, content in fat_files(fat):
        inventory('VTOYEFI/' + name, content, rows)
    (target / 'payload-inventory.tsv').write_text('container_path\tbytes\tsha256\n' + '\n'.join(
        f'{name}\t{size}\t{digest}' for name, size, digest in rows) + '\n', encoding='utf-8')
    print(f'Inventory: {len(rows)} records and 3 script diffs; component mapping still pending.')


if __name__ == '__main__':
    main()
