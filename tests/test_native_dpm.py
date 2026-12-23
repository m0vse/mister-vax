import sys
import unittest
from pathlib import Path
sys.path.insert(0,str(Path(__file__).resolve().parents[1]/'scripts'))
from run_native_dpm import monitor_result


class NativeDpmTranscriptTest(unittest.TestCase):
    def test_only_quiet_bounded_completion_is_success(self):
        banner = b'MIC>DI TE:2 3\r\n\r\nECKAA-V08.05  DPM(L0002)-V09.01\r\n'
        self.assertEqual(monitor_result(banner+b'02,03,\r\nMIC>',2,3),([2,3],True))
        for error in (b'M CLOCK HUNG.',b'UNEXPECTED CLOCK STOP.',b'?ERROR: 005C'):
            self.assertFalse(monitor_result(banner+b'02,03,\r\n'+error+b'\r\nMIC>',2,3)[1])
        self.assertFalse(monitor_result(banner+b'02,\r\nMIC>',2,3)[1])
