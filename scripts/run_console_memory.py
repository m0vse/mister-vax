"""Original ROM console deposits/examines physical RAM through native DPM/MIC RTL."""
import json,re
from pathlib import Path
from run_clock_diagnostic import ROOT,compile_clock_bridge
from run_wbus_diagnostic import original_file
from console_boot import generate_console_boot
from tools.microcode.rdm import RtlRdm
from tools.microcode.rom import verify,CACHE,manifest


def run():
    folder=ROOT/'reports/diagnostics/cmi-console-memory';folder.mkdir(parents=True,exist_ok=True)
    (folder/'execution.json').write_text('{"status":"incomplete"}\n')
    words,rom=verify((CACHE/manifest()['images']['unmodified']['filename']).read_bytes())
    executable,rtl=compile_clock_bridge(folder,with_rom=True,with_console=True,with_memory=True)
    responses=[]
    with RtlRdm(executable,folder/'rtl.log',cwd=rtl,response_timeout=60) as h:
        h.command(37)
        for vector in generate_console_boot(original_file('ECKAA.EXE'),words):
            op=vector>>32;address=vector>>16&65535;data=vector&255
            if op==3:h.command(3)
            elif op==1:h.write(address,data)
            elif op==2:
                mask=vector>>8&255
                if h.read_masked(address,mask)!=data:raise ValueError('Console bootstrap comparison failed')
            elif op==4:h.command(38,(vector&0x3fffff)//16)
            elif op==255:break
            else:raise ValueError('Unknown bootstrap operation')
        def receive():
            result=bytearray()
            while True:
                text=h.exchange(41)
                if text=='EMPTY':return bytes(result)
                if not re.fullmatch('CHAR [0-9a-fA-F]{2}',text):raise ValueError('Unknown console byte: '+text)
                result.append(int(text[5:],16))
        startup=receive()
        previous_transactions=int(h.exchange(43).split()[2])
        if b'00000000  03\r\n>>>' not in startup:raise ValueError('Original console prompt/PC missing: '+repr(startup))
        commands=[('D/P/L 1000 12345678','>>>',1),
            ('D/P/L 5000 89ABCDEF','>>>',1),('E/P/L 1000','12345678',1),
            ('D/P/B 1001 AA','>>>',1),('D/P/W 1002 BEEF','>>>',1),
            ('D/P/L 5000 89ABCDEF','>>>',1),('E/P/L 1000','BEEFAA78',1),
            ('E/P/L 5000','89ABCDEF',1),('E/P/L 200000','?20',0),
            ('E/P/L 1000','BEEFAA78',1)]
        for text,expected,expected_transactions in commands:
            output=b''
            for byte in (text+'\r').encode():
                h.command(40,0,byte);h.command(38,400);output+=receive()
            for _ in range(30):
                h.command(38,400);output+=receive()
                if output.endswith(b'>>>'):break
            transactions=int(h.exchange(43).split()[2])
            if transactions!=previous_transactions+expected_transactions:
                raise ValueError('Incorrect number of mapped CMI RAM transactions: '+text)
            previous_transactions=transactions
            print('ROM command',text,'->',repr(output),flush=True)
            if expected.encode() not in output or not output.endswith(b'>>>'):
                raise ValueError('Original console command failed: '+repr(output))
            responses.append({'command':text,'response':output.decode('ascii')})
        h.write(0xf802,0x60)
        trace=h.microinstruction_trace(limit=32768)
        for row in trace:
            if row['address']<0x1800 and int(row['word'],16)!=words[row['address']]:
                raise ValueError('Executed ROM word was modified')
        if not {0x879,0x001,0xc9a,0x884,0x8af,0x28}.issubset({r['address'] for r in trace}):
            raise ValueError('Original initialization and console paths not executed')
    result={'status':'passed','rom':rom,'startup':startup.decode('ascii'),
            'commands':responses,'executed_microinstructions':len(trace),
            'cmi_transactions':previous_transactions,
            'scope':'Unchanged ROM and native DPM/MIC/CCS; CMI RAM writes and forced cache-miss reads, including byte/word masks and nonexistent-memory recovery; maintenance entry, no cold boot/ECC' }
    (folder/'execution.json').write_text(json.dumps(result,indent=2)+'\n')
    print('PASS: unchanged ROM console, physical RAM longword/byte/word writes, cache-miss reads and ROM trace verified')
    return result


if __name__=='__main__':run()
