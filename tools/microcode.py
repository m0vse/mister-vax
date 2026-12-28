"""Assemble or verify the microcode for a machine profile."""
import argparse
import os
from pathlib import Path
import subprocess
import sys

from machine import ROOT, profile

sys.path.insert(0, str(ROOT))
from cpus.cvax.assemble import OUTPUT, assemble
from cpus.cvax.calloc import build


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--model', required=True)
    parser.add_argument('--simh', type=Path, default=os.getenv('CVAX_SIMH'), help='SIMH vax750 executable')
    parser.add_argument('--vms-disk', type=Path, default=os.getenv('CVAX_VMS_DISK'), help='VMS 4.7 RD54 development image')
    mode = parser.add_mutually_exclusive_group()
    mode.add_argument('--fetch', action='store_true', help='Fetch missing pinned MICRO2 inputs')
    mode.add_argument('--verify-only', action='store_true', help='Verify existing outputs without running VMS')
    mode.add_argument('--allocate-only', action='store_true', help='Place existing MICRO2 outputs')
    args = parser.parse_args()
    try:
        config = profile(args.model)
        if config['cpu'] != 'cvax':
            parser.error('This assembler supports the CVAX family only')
        if not (args.verify_only or args.allocate_only):
            simulator = args.simh or OUTPUT / 'host/vax750'
            system = args.vms_disk or OUTPUT / 'host/system.dsk'
            if not simulator.is_file() or not system.is_file():
                parser.error('Supply --simh and --vms-disk (see docs/cvax.md) or use --verify-only')
            assemble(simulator, system, args.fetch)
        result = build(args.verify_only)
    except (OSError, ValueError, subprocess.TimeoutExpired) as error:
        parser.error(str(error))
    print(f"{args.model}: PASS {result['words']} CVAX instructions in {result['slots']} x 41-bit control store")


if __name__ == '__main__':
    main()
