"""Run in a new Linux network namespace with the KA750_TAP_TEST binary."""
import mmap
import os
import socket
import struct
import subprocess
import sys
import time
import zlib


def check(condition, message):
    if not condition:
        raise RuntimeError(message)


def ip(*args):
    subprocess.run(["ip", *args], check=True)


def frame(raw):
    packet = raw.ljust(60, b"\0")
    return packet + struct.pack("<I", zlib.crc32(packet))


def test(binary):
    check([name for _, name in socket.if_nameindex()] == ["lo"],
          "Run only inside an isolated network namespace")
    fd = os.memfd_create("KA750-test")
    os.ftruncate(fd, 8192)
    m = mmap.mmap(fd, 8192)
    struct.pack_into("<Q", m, 24, 0x4B413735304E0101)

    def read(pos):
        return struct.unpack_from("<I", m, pos)[0]

    def write(pos, value):
        struct.pack_into("<I", m, pos, value)

    with subprocess.Popen([binary], stdin=fd) as helper:
        def until(predicate):
            end = time.monotonic() + 3
            while not predicate():
                check(helper.poll() is None, "TAP helper stopped")
                check(time.monotonic() < end, "TAP timeout")
                write(32, read(32) + 1)
                time.sleep(0.002)

        def transmit(data):
            until(lambda: read(0) == 0)
            m[64:64+len(data)] = data
            write(0, len(data))
            until(lambda: read(0) == 0)

        try:
            until(lambda: read(16) != 0)
            ip("link", "set", "vax750", "address", "02:00:00:00:00:01")
            ip("addr", "add", "192.0.2.1/24", "dev", "vax750")
            ip("link", "set", "vax750", "up")
            guest = bytes.fromhex("025600075001")
            host = bytes.fromhex("020000000001")
            guest_ip = socket.inet_aton("192.0.2.2")
            host_ip = socket.inet_aton("192.0.2.1")
            arp = bytes.fromhex("0806 0001 0800 0604")
            request = frame(b"\xff"*6 + guest + arp + b"\0\1" +
                            guest + guest_ip + bytes(6) + host_ip)
            reply = frame(guest + host + arp + b"\0\2" +
                          host + host_ip + guest + guest_ip)
            # Ignore unsolicited IPv6 packets from the new interface.
            actual = []

            def received():
                length = read(8)
                if not length:
                    return False
                check(64 <= length <= 1518, "bad frame length")
                packet = m[4096:4096+length]
                write(8, 0)
                if packet[12:14] == b"\x86\xdd":
                    return False
                check(packet == reply, "unexpected ARP payload, padding or FCS")
                actual.append(packet)
                return True

            transmit(request[:-1] + bytes([request[-1] ^ 1]))
            for _ in range(20):
                check(not received(), "forwarded bad FCS")
                time.sleep(0.002)
            if "--stdio" in sys.argv:
                words = input().split()
                check(len(words) == 8, "expected eight transmit words")
                packet = struct.pack("<8Q", *(int(w, 16) for w in words))
                check(packet == request, "unexpected guest ARP request")
                transmit(packet)
            else:
                transmit(request)
            until(received)
            if "--stdio" in sys.argv:
                print("KA750_RX", *(f"{w:016x}" for w in struct.unpack("<8Q", actual[0])), flush=True)
        finally:
            helper.terminate()
            helper.wait(timeout=2)
        check(helper.returncode == 0 and read(16) == 0, "helper shutdown")
    check(all(name != "vax750" for _, name in socket.if_nameindex()), "persistent TAP")
    print("PASS isolated Linux TAP, kernel ARP reply, bad FCS drop and shutdown")


if __name__ == "__main__":
    test(sys.argv[1])
