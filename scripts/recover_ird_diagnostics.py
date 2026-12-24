"""Recover all native DPM18 IRD1/IRDX entries from preserved ECKAB V09.01.

C2–CD compare the physical trap address and VBUS 1E for every opcode,
with both FPA states, FPD states (IRD1), and register modes/counts (IRDX).
The pointer offsets below are monitor-relative (ECKAA indexed comparisons).
"""
import argparse
import hashlib
import json
import struct
from pathlib import Path
from run_wbus_diagnostic import original_test
from ird_proms import CATALOG, recovered_entries

OUTPUT=CATALOG.with_name('native-ird-diagnostics.json')


def table(number, pointer, visibility):
    version,overlay=original_test(number)
    if version!='V09.01':
        raise ValueError('Unexpected ECKAB revision: '+version)
    # Validate the two original indexed table references in executable code.
    pc=overlay.stream_offset
    found=[]
    while pc<overlay.stream_offset+pointer:
        try:
            instruction=overlay.instruction(pc)
        except ValueError:
            break
        args=bytes.fromhex(instruction['arguments'])
        if visibility and instruction['name']=='COMPARE_VBUS' and args[2]==0:
            found.append(int.from_bytes(args[:2],'little'))
        elif not visibility and instruction['name']=='COMPARE_REG_MSK' and args[4]==0:
            if args[:2]!=b'\x22\xf8' or args[8:]!=b'\x02\x00':
                raise ValueError('Unexpected indexed CSTRP comparison')
            found.append(int.from_bytes(args[2:4],'little'))
        pc+=2+len(args)
    if set(found)!={pointer,pointer+512}:
        raise ValueError(f'ECKAB {number:03X} indexed comparison references changed: {found}')
    start=overlay.stream_offset+pointer
    data=overlay.data[start:start+1024]
    if len(data)!=1024:
        raise ValueError('Truncated original decode table')
    if visibility:
        if any(data[index]!=1 or data[index+1] not in (0x1e,0x9e) for index in range(0,1024,2)):
            raise ValueError('Expected original VBUS bit 1E comparison')
        values=[data[i]>>7 for i in range(1,1024,2)]
    else:
        values=struct.unpack('<512H',data)
        if any(a>=2048 for a in values):
            raise ValueError('Address outside native DPM18 PROM range')
    evidence={'test':f'{number:03X}','overlay_offset':overlay.offset,'table_offset':start,
              'sha256':hashlib.sha256(data).hexdigest()}
    return values,evidence


def reconstruct():
    tables={'ird1':[None]*1024,'irdx':[None]*2048}
    evidence=[]
    for fpd in (0,1):
        addr,a=table(0xc2+2*fpd,0x165,False)
        inh,b=table(0xc3+2*fpd,0x150,True)
        evidence.extend((a,b))
        for fpa in (0,1):
            for opcode in range(256):
                offset=(1-fpa)*256+opcode
                address=addr[offset]
                if address&7 or address>=1024:
                    raise ValueError('IRD1 address is not representable by E20/E21')
                tables['ird1'][opcode*4+fpa*2+fpd]=address|(inh[offset]<<14)
    for counter in (0,1):
        for register in (0,1):
            test=0xc6+counter*4+register*2
            addr,a=table(test,0x21d if counter else 0x1c2,False)
            inh,b=table(test+1,0x208 if counter else 0x1ad,True)
            evidence.extend((a,b))
            for fpa in (0,1):
                for opcode in range(256):
                    offset=(1-fpa)*256+opcode
                    address=addr[offset]
                    # OSR.MIC operand-entry regions: C6 uses deferred mode 6,
                    # so the address-generation logic contributes address bit 3.
                    # C8 uses register mode, which adds zero. Only these named
                    # operand-handler blocks have this address contribution.
                    if not counter and not register and 0x100<=address<0x180:
                        if address not in (0x108,0x118,0x128,0x158,0x168,0x178):
                            raise ValueError('Unexpected C6 operand-handler address')
                        address &= ~8
                    tables['irdx'][opcode*8+counter*4+fpa*2+register]=address|(inh[offset]<<14)
    for index,address,inhibit,page in recovered_entries():
        if tables['irdx'][index]!=(address|(inhibit<<14)):
            raise ValueError(f'CMT098 p.{page} disagrees with ECKAB at IRDX {index:03x}')
    return {'source':'BE-S029O-DE.TAP ECKAB.EXE V09.01; ECKAB-9.2 listing tests C2–CD, PDF pp.971–1190; MP01024 DPM18; CMT098 OSR.MIC',
            'encoding':'Index follows native PROM address pins. Value is CS address in bits 10:0 and ROM OS INH H in bit 14.',
            'comparison_tables':evidence,'cmt098_crosschecked_entries':len(list(recovered_entries())),
            **{k:[f'{v:04x}' for v in values] for k,values in tables.items()}}


if __name__=='__main__':
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--check',action='store_true')
    args=parser.parse_args()
    result=reconstruct()
    if args.check:
        if result!=json.loads(OUTPUT.read_text()):
            raise ValueError('Preserved native decode tables differ from recovered ECKAB data')
    else:
        OUTPUT.write_text(json.dumps(result,indent=2)+'\n')
    print('PASS: ECKAB C2–CD recover 1024 IRD1 and 2048 IRDX entries; cross-check',result['cmt098_crosschecked_entries'],'CMT098 entries')
