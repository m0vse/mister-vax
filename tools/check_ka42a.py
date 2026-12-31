"""Verify the KA42-A firmware and boot media for the POWERUP testbench."""
import argparse
import csv
import gzip
import hashlib
import io
import tarfile
from pathlib import Path
from urllib.request import urlopen

from machine import ROOT, profile


def scsi_image(data, generic=None):
    """Retain the VAX bootstrap and boot.vax at their original offsets."""
    with tarfile.open(fileobj=io.BytesIO(data[8192:]), mode='r:') as archive:
        member = archive.getmember('netbsd.gz')
        kernel = gzip.decompress(generic or archive.extractfile(member).read())
    # libsa/ustarfs.c assumes floppy geometry without an octal volume size.
    sectors = 8192
    out = bytearray(data[:8192 + member.offset])
    for name, content in [(f'USTAR.volsize.{sectors:o}', b''), ('netbsd', kernel)]:
        header = tarfile.TarInfo(name)
        header.size = len(content)
        out.extend(header.tobuf(tarfile.USTAR_FORMAT))
        out.extend(content)
        out.extend(bytes(-len(content) % 512))
    if len(out) + 1024 > sectors * 512:
        raise ValueError('kernel exceeds SCSI image capacity')
    return out.ljust(sectors * 512, b'\0')


def check_image(name, args, parser):
    path = ROOT / 'build' / 'ka42a' / name
    with (ROOT / 'docs/cvax-references.tsv').open() as stream:
        row, = (r for r in csv.DictReader(stream, delimiter='\t') if r['file'] == name)
    if path.exists():
        data = path.read_bytes()
    elif args.fetch:
        with urlopen(row['url'], timeout=30) as response:
            data = response.read(int(row['bytes']) + 1)
    else:
        parser.error(f'Missing {path}. Run python3 -B tools/check_ka42a.py --fetch' + (' --rzrz' if args.rzrz else ' --gpx' if args.gpx else ' --spx' if args.spx else ' --generic' if args.generic else ' --bootfs' if args.bootfs else ''))
    if len(data) != int(row['bytes']) or hashlib.sha256(data).hexdigest() != row['sha256']:
        parser.error(f'Incorrect image for {path}')
    if not path.exists():
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_bytes(data)
    print(f'PASS {name} SHA-256 {row["sha256"]}')
    return data


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--fetch', action='store_true', help='Download the selected input if missing')
    group = parser.add_mutually_exclusive_group()
    group.add_argument('--bootfs', action='store_true', help='Prepare the NetBSD/vax SCSI boot disk')
    group.add_argument('--rzrz', action='store_true', help='Check the dual SCSI option ROM')
    group.add_argument('--spx', action='store_true', help='Check the SPGFX option ROM')
    group.add_argument('--gpx', action='store_true', help='Check the GPX 8PLN option ROM')
    group.add_argument('--generic', action='store_true', help='Use GENERIC with the monochrome console font')
    args = parser.parse_args()
    if args.spx:
        check_image('ka4xx_spx.bin', args, parser)
        return
    if args.gpx:
        check_image('ka4xx_8pln.bin', args, parser)
        return
    if not (args.bootfs or args.generic):
        name = 'ka420_rzrz.bin' if args.rzrz else profile('vaxstation-3100-m30')['firmware']
        check_image(name, args, parser)
        return
    bootfs = check_image('netbsd95.fs', args, parser)
    generic = check_image('netbsd-GENERIC.gz', args, parser) if args.generic else None
    disk = ROOT / 'build' / 'ka42a' / ('generic.fs' if args.generic else 'ka42.fs')
    image = scsi_image(bootfs, generic)
    if disk.exists() and disk.read_bytes() != image:
        parser.error(f'Unexpected content in {disk}, move it before regenerating')
    if not disk.exists():
        disk.write_bytes(image)


if __name__ == '__main__':
    main()
