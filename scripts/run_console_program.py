"""Execute native integer RAM programs through the unchanged console ROM."""
import json,re
import sys
from pathlib import Path
sys.path[:0]=[str(Path(__file__).resolve().parents[1]),str(Path(__file__).resolve().parent)]
from run_clock_diagnostic import ROOT,compile_clock_bridge
from run_wbus_diagnostic import original_file
from console_boot import generate_console_boot
from tools.microcode.rdm import RtlRdm
from tools.microcode.rom import verify,CACHE,manifest


def run(selected=None):
    folder=ROOT/'reports/diagnostics/ram-program-execution';
    if selected:folder=folder/selected
    folder.mkdir(parents=True,exist_ok=True)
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
        # Hand-encoded VAX instructions; the host only deposits bytes and
        # compares console results. Execution remains in the original ROM/RTL.
        programs=[
            ('integer-registers',0x1100,
             'd450 c00550 c1075051 c20251 c3015152 d752 c81052 ca0852 cc0352 '
             'd25253 ce5254 d455 d550 d10550 1307 d08fefbeadde55 '
             'd00356 d756 00',
             {0:5,1:10,2:0x13,3:0xffffffec,4:0xffffffed,5:0,6:2}),
            ('integer-memory',0x1200,
             'd08f0020000057 d00767 c00567 c3026758 c9105867 cb026759 '
             'cd08595a d45b d3105a 1207 d08fefbeadde5b 00',
             {8:10,9:0x18,10:0x10,11:0}),
            ('byte-word-conversions',0x1300,
             'd08f4433221150 d08f8877665551 908f8050 b08f018051 9a5052 3c5153 9650 b651 985054 325155 00',
             {0:0x11223381,1:0x55668002,2:0x80,3:0x8001,4:0xffffff81,5:0xffff8002}),
            ('carry-overflow-branches',0x1400,
             'd08fffffffff50 d650 1f01 00 1301 00 '
             'd08fffffff7f50 d650 1d01 00 1e01 00 '
             'd15001 1901 00 d450 c20150 1f01 00 00',
             {0:0xffffffff}),
        ]
        programs += [('backward-branch',0x1500,'d00356 01 d756 12fc 00',{6:0}),
                     ('unaligned-backward-branch',0x1600,'d00356 d756 12fc 00',{6:0})]
        programs += [('byte-memory-autoincrement',0x1700,
            'd08f0020000057 d08f4433221167 908faa87 908fbb87 908fcc87 908fdd87 d08f0020000056 d06650 '
            '9a8651 9a8652 9a8653 9a8654 00',
            {0:0xddccbbaa,1:0xaa,2:0xbb,3:0xcc,4:0xdd,6:0x2004,7:0x2004})]
        programs += [('movc3',0x1800,
            'd08f0020000056 d08f0021000057 d08f0001020366 d08f04050607a604 28086667 d06758 d0a70459 00',
            {8:0x03020100,9:0x07060504})]
        programs += [('calls',0x1900,
            'd08f003000005e dd8fefbe0000 fb019f20190000 1114 '
            '00000000000000000000 0000 d0ac0458 d06c59 04 00',
            {8:0xbeef,9:1})]
        programs += [('calls-relative',0x1a00,
            'd08f003000005e dd8fefbe0000 fb01cf0f00 1119 '
            '00000000000000000000000000 1403 d0ac0456 d06c57 d452 04 00',
            {6:0xbeef,7:1})]
        if selected:
            programs=[p for p in programs if p[0]==selected]
            if not programs:raise ValueError('Unknown RAM program: '+selected)
            commands=[]
        for name,address,encoding,registers in programs:
            code=bytes.fromhex(encoding)
            for offset in range(0,len(code),4):
                value=int.from_bytes(code[offset:offset+4].ljust(4,b'\0'),'little')
                commands.append((f'D/P/L {address+offset:X} {value:08X}','>>>',1))
            commands.append((f'S {address:X}',f'{address+len(code):08X}  06',None))
            for register,value in registers.items():
                commands.append((f'E/G {register:X}',f'{value:08X}',None))
            if name=='integer-memory':commands.append(('E/P/L 2000','0000001A',None))
            if name=='byte-memory-autoincrement':commands.append(('E/P/L 2000','DDCCBBAA',None))
            if name=='movc3':
                commands.extend((('E/P/L 2100','03020100',None),('E/P/L 2104','07060504',None)))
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
            matched=expected.encode() in output
            if text.startswith('E/G ') or text.startswith('E/P/L '):
                # Compare the returned value, never the echoed address field.
                space='G' if text.startswith('E/G ') else 'P'
                address=int(text.split()[-1],16)
                row=re.search(rb'\b'+space.encode()+rb'\s+([0-9A-F]{8})\s+([0-9A-F]{8})',output)
                matched=row is not None and int(row[1],16)==address and row[2].decode()==expected
            if not matched or not output.endswith(b'>>>'):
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
        if not ({0x879,0x001,0xc9a,0x884,0x8af,0x310} | (set() if selected else {0xf1,0x243})).issubset({r['address'] for r in trace}):
            raise ValueError('Original initialization and console paths not executed')
    (folder/'trace.json').write_text(json.dumps(trace,indent=2)+'\n')
    result={'status':'passed','rom':rom,'startup':startup.decode('ascii'),
            'commands':responses,'executed_microinstructions':len(trace),
            'cmi_transactions':previous_transactions,
            'programs':[{'name':n,'address':a,'bytes':bytes.fromhex(b).hex(),'expected_registers':r} for n,a,b,r in programs],
            'decoder_proms':json.loads((rtl/'rom/native-irdx-recovery.json').read_text()),
            'scope':'Native DPM/MIC/CCS, original control-store ROM, recovered native decode PROMs; original console START/CONTINUE, RAM instruction fetch, byte stores with autoincrement, integer register results, data-size transitions, MOVC3 and carry/overflow/branch checks via maintenance entry',
            'unverified_paths':['Native decode recovery does not establish execution coverage for all instructions'] }
    (folder/'execution.json').write_text(json.dumps(result,indent=2)+'\n')
    print('PASS: unchanged console ROM executes '+', '.join(p[0] for p in programs)+'; register values, HALT PCs and original ROM words verified')
    return result


if __name__=='__main__':
    import argparse
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--program',help='Run one named RAM program for focused diagnosis')
    run(parser.parse_args().program)
