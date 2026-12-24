import json
import sys
import unittest
from pathlib import Path
sys.path.insert(0,str(Path(__file__).resolve().parents[1]/'scripts'))
from run_native_dpm import monitor_result, session_results, wcs_absent_probe, pcs_installed_probe


class NativeDpmTranscriptTest(unittest.TestCase):
    def test_pcs_readback_and_sweep(self):
        operations = ['PCS WRITE f08000 000aaaaa', 'PCS READ f08000 000aaaaa',
                      'PCS WRITE f0c000 00000001', 'PCS BITMAP 8192 END f07ffc',
                      'DIAG READ f830 fc', 'DIAG READ f831 7f',
                      'DIAG READ f832 f0', 'DIAG READ f833 00']
        transcript = '\n'.join(operations)
        self.assertTrue(pcs_installed_probe(transcript)['passed'])
        for op in operations:
            self.assertFalse(pcs_installed_probe(transcript.replace(op,''))['passed'])
        self.assertFalse(pcs_installed_probe(transcript.replace('READ f08000 000aaaaa',
                                                                 'READ f08000 00055555'))['passed'])
        self.assertFalse(pcs_installed_probe('\n'.join(reversed(operations)))['passed'])

    def test_required_ranges_cover_both_tapes_once(self):
        # March tests and ROM-initialized spans have dedicated CI commands.
        for board,last,dedicated in (
            ('dpm',0xe8,[(0x6b,0x6c)]),
            ('mic',0x92,[(0x1b,0x1d),(0x51,0x53),(0x59,0x60),(0x63,0x6c)]),
        ):
            manifest = Path(__file__).resolve().parents[1]/'firmware'/f'native-{board}.json'
            spans = json.loads(manifest.read_text())['required_spans']
            covered = [n for row in spans for n in range(int(row['start'],16),int(row['end'],16)+1)]
            covered.extend(n for a,b in dedicated for n in range(a,b+1))
            self.assertEqual(sorted(covered),list(range(1,last+1)),board)

    def test_mister_c354f9a_tape1_transcript(self):
        path = Path(__file__).parent/'ka750/transcripts/c354f9a-tape1.txt'
        data = path.read_text().rstrip('\n').replace('\n','\r\n').encode('ascii')
        tokens,complete = monitor_result(data,1,0xe8,full_pass=True)
        self.assertTrue(complete)
        self.assertEqual(tokens,list(range(1,0xe9)))
        self.assertEqual(data.count(b'TEST SKIPPED; FPA NOT PRESENT'),11)
        for marker in (b'20,',b'8F,',b'98,'):
            self.assertFalse(monitor_result(data.replace(marker,b''),1,0xe8,full_pass=True)[1])

    def test_mister_c354f9a_tape2_transcript(self):
        path = Path(__file__).parent/'ka750/transcripts/c354f9a-tape2.txt'
        data = path.read_text().rstrip('\n').replace('\n','\r\n').encode('ascii')
        def check(text):
            return monitor_result(text,1,0x92,mic_board=True,full_pass=True)
        self.assertEqual(check(data),(list(range(1,0x93)),True))
        for bad in (data.replace(b'92,',b''),data.replace(b'SLOT[7]',b'SLOT[6]'),
                    data.replace(b'FINISHED ARRAY 1',b'FINISHED ARRAY 0'),
                    data.replace(b'WCS NOT INSTALLED',b'WCS INSTALLED')):
            self.assertFalse(check(bad)[1])

    def test_plain_di_requires_one_whole_pass(self):
        banner = b'MIC>DI\r\n\r\nECKAA-V08.05  DPM(L0002)-V09.01\r\n'
        markers = b''.join(f'{n:02X},'.encode() for n in range(1,0xe9))
        end = b'\r\nEND OF PASS 01\r\nMIC>'
        valid = banner+markers+end
        def check(data):
            return monitor_result(data,1,0xe8,full_pass=True)
        self.assertTrue(check(valid)[1])
        self.assertTrue(check(valid.replace(b'PASS 01\r\n',b'PASS 01\r\n\r\n'))[1])
        for bad in (valid.replace(b'20,',b''), valid.replace(b'DI',b'DI TE:1 E8'),
                    valid.replace(b'20,',b'20,\r\n?ERROR: 009A\r\n'),
                    valid.replace(b'20,',b'20,\r\nMIC>DI\r\n'), banner+markers+b'\r\nMIC>',
                    valid.replace(b'PASS 01',b'PASS 02')):
            self.assertFalse(check(bad)[1])
        self.assertEqual(check(banner+b'01,02,\r\n?ERROR: 005C\r\nMIC>'),([1,2],False))

    def test_l0016_inventory_matches_installed_arrays(self):
        banner = b'ECKAA-V08.05  MIC(L0003)-V07.03\r\n7A,7B,7C,'
        for mb in (4,8):
            slots = b''.join(f"SLOT[{i}] = {'1MB' if i<mb else 'EMPTY'}\r\n".encode()
                             for i in range(8))
            data = banner+b'\r\nMEMORY CONTROLLER = L0016\r\n'+slots+b'\r\nMIC>'
            def check(text):
                return monitor_result(text,0x7a,0x7c,mic_board=True,ram_mb=mb)[1]
            self.assertTrue(check(data))
            for bad in (data.replace(b'1MB',b'128KB'),data.replace(b'L0016',b'L0011'),
                        banner+b'\r\nMIC>',data.replace(b'7A,',b'')):
                self.assertFalse(check(bad))

    def test_plain_di_mic_tape_requires_all_markers_and_terminal_pass(self):
        banner = b'MIC>DI\r\n\r\nECKAA-V08.05  MIC(L0003)-V07.03\r\n'
        markers = b''.join(f'{n:02X},'.encode() for n in range(1,0x93))
        end = b'\r\nWCS NOT INSTALLED\r\n\r\nEND OF PASS 01\r\nMIC>'
        valid = banner+markers+end
        def check(data):
            return monitor_result(data,1,0x92,mic_board=True,full_pass=True)
        self.assertTrue(check(valid)[1])
        self.assertFalse(monitor_result(valid,1,0x92,full_pass=True)[1])
        for bad in (valid.replace(b'1B,',b''), valid.replace(b'92,',b''),
                    valid.replace(b'WCS NOT INSTALLED',b'WCS ERROR'),valid.replace(b'WCS NOT INSTALLED',b''),
                    valid.replace(b'END OF PASS 01',b''),valid.replace(b'51,',b'51,51,')):
            self.assertFalse(check(bad)[1])

    def test_ordered_commands_require_every_span_in_one_session(self):
        def entry(attempt, terminal):
            banner = b'ECKAA-V08.05  DPM(L0002)-V09.01\r\n'
            return f'MIC ATTEMPT START {attempt}\n' + ''.join(
                f'TERM {byte:02x}\n' for byte in banner + terminal + b'\r\nMIC>')

        spans = [(0x1f,0x1f), (0x72,0x72), (0x20,0x20)]
        session = entry(1,b'1F,') + entry(2,b'72,') + entry(3,b'20,')
        self.assertEqual([a['passed'] for a in session_results(session,spans)], [True]*3)
        self.assertFalse(session_results(session,spans[::-1])[0]['passed'])
        self.assertFalse(session_results(session.replace('START 2','START 1'),spans))
        failed = entry(1,b'1F,20,\r\n?ERROR: 009A') + entry(2,b'20,')
        results = session_results(failed,[(0x1f,0x20),(0x20,0x20)])
        self.assertEqual([a['passed'] for a in results],[False,True])

    def test_only_quiet_bounded_completion_is_success(self):
        banner = b'MIC>DI TE:2 3\r\n\r\nECKAA-V08.05  DPM(L0002)-V09.01\r\n'
        self.assertEqual(monitor_result(banner+b'02,03,\r\nMIC>',2,3),([2,3],True))
        for error in (b'M CLOCK HUNG.',b'UNEXPECTED CLOCK STOP.',b'?ERROR: 005C'):
            self.assertFalse(monitor_result(banner+b'02,03,\r\n'+error+b'\r\nMIC>',2,3)[1])
        self.assertFalse(monitor_result(banner+b'02,\r\nMIC>',2,3)[1])

    def test_mic_board_banner_is_distinct(self):
        transcript = b'ECKAA-V08.05  MIC(L0003)-V08.00\r\n01,02,\r\nMIC>'
        self.assertEqual(monitor_result(transcript,1,2,True),([1,2],True))
        self.assertFalse(monitor_result(transcript,1,2)[1])

    def test_rdm_board_requires_the_original_eckaf_banner(self):
        transcript = b'ECKAA-V08.05  RDM(L0006)-V03.01\r\n01,02,\r\nMIC>'
        self.assertEqual(monitor_result(transcript,1,2,rdm_board=True),([1,2],True))
        self.assertFalse(monitor_result(transcript,1,2)[1])

    def test_array_announcement_does_not_hide_errors(self):
        banner = b'ECKAA-V08.05  MIC(L0003)-V07.03\r\n'
        for number, message in ((0x81,'TESTING ARRAY 0'),(0x84,'FINISHED ARRAY 0'),
                                (0x85,'TESTING ARRAY 1'),(0x88,'FINISHED ARRAY 1')):
            transcript = banner + f'{number:X},\r\n{message}\r\n\r\n'.encode()
            self.assertEqual(monitor_result(transcript+b'MIC>',number,number,True),([number],True))
            self.assertFalse(monitor_result(transcript+b'?ERROR: 0116\r\nMIC>',number,number,True)[1])

    def test_panel_reports_keep_the_expected_configuration(self):
        transcript = (b'ECKAA-V08.05  DPM(L0002)-V09.01\r\n'
                      b'AD,\r\nFPA NOT PRESENT\r\nAE,\r\nBOOT DEVICE A\r\n'
                      b'AF,\r\nPOWER ON ACTION IS HALT\r\nB0,\r\nMIC>')
        self.assertEqual(monitor_result(transcript,0xAD,0xB0),([0xAD,0xAE,0xAF,0xB0],True))
        self.assertFalse(monitor_result(transcript.replace(b'DEVICE A',b'DEVICE B'),0xAD,0xB0)[1])

    def test_wcs_presence_requires_the_actual_write_then_branch(self):
        marker = 'TERM 39\nTERM 32\nTERM 2c\n'
        write = 'WCS WRITE DATA=00100000\n'
        branch = 'WCS BRANCH PRESENT_L=1 CS=1801\n'
        self.assertTrue(wcs_absent_probe(marker+write+branch)['passed'])
        for bad in (write+marker+branch,marker+branch+write,marker+write,
                    marker+write.replace('00100000','00000000')+branch,
                    marker+write+branch.replace('1801','1800')):
            self.assertFalse(wcs_absent_probe(bad)['passed'])

    def test_wcs_absence_is_only_expected_at_test_092(self):
        transcript = b'ECKAA-V08.05  MIC(L0003)-V07.03\r\n91,92,\r\nWCS NOT INSTALLED\r\n\r\nMIC>'
        self.assertEqual(monitor_result(transcript,0x91,0x92,True),([0x91,0x92],True))
        self.assertFalse(monitor_result(transcript.replace(b'92,\r\n',b'93,\r\n'),0x91,0x93,True)[1])

    def test_optional_accelerator_skip_is_scoped_to_eckab_fpa_markers(self):
        banner = b'ECKAA-V08.05  DPM(L0002)-V09.01\r\n'
        skip = b'\r\nTEST SKIPPED; FPA NOT PRESENT\r\n'
        body = b'DE,' + skip + b'DF,' + skip
        self.assertEqual(monitor_result(banner+body+b'MIC>',0xde,0xdf),([0xde,0xdf],True))
        self.assertFalse(monitor_result(banner+b'DD,'+skip+b'MIC>',0xdd,0xdd)[1])
        self.assertFalse(monitor_result(banner+body+b'?ERROR: 0021\r\nMIC>',0xde,0xdf)[1])
        self.assertFalse(monitor_result(banner+body+b'MIC>',0xde,0xe0)[1])
