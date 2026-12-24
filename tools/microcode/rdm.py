"""Strict simulation transport for KC750 WBUS and CPU Clock fixtures."""
import re
import selectors
import subprocess


class RtlRdm:
    def __init__(self, executable, log_path, cwd=None, simulator_args=(), response_timeout=5):
        self.response_timeout=response_timeout
        self.log = log_path.open('w')
        self.process = subprocess.Popen(['vvp', str(executable)]+list(simulator_args), stdin=subprocess.PIPE,
                                        stdout=subprocess.PIPE, stderr=self.log,
                                        text=True, bufsize=1, cwd=cwd)
        self.selector = selectors.DefaultSelector()
        self.selector.register(self.process.stdout, selectors.EVENT_READ)
        self.transactions = []
        try:
            if self._line() != 'READY':
                raise RuntimeError('RDM bridge did not start')
        except BaseException:
            self.close()
            raise

    def _line(self):
        if not self.selector.select(timeout=self.response_timeout):
            raise TimeoutError('RDM RTL response timed out')
        response = self.process.stdout.readline().strip()
        if not response:
            raise RuntimeError('RDM RTL bridge exited unexpectedly')
        self.log.write(response+'\n')
        self.log.flush()
        return response

    def exchange(self, operation, address=0, data=0):
        self.process.stdin.write(f'{operation} {address:x} {data:x}\n')
        self.process.stdin.flush()
        response = self._line()
        self.transactions.append({'operation': operation, 'address': address,
                                  'data': data, 'response': response})
        return response

    def command(self, operation, address=0, data=0):
        if self.exchange(operation, address, data) != 'OK':
            raise RuntimeError('RDM RTL rejected transaction')

    def initialize_wbus_fixture(self):
        # Explicit test adapter: reset this WBUS-only fixture. Not emulation of
        # CPU_INIT/FETCH_0, CMI or the complete INIT_THE_WORLD monitor routine.
        self.command(3)

    def write(self, address, data):
        if not 0 <= data <= 255:
            raise ValueError('RDM byte write out of range')
        self.command(1, address, data)

    def read(self, address):
        response = self.exchange(2, address)
        if not re.fullmatch(r'DATA [0-9a-fA-F]{2}', response):
            raise RuntimeError(f'Unknown/invalid RDM read at {address:#x}: {response}')
        return int(response[5:], 16)

    def read_four_state(self, address):
        response = self.exchange(2, address)
        binary = re.fullmatch(r'BITS ([01xXzZ]{8})',response)
        if binary:
            value=known=0
            for digit in binary[1]:
                value=(value<<1)|(digit=='1')
                known=(known<<1)|(digit in '01')
            return value,known
        if not re.fullmatch(r'DATA [0-9a-fA-FxXzZ]{2}', response):
            raise RuntimeError(f'Invalid RDM read: {response}')
        value = known = 0
        for digit in response[5:]:
            value <<= 4
            known <<= 4
            if digit.lower() not in 'xz':
                value |= int(digit, 16)
                known |= 15
        return value, known

    def read_masked(self, address, mask):
        value, known = self.read_four_state(address)
        if mask & ~known:
            raise RuntimeError(f'Unknown selected register bits at {address:#x}: mask={mask:#x}')
        return value & mask

    def initialize_clock_fixture(self):
        self.command(3)

    def read_visibility(self):
        # ECKAA READ_V_BUS (p.98): sample STATUS bit0 then pulse F805 bit7.
        # Unknown bits from absent boards stay unknown; only selected test bits
        # can be compared. No host-side synthesis of expected visibility values.
        values = []
        for _ in range(40):
            value, known = self.read_four_state(0xf806)
            values.append(value & 1 if known & 1 else None)
            self.write(0xf805, 0x80)
            self.write(0xf805, 0)
        self.write(0xf805, 0)
        return values

    def observe_step(self):
        response = self.exchange(7)
        match = re.fullmatch(r'STEP (\d+) (\d+) ([01]) ([01]) ([0-9a-fA-F]{4}) ([0-9a-fA-F]{4})', response)
        if not match:
            raise RuntimeError('Unknown/invalid step observation: '+response)
        b, m, b_level, m_level, address, trap = match.groups()
        return {'b_edges': int(b), 'm_edges': int(m), 'b_level': int(b_level),
                'm_level': int(m_level), 'address': int(address, 16), 'trap': int(trap, 16)}

    def load_dcs(self, address, words):
        self.write(0xf801, address)
        for record in words:
            if len(record) != 11:
                raise ValueError('A DCS word must contain ten bytes and a control byte')
            self.write(0xf800, record[10])
            for value in record[:10]:
                self.write(0xf800, value)
        self.write(0xf801, 0)

    def fetch_dcs(self, address=0):
        if not 0 <= address < 64:
            raise ValueError('DCS fetch address out of range')
        # ECKAA START_EXECUTION/FETCH: clear CF output, force DCS base address,
        # step one microstate to load DPM latches, then release address inhibit.
        self.write(0xf801, address)
        self.write(0xf802, 0xea)
        self.write(0xf802, 0xe8)
        self.write(0xf804, 0)
        self.write(0xf805, 0x18)
        self.write(0xf802, 0xa8)
        self.write(0xf802, 0xe8)
        self.write(0xf802, 0x60)
        self.write(0xf804, 0)
        self.write(0xf805, 0)
        return {'pointer': self.read_masked(0xf827, 63),
                'trace_address': self.read_masked(0xf822, 255) |
                                 (self.read_masked(0xf823, 63) << 8)}

    def fetch_dcs_zero(self):
        return self.fetch_dcs(0)

    def burst_dcs(self, target, poll_budget=64):
        # The loaded control file must stop the real SAC; never single-step
        # according to a Python-computed address or data value.
        self.write(0xf802, 0)
        for _ in range(poll_budget):
            if self.read_masked(0xf806, 0x80) == 0x80:
                break
        else:
            raise RuntimeError('DCS burst did not stop within polling budget')
        observation = {'target': target, 'pointer': self.read_masked(0xf827, 63),
                       'trace_address': self.read_masked(0xf822, 255) |
                                        (self.read_masked(0xf823, 63) << 8)}
        # ECKAA CLEAR_DCS_CF uses the saved HALT control value while clearing
        # the output latch. The requested mode must remain HALT afterward.
        self.write(0xf802, 0x62)
        self.write(0xf802, 0x60)
        return observation

    def microinstruction_trace(self, limit=256):
        if limit not in (256,32768): raise ValueError('Invalid trace limit')
        response = self.exchange(16, 32768)
        match = re.fullmatch(r'EXEC_COUNT (\d+)', response)
        if not match or not 0 <= int(match[1]) <= limit:
            raise RuntimeError('Invalid microinstruction trace count: '+response)
        trace = []
        for index in range(int(match[1])):
            response = self.exchange(16, index)
            row = re.fullmatch(r'MICRO ([0-9a-fA-F]{4}) ([0-9a-fA-F]{20})', response)
            if not row:
                raise RuntimeError('Unknown/invalid DPM microinstruction: '+response)
            trace.append({'address': int(row[1],16), 'word': row[2].lower()})
        return trace

    def mic_observation(self):
        response = self.exchange(35)
        match = re.fullmatch(r'MIC (\d+) (\d+) (\d+) (\d+) (\d+) (\d+) (\d+) (\d+)', response)
        if not match:
            raise RuntimeError('Invalid MIC observation: '+response)
        keys = ['invalid_tb_tags', 'invalid_cache_tags', 'prefetch_requests',
                'xb0_loads', 'xb1_loads', 'stall_edges', 'proc_init_pulses', 'cmi_cycles']
        return dict(zip(keys, map(int, match.groups())))

    def literal_state(self):
        response = self.exchange(14)
        match = re.fullmatch(r'LITERAL ([0-9a-fA-F]{4}) ([0-9a-fA-F]{8}) ([0-9a-fA-F]{8}) '
                             r'([0-9a-fA-F]{8}) ([0-9a-fA-F]{8}) ([0-9a-fA-F]{4}) '
                             r'([0-9a-fA-F]{2}) ([01])', response)
        if not match:
            raise RuntimeError('Unknown/invalid literal state: '+response)
        keys = ['address', 'literal_register_l', 'rbus_l', 'wbus', 'holding',
                'trace_address', 'control_file', 'stopped']
        return dict(zip(keys, (int(value,16) for value in match.groups())))

    def opcode_state(self):
        response = self.exchange(19)
        match = re.fullmatch(r'DECODE (\d+) ([0-9a-fA-F]{3}) ([0-9a-fA-F]{3}) '
                             r'([0-9a-fA-F]{8}) ([0-9a-fA-F]{8})', response)
        if not match or not 1 <= int(match[1]) <= 64:
            raise RuntimeError('Unknown/invalid DPM opcode capture: '+response)
        keys = ['alpctl', 'alp_opcode', 'rbus_l', 'wbus']
        return {'capture_count':int(match[1]),
                **dict(zip(keys,(int(value,16) for value in match.groups()[1:])))}

    def scratchpad_state(self):
        response = self.exchange(20)
        match = re.fullmatch(r'SCRATCH ([0-9a-fA-F]{8}) ([0-9a-fA-F]{8}) '
                             r'([0-9a-fA-F]{8}) (\d+) ([0-9a-fA-F]) ([0-9a-fA-F]) '
                             r'([0-9a-fA-F]{8})', response)
        if not match:
            raise RuntimeError('Unknown/invalid DPM scratchpad observation: '+response)
        keys = ['rtmp0', 'wd', 'holding', 'write_address', 'write_enables', 'write_data']
        fields = match.groups()
        return {'write_count':int(fields[3]),
                **dict(zip(keys,(int(value,16) for value in fields[:3]+fields[4:])))}

    def ipr0_state(self):
        response = self.exchange(23)
        match = re.fullmatch(r'IPR ([0-9a-fA-F]{8}) ([0-9a-fA-F]{8}) ([0-9a-fA-F]{8}) '
                             r'([0-9a-fA-F]{8}) (\d+) (\d+) (\d+) (\d+) '
                             r'([0-9a-fA-F]) ([0-9a-fA-F]) ([0-9a-fA-F]) ([0-9a-fA-F]{8}) '
                             r'([0-9a-fA-F]) ([0-9a-fA-F])', response)
        if not match:
            raise RuntimeError('Unknown/invalid DPM IPR0 observation: '+response)
        keys = ['ipr0','rtmp0','gpr0','mtmp0','ipr_writes','rtmp_writes','gpr_writes',
                'mtmp_writes','write_address','write_enables','write_selects','write_data',
                'read_address','read_selects']
        return dict(zip(keys,(int(value,10 if 4 <= i <= 7 else 16)
                              for i,value in enumerate(match.groups()))))

    def q_register_state(self):
        response = self.exchange(25)
        match = re.fullmatch(r'QREGISTER ([0-9a-fA-F]{8})', response)
        if not match:
            raise RuntimeError('Unknown/invalid DPM Q-register capture: '+response)
        return int(match[1],16)

    def d_register_state(self):
        response = self.exchange(28)
        match = re.fullmatch(r'DREGISTER ([0-9a-fA-F]{8}) ([0-9a-fA-F]{8})', response)
        if not match:
            raise RuntimeError('Unknown/invalid DPM D-register capture: '+response)
        return {'d_register':int(match[1],16),'d_storage_l':int(match[2],16)}

    def close(self):
        if self.process.poll() is None:
            try:
                self.process.stdin.write('0 0 0\n')
                self.process.stdin.flush()
                self.process.wait(timeout=1)
            except (BrokenPipeError, subprocess.TimeoutExpired):
                self.process.kill()
                self.process.wait(timeout=2)
        self.selector.close()
        try:
            self.process.stdin.close()
        except BrokenPipeError:
            # A rejected bridge command may have already terminated the simulator.
            pass
        self.process.stdout.close()
        self.log.close()

    def __enter__(self):
        return self

    def __exit__(self, *_):
        self.close()
