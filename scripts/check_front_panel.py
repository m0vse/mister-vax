"""Verify the panel controls against DPM branch muxes and render real video RTL."""
import json
import subprocess
from build_mister import ROOT,PROJECT


def run():
    report=ROOT/'reports/mister'
    inputs=json.loads((report/'inputs.json').read_text())
    sources=[str(PROJECT/p) for p in inputs['source_files'] if p!='emu.sv']
    for top in ('front_panel_tb','front_panel_video_tb','front_panel_emu_tb'):
        exe=report/(top+'.vvp')
        result=subprocess.run(['iverilog','-g2012','-DKA750_ROM','-I',str(PROJECT/'vax/inc'),
            '-I',str(PROJECT),'-s',top,'-o',str(exe),str(ROOT/'tests/ka750'/(top+'.sv'))]+sources+
            ([str(PROJECT/'emu.sv')] if top=='front_panel_emu_tb' else []),
            capture_output=True,text=True,timeout=60)
        (report/(top+'-compile.log')).write_text(result.stdout+result.stderr)
        result.check_returncode()
        result=subprocess.run(['vvp',str(exe)],cwd=PROJECT,capture_output=True,text=True,timeout=30)
        (report/(top+'-test.log')).write_text(result.stdout+result.stderr)
        print(result.stdout);result.check_returncode()
    # Portable PNG conversion of the actual simulated RGB stream, stdlib only.
    import struct,zlib
    values=(PROJECT/'front-panel.ppm').read_text().split()
    assert values[:4]==['P3','640','128','255']
    raw=bytes(map(int,values[4:]));assert len(raw)==640*128*3
    def chunk(kind,data):
        return struct.pack('>I',len(data))+kind+data+struct.pack('>I',zlib.crc32(kind+data)&0xffffffff)
    filtered=b''.join(b'\x00'+raw[y*1920:(y+1)*1920] for y in range(128))
    png=b'\x89PNG\r\n\x1a\n'+chunk(b'IHDR',struct.pack('>IIBBBBB',640,128,8,2,0,0,0))
    png+=chunk(b'IDAT',zlib.compress(filtered))+chunk(b'IEND',b'')
    (report/'front-panel.png').write_bytes(png)

if __name__=='__main__': run()
