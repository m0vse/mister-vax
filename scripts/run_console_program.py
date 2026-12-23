"""Execute deposited VAX MOVL/INCL/HALT via the unchanged ROM S/C commands."""
import json,re
import sys
from pathlib import Path
sys.path[:0]=[str(Path(__file__).resolve().parents[1]),str(Path(__file__).resolve().parent)]
from run_clock_diagnostic import ROOT,compile_clock_bridge
from run_wbus_diagnostic import original_file
from console_boot import generate_console_boot
from tools.microcode.rdm import RtlRdm
from tools.microcode.rom import verify,CACHE,manifest


def run():
    folder=ROOT/'reports/diagnostics/ram-program-execution';folder.mkdir(parents=True,exist_ok=True)
    (folder/'execution.json').write_text('{"status":"incomplete"}\n')
    words,rom=verify((CACHE/manifest()['images']['unmodified']['filename']).read_bytes())
    executable,rtl=compile_clock_bridge(folder,with_rom=True,with_console=True,with_memory=True)
    responses=[];trace=[]
    from ird_proms import validate_control_store
    validate_control_store(words)
    with RtlRdm(executable,folder/'rtl.log',cwd=rtl,response_timeout=60,simulator_args=('+program_trace='+str(folder/'cpu-trace.csv'),)) as h:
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
        def checkpoint():
            # Stop only while idle at a console prompt. Drain and clear the
            # observational trace through the existing RDM interface; no CPU
            # registers, RAM or firmware words are altered.
            h.write(0xf802,0x60)
            trace.extend(h.microinstruction_trace(limit=32768))
            h.command(31);h.write(0xf802,0)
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
        checkpoint()
        commands=[('D/P/L 1000 56788FD0','>>>',1),('D/P/L 1004 00501234','>>>',1),
            ('D/P/L 1008 000050D6','>>>',1),('D/G 0 0','>>>',0),('S 1000','00001008  06',None),
            ('E/G 0','12345678',None),('C','0000100B  06',None),('E/G 0','12345679',None)]
        for text,expected,expected_transactions in commands:
            output=b''
            for byte in (text+'\r').encode():
                h.command(40,0,byte);h.command(38,400);output+=receive()
            for _ in range(200):
                h.command(38,400);output+=receive()
                if output.endswith(b'>>>'):break
            transactions=int(h.exchange(43).split()[2])
            if expected_transactions is not None and transactions!=previous_transactions+expected_transactions:
                raise ValueError('Incorrect number of mapped CMI RAM transactions: '+text)
            previous_transactions=transactions
            print('ROM command',text,'->',repr(output),flush=True)
            if expected.encode() not in output or not output.endswith(b'>>>'):
                print('STATE',h.exchange(42),h.exchange(45),flush=True)
                h.write(0xf802,0x60)
                count=int(h.exchange(16,32768).split()[1])
                (folder/'last-trace.txt').write_text('\n'.join(h.exchange(16,n) for n in range(count)))
                raise ValueError('Original console command failed: '+repr(output))
            responses.append({'command':text,'response':output.decode('ascii')})
            checkpoint()
        h.write(0xf802,0x60)
        trace.extend(h.microinstruction_trace(limit=32768))
        for row in trace:
            if row['address']<0x1800 and int(row['word'],16)!=words[row['address']]:
                raise ValueError('Executed ROM word was modified')
        if not {0x879,0x001,0xc9a,0x884,0x8af,0xf1,0x243,0x310}.issubset({r['address'] for r in trace}):
            raise ValueError('Original initialization and console paths not executed')
    (folder/'trace.json').write_text(json.dumps(trace,indent=2)+'\n')
    result={'status':'passed','rom':rom,'startup':startup.decode('ascii'),
            'commands':responses,'executed_microinstructions':len(trace),
            'cmi_transactions':previous_transactions,
            'decoder_proms':json.loads((rtl/'rom/native-irdx-recovery.json').read_text()),
            'scope':'Native DPM/MIC/CCS, unchanged control-store ROM, reconstructed MOV/INC IRDX subset; original console START/CONTINUE, CMI RAM instruction fetch, register results and two HALTs; maintenance entry, not a complete ISA or cold boot' }
    (folder/'execution.json').write_text(json.dumps(result,indent=2)+'\n')
    print('PASS: original console START and CONTINUE execute RAM MOVL/INCL/HALT; R0 and saved PC verified')
    return result


if __name__=='__main__':run()
