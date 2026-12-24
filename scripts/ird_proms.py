"""Reconstruct native IRD1 and IRDX pin images from ECKAB and CMT098.

The physical control-store image remains unchanged; DPM18 defines pin packing.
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


DIAGNOSTIC_CATALOG=CATALOG.with_name('native-ird-diagnostics.json')
CM_DIAGNOSTIC_CATALOG=CATALOG.with_name('cm-ird-diagnostics.json')


def diagnostic_catalog():
    return json.loads(DIAGNOSTIC_CATALOG.read_text())


def complete_entries(kind):
    values=diagnostic_catalog()[kind]
    size={'ird1':1024,'irdx':2048}[kind]
    if len(values)!=size:
        raise ValueError('Native decode table shape changed: '+kind)
    for index,value in enumerate(values):
        word=int(value,16)
        address=word&0x7ff
        if word&~0x47ff or (kind=='ird1' and (address>=1024 or address&7)):
            raise ValueError('Invalid native decode value: '+value)
        yield index,address,word>>14


def ird1_pins(address,inhibit):
    """DPM18 E20/E21: high positive CS 9:6, inhibit and negative CS 5:3."""
    return (address>>6, (inhibit<<3)|(~address>>3&7))


def install_cm(target):
    source=json.loads(CM_DIAGNOSTIC_CATALOG.read_text())
    paths=[target/'rom'/f'cm_ird_{part}.hex' for part in ('hi','mid','lo')]
    tables=[[int(n,16) for n in path.read_text().split()] for path in paths]
    if any(len(t)!=2048 or any(not 0<=n<=15 for n in t) for t in tables):
        raise ValueError('Compatibility PROM shape changed')
    for slot,(mask,value) in source['entries'].items():
        index,mask,value=int(slot,16),int(mask,16),int(value,16)
        if not 0<=index<2048 or mask&~0x7ff or value&~mask:
            raise ValueError('Invalid compatibility PROM evidence at '+slot)
        hi,mid,lo=(table[index] for table in tables)
        address=((hi&7)<<7)|((hi>>3)<<6)|((mid>>3)<<10)|((~mid&7)<<3)|(~(lo>>1)&7)
        for table,nibble in zip(tables,pins((address&~mask)|value,lo&1)):
            table[index]=nibble
    for path,table in zip(paths,tables):
        path.write_text(''.join(f'{n:X}\n' for n in table))
    return {'source':source['source'],'entries':len(source['entries']),
            'comparison_tables':source['comparison_tables'],
            'catalog_sha256':hashlib.sha256(CM_DIAGNOSTIC_CATALOG.read_bytes()).hexdigest(),
            'files':{p.name:hashlib.sha256(p.read_bytes()).hexdigest() for p in paths}}


def install(target):
    source=diagnostic_catalog()
    reference={i:(a,h) for i,a,h in complete_entries('irdx')}
    for i,a,h,page in recovered_entries():
        if reference[i]!=(a,h):
            raise ValueError(f'CMT098 p.{page} disagrees with ECKAB at entry {i:03x}')
    files=[]
    for kind,parts,pack in [('ird1',('hi','lo'),ird1_pins),('irdx',('hi','mid','lo'),pins)]:
        paths=[target/'rom'/f'nm_{kind}_{part}.hex' for part in parts]
        before=[p.read_bytes() for p in paths]
        tables=[[int(v,16) for v in data.decode().split()] for data in before]
        entries=list(complete_entries(kind))
        if any(len(t)!=len(entries) or any(not 0<=v<=15 for v in t) for t in tables):
            raise ValueError('Native PROM shape changed: '+kind)
        for index,address,inhibit in entries:
            for table,nibble in zip(tables,pack(address,inhibit)):
                table[index]=nibble
        for path,data,table in zip(paths,before,tables):
            old=[int(v,16) for v in data.decode().split()]
            path.write_text(''.join(f'{v:X}\n' for v in table))
            files.append({'file':path.name,'entries':len(table),'changed_entries':sum(a!=b for a,b in zip(old,table)),
                'upstream_sha256':hashlib.sha256(data).hexdigest(),
                'prepared_sha256':hashlib.sha256(path.read_bytes()).hexdigest()})
    report={'status':'native-tables-recovered','source':source['source'],
        'scope':'All native IRD1/IRDX PROM address and OSR inhibit entries; compatibility mode and DSIZE separate; not full ISA execution verification',
        'catalog_sha256':hashlib.sha256(CATALOG.read_bytes()).hexdigest(),
        'diagnostic_catalog_sha256':hashlib.sha256(DIAGNOSTIC_CATALOG.read_bytes()).hexdigest(),
        'ird1_entries':1024,'irdx_entries':2048,'cmt098_crosschecked_entries':source['cmt098_crosschecked_entries'],
        'comparison_tables':source['comparison_tables'],'files':files,
        'compatibility_decode':install_cm(target)}
    (target/'rom/native-irdx-recovery.json').write_text(json.dumps(report,indent=2)+'\n')
    return report
