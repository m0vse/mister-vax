"""Exercise every ROM output bit for area and synthesis checks only."""
import hashlib
import sys
from pathlib import Path
from split_store import split


def generate(path):
    with path.open('w') as f:
        for address in range(6144):
            seed = ('KA750-%d' % address).encode()
            print(hashlib.sha256(seed).hexdigest()[:20], file=f)
    split(path)


if __name__ == '__main__':
    generate(Path(sys.argv[1]))
