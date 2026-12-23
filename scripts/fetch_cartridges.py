"""Fetch and verify preserved diagnostic/console TU58 cartridges; never execute them."""
import argparse
import hashlib
import json
from pathlib import Path
import time
import io
import zipfile
from urllib.request import Request, urlopen
ROOT=Path(__file__).resolve().parents[1]


def fetch_bundle(spec, folder):
    bundle=json.loads((ROOT/'firmware/cartridge-bundle.json').read_text())
    with urlopen(Request(bundle['url'],headers={'User-Agent':'mister-vax verified build inputs'}),timeout=60)as response:
        data=response.read(bundle['bytes']+1)
    if len(data)!=bundle['bytes'] or hashlib.sha256(data).hexdigest()!=bundle['sha256']:
        raise ValueError('Cartridge bundle hash/length mismatch')
    with zipfile.ZipFile(io.BytesIO(data))as archive:
        expected={entry['file']for entry in spec['cartridges']}|{'sources.json'}
        if len(archive.namelist())!=len(expected) or set(archive.namelist())!=expected:
            raise ValueError('Unexpected cartridge bundle entries')
        if json.loads(archive.read('sources.json'))!=spec:
            raise ValueError('Bundle source catalog differs from pinned catalog')
        for entry in spec['cartridges']:
            if Path(entry['file']).name!=entry['file']:raise ValueError('Unsafe cartridge filename')
            image=archive.read(entry['file'])
            if len(image)!=entry['bytes'] or hashlib.sha256(image).hexdigest()!=entry['sha256']:
                raise ValueError('Bundled cartridge hash/length mismatch')
            (folder/entry['file']).write_bytes(image)


def run(fetch=False, seed_primary=False):
    spec=json.loads((ROOT/'firmware/cartridges.json').read_text())
    folder=ROOT/'downloads/cartridges';folder.mkdir(parents=True,exist_ok=True)
    if fetch and any(not(folder/entry['file']).exists()for entry in spec['cartridges']):
        fetch_bundle(spec,folder)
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
    if seed_primary:
        primary=ROOT/'downloads/tu58';primary.mkdir(parents=True,exist_ok=True)
        for entry in json.loads((ROOT/'firmware/media.json').read_text()):
            data=(folder/(entry['id']+'.TAP')).read_bytes()
            if hashlib.sha256(data).hexdigest()!=entry['sha256']:raise ValueError('Primary cartridge hash differs')
            path=primary/(entry['id']+'.TAP')
            if not path.exists():path.write_bytes(data)
    print(f"PASS: {len(spec['cartridges'])} preserved cartridges hash verified")
    return spec


if __name__=='__main__':
    parser=argparse.ArgumentParser(description=__doc__);parser.add_argument('--fetch',action='store_true')
    parser.add_argument('--seed-primary',action='store_true')
    args=parser.parse_args();run(args.fetch,args.seed_primary)
