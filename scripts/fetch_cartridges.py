"""Fetch and verify preserved diagnostic/console TU58 cartridges; never execute them."""
import argparse
import hashlib
import json
from pathlib import Path
import time
from urllib.request import Request, urlopen
ROOT=Path(__file__).resolve().parents[1]


def run(fetch=False):
    spec=json.loads((ROOT/'firmware/cartridges.json').read_text())
    folder=ROOT/'downloads/cartridges';folder.mkdir(parents=True,exist_ok=True)
    for entry in spec['cartridges']:
        name=entry['file']
        if Path(name).name!=name:raise ValueError('Unsafe cartridge filename')
        path=folder/name
        if not path.exists():
            if not fetch:raise ValueError('Missing cartridge '+name+'; rerun with --fetch')
            for attempt in range(3):
                try:
                    with urlopen(Request(entry['url'],headers={'User-Agent':'mister-vax cartridge preservation'}),timeout=45)as response:
                        data=response.read(entry['bytes']+1)
                    if len(data)!=entry['bytes'] or hashlib.sha256(data).hexdigest()!=entry['sha256']:
                        raise ValueError('Downloaded cartridge hash/length mismatch: '+name)
                    break
                except OSError:
                    if attempt==2:raise
                    time.sleep(attempt+1)
            path.write_bytes(data)
        data=path.read_bytes()
        if len(data)!=entry['bytes'] or hashlib.sha256(data).hexdigest()!=entry['sha256']:
            raise ValueError('Cached cartridge hash/length mismatch: '+name)
    print(f"PASS: {len(spec['cartridges'])} preserved cartridges hash verified")
    return spec


if __name__=='__main__':
    parser=argparse.ArgumentParser(description=__doc__);parser.add_argument('--fetch',action='store_true')
    run(parser.parse_args().fetch)
