"""Original TU58 diagnostic 00B: IPR0 operational test on the actual DPM."""
import argparse
from pathlib import Path
from run_scratchpad_diagnostic import run

ROOT=Path(__file__).resolve().parents[1]

if __name__=='__main__':
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--no-faults',action='store_true')
    args=parser.parse_args()
    run(ROOT/'reports/diagnostics/ipr0-operational',faults=not args.no_faults,number=11)
