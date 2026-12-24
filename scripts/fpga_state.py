"""Opt-in sampled-state FPGA adaptation; native reconstruction stays unchanged.

Keep original D/JK/RS equations, priorities and gate polarities. Sample latch
windows and event edges with fpga_clk instead of routing data through FPGA
clock pins. This adds sampling latency, and is not electrical equivalence.
"""
import re
from pathlib import Path

STATE={'RSFF','LATCH_P','LATCH_N','FF_P','FF_N','FF_EN_P','FF_EN_N',
       'JKFF_P','JKFF_N','JKFF_RESET_P','JKFF_RESET_N','JKFF_PRESET_P',
       'FF_PRESET_P','FF_PRESET_N','FF_RESET_P','FF_RESET_N',
       'FF_RESET_EN_P','FF_PRESET_RESET_EN_P','FF_RESET_SZ_EN_P','ORDERLATCH_ORIG'}
HOST={'ka750_system':{'host_clk'},'rdm_clock_registers':{'host_clk'},
      'rdm_control_store':{'host_clk'},'rdm_wbus_registers':{'clk'},
      'rdm_microcycle_control':{'host_clk'},'rdm_cmi_maintenance':{'clk'}}

# These physical feedback receivers otherwise leave combinational cycles even
# after storage clocks are converted. Keep the original pin/driver equations;
# receive their settled values one fast clock later in the FPGA implementation.
FEEDBACK={'ka750_mic':('dpm_m_clk_en_h','dpm_d_clk_en_h'),
          'dc627_cak':('io_address_l',),
          'dc614_srk':('wmuxz_h',),
          'dc615_alk':('wbus_h','a_so31_l','a_so0_l','q_so31_l',
                       'q_so15_l','q_so7_l','q_so0_l'),
          'tlb':('pad_h',)}


def mask_comments(text):
    return re.sub(r'/\*.*?\*/|//[^\n]*',lambda m:' ' * len(m[0]),text,flags=re.S)


def arguments(text,start):
    depth=0;begin=start+1;args=[]
    for i in range(start,len(text)):
        c=text[i]
        if c in '({[':depth+=1
        elif c in ')}]':
            depth-=1
            if depth==0:
                args.append(text[begin:i].strip());return args,i+1
        elif c==',' and depth==1:args.append(text[begin:i].strip());begin=i+1
    raise ValueError('Unterminated state macro')


def adapt(project,sources,event_edge='rising',include_headers=False):
    project=Path(project)
    files=[p for p in sources if p.name not in ('emu.sv','ram_size.sv','cmi_ddram.sv','tu58_ddram.sv','ddram_mux.sv','ram_slave.sv','rh750.sv','pcs750.sv','f_add.sv','ram_arbiter.sv','ms750_ecc.sv','ms750_control.sv','ubi_registers.sv','ubi_dma.sv','power_fail.v','status_capture.sv','video_timing.sv','video_snapshot.sv','panel_controls.sv','panel_video.sv','diagnostic_runner.sv','console_video.sv','console_boot.sv','terminal.sv','remote_uart.sv','rdm_system.sv','tu58.sv','i8085_cpu.v','i8085_core_parity_opt.v','i8085_decode.v','uart8251.v','uart_bank.v')]
    headers=[project/'vax/inc/cycseq.vh'] if include_headers else []
    files += headers
    modules=set();stats={'state_macros':0,'edge_processes':0,'manual_latches':0,'modules':[],
                         'feedback_receivers':{}}
    texts={p:p.read_text() for p in files}
    for text in texts.values(): modules.update(re.findall(r'\bmodule\s+(\w+)',mask_comments(text)))
    for path,text in texts.items():
        # All nested modules get the same fast clock, including combinational
        # helpers, so a future storage process cannot acquire a floating clock.
        def port(m):
            if m[1]=='ka750_system':return m[0]
            if re.search(r'\bfpga_clk\b',m[2]):return m[0]
            return m[0].replace('(', '(input fpga_clk, ',1)
        text=re.sub(r'\bmodule\s+(\w+)\s*\(([^;]*?)\);',port,text)
        if path.name=='ka750_system.sv':
            # Parameterized top uses its existing host clock as the timebase.
            marker='    wire [79:0] ccs_word;'
            if text.count(marker)!=1:raise ValueError('Missing wrapper clock anchor')
            text=text.replace(marker,'    wire fpga_clk=host_clk;\n'+marker)
        for module in sorted(modules):
            if module=='ka750_system':continue
            pattern=r'\b'+module+r'\s+([\w`]+)\s*\(([^;]*?)\);'
            def connect(m):
                if '.fpga_clk(' in m[2]:return m[0]
                if not mask_comments(m[2]).replace('\\','').lstrip().startswith(('.', '`')):
                    return m[0].replace('(', '(fpga_clk, ',1)
                return m[0].replace('(', '(.fpga_clk(fpga_clk), ',1)
            text=re.sub(pattern,connect,text)
        # Expand state macros in this generated file only. Use the macro's
        # actual event semantics: upstream FF_RESET_N notably uses posedge.
        serial=0
        namespace=re.sub(r'\W','_',path.stem)
        def event_process(events,body,aliases=(),snapshots=()):
            nonlocal serial
            serial+=1;declarations=[];samples=[];conditions=[]
            for edge,signal in events:
                if signal=='fpga_clk' or signal in aliases:
                    if edge!='posedge':raise ValueError('Unexpected falling host clock')
                    conditions.append("1'b1");continue
                previous=f'_fpga_{namespace}_seen_{serial}_{len(samples)}'
                init=0 if edge=='posedge' else 1
                declarations.append(f'reg {previous}=1\'b{init};')
                samples.append(f'{previous} <= {signal};')
                conditions.append(f'(({signal}) && !{previous})' if edge=='posedge' else f'(!({signal}) && {previous})')
            if snapshots:
                primed=f'_fpga_{namespace}_primed_{serial}'
                declarations.append(f'reg {primed}=0;')
                samples.append(f'{primed} <= 1;')
            for tag,expression,width in snapshots:
                sampled=f'_fpga_{namespace}_sample_{serial}_{tag}'
                declarations.append(f'reg [{width}-1:0] {sampled};')
                samples.append(f'{sampled} <= {expression};')
                body=body.replace('__FPGA_'+tag+'__',f'({primed} ? {sampled} : ({expression}))')
            return '\n'.join(declarations)+ ('\nalways @(negedge fpga_clk) begin\n' if event_edge=='falling' else '\nalways @(posedge fpga_clk) begin\n')+ '\n'.join(samples)+ '\nif ('+' || '.join(conditions)+') begin\n'+body+'\nend\nend'
        # Manual genuine transparent/RS storage, not the surrounding decoders.
        manual={
            'sparbsarray.v':[r'always\s*@\s*\(phase_h or m_clk_l or en_h or slot_h or d_h\)'],
            'ram_85S68.v':[r'always\s*@\s*\*\s*(?=if\s*\(nOS\))'],
            'mic.v':[r'always\s*@\s*\(status_valid_h or b_clk_h\)',r'always\s*@\s*\(\s*mbus_l\[15\]\s+or\s+phase1_l\s*\)'],
            'cak.v':[r'always\s*@\s*\(\s*add_reg_ena_h\s+or\s+bus_h\s+or\s+prefetch_h\s*\)'],
            'prk.v':[r'always\s*@\s*\(\s*_lxs_s_h\s+or\s+_lxs_r_h\s*\)',
                      r'always\s*@\s*\(\s*init_h\s*,\s*status_valid_l\s*\)']}
        for pattern in manual.get(path.name,[]):
            text,count=re.subn(pattern,'always @(posedge fpga_clk)',text)
            if count!=1:raise ValueError('Manual latch anchor changed: '+pattern)
            stats['manual_latches']+=count
        if path.name=='prk.v':
            # The PREFETCH/NO PREFETCH equations include PREFETCH L feedback:
            # this is implicit order storage, not a feed-forward decoder.
            old='wire prefetch_h;'
            if text.count(old)!=1:raise ValueError('Missing PRK prefetch declaration')
            text=text.replace(old,'reg prefetch_h;')
            old='assign prefetch_h = ~no_prefetch_h & ~no_prefetch_a_h;'
            if text.count(old)!=1:raise ValueError('Missing PRK prefetch feedback equation')
            text=text.replace(old,'always @(posedge fpga_clk) prefetch_h <= ~no_prefetch_h & ~no_prefetch_a_h;')
            stats['manual_latches']+=1
        # Convert manual edge processes before expanding the sampled macros.
        declaration=re.search(r'\bmodule\s+(\w+)',mask_comments(text))
        aliases=HOST.get(declaration[1],set()) if declaration else set()
        masked=mask_comments(text)
        pattern=r'\balways\s*@\s*\(([^)]*\b(?:posedge|negedge)\b[^)]*)\)'
        replacements=[]
        for m in re.finditer(pattern,masked):
            spec=text[m.start(1):m.end(1)]
            events=re.findall(r'\b(posedge|negedge)\s+([\w.\[\]:]+)',spec)
            if not events or re.sub(r'\b(posedge|negedge)\s+[\w.\[\]:]+|\bor\b|[\s,]','',spec):
                raise ValueError('Unsupported sensitivity: '+spec)
            # fpga memory clock is already the sole physical timebase.
            if len(events)==1 and events[0][1] in ({'fpga_clk'}|set(aliases)):
                if events[0][0]=='negedge':
                    replacements.append((m.start(),m.end(),'always @(posedge fpga_clk)'))
                continue
            # Wrap a single Verilog statement without changing its contents.
            start=m.end();end=statement_end(text,start)
            body=text[start:end]
            replacements.append((m.start(),end,event_process(events,body,aliases)))
            stats['edge_processes']+=1
        for start,end,replacement in reversed(replacements):text=text[:start]+replacement+text[end:]
        pattern=r'`('+ '|'.join(sorted(STATE,key=len,reverse=True))+r')\s*\('
        while True:
            m=re.compile(pattern).search(mask_comments(text),max(0,mask_comments(text).find('module ')))
            if not m:break
            args,end=arguments(text,m.end()-1);name=m[1]
            if name=='ORDERLATCH_ORIG':
                _,enable,data,out=args
                body=f'if (~({data}) | (~({enable}) & ~({out}))) {out} <= 0; else if (({data}) & ({enable})) {out} <= 1;'
                replacement='always @(posedge fpga_clk) begin '+body+' end'
            elif name in ('LATCH_P','LATCH_N'):
                clock,data,out=args;gate=clock if name=='LATCH_P' else f'!({clock})'
                replacement=f'always @(posedge fpga_clk) if ({gate}) {out} <= {data};'
            elif name=='RSFF':
                preset,reset,out=args
                replacement=f'always @(posedge fpga_clk) if ({reset}) {out} <= 0; else if ({preset}) {out} <= 1;'
            else:
                out=args[-1];clock=args[1] if name=='FF_RESET_SZ_EN_P' else args[0]
                # FF_RESET_N's name disagrees with its original definition.
                edge='negedge' if name in ('FF_N','FF_EN_N','JKFF_N','JKFF_RESET_N','FF_PRESET_N') else 'posedge'
                events=[(edge,clock)]
                snapshots=[]
                if name.startswith('JKFF'):
                    j,k=args[-3:-1]
                    snapshots += [('J',j,'1'),('K',k,'1')]
                    body=f"case ({{__FPGA_J__,__FPGA_K__}}) 2'b00: {out}<={out}; 2'b01: {out}<=0; 2'b10: {out}<=1; 2'b11: {out}<=~{out}; endcase"
                else:
                    data=args[-2]
                    snapshots.append(('DATA',data,f'$bits({out})'))
                    body=f'{out} <= __FPGA_DATA__;'
                if name in ('FF_EN_P','FF_EN_N','FF_RESET_EN_P','FF_PRESET_RESET_EN_P','FF_RESET_SZ_EN_P'):
                    snapshots.append(('ENABLE',args[-3],'1'))
                    body=f'if (__FPGA_ENABLE__) begin {body} end'
                if name=='FF_PRESET_RESET_EN_P':
                    preset,reset=args[1:3]
                    events += [('posedge',reset),('posedge',preset)]
                    body=f'if ({reset}) {out}<=0; else if ({preset}) {out}<=1; else begin {body} end'
                elif 'PRESET' in name:
                    preset=args[1];events.append(('posedge',preset))
                    body=f'if ({preset}) {out}<=1; else begin {body} end'
                elif 'RESET' in name:
                    reset=args[2] if name=='FF_RESET_SZ_EN_P' else args[1]
                    events.append(('posedge',reset))
                    body=f'if ({reset}) {out}<=0; else begin {body} end'
                replacement=event_process(events,body,aliases,snapshots)
            text=text[:m.start()]+replacement+text[end:];stats['state_macros']+=1
        # Apply after event conversion so the sampling register is not itself
        # treated as a native clocked component. Only body uses are replaced;
        # interface pin names and connection expressions stay unchanged.
        declaration=re.search(r'\bmodule\s+(\w+)[\s\S]*?\);',mask_comments(text))
        if declaration and declaration[1] in FEEDBACK:
            pins=FEEDBACK[declaration[1]];body=text[declaration.end():]
            samples=[];ranges={}
            for pin in pins:
                port=re.search(r'\binput\s*(\[[^]]+\])?\s*'+pin+r'\b',text[:declaration.end()])
                if not port:
                    raise ValueError('Missing feedback receiver: '+pin)
                dimensions=port[1] or ''
                sampled='_fpga_feedback_'+pin
                body=re.sub(r'\b'+pin+r'\b',sampled,body)
                samples.append(f'reg {dimensions} {sampled};\nalways @(posedge fpga_clk) {sampled} <= {pin};')
                ranges[pin]=dimensions or 'scalar'
            text=text[:declaration.end()]+'\n'+'\n'.join(samples)+'\n'+body
            stats['feedback_receivers'][declaration[1]]=ranges
        path.write_text(text)
    if include_headers and set(stats['feedback_receivers'])!=set(FEEDBACK):
        raise ValueError('Incomplete FPGA feedback receiver coverage')
    stats['modules']=sorted(modules)
    stats['storage_headers']=[p.relative_to(project).as_posix() for p in headers]
    stats.update({'physical_clock':'fpga_clk; latches rising, events '+event_edge,'sampled_state':True,'data_alignment_fast_clocks':1,
                  'native_sources_changed':False,'electrical_equivalence_claimed':False})
    return stats


def statement_end(text,start):
    """Find end of a begin/end, case, if/else or simple procedural statement."""
    masked=mask_comments(text)
    def skip(i):
        while i<len(masked) and masked[i].isspace():i+=1
        return i
    def balanced(i):
        depth=0
        for j in range(i,len(masked)):
            if masked[j]=='(':depth+=1
            elif masked[j]==')':
                depth-=1
                if not depth:return j+1
        raise ValueError('Unclosed expression')
    def parse(i):
        i=skip(i)
        if masked.startswith('begin',i):
            depth=0
            for m in re.finditer(r'\b(begin|end)\b',masked[i:]):
                depth+=1 if m[1]=='begin' else -1
                if not depth:return i+m.end()
            raise ValueError('Unclosed begin')
        if re.match(r'case[zx]?\b',masked[i:]):
            depth=0
            for m in re.finditer(r'\b(case[zx]?|endcase)\b',masked[i:]):
                depth+=-1 if m[1]=='endcase' else 1
                if not depth:return i+m.end()
            raise ValueError('Unclosed case')
        if re.match(r'if\b',masked[i:]):
            j=balanced(skip(i+2));j=parse(j);next_=skip(j)
            return parse(next_+4) if re.match(r'else\b',masked[next_:]) else j
        j=masked.find(';',i)
        if j<0:raise ValueError('Unclosed assignment')
        return j+1
    return parse(start)
