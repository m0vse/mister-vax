"""Build a small, read-only DB0 boot probe for the original CON05 VMB."""
import argparse
from pathlib import Path


def boot_sector():
    # VMB boot-by-LBN (R5 bit 3) enters the image at its third byte.
    # Position-independent VAX code, using the transmit IPRs in CHARTS.MIC.
    code = bytes.fromhex("""
        00 00
        9e af 1a 51
        9a 81 50
        13 0c
        db 22 52
        e1 07 52 f9
        da 50 23
        11 ef
        d0 8f 50 07 11 00 50
        00
    """)
    # MOVAB message,R1 / MOVZBL (R1)+,R0 / BEQL done
    # MFPR TXCS,R2 / BBC #7,R2,wait / MTPR R0,TXDB / BRB next
    # done: MOVL #00110750,R0 / HALT
    return (code + b'\r\nVAX-11/750  DB0 BOOT OK\r\n\0').ljust(512, b'\0')


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('path', type=Path)
    args = parser.parse_args()
    with args.path.open('xb') as image:
        image.write(boot_sector())
        image.truncate(16 * 512)
