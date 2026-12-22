"""Original catalog execution and regressions for source-verified chip repairs."""
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import unittest
ROOT=Path(__file__).resolve().parents[1]
sys.path.insert(0,str(ROOT));sys.path.insert(0,str(ROOT/'scripts'))
from prepare import prepare


@unittest.skipUnless(shutil.which('iverilog') and shutil.which('vvp'),'Icarus required')
class ReferenceRepairTest(unittest.TestCase):
    def test_chip_reference_functions_and_repair_removal(self):
        rtl,_=prepare('ka750')
        with tempfile.TemporaryDirectory() as temporary:
            folder=Path(temporary)
            for kind,top in [('srm','srm_reference_tb'),('spa','spa_wbus_tb'),('ram','scratchpad_ram_tb')]:
                for repaired in (True,False):
                    relative=f'src/dpm/{kind}/{kind}.v' if kind!='ram' else 'src/logic_ic/ram_16x4.v'
                    source=rtl/relative
                    text=source.read_text() if repaired else (ROOT/'comet-rtl'/relative).read_text()
                    from prepare import normalize_literals
                    copy=folder/f'{kind}.v';copy.write_text(normalize_literals(text))
                    sources=[p for p in (rtl/f'src/dpm/{kind}').glob('*.v') if p!=source] if kind!='ram' else []
                    executable=folder/'test.vvp'
                    command=['iverilog','-g2012','-I',str(rtl/'inc'),'-s',top,'-o',str(executable),
                             str(ROOT/f'tests/ka750/{top}.v'),str(copy)]+list(map(str,sources))
                    subprocess.run(command,capture_output=True,text=True,check=True,timeout=30)
                    result=subprocess.run(['vvp',str(executable)],capture_output=True,text=True,timeout=20)
                    if repaired:self.assertEqual(result.returncode,0,result.stdout+result.stderr)
                    else:self.assertNotEqual(result.returncode,0)


@unittest.skipUnless(shutil.which('iverilog') and shutil.which('vvp') and
                     (ROOT/'downloads/tu58/BE-S029O-DE.TAP').exists(), 'Icarus and tape required')
class CatalogExecutionTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        from run_clock_diagnostic import compile_clock_bridge
        from run_wbus_diagnostic import original_file
        from tools.microcode.dcs import monitor_bit_map
        cls.temporary=tempfile.TemporaryDirectory()
        cls.path=Path(cls.temporary.name)
        cls.executable,cls.rtl=compile_clock_bridge(cls.path)
        cls.mapping,_=monitor_bit_map(original_file('ECKAA.EXE'))

    @classmethod
    def tearDownClass(cls):cls.temporary.cleanup()

    def test_original_catalog_cases_and_long_trace_draining(self):
        from run_wbus_diagnostic import original_test
        from tools.microcode.rdm import RtlRdm
        from tools.microcode.suite import CatalogDiagnostic
        for number,counts in {14:(54,6,36),19:(622,60,540),30:(30,3,15),
                              54:(54,6,30),93:(63,7,36),98:(63,7,36)}.items():
            with self.subTest(number=number), RtlRdm(self.executable,self.path/'catalog.log',cwd=self.rtl) as hardware:
                result=CatalogDiagnostic(original_test(number)[1],hardware,self.mapping).run()
                self.assertEqual((result['instructions'],len(result['comparisons']),
                                  len(result['microinstruction_trace'])),counts)
                self.assertTrue(all(c['passed'] for c in result['comparisons']))
                self.assertTrue(all(b['microinstructions']<=256 for b in result['bursts']))

    def test_cs_address_mask_preserves_known_bits_without_hiding_unknown_inputs(self):
        from tools.microcode.rdm import RtlRdm
        with RtlRdm(self.executable,self.path/'address.log',cwd=self.rtl) as hardware:
            hardware.initialize_clock_fixture()
            hardware.write(0xf804,0xab);hardware.write(0xf805,0x2d);hardware.write(0xf802,0xe8)
            self.assertEqual(hardware.read_masked(0xf824,0xff),0xab)
            self.assertEqual(hardware.read_masked(0xf825,0x3f),0x2d)
            with self.assertRaisesRegex(RuntimeError,'Unknown selected register bits'):
                hardware.read_masked(0xf825,0xc0)
