"""Fetch pinned upstream ROMs, verify all parity and known fragment words."""
import argparse
import json
from pathlib import Path
import sys
from urllib.request import Request, urlopen
ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0,str(ROOT))
from tools.microcode.rom import CACHE, manifest, verify


def run(fetch=False):
    spec=manifest();CACHE.mkdir(parents=True,exist_ok=True)
    rows={};images={}
    for kind,entry in spec['images'].items():
        path=CACHE/entry['filename']
        if not path.exists():
            if not fetch:raise ValueError('Missing ROM; run scripts/inspect_rom.py --fetch')
            url=f"https://raw.githubusercontent.com/peterbjornx/comet-rtl/{spec['upstream_commit']}/rom/{entry['filename']}"
            with urlopen(Request(url,headers={'User-Agent':'mister-vax ROM verification'}),timeout=45) as response:
                data=response.read(200000)
            verify(data,kind)
            path.write_bytes(data)
        images[kind],rows[kind]=verify(path.read_bytes(),kind)
    changed=[f'{i:04x}' for i,(a,b) in enumerate(zip(images['unmodified'],images['working'])) if a!=b]
    if changed!=spec['working_image_changed_addresses']:
        raise ValueError('Unexpected differences between upstream ROM images')
    report={'status':'verified','upstream_commit':spec['upstream_commit'],'images':rows,
            'working_image_changed_addresses':changed,'execution_image':'unmodified'}
    folder=ROOT/'reports/firmware';folder.mkdir(parents=True,exist_ok=True)
    (folder/'ka750-rom.json').write_text(json.dumps(report,indent=2)+'\n')
    print('PASS: unmodified KA750 ROM, 6144 words, 12 scan matches, sole parity exception 17FD; working image has 3 changes')
    return report


if __name__=='__main__':
    parser=argparse.ArgumentParser(description=__doc__);parser.add_argument('--fetch',action='store_true')
    run(parser.parse_args().fetch)
