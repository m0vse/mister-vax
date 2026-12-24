"""Build a console-depositable VAX loader for the original CON05 PCS750.BIN."""
import argparse
import struct


def loader(base=0xf00000):
    """Read the packed data at 4000, writing only the selected physical window."""
    if base not in (0xf00000, 0x10000):
        raise ValueError("Select the PCS or the RAM verification buffer")
    def longword(value):
        return struct.pack('<I', value)
    code = bytearray()
    code += bytes.fromhex('d0 01 9f') + longword(base+0xc000)  # MOVL #1,@#PBITEN
    code += bytes.fromhex('d0 8f') + longword(base) + b'\x51'  # MOVL #PCS,R1
    code += bytes.fromhex('d0 8f 00 40 00 00 50 d4 52')       # MOVL #4000,R0 / CLRL R2
    bits = len(code)
    code += bytes.fromhex('ef 52 01 60 81')                   # EXTZV R2,#1,(R0),(R1)+
    code += bytes.fromhex('f2 8f 00 20 00 00 52')             # AOBLSS #8192,R2,bits
    code += struct.pack('b', bits-len(code)-1)
    code += bytes.fromhex('d4 9f') + longword(base+0xc000)    # CLRL @#PBITEN
    code += bytes.fromhex('d0 8f 00 44 00 00 50 d4 52')       # MOVL #4400,R0 / CLRL R2
    code += bytes.fromhex('d0 8f 00 10 00 00 53')             # MOVL #4096,R3
    slices = len(code)
    code += bytes.fromhex('ef 52 14 60 81 c0 14 52')          # EXTZV R2,#20,(R0),(R1)+ / ADDL2 #20,R2
    code += bytes.fromhex('f5 53')                            # SOBGTR R3,slices
    code += struct.pack('b', slices-len(code)-1)
    code += bytes.fromhex('c9 8f 00 00 f0 ff 60 9f') + longword(base+0x8000)
    code += b'\0'                                             # HALT
    return bytes(code)


def deposits(base):
    code = loader(base)
    for i in range(0, len(code), 4):
        value = int.from_bytes(code[i:i+4], 'little')
        yield f'D {0x2000+i:X} {value:08X}'


def sweep_commands():
    """Independent destructive PCS RAM test for the cold CPU console."""
    # ECKAB3 1191-1196. No bit above the physical 20-bit slice is set.
    patterns = (0xaaaaa, 0x55555, 0x33333, 0xf0f0f, 0x0f0f0, 0xfffff)
    setup = bytes.fromhex("d0 8f 00 80 f0 00 50 d0 8f 00 10 00 00 51")  # R0=F08000, R1=4096
    code = bytearray.fromhex("d4 53 d0 8f 00 21 00 00 54 d4 9f 00 c0 f0 00")  # R3=0, R4=2100, disable bitmap
    loop = len(code)
    code += bytes.fromhex("d0 84 52") + setup              # MOVL (R4)+,R2
    code += bytes.fromhex("d0 52 80 f5 51 fa") + setup     # write entire store before reading
    code += bytes.fromhex("d1 52 80 12 09 f5 51 f8")      # CMPL R2,(R0)+ / BNEQ fail / SOBGTR R1
    code += bytes.fromhex("f2 06 53")                     # AOBLSS #6,R3,loop
    code += struct.pack('b', loop-len(code)-1)
    code += bytes.fromhex("00 01 00")                     # separate pass and fail HALTs
    for base, data in ((0x2000, code), (0x2100, struct.pack('<6I', *patterns))):
        for i in range(0, len(data), 4):
            value = int.from_bytes(data[i:i+4], 'little')
            yield f'D/P {base+i:X} {value:08X}'
    yield from ('D/G E 1F000', 'S 2000', 'E/G 0', 'E/G 1', 'E/G 2', 'E/G 3', 'E/G 4')


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    modes = parser.add_mutually_exclusive_group()
    modes.add_argument('--verify-in-ram', action='store_true')
    modes.add_argument('--sweep', action='store_true',
                       help='Print cold CPU console commands that overwrite the entire PCS RAM')
    options = parser.parse_args()
    if options.sweep:
        print(*sweep_commands(), sep='\n')
        raise SystemExit
    print('LOAD PCS750.BIN/START:4000')
    print(*deposits(0x10000 if options.verify_in_ram else 0xf00000), sep='\n')
    print('START 2000')
