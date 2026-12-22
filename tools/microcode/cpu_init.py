"""Original ROM IN.INIT and ECKAA reset/FETCH_0/CMI-disable sequencing.

The DCS caller is an explicit harness; every instruction inside the ROM routine
comes unchanged from the pinned physical dump. No host SRAM initialization.
"""
from collections import Counter
from .diagnostics import require
from .dcs import scramble, set_micro_parity
from .rom import CACHE, manifest, verify


class CpuInitialization:
    def __init__(self, hardware, mapping, monitor):
        self.hardware=hardware;self.mapping=mapping;self.monitor=monitor
        spec=manifest()
        self.words,self.rom_verification=verify((CACHE/spec['images']['unmodified']['filename']).read_bytes())
        self.stages=[]

    def record(self, word, cf):
        return scramble(set_micro_parity(word),self.mapping).to_bytes(10,'little')+bytes([cf])

    def fetch_rom(self, address=0):
        h=self.hardware
        h.write(0xf802,0xea);h.write(0xf802,0xe8)
        h.write(0xf804,address&255);h.write(0xf805,address>>8)
        h.write(0xf802,0xa8);h.write(0xf802,0xe8);h.write(0xf802,0x60)
        h.write(0xf804,0);h.write(0xf805,0)

    def monitor_reset_fetch_zero(self):
        h=self.hardware
        # ECKAA CPU_INIT (PDF112) DC LOW assert/release, FETCH_0 (PDF113).
        h.write(0xf81d,0x05)  # Original TRAP_OFF | RES_ENABLE maintenance byte.
        h.write(0xf802,0x60)
        h.write(0xf81e,0x40);h.write(0xf81e,0)
        h.command(31)  # Clear the read-only trace, not CPU state.
        self.fetch_rom(0)
        trace=h.microinstruction_trace(limit=32768)
        require(trace and all(r['address']==0 and int(r['word'],16)==self.words[0] for r in trace),
                'FETCH_0 did not fetch the physical ROM word zero')
        h.command(31)
        self.stages.append({'stage':'ECKAA_CPU_INIT_FETCH_0','trace':trace})

    def disable_cmi(self):
        h=self.hardware;monitor=self.monitor
        require(monitor[0x20e:0x219].hex()=='00181004000264030008f7',
                'Original ECKAA LOAD_MEMSCAR signature changed')
        records=[]
        for i in range(7):
            word=int.from_bytes(monitor[0x20e+i*11:0x218+i*11],'little')
            records.append(self.record((word&~0x3fff)|(0x1801+i),0xf7))
        records.append(self.record(0xc8000364030004701808,0x73))
        h.load_dcs(0,records);h.fetch_dcs_zero();h.burst_dcs(7)
        trace=h.microinstruction_trace(limit=32768)
        require([r['address'] for r in trace]==list(range(0x1800,0x1808)),
                'Original CMI-disable helper did not execute all seven words and its STOP')
        h.command(31)
        self.stages.append({'stage':'ECKAA_DISABLE_CMI','trace':trace})

    def run(self,oscillator_budget=100000):
        h=self.hardware
        h.command(37)  # Connect actual CCS and MIC before any FETCH clocks.
        self.monitor_reset_fetch_zero();self.disable_cmi()
        # CALL IN.INIT (0879), then STOP on its RETURN[1] to 1801.
        h.load_dcs(0,[self.record(0xc8000364030004704879,0x77),
                      self.record(0xc8000364030004701802,0x73)])
        h.fetch_dcs_zero();h.write(0xf802,0)
        h.command(38,oscillator_budget)  # Allow the real oscillator/STOP logic to run.
        require(h.read_masked(0xf806,0x80)==0x80,'Original ROM initialization did not return and stop')
        trace=h.microinstruction_trace(limit=32768)
        require(len(trace)==2979,'Original ROM initialization execution length changed')
        require(trace[0]['address']==0x1800 and trace[-1]['address']==0x1801,
                'ROM initialization did not return to the DCS caller')
        for row in trace:
            address=row['address']
            if address<0x1800:
                require(int(row['word'],16)==self.words[address],'Executed ROM word changed')
        counts=Counter(r['address'] for r in trace)
        require(counts[0x879]==1 and counts[0x84e]==1024 and counts[0x882]==1024 and counts[0x7e0]==768,
                'Original ROM initialization loop counts changed')
        observation=h.mic_observation()
        require(observation['invalid_tb_tags']==512,'ROM did not initialize both actual TB tag banks')
        require(observation['proc_init_pulses']>=2,'Original processor-initialize bus function was not observed')
        self.stages.append({'stage':'ROM_IN.INIT','entry':0x879,'trace':trace,
                            'observations':observation,'loop_counts':{f'{a:04x}':counts[a] for a in (0x84e,0x882,0x7e0)}})
        h.write(0xf802,0x62);h.write(0xf802,0x60);h.command(31)
        # Match diagnostic entry from an initialized system: original monitor
        # reset, disable CMI, then fetch zero. This clears outstanding CMI state.
        self.monitor_reset_fetch_zero();self.disable_cmi();self.fetch_rom(0)
        final_fetch=h.microinstruction_trace(limit=32768);h.command(31)
        require(final_fetch and all(r['address']==0 and int(r['word'],16)==self.words[0] for r in final_fetch),
                'Final FETCH_0 did not fetch the physical ROM word zero')
        self.stages.append({'stage':'ECKAA_final_FETCH_0','trace':final_fetch})
        return {'rom_verification':self.rom_verification,'stages':self.stages,
                'original_rom_initialization_executed':True,
                'scope':'Original DPM/MIC ROM routine and monitor MMIO sequence; UBI console/timer side effects and complete 8085 boot not modeled'}
