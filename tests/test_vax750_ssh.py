"""Exercise the actual SSH launcher against a local MiSTer command FIFO."""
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
                env.pop('VAX_TU58_SLOT', None)
                if slot == 'F2':
                    env['VAX_TU58_SLOT'] = slot
                with open(fifo, 'rb+', buffering=0) as stream:
                    subprocess.run(['bash', 'scripts/vax750-ssh.sh', 'mount', image.name] + ([disk.name] if slot == 'DB0' else []),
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
