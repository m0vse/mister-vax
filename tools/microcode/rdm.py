"""Strict simulation transport for the KC750 WBUS register subset."""
import re
import selectors
import subprocess


class RtlRdm:
    def __init__(self, executable, log_path):
        self.log = log_path.open('w')
        self.process = subprocess.Popen(['vvp', str(executable)], stdin=subprocess.PIPE,
                                        stdout=subprocess.PIPE, stderr=self.log,
                                        text=True, bufsize=1)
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
