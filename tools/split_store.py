"""Split dense or @address control-store hex into three 2K bank files."""
import re
import sys
from pathlib import Path


def split(path):
    words = [None] * 6144
    index = 0
    for token in path.read_text().split():
        if re.fullmatch(r'@[0-9a-fA-F]+', token):
            index = int(token[1:], 16)
            continue
        if not re.fullmatch(r'[0-9a-fA-F]{20}', token) or index >= len(words):
            raise ValueError('Invalid control word at %x' % index)
        if words[index] is not None:
            raise ValueError('Duplicate control word at %x' % index)
        words[index] = token
        index += 1
    for bank in range(3):
        with Path(str(path) + '.' + str(bank)).open('w') as f:
            for word in words[bank*2048:(bank+1)*2048]:
                print(word or 'x'*20, file=f)


if __name__ == '__main__':
    split(Path(sys.argv[1]))
