"""Stage verified MiSTer files from the repository root into a fresh directory."""
import argparse
import hashlib
import json
from pathlib import Path
import re
import shutil
import time
import zipfile


def package(tag, rbf, tap, out):
    if not re.fullmatch(r'v\d+\.\d+\.\d+', tag) or not re.fullmatch(r'VAX750_\d{8}\.rbf', rbf.name):
        raise ValueError('Expected vX.Y.Z and VAX750_YYYYMMDD.rbf')
    out.mkdir()
    base = f'https://github.com/m0vse/mister-vax/releases/download/{tag}/'
    folders = ['_Computer', 'Scripts', 'games', 'games/VAX750',
               'games/VAX750/Disks', 'games/VAX750/Cartridges',
               'games/VAX750/Cartridges/console', 'games/VAX750/Cartridges/diagnostics']
    files = {'_Computer/' + rbf.name: rbf, 'Scripts/ka750-tap': tap}
    for suffix in ('ssh.sh', 'net.sh', 'autonet.py', 'diag.sh', 'paste.py'):
        name = 'ka750-' + suffix
        files['Scripts/' + name] = Path('mister') / name
    db = dict(v=1, db_id='vax', timestamp=int(time.time()), files={},
              folders={folder: {} for folder in folders})
    with zipfile.ZipFile(out / f'VAX750-{tag}.zip', 'w', zipfile.ZIP_DEFLATED) as z:
        for folder in folders:
            z.writestr(folder + '/', b'')
        for dest, src in files.items():
            data = src.read_bytes()
            if not data:
                raise ValueError(src)
            asset = out / Path(dest).name
            asset.write_bytes(data)
            asset.chmod(0o755 if dest.startswith('Scripts/') else 0o644)
            z.write(asset, dest)
            entry = dict(size=len(data), hash=hashlib.md5(data).hexdigest(), url=base + asset.name)
            if src == rbf:
                entry['tangle'] = ['vax750_core']
            db['files'][dest] = entry
    with zipfile.ZipFile(out / 'vax.json.zip', 'w', zipfile.ZIP_DEFLATED) as z:
        z.writestr('vax.json', json.dumps(db, indent=2))
    shutil.copy('release/downloader_vax.ini', out)


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('tag')
    for arg in ('rbf', 'tap', 'out'):
        parser.add_argument(arg, type=Path)
    package(**vars(parser.parse_args()))
