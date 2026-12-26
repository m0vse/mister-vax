"""Independent TU58 packet and cartridge oracle (EK-0TU58-UG-003 ch.3)."""
from pathlib import Path
from struct import pack, iter_unpack
import sys


def packet(flag, payload):
    body = bytes([flag, len(payload)]) + payload
    words = iter_unpack('<H', body + bytes(len(body) % 2))
    total = sum(value for value, in words)
    while total > 65535:
        total = (total & 65535) + (total >> 16)
    return body + pack('<H', total)


def command(block=0, count=0, op=2, unit=0, special=False, mrsp=False):
    return packet(2, pack('<BBBBHHH', op, special << 7, unit, mrsp << 3, 0, count, block))


def vectors(image):
    def send(data):
        for value in data:
            yield 0x100 | value

    def receive(data, handshake=False):
        for value in data:
            yield value
            if handshake:
                yield 0x400  # check for silence until Continue
                yield 0x110

    def read(block, count, *, status=0, unit=0, op=2, special=False, mrsp=False):
        yield from send(command(block, count, op, unit, special, mrsp))
        offset = block * (128 if special else 512)
        payload = image[offset:offset+count] if op == 2 and status in (0, 254) else b''
        for i in range(0, len(payload), 128):
            yield from receive(packet(1, payload[i:i+128]), mrsp)
        end = pack('<BBBBHHH', 64, status, unit, 0, 0, len(payload), 0x8000 if status else 0)
        yield from receive(packet(2, end), mrsp)
        yield 0x400

    yield 0x200  # BREAK, two nulls, release
    yield from send([4, 8, 0])
    yield from receive(image[:512])
    yield 0x400
    yield 0x200
    yield from send([4, 4])
    yield 0x10
    yield from send([8, 0])
    yield from receive(image[:512])
    yield 0x400
    yield from read(0, 0, op=0)
    yield from read(0, 0, op=1)
    yield from read(0, 0, op=5)
    yield from read(0, 0)
    yield from read(0, 1)
    yield from read(1, 510)
    yield from read(5, 257, special=True, mrsp=True)
    yield from read(2047, 129, special=True, status=254)
    yield from read(511, 513, status=254)
    yield from read(512, 1, status=201)
    yield from read(2048, 1, special=True, status=201)
    yield from read(0, 1, unit=1, status=248)
    yield from read(0, 128, op=3, status=245)
    yield from read(0, 0, op=99, status=208)
    yield 0x300  # eject
    yield from read(0, 1, status=247)
    yield 0x301
    yield from send(command(0, 128))
    yield 1
    yield 128
    yield from send([0x13])
    yield 0x500  # drain up to two in-flight bytes, check pause and resume
    yield 0x200  # abort in flight
    yield from send([4, 4])
    yield 0x10
    bad = bytearray(command(0, 128))
    bad[-1] ^= 1
    yield from send(bad)
    yield 4
    yield 4
    yield 0x200
    yield from send([4, 4])
    yield 0x10
    yield from send([8, 0])
    yield 0x600
    yield 0x301
    yield 0x200
    yield from send([4, 4])
    yield 0x10
    # Cover every byte, including media outside the boot region.
    for block in range(0, 512, 64):
        yield from read(block, 32768)


if __name__ == '__main__':
    media = (Path(sys.argv[1]).read_bytes() if len(sys.argv)>1 else
             bytes((i * 73 + (i >> 7) + (i >> 16)) & 255 for i in range(262144)))
    if len(media) != 262144:
        raise SystemExit('Expected exactly 262144 bytes')
    Path('build/tape.bin').write_bytes(media)
    with Path('build/transport.hex').open('w') as f:
        for action in vectors(media):
            print(f'{action:03x}', file=f)
        print('fff', file=f)
