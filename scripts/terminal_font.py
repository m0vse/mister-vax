"""Convert preserved Tom Thumb BDF ASCII into the compact terminal ROM."""
from pathlib import Path
import re


def compact_font(source=None):
    source=Path(source) if source else Path(__file__).resolve().parents[1]/'third_party/tom-thumb/tom-thumb.bdf'
    glyphs={}
    for block in source.read_text().split('STARTCHAR ')[1:]:
        code=int(re.search(r'^ENCODING (\d+)',block,re.M)[1])
        if not 32<=code<127:continue
        width,height,xoff,yoff=map(int,re.search(r'^BBX ([^\n]+)',block,re.M)[1].split())
        bitmap=block.split('BITMAP\n',1)[1].split('ENDCHAR',1)[0].split()
        if len(bitmap)!=height:raise ValueError('BDF bitmap height')
        rows=[0]*8
        for y,value in enumerate(bitmap):
            bits=int(value,16)
            for x in range(width):
                if bits&(1<<(7-x)):
                    px=x+xoff;py=5-yoff-height+y
                    if not (0<=px<3 and 0<=py<6):raise ValueError('BDF glyph outside 3x6 cell')
                    rows[py]|=1<<(2-px)
        glyphs[code]=rows
    if set(glyphs)!=set(range(32,127)):raise ValueError('Incomplete printable ASCII font')
    return bytes(row for code in range(128) for row in glyphs.get(code,[0]*8))


def hd_font(source=None):
    source=Path(source) if source else Path(__file__).resolve().parents[1]/'third_party/x11-fixed/6x13-ascii.bdf'
    glyphs={}
    for block in source.read_text().split('STARTCHAR ')[1:]:
        code=int(re.search(r'^ENCODING (\d+)',block,re.M)[1])
        width,height,xoff,yoff=map(int,re.search(r'^BBX ([^\n]+)',block,re.M)[1].split())
        if (width,height,xoff,yoff)!=(6,13,0,-2):raise ValueError('Unexpected Fixed 6x13 geometry')
        bitmap=block.split('BITMAP\n',1)[1].split('ENDCHAR',1)[0].split()
        if len(bitmap)!=13:raise ValueError('Fixed font height')
        glyphs[code]=[int(x,16)>>2 for x in bitmap]+[0]*3
    if not set(range(32,127))<=set(glyphs):raise ValueError('Incomplete Fixed font ASCII')
    return bytes(row for code in range(128) for row in glyphs.get(code,[0]*16))
