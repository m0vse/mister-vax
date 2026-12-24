"""Exhaustively compare the actual original/prepared VHDL RGB functions."""
import json
import subprocess
import tarfile
from build_mister import ROOT,PROJECT,SPEC
from framework_video import function,SWEEP_LIMIT


def run():
    folder=ROOT/'reports/mister/framework-video';folder.mkdir(parents=True,exist_ok=True)
    (folder/'execution.json').write_text('{"status":"incomplete"}\n')
    archive=ROOT/'downloads/mister/template.tar.gz'
    import hashlib
    if hashlib.sha256(archive.read_bytes()).hexdigest()!=SPEC['archive_sha256']:
        raise ValueError('Framework archive mismatch')
    with tarfile.open(archive) as tar:
        names=[m for m in tar.getmembers() if m.name.endswith('/sys/ascal.vhd')]
        if len(names)!=1:raise ValueError('Original scaler source not unique')
        original=function(tar.extractfile(names[0]).read().decode().replace('\r\n','\n'))
    prepared_text=(PROJECT/'sys/ascal.vhd').read_text()
    prepared=function(prepared_text)
    if prepared==original:raise ValueError('Scaler optimization missing')
    if SWEEP_LIMIT not in prepared_text:raise ValueError('Scaler sweep optimization missing')
    bench="""library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
entity rgb_max_tb is end;
architecture test of rgb_max_tb is
    type type_pix is record r,g,b : unsigned(7 downto 0); end record;
"""+original.replace('FUNCTION poly_lum(','FUNCTION original_poly_lum(',1)+'\n'+prepared+'\n'+SWEEP_LIMIT+"""
begin
    process
        variable p : type_pix;
        variable rg_max, expected : natural;
        variable actual : unsigned(7 downto 0);
    begin
        for r in 0 to 255 loop
            p.r:=to_unsigned(r,8);
            for g in 0 to 255 loop
                p.g:=to_unsigned(g,8);
                if r>g then rg_max:=r;else rg_max:=g;end if;
                for b in 0 to 255 loop
                    p.b:=to_unsigned(b,8);
                    if b>rg_max then expected:=b;else expected:=rg_max;end if;
                    actual:=poly_lum(p);
                    assert actual=original_poly_lum(p) and actual=to_unsigned(expected,8)
                        report "RGB maximum mismatch" severity failure;
                end loop;
            end loop;
        end loop;
        report "PASS: all 16777216 RGB inputs, original and prepared VHDL";
        for total in 0 to 4095 loop
            for count in 0 to 4095 loop
                assert (count+1<total)=(count<sweep_limit(total))
                    report "Sweep limit mismatch" severity failure;
            end loop;
        end loop;
        report "PASS: all 16777216 sweep count and total combinations";
        std.env.finish;
    end process;
end;
"""
    (folder/'rgb_max_tb.vhd').write_text(bench)
    logs=[]
    for command in (['ghdl','-a','--std=08','rgb_max_tb.vhd'],
                    ['ghdl','-e','--std=08','rgb_max_tb'],
                    ['ghdl','-r','--std=08','rgb_max_tb','--assert-level=error']):
        result=subprocess.run(command,cwd=folder,capture_output=True,text=True,timeout=600)
        logs.append(result.stdout+result.stderr)
        (folder/'execution.log').write_text('\n'.join(logs));result.check_returncode()
    print(logs[-1],flush=True)
    exe=folder/'osd.vvp'
    subprocess.run(['iverilog','-g2012','-s','framework_osd_tb','-o',str(exe),
        str(ROOT/'tests/ka750/framework_osd_tb.sv'),str(PROJECT/'sys/osd.v')],check=True,timeout=30)
    result=subprocess.run(['vvp',str(exe)],capture_output=True,text=True,check=True,timeout=30)
    (folder/'osd.log').write_text(result.stdout+result.stderr)
    print(result.stdout,flush=True)
    report={'status':'passed','osd_configuration_crossing':True,'rgb_inputs':16777216,'sweep_inputs':16777216,'framework_commit':SPEC['commit'],
        'original_function_sha256':hashlib.sha256(original.encode()).hexdigest(),
        'prepared_function_sha256':hashlib.sha256(prepared.encode()).hexdigest(),
        'scope':'Exhaustive binary pixel equivalence; no pipeline, clock or constraints changed'}
    (folder/'execution.json').write_text(json.dumps(report,indent=2)+'\n')
    return report


if __name__=='__main__':run()
