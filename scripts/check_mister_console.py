"""Actual emu one-action CPU tests, failure injection and combined video preview."""
import json
import struct
import subprocess
import zlib
from build_mister import ROOT,PROJECT


def run():
    report=ROOT/'reports/mister';inputs=json.loads((report/'inputs.json').read_text())
    exe=report/'console.vvp'
    result=subprocess.run(['iverilog','-g2012','-DKA750_ROM','-I',str(PROJECT/'vax/inc'),
        '-I',str(PROJECT),'-I',str(ROOT/'tests/ka750'),'-s','mister_console_tb','-o',str(exe),
        str(ROOT/'tests/ka750/mister_console_tb.sv')]+[str(PROJECT/p) for p in inputs['source_files']],
        capture_output=True,text=True,timeout=60)
    (report/'console-compile.log').write_text(result.stdout+result.stderr);result.check_returncode()
    result=subprocess.run(['vvp',str(exe)],cwd=PROJECT,capture_output=True,text=True,timeout=1800)
    (report/'console-test.log').write_text(result.stdout+result.stderr);print(result.stdout);result.check_returncode()
    ppm_png(PROJECT/'console-screen.ppm',report/'console-screen.png')


def ppm_png(source,destination):
    values=source.read_text().split()
    assert values[0]=='P3' and values[3]=='255'
    width,height=map(int,values[1:3])
    assert 0<width<=4096 and 0<height<=2160
    raw=bytes(map(int,values[4:]));assert len(raw)==width*height*3
    def chunk(kind,data):return struct.pack('>I',len(data))+kind+data+struct.pack('>I',zlib.crc32(kind+data)&0xffffffff)
    filtered=b''.join(b'\0'+raw[y*width*3:(y+1)*width*3] for y in range(height))
    png=b'\x89PNG\r\n\x1a\n'+chunk(b'IHDR',struct.pack('>IIBBBBB',width,height,8,2,0,0,0))
    destination.write_bytes(png+chunk(b'IDAT',zlib.compress(filtered))+chunk(b'IEND',b''))


if __name__=='__main__':run()
