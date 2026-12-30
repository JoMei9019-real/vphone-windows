"""Offline Windows maker checks with empty fixtures and no Apple files."""
import argparse
import ast
import contextlib
import glob
import json
import os
from pathlib import Path
import plistlib
import re
import shutil
import subprocess
import sys
import tempfile
import time
from types import SimpleNamespace
import unittest
from unittest.mock import Mock, patch

SOURCE = Path(__file__).resolve().parents[2] / 'maker/vphone_make.py'
KEYS = ['iPhone17,3', 'iPhone17,3-26-1x', 'iPhone17,3-26-2x']


def maker(folder):
    # Isolate the actual maker functions from the Windows DLL imports and boot pipeline.
    code = ast.parse(SOURCE.read_text(encoding='utf-8'))
    code.body = [n for n in code.body if getattr(n, 'name', '') in {
        'profile', 'Failed', 'firmware', 'prepare', 'bundle', 'read', 'write', 'main'
    } or (isinstance(n, ast.Assign) and getattr(n.targets[0], 'id', '') in {
        'CDN', 'CLOUDOS', 'IOS26', 'IOS', 'DRIVER'
    })]
    env = dict(globals(), M=SimpleNamespace(), H=str(folder), ROMS={}, PARTS={},
               SSHTAR={}, k32=Mock(), new_job=Mock(), free_port=lambda p: p,
               fetch=Mock(), resources=Mock(), alone=lambda _: contextlib.nullcontext(),
               cli=Mock(), py=Mock(), remove=Mock(), sparse=Mock(), PIPE=[],
               SHARED=(), sys=SimpleNamespace(stdout=Mock(), executable=sys.executable))
    exec(compile(code, str(SOURCE), 'exec'), env)
    return env


class Profiles(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.root = Path(tmp.name)
        self.env = maker(self.root)

    def test_select_download_and_prepare(self):
        e = self.env
        for key, scale, version in zip(KEYS, [2, 1, 2], ['27.0.1_24A446', '26.6.2_23G90', '26.6.2_23G90']):
            product, fw, actual = e['profile'](key, None)
            self.assertEqual((product, actual), ('iPhone17,3', scale))
            self.assertEqual(fw['name'], f'iPhone17,3_{version}_Restore.ipsw')
            self.assertTrue(fw['url'].endswith('/' + fw['name']))
            self.assertEqual(len(fw['sha']), 64)
            e['M'] = SimpleNamespace(vm=str(self.root/'phone'), firmware=fw,
                                     files=str(self.root), lib='cache', name='phone')
            e['fetch'].reset_mock()
            e['firmware']([])
            self.assertEqual(e['fetch'].call_args_list[1].args[0], fw)
            e['prepare']([])
            args = e['cli'].call_args.args
            self.assertEqual(Path(args[args.index('-i') + 1]).name, fw['name'])
        self.assertIs(e['IOS'][KEYS[1]], e['IOS'][KEYS[2]])
        self.assertEqual(e['IOS26']['size'], 11254382122)
        with self.assertRaises(e['Failed']):
            e['profile'](KEYS[1], 2)

    def run_maker(self, key, *args):
        with patch.object(sys, 'argv', ['maker', '--dest', str(self.root / 'phone'),
                                        '--device', key, '--qemu', 'qemu', '--share', 'share', *args]):
            return self.env['main']()

    def test_incomplete_cannot_mix_profiles(self):
        state = self.root / 'phone' / '.make' / 'state.json'
        state.parent.mkdir(parents=True)
        for previous in [KEYS[0], KEYS[2]]:
            original = json.dumps(dict(device=previous, done=['bundle'], changing=False))
            state.write_text(original)
            with self.assertRaisesRegex(self.env['Failed'], 'unfinished'):
                self.run_maker(KEYS[1])
            self.assertEqual(state.read_text(), original)
        state.write_text('{')
        with self.assertRaisesRegex(self.env['Failed'], 'Cannot read'):
            self.run_maker(KEYS[1])

    def test_never_replace_existing_phone(self):
        directory = self.root / 'phone'
        directory.mkdir()
        disk = directory / 'Disk.img'
        disk.write_bytes(b'old phone')
        with self.assertRaisesRegex(self.env['Failed'], 'disk already exists'):
            self.run_maker(KEYS[1])
        (directory / 'config.plist').touch()
        with self.assertRaisesRegex(self.env['Failed'], 'already holds a phone'):
            self.run_maker(KEYS[1])
        self.assertEqual(disk.read_bytes(), b'old phone')

    def test_cleanup_keeps_other_firmware(self):
        e = self.env
        e['ROMS'] = e['PARTS'] = e['SSHTAR'] = dict(name='fixture.zip')
        e['remove'] = lambda p: Path(p).unlink() if Path(p).is_file() else None
        cache = self.root/'vphone-make-files'
        cache.mkdir()
        older = cache / e['IOS26']['name']
        newer = cache / e['IOS'][KEYS[0]]['name']
        older.touch()
        newer.touch()
        self.assertEqual(self.run_maker(KEYS[1], '--remove-files'), 0)
        self.assertTrue(newer.exists())
        self.assertFalse(older.exists())

    @unittest.skipUnless(os.environ.get('VPHONE_BUNDLE_SCRIPT'), 'Set VPHONE_BUNDLE_SCRIPT to use the stock bundle maker')
    def test_stock_bundle_dry_run(self):
        e = self.env
        def invoke(script, *args):
            self.assertEqual(script, 'setup/lib/make-bundle.py')
            subprocess.run([sys.executable, os.environ['VPHONE_BUNDLE_SCRIPT'], *args],
                           env={**os.environ, **e['M'].env}, check=True, stdout=subprocess.PIPE)
        e['py'] = invoke
        for name in ['OpenAVB', 'OpenSEP']:
            sample = self.root/'resources'/name/(name+'.bin')
            sample.parent.mkdir(parents=True)
            sample.write_bytes(b'fixture')
        for key, size in zip(KEYS, ['860x1864', '430x932', '860x1864']):
            product, fw, scale = e['profile'](key, None)
            dest = self.root / key
            e['M'] = SimpleNamespace(vm=str(dest), env={}, device=product, files=str(self.root), scale=scale)
            e['bundle']([])
            self.assertEqual((dest / 'gfx-res').read_text().strip(), size)
            plist = plistlib.loads((dest/'config.plist').read_bytes())
            self.assertEqual(plist['guestProductType'], 'iPhone17,3')
            self.assertFalse((dest/'Disk.img').exists())


if __name__ == '__main__':
    unittest.main()
