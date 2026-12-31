"""Read the GPX diagnostic snapshots on MiSTer without touching device registers."""
import argparse
import mmap
import os
import struct
import time

BASE = 0x311FE000
SIGNATURE = 0x4B413432304E0101
PAGES = 768 * 8


def snapshot(memory):
    if struct.unpack_from('<Q', memory, 24)[0] != SIGNATURE:
        raise ValueError('KA42 mailbox signature missing')
    data = struct.unpack_from('<8Q', memory, PAGES)
    seq = struct.unpack_from('<H', memory, 32)[0]
    # Pages rotate. The writer updates one page before advancing the counter.
    for page, word in enumerate(data):
        stamp = word >> 48
        if stamp % 8 != page or (seq - stamp) % 65536 > 8:
            raise ValueError('Missing or stale GPX pages')
    return seq, data


def describe(data):
    def fields(i):
        return tuple((data[i] >> n) & 65535 for n in (32, 16, 0))

    csr, put, get = fields(0)
    threshold, interrupt, used = fields(1)
    print('FIFO csr=%04x put=%04x get=%04x used=%d threshold=%d int=%02x'
          % (csr, put, get, used, threshold, interrupt >> 8))
    def irq_write(n):
        return ((n & 12) << 4) | (n & 3)
    print('FIFO interrupt writes (older, latest)=%02x,%02x' %
          (irq_write(interrupt >> 4), irq_write(interrupt)))
    print('ADP request=%04x interrupts=%04x status=%04x' % fields(2))
    print('operation=%04x mode=%04x command=%04x' % fields(3))
    print('destination=(%04x,%04x) fast_dx=%04x' % fields(4))
    print('source=(%04x,%04x) slow_dy=%04x' % fields(5))
    print('position=(%d,%d) template=%04x' % fields(6))
    flags = ('load', 'read', 'draw', 'id_full', 'consume', 'pump', 'pack_empty',
             'pack_push', 'fifo_irq', 'irq')
    v = data[7]
    active = [name for i, name in enumerate(flags) if v & (1 << (33 - i))]
    print('stream=%d nx=%d ny=%d flags=%s' %
          ((v >> 34) & 16383, (v >> 12) & 4095, v & 4095, ','.join(active)))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.parse_args()
    fd = os.open('/dev/mem', os.O_RDONLY | os.O_SYNC)
    try:
        with mmap.mmap(fd, 8192, flags=mmap.MAP_SHARED, prot=mmap.PROT_READ, offset=BASE) as m:
            before = struct.unpack_from('<H', m, 32)[0]
            time.sleep(0.02)
            for _ in range(10):
                try:
                    seq, data = snapshot(m)
                except ValueError:
                    time.sleep(0.002)
                    continue
                if seq != before:
                    describe(data)
                    return
            parser.error('No live KA42 GPX diagnostic build detected')
    finally:
        os.close(fd)


if __name__ == '__main__':
    main()
