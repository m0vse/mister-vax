"""Strict simulation transport for KC750 WBUS and CPU Clock fixtures."""
import re
import selectors
import subprocess


class RtlRdm:
    def __init__(self, executable, log_path, cwd=None):
        self.log = log_path.open('w')
        self.process = subprocess.Popen(['vvp', str(executable)], stdin=subprocess.PIPE,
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
        if not self.selector.select(timeout=5):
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
        self.process.stdin.close()
        self.process.stdout.close()
        self.log.close()

    def __enter__(self):
        return self

    def __exit__(self, *_):
        self.close()
