"""Strict decoding and verification of the museum's KC750 RDM ROM dump."""
import hashlib
import json
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
CACHE = ROOT / 'downloads/rdm'


def decode_ihex(source, size=8192):
    """Require exactly one complete ROM, with no overlaps or implicit fill."""
    image = bytearray(size)
    occupied = set()
    upper = 0
    eof = False
    for line in source.decode('ascii').splitlines():
        if not line or eof or not line.startswith(':'):
            raise ValueError('Invalid Intel HEX record or data after EOF')
        record = bytes.fromhex(line[1:])
        if len(record) < 5 or len(record) != record[0] + 5 or sum(record) & 255:
            raise ValueError('Intel HEX length/checksum mismatch')
        count, address, kind = record[0], int.from_bytes(record[1:3], 'big'), record[3]
        data = record[4:-1]
        if kind == 0:
            start = upper + address
            if address + count > 65536 or start + count > size:
                raise ValueError('Intel HEX data outside ROM')
            positions = set(range(start, start + count))
            if positions & occupied:
                raise ValueError('Overlapping Intel HEX records')
            image[start:start + count] = data
            occupied.update(positions)
        elif kind == 1 and count == 0 and address == 0:
            eof = True
        elif kind == 4 and count == 2 and address == 0:
            upper = int.from_bytes(data, 'big') << 16
        else:
            raise ValueError('Unsupported Intel HEX record')
    if not eof or len(occupied) != size:
        raise ValueError('Missing EOF or incomplete ROM coverage')
    return bytes(image)


def manifest():
    return json.loads((ROOT / 'firmware/rdm-rom.json').read_text())


def verify(source, spec=None):
    spec = manifest() if spec is None else spec
    if hashlib.sha256(source).hexdigest() != spec['source_sha256']:
        raise ValueError('RDM source hash mismatch')
    image = decode_ihex(source, spec['bytes'])
    if hashlib.sha256(image).hexdigest() != spec['binary_sha256']:
        raise ValueError('RDM binary hash mismatch')
    if sum(image) & 255:
        raise ValueError('RDM startup additive checksum failed')
    for address, expected in spec['signatures'].items():
        address = int(address, 16)
        expected = bytes.fromhex(expected)
        if image[address:address + len(expected)] != expected:
            raise ValueError(f'RDM signature mismatch at {address:04x}')
    return image
