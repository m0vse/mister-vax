"""Keep the one-action test's microprograms identical to the verified image."""
import hashlib
from pathlib import Path
import sys
import tempfile
import unittest
sys.path.insert(0,str(Path(__file__).resolve().parents[1]))
from scripts.mister_programs import generate_vectors


class ProgramsTest(unittest.TestCase):
    def test_verified_program_bytes_and_original_comparison_count(self):
        # Files from successful main fit 51096096342, before the UI changes.
        known={
            '0000ffff':'60ddc06a4db3e842252c27af9c7fe4d7ffafdef39651ddff21791744b0cc13da',
            '00ff00ff':'8069127404d3a6bc01ffd6ef1043f04d9959580ecd235b4d27b82769ab3c0ea3',
            '0f0f0f0f':'2a3cc94a9965c7e4abb1b9de2f421c05adeadd85da5039efc8d6f45e91fd5f5e',
            '33333333':'1c7eb7bb8cc131fbab178fd55fe5909cc15f63acbdb0f616475dd26011a23bfb',
            '55555555':'25c6f8328ff83b74ccc556c5d65025f1385f4f2ed2a24c7d09e74c7a66c47b4d',
            'aaaaaaaa':'8fc2ad91f2a5b09cc76c88aec15dd0c130f794d2fd78d02d4cee697e18220342'}
        with tempfile.TemporaryDirectory() as folder:
            root=Path(folder);vectors=generate_vectors(root)
            self.assertEqual(sum(v>>32==2 for v in vectors),54)
            self.assertEqual(sum(v>>32==3 for v in vectors),6)
            self.assertEqual(vectors[-1]>>32,255)
            self.assertLessEqual(len(vectors),512)
            for name,sha in known.items():
                self.assertEqual(hashlib.sha256((root/f'literal-{name}.RDM').read_bytes()).hexdigest(),sha)


if __name__=='__main__':unittest.main()
