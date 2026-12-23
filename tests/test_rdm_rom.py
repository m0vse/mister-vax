import unittest
from tools.microcode.rdm_rom import CACHE, decode_ihex, verify


def record(address, kind, data=b''):
    row = bytes([len(data)]) + address.to_bytes(2, 'big') + bytes([kind]) + data
    return b':' + (row + bytes([-sum(row) & 255])).hex().encode() + b'\n'


class RdmRomTests(unittest.TestCase):
    def test_out_of_order_records_keep_addresses(self):
        source = (record(0, 4, b'\0\0') + record(2, 0, b'cd') +
                  record(0, 0, b'ab') + record(0, 1))
        self.assertEqual(decode_ihex(source, 4), b'abcd')

    def test_incomplete_and_invalid_images_rejected(self):
        complete = record(0, 0, b'abcd')
        eof = record(0, 1)
        damaged = bytearray(complete)
        damaged[-3] = ord('0') if damaged[-3] != ord('0') else ord('1')
        for source in (
            complete,                         # missing EOF
            record(0, 0, b'abc') + eof,        # missing address
            complete + complete + eof,        # overlapping records
            record(1, 0, b'abcd') + eof,       # outside ROM
            complete + eof + complete,        # data after EOF
            bytes(damaged) + eof,             # record checksum
            b':04000000616263\n' + eof,        # record length
            record(0, 4, b'\0\1') + complete + eof,  # upper address
            record(0, 2, b'\0\0') + complete + eof,  # unsupported type
            complete + record(1, 1),           # malformed EOF
        ):
            with self.subTest(source=source), self.assertRaises(ValueError):
                decode_ihex(source, 4)

    def test_hash_rejection_before_decoding(self):
        with self.assertRaisesRegex(ValueError, 'source hash'):
            verify(b'not the original dump')

    @unittest.skipUnless((CACHE / 'RDM.hex').exists(), 'original RDM ROM not cached')
    def test_original_dump(self):
        image = verify((CACHE / 'RDM.hex').read_bytes())
        self.assertEqual(len(image), 8192)
        self.assertEqual(sum(image) & 255, 0)
        self.assertEqual(image[0x40:0x43], bytes.fromhex('c3981e'))
        self.assertIn(b'RDM> ', image)


if __name__ == '__main__':
    unittest.main()
