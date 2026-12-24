"""Install the pinned MS750 bootstrap PROM sets in CMI longword order."""
import hashlib
import json
from pathlib import Path
from urllib.request import urlopen

ROOT = Path(__file__).resolve().parents[2]
CACHE = ROOT/'downloads/ka750/bootrom'


def install(project, fetch=False):
    spec = json.loads((ROOT/'firmware/ka750-boot-rom.json').read_text())
    words = []
    for name in ('later', 'early'):
        image = spec['images'][name]
        path = CACHE/image['filename']
        if path.exists():
            data = path.read_bytes()
        elif fetch:
            url = f"https://raw.githubusercontent.com/simh/simh/{spec['commit']}/VAX/{path.name}"
            with urlopen(url, timeout=60) as response:
                data = response.read(spec['bytes_per_set']+1)
        else:
            raise ValueError(f'Missing MS750 boot ROM {path}; use --fetch')
        if len(data) != spec['bytes_per_set'] or hashlib.sha256(data).hexdigest() != image['sha256']:
            raise ValueError(f'MS750 boot ROM verification failed: {name}')
        if not path.exists():
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_bytes(data)
        words.extend(int.from_bytes(data[index:index+4], 'little') for index in range(0,len(data),4))
    (project/'rom/ka750_boot.hex').write_text(''.join(f'{word:08x}\n' for word in words))
    return spec
