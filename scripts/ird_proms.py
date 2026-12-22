"""Recover MOVB/W/L and INCB/W/L IRDX entries; preserve other source bytes.

These are instruction-decode PROMs, not words in the physical control store.
DPM18 fixes the pin packing. CMT098 pp.210,253,1105 specifies the targets
and OSR load controls. No instruction is executed by this generator.
"""
import hashlib
import json


def validate_control_store(words):
    # CMT098 pp.210,216,1105; physical dump agrees at all these targets.
    expected={0xf1:0x8832592413c55da003f9,0xee:0x882002c713c55da003f9,
              0x150:0x88725925070004700001,0x243:0xc832e50013c4dda003f9}
    for address,word in expected.items():
        if words[address]!=word:raise ValueError('Recovered IRDX target/ROM revision mismatch')


def pins(address,inhibit):
    """DPM18 E27/E10/E11, B3..B0: positive high and negative low CS pins."""
    return ((address>>6&1)<<3 | (address>>9&1)<<2 | (address>>7&3),
            (address>>10&1)<<3 | (~address>>3&7),
            (~address&7)<<1 | inhibit)


def install(target):
    paths=[target/'rom'/('nm_irdx_'+part+'.hex') for part in ('hi','mid','lo')]
    before=[p.read_bytes() for p in paths]
    tables=[[int(v,16) for v in data.decode().split()] for data in before]
    if any(len(t)!=2048 for t in tables):raise ValueError('Native IRDX PROM shape changed')
    entries=[]
    opcodes=(0x90,0xb0,0xd0,0x96,0xb6,0xd6)
    for opcode in opcodes:
        for counter in (0,1):
            for fpa in (0,1):
                for register in (0,1):
                    index=opcode*8+counter*4+fpa*2+register
                    if opcode&15==6:
                        address=0x243 if counter==0 else 0x3f8
                        inhibit=1
                    else:
                        address=(0xf1 if register else 0x150) if counter==0 else 0xee
                        inhibit=int(counter==1)
                    value=pins(address,inhibit)
                    old=[t[index] for t in tables]
                    for table,nibble in zip(tables,value):table[index]=nibble
                    entries.append({'index':f'{index:03x}','target':f'{address:04x}',
                        'osr_inhibit':bool(inhibit),'original_nibbles':old,'recovered_nibbles':list(value)})
    for path,table in zip(paths,tables):
        path.write_text(''.join(f'{v:X}\n' for v in table))
    report={'status':'reconstructed-subset','source':'CMT098 pp.210,216,251,253,1105 and MP01024 DPM18',
        'opcodes':[f'{o:02x}' for o in opcodes],'entries':entries,
        'remaining_native_irdx_entries':'Preserved upstream; not independently verified',
        'files':[{'file':p.name,'upstream_sha256':hashlib.sha256(b).hexdigest(),
                  'prepared_sha256':hashlib.sha256(p.read_bytes()).hexdigest()} for p,b in zip(paths,before)]}
    (target/'rom/native-irdx-recovery.json').write_text(json.dumps(report,indent=2)+'\n')
    return report
