"""Generate original indexed pixel art for the MiSTer 11/750 panel.

No photographed pixels. A four-bit background and small pointer-coverage ROM
retain native-resolution detail without doubling the panel RAM-block footprint.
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
    from collections import Counter
    from terminal_font import hd_font
    width,height,ss=1024,208,4
    scale=8/5
    sw=width*ss
    canvas=[0]*(sw*height*ss)
    pointers=[[0]*(64*ss*64*ss) for _ in range(13)]
    regions=[]
    glyphs=hd_font()
    def paint(target,stride,x,y,w,h,value):
        x0=max(0,round(x*ss));y0=max(0,round(y*ss))
        x1=min(stride,round((x+w)*ss));y1=min(len(target)//stride,round((y+h)*ss))
        for yy in range(y0,y1):
            target[yy*stride+x0:yy*stride+x1]=[value]*(x1-x0)
    def rect(x,y,w,h,c,overlay=0):
        paint(canvas,sw,x*scale,y*scale,w*scale,h*scale,(overlay<<4)|c)
    def circle(x,y,r,c,overlay=0):
        cx=x*scale*ss;cy=y*scale*ss;radius=r*scale*ss
        for yy in range(max(0,round(cy-radius)),min(height*ss,round(cy+radius)+1)):
            for xx in range(max(0,round(cx-radius)),min(sw,round(cx+radius)+1)):
                if (xx-cx)**2+(yy-cy)**2<=radius**2:
                    canvas[yy*sw+xx]=(overlay<<4)|c
    def line(x,y,dx,dy,c,overlay):
        # Small antialiased masks keep live pointer detail out of the large
        # background ROM. 13 positions, 64x64 pixels, two coverage bits.
        target=pointers[overlay-7];n=max(abs(dx),abs(dy))
        for i in range(3,n+1):
            paint(target,64*ss,32+dx*i/n*scale,32+dy*i/n*scale,
                  2*scale,2*scale,1)
    def text(x,y,s,c=5,overlay=0,sy=1):
        nx=x*scale;ny=y*scale
        if 7<=overlay<=19:
            regions.append((round(nx),round(ny),round(nx+len(s)*9),round(ny+13*sy),overlay))
        for ch in s.upper():
            for yy,row in enumerate(glyphs[ord(ch)*16:ord(ch)*16+13]):
                for xx in range(6):
                    if row&(32>>xx):
                        paint(canvas,sw,nx+xx*1.5,ny+yy*sy,1.5,sy,(overlay<<4)|c)
            nx+=9
    rect(12,9,616,88,2);rect(14,11,612,84,1)
    rect(10,97,620,4,3);rect(17,13,606,2,3)
    for i,ch in enumerate('DIGITAL'):
        rect(27+i*7,42,6,15,6);text(28+i*7,46,ch,1)
    text(84,43,'VAX11/750',6,sy=2)
    rect(160,34,116,35,2);rect(163,37,110,29,0)
    rect(170,43,96,16,1,23);rect(173,58,91,2,2)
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
    path=Path(path);path.parent.mkdir(parents=True,exist_ok=True)
    palette=[0x080a0b,0x1b1d1b,0x30332e,0x4b4e46,0x8b8d7e,
             0xb9b8a3,0xd1d0bc,0x163a29,0x482624,0xb7b49a]
    static={i:color for i,color in enumerate(palette[:7])}
    static.update({14:0x64675e,15:0xa2a598})
    def mapped(code):
        tag,color=divmod(code,16)
        if tag in (1,2):return 7
        if tag==3:return 8
        if tag==4:return 9
        if tag==5:return 12
        if tag==6:return 11
        if tag==23:return 13
        if 7<=tag<=19:return 10
        return color
    def pixel(samples):
        counts=Counter(samples);dominant,count=counts.most_common(1)[0]
        if count==ss*ss or (dominant>>4 and count>=ss*ss//2):return mapped(dominant)
        rgb=[sum(((palette[code&15]>>shift)&255)*n for code,n in counts.items())//(ss*ss)
             for shift in (16,8,0)]
        return min(static,key=lambda i:sum((a-((static[i]>>shift)&255))**2 for a,shift in zip(rgb,(16,8,0))))
    pixels=[]
    for y in range(height):
        for x in range(width):
            samples=[canvas[(y*ss+dy)*sw+x*ss+dx] for dy in range(ss) for dx in range(ss)]
            pixels.append(pixel(samples))
    pixels += [0]*(262144-len(pixels))
    path.write_text(''.join(f'{p:04b}\n' for p in pixels))
    masks=[]
    for target in pointers:
        for y in range(64):
            for x in range(64):
                covered=sum(target[(y*ss+dy)*64*ss+x*ss+dx] for dy in range(ss) for dx in range(ss))
                masks.append((covered*3+ss*ss//2)//(ss*ss))
    masks += [0]*(65536-len(masks))
    mask_path=path.parent/'pointers.mem'
    mask_path.write_text(''.join(f'{p:02b}\n' for p in masks))
    terms=[]
    for x0,y0,x1,y1,tag in regions:
        name,index=('boot_position',tag-7) if tag<=10 else ('action_position',tag-11) if tag<=14 else ('key_position',tag-15)
        terms.append(f'if(px>={x0} && px<{x1} && py>={y0} && py<{y1} && {name}=={index})lit=1;')
    region_path=path.parent/'label-regions.vh';region_path.write_text('\n'.join(terms)+'\n')
    return {'file':path.name,'sha256':hashlib.sha256(path.read_bytes()).hexdigest(),
            'width':width,'height':height,'bits_per_pixel':4,'address_depth':len(pixels),
            'pointers_sha256':hashlib.sha256(mask_path.read_bytes()).hexdigest(),
            'label_regions_sha256':hashlib.sha256(region_path.read_bytes()).hexdigest(),
            'source':'procedural supersampled artwork with public-domain X11 Fixed labels'}

if __name__=='__main__':
    import sys
    generate(sys.argv[1])
