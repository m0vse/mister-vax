"""Verify the original KA42-A ROM for the POWERUP testbench."""
import argparse
import csv
import hashlib
from pathlib import Path
from urllib.request import urlopen

from machine import ROOT, profile


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--fetch', action='store_true', help='Download a missing ROM from the pinned SIMH revision')
    args = parser.parse_args()
    name = profile('vaxstation-3100-m30')['firmware']
    path = ROOT / 'build' / 'ka42a' / name
    with (ROOT / 'docs/cvax-references.tsv').open() as stream:
        row, = (r for r in csv.DictReader(stream, delimiter='\t') if r['file'] == name)
    if path.exists():
        data = path.read_bytes()
    elif args.fetch:
        with urlopen(row['url'], timeout=30) as response:
            data = response.read(int(row['bytes']) + 1)
    else:
        parser.error(f'Missing {path}. Run python3 -B tools/check_ka42a.py --fetch')
    if len(data) != int(row['bytes']) or hashlib.sha256(data).hexdigest() != row['sha256']:
        parser.error(f'Incorrect KA42-A ROM for {path}')
    if not path.exists():
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_bytes(data)
    print(f'PASS {name} SHA-256 {row["sha256"]}')


if __name__ == '__main__':
    main()
