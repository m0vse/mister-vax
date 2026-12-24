"""Package integrity and rejection of mismatched/failed build evidence."""
from pathlib import Path
import hashlib
import json
import tempfile
import unittest
import zipfile
from scripts.package_mister import package,PATTERNS,SELECTORS,REGISTER_COMMANDS,MEMORY_COMMANDS


class PackageTest(unittest.TestCase):
    def setUp(self):
        self.temp=tempfile.TemporaryDirectory();self.addCleanup(self.temp.cleanup)
        self.root=Path(self.temp.name);self.fit=self.root/'fit';self.sim=self.root/'sim'
        self.fit.mkdir();self.sim.mkdir()
        self.revision='1'*40
        inputs={'source_revision':self.revision,'generated_source_sha256':{'emu.sv':'abc'}}
        for folder in (self.fit,self.sim):self.write(folder/'inputs.json',inputs)
        self.write(self.fit/'result.json',{'fit_successful':True,'rbf_generated':True,
            'analyzed_timing_requirements_met':True,'unconstrained_clocks':0,'combinational_loop_sizes':[]})
        (self.fit/'vax750.sta.rpt').write_text('TimeQuest report without warnings')
        (self.fit/'vax750.rbf').write_bytes(b'unchanged FPGA configuration\0\xff')
        (self.fit/'front-panel.png').write_bytes(b'preview')
        for pattern in PATTERNS:
            (self.fit/f'literal-{pattern:08x}.RDM').write_bytes(b'\0'*180+bytes.fromhex('30f800'))
        self.write(self.sim/'memory-regression/execution.json',{'status':'passed',
            'comparisons':[{'passed':True} for _ in range(124)],
            'project_source_revision':self.revision,'project_source_sha256':inputs['generated_source_sha256']})
        self.write(self.sim/'state-diagnostics/execution.json',{'status':'no-regressions',
            'source_revision':self.revision,'candidate_passes':40,'existing_failures':[0x24],
            'tests':[{'candidate':{'status':'passed' if i<40 else 'execution-failed'},'regression':False} for i in range(41)]})
        self.run=self.root/'run.json'
        self.write(self.run,{'id':123,'status':'completed','conclusion':'success','head_sha':self.revision,
            'head_branch':'main','repository':{'full_name':'m0vse/mister-vax'},
            'html_url':'https://github.com/m0vse/mister-vax/actions/runs/123',
            'path':'.github/workflows/mister-fit.yml','created_at':'2026-12-22T12:00:00Z'})

    def write(self,path,value):
        path.parent.mkdir(parents=True,exist_ok=True);path.write_text(json.dumps(value))

    def build(self):return package(self.fit,self.sim,self.run,self.root/'out')

    def test_archive_is_reproducible_and_copies_image_exactly(self):
        path=self.build();first=path.read_bytes();self.assertEqual(first,self.build().read_bytes())
        with zipfile.ZipFile(path) as z:
            prefix='mister-vax-test-'+self.revision[:7]+'/'
            manifest=json.loads(z.read(prefix+'manifest.json'))
            self.assertEqual(z.read(prefix+manifest['rbf']),(self.fit/'vax750.rbf').read_bytes())
            for line in z.read(prefix+'CHECKSUMS.sha256').decode().splitlines():
                sha,name=line.split('  ',1)
                self.assertEqual(hashlib.sha256(z.read(prefix+name)).hexdigest(),sha)
            for name,address in SELECTORS.items():
                self.assertEqual(z.read(prefix+f'games/VAX750/Diagnostics/Inspect/{name}.RDM'),
                    address.to_bytes(2,'little')+b'\0')
            self.assertEqual(len(manifest['programs']),6)
            self.assertFalse(manifest['hardware_tested'])

    def test_native_span_evidence_matches_fitted_rtl(self):
        inputs=json.loads((self.fit/'inputs.json').read_text())
        inputs['native_dpm_spans']=[{'start':'002','end':'003'}]
        for folder in (self.fit,self.sim):self.write(folder/'inputs.json',inputs)
        native=self.fit/'native-dpm/002-003/execution.json'
        report={'status':'passed','passed':True,'source_revision':self.revision,
                'generated_source_sha256':inputs['generated_source_sha256'],
                'firmware_verified':True,'printed_tests':['002','003']}
        self.write(native,report)
        native.with_name('terminal.txt').write_text('02,03,\nMIC>')
        archive=self.build()
        with zipfile.ZipFile(archive) as z:
            self.assertTrue(any(name.endswith('native-dpm-002-003.json') for name in z.namelist()))
        report['printed_tests']=['002']
        self.write(native,report)
        with self.assertRaisesRegex(ValueError,'native DPM span evidence'):
            self.build()
        report['printed_tests']=['002','003']
        self.write(native,report)
        inputs['native_mic_spans']=[{'start':'008','end':'009'}]
        for folder in (self.fit,self.sim):self.write(folder/'inputs.json',inputs)
        mic=self.fit/'native-mic-board/008-009/execution.json'
        mic_report={**report,'printed_tests':['008','009'],'cartridge':'BE-S030M-DE.TAP'}
        self.write(mic,mic_report)
        mic.with_name('terminal.txt').write_text('08,09,\nMIC>')
        with zipfile.ZipFile(self.build()) as z:
            self.assertTrue(any(name.endswith('native-mic-board-008-009.json') for name in z.namelist()))
        mic_report['cartridge']='BE-S029O-DE.TAP'
        self.write(mic,mic_report)
        with self.assertRaisesRegex(ValueError,'wrong cartridge'):
            self.build()

    def test_rejects_mismatched_manifests(self):
        self.write(self.sim/'inputs.json',{'source_revision':'2'*40})
        with self.assertRaisesRegex(ValueError,'manifests differ'):self.build()

    def test_rejects_failed_or_unrelated_ci(self):
        x=json.loads(self.run.read_text());x['conclusion']='failure';self.write(self.run,x)
        with self.assertRaisesRegex(ValueError,'must have succeeded'):self.build()
        x['conclusion']='success';x['head_sha']='2'*40;self.write(self.run,x)
        with self.assertRaisesRegex(ValueError,'fitted revision'):self.build()

    def test_rejects_unreported_small_loop(self):
        (self.fit/'vax750.sta.rpt').write_text('Warning (332125): Found combinational loop of 4 nodes')
        with self.assertRaisesRegex(RuntimeError,'raw TimeQuest'):self.build()

    def test_rejects_truncated_cpu_file(self):
        (self.fit/'literal-aaaaaaaa.RDM').write_bytes(b'\x30\xf8')
        with self.assertRaisesRegex(ValueError,'register program'):self.build()

    def test_rejects_failed_original_comparison(self):
        p=self.sim/'memory-regression/execution.json';x=json.loads(p.read_text())
        x['comparisons'][0]['passed']=False;self.write(p,x)
        with self.assertRaisesRegex(ValueError,'Failed 06B'):self.build()

    def test_feature_image_requires_explicit_opt_in(self):
        x=json.loads(self.run.read_text());x['head_branch']='mister-usability';self.write(self.run,x)
        with self.assertRaisesRegex(ValueError,'explicit --allow-feature-build'):self.build()
        archive=package(self.fit,self.sim,self.run,self.root/'feature',allow_feature_build=True)
        with zipfile.ZipFile(archive) as z:
            x=json.loads(z.read('mister-vax-test-1111111/manifest.json'))
            self.assertEqual(x['source_branch'],'mister-usability')

    def test_console_image_uses_console_guide_and_preview(self):
        x=json.loads((self.fit/'inputs.json').read_text());x['generated_source_sha256']['console_video.sv']='new'
        for folder in (self.fit,self.sim):self.write(folder/'inputs.json',x)
        p=self.sim/'memory-regression/execution.json';rom=json.loads(p.read_text())
        rom['project_source_sha256']=x['generated_source_sha256'];self.write(p,rom)
        (self.fit/'console-screen.png').write_bytes(b'combined panel and console')
        with zipfile.ZipFile(self.build()) as z:
            prefix='mister-vax-test-1111111/'
            manifest=json.loads(z.read(prefix+'manifest.json'))
            self.assertTrue(manifest['built_in_cpu_tests'])
            self.assertIn('Run CPU smoke tests',z.read(prefix+'README-FIRST.md').decode())
            self.assertEqual(z.read(prefix+'guide/console-screen.png'),b'combined panel and console')

    def firmware_console_fixture(self,main_ram=False):
        inputs=json.loads((self.fit/'inputs.json').read_text())
        inputs['generated_source_sha256'].update({'console_video.sv':'new','console_boot.sv':'boot'})
        if main_ram:inputs['generated_source_sha256'].update({'ram_slave.sv':'ram','cmi_ddram.sv':'ddr','ram_size.sv':'size'})
        inputs['rom']={'sha256':'pinned-rom'}
        for folder in (self.fit,self.sim):self.write(folder/'inputs.json',inputs)
        p=self.sim/'memory-regression/execution.json';rom=json.loads(p.read_text())
        rom['project_source_sha256']=inputs['generated_source_sha256'];self.write(p,rom)
        self.write(self.fit/'rom-console.json',{'status':'passed','source_revision':self.revision,
            'rom':inputs['rom'],'commands':REGISTER_COMMANDS+(MEMORY_COMMANDS if main_ram else [])})
        (self.fit/'rom-console-test.log').write_text('PASS: actual CPU register round trips')
        (self.fit/'console-screen.png').write_bytes(b'diagnostics')
        (self.fit/'rom-console-screen.png').write_bytes(b'original ROM terminal')

    def test_original_console_image_requires_verified_interaction_and_packages_it(self):
        self.firmware_console_fixture()
        with zipfile.ZipFile(self.build()) as z:
            prefix='mister-vax-test-1111111/'
            self.assertTrue(json.loads(z.read(prefix+'manifest.json'))['original_rom_console'])
            guide=z.read(prefix+'README-FIRST.md').decode()
            self.assertIn('VAX ROM console starts automatically',guide)
            self.assertIn('D/G 0 12345678',guide)
            self.assertNotIn('@SHORT@',guide)
            self.assertEqual(z.read(prefix+'guide/rom-console-screen.png'),b'original ROM terminal')
        result=json.loads((self.fit/'rom-console.json').read_text());result['status']='failed'
        self.write(self.fit/'rom-console.json',result)
        with self.assertRaisesRegex(ValueError,'original ROM console evidence'):self.build()

    def test_ram_image_requires_memory_and_nxm_evidence_and_packages_capacity_guide(self):
        self.firmware_console_fixture(main_ram=True)
        with zipfile.ZipFile(self.build()) as z:
            prefix='mister-vax-test-1111111/'
            manifest=json.loads(z.read(prefix+'manifest.json'))
            self.assertTrue(manifest['cmi_main_ram'])
            self.assertEqual(manifest['default_ram_bytes'],2097152)
            self.assertEqual(manifest['ram_sizes_bytes'][-1],14680064)
            guide=z.read(prefix+'README-FIRST.md').decode()
            for text in ('14 MB','D/P/B 1001 AA','E/P/L 200000','?20','built-in DDR3'):
                self.assertIn(text,guide)
            self.assertNotIn('CMI main RAM, boot devices',guide)
        evidence=json.loads((self.fit/'rom-console.json').read_text())
        evidence['commands'].remove('E/P/L 200000')
        self.write(self.fit/'rom-console.json',evidence)
        with self.assertRaisesRegex(ValueError,'original ROM console evidence'):self.build()

    def test_original_console_evidence_must_match_the_image(self):
        self.firmware_console_fixture()
        result=json.loads((self.fit/'rom-console.json').read_text());result['source_revision']='2'*40
        self.write(self.fit/'rom-console.json',result)
        with self.assertRaisesRegex(ValueError,'original ROM console evidence'):self.build()

    def test_program_image_requires_start_continue_evidence(self):
        from package_mister import PROGRAM_COMMANDS
        self.firmware_console_fixture(main_ram=True)
        inputs=json.loads((self.fit/'inputs.json').read_text())
        inputs['generated_source_sha256']['ubi/psl.v']='psl-registers'
        for folder in (self.fit,self.sim):self.write(folder/'inputs.json',inputs)
        p=self.sim/'memory-regression/execution.json';rom=json.loads(p.read_text())
        rom['project_source_sha256']=inputs['generated_source_sha256'];self.write(p,rom)
        with self.assertRaisesRegex(ValueError,'original ROM console evidence'):self.build()
        evidence=json.loads((self.fit/'rom-console.json').read_text())
        evidence['commands']+=PROGRAM_COMMANDS
        self.write(self.fit/'rom-console.json',evidence)
        with zipfile.ZipFile(self.build()) as archive:
            prefix='mister-vax-test-1111111/'
            self.assertTrue(json.loads(archive.read(prefix+'manifest.json'))['start_continue_ram_program'])
            guide=archive.read(prefix+'README-FIRST.md').decode()
            self.assertIn('S 1000',guide);self.assertIn('12345679',guide)
            self.assertNotIn('Virtual memory, START, CONTINUE',guide)
            self.assertLess(guide.index('S 1000'),guide.index('## Reset and diagnostics'))


if __name__=='__main__':unittest.main()
