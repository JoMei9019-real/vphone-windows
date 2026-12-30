"""Verify the assembled Windows installer against the input package and edited sources."""
import hashlib
import os
from pathlib import Path
import struct
import subprocess
import sys
import tempfile

root = Path(__file__).resolve().parents[1]
base_sha = '4a728d53899d1038374fd5fb12263e884e3a2057c2357fe9bad00cdcf5db45b0'

def checksum(path):
    h = hashlib.sha256()
    with path.open('rb') as f:
        for chunk in iter(lambda: f.read(1024 * 1024), b''):
            h.update(chunk)
    return h.hexdigest()

def extract(exe, folder):
    subprocess.run([os.environ.get('SEVENZIP', '7z'), 'x', '-y', '-o'+str(folder), str(exe)],
                   check=True, stdout=subprocess.DEVNULL)
    return {f.relative_to(folder).as_posix(): checksum(f)
            for f in folder.rglob('*') if f.is_file() and '$PLUGINSDIR' not in f.parts}

def machine(path):
    with path.open('rb') as f:
        if f.read(2) != b'MZ':
            raise SystemExit('Missing DOS header')
        f.seek(60)
        f.seek(struct.unpack('<I', f.read(4))[0])
        if f.read(4) != b'PE\x00\x00':
            raise SystemExit('Missing PE signature')
        return struct.unpack('<H', f.read(2))[0]

def verify(base, out, update=None):
    if checksum(base) != base_sha:
        raise SystemExit('Unexpected upstream package')
    if machine(out) not in (0x14c, 0x8664):
        raise SystemExit('Unexpected setup architecture')
    with tempfile.TemporaryDirectory() as working:
        a, b = [Path(working)/s for s in ('base','cellular')]
        expected = extract(base, a)
        for name in ['vphone','vphone-ctl','vphone-devices','vphone-make','vphone-cellular']:
            path = name+'.ps1'
            expected[path] = checksum(root/'app'/path)
        for path in ('CELLULAR.txt','maker/vphone_make.py'):
            expected[path] = checksum(root/path)
        actual = extract(out, b)
        different = sorted(p for p in set(expected) | set(actual) if expected.get(p) != actual.get(p))
        if different:
            raise SystemExit('Files missing, added or changed: '+str(different))
        if machine(b/'bin/qemu-system-aarch64.exe') != 0x8664:
            raise SystemExit('The emulator is not x86-64')
        print('Verified', len(actual), 'payload files, including the x64 emulator and the edited scripts')
        print(checksum(out), out.name)
        if update:
            if machine(update) not in (0x14c, 0x8664):
                raise SystemExit('Unexpected updater architecture')
            patch = extract(update, Path(working)/'update')
            wanted = {name: expected[name] for name in ('vphone.ps1', 'vphone-devices.ps1',
                      'vphone-ctl.ps1', 'vphone-make.ps1', 'vphone-cellular.ps1',
                      'maker/vphone_make.py', 'CELLULAR.txt')}
            if patch != wanted:
                raise SystemExit('Updater files do not match the installer')
            print('Verified all seven updater files')
            print(checksum(update), update.name)

if __name__ == '__main__':
    verify(*map(Path,sys.argv[1:]))
