"""Exercise CALLOC and the ROM without DEC sources or a VMS guest."""
from pathlib import Path
import random
import shutil
import struct
import subprocess
import tempfile
import unittest

from cpus.cvax import calloc
from tools import ka42_gpx_status, ka42_nvram


class GPXStatus(unittest.TestCase):
    def test_rotating_pages(self):
        ram = bytearray(8192)
        struct.pack_into('<Q', ram, 24, ka42_gpx_status.SIGNATURE)
        with self.assertRaises(ValueError):
            ka42_gpx_status.snapshot(ram)
        for i in range(-6, 2):
            struct.pack_into('<Q', ram, ka42_gpx_status.PAGES + 8 * (i % 8),
                             ((i & 65535) << 48) | 42)
        struct.pack_into('<H', ram, 32, 1)
        seq, data = ka42_gpx_status.snapshot(ram)
        self.assertEqual((seq, data[0]), (1, 42))
        struct.pack_into('<H', ram, 32, 9)
        with self.assertRaises(ValueError):
            ka42_gpx_status.snapshot(ram)


class WatchImage(unittest.TestCase):
    def test_defaults(self):
        image = ka42_nvram.image()
        self.assertEqual(len(ka42_nvram.check(image)), 242)
        self.assertEqual(image[48:53], b'\x04DKA0')
        self.assertEqual((image[14] >> 4) & 3, 2)
        self.assertEqual(ka42_nvram.check(ka42_nvram.image(empty=True)), bytes(242))

    def test_invalid_image(self):
        data = bytearray(ka42_nvram.image())
        for invalid in (data[:-1], bytes(512)):
            with self.assertRaises(ValueError):
                ka42_nvram.check(invalid)
        data[255] ^= 1
        with self.assertRaises(ValueError):
            ka42_nvram.check(data)


class Placement(unittest.TestCase):
    def test_sparse_dispatch(self):
        listing = b"""   ;1 ;=AT 082
   ;2 ;= ALIGNLIST 0*10 (A, ,
   ;3 ;= C,D)
   ;4 A:
U 000, 0000,0000,0000\t;5 jump
   ;6 C:
U 001, 0000,0000,0000\t;7 jump
   ;8 D:
U 002, 0000,0000,0000\t;9 jump
"""
        rules = calloc.parse(listing, 3)
        self.assertEqual(calloc.allocate([0]*3, *rules), [0x82, 0x8a, 0x8b])

    def test_fixups(self):
        words = [(7 << 45) | (0xaff0099 << 17) | 0x8002, 0x18003, 0x12000, 0x14000, 1]
        addresses = [0x101, 0x102, 0x7fe, 0x17b, 0x80]
        store = calloc.encode(words, addresses)
        self.assertEqual(store, {0x101: (0xaff0099 << 13) | 0xffe, 0x102: 0x187b,
                                 0x7fe: 0x1200, 0x17b: 0x1400, 0x80: 0x102})
        calloc.check(words, addresses, store, {}, [], [])
        store[0x102] ^= 1
        with self.assertRaisesRegex(ValueError, 'target'):
            calloc.check(words, addresses, store, {}, [], [])

    def test_impossible_placements(self):
        for words, pins in [
            ([0x8000, 0], [(0, 127)]),  # CALL incrementer cannot carry
            ([0x15001, 0], [(0, 127), (1, 128)]),  # conditional decode
            ([0], [(0, 0x620)]),
            ([0, 0], [(0, 1), (1, 1)]),
        ]:
            with self.subTest(pins=pins), self.assertRaises(ValueError):
                calloc.allocate(words, {}, [], pins)

    @unittest.skipUnless(shutil.which('iverilog') and shutil.which('vvp'), 'needs Icarus')
    def test_synthetic_rom(self):
        root = Path(__file__).resolve().parents[1]
        rng = random.Random(42)
        selected = rng.sample(calloc.SLOTS, 1590)
        store = {a: rng.getrandbits(41) for a in selected}
        dense = [store.get(a, 0) for a in calloc.SLOTS]
        with tempfile.TemporaryDirectory() as tmp:
            out = Path(tmp) / 'build/cvax'
            out.mkdir(parents=True)
            (out / 'cvax2.hex').write_text(''.join(f'{w:011X}\n' for w in dense))
            (out / 'cvax2.u41').write_text('! test\n' + ''.join(
                f'[{a:03X}]:{store[a]:011X}\n' for a in selected))
            (out / 'cvax2.rows').write_text('\n'.join(calloc.bit_lines(dense)) + '\n')
            rtl = root / 'cpus/cvax/cvax_store.v'
            subprocess.run(['iverilog', '-g2012', '-o', 'tb', rtl, root / 'tests/cvax_store_tb.v'],
                           cwd=tmp, check=True)
            subprocess.run(['vvp', 'tb'], cwd=tmp, check=True)
            if shutil.which('yosys'):
                shutil.copyfile(rtl, Path(tmp) / rtl.name)
                subprocess.run(['yosys', '-q', '-p', 'read_verilog cvax_store.v; hierarchy -check '
                                '-top cvax_store; proc; opt; memory -nomap; check -assert; '
                                'select -assert-count 1 t:$mem_v2'], cwd=tmp, check=True)
