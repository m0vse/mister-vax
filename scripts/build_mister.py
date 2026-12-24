"""Prepare and compile a pinned MiSTer/KA750 diagnostic fit experiment."""
import argparse
import hashlib
import json
import re
from pathlib import Path
import shutil
import subprocess
import sys
import tarfile
import time
from urllib.request import Request, urlopen

ROOT=Path(__file__).resolve().parents[1]
sys.path.insert(0,str(ROOT))
from prepare import prepare
from tools.microcode.rom import install

SPEC=json.loads((ROOT/'fpga/mister/framework.json').read_text())
PROJECT=ROOT/'build/mister'


def framework(fetch):
    archive=ROOT/'downloads/mister/template.tar.gz'
    if not archive.exists():
        if not fetch:
            raise ValueError('Missing MiSTer framework: use --fetch')
        url=f"https://api.github.com/repos/{SPEC['repository']}/tarball/{SPEC['commit']}"
        for attempt in range(3):
            try:
                with urlopen(Request(url,headers={'User-Agent':'mister-vax build'}),timeout=60) as response:
                    data=response.read(10*1024*1024)
                if hashlib.sha256(data).hexdigest()!=SPEC['archive_sha256']:
                    raise ValueError('MiSTer framework archive hash mismatch')
                archive.parent.mkdir(parents=True,exist_ok=True)
                archive.write_bytes(data)
                break
            except OSError:
                if attempt==2: raise
                time.sleep(2)
    if hashlib.sha256(archive.read_bytes()).hexdigest()!=SPEC['archive_sha256']:
        raise ValueError('MiSTer framework archive hash mismatch')
    with tarfile.open(archive) as tar:
        for member in tar.getmembers():
            relative=Path(*Path(member.name).parts[1:])
            if not relative.parts: continue
            if relative.is_absolute() or '..' in relative.parts or member.issym() or member.islnk():
                raise ValueError('Unsafe framework archive member')
            dest=PROJECT/relative
            if member.isdir(): dest.mkdir(parents=True,exist_ok=True)
            elif member.isfile():
                dest.parent.mkdir(parents=True,exist_ok=True)
                dest.write_bytes(tar.extractfile(member).read())


def prepare_project(fetch=False,clocked_memory=False,clocked_state=False,report=None,fp750=False):
    if PROJECT.exists(): shutil.rmtree(PROJECT)
    PROJECT.mkdir(parents=True)
    framework(fetch)
    from framework_video import adapt as adapt_framework_video
    video_adaptation=adapt_framework_video(PROJECT/'sys/ascal.vhd')
    # HPS video statistics were read directly from the video domain in
    # the framework. With separate core and pixel clocks, sample them twice
    # before the host's read mux. These values are observation only.
    hps=PROJECT/'sys/hps_io.sv'
    hps_text=hps.read_text()
    start=hps_text.index('module video_calc\n')
    end=hps_text.index('endmodule',start)
    video_calc=hps_text[start:end]
    fields={'vid_int':2,'vid_nres':8,'vid_hcnt':32,'vid_vcnt':32,
            'vid_ccnt':32,'vid_pixrep':8,'vid_de_h':16,'vid_de_v':8,'vid_fclks':24}
    mux_start=video_calc.index('always @(posedge clk_sys)')
    mux_end=video_calc.index('reg [31:0] vid_hcnt',mux_start)
    mux=video_calc[mux_start:mux_end]
    stages=[]
    for name,width in fields.items():
        mux=re.sub(r'\b'+name+r'\b',name+'_host',mux)
        stages.append(f'(* preserve, altera_attribute="-name SYNCHRONIZER_IDENTIFICATION FORCED_IF_ASYNCHRONOUS" *) reg [{width-1}:0] {name}_host_async;')
        stages.append(f'reg [{width-1}:0] {name}_host;')
        stages.append(f'always @(posedge clk_sys) begin {name}_host_async <= {name}; {name}_host <= {name}_host_async; end')
    # Place the new processes after the original declarations.
    video_calc=video_calc[:mux_start]+mux+video_calc[mux_end:]+'\n'.join(stages)+'\n'
    hps.write_text(hps_text[:start]+video_calc+hps_text[end:])
    # The framework supports independent pixel clocks. Synchronize the
    # infrequently changed OSD geometry and enable before pixel calculations.
    osd=PROJECT/'sys/osd.v'
    osd_text=osd.read_text()
    split=osd_text.index('(* direct_enable *) reg ce_pix;')
    host=osd_text[:split]
    pixels=osd_text[split:]
    osd_fields={'osd_enable':1,'info':1,'infoh':9,'infow':9,'infox':22,
                'infoy':22,'osd_h':22,'osd_t':22,'osd_w':22,'rot':2}
    stages=[]
    for name,width in osd_fields.items():
        pixels=re.sub(r'\b'+name+r'\b',name+'_pixel',pixels)
        stages.append(f'(* preserve, altera_attribute="-name SYNCHRONIZER_IDENTIFICATION FORCED_IF_ASYNCHRONOUS" *) reg [{width-1}:0] {name}_pixel_async;')
        stages.append(f'reg [{width-1}:0] {name}_pixel;')
        stages.append(f'always @(posedge clk_video) begin {name}_pixel_async <= {name}; {name}_pixel <= {name}_pixel_async; end')
    osd.write_text(host+'\n'.join(stages)+'\n'+pixels)
    # Keep the scaler's measurement clock running. Synchronize the slow
    # configuration enable into the respective video domains, then gate only
    # the measurement enables/data, never the PLL clock itself.
    top=PROJECT/'sys/sys_top.v'
    top_text=top.read_text()
    anchor='\twire [15:0] lltune;'
    if top_text.count(anchor)!=1:raise ValueError('HDMI configuration anchor changed')
    top_text=top_text.replace(anchor,anchor+"""
    (* preserve, altera_attribute="-name SYNCHRONIZER_IDENTIFICATION FORCED_IF_ASYNCHRONOUS" *)
    reg cfg_input_async=0, cfg_output_async=0;
    reg cfg_input=0,cfg_output=0;
    always @(posedge clk_ihdmi) begin
        cfg_input_async<=cfg_done;cfg_input<=cfg_input_async;
    end
    always @(posedge clk_hdmi) begin
        cfg_output_async<=cfg_done;cfg_output<=cfg_output_async;
    end
    wire [15:0] lltune_configured={lltune[15:6],
        lltune[5]&cfg_input,lltune[4]&cfg_output,lltune[3:0]&{4{cfg_input}}};
""")
    top_text=top_text.replace('.lltune({16{cfg_done}} & lltune)', '.lltune(lltune_configured)')
    aspect_start=top_text.index('always @(posedge clk_vid) begin\n\treg [11:0] hmini')
    aspect_end=top_text.index('\nend',aspect_start)+len('\nend')
    aspect=top_text[aspect_start:aspect_end]
    aspect_fields={'VSET':12,'HSET':12,'WIDTH':12,'HEIGHT':12,'HDMI_PR':1,
                   'arc1x':13,'arc1y':13,'arc2x':13,'arc2y':13,'LFB_EN':1,
                   'LFB_HMIN':12,'LFB_HMAX':12,'LFB_VMIN':12,'LFB_VMAX':12,
                   'FREESCALE':1,'LFB_FLT':1,'lowlat':1,'scaler_flt':3,'subcarrier':1}
    aspect_stages=[]
    for name,width in aspect_fields.items():
        aspect=re.sub(r'\b'+name+r'\b',name+'_aspect',aspect)
        aspect_stages.append(f'(* preserve, altera_attribute="-name SYNCHRONIZER_IDENTIFICATION FORCED_IF_ASYNCHRONOUS" *) reg [{width-1}:0] {name}_aspect_async;')
        aspect_stages.append(f'reg [{width-1}:0] {name}_aspect;')
        aspect_stages.append(f'always @(posedge clk_vid) begin {name}_aspect_async <= {name}; {name}_aspect <= {name}_aspect_async; end')
    top_text=top_text[:aspect_start]+'\n'.join(aspect_stages)+'\n'+aspect+top_text[aspect_end:]
    top_text=top_text.replace(".mode     ({~lowlat,LFB_EN ? LFB_FLT : |scaler_flt,2'b00})",
                              ".mode     ({~lowlat_aspect,LFB_EN_aspect ? LFB_FLT_aspect : |scaler_flt_aspect,2'b00})")
    # A pair of vertical-sync observations drives the HPS frame counter
    # and the HDMI configuration acknowledgement. Sample them in the host
    # clock before the framework's existing edge/deglitch logic.
    sync_anchor='wire io_strobe = ~rack & io_clk;'
    if top_text.count(sync_anchor)!=1:raise ValueError('Host sync anchor changed')
    top_text=top_text.replace(sync_anchor,sync_anchor+"""
    (* preserve, altera_attribute="-name SYNCHRONIZER_IDENTIFICATION FORCED_IF_ASYNCHRONOUS" *)
    reg vs_host_async=0,hdmi_vs_host_async=0;
    reg vs_host=0,hdmi_vs_host=0;
    always @(posedge clk_sys) begin
        vs_host_async<=vs_fix;vs_host<=vs_host_async;
        hdmi_vs_host_async<=HDMI_TX_VS;hdmi_vs_host<=hdmi_vs_host_async;
    end
""")
    for old,new in [('vs_d0 <= HDMI_TX_VS;', 'vs_d0 <= hdmi_vs_host;'),
                    ('if(vs_d0 == HDMI_TX_VS)', 'if(vs_d0 == hdmi_vs_host)'),
                    ('vs_r <= vs_fix;', 'vs_r <= vs_host;'),
                    ('if(vs_r == vs_fix)', 'if(vs_r == vs_host)'),
                    ('vsd  <= HDMI_TX_VS;', 'vsd  <= hdmi_vs_host;')]:
        if top_text.count(old)!=1:raise ValueError('Host sync use anchor changed: '+old)
        top_text=top_text.replace(old,new)
    top_text=top_text.replace("subcarrier & csync_en", "subcarrier_aspect & csync_en")
    top.write_text(top_text)
    # MiSTer routes CLK_VIDEO through PLL-only inputs of its clock muxes.
    # Reuse the official core PLL wrapper at the conservative bring-up clock
    # selected by the manifest instead of the template's 20MHz.
    pll=PROJECT/'rtl/pll/pll_0002.v'
    text=pll.read_text()
    old='.output_clock_frequency0("20.000000 MHz")'
    if text.count(old)!=1: raise ValueError('MiSTer core PLL frequency anchor changed')
    pll.write_text(text.replace(old,f'.output_clock_frequency0("{SPEC["core_clock_mhz"]:.6f} MHz")'))
    # A second, related PLL output drives the XGA raster. 50*13=650 MHz VCO,
    # divided by 26 and 10, permits exact 25 MHz core and 65 MHz pixel clocks.
    text=pll.read_text().replace('.number_of_clocks(1)','.number_of_clocks(2)')
    text=text.replace('.output_clock_frequency1("0 MHz")',f'.output_clock_frequency1("{SPEC["pixel_clock_mhz"]:.6f} MHz")')
    text=text.replace('output wire outclk_0,','output wire outclk_0,\n    output wire outclk_1,')
    text=text.replace('.outclk\t({outclk_0})','.outclk\t({outclk_1,outclk_0})')
    if 'outclk_1,outclk_0' not in text:raise ValueError('Pixel PLL output anchor changed')
    pll.write_text(text)
    wrapper=PROJECT/'rtl/pll.v';text=wrapper.read_text()
    if text.count('output wire  outclk_0,')!=1 or text.count('.outclk_0 (outclk_0),')!=1:
        raise ValueError('Core/pixel PLL wrapper anchors changed')
    text=text.replace('output wire  outclk_0,','output wire  outclk_1,\n        output wire  outclk_0,')
    text=text.replace('.outclk_0 (outclk_0),','.outclk_1 (outclk_1),\n        .outclk_0 (outclk_0),')
    wrapper.write_text(text)
    rtl,config=prepare('ka750')
    rom=install(rtl)
    shutil.copytree(rtl,PROJECT/'vax')
    ccs=PROJECT/'vax/src/ccs/ccs.v'
    text=ccs.read_text()
    old='$readmemh( "rom/ucode.hex", stor );'
    if text.count(old)!=1: raise ValueError('CCS ROM load anchor changed')
    ccs.write_text(text.replace(old,'$readmemh( "rom/ucode.hex", stor, 0, 6143 );'))
    # Quartus 17 mishandles whitespace in arguments of this nested token-paste
    # macro. Invoke the same byte macro directly; all pins and names are kept.
    scratchpad=PROJECT/'vax/src/dpm/spadrarray.v'
    text=scratchpad.read_text()
    for bank in ('tmp','gpr','ipr'):
        old=f'`R_RAM_BANK( {bank} )'
        if text.count(old)!=1: raise ValueError('Scratchpad macro anchor changed')
        text=text.replace(old,'\n'.join(f'`R_RAM_BYTE({bank},{i})' for i in (0,8,16,24)))
    scratchpad.write_text(text)
    # 74S189 has no power-up initialization guarantee. Quartus cannot
    # initialize the level-sensitive latch array used by the simulation model.
    ram=PROJECT/'vax/src/logic_ic/ram_16x4.v'
    text=ram.read_text()
    old="initial \n  for(j = 0; j < 16; j = j+1) \n    stor[j] = 4'b0;"
    if text.count(old)!=1: raise ValueError('Scratchpad initialization anchor changed')
    ram.write_text(text.replace(old,'// Physical SRAM contents are unspecified at power-up.'))
    # These blocks describe asynchronous active-high reset plus an edge clock.
    # The simulation source also wakes on reset release; FPGA flops require
    # the assertion edge to be explicit. No data/polarity/clock edge changes.
    for name,clock in [('mic/mic.v','cs_clk_l'),('dpm/dpath.v','buf_m_clk_l')]:
        path=PROJECT/'vax/src'/name
        text=path.read_text()
        old=f'always @ ( sac_reset_h or posedge {clock} )'
        if text.count(old)!=1: raise ValueError('Reset sensitivity anchor changed')
        path.write_text(text.replace(old,f'always @ ( posedge sac_reset_h or posedge {clock} )'))
    # All ROM references in the original boards are project-relative.
    shutil.copytree(rtl/'rom',PROJECT/'rom')
    from tools.microcode.bootrom import install as install_boot_roms
    boot_roms=install_boot_roms(PROJECT,fetch)
    for path in (ROOT/'fpga/mister').glob('*.sv'):
        shutil.copy2(path,PROJECT/path.name)
    shutil.copy2(ROOT/'fpga/mister/vax750.sdc',PROJECT/'vax750.sdc')
    shutil.copy2(ROOT/'fpga/mister/timing.tcl',PROJECT/'timing.tcl')
    from front_panel_art import generate
    panel_art=generate(PROJECT/'panel/front-panel.mem')
    from mister_programs import generate_vectors
    from front_panel_art import FONT
    vectors=generate_vectors()
    if len(vectors)>512:raise ValueError('Diagnostic ROM overflow')
    diag=PROJECT/'diagnostics';diag.mkdir()
    (diag/'cpu-tests.hex').write_text(''.join(f'{v:010x}\n' for v in vectors+[0]*(512-len(vectors))))
    # Release DCSCR HALT after CPU reset. INIT.MIC starts at CCS zero,
    # performs the power delay and microverify, then reads the panel.
    # Do not install a DCS program, change the PC or inject console keys.
    boot=[3<<32, (1<<32)|(0xf802<<16), 255<<32]
    (diag/'console-boot.hex').write_text(''.join(f'{v:010x}\n' for v in boot+[0]*(256-len(boot))))
    FONT=dict(FONT, **{'>':'10080402040810','<':'01020408040201',
        '?':'0E110102040004','=':'00001F001F0000','_':'0000000000001F',
        '+':'0004041F040400',',':'00000000000408','!':'04040404040004',
        '$':'040F140E051E04','(':'02040808080402',')':'08040202020408',
        '^':'040A1100000000','%':'19190204081313','&':'0C12140C15120D',
        '*':'00150E1F0E1500','|':'04040404040404',"'":'04040000000000',
        '"':'0A0A0000000000','\\':'10080804020201','[':'0E08080808080E',
        ']':'0E02020202020E','@':'0E11171517100F','#':'0A0A1F0A1F0A0A'})
    glyphs=[]
    for ch in range(128):
        glyph=FONT.get(chr(ch),FONT['?' if ch>=32 else ' '])
        glyphs += [int(glyph[y*2:y*2+2],16) for y in range(7)]+[0]
    (diag/'font.hex').write_text(''.join(f'{v:02x}\n' for v in glyphs))
    from terminal_font import hd_font
    (diag/'font-hd.hex').write_text(''.join(f'{v:02x}\n' for v in hd_font()))
    memory_mapping=None
    if clocked_memory:
        from fpga_memories import adapt
        memory_mapping=adapt(PROJECT/'vax',PROJECT/'ka750_system.sv')
    (PROJECT/'vax750.qpf').write_text('QUARTUS_VERSION = "17.0"\nPROJECT_REVISION = "vax750"\n')
    qsf=(PROJECT/'Template.qsf').read_text()
    qsf=qsf.replace('NUM_PARALLEL_PROCESSORS ALL','NUM_PARALLEL_PROCESSORS 2')
    (PROJECT/'vax750.qsf').write_text(qsf+('\nset_global_assignment -name OPTIMIZE_HOLD_TIMING \"ALL PATHS\"\n' if clocked_state else ''))
    sources=[]
    for board in ('dpm','mic','ccs','logic_ic'):
        sources+=sorted((PROJECT/'vax/src'/board).rglob('*.v'))
    for name in ('clock_registers','wbus_registers','control_store','control_store_pins',
                 'microcycle_control','cmi_maintenance'):
        source=ROOT/'models/ka750/rdm'/f'{name}.v'
        dest=PROJECT/'rdm'/source.name
        dest.parent.mkdir(exist_ok=True)
        shutil.copy2(source,dest)
        sources.append(dest)
    for name in ('console','timer','psl','power_fail'):
        dest=PROJECT/'ubi'/f'{name}.v';dest.parent.mkdir(exist_ok=True)
        shutil.copy2(ROOT/'models/ka750/ubi'/dest.name,dest);sources.append(dest)
    for name in ('ubi_registers.sv','ubi_dma.sv'):
        dest=PROJECT/'ubi'/name
        shutil.copy2(ROOT/'models/ka750/ubi'/name,dest);sources.append(dest)
    dest=PROJECT/'pcs750.sv'
    shutil.copy2(ROOT/'models/ka750/pcs/pcs750.sv',dest);sources.append(dest)
    dest=PROJECT/'f_add.sv'
    shutil.copy2(ROOT/'models/ka750/fpa/f_add.sv',dest);sources.append(dest)
    dest=PROJECT/'rh750.sv'
    shutil.copy2(ROOT/'models/ka750/mba/rh750.sv',dest);sources.append(dest)
    for name in ('ram_slave.sv','ram_arbiter.sv','ms750_ecc.sv','ms750_control.sv'):
        dest=PROJECT/name
        shutil.copy2(ROOT/'models/ka750/cmi'/name,dest);sources.append(dest)
    from tools.microcode.rdm_cpu import prepare as prepare_rdm_cpu
    from scripts.inspect_rdm_rom import run as inspect_rdm
    inspect_rdm(fetch)
    rdm_cpu,rdm_sources=prepare_rdm_cpu(fetch)
    for source in rdm_sources:
        dest=PROJECT/'rdm'/Path(source).name;shutil.copy2(source,dest);sources.append(dest)
        if dest.name=='i8085_cpu.v':
            text=dest.read_text();old='always @(posedge clk or negedge reset_n)'
            if text.count(old)!=1:raise ValueError('8085 FPGA reset anchor changed')
            dest.write_text(text.replace(old,'always @(posedge clk)'))
    for name in ('uart8251.v','uart_bank.v'):
        dest=PROJECT/'rdm'/name;shutil.copy2(ROOT/'models/ka750/rdm'/name,dest);sources.append(dest)
    shutil.copy2(ROOT/'downloads/rdm/RDM.mem',PROJECT/'rdm/RDM.mem')
    cartridge=(ROOT/'downloads/tu58/BE-S029O-DE.TAP').read_bytes()
    from tools.microcode.media import sha256
    media=next(row for row in json.loads((ROOT/'firmware/media.json').read_text()) if row['id']=='BE-S029O-DE')
    if len(cartridge)!=262144 or sha256(cartridge)!=media['sha256']:raise ValueError('RDM cartridge hash mismatch')
    (PROJECT/'rdm/cartridge.mem').write_text(''.join(f'{b:02x}\n' for b in cartridge))
    catalog=json.loads((ROOT/'firmware/cartridges.json').read_text())
    (PROJECT/'rdm/cartridge_labels.vh').write_text(''.join(
        f'            {i}:label_text="{Path(row["file"]).stem:11}";\n'
        for i,row in enumerate(catalog['cartridges'],1)))
    (PROJECT/'rdm/cartridge_crc.vh').write_text(''.join(
        f'                32\'h{row["crc32"]}:cartridge_label<={i};\n'
        for i,row in enumerate(catalog['cartridges'],1)))
    sources += [PROJECT/'rdm_system.sv',PROJECT/'tu58.sv']
    sources += [PROJECT/'ram_size.sv',PROJECT/'cmi_ddram.sv',PROJECT/'tu58_ddram.sv',PROJECT/'ddram_mux.sv']
    sources += [PROJECT/'video_timing.sv',PROJECT/'video_snapshot.sv']
    sources += [PROJECT/'console_boot.sv',PROJECT/'terminal.sv',PROJECT/'remote_uart.sv',PROJECT/'ka750_system.sv' ,PROJECT/'status_capture.sv',PROJECT/'panel_controls.sv',PROJECT/'panel_video.sv',PROJECT/'diagnostic_runner.sv',PROJECT/'console_video.sv',PROJECT/'emu.sv']
    if fp750:
        # sys_top instantiates emu with the default parameter. Preserve
        # explicit parameter overrides for the two simulation benches.
        wrapper=PROJECT/'emu.sv'
        body=wrapper.read_text()
        marker='parameter FP750_CONTROL=0'
        if body.count(marker)!=1:
            raise ValueError('Expected one FP750 presence parameter in emu')
        wrapper.write_text(body.replace(marker,'parameter FP750_CONTROL=1'))
    state_mapping=None
    if clocked_state:
        if not clocked_memory: raise ValueError('Clocked state requires clocked memories')
        from fpga_state import adapt as adapt_state
        # DPM13/14's bipolar stack receives the settled CS address at the
        # M CLK H write edge. Several reconstructed combinatorial drivers
        # are host-clock sampled, so the address can still be settling at
        # that edge. Commit the FPGA RAM write at the end of that same
        # M pulse, before the next micro-order's pointer/address updates.
        stack=PROJECT/'vax/src/logic_ic/ram_85S68.v'
        stack_text=stack.read_text()
        if stack_text.count('always @(posedge clk)')!=1:
            raise ValueError('Microstack write edge anchor changed')
        stack.write_text(stack_text.replace('always @(posedge clk)','always @(negedge clk)'))
        state_mapping=adapt_state(PROJECT,sources,include_headers=True)
        state_mapping['microstack_write']='settled CS address at end of M pulse'
        memory_mapping['sram_clock_edge']='rising'
        memory_mapping['write_sampling']='every active-enable rising fast-clock edge'
        shutil.copy2(ROOT/'fpga/mister/vax750-sampled.sdc',PROJECT/'vax750.sdc')
    with (PROJECT/'vax750.sdc').open('a') as constraints:
        constraints.write('\n'+(ROOT/'fpga/mister/video-cdc.sdc').read_text())
    qip=['set_global_assignment -name SEARCH_PATH vax/inc',
         'set_global_assignment -name VERILOG_MACRO "KA750_ROM=1"',
         'set_global_assignment -name SDC_FILE vax750.sdc']
    # Upstream .v files use SystemVerilog macro token pasting (``).
    qip += ['set_global_assignment -name SYSTEMVERILOG_FILE'+
            ' {'+p.relative_to(PROJECT).as_posix()+'}' for p in sources]
    (PROJECT/'files.qip').write_text('\n'.join(qip)+'\n')
    report=Path(report) if report is not None else ROOT/'reports/mister';report.mkdir(parents=True,exist_ok=True)
    revision=subprocess.run(['git','rev-parse','HEAD'],cwd=ROOT,capture_output=True,text=True)
    hashes={p.relative_to(PROJECT).as_posix():hashlib.sha256(p.read_bytes()).hexdigest()
            for p in sources+sorted((PROJECT/'vax/inc').glob('*.vh'))}
    (report/'inputs.json').write_text(json.dumps({
        'source_revision':revision.stdout.strip() if revision.returncode==0 else None,
        'generated_source_sha256':hashes,
        'native_dpm_spans':json.loads((ROOT/'firmware/native-dpm.json').read_text())['required_spans'],
        'native_mic_spans':json.loads((ROOT/'firmware/native-mic.json').read_text())['required_spans'],
        'configuration_sha256':{name:hashlib.sha256((PROJECT/name).read_bytes()).hexdigest()
            for name in ('vax750.sdc','files.qip','vax750.qsf','timing.tcl','diagnostics/cpu-tests.hex','diagnostics/font.hex','diagnostics/font-hd.hex','diagnostics/console-boot.hex',
                         'rtl/pll.v','rtl/pll/pll_0002.v','sys/hps_io.sv','sys/osd.v','sys/sys_top.v','panel/front-panel.mem','panel/pointers.mem','panel/label-regions.vh')+
                ('sys/ascal.vhd','rdm/RDM.mem','rdm/cartridge.mem','rdm/cartridge_labels.vh','rdm/cartridge_crc.vh')+tuple('rom/'+p.name for p in sorted((PROJECT/'rom').glob('*.hex')))},
        'cartridge_catalog':catalog,'rdm_cpu':rdm_cpu,'rdm_cartridge':media,'framework':SPEC,'rom':rom,'boot_roms':boot_roms,'experimental':config['experimental'],
        'instruction_decode_proms':json.loads((PROJECT/'rom/native-irdx-recovery.json').read_text()),
        'framework_video_adaptation':video_adaptation,
        'fp750_control':fp750,
        'clocked_memory_mapping':memory_mapping,
        'clocked_state_mapping':state_mapping,
        'front_panel_art':panel_art,
        'scope':'DPM/MIC/CCS plus functional RDM, UBI CON/TOK/INT PSL boundaries, CMI RAM, local terminal and MiSTer framework; maintenance-entry ROM console and MOV/INC subset, original RDM 8085 and TU58 monitor boot; experimental CMI-loaded PCS, partial ISA',
        'source_files':[p.relative_to(PROJECT).as_posix() for p in sources],
        'synthesis_adaptations':[
            'Expand nested R_RAM_BANK calls into identical R_RAM_BYTE calls for Quartus 17',
            'Remove simulation-only zero initialization from physical 74S189 scratchpad RAM',
            'Make active-high asynchronous simulation reset assertion edge explicit in MIC/DPM skew registers',
            'Use synchronous core-clock reset for the original 8085 FSM in the FPGA build'
        ]},indent=2)+'\n')
    print(PROJECT)
    return PROJECT


def summarize():
    folder=ROOT/'reports/mister';folder.mkdir(parents=True,exist_ok=True)
    out=PROJECT/'output_files'
    summaries={p.name:p.read_text(errors='replace') for p in out.glob('*.summary')}
    for p in out.glob('*'):
        if p.suffix in ('.rpt','.summary','.smsg','.rbf','.sof','.tsv'):
            shutil.copy2(p,folder/p.name)
    fitter=summaries.get('vax750.fit.summary','')
    slacks={}
    slack_file=out/'vax750.slacks.tsv'
    if slack_file.exists():
        # Accept TSV and a literal backslash-t representation.
        for line in slack_file.read_text().replace('\\t','\t').splitlines()[1:]:
            key,value=line.split('\t')
            try:slacks[key]=float(value)
            except ValueError:slacks[key]=None
    ucp=out/'vax750.unconstrained.rpt'
    ucp_text=ucp.read_text(errors='replace') if ucp.exists() else ''
    match=re.search(r';\s*Unconstrained Clocks\s*;\s*(\d+)',ucp_text)
    unconstrained_clocks=int(match[1]) if match else None
    unconstrained_ports={}
    for kind in ('Input','Output'):
        match=re.search(r';\s*Unconstrained '+kind+r' Port Paths\s*;\s*(\d+)',ucp_text)
        unconstrained_ports[kind.lower()]=int(match[1]) if match else None
    sta=out/'vax750.sta.rpt'
    sta_text=sta.read_text(errors='replace') if sta.exists() else ''
    # Include small loops reported as warnings, not only the large loops whose
    # delay estimation also produces a critical warning.
    loop_sizes=sorted(set(map(int,re.findall(r'(?:Found|Design contains) combinational loop of (\d+) nodes',sta_text))))
    analyzed_passed=(all(k in slacks and slacks[k] is not None and slacks[k]>=0
                         for k in ('setup','hold','recovery','removal'))) if slacks else None
    result={'summaries':summaries,
            'fit_successful':'Fitter Status : Successful' in fitter,
            'rbf_generated':(out/'vax750.rbf').exists(),
            'hardware_tested':False,
            'worst_slack_ns':slacks,
            'analyzed_timing_requirements_met':analyzed_passed,
            'unconstrained_clocks':unconstrained_clocks,
            'unconstrained_io_paths':unconstrained_ports,
            'combinational_loop_sizes':loop_sizes,
            'timing_closed':bool(analyzed_passed and sta.exists() and unconstrained_clocks==0 and
                                 all(n==0 for n in unconstrained_ports.values()) and not loop_sizes),
            'note':'Fit and timing reports require review; a generated RBF does not establish functional CPU behavior.'}
    (folder/'result.json').write_text(json.dumps(result,indent=2)+'\n')
    for name,body in summaries.items(): print(name+'\n'+body)
    return result


if __name__=='__main__':
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--fetch',action='store_true')
    parser.add_argument('--fp750',action='store_true',help='Fit experimental partial L0001 arithmetic hardware')
    parser.add_argument('--prepare-only',action='store_true')
    parser.add_argument('--summarize-only',action='store_true')
    parser.add_argument('--clocked-state',action='store_true',help='Sample original state events using the fast FPGA clock')
    parser.add_argument('--clocked-memory',action='store_true',help='Experimental fast-clock sampled SRAM and registered ROM reads')
    args=parser.parse_args()
    if args.summarize_only: summarize()
    else:
        prepare_project(args.fetch,args.clocked_memory,args.clocked_state,fp750=args.fp750)
        if not args.prepare_only:
            code=subprocess.call(['quartus_sh','--flow','compile','vax750'],cwd=PROJECT)
            if code==0:
                code=subprocess.call(['quartus_sta','-t','timing.tcl'],cwd=PROJECT)
            summarize()
            raise SystemExit(code)
