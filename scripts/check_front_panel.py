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
            '-I',str(PROJECT),'-I',str(ROOT/'tests/ka750'),'-s',top,'-o',str(exe),str(ROOT/'tests/ka750'/(top+'.sv'))]+sources+
            ([str(PROJECT/'emu.sv')] if top=='front_panel_emu_tb' else []),
            capture_output=True,text=True,timeout=60)
        (report/(top+'-compile.log')).write_text(result.stdout+result.stderr)
        result.check_returncode()
        result=subprocess.run(['vvp',str(exe)],cwd=PROJECT,capture_output=True,text=True,timeout=30)
        (report/(top+'-test.log')).write_text(result.stdout+result.stderr)
        print(result.stdout);result.check_returncode()
    from check_mister_console import ppm_png
    ppm_png(PROJECT/'front-panel.ppm',report/'front-panel.png')

if __name__=='__main__':run()
