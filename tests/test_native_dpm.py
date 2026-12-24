import sys
import unittest
from pathlib import Path
sys.path.insert(0,str(Path(__file__).resolve().parents[1]/'scripts'))
from run_native_dpm import monitor_result, session_results


class NativeDpmTranscriptTest(unittest.TestCase):
    def test_plain_di_requires_one_whole_pass(self):
        banner = b'MIC>DI\r\n\r\nECKAA-V08.05  DPM(L0002)-V09.01\r\n'
        markers = b''.join(f'{n:02X},'.encode() for n in range(1,0xe9))
        end = b'\r\nEND OF PASS 01\r\nMIC>'
        valid = banner+markers+end
        def check(data):
            return monitor_result(data,1,0xe8,full_pass=True)
        self.assertTrue(check(valid)[1])
        for bad in (valid.replace(b'20,',b''), valid.replace(b'DI',b'DI TE:1 E8'),
                    valid.replace(b'20,',b'20,\r\n?ERROR: 009A\r\n'),
                    valid.replace(b'20,',b'20,\r\nMIC>DI\r\n'), banner+markers+b'\r\nMIC>',
                    valid.replace(b'PASS 01',b'PASS 02')):
            self.assertFalse(check(bad)[1])
        self.assertEqual(check(banner+b'01,02,\r\n?ERROR: 005C\r\nMIC>'),([1,2],False))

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
