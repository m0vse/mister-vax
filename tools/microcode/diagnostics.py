"""KA750 RDM diagnostic overlay reader.

Format: ECKAA 8.7 listing READ_OVERLAY (3131ff), READ_TEST (subsequent
sections), and INSTR_TABLE (1804ff). This is not a VAX executable decoder.
Only instruction envelopes are decoded here; inline tables must not be walked
as instructions. Hardware execution requires an RDM backend.
"""
from dataclasses import dataclass

# Byte offsets in the monitor's contiguous .ADDRESS dispatch table (03CE..0406).
# The handwritten/comment opcode numbers after END_PASS are misleading; the
# assembled addresses establish LOAD_FIELD=38 and LOAD_INDEX=40, with no holes.
OPCODES = dict(zip(
    range(0, 58, 2),
    ['LOAD_DCS', 'BURST_CLOCK', 'COMPARE_REG', 'COMPARE_REG_MSK',
     'BEGIN_LOOP', 'END_LOOP', 'END_TEST', 'ERROR_LOOP', 'PATTERN_GEN',
     'IF_ERROR', 'INIT_THE_WORLD', 'LOAD_REG', 'MASK', 'NEW_TEST', 'SKIP',
     'SUB_TEST', 'COMPARE_VBUS', 'FETCH_MIC_INSTR', 'END_PASS',
     'LOAD_FIELD', 'LOAD_INDEX', 'INCREMENT_INDEX', 'SAVE_INDEX',
     'ENABLE_TRAP', 'DUMP_LOG', 'ERROR_LOG', 'PRINT_S', 'PRINT_N',
     'ENABLE_STALL']))


def require(condition, message):
    if not condition:
        raise ValueError(message)


@dataclass(frozen=True)
class Overlay:
    number: int
    offset: int
    records: int
    title: str
    stream_offset: int
    data: bytes
    rtemp: bytes
    cache: bytes
    dcs: bytes

    def instruction(self, pc=None):
        """Decode one instruction at an explicitly supplied overlay-relative PC."""
        if pc is None:
            pc = self.stream_offset
        require(0 <= pc <= len(self.data)-2, 'Instruction PC outside overlay')
        opcode, count = self.data[pc:pc+2]
        require(opcode in OPCODES, f'Unknown opcode {opcode:#x} at {pc:#x}')
        require(count <= 16, 'Instruction argument count exceeds monitor buffer')
        end = pc+2+count
        require(end <= len(self.data), 'Truncated instruction arguments')
        return {'pc': pc, 'opcode': opcode, 'name': OPCODES[opcode],
                'arguments': self.data[pc+2:end].hex(), 'next_pc': end}


def read_module(data):
    require(len(data) >= 128, 'Truncated diagnostic header')
    require(data[0] == 2, 'Expected DPM module identifier 2')
    count = int.from_bytes(data[1:3], 'little')
    size = data[3]
    require(0 < count <= 1024 and 0 < size <= 32, 'Invalid module header')
    end = 4+size+count
    require(end <= len(data), 'Truncated overlay record table')
    version = data[4:4+size].decode('ascii')
    offset = ((end+127)//128)*128
    overlays = []
    for number, records in enumerate(data[4+size:end], 1):
        require(records > 0, 'Zero-length overlay')
        raw = data[offset:offset+records*128]
        require(len(raw) == records*128, 'Truncated overlay')
        flag = raw[0] & 0x7f
        require(flag in (0, 1), 'Unsupported overlay flags')
        rtemp = cache = dcs = b''
        if flag == 1:
            require(raw[2] == records, 'Overlay test record count mismatch')
            title_at, title_len = 4, raw[3]
        else:
            data_records = raw[1]
            require(0 < data_records < records, 'Invalid preload record count')
            position = 2
            fields = []
            for width in (4, 4, 11):
                require(position < data_records*128, 'Truncated preload header')
                items = raw[position]
                position += 1
                # FF means absent, rather than 255 entries.
                size = (0 if items == 255 else items)*width
                require(position+size <= data_records*128, 'Preload exceeds records')
                fields.append(raw[position:position+size])
                position += size
            rtemp, cache, dcs = fields
            header = data_records*128
            require(raw[header]+data_records == records, 'Overlay record count mismatch')
            title_at, title_len = header+2, raw[header+1]
        require(title_len > 0 and title_at+title_len+2 <= len(raw), 'Invalid title length')
        title = raw[title_at:title_at+title_len].decode('ascii')
        require(all(32 <= ord(c) < 127 for c in title), 'Non-printable overlay title')
        overlay = Overlay(number, offset, records, title, title_at+title_len,
                          raw, rtemp, cache, dcs)
        first = overlay.instruction()
        require(first['name'] == 'NEW_TEST' and
                bytes.fromhex(first['arguments']) == bytes([number]),
                'Overlay NEW_TEST identity mismatch')
        overlays.append(overlay)
        offset += records*128
    require(all(b == 0 for b in data[offset:]), 'Unexpected data after final overlay')
    return version, overlays
