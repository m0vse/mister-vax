"""A targeted MiSTer test image must be tied to the serial-tested design."""
import json
from pathlib import Path
import sys
import tempfile
import unittest

sys.path.insert(0,str(Path(__file__).resolve().parents[1]/'scripts'))
from stage_mister_rbf import verify_test_spans


class TestImageEvidence(unittest.TestCase):
    def test_require_matching_rtl_firmware_and_serial(self):
        with tempfile.TemporaryDirectory() as temporary:
            reports=Path(temporary)
            fit=dict(source_revision='a'*40,generated_source_sha256={'cpu.v':'123'},
                     configuration_sha256={'rom.hex':'abc'},source_files=['cpu.v'])
            (reports/'inputs.json').write_text(json.dumps(fit))
            folder=reports/'native-dpm/01f-020'
            folder.mkdir(parents=True)
            text='1F,20,\r\nMIC>'
            for name in ('serial.txt','terminal.txt'):
                (folder/name).write_bytes(text.encode('ascii'))
            result=dict(**fit,passed=True,returncode=0,firmware_verified=True,
                        start='01F',end='020',terminal=text)
            def check(inputs=fit,**changes):
                (folder/'execution.json').write_text(json.dumps({**result,**changes}))
                verify_test_spans(inputs,reports,['01f-020'])
            check()
            for key in fit:
                with self.subTest(key=key),self.assertRaises(SystemExit):
                    check({**fit,key:'wrong'})
            for change in (dict(passed=False),dict(returncode=1),dict(firmware_verified=False),
                           dict(source_revision='old'),dict(generated_source_sha256={}),
                           dict(start='020'),dict(terminal='MIC>')):
                with self.subTest(change=change),self.assertRaises(SystemExit):
                    check(**change)
            (folder/'serial.txt').write_bytes(b'MIC>')
            with self.assertRaises(SystemExit):
                check()
