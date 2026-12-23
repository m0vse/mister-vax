import tempfile
import unittest
from pathlib import Path
from scripts.merge_mister_evidence import merge, FIT, DIAGNOSTICS, REGRESSIONS


class MergeMisterEvidenceTest(unittest.TestCase):
    def test_exact_inputs_and_conflicting_evidence(self):
        with tempfile.TemporaryDirectory() as temp:
            root = Path(temp)/'artifacts'
            output = Path(temp)/'merged'
            for name in (FIT, DIAGNOSTICS, *REGRESSIONS):
                folder = root/name
                folder.mkdir(parents=True)
                (folder/'inputs.json').write_text('same inputs')
            (root/FIT/'vax750.rbf').write_bytes(b'fpga data')
            (root/REGRESSIONS[0]/'console-test.log').write_text('PASS')
            merge(root, output)
            self.assertEqual((output/'vax750.rbf').read_bytes(), b'fpga data')
            self.assertEqual((output/'console-test.log').read_text(), 'PASS')
            (root/REGRESSIONS[1]/'inputs.json').write_text('different')
            with self.assertRaisesRegex(ValueError, 'Prepared inputs differ'):
                merge(root, output)
            (root/REGRESSIONS[1]/'inputs.json').write_text('same inputs')
            (root/REGRESSIONS[1]/'console-test.log').write_text('different')
            with self.assertRaisesRegex(ValueError, 'Conflicting evidence'):
                merge(root, output)
