"""Recover observable DPM18 compatibility decode bits from ECKAB D6–DB."""
import argparse
import hashlib
import json
from pathlib import Path
import struct
from run_wbus_diagnostic import original_test

OUTPUT=Path(__file__).resolve().parents[1]/'firmware/cm-ird-diagnostics.json'


def classify(opcode):
    """DC622 Table 2 and Chart 1B, with bits numbered from the PDP-11 word."""
    def bits(high, low):
        return opcode>>low & ((1<<(high-low+1))-1)

    if bits(14,11)==1:
        return 'A',0x80|bits(8,7)<<4|bits(15,15)<<3|bits(10,9)<<1|bits(6,6)
    if bits(14,12) not in (0,7):
        return 'B1',0x40|bits(7,7)<<4|bits(15,15)<<3|bits(14,12)
    if bits(14,11)>=14:
        return 'B2',0x60|bits(7,7)<<4|bits(15,15)<<3|bits(10,9)<<1|bits(11,11)
    if not bits(14,11) and (bits(15,15) or bits(10,8)):
        return 'C',0x10|bits(15,15)<<3|bits(10,8)
    if not bits(7,6):
        return 'D1',0xc0|bits(15,15)<<3|bits(2,0)
    return 'D2',0xe0|bits(7,7)<<4|bits(15,15)<<3|bits(4,4)<<2|bits(5,5)<<1|bits(6,6)


def operand_address(specifier):
    """Positive wired-OR contribution from the active-low DC622 pins."""
    mode,register=divmod(specifier,8)
    if mode in (2,4) and register==7:
        return 8 if mode==2 else 12
    if mode==7:
        return 14
    return 2*mode+int(register==7 or (mode in (2,4) and register==6))


def reconstruct():
    entries={}
    evidence=[]
    for number,compare_offset,operand_offset,table_offset,count in (
        (0xd6,0x32,0x5c,0x25c,256),(0xd7,0x32,0x5c,0x94,28),
        (0xd8,0x32,0x5c,0x25c,256),(0xd9,0x32,0x5c,0x98,30),
        (0xda,0x62,0x8c,0x266,237),(0xdb,0x62,0x8c,0xee,49),
    ):
        version,overlay=original_test(number)
        start=overlay.stream_offset
        instruction=overlay.instruction(start+compare_offset)
        args=bytes.fromhex(instruction['arguments'])
        loop=overlay.instruction(start+0x18)
        if (version!='V09.01' or instruction['name']!='COMPARE_REG_MSK' or
            args!=struct.pack('<HHBHBH',0xf822,table_offset,0,table_offset+count*2,0xff,2)):
            raise ValueError(f'Unexpected ECKAB {number:03X} CSTRP table comparison')
        if (loop['name']!='BEGIN_LOOP' or bytes.fromhex(loop['arguments'])!=
            struct.pack('<BHH',0,0,count-1)):
            raise ValueError(f'Unexpected ECKAB {number:03X} loop size')
        load=overlay.instruction(start+0x1f)
        if (load['name']!='LOAD_REG' or bytes.fromhex(load['arguments'])!=
            struct.pack('<HHBB',0xf82c,operand_offset,0,2)):
            raise ValueError(f'Unexpected ECKAB {number:03X} operand table')
        operands=overlay.data[start+operand_offset:start+operand_offset+2*count]
        addresses=overlay.data[start+table_offset:start+table_offset+2*count]
        evidence.append({'test':f'{number:03X}','sha256':hashlib.sha256(operands+addresses).hexdigest()})
        for raw,address in zip(struct.unpack(f'<{count}H',operands),struct.unpack(f'<{count}H',addresses)):
            kind,ir=classify(raw)
            upper=raw>>9&7
            if number<=0xd7:
                no_operand=kind in ('C','D1')
                source=kind=='B1' or (kind=='B2' and upper in (4,7))
                specifier=raw>>(6 if source else 0)&63
                register=not no_operand and specifier>>3==0
                index=8*ir+6+register
                contribution=14 if no_operand else operand_address(specifier)
            elif number<=0xd9:
                specifier=raw&63
                index=8*ir+(specifier>>3==0)
                contribution=operand_address(specifier) if kind=='B1' or (kind=='B2' and upper==4) else 0
            else:
                # Second IRDX uses counter bit zero high. Neither the
                # register-mode input nor operand offset is asserted after LD IR.
                index=8*ir+2
                contribution=0
            if not 0<=address<2048 or contribution&~address:
                raise ValueError(f'CM operand address cannot produce CSTRP {address:03X}')
            mask=0x7ff^contribution
            previous_mask,previous_value=entries.get(index,(0,0))
            if (previous_value^address)&mask&previous_mask:
                raise ValueError(f'Conflicting CM decode evidence at {index:03X}')
            entries[index]=(previous_mask|mask,previous_value|(address&mask))
    return {'source':'ECKAB V09.01 D6–DB, DPM18 and DC622 Table 2/Charts 1B and 3',
            'comparison_tables':evidence,
            'entries':{f'{i:03x}':[f'{m:03x}',f'{v:03x}'] for i,(m,v) in sorted(entries.items())}}


if __name__=='__main__':
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--check',action='store_true')
    result=reconstruct()
    if parser.parse_args().check:
        if json.loads(OUTPUT.read_text())!=result:
            raise ValueError('Preserved CM decode evidence changed')
    else:
        OUTPUT.write_text(json.dumps(result,indent=2)+'\n')
    print(f'PASS: constrained {len(result["entries"])} compatibility PROM entries from original diagnostics')
