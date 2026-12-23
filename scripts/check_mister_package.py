"""Replay a packaged image's RDM files through the exact generated emu RTL."""
import argparse
import hashlib
import json
from pathlib import Path
import subprocess
import sys
import zipfile
ROOT=Path(__file__).resolve().parents[1]
sys.path[:0]=[str(ROOT/'scripts'),str(ROOT)]
import build_mister as builder


def run(archive,fit_report):
    archive_sha=hashlib.sha256(Path(archive).read_bytes()).hexdigest()
    report=ROOT/'reports/mister/package-replay';report.mkdir(parents=True,exist_ok=True)
    # Package entries are constrained to one regular-file root before extraction.
    with zipfile.ZipFile(archive) as zipped:
        roots=set()
        if len(zipped.namelist())!=len(set(zipped.namelist())):raise ValueError('Duplicate archive path')
        for item in zipped.infolist():
            path=Path(item.filename)
            if path.is_absolute() or '..' in path.parts or not path.parts:
                raise ValueError('Unsafe package path')
            if item.external_attr>>16 & 0o170000 not in (0,0o100000):
                raise ValueError('Package contains a non-regular file')
            roots.add(path.parts[0])
        if len(roots)!=1:raise ValueError('Expected one package root')
        prefix=next(iter(roots))+'/'
        checked=set()
        for line in zipped.read(prefix+'CHECKSUMS.sha256').decode().splitlines():
            sha,name=line.split('  ',1)
            if hashlib.sha256(zipped.read(prefix+name)).hexdigest()!=sha:
                raise ValueError('Package checksum mismatch: '+name)
            checked.add(prefix+name)
        if checked!={p for p in zipped.namelist() if p!=prefix+'CHECKSUMS.sha256'}:
            raise ValueError('Incomplete package checksum coverage')
        zipped.extractall(report)
    package=report/roots.pop()
    expected=json.loads((Path(fit_report)/'inputs.json').read_text())
    builder.PROJECT=ROOT/'build/package-replay'
    builder.prepare_project(fetch=True,clocked_memory=True,clocked_state=True,report=report)
    current=json.loads((report/'inputs.json').read_text())
    for key in ('generated_source_sha256','configuration_sha256','rom','clocked_state_mapping','clocked_memory_mapping'):
        if current[key]!=expected[key]:raise ValueError('Replay RTL differs from fitted image: '+key)
    sources=[str(builder.PROJECT/p) for p in current['source_files']]
    exe=report/'package.vvp'
    compiled=subprocess.run(['iverilog','-g2012','-DKA750_ROM','-I',str(builder.PROJECT/'vax/inc'),
        '-I',str(builder.PROJECT),'-I',str(ROOT/'tests/ka750'),'-s','mister_package_tb','-o',str(exe),
        str(ROOT/'tests/ka750/mister_package_tb.sv')]+sources,capture_output=True,text=True,timeout=60)
    (report/'compile.log').write_text(compiled.stdout+compiled.stderr);compiled.check_returncode()
    result=subprocess.run(['vvp',str(exe),'+package='+str(package.resolve())],cwd=builder.PROJECT,
        capture_output=True,text=True,timeout=1200)
    (report/'replay.log').write_text(result.stdout+result.stderr);print(result.stdout);result.check_returncode()
    if hashlib.sha256(Path(archive).read_bytes()).hexdigest()!=archive_sha:
        raise ValueError('Archive changed during replay')
    (report/'result.json').write_text(json.dumps({'status':'passed','image_revision':expected['source_revision'],
        'scope':'Actual emu byte downloader and packaged programs; HPS/PLL stimulus stubs; not physical hardware testing',
        'visible_comparisons':54,'source_hashes_match_fit':True,
        'archive_sha256':archive_sha},indent=2)+'\n')


if __name__=='__main__':
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--archive',type=Path,required=True)
    parser.add_argument('--fit-report',type=Path,required=True)
    args=parser.parse_args();run(args.archive,args.fit_report)
