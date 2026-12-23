"""Fetch and verify the original KC750 RDM ROM; no firmware execution."""
import argparse
import json
from pathlib import Path
import sys
from urllib.request import Request, urlopen

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT))
from tools.microcode.rdm_rom import CACHE, manifest, verify


def run(fetch=False):
    folder = ROOT / 'reports/firmware'
    folder.mkdir(parents=True, exist_ok=True)
    report = folder / 'rdm-rom.json'
    report.write_text(json.dumps({'status': 'incomplete'}) + '\n')
    spec = manifest()
    CACHE.mkdir(parents=True, exist_ok=True)
    source = CACHE / 'RDM.hex'
    if not source.exists():
        if not fetch:
            raise ValueError('Missing RDM ROM; run scripts/inspect_rdm_rom.py --fetch')
        request = Request(spec['source_url'], headers={'User-Agent': 'mister-vax ROM verification'})
        with urlopen(request, timeout=45) as response:
            data = response.read(65537)
        verify(data, spec)
        source.write_bytes(data)
    image = verify(source.read_bytes(), spec)
    (CACHE / 'RDM.bin').write_bytes(image)
    # readmemh-friendly bytes, preserving the original address order.
    (CACHE / 'RDM.mem').write_text(''.join(f'{byte:02x}\n' for byte in image))
    result = {**spec, 'status': 'verified', 'startup_checksum': 0,
              'firmware_execution': False, 'rdm_cold_boot': False}
    report.write_text(json.dumps(result, indent=2) + '\n')
    print('PASS: original RDM ROM, 8192 bytes, complete Intel HEX coverage, startup checksum zero')
    return result


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--fetch', action='store_true')
    run(parser.parse_args().fetch)
