"""Fetch hash-pinned source media, extract diagnostics and check PCS parity."""
import argparse
import json
from pathlib import Path
import sys
import time
from urllib.error import URLError
from urllib.request import Request,urlopen
ROOT=Path(__file__).resolve().parents[1]
sys.path.insert(0,str(ROOT))
from tools.microcode.media import ods_file,rt11_files,pcs_image,sha256

parser=argparse.ArgumentParser()
parser.add_argument('--fetch',action='store_true')
args=parser.parse_args()
cache=ROOT/'downloads/tu58';cache.mkdir(parents=True,exist_ok=True)
reports=ROOT/'reports/firmware';reports.mkdir(parents=True,exist_ok=True)
results=[]
for entry in json.loads((ROOT/'firmware/media.json').read_text()):
    path=cache/(entry['id']+'.TAP')
    if not path.exists():
        if not args.fetch:raise SystemExit(f'Missing {path}; rerun with --fetch')
        for attempt in range(3):
            try:
                request=Request(entry['url'],headers={'User-Agent':'mister-vax firmware inspection'})
                with urlopen(request,timeout=45) as response:
                    data=response.read(262145)
                if len(data)!=262144 or sha256(data)!=entry['sha256']:
                    raise ValueError(f"Invalid media {entry['id']}: {len(data)} bytes, sha256={sha256(data)}")
                break
            except (URLError, OSError, ValueError) as error:
                if attempt==2:
                    raise
                print(f"Media download attempt {attempt+1} failed: {error}; retrying",flush=True)
                time.sleep(attempt+1)
        path.write_bytes(data)
    data=path.read_bytes()
    if sha256(data)!=entry['sha256']:raise ValueError('Media hash mismatch: '+str(path))
    result={**entry,'bytes':len(data)}
    folder=reports/entry['id'];folder.mkdir(exist_ok=True)
    if entry['format']=='rt11':
        files=rt11_files(data)
        for content,meta in files:
            if '/' in meta['name'] or '\\' in meta['name']:raise ValueError('Unsafe filename')
            (folder/meta['name']).write_bytes(content)
        result['files']=[meta for _,meta in files]
    else:
        content,meta=ods_file(data,'PCS750.BIN')
        if meta['sha256']!='25aa985e6c7c68dddbe03a1179c9f3033cd6fcd298ea9c34e24f76c7e1be0542':
            raise ValueError('Unexpected DEC PCS750.BIN payload')
        words,validation=pcs_image(content)
        (folder/'PCS750.BIN').write_bytes(content)
        (folder/'pcs-load.hex').write_text(''.join(f'{byte:02x}\n' for byte in content))
        (folder/'pcs-store.hex').write_text(''.join(f'{w:020x}\n' for w in words))
        result['file']=meta;result['validation']=validation
    results.append(result)
    print(entry['id']+': hash checked, extracted'+(' and all 1024 PCS words pass parity' if entry['format']=='ods2' else ' diagnostic catalog'))
summary={'scope':'Original media and PCS patch verification only; base ROM is checked separately by inspect_rom.py; complete CPU self-test is not run here',
         'media':results,'full_base_rom_verified':False,'cpu_selftest':'not run'}
(reports/'media.json').write_text(json.dumps(summary,indent=2)+'\n')
