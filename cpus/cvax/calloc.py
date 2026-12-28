"""Allocate MICRO2 CVAX2 listings and encode the CVAX control store."""
from collections import Counter, defaultdict
import hashlib
import json
import re

from .assemble import OUTPUT, verify

SLOTS = (*range(0x620), *range(0x7e0, 0x800))
VALID = frozenset(SLOTS)
BIT_ORDER = (0, 1, 18, 16, 15, 14, 13, 17, *range(2, 13), *range(19, 41))


def alignment(pattern, names, absolute):
    """Return possible addresses per member, preserving empty dispatch slots."""
    zeros = [1 << i for i, c in enumerate(reversed(pattern)) if c == '0']
    mask = int(pattern.replace('*', '0'), 2)
    fixed = int(''.join('0' if c == '*' else '1' for c in pattern), 2)
    if len(pattern) > 7 or len(names) > 2**len(zeros):
        raise ValueError(f'Unsupported ALIGNLIST {pattern} {names}')
    bases = [a for a in SLOTS if a & fixed == mask and (absolute is None or a == absolute)]
    for index, name in enumerate(names):
        if name:
            offset = sum(bit for i, bit in enumerate(zeros) if index & (1 << i))
            yield name, offset, {a + offset for a in bases}


def parse(listing, count):
    """Read the subset of CALLOC1 annotations used in the pinned CVAX2."""
    labels, lists, pins = {}, [], []
    pc, absolute, pending = 0, None, ''
    for line in listing.decode('latin1').upper().split('\n'):
        record = re.match(r'^(U [0-9A-F]{3}, [0-9A-F,]+)?\s*;\d+\s+(.*)', line)
        if not record:
            continue
        source = record[2].strip()
        label = re.match(r'([A-Z0-9._%$]+):', source)
        if label:
            name = label[1]
            if name in labels:
                raise ValueError(f'Duplicate label {name}')
            labels[name] = pc
        if ';=' in source:
            note = source.split(';=', 1)[1].split(';')[0].strip()
            pending += note
            if '(' in pending and ')' not in pending:
                continue
            note, pending = pending, ''
            if re.fullmatch(r'AT\s+[0-9A-F]+', note):
                absolute = int(note.split()[1], 16)
            elif match := re.fullmatch(r'ALIGNLIST\s+([01*]+)\s*\((.*)\)', note):
                names = [x.strip() for x in match[2].split(',')]
                lists.append(list(alignment(match[1], names, absolute)))
                absolute = None
            elif not note.startswith(('BEGIN ', 'END ')):
                raise ValueError(f'Unknown directive {note}')
        if record[1]:
            if absolute is not None:
                pins.append((pc, absolute))
                absolute = None
            pc += 1
    if pending or absolute is not None or pc != count:
        raise ValueError(f'Incomplete placement listing at {pc}')
    return labels, lists, pins


def sequence(word):
    code = word >> 11 & 63
    if code in (0, 16, 36, 40):
        return {0: 'jump', 16: 'call', 36: 'return', 40: 'decode'}[code]
    if 42 <= code <= 62 and code != 52:
        return 'local'
    raise ValueError(f'Unknown sequence code {code}')


def components(edges):
    """Find connected components with signed offsets from their first member."""
    seen = set()
    for root in sorted(edges):
        if root in seen:
            continue
        offsets = {root: 0}
        todo = [root]
        while todo:
            source = todo.pop()
            for dest, delta in edges[source]:
                value = offsets[source] + delta
                if dest not in offsets:
                    offsets[dest] = value
                    todo.append(dest)
                elif offsets[dest] != value:
                    raise ValueError('Conflicting relative placement')
        seen.update(offsets)
        yield offsets


def groups(words, labels, lists, pins):
    # Relative sets have fixed internal spacing. Page groups link those sets
    # through the seven-bit conditional branches and case dispatches.
    relative = {i: [] for i in range(len(words))}
    allowed = defaultdict(lambda: set(SLOTS))

    def link(i, j, delta):
        relative[i].append((j, delta))
        relative[j].append((i, -delta))

    for pc, address in pins:
        allowed[pc].intersection_update([address])
    for members in lists:
        first, start, _ = members[0]
        for name, offset, locations in members:
            allowed[labels[name]].intersection_update(locations)
            link(labels[first], labels[name], offset - start)
    for pc, word in enumerate(words):
        if sequence(word) == 'call':
            link(pc, pc + 1, 1)

    sets, roots = {}, {}
    single = defaultdict(list)
    for base in SLOTS:
        single[base >> 7].append((base, 1 << (base & 127)))
    for offsets in components(relative):
        root = next(iter(offsets))
        for i in offsets:
            roots[i] = root
        if len(offsets) == 1 and root not in allowed:
            sets[root] = offsets, single
            continue
        if len(set(offsets.values())) != len(offsets):
            raise ValueError("Overlapping relative addresses")
        choices = defaultdict(list)
        low, high = min(offsets.values()), max(offsets.values())
        for base in SLOTS:
            if (base + low) >> 7 != (base + high) >> 7:
                continue
            if all(base + d in allowed.get(i, VALID) for i, d in offsets.items()):
                bits = sum(1 << ((base + d) & 127) for d in offsets.values())
                choices[base >> 7].append((base, bits))
        if not choices:
            raise ValueError(f'No slots for {offsets}')
        sets[root] = offsets, choices
    pages = {root: [] for root in sets}
    for pc, word in enumerate(words):
        if sequence(word) == 'local':
            a, b = roots[pc], roots[word & 2047]
            pages[a].append((b, 0))
            pages[b].append((a, 0))
    for group in components(pages):
        yield [sets[key] for key in group]


def allocate(words, labels, lists, pins):
    """Deterministic first fit, most constrained groups first."""
    tasks = []
    for group in groups(words, labels, lists, pins):
        pages = sorted(set.intersection(*(set(c) for _, c in group)))
        size = sum(len(offsets) for offsets, _ in group)
        tasks.append((pages, size, group))
    tasks.sort(key=lambda t: (len(t[0]), -t[1]))
    # Reserve every fixed dispatch before fitting flexible neighbours.
    used = defaultdict(int)
    for pages, _, group in tasks:
        if len(pages) == 1:
            page = pages[0]
            for _, choices in group:
                if len(choices[page]) == 1:
                    if used[page] & choices[page][0][1]:
                        raise ValueError("Conflicting fixed dispatches")
                    used[page] |= choices[page][0][1]
    result = {}
    for pages, size, group in tasks:
        for page in pages:
            taken = used[page]
            placed = {}
            for _, choices in group:
                if len(pages) == 1 and len(choices[page]) == 1:
                    taken &= ~choices[page][0][1]
            for offsets, choices in sorted(group, key=lambda s: (len(s[1][page]), -len(s[0]))):
                for base, mask in choices[page]:
                    if not mask & taken:
                        taken |= mask
                        placed.update((i, base + d) for i, d in offsets.items())
                        break
                else:
                    break
            else:
                used[page] = taken
                result.update(placed)
                break
        else:
            raise ValueError(f'Cannot place group {group[0][0]} of {size} in pages {pages}')
    return [result[i] for i in range(len(words))]


def encode(words, addresses):
    """CALLOC3 fixups. Drop pseudo fields above bit 44 and shrink the label."""
    store = {}
    for pc, word in enumerate(words):
        address = addresses[pc]
        kind = sequence(word)
        data = (word >> 4) & ((1 << 41) - 1)
        if kind in ('jump', 'call'):
            data = (data & ~0x7ff) | addresses[word & 0x7ff]
        elif kind == 'local':
            data = (data & ~127) | (addresses[word & 0x7ff] & 127)
        store[address] = data
    return store


def check(words, addresses, store, labels, lists, pins):
    """Reconstruct branch destinations from MIB fields and physical PCs."""
    if len(store) != len(words) or not VALID.issuperset(store):
        raise ValueError('Duplicate or unimplemented address')
    for pc, fixed in pins:
        if addresses[pc] != fixed:
            raise ValueError(f'AT violation at {pc:03X}')
    for members in lists:
        bases = set()
        for name, offset, locations in members:
            address = addresses[labels[name]]
            if address not in locations:
                raise ValueError(f'Alignment violation at {name}')
            bases.add(address - offset)
        if len(bases) != 1:
            raise ValueError(f'Split ALIGNLIST at {members[0][0]}')
    for pc, address in enumerate(addresses):
        mib, word = store[address], words[pc]
        if mib >> 13 != (word >> 17) & 0xfffffff:
            raise ValueError(f'Data mismatch at {address:03X}')
        seq = mib & 0x1fff
        if seq & 0x1000:
            if seq >> 7 != (word >> 11) & 63:
                raise ValueError('Incorrect BCS field')
            if seq >> 7 in (36, 40):
                if seq & 127:
                    raise ValueError('Unexpected return or decode offset')
                continue
            target = (address & 0x780) | (seq & 127)
        else:
            if seq >> 11 != (word >> 15) & 3:
                raise ValueError('Incorrect jump or call')
            if seq & 0x800 and (address & 127 == 127 or addresses[pc+1] != address+1):
                raise ValueError(f'Invalid CALL return at {address:03X}')
            target = seq & 0x7ff
        if target != addresses[word & 0x7ff]:
            raise ValueError(f'Incorrect branch target at {address:03X}')


def bit_lines(dense):
    """CALLOC4 word lines in ascending order, bit line zero at left."""
    for row in range(200):
        start = 16 * (row // 2) + row % 2
        yield ''.join(str((dense[start + 2 * col] >> bit) & 1)
                      for bit in BIT_ORDER for col in range(8))


def build(verify_only=False):
    uld = (OUTPUT / 'cvax2.uld').read_bytes()
    listing = (OUTPUT / 'cvax2.mcr').read_bytes()
    assembly = verify(uld, listing)
    words = [int(s, 16) for s in re.findall(rb'^\[...\]=([0-9A-F]{12})$', uld, re.M)]
    labels, lists, pins = parse(listing, len(words))
    if len(labels) != 1203 or len(lists) != 314 or len(pins) != 4:
        raise ValueError('Unexpected CVAX2 placement inputs')
    for members in lists:
        if not members or any(name not in labels for name, _, _ in members):
            raise ValueError('Empty or unresolved ALIGNLIST')
    addresses = allocate(words, labels, lists, pins)
    for name, expected in {'POWERUP': 0, 'SPEC.SH.LIT': 0x080, 'IE.COND.BRANCH': 0x100,
                           'INT.MULT.7.STEPS': 0x2a8, 'DIVIDE.15.STEPS': 0x552,
                           'POLY.CLEANUP': 0x7f1, 'IE.IID.STALL': 0x7fe}.items():
        if name not in labels or addresses[labels[name]] != expected:
            raise ValueError(f'Wrong CVAX entry point {name}')
    store = encode(words, addresses)
    check(words, addresses, store, labels, lists, pins)
    symbols = defaultdict(list)
    for name, pc in labels.items():
        symbols[pc].append(name)
    dense = [store.get(a, 0) for a in SLOTS]
    files = {
        'cvax2.u41': '! CVAX2 allocated microinstructions\n' + ''.join(
            f'[{a:03X}]:{store[a]:011X}\n' for a in addresses),
        'cvax2.hex': ''.join(f'{data:011X}\n' for data in dense),
        'cvax2.rows': ''.join(row + '\n' for row in bit_lines(dense)),
        'cvax2.map': 'logical\tphysical\tlabels\n' + ''.join(
            f'{i:03X}\t{a:03X}\t{" ".join(symbols[i])}\n' for i, a in enumerate(addresses)),
    }
    report = dict(allocator='CVAX2 local first fit', uld_body_sha256=assembly['uld_body_sha256'],
                  words=len(words), width=41, slots=len(dense), alignlists=len(lists),
                  sequences=Counter(map(sequence, words)),
                  zero_filled=[f'{a:03X}' for a in SLOTS if a not in store],
                  sha256={k: hashlib.sha256(v.encode()).hexdigest() for k, v in files.items()})
    # Regression baseline for this allocator, not a checksum from DEC.
    if report['sha256']['cvax2.hex'] != 'ab7fe26d23613a45eb47aa31e67d6f3869ff127a7d35110631e6994e46085cfe':
        raise ValueError('CVAX2 ROM differs from the verified local layout')
    files['allocation.json'] = json.dumps(report, indent=2) + '\n'
    for name, content in files.items():
        path = OUTPUT / name
        if verify_only:
            if path.read_bytes() != content.encode():
                raise ValueError(f'Physical image mismatch in {path}')
        else:
            path.write_bytes(content.encode())
    return report
