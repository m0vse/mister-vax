"""Run DEC MICRO2 in a scratch VMS guest and cross-check the two outputs."""
import csv
import hashlib
import json
import mmap
from pathlib import Path
import re
import shutil
import struct
import subprocess
import tempfile
from urllib.request import urlopen

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]
CACHE = ROOT / 'downloads/vax-audit/cvax'
OUTPUT = ROOT / 'build/cvax'
ANNOTATION_DIGEST = 'd5d2713cce114150a7bd69744088fc6eb4d5d692a6271cd0169b6a6e21771e7d'
ULD_DIGEST = 'eb03e7fef5fddc8a502349e1645b5d05ba590e53d7c079b5eee0adb89a6eaa86'


def inputs(fetch=False):
    """Use only pinned source and executable bytes, including on cache hits."""
    files = {}
    with (HERE / 'inputs.tsv').open() as stream:
        for row in csv.DictReader(stream, delimiter='\t'):
            path = CACHE / row['file']
            if path.exists():
                data = path.read_bytes()
            elif fetch:
                with urlopen(row['url'], timeout=60) as response:
                    data = response.read(int(row['bytes']) + 1)
            else:
                raise ValueError(f'Missing {path}, use --fetch')
            if len(data) != int(row['bytes']) or hashlib.sha256(data).hexdigest() != row['sha256']:
                raise ValueError(f'Invalid assembly input {path}')
            if not path.exists():
                path.parent.mkdir(parents=True, exist_ok=True)
                path.write_bytes(data)
            files[path.name] = data
    # DEC uses + to concatenate the modules into one compilation unit.
    command = files['b.com'].decode('ascii').replace('-\r\n', '').replace('-\n', '')
    order = re.search(r'(?im)^\$ m2\s+([\w+\s]+)/list=cvax2/uld=cvax2', command)
    if not order:
        raise ValueError('Unrecognized DEC build procedure')
    names = [name.strip() + '.mic' for name in order[1].split('+')]
    if sorted(names) != sorted(n for n in files if n.endswith('.mic')):
        raise ValueError('Module inventory differs from b.com')
    return files, names


def write_tape(path, records, width):
    marker = struct.pack('<I', width)
    with path.open('wb') as tape:
        for record in records:
            if len(record) > width:
                raise ValueError('Input record would be truncated')
            tape.write(marker + record.ljust(width) + marker)
        tape.write(bytes(8))


def records(disk, name):
    """Read the fresh ODS-2 variable-record files, without mounting the guest disk."""
    marker = name.encode('ascii') + b';1 '
    headers = []
    for hit in re.finditer(re.escape(marker), disk):
        pos = hit.start() - 80
        if pos < 0 or pos % 512:
            continue
        header = disk[pos:pos + 512]
        if len(header) != 512:
            continue
        words = struct.unpack('<256H', header)
        if header[0] == 40 and header[20] & 15 == 2 and sum(words[:-1]) % 65536 == words[-1]:
            headers.append(header)
    if len(headers) != 1:
        raise ValueError(f'Expected one fresh ODS-2 header for {name}, found {len(headers)}')
    header = headers[0]
    high, low, last = struct.unpack_from('<HHH', header, 28)
    size = ((high << 16) + low - 1) * 512 + last
    if not 0 < size <= 8 * 1024 * 1024:
        raise ValueError(f'Invalid size for {name}')
    data = bytearray()
    offset = header[1] * 2
    end = offset + header[58] * 2
    if end > 510:
        raise ValueError('Invalid ODS-2 extent map')
    while offset < end and len(data) < size:
        word, lbn = struct.unpack_from('<HH', header, offset)
        offset += 4
        if word >> 14 == 1:
            count = (word & 255) + 1
            lbn |= (word & 0x3f00) << 8
        elif word >> 14 == 2:
            count = (word & 0x3fff) + 1
            lbn |= struct.unpack_from('<H', header, offset)[0] << 16
            offset += 2
        else:
            raise ValueError('Unsupported ODS-2 retrieval pointer')
        if offset > end or (lbn + count) * 512 > len(disk):
            raise ValueError('Invalid ODS-2 extent')
        data.extend(disk[lbn * 512:(lbn + count) * 512])
    if len(data) < size:
        raise ValueError(f'Incomplete extent map for {name}')
    pos = 0
    lines = []
    while pos < size:
        if pos + 2 > size:
            raise ValueError('Truncated RMS record length')
        length = struct.unpack_from('<H', data, pos)[0]
        pos += 2
        if length > 512 or pos + length > size:
            raise ValueError(f'Invalid record in {name}')
        lines.append(bytes(data[pos:pos + length]))
        pos += length + length % 2
    return b'\n'.join(lines) + b'\n'


def verify(uld, listing):
    lines = uld.split(b'\n')
    if b'CVAX2.ULD' not in lines[0] or b'MICRO2' not in lines[0]:
        raise ValueError('Invalid ULD identification')
    if lines[1:3] != [b';RADIX 16', b';RTOL'] or lines[-2:] != [b'END', b'']:
        raise ValueError('Invalid ULD header or terminator')
    # Keep all twelve hex digits. The declared intermediate width is 45
    # bits, but MICRO2 emits additional high bits in the dump and listing.
    entries = re.findall(rb'^\[([0-9A-F]{3})\]=([0-9A-F]{12})$', uld, re.M)
    shown = re.findall(rb'^U ([0-9A-F]{3}), ([0-9A-F]{4},[0-9A-F]{4},[0-9A-F]{4})\t;', listing, re.M)
    if entries != [(addr, bits.replace(b',', b'')) for addr, bits in shown]:
        raise ValueError('ULD and MCR disagree')
    if len(entries) != 1590 or any(int(a, 16) != i for i, (a, _) in enumerate(entries)):
        raise ValueError('Invalid logical microaddresses or word widths')
    for kind in (b'warnings', b'errors'):
        for n in (b'1', b'2'):
            if not re.search(b'Pass ' + n + b' ' + kind + rb':\s+0\b', listing):
                raise ValueError('Missing clean MICRO2 summary')
    digest = hashlib.sha256(uld.partition(b'\n')[2]).hexdigest()
    if digest != ULD_DIGEST:
        raise ValueError('ULD differs from reference run after timestamp removal')
    # CALLOC1 reads placement directives from listing comments, outside the ULD.
    annotations = [line for line in listing.split(b'\n') if b';=' in line]
    if hashlib.sha256(b'\n'.join(annotations)).hexdigest() != ANNOTATION_DIGEST:
        raise ValueError('MCR placement annotations differ from the reference assembly')
    return dict(stage='MICRO2 before CALLOC', annotation_lines=len(annotations), words=len(entries), uld_record_bits=48, declared_width=45,
                uld_body_sha256=digest, physical_addresses=False)


def assemble(simulator, system_disk, fetch=False):
    files, names = inputs(fetch)
    OUTPUT.mkdir(parents=True, exist_ok=True)
    # Refuse to reuse files from an earlier assembly in a supplied system image.
    with system_disk.open('rb') as disk, mmap.mmap(disk.fileno(), 0, access=mmap.ACCESS_READ) as image:
        if any(image.find(name) >= 0 for name in (b'CVAX2.ULD;1 ', b'CVAX2.MCR;1 ')):
            raise ValueError('Use a clean VMS development disk without existing CVAX2 files')
    with tempfile.TemporaryDirectory(dir=OUTPUT) as scratch:
        work = Path(scratch)
        shutil.copyfile(system_disk, work / 'system.dsk')
        shutil.copyfile(HERE / 'sim.ini', work / 'sim.ini')
        exe = files['micro2.exe']
        write_tape(work / 'exe.tap', (exe[i:i+512] for i in range(0, len(exe), 512)), 512)
        write_tape(work / 'src.tap', (line for n in names for line in files[n].splitlines()), 128)
        log = OUTPUT / 'micro2.log'
        with log.open('wb') as output:
            proc = subprocess.run(['expect', str(HERE / 'assemble.exp'), str(simulator.resolve())],
                                  cwd=work, stdout=output, stderr=subprocess.STDOUT, timeout=360)
        if proc.returncode or b'%MICRO2-S-NORMAL' not in log.read_bytes():
            raise ValueError(f'VMS assembly failed, see {log}')
        with (work / 'system.dsk').open('rb') as disk, mmap.mmap(disk.fileno(), 0, access=mmap.ACCESS_READ) as image:
            uld = records(image, 'CVAX2.ULD')
            listing = records(image, 'CVAX2.MCR')
        result = verify(uld, listing)
        result['modules'] = names
        result['assembler'] = 'MICRO2 1Q(01)'
        result['source_records'] = sum(len(files[name].splitlines()) for name in names)
        result['source_manifest_sha256'] = hashlib.sha256((HERE / 'inputs.tsv').read_bytes()).hexdigest()
        (OUTPUT / 'cvax2.uld').write_bytes(uld)
        (OUTPUT / 'cvax2.mcr').write_bytes(listing)
        (OUTPUT / 'assembly.json').write_text(json.dumps(result, indent=2) + '\n')
        return result
