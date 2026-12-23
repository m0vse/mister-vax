"""Reconstruct native IRDX pin images from DEC .OCODE tables and DPM18.

The physical control-store image is never changed. Unrecovered opcode groups
retain their upstream pin values and are explicitly reported as unverified.
"""
import hashlib
import json
from pathlib import Path

CATALOG = Path(__file__).resolve().parents[1]/'firmware/native-irdx-intlog.json'


def catalog():
    return json.loads(CATALOG.read_text())


def validate_control_store(words):
    for address,word in catalog()['target_words'].items():
        if words[int(address,16)]!=int(word,16):
            raise ValueError('Recovered IRDX target/ROM revision mismatch at '+address)


def pins(address,inhibit):
    """DPM18 E27/E10/E11, B3..B0: positive high and negative low CS pins."""
    return ((address>>6&1)<<3 | (address>>9&1)<<2 | (address>>7&3),
            (address>>10&1)<<3 | (~address>>3&7),
            (~address&7)<<1 | inhibit)


def recovered_entries():
    seen=set()
    for row in catalog()['instructions']:
        opcode=int(row['opcode'],16)
        if opcode in seen or not 0<=opcode<=255:raise ValueError('Duplicate/invalid IRDX opcode')
        seen.add(opcode)
        for counter in (0,1):
            for fpa in (0,1):
                for register in (0,1):
                    # FPA_ENABLED_L is an active-low chip input, not a host flag.
                    targets=row.get('fpa_targets',row['targets']) if fpa==0 else row['targets']
                    address=targets[counter][0 if register else 1]
                    if not 0<=address<2048:raise ValueError('IRDX target exceeds DPM18 address pins')
                    yield opcode*8+counter*4+fpa*2+register,address,int(not row['load_osr'][counter]),row['cmt_page']


def install(target):
    paths=[target/'rom'/('nm_irdx_'+part+'.hex') for part in ('hi','mid','lo')]
    before=[p.read_bytes() for p in paths]
    tables=[[int(v,16) for v in data.decode().split()] for data in before]
    if any(len(t)!=2048 or any(not 0<=v<=15 for v in t) for t in tables):
        raise ValueError('Native IRDX PROM shape changed')
    entries=[]
    for index,address,inhibit,page in recovered_entries():
        value=pins(address,inhibit)
        old=[t[index] for t in tables]
        for table,nibble in zip(tables,value):table[index]=nibble
        entries.append({'index':f'{index:03x}','target':f'{address:04x}',
            'osr_inhibit':bool(inhibit),'cmt_page':page,
            'original_nibbles':old,'recovered_nibbles':list(value)})
    for path,table in zip(paths,tables):
        path.write_text(''.join(f'{v:X}\n' for v in table))
    source=catalog()
    opcodes=[row['opcode'] for row in source['instructions']]
    report={'status':'reconstructed-subset','source':source['source'],'scope':source['scope'],
        'catalog_sha256':hashlib.sha256(CATALOG.read_bytes()).hexdigest(),
        'opcodes':opcodes,'entries':entries,
        'unverified_opcodes':[f'{o:02x}' for o in range(256) if f'{o:02x}' not in opcodes],
        'remaining_native_irdx_entries':'Preserved upstream; not independently verified',
        'files':[{'file':p.name,'upstream_sha256':hashlib.sha256(b).hexdigest(),
                  'prepared_sha256':hashlib.sha256(p.read_bytes()).hexdigest()} for p,b in zip(paths,before)]}
    (target/'rom/native-irdx-recovery.json').write_text(json.dumps(report,indent=2)+'\n')
    return report
