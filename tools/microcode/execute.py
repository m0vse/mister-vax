"""Execute the ECKAA pseudo-op subset used by original ECKAB test 003.

This replaces only the monitor's interpreter, not the hardware under test.
INIT_THE_WORLD has an explicit WBUS-fixture adapter; a complete RDM/8085/CPU
initialization is outside this runner. Unsupported instructions/operands fail.
"""
from .diagnostics import require

PATTERNS = (0xaaaaaaaa, 0x55555555, 0x33333333,
            0x0f0f0f0f, 0x00ff00ff, 0x0000ffff)


class DiagnosticFailure(RuntimeError):
    pass


class WbusDiagnostic:
    def __init__(self, overlay, hardware):
        require(overlay.number == 3 and overlay.title == 'Wbus Data Integrity',
                'Only original DPM test 003 is supported')
        require(not (overlay.rtemp or overlay.cache or overlay.dcs),
                'Preload execution not supported')
        self.overlay = overlay
        self.hardware = hardware
        self.memory = bytearray(overlay.data)
        self.base = overlay.stream_offset
        self.pc = self.base
        self.indexes = {}
        self.trace = []
        self.comparisons = []
        self.pending_failure = None
        self.initialized = False
        self.finished = False
        self.error_loop_pc = None

    def index(self, code):
        if code == 255:
            return 0
        require(code in self.indexes, 'Index not initialized')
        return self.indexes[code]['value']

    def position(self, virtual, size):
        actual = self.base+virtual
        require(0 <= actual and actual+size <= len(self.memory),
                'Diagnostic data/branch outside overlay')
        return actual

    @staticmethod
    def word(arguments, offset):
        return int.from_bytes(arguments[offset:offset+2], 'little')

    def source(self, args, offset, index_code, size):
        require(size in (1, 2, 4), 'Unsupported diagnostic data type')
        pos = self.position(self.word(args, offset)+self.index(index_code)*size, size)
        return bytes(self.memory[pos:pos+size])

    def step(self):
        ins = self.overlay.instruction(self.pc)
        args = bytes.fromhex(ins['arguments'])
        name = ins['name']
        lengths = {'NEW_TEST': 1, 'INIT_THE_WORLD': 0, 'BEGIN_LOOP': 5,
                   'PATTERN_GEN': 6, 'ERROR_LOOP': 0, 'LOAD_REG': 6,
                   'COMPARE_REG': 7, 'IF_ERROR': 6, 'END_LOOP': 1,
                   'SKIP': 5, 'END_TEST': 0}
        require(name in lengths, f'Unsupported instruction {name}')
        require(len(args) == lengths[name], f'Unsupported {name} argument form')
        self.pc = ins['next_pc']
        self.trace.append({**ins, 'indexes': {k: v['value'] for k, v in self.indexes.items()}})
        if name == 'NEW_TEST':
            require(args[0] == self.overlay.number, 'Unexpected NEW_TEST identity')
        elif name == 'INIT_THE_WORLD':
            require(not self.initialized, 'Repeated initialization unsupported')
            self.hardware.initialize_wbus_fixture()
            self.initialized = True
        else:
            require(self.initialized, 'Hardware operation before initialization')
            self._execute(name, args)

    def _execute(self, name, args):
        if name == 'BEGIN_LOOP':
            code = args[0]
            require(code in (0, 1, 2) and code not in self.indexes,
                    'Unsupported loop index/reentry')
            start, end = self.word(args, 1), self.word(args, 3)
            self.indexes[code] = {'value': start, 'end': end,
                                  'increment': 1 if start <= end else -1,
                                  'pc': self.pc}
        elif name == 'PATTERN_GEN':
            require(args[3] == 0 and args[4:] == b'\xff\xff',
                    'Long-literal/alternate pattern destination not supported')
            index = self.index(args[0])
            require(0 <= index < len(PATTERNS), 'Pattern index out of range')
            dest = self.position(self.word(args, 1), 4)
            self.memory[dest:dest+4] = PATTERNS[index].to_bytes(4, 'little')
        elif name == 'ERROR_LOOP':
            self.error_loop_pc = self.pc
        elif name == 'LOAD_REG':
            address = self.word(args, 0)
            for i, value in enumerate(self.source(args, 2, args[4], args[5])):
                self.hardware.write(address+i, value)
        elif name == 'COMPARE_REG':
            require(args[6] in (0, 255), 'Unsupported comparison mode')
            address = self.word(args, 0)
            expected = self.source(args, 2, args[4], args[5])
            received = bytes(self.hardware.read(address+i) for i in range(args[5]))
            passed = (received == expected) if args[6] == 0 else (received != expected)
            result = {'pc': self.trace[-1]['pc'], 'register': address,
                      'expected': expected.hex(), 'received': received.hex(),
                      'passed': passed}
            self.comparisons.append(result)
            if not passed:
                self.pending_failure = result
        elif name == 'IF_ERROR':
            if self.pending_failure:
                raise DiagnosticFailure(f'WBUS comparison failed: {self.pending_failure}; '
                                        f'IF_ERROR arguments={args.hex()}')
        elif name == 'END_LOOP':
            require(args[0] in self.indexes, 'END_LOOP without BEGIN_LOOP')
            loop = self.indexes[args[0]]
            value = loop['value']+loop['increment']
            # ECKAA loops include the ending value. Keep finished index for
            # later inspection; this runner forbids wrapping 16-bit loops.
            require(-1 <= value <= 65536, 'Loop arithmetic overflow')
            loop['value'] = value
            if (loop['increment'] > 0 and value <= loop['end'] or
                    loop['increment'] < 0 and value >= loop['end']):
                self.pc = loop['pc']
        elif name == 'SKIP':
            require(args[2:] == b'\xff\xff\xff', 'Conditional SKIP unsupported')
            self.pc = self.position(self.word(args, 0), 2)
        elif name == 'END_TEST':
            require(self.comparisons and not self.pending_failure,
                    'END_TEST without successful comparisons')
            require(all(v['value'] == v['end']+v['increment'] for v in self.indexes.values()),
                    'END_TEST reached with unfinished loop')
            self.finished = True
        else:
            raise ValueError(f'Unsupported instruction {name}')

    def run(self, budget=1000):
        for _ in range(budget):
            self.step()
            if self.finished:
                return {'status': 'passed', 'scope': 'RDM WBUS functional RTL fixture',
                        'initialization': 'WBUS fixture reset adapter; not full CPU_INIT',
                        'test': self.overlay.number, 'title': self.overlay.title,
                        'instructions': len(self.trace), 'comparisons': self.comparisons,
                        'trace': self.trace}
        raise DiagnosticFailure('Diagnostic instruction budget exhausted')
