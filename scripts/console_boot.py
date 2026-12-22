"""Maintenance-entry bootstrap for the unchanged KA750 ROM console.

Runs ECKAA's CMI-disable helper and original IN.INIT, then enters the original halt/console path.
This bypasses power-up microverify and memory sizing; it is not a cold boot.
"""
from tools.microcode.dcs import scramble,set_micro_parity
from scripts.mister_programs import MAPPING


def generate_console_boot(monitor,rom_words):
    if monitor[0x20e:0x219].hex()!='00181004000264030008f7':
        raise ValueError('Original ECKAA CMI-disable helper signature changed')
    if rom_words[0x884]!=0x9000d370030024700885:
        raise ValueError('Original console entry signature changed')
    if rom_words[1]!=0x1800d370036024700c9a or rom_words[0xc9a]!=0x1800d37003482c700884:
        raise ValueError('Original halt/console entry signature changed')
    vectors=[3<<32]
    def write(a,d):vectors.append((1<<32)|(a<<16)|d)
    def check(a,d,mask=255):vectors.append((2<<32)|(a<<16)|(mask<<8)|d)
    def load(words):
        write(0xf801,0)
        for word,cf in words:
            write(0xf800,cf)
            for byte in scramble(set_micro_parity(word),MAPPING).to_bytes(10,'little'):
                write(0xf800,byte)
        write(0xf801,0)
    def fetch():
        for a,d in ((0xf802,0xea),(0xf802,0xe8),(0xf804,0),(0xf805,0x18),
                    (0xf802,0xa8),(0xf802,0xe8),(0xf802,0x60),(0xf804,0),(0xf805,0)):
            write(a,d)
    write(0xf81d,5);write(0xf802,0x60);write(0xf81e,0x40);write(0xf81e,0)
    helper=[]
    for i in range(7):
        word=int.from_bytes(monitor[0x20e+i*11:0x218+i*11],'little')
        helper.append(((word&~0x3fff)|(0x1801+i),0xf7))
    helper.append((0xc8000364030004701808,0x73))
    load(helper);fetch();write(0xf802,0)
    check(0xf806,0x80,0x80)
    write(0xf802,0x62);write(0xf802,0x60)
    # DCS calls unchanged ROM IN.INIT. The second maintenance instruction
    # sets PC=2, using BO's original PC_ZLIT0[2] datapath controls, and jumps
    # to MS.HALT.MICRO (0001 -> 0C9A -> CN.TYPE.PC), setting the
    # original console HALT state before displaying PC-2. No ROM word changes.
    # CMT098 printed p.134 line5358: PC_ZLIT0[2]. The physical ROM's
    # power-up flow has a different allocation at 081F, so do not borrow
    # that address from a different microcode revision.
    pc_two=(0x5800c370d30148700804&~(0x3fff|(63<<42)))|0x001
    load([(0xc8000364030004704879,0x77),(pc_two,0x77)])
    fetch();write(0xf802,0)
    vectors.append((4<<32)|1000000)  # bounded startup allowance, fast clocks
    vectors.append(255<<32)
    if len(vectors)>256:raise ValueError('Console bootstrap ROM overflow')
    return vectors
