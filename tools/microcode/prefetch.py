"""Original 06B with explicit, bus-executed standalone MIC initialization.

This replaces the unavailable ROM-zero initialization boundary, not the test.
It never seeds RAM arrays or supplies expected prefetch data from the host.
"""
from .suite import CatalogDiagnostic
from .diagnostics import require
from .dcs import scramble, set_micro_parity, unscramble


class PrefetchDiagnostic(CatalogDiagnostic):
    def __init__(self, overlay, hardware, mapping, monitor):
        require(overlay.number == 0x6b, 'Prefetch adapter requires original 06B')
        self.monitor = monitor
        self.mic_initialized = False
        self.initialization_trace = []
        self.observations = {}
        super().__init__(overlay, hardware, mapping)
        pos = self.position(0x26c, 11)
        self.nop_word = unscramble(int.from_bytes(self.memory[pos:pos+10], 'little'), mapping)

    def initialize_mic(self):
        monitor = self.monitor
        # ECKAA OWN_STORAGE, LOAD_MEMSCAR/DISABLE_CMI: seven logical words.
        # Tape file offset differs from the listing's load address by 0x1a.
        require(monitor[0x20e:0x219].hex() == '00181004000264030008f7',
                'Original monitor initialization signature changed')
        records=[]
        for i in range(7):
            word=int.from_bytes(monitor[0x20e+i*11:0x218+i*11],'little')
            word=(word&~0x3fff)|(0x1800+i+1)
            records.append(scramble(set_micro_parity(word),self.bit_map).to_bytes(10,'little')+b'\xf7')
        word=(self.nop_word & ~0x3fff) | 0x1808
        records.append(scramble(set_micro_parity(word),self.bit_map).to_bytes(10,'little')+b'\x73')
        self.hardware.load_dcs(0,records)
        self.hardware.fetch_dcs_zero()
        self.hardware.command(32)
        self.hardware.burst_dcs(7)
        self.initialization_trace.extend(self.hardware.microinstruction_trace())
        self.hardware.command(31)
        # Explicit standalone precondition: invalidate both TB groups through
        # the actual WBUS, DPM microinstructions and MIC SRAM write controls.
        pos=self.position(0x26c,44)
        clear=[bytes(self.memory[pos+i*11:pos+(i+1)*11]) for i in range(4)]
        word=unscramble(int.from_bytes(clear[1][:10],'little'),self.bit_map)
        word=(word&~(1023<<48))|(0x364<<48)
        clear[1]=scramble(set_micro_parity(word),self.bit_map).to_bytes(10,'little')+b'\x57'
        clear[2]=scramble(set_micro_parity((self.nop_word & ~0x3fff)|0x1803),self.bit_map).to_bytes(10,'little')+b'\x77'
        self.hardware.load_dcs(0,clear)
        # Prime and drain the MA/write pipeline at the two endpoints.
        # The read-only tag scan below rejects incomplete initialization.
        for index in [0] + list(range(256)) + [255]:
            value=((index&127)<<9)|((index>>7)<<31)
            for j in range(4):self.hardware.write(0xf82c+j,(value>>(8*j))&255)
            self.hardware.fetch_dcs_zero(); self.hardware.burst_dcs(3)
            self.initialization_trace.extend(self.hardware.microinstruction_trace()); self.hardware.command(31)
        self.hardware.load_dcs(0,[r for r in self.dcs_image if r is not None])
        self.mic_initialized = True
        self.observations['after_tb_initialization'] = self.hardware.mic_observation()
        require(self.observations['after_tb_initialization']['invalid_tb_tags'] == 512,
                'Both actual TB tag groups must be known and invalid')

    def _execute(self, name, args):
        if name == 'FETCH_MIC_INSTR':
            if not self.mic_initialized:
                self.initialize_mic()
            require(args[1:] == b'\xff\xff' and args[0] < 64, 'Unsupported DCS fetch')
            self.execution.append({'operation': 'fetch', **self.hardware.fetch_dcs(args[0])})
        else:
            if name == 'LOAD_DCS' and self.mic_initialized and args[4] == 31:
                self.observations['before_prefetch'] = self.hardware.mic_observation()
                require(self.observations['before_prefetch']['invalid_cache_tags'] == 1024,
                        'Original cache initialization must invalidate all actual tags')
            super()._execute(name, args)

    def run(self, budget=10000):
        result = super().run(budget)
        self.observations['final'] = self.hardware.mic_observation()
        result.update(mic_observations=self.observations,
                      initialization_trace=self.initialization_trace,
                      full_cpu_initialization=False,
                      initialization_scope='Standalone DCS/WBUS execution; no ROM-zero or 8085 monitor boot',
                      timing_scope='Phase-equivalent CMK master/slave status; additional experimental request serialization; not ASIC timing proof',
                      request_spacing_resolved=False,
                      mic_controller='DC623/CMK; DC651/CML is not implemented')
        return result
