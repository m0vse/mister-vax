"""Recover encoded listing candidates. Parity is an error detector, not proof."""
import argparse
from collections import defaultdict
import hashlib
import json
from pathlib import Path
import re

GROUP1 = ((1<<2)-1)<<31 | ((1<<37)-1)<<34 | 1<<78
GROUP2 = ((1<<31)-1) | 1<<33 | ((1<<7)-1)<<71 | 1<<79
# Only visually confusable OCR glyphs; every substitution is recorded.
GLYPHS = str.maketrans({'O':'0','o':'0','О':'0','о':'0','I':'1','l':'1','І':'1',
                       'А':'A','В':'B','С':'C','Е':'E','а':'A','с':'C','е':'E',
                       'S':'5','s':'5','G':'6','g':'6','Q':'0','q':'0','U':'0','(':'C'})
DIGIT = r'[0-9A-Fa-fOoОоIlІАВСЕасеSsGgQqU(]'
ROW = re.compile(r'(?<![0-9A-Fa-f])('+DIGIT+r'{4})[, .:\s]+'+
                 r'[, .:\s]+'.join(['('+DIGIT+r'{4})']*5)+r'[, .:\s]+('+DIGIT+r')\b')


def parity(word):
    return [bin(word & GROUP1).count('1') % 2, bin(word & GROUP2).count('1') % 2]


def parse_line(line):
    match = ROW.search(line[:110])
    if not match:
        return None
    raw = ''.join(match.groups()[1:])
    encoded = raw.translate(GLYPHS).upper()
    word = int(encoded,16)
    return {'address': int(match[1].translate(GLYPHS),16), 'word81':f'{word:021x}',
            'parity':parity(word), 'patch':word>>80,
            'substituted':raw.upper()!=encoded, 'raw':line}


def vision_rows(path):
    data=json.loads(path.read_text())
    # Join split observations on the same baseline before recognizing a word.
    groups=[]
    for row in sorted(data['rows'],key=lambda r:-r['y']):
        if groups and abs(groups[-1][0]['y']-row['y']) < 0.003:
            groups[-1].append(row)
        else:
            groups.append([row])
    from itertools import product
    for group in groups:
        ordered = sorted(group,key=lambda r:r['x'])
        for candidates in list(product(*[r['candidates'] for r in ordered]))[:27]:
            yield ' '.join(c['text'] for c in candidates)


def recover(inputs):
    words=defaultdict(lambda:defaultdict(list))
    stats={}
    for name,kind,path in inputs:
        count=0
        paths=sorted(path.glob('*.json' if kind=='vision' else '*.txt')) if path.is_dir() else [path]
        for source in paths:
            rows=vision_rows(source) if kind=='vision' else source.read_text().splitlines()
            for row in rows:
                item=parse_line(row)
                if item is None: continue
                count+=1
                item.update({'source':name,'file':source.name})
                words[item.pop('address')][item['word81']].append(item)
        stats[name]=count
    accepted={};disputed={};single={}
    for address, alternatives in words.items():
        valid={word:records for word,records in alternatives.items()
               if int(word,16)<1<<81 and records[0]['parity']==[0,1]}
        agreed={word:records for word,records in valid.items()
                if len({r['source'] for r in records})>=2}
        if len(agreed)==1:
            word,records=next(iter(agreed.items()))
            accepted[f'{address:04x}']={'word81':word,'sources':sorted({r['source'] for r in records})}
        elif len(valid)==1:
            word,records=next(iter(valid.items()))
            single[f'{address:04x}']={'word81':word,'sources':sorted({r['source'] for r in records})}
        else:
            disputed[f'{address:04x}']={w:sorted({r['source'] for r in rs}) for w,rs in alternatives.items()}
    return {'scope':'OCR agreement and two parity checks; not comparison with physical PROM dumps',
            'input_rows':stats,'agreed':accepted,'single_source':single,'disputed':disputed,
            'missing_base_addresses':[f'{i:04x}' for i in range(6144) if f'{i:04x}' not in accepted],
            'base_agreed':sum(int(a,16)<6144 for a in accepted)}


if __name__=='__main__':
    parser=argparse.ArgumentParser()
    parser.add_argument('--vision',type=Path)
    parser.add_argument('--fast',type=Path)
    parser.add_argument('--archive',type=Path)
    parser.add_argument('--upstream-ocr',type=Path)
    parser.add_argument('--output',type=Path,required=True)
    args=parser.parse_args();inputs=[]
    for name,kind,path in [('vision-accurate','vision',args.vision),('vision-fast','vision',args.fast),
                           ('archive-ocr','text',args.archive),('upstream-ocr','text',args.upstream_ocr)]:
        if path: inputs.append((name,kind,path))
    report=recover(inputs)
    args.output.parent.mkdir(parents=True,exist_ok=True)
    args.output.write_text(json.dumps(report,indent=2)+'\n')
    print(json.dumps({k:v for k,v in report.items() if k not in ['agreed','single_source','disputed','missing_base_addresses']}))
    print('single-source:',len(report['single_source']),'disputed:',len(report['disputed']))
