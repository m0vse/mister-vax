"""Read-only extraction for the preserved KA750 TU58 media; no guest execution.

ODS-2 field/retrieval definitions were checked against Paul Nankervis's ODS2
reader (access.h/access.c), https://github.com/FreeBSD-pzn/ods2 . This limited
reader scans checksummed primary headers in a hash-pinned image; it is not a
full directory walker. Unsupported allocation/record forms fail explicitly.
"""
import hashlib
import struct
from .recover import parity

BLOCK = 512

def sha256(data):
    return hashlib.sha256(data).hexdigest()

def word(data, offset):
    return struct.unpack_from('<H', data, offset)[0]

def ods_file(image, name):
    if len(image) % BLOCK:
        raise ValueError('Truncated ODS-2 image')
    matches=[]
    for block in range(len(image)//BLOCK):
        header=image[block*BLOCK:(block+1)*BLOCK]
        if word(header,6)!=0x0201 or word(header,4)!=0:
            continue
        if sum(struct.unpack('<255H',header[:510])) & 65535 != word(header,510):
            continue
        ident=header[0]*2
        if not 80<=ident<=490:
            continue
        filename=header[ident:ident+20].decode('ascii',errors='replace').strip()
        if filename.split(';')[0] != name:
            continue
        if any(header[14:20]):
            raise ValueError('ODS-2 extension headers unsupported')
        if struct.unpack_from('<I',header,52)[0] & 0x8000:
            raise ValueError('Deleted ODS-2 header')
        if header[20]!=1 or word(header,22)!=512:
            raise ValueError('Only fixed 512-byte RMS records supported')
        start=header[1]*2
        end=start+header[58]*2
        if not 80<=start<=end<=510:
            raise ValueError('Invalid retrieval-map bounds')
        chunks=[];extents=[]
        while start<end:
            entry=word(header,start);kind=entry>>14
            if kind==1:
                if start+4>end:raise ValueError('Truncated format-1 map')
                count=(entry&255)+1
                lbn=((entry&0x3f00)<<8)|word(header,start+2)
                start+=4
            elif kind==2:
                if start+6>end:raise ValueError('Truncated format-2 map')
                count=(entry&0x3fff)+1
                lbn=word(header,start+2)|(word(header,start+4)<<16)
                start+=6
            else:
                raise ValueError('Unsupported retrieval-map format')
            if (lbn+count)*BLOCK>len(image):
                raise ValueError('Extent outside image')
            chunks.append(image[lbn*BLOCK:(lbn+count)*BLOCK])
            extents.append({'lbn':lbn,'blocks':count})
        efblk=(word(header,28)<<16)|word(header,30)
        ffbyte=word(header,32)
        size=(efblk-1)*BLOCK+ffbyte
        allocated=b''.join(chunks)
        if efblk<1 or ffbyte>=BLOCK or size>len(allocated):
            raise ValueError('Invalid ODS-2 EOF')
        data=allocated[:size]
        matches.append((data,{'name':filename,'header_lbn':block,'extents':extents,
                              'bytes':len(data),'sha256':sha256(data)}))
    if len(matches)!=1:
        raise ValueError(f'Expected one checksummed primary header for {name}, found {len(matches)}')
    return matches[0]


def rt11_files(image):
    if len(image)!=262144:
        raise ValueError('Expected a complete 256 KiB TU58 image')
    header=struct.unpack_from('<5H',image,6*BLOCK)
    if header[:4]!=(1,0,1,0):
        raise ValueError('Only this single-segment RT-11 layout is supported')
    alphabet=' ABCDEFGHIJKLMNOPQRSTUVWXYZ$.%0123456789'
    def rad50(value):
        if value>=64000:raise ValueError('Invalid RAD50')
        return ''.join(alphabet[(value//p)%40] for p in [1600,40,1])
    position=6*BLOCK+10;block=header[4];files=[]
    while position+14<=8*BLOCK:
        status,n1,n2,ext,count,job,date=struct.unpack_from('<7H',image,position)
        if status&0x800:return files
        if status not in [0x200,0x400] or (block+count)*BLOCK>len(image):
            raise ValueError('Invalid RT-11 directory extent')
        if status==0x400:
            name=(rad50(n1)+rad50(n2)).rstrip()+'.'+rad50(ext).rstrip()
            data=image[block*BLOCK:(block+count)*BLOCK]
            files.append((data,{'name':name,'lbn':block,'blocks':count,'bytes':len(data),
                                'sha256':sha256(data)}))
        block+=count;position+=14
    raise ValueError('RT-11 directory lacks end marker')


def pcs_image(data):
    if len(data)!=11264:
        raise ValueError('PCS image must be 1024 bitmap bytes plus 10240 microcode bytes')
    bitmap=int.from_bytes(data[:1024],'little')
    words=[int.from_bytes(data[1024+i*10:1034+i*10],'little') for i in range(1024)]
    bad=[i for i,w in enumerate(words) if parity(w)!=[0,1]]
    if bad:
        raise ValueError(f'PCS parity failure at store indices: {bad}')
    return words, {'scope':'PCS update only; not the base 6144-word ROM',
                   'bytes':len(data),'sha256':sha256(data),'patch_store_words':len(words),
                   'unique_words':len(set(words)), 'parity_checked_words':len(words),
                   'bitmap_zero_addresses':[f'{i:04x}' for i in range(8192) if not (bitmap>>i&1)]}
