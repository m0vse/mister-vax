"""Execute the ECKAA pseudo-op subsets used by original ECKAB tests 003–00D.

This replaces only the monitor's interpreter, not the hardware under test.
INIT_THE_WORLD has explicit per-fixture adapters; a complete RDM/8085/CPU
initialization is outside this runner. Unsupported instructions/operands fail.
"""
from .diagnostics import require

PATTERNS = (0xaaaaaaaa, 0x55555555, 0x33333333,
            0x0f0f0f0f, 0x00ff00ff, 0x0000ffff)


class DiagnosticFailure(RuntimeError):
    pass


class WbusDiagnostic:
    number = 3
    title = 'Wbus Data Integrity'
    initialization_method = 'initialize_wbus_fixture'
    scope = 'RDM WBUS functional RTL fixture'
    initialization_scope = 'WBUS fixture reset adapter; not full CPU_INIT'
    extra_lengths = {}
    allow_reinitialize = False

    def __init__(self, overlay, hardware):
        require(overlay.number == self.number and overlay.title == self.title,
                f'Expected original DPM test {self.number:03d}: {self.title}')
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
        lengths.update(self.extra_lengths)
        require(name in lengths, f'Unsupported instruction {name}')
        allowed = lengths[name]
        require(len(args) in (allowed if isinstance(allowed, tuple) else (allowed,)),
                f'Unsupported {name} argument form')
        self.pc = ins['next_pc']
        self.trace.append({**ins, 'indexes': {k: v['value'] for k, v in self.indexes.items()}})
        if name == 'NEW_TEST':
            require(args[0] == self.overlay.number, 'Unexpected NEW_TEST identity')
        elif name == 'INIT_THE_WORLD':
            require(not self.initialized or self.allow_reinitialize, 'Repeated initialization unsupported')
            getattr(self.hardware, self.initialization_method)()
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
                raise DiagnosticFailure(f'{self.title} comparison failed: {self.pending_failure}; '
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
                return {'status': 'passed', 'scope': self.scope,
                        'initialization': self.initialization_scope,
                        'test': self.overlay.number, 'title': self.overlay.title,
                        'instructions': len(self.trace), 'comparisons': self.comparisons,
                        'trace': self.trace}
        raise DiagnosticFailure('Diagnostic instruction budget exhausted')


class CpuClockDiagnostic(WbusDiagnostic):
    """Original test 004: masked clock status and captured DPM visibility."""
    number = 4
    title = 'Test CPU Clock'
    initialization_method = 'initialize_clock_fixture'
    scope = 'Actual ka750_dpm top level; RDM clock/status/visibility adapter'
    initialization_scope = 'DC LOW pulse, static external micro-orders; not full CPU_INIT/FETCH_0'
    extra_lengths = {'COMPARE_REG_MSK': 10, 'COMPARE_VBUS': 3, 'IF_ERROR': (4, 5)}

    def _execute(self, name, args):
        if name == 'COMPARE_REG_MSK':
            require(args[9] in (0, 255), 'Unsupported masked comparison mode')
            address = self.word(args, 0)
            size = args[8]
            expected = self.source(args, 2, args[4], size)
            mask = self.source(args, 5, args[7], size)
            received = bytes(self.hardware.read_masked(address+i, mask[i])
                             for i in range(size))
            good = bytes(value & bits for value, bits in zip(expected, mask))
            passed = received == good if args[9] == 0 else received != good
            result = {'kind': 'masked-register', 'pc': self.trace[-1]['pc'],
                      'register': address, 'mask': mask.hex(),
                      'expected': good.hex(), 'received': received.hex(), 'passed': passed,
                      'clock_observation': self.hardware.exchange(6)}
        elif name == 'COMPARE_VBUS':
            require(args[2] == 255, 'Indexed visibility table unsupported')
            start = self.position(self.word(args, 0), 1)
            count = self.memory[start]
            require(0 < count <= 40, 'Invalid visibility table count')
            self.position(self.word(args, 0)+1, count)
            values = self.hardware.read_visibility()
            bits = []
            for item in self.memory[start+1:start+1+count]:
                bit, expected = item & 127, item >> 7
                require(bit < 40, 'Visibility bit outside scan chain')
                if values[bit] is None:
                    raise RuntimeError(f'Unknown DPM visibility bit {bit:#x}')
                bits.append({'bit': bit, 'expected': expected, 'received': values[bit]})
            result = {'kind': 'visibility', 'pc': self.trace[-1]['pc'], 'bits': bits,
                      'passed': all(b['expected'] == b['received'] for b in bits)}
        else:
            return super()._execute(name, args)
        self.comparisons.append(result)
        if not result['passed']:
            self.pending_failure = result


class PulseCountFailure(DiagnosticFailure):
    def __init__(self, observation):
        self.observation = observation
        super().__init__('DPM pulse count mismatch: '+str(observation))


class CpuStepDiagnostic(CpuClockDiagnostic):
    """Original test 005, including the two-tick loop and repeated INITIALIZE."""
    number = 5
    title = 'Test CPU Clock Single Tick and Step'
    allow_reinitialize = True

    def __init__(self, overlay, hardware):
        super().__init__(overlay, hardware)
        self.pulse_checks = []

    def _execute(self, name, args):
        if name == 'LOAD_REG' and self.word(args, 0) == 0xf802:
            value = self.source(args, 2, args[4], args[5])
            require(len(value) == 1, 'Clock control must be a byte')
            before = self.hardware.observe_step()
            super()._execute(name, args)
            after = self.hardware.observe_step()
            command = value[0]
            require(command in (0xee, 0xcc, 0x60, 0xac), 'Unsupported test 005 clock command')
            b = after['b_edges']-before['b_edges']
            m = after['m_edges']-before['m_edges']
            expected_b = {0xee: 0, 0xcc: 1, 0x60: 0, 0xac: 2}[command]
            passed = b == expected_b and (m in (0, 1) if command == 0xcc else
                                         m == (1 if command == 0xac else 0))
            check = {'pc': self.trace[-1]['pc'], 'command': command,
                     'b_edges': b, 'm_edges': m, 'before': before, 'after': after,
                     'passed': passed}
            self.pulse_checks.append(check)
            if not passed:
                raise PulseCountFailure(check)
        else:
            super()._execute(name, args)

    def run(self, budget=1000):
        result = super().run(budget)
        ticks = [c for c in self.pulse_checks if c['command'] == 0xcc]
        steps = [c for c in self.pulse_checks if c['command'] == 0xac]
        require(len(ticks) == 2 and sum(c['m_edges'] for c in ticks) == 1,
                'Two single ticks must produce one M CLOCK pulse')
        require(len(steps) == 1, 'Expected one single-step request')
        result['pulse_checks'] = self.pulse_checks
        return result


class ControlStoreDiagnostic(CpuClockDiagnostic):
    """Original test 006; parity is evaluated by RTL, never by the interpreter."""
    number = 6
    title = 'Control Store Bus Integrity'
    scope = 'Actual ka750_dpm; functional RDM DCS, UBI/CCS parity boundary adapters'
    extra_lengths = {'COMPARE_REG_MSK': 10, 'LOAD_FIELD': 15, 'LOAD_DCS': 5,
                     'SUB_TEST': 1, 'IF_ERROR': tuple(range(4, 17))}

    def __init__(self, overlay, hardware, bit_map):
        super().__init__(overlay, hardware)
        require(sorted(bit_map) == list(range(80)), 'Invalid DCS permutation')
        self.bit_map = bit_map
        self.subtest = None
        self.loads = []
        # This overlay has no INITIALIZE: enter in the monitor's stopped state.
        self.hardware.command(8)
        self.hardware.initialize_clock_fixture()
        self.initialized = True

    def field_bit(self, value, index_code):
        if value & 0x8000:
            return self.memory[self.position((value & 0x7fff)+self.index(index_code), 1)]
        return value

    def _execute(self, name, args):
        if name == 'SUB_TEST':
            require(1 <= args[0] <= 5, 'Unexpected control-store subtest')
            self.subtest = args[0]
        elif name == 'LOAD_FIELD':
            require(args[3] in (1, 2, 4, 10), 'Unsupported field source stride')
            require(args[10] in (0, 255) and args[13] in (0, 255) and args[14] in (0, 255),
                    'Unsupported long-literal/parity/scramble form')
            low = self.field_bit(self.word(args, 6), args[11])
            high = self.field_bit(self.word(args, 8), args[12])
            require(0 <= low <= high < 80, 'Invalid micro-order field bounds')
            size = (high-low+8)//8
            # ECKAA LOAD_FIELD p.203: flag FF skips complement (JM);
            # flag 00 complements four source bytes before INSERT_FIELD.
            source_size = 4 if args[10] == 0 else size
            start = self.position(self.word(args, 0)+self.index(args[2])*args[3], source_size)
            data = int.from_bytes(self.memory[start:start+source_size], 'little')
            if args[10] == 0:
                data ^= 0xffffffff
            destination = self.position(self.word(args, 4), 10)
            word = int.from_bytes(self.memory[destination:destination+10], 'little')
            for source_bit, bit in enumerate(range(low, high+1)):
                wire = bit if args[14] == 255 else self.bit_map[bit]
                word = (word & ~(1 << wire)) | (((data >> source_bit) & 1) << wire)
            if args[13] == 0:
                require(args[14] == 0, 'Parity generation requires scrambled micro-word')
                from .dcs import unscramble, scramble, set_micro_parity
                word = scramble(set_micro_parity(unscramble(word, self.bit_map)), self.bit_map)
            self.memory[destination:destination+10] = word.to_bytes(10, 'little')
        elif name == 'LOAD_DCS':
            count = args[4]
            require(count > 0 and args[3]+count <= 64, 'DCS load outside 64-word store')
            start = self.position(self.word(args, 0)+self.index(args[2])*count*11, count*11)
            records = [bytes(self.memory[start+i*11:start+(i+1)*11]) for i in range(count)]
            self.hardware.load_dcs(args[3], records)
            self.loads.append({'subtest': self.subtest, 'address': args[3],
                               'records': [r.hex() for r in records]})
        elif name == 'SKIP':
            condition = args[2]
            require(args[3:] == b'\xff\xff' and condition in (0, 1, 255),
                    'Unsupported conditional SKIP')
            jump = condition == 255 or (condition == 1 and self.pending_failure is None) or (
                condition == 0 and self.pending_failure is not None)
            if jump:
                self.pc = self.position(self.word(args, 0), 2)
        elif name == 'BEGIN_LOOP':
            previous = self.indexes.get(args[0])
            if previous:
                require(previous['value'] == previous['end']+previous['increment'],
                        'Loop reused before completion')
                del self.indexes[args[0]]
            self.pending_failure = None
            super()._execute(name, args)
        else:
            if name == 'COMPARE_REG_MSK':
                # ECKAA compare clears LOOP_ERROR on success. IF_ERROR diagnoses
                # the current comparison, not an earlier subtest's probe.
                self.pending_failure = None
            super()._execute(name, args)
            if name == 'COMPARE_REG_MSK':
                self.comparisons[-1]['subtest'] = self.subtest

    def run(self, budget=10000):
        result = super().run(budget)
        if any(not c['passed'] for c in self.comparisons):
            raise DiagnosticFailure('Control-store parity probe failed without isolated IF_ERROR')
        result['dcs_loads'] = self.loads
        return result


class LongLiteralDiagnostic(ControlStoreDiagnostic):
    """Original test 007: the DPM executes four preserved DCS micro-words."""
    number = 7
    title = 'Long Literal Register to WBUS Data Path'
    scope = 'Actual ka750_dpm executing DCS; functional RDM/CCS boundary adapters'
    requires_trap_flag = True
    burst_target = 3
    extra_lengths = {**CpuClockDiagnostic.extra_lengths, 'LOAD_DCS': 5,
                     'ENABLE_TRAP': 0, 'FETCH_MIC_INSTR': 3, 'BURST_CLOCK': 2,
                     'IF_ERROR': (6, 7)}

    def __init__(self, overlay, hardware, bit_map):
        WbusDiagnostic.__init__(self, overlay, hardware)
        require(sorted(bit_map) == list(range(80)), 'Invalid DCS permutation')
        self.bit_map = bit_map
        self.loads = []
        self.subtest = None
        self.execution = []
        self.expected_trap = False
        hardware.command(13)

    def _execute(self, name, args):
        if name == 'ENABLE_TRAP':
            self.expected_trap = True # monitor software flag, not a trap source
        elif name == 'FETCH_MIC_INSTR':
            require(args == b'\x00\xff\xff' and self.loads,
                    'Only FETCH of loaded DCS word zero is implemented')
            self.execution.append({'operation': 'fetch', **self.hardware.fetch_dcs_zero()})
        elif name == 'BURST_CLOCK':
            require(args == bytes([self.burst_target,0]) and (not self.requires_trap_flag or self.expected_trap) and self.execution,
                    'Unsupported burst form or missing fetch/trap flag')
            # The stored control-file byte must stop the actual SAC.
            records = self.loads[-1]['records']
            require(len(records) == self.burst_target+1 and not (bytes.fromhex(records[self.burst_target])[10] & 4),
                    'DCS execution requires a stored STOP at the requested target')
            self.execution.append({'operation': 'burst', **self.hardware.burst_dcs(args[0])})
        else:
            super()._execute(name, args)

    def run(self, budget=1000):
        result = super().run(budget)
        result['micro_execution'] = self.execution
        result['expected_microtrap_flag'] = self.expected_trap
        return result


class LongLiteralIntegrityDiagnostic(LongLiteralDiagnostic):
    """Original test 008: six patterns inserted into its long-literal field."""
    number = 8
    title = 'Long Literal Register Data Integrity'
    requires_trap_flag = False
    extra_lengths = {**LongLiteralDiagnostic.extra_lengths, 'IF_ERROR': 6}

    def __init__(self, overlay, hardware, bit_map):
        super().__init__(overlay, hardware, bit_map)
        self.pattern_cycles = []
        self.current_pattern = None

    def _execute(self, name, args):
        if name == 'PATTERN_GEN':
            from .dcs import insert_long_literal
            require(args[3] == 255 and args[4:] != b'\xff\xff',
                    'Expected long-literal pattern with alternate destination')
            index = self.index(args[0])
            require(0 <= index < len(PATTERNS), 'Pattern index out of range')
            pattern = PATTERNS[index]
            destination = self.position(self.word(args, 1), 10)
            self.memory[destination:destination+10] = insert_long_literal(
                self.memory[destination:destination+10], pattern, self.bit_map)
            alternate = self.position(self.word(args, 4), 4)
            self.memory[alternate:alternate+4] = pattern.to_bytes(4, 'little')
            self.current_pattern = pattern
        else:
            super()._execute(name, args)
            if name == 'BURST_CLOCK':
                self.pattern_cycles.append({'iteration': self.index(0),
                                            'pattern': self.current_pattern,
                                            **self.hardware.literal_state()})

    def run(self, budget=1000):
        result = super().run(budget)
        result['pattern_cycles'] = self.pattern_cycles
        return result


class OpcodeDecodeDiagnostic(LongLiteralDiagnostic):
    """Original test 009: six ALK/ALP RBUS-to-WBUS opcode decodes."""
    number = 9
    title = 'ALK Gate Array,ALP Gate Array Opcode Decode,RBUS-to-WBUS'
    requires_trap_flag = False
    extra_lengths = {**LongLiteralDiagnostic.extra_lengths, 'LOAD_FIELD': 15,
                     'IF_ERROR': 5}

    def __init__(self, overlay, hardware, bit_map):
        super().__init__(overlay, hardware, bit_map)
        self.opcode_cycles = []

    def _execute(self, name, args):
        super()._execute(name, args)
        if name == 'BURST_CLOCK':
            self.opcode_cycles.append({'iteration': self.index(0),
                                       'decode': self.hardware.opcode_state(),
                                       **self.hardware.literal_state()})

    def run(self, budget=1000):
        result = super().run(budget)
        result['opcode_cycles'] = self.opcode_cycles
        return result


class ScratchpadOperationalDiagnostic(LongLiteralDiagnostic):
    """Original 00A: WD->WBUS->RTMP0, then RTMP0->RBUS->ALP->WBUS->WH."""
    number = 10
    title = 'RTMP0 Scratchpad Operational Test'
    requires_trap_flag = False
    extra_lengths = {**LongLiteralDiagnostic.extra_lengths, 'IF_ERROR': 6}


class Ipr0OperationalDiagnostic(ScratchpadOperationalDiagnostic):
    """Original 00B: WD->WBUS->IPR0, then IPR0->RBUS->ALP->WBUS->WH."""
    number = 11
    title = 'IPR0 Scratchpad Operational Test'
    extra_lengths = {**ScratchpadOperationalDiagnostic.extra_lengths, 'IF_ERROR': 5}


class QRegisterDiagnostic(LongLiteralIntegrityDiagnostic):
    """Original 00C: six patterns, three Q-to-WBUS opcodes, five micro-words."""
    number = 12
    title = 'Q Register Data Integrity and Data Path Test'
    burst_target = 4
    extra_lengths = {**LongLiteralIntegrityDiagnostic.extra_lengths,
                     'LOAD_FIELD': 15, 'IF_ERROR': 5}

    def _execute(self, name, args):
        super()._execute(name, args)
        if name == 'BURST_CLOCK':
            self.pattern_cycles[-1].update(opcode_iteration=self.index(2),
                q_register=self.hardware.q_register_state(),decode=self.hardware.opcode_state())


class DRegisterDiagnostic(LongLiteralIntegrityDiagnostic):
    """Original 00D: three LONLIT patterns transferred through D and Q to WBUS."""
    number = 13
    title = 'D Register Data Test'
    burst_target = 5
    extra_lengths = {**LongLiteralIntegrityDiagnostic.extra_lengths, 'IF_ERROR': 5}

    def _execute(self, name, args):
        super()._execute(name, args)
        if name == 'BURST_CLOCK':
            self.pattern_cycles[-1].update(q_register=self.hardware.q_register_state(),
                decode=self.hardware.opcode_state(),**self.hardware.d_register_state())
