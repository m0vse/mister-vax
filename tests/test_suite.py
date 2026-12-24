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
            for kind,top in [('srm','srm_reference_tb'),('srk','srk_reference_tb'),
                             ('spa','spa_wbus_tb'),('ram','scratchpad_ram_tb')]:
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

    def test_mic_protocol_phases_and_isolated_correction_removal(self):
        from run_mic_protocol_regression import run
        with tempfile.TemporaryDirectory() as temporary:
            report = run(Path(temporary))
            self.assertEqual({r['bench'] for r in report['tests']}, {
                'mic_status_protocol_tb','add_ma_phase_tb','utr_address_phase_tb','utr_vector_tb',
                'adk_cycle_reset_tb','mdr_cmi_snapshot_tb','cmk_memory_command_tb','mic_completion_latch_tb','mic_utrap_clock_tb','utr_enable_tb','utr_tb_miss_tb','msq_service_vector_tb'})
            self.assertTrue(all(r['corrected_passed'] and r['removal_detected'] for r in report['tests']))

    def test_mic_reference_repairs_and_removal(self):
        from prepare import normalize_literals,hoist_declarations
        rtl,_=prepare('ka750')
        with tempfile.TemporaryDirectory() as temporary:
            folder=Path(temporary)
            for kind,top in [('tlb','tlb_reference_tb'),('mdr','mdr_pa_reference_tb'),('mdr','mdr_data_reference_tb'),('prk','prk_prefetch_reference_tb'),
                             ('adk','adk_status_latch_tb'),
                             ('cak','cak_allocate_reference_tb'),('cak','cak_status_register_tb'),
                             ('utr','utr_status_register_tb'),('cmk','cmk_status_reference_tb'),
                             ('mic','mic_decode_reference_tb')]:
                relative='src/mic/'+(kind+'/'+kind+'.v' if kind in ('mdr','prk','adk','cak','utr','cmk') else kind+'.v')
                for repaired in (True,False):
                    source=rtl/relative
                    text=source.read_text() if repaired else hoist_declarations(normalize_literals((ROOT/'comet-rtl'/relative).read_text()))
                    if kind=='cak' and not repaired:
                        text=text.replace('    assign inval_check_l = ~inval_check_h;','')
                        text=text.replace('`include \"cycseq.vh\"','`include \"cycseq.vh\"\n    assign inval_check_l = ~inval_check_h;')
                    copy=folder/(kind+str(repaired)+'.v');copy.write_text(text)
                    sources=[p for p in (rtl/'src/mic').rglob('*.v') if p!=source]
                    sources+=list((rtl/'src/logic_ic').glob('*.v'))
                    exe=folder/'test.vvp'
                    bench='mic_status_register_tb' if top in ('cak_status_register_tb','utr_status_register_tb') else top
                    subprocess.run(['iverilog','-g2012','-I',str(rtl/'inc'),'-s',top,'-o',str(exe),
                                    str(ROOT/f'tests/ka750/{bench}.v'),str(copy)]+list(map(str,sources)),
                                   capture_output=True,text=True,check=True,timeout=30)
                    result=subprocess.run(['vvp',str(exe)],capture_output=True,text=True,timeout=30)
                    if repaired:self.assertEqual(result.returncode,0,result.stdout+result.stderr)
                    else:self.assertNotEqual(result.returncode,0,'Upstream unexpectedly passed '+kind)

    def test_arithmetic_control_reference_and_upstream_removal(self):
        rtl,_=prepare('ka750')
        from prepare import normalize_literals
        with tempfile.TemporaryDirectory() as temporary:
            folder=Path(temporary)
            for kind,top in [('alp','alp_arithmetic_reference_tb'),('cla','cla_reference_tb'),
                             ('alk','alk_reference_tb'),('phb','phb_wctrl_reference_tb'),
                             ('add','add_incrementer_reference_tb')]:
                for repaired in (True,False):
                    path=folder/(kind+str(repaired));path.mkdir()
                    originals=rtl if repaired else ROOT/'comet-rtl'
                    sources=[]
                    for source in (originals/f'src/{"mic" if kind=="add" else "dpm"}/{kind}').glob('*.v'):
                        text=normalize_literals(source.read_text())
                        if not repaired and source.name=='alkctldec.v':
                            # Port-only compatibility for the independent decode
                            # test; preserve every original logic equation.
                            text=text.replace('input [9:0] alpctl_h,',
                                              'input [9:0] alpctl_h, input long_lit_l,')
                        copy=path/source.name;copy.write_text(text);sources.append(copy)
                    if kind=='add':
                        sources += [rtl/'src/mic/memaddr.v',rtl/'src/logic_ic/sn74s182.v']
                    executable=path/'test.vvp'
                    command=['iverilog','-g2012','-I',str(rtl/'inc'),'-s',top,'-o',str(executable),
                             str(ROOT/f'tests/ka750/{top}.v')]+list(map(str,sources))
                    subprocess.run(command,capture_output=True,text=True,check=True,timeout=30)
                    result=subprocess.run(['vvp',str(executable)],capture_output=True,text=True,timeout=30)
                    if repaired:self.assertEqual(result.returncode,0,result.stdout+result.stderr)
                    else:self.assertNotEqual(result.returncode,0,'Upstream unexpectedly passed '+kind)

    def test_ccs_verified_fragment_and_missing_rom_are_distinct(self):
        import json
        from prepare import normalize_literals,hoist_declarations
        rtl,_=prepare('ka750')
        fragment=json.loads((ROOT/'firmware/microverify-bus-fragment.json').read_text())
        words={int(a,16):int(w,16)&((1<<80)-1) for a,w in fragment['words81'].items()}
        with tempfile.TemporaryDirectory() as temporary:
            folder=Path(temporary);(folder/'rom').mkdir()
            (folder/'rom/ucode.hex').write_text(''.join(f'@{a:04x}\n{w:020x}\n' for a,w in words.items()))
            (folder/'vectors.hex').write_text(''.join(f'{(a<<80)|w:024x}\n' for a,w in words.items()))
            for repaired in (True,False):
                source=rtl/'src/ccs/ccs.v' if repaired else ROOT/'comet-rtl/src/ccs/ccs.v'
                copy=folder/'ccs.v';copy.write_text(hoist_declarations(normalize_literals(source.read_text())))
                executable=folder/'test.vvp'
                subprocess.run(['iverilog','-g2012','-I',str(rtl/'inc'),'-s','ccs_reference_tb',
                                '-o',str(executable),str(ROOT/'tests/ka750/ccs_reference_tb.v'),str(copy)],
                               capture_output=True,text=True,check=True,timeout=30)
                result=subprocess.run(['vvp',str(executable)],cwd=folder,capture_output=True,text=True,timeout=20)
                if repaired:self.assertEqual(result.returncode,0,result.stdout+result.stderr)
                else:self.assertNotEqual(result.returncode,0,'Upstream CCS select unexpectedly passed')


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
                              54:(54,6,30),93:(63,7,36),98:(63,7,36),
                              0x1d:(892,88,880),0x30:(51,4,26),0x63:(63,7,36),
                              0xb7:(34,4,20),0xb8:(34,4,20)}.items():
            with self.subTest(number=number), RtlRdm(self.executable,self.path/'catalog.log',cwd=self.rtl) as hardware:
                result=CatalogDiagnostic(original_test(number)[1],hardware,self.mapping).run()
                self.assertEqual((result['instructions'],len(result['comparisons']),
                                  len(result['microinstruction_trace'])),counts)
                self.assertTrue(all(c['passed'] for c in result['comparisons']))
                self.assertTrue(all(b['microinstructions']<=256 for b in result['bursts']))

    def test_original_prefetch_integration_and_storage_fault(self):
        from run_wbus_diagnostic import original_file, original_test
        from tools.microcode.prefetch import PrefetchDiagnostic
        from tools.microcode.rdm import RtlRdm
        from tools.microcode.execute import DiagnosticFailure
        monitor = original_file('ECKAA.EXE')
        for fault in (False, True):
            with self.subTest(fault=fault), RtlRdm(self.executable,self.path/'prefetch.log',cwd=self.rtl) as hardware:
                if fault: hardware.command(34,3)
                diagnostic = PrefetchDiagnostic(original_test(0x6b)[1],hardware,self.mapping,monitor)
                if fault:
                    with self.assertRaises(DiagnosticFailure): diagnostic.run()
                    self.assertIsNotNone(diagnostic.pending_failure)
                else:
                    result = diagnostic.run()
                    self.assertEqual((result['instructions'],len(result['comparisons']),len(result['microinstruction_trace'])),
                                     (4034,124,5688))
                    self.assertEqual(result['mic_observations']['after_tb_initialization']['invalid_tb_tags'],512)
                    self.assertEqual(result['mic_observations']['before_prefetch']['invalid_cache_tags'],1024)
                    self.assertEqual(result['mic_observations']['final']['cmi_cycles'],0)

    def test_original_prefetch_addresses_on_actual_add_incrementer(self):
        from run_wbus_diagnostic import original_test
        overlay=original_test(0x6b)[1]
        instruction=overlay.instruction(148)
        self.assertEqual(instruction['name'],'LOAD_REG')
        self.assertEqual(instruction['arguments'],'2cf8f2000004')
        start=overlay.stream_offset+0xf2
        addresses=[int.from_bytes(overlay.data[start+i*4:start+(i+1)*4],'little') for i in range(31)]
        self.assertEqual(addresses[:3],[0xfffffff8,0xfffffff4,0xffffffec])
        vectors=self.path/'prefetch-addresses.hex'
        vectors.write_text(''.join(f'{a:08x}\n' for a in addresses))
        executable=self.path/'incrementer.vvp'
        command=['iverilog','-g2012','-I',str(self.rtl/'inc'),'-s','add_incrementer_reference_tb',
                 '-o',str(executable),str(ROOT/'tests/ka750/add_incrementer_reference_tb.v'),
                 str(self.rtl/'src/mic/add/add.v'),str(self.rtl/'src/mic/memaddr.v'),
                 str(self.rtl/'src/logic_ic/sn74s182.v')]
        subprocess.run(command,capture_output=True,text=True,check=True,timeout=30)
        result=subprocess.run(['vvp',str(executable),'+addresses='+str(vectors)],capture_output=True,text=True,timeout=20)
        self.assertEqual(result.returncode,0,result.stdout+result.stderr)
        self.assertIn('451 cases',result.stdout)

    def test_cs_address_mask_preserves_known_bits_without_hiding_unknown_inputs(self):
        from tools.microcode.rdm import RtlRdm
        with RtlRdm(self.executable,self.path/'address.log',cwd=self.rtl) as hardware:
            hardware.initialize_clock_fixture()
            hardware.write(0xf804,0xab);hardware.write(0xf805,0x2d);hardware.write(0xf802,0xe8)
            self.assertEqual(hardware.read_masked(0xf824,0xff),0xab)
            self.assertEqual(hardware.read_masked(0xf825,0x3f),0x2d)
            with self.assertRaisesRegex(RuntimeError,'Unknown selected register bits'):
                hardware.read_masked(0xf825,0xc0)
