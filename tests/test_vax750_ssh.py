"""Exercise the actual SSH launcher against a local MiSTer command FIFO."""
import hashlib
import os
from pathlib import Path
import subprocess
import tempfile
import unittest
import xml.etree.ElementTree as ET


class LauncherTest(unittest.TestCase):
    def test_mounted_and_legacy_slots(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            for sub in ('_Computer', 'games/VAX750/Cartridges', 'Scripts'):
                (root/sub).mkdir(parents=True)
            (root/'_Computer/VAX750_latest.rbf').write_bytes(b'test')
            image = root/'games/VAX750/Cartridges/CON05.TAP'
            image.write_bytes(bytes(262144))
            disk = root/'games/VAX750/Disks/db0.dsk'
            disk.parent.mkdir()
            disk.write_bytes(bytes(8192))
            fifo = root/'testfifo'
            os.mkfifo(fifo)
            launcher = root/'Scripts/VAX750-Remote.mgl'
            for slot, kind, index in [('S0', 's', '0'), ('F2', 'f', '2'), ('DB0', 's', '0')]:
                env = dict(os.environ, VAX_ROOT=directory, VAX_FIFO=str(fifo))
                env.pop('VAX_RBF', None)
                env['VAX_MEDIA_CACHE'] = 'off'
                env.pop('VAX_TU58_SLOT', None)
                if slot == 'F2':
                    env['VAX_TU58_SLOT'] = slot
                with open(fifo, 'rb+', buffering=0) as stream:
                    subprocess.run(['bash', 'scripts/vax750-ssh.sh', 'start', image.name] + ([disk.name] if slot == 'DB0' else []),
                                   env=env, check=True, timeout=8, capture_output=True)
                    os.set_blocking(stream.fileno(), False)
                    self.assertEqual(stream.read(), f'load_core {launcher}\n'.encode())
                tree = ET.parse(launcher)
                self.assertEqual(tree.findtext('rbf'), '_Computer/VAX750_latest')
                self.assertEqual(tree.find('file').attrib, {
                    'type': kind, 'index': index, 'delay': '2', 'path': str(image)})

                files = tree.findall('file')
                self.assertEqual(len(files), 2 if slot == 'DB0' else 1)
                if slot == 'DB0':
                    self.assertEqual(files[1].attrib, {
                        'type': 's', 'index': '1', 'delay': '1', 'path': str(disk)})

            command = ['bash', 'scripts/vax750-ssh.sh']
            def run(*args):
                return subprocess.run(command + list(args), env=env, timeout=8,
                                      capture_output=True, text=True)
            (disk.parent/'second.IMG').write_bytes(bytes(512))
            (disk.parent/'ignore.txt').touch()
            self.assertEqual(run('disks').stdout.splitlines(), ['db0.dsk', 'second.IMG'])
            launcher.unlink()
            with open(fifo, 'rb+', buffering=0) as stream:
                os.set_blocking(stream.fileno(), False)
                for name in ('../db0.dsk', 'missing.dsk', 'ignore.txt'):
                    self.assertNotEqual(run('disk', name).returncode, 0)
                    self.assertIsNone(stream.read())
                    self.assertFalse(launcher.exists())
                self.assertEqual(run('disk', disk.name).returncode, 0)
                self.assertEqual(stream.read(), f'load_core {launcher}\n'.encode())
                self.assertEqual([f.get('path') for f in ET.parse(launcher).findall('file')],
                                 [str(image), str(disk)])

                env['VAX_MEDIA_CACHE'] = 'on'
                self.assertEqual(run('disk', disk.name).returncode, 0)
                self.assertEqual(stream.read(), f'load_core {launcher}\n'.encode())
                for original, item in zip((image, disk), ET.parse(launcher).findall('file')):
                    content = original.read_bytes()
                    cached = root/'.vax750-cache'/hashlib.sha256(content).hexdigest()/original.name
                    self.assertEqual(item.get('path'), str(cached))
                    self.assertEqual(cached.read_bytes(), content)
                cached.write_bytes(b'corrupt')
                self.assertNotEqual(run('disk', disk.name).returncode, 0)
                self.assertIsNone(stream.read())
                self.assertEqual(disk.stat().st_size, 8192)

                env['VAX_MEDIA_CACHE'] = 'off'
                for args in [('start',), ('disk', disk.name), ('start', image.name)]:
                    result = run(*args, '--device', 'c', '--action', 'restart-halt',
                                 '--key', 'remote-secure')
                    self.assertEqual(result.returncode, 0, result.stderr)
                    self.assertEqual(stream.read(), f'load_core {launcher}\n'.encode())
                    tree = ET.parse(launcher)
                    self.assertEqual({o.get('name'): o.get('value') for o in tree.findall('option')},
                                     {'Boot device': 'C', 'Power-on action': 'Restart-Halt',
                                      'Key switch': 'Remote-Secure', 'RAM': '2 MB',
                                      **({'Drive 0': 'Protect'} if args[0]=='disk' else {})})
                    self.assertEqual(len(tree.findall('file')), {'disk': 2}.get(args[0], len(args)-1))
                for value, expected in [('4', '4 MB'), ('8', '8 MB'), ('128K', '128 KB'), ('saved', None)]:
                    result = run('disk', disk.name, '--ram', value)
                    self.assertEqual(result.returncode, 0, result.stderr)
                    self.assertEqual(stream.read(), f'load_core {launcher}\n'.encode())
                    options = ET.parse(launcher).findall('option')
                    self.assertEqual([o.get('value') for o in options if o.get('name') == 'RAM'],
                                     [expected] if expected else [])
                for flag in ('--device', '--action', '--key', '--ram', '--unknown'):
                    self.assertNotEqual(run('start', flag, 'invalid').returncode, 0)
                    self.assertIsNone(stream.read())

                self.assertNotEqual(run('create', 'RP06', '../bad.dsk').returncode, 0)
                self.assertNotEqual(run('create', 'unknown', 'bad.dsk').returncode, 0)
                target_dir = root/'VAX750/Disks'
                target_dir.mkdir(parents=True)
                pack = target_dir/'system.dsk'
                pack.write_bytes(b'keep')
                self.assertNotEqual(run('create', 'RM80', pack.name).returncode, 0)
                self.assertEqual(pack.read_bytes(), b'keep')
                self.assertNotEqual(run('disk', disk.name, '--target', pack.name).returncode, 0)
                self.assertIsNone(stream.read())
                with pack.open('r+b') as output:
                    output.truncate(242606*512)
                self.assertEqual(run('targets').stdout.strip(), pack.name)
                self.assertEqual(run('disk', disk.name, '--target', pack.name).returncode, 0)
                self.assertEqual(stream.read(), f'load_core {launcher}\n'.encode())
                self.assertEqual([(f.get('index'), f.get('path')) for f in ET.parse(launcher).findall('file')],
                                 [('0', str(image)), ('1', str(disk)), ('2', str(pack))])
                self.assertEqual(run('start', '--target', pack.name, '--ram', 'saved').returncode, 0)
                self.assertEqual(stream.read(), f'load_core {launcher}\n'.encode())
                self.assertEqual(ET.parse(launcher).find('file').get('index'), '2')

                for args in [('disk', disk.name, '--db0', 'permit'),
                             ('disk', pack.name, '--db0', 'permit', '--target', pack.name),
                             ('disk', disk.name, '--db1', 'permit'),
                             ('disk', disk.name, '--db0', 'yes')]:
                    self.assertNotEqual(run(*args).returncode, 0)
                    self.assertIsNone(stream.read())
                self.assertEqual(run('disk', disk.name, '--target', pack.name, '--db1', 'permit').returncode, 0)
                self.assertEqual(stream.read(), f'load_core {launcher}\n'.encode())
                options = {o.get('name'): o.get('value') for o in ET.parse(launcher).findall('option')}
                self.assertEqual((options['Drive 0'], options['Drive 1']), ('Protect', 'Permit'))
                self.assertEqual(run('disk', pack.name, '--db0', 'permit').returncode, 0)
                self.assertEqual(stream.read(), f'load_core {launcher}\n'.encode())
                self.assertEqual(ET.parse(launcher).findall('file')[1].get('path'), str(pack))

                shared = disk.parent/'shared.dsk'
                pack.rename(shared)
                self.assertEqual(run('disk', disk.name, '--target', shared.name, '--db1', 'permit').returncode, 0)
                self.assertEqual(stream.read(), f'load_core {launcher}\n'.encode())
                self.assertEqual(ET.parse(launcher).findall('file')[2].get('path'), str(shared))
                self.assertEqual(run('disk', shared.name, '--db0', 'permit').returncode, 0)
                self.assertEqual(stream.read(), f'load_core {launcher}\n'.encode())
                self.assertEqual(ET.parse(launcher).findall('file')[1].get('path'), str(shared))
                self.assertNotEqual(run('disk', shared.name, '--target', shared.name).returncode, 0)
                (target_dir/shared.name).touch()
                self.assertNotEqual(run('disk', shared.name, '--db0', 'permit').returncode, 0)
                self.assertIsNone(stream.read())
                self.assertEqual(shared.stat().st_size, 242606*512)

                # Simulate Main holding S0 open. No UART or real FIFO is used.
                for tool in ('fuser', 'flock'):
                    executable = root/tool
                    executable.write_text('#!/bin/sh\nexit 0\n')
                    executable.chmod(0o755)
                env['PATH'] = directory + os.pathsep + env['PATH']
                self.assertNotEqual(run('mount', image.name).returncode, 0)
                self.assertIsNone(stream.read())
                self.assertEqual(run('start', '--live', image.name).returncode, 0)
                self.assertEqual(stream.read(), f'load_core {launcher}\n'.encode())
                slot = Path(ET.parse(launcher).find('file').get('path'))
                self.assertEqual(slot.stat().st_size, 1026*512)
                self.assertEqual(slot.read_bytes()[524288:524292], b'750A')
                other = image.with_name('DIAG.TAP')
                other.write_bytes(b'X' * 262144)
                self.assertEqual(run('mount', other.name).returncode, 0)
                self.assertEqual(slot.read_bytes()[:262144], image.read_bytes())
                self.assertEqual(slot.read_bytes()[262144:524288], other.read_bytes())
                self.assertEqual(slot.read_bytes()[524288:524292], b'750B')
                self.assertEqual(run('eject').returncode, 0)
                self.assertEqual(slot.read_bytes()[524288:524292], b'750-')
                self.assertIsNone(stream.read())
