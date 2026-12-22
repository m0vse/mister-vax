"""Generate original indexed pixel art for the MiSTer 11/750 panel.

No photographed pixels or external fonts. Low nibble is a palette index;
upper five bits select a live lamp or switch-position overlay.
"""
from pathlib import Path
import hashlib

# Five columns, seven rows; hand-drawn monospace glyphs.
FONT = dict(zip('ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789/-: .', (
'0E11111F111111','1E11111E11111E','0F10101010100F','1E11111111111E',
'1F10101E10101F','1F10101E101010','0F10101711110F','1111111F111111',
'0E04040404040E','0101010111110E','11121418141211','1010101010101F',
'111B1515111111','11191513111111','0E11111111110E','1E11111E101010',
'0E11111115120D','1E11111E141211','0F10100E01011E','1F040404040404',
'1111111111110E','11111111110A04','11111115151B11','11110A040A1111',
'11110A04040404','1F01020408101F','0E11131519110E','040C040404040E',
'0E11010204081F','1E01010601011E','02060A121F0202','1F10101E01011E',
'0E10101E11110E','1F010204080808','0E11110E11110E','0E11110F01010E',
'01020204080810','0000001F000000','00040000040000','00000000000000',
'00000000000C0C')))


def generate(path):
    width,height=640,128
    pixels=[0]*(width*height)
    def dot(x,y,c,overlay=0):
        if 0<=x<width and 0<=y<height: pixels[y*width+x]=(overlay<<4)|c
    def rect(x,y,w,h,c,overlay=0):
        for yy in range(y,y+h):
            for xx in range(x,x+w): dot(xx,yy,c,overlay)
    def circle(x,y,r,c,overlay=0):
        for yy in range(-r,r+1):
            for xx in range(-r,r+1):
                if xx*xx+yy*yy<=r*r: dot(x+xx,y+yy,c,overlay)
    def line(x,y,dx,dy,c,overlay):
        n=max(abs(dx),abs(dy))
        for i in range(3,n+1):
            xx=x+round(dx*i/n); yy=y+round(dy*i/n)
            rect(xx,yy,2,2,c,overlay)
    def text(x,y,s,c=5,overlay=0,sy=1):
        for ch in s.upper():
            glyph=FONT[ch]
            for yy in range(7):
                row=int(glyph[yy*2:yy*2+2],16)
                for xx in range(5):
                    if row & (16>>xx): rect(x+xx,y+yy*sy,1,sy,c,overlay)
            x+=6
    rect(12,9,616,88,2);rect(14,11,612,84,1)
    rect(10,97,620,4,3);rect(17,13,606,2,3)
    for i,ch in enumerate('DIGITAL'):
        rect(27+i*7,42,6,15,6);text(28+i*7,46,ch,1)
    text(84,43,'VAX11/750',6,sy=2)
    rect(160,34,116,35,2);rect(163,37,110,29,0)
    rect(170,43,96,16,1);rect(195,47,38,7,3)
    rect(221,48,10,5,5);rect(173,58,91,2,2)
    circle(151,51,3,1,6);text(166,77,'TU58',4)
    for yy,label,overlay in ((29,'REMOTE',5),(40,'FAULT',20),(51,'TEST',21),(62,'CARRIER',22)):
        text(286,yy,label,2,overlay)
    for xx,label,c,overlay in ((345,'POWER',7,1),(377,'RUN',7,2),(409,'ERROR',8,3),(441,'RESET',9,4)):
        text(xx-len(label)*3,28,label,5)
        circle(xx,51,8,0);circle(xx,51,6,c,overlay)
    for cx in (490,541,596):
        circle(cx,55,13,0);circle(cx,55,11,2)
    text(478,16,'BOOT');text(472,25,'DEVICE')
    for i,(yy,label) in enumerate(((36,'A'),(48,'B'),(60,'C'),(72,'D'))):
        text(467,yy,label,4,7+i)
    for i,(dx,dy) in enumerate(((-6,-9),(-10,0),(-6,9),(0,11))): line(490,55,dx,dy,2,7+i)
    text(523,16,'ACTION')
    for label,x,y,i in (('HALT',513,64,0),('BOOT',527,34,1),('R/B',512,46,2),('R/H',527,78,3)):
        text(x,y,label,4,11+i)
    for i,(dx,dy) in enumerate(((-8,8),(0,-11),(-8,-8),(0,11))): line(541,55,dx,dy,2,11+i)
    text(586,16,'KEY')
    for label,x,y,i in (('LOCAL',581,32,0),('SEC',563,45,1),('REM',605,66,2),('R/S',605,45,3),('OFF',565,68,4)):
        text(x,y,label,4,15+i)
    for i,(dx,dy) in enumerate(((0,-11),(-8,-8),(8,8),(8,-8),(-8,8))): line(596,55,dx,dy,2,15+i)
    for cx in (490,541,596): circle(cx,55,2,3)
    text(25,111,'F12: PANEL CONTROLS / START VAX ROM CONSOLE / CPU SMOKE TESTS',4)
    path=Path(path);path.parent.mkdir(parents=True,exist_ok=True)
    # Explicit 17-bit address depth avoids implicit Quartus ROM padding.
    pixels += [0]*(131072-len(pixels))
    path.write_text(''.join(f'{p:09b}\n' for p in pixels))
    return {'file':path.name,'sha256':hashlib.sha256(path.read_bytes()).hexdigest(),
            'width':width,'height':height,'bits_per_pixel':9,'address_depth':len(pixels),'source':'procedural original artwork'}

if __name__=='__main__':
    import sys
    generate(sys.argv[1])
