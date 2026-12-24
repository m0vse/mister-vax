"""Combine artifacts only when all parallel jobs prepared identical inputs."""
import argparse
from pathlib import Path
import shutil

FIT = 'mister-quartus-raw'
DIAGNOSTICS = 'mister-fpga-diagnostics'
REGRESSIONS = ('mister-regression-integration', 'mister-regression-rom-console', 'mister-regression-db0',
               'mister-regression-rdm', 'mister-regression-tape1', 'mister-regression-native-dpm-0',
               'mister-regression-native-dpm-1', 'mister-regression-native-dpm-2',
               'mister-regression-native-mic-0', 'mister-regression-native-mic-1')


def merge(source, output):
    root = Path(source)
    output = Path(output)
    reference = (root/FIT/'inputs.json').read_bytes()
    for name in (DIAGNOSTICS, *REGRESSIONS):
        if (root/name/'inputs.json').read_bytes() != reference:
            raise ValueError(f'Prepared inputs differ: {name}')
    for name in (FIT, *REGRESSIONS):
        for path in sorted((root/name).rglob('*')):
            if not path.is_file():
                continue
            destination = output/path.relative_to(root/name)
            if destination.exists():
                if destination.read_bytes() != path.read_bytes():
                    raise ValueError(f'Conflicting evidence: {destination}')
                continue
            destination.parent.mkdir(parents=True, exist_ok=True)
            shutil.copy2(path, destination)


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('source')
    parser.add_argument('output')
    args = parser.parse_args()
    merge(args.source, args.output)
