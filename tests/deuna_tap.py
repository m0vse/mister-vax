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

    # A read-only status query must never claim the Ethernet lease.
    write(36, 0xabcd1234)
    write(40, 0x80001234)
    write(44, 0x750722dd)
    write(48, 0x000308c2)
    write(52, 0xdea80c08)
    with subprocess.Popen([binary, "--cpu"], stdin=fd, stdout=subprocess.PIPE) as status:
        for i in range(100):
            if status.poll() is not None:
                break
            write(32, i+1)
            time.sleep(.01)
        text = status.communicate(timeout=2)[0]
        check(status.returncode == 0 and text.count(
            b"PC=80001234 IR=DD uPC=0722 dispatch=ABCD commit=1234 reset=0 fault=0") == 5,
            "invalid CPU snapshot")
        check(text.count(b"IPL=15 PCSR0=08C2 PCSR1=0003 fn=014 irq=1 state=0 ring=0 suspended=0") == 5,
              "invalid port snapshot")
        check(read(16) == 0, "status changed heartbeat")
    lan = "--macvlan" in sys.argv
    args = [binary]
    if lan:
        # Both ends are private to this disposable test namespace.
        ip("link", "add", "eth0", "type", "veth", "peer", "name", "peer0")
        ip("link", "add", "link", "eth0", "name", "vaxlan0", "address",
           "02:56:00:07:50:01", "type", "macvlan", "mode", "private")
        for dev in ("eth0", "vaxlan0"):
            ip("link", "set", dev, "up")
        args.append("--macvlan")
    with subprocess.Popen(args, stdin=fd) as helper:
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
            peer = "peer0" if lan else "vax750"
            ip("link", "set", peer, "address", "02:00:00:00:00:01")
            ip("addr", "add", "192.0.2.1/24", "dev", peer)
            ip("link", "set", peer, "up")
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

            probe = frame(guest + guest + bytes.fromhex("9000 0800"))

            def received():
                length = read(8)
                if not length:
                    return False
                check(64 <= length <= 1518, "bad frame length")
                packet = m[4096:4096+length]
                write(8, 0)
                if packet[12:14] == b"\x86\xdd":
                    return False
                check(packet != probe, "self-addressed VMS probe echoed")
                check(packet == reply, "unexpected ARP payload, padding or FCS")
                actual.append(packet)
                return True

            if lan:
                # VMS probes for a duplicate station before enabling DE0.
                # A bridge-mode macvlan reflects this back to the guest.
                transmit(probe)
                for _ in range(20):
                    check(not received(), "self-addressed probe echoed")
                    time.sleep(0.002)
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
    print("PASS isolated Linux", "macvlan" if lan else "TAP", "ARP reply, bad FCS drop and shutdown")


if __name__ == "__main__":
    test(sys.argv[1])
