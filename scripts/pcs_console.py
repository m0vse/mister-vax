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


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--verify-in-ram', action='store_true')
    options = parser.parse_args()
    print('LOAD PCS750.BIN/START:4000')
    print(*deposits(0x10000 if options.verify_in_ram else 0xf00000), sep='\n')
    print('START 2000')
