"""Bounded execution of documented monitor forms across the DPM catalog.

Discovery does not synthesize missing hardware, preloads or expected data.
A candidate pass still needs source review before entering the CI pass manifest.
"""
from .diagnostics import require
from dataclasses import replace
from .execute import LongLiteralDiagnostic,LongLiteralIntegrityDiagnostic


class CatalogDiagnostic(LongLiteralIntegrityDiagnostic):
    requires_trap_flag=False
    allow_reinitialize=True
    extra_lengths={**LongLiteralDiagnostic.extra_lengths,'LOAD_FIELD':15,'SUB_TEST':1,
                   'IF_ERROR':tuple(range(4,17))}

    def __init__(self,overlay,hardware,mapping):
        self.number=overlay.number
        self.title=overlay.title
        require(not overlay.cache,'Cache/CMI preload hardware is unavailable')
        require(not overlay.rtemp,'RTEMP preloads require complete monitor initialization sequencing')
        original=overlay
        super().__init__(replace(overlay,rtemp=b'',cache=b'',dcs=b''),hardware,mapping)
        self.overlay=original
        self.hardware_trace=[]
        self.bursts=[]
        # Like dedicated test 006, start in a stopped standalone fixture.
        # This does not replace any original INIT instruction in the overlay.
        hardware.initialize_clock_fixture()
        self.initialized=True
        self.dcs_image=[None]*64
        if original.dcs:
            records=[original.dcs[i:i+11] for i in range(0,len(original.dcs),11)]
            hardware.load_dcs(0,records)
            self.dcs_image[:len(records)]=records
            self.loads.append({'subtest':None,'address':0,'records':[r.hex() for r in records],'preloaded':True})


    def _execute(self,name,args):
        if name=='BURST_CLOCK':
            require(args[1]==0 and args[0]<64,'Unsupported burst target')
            self.burst_target=args[0]
            require(self.loads and self.dcs_image[self.burst_target] is not None and not (self.dcs_image[self.burst_target][10]&4),
                    'Original DCS image has no STOP at requested target')
            self.execution.append({'operation':'burst',**self.hardware.burst_dcs(self.burst_target)})
            observation=self.execution[-1]
            trace=self.hardware.microinstruction_trace()
            if not trace or trace[-1]['address']!=0x1800+self.burst_target:
                raise RuntimeError('Actual final executed address differs from requested STOP')
            self.hardware_trace.extend(trace)
            require(len(self.hardware_trace)<=20000,'Diagnostic microinstruction budget exhausted')
            self.bursts.append({**observation,'microinstructions':len(trace)})
            self.hardware.command(31)
        elif name=='LOAD_DCS':
            LongLiteralDiagnostic._execute(self,name,args)
            load=self.loads[-1]
            records=[bytes.fromhex(r) for r in load['records']]
            self.dcs_image[load['address']:load['address']+len(records)]=records
        elif name=='SUB_TEST':
            self.subtest=args[0]
        elif name=='PATTERN_GEN' and args[3]==255:
            LongLiteralIntegrityDiagnostic._execute(self,name,args)
        else:
            LongLiteralDiagnostic._execute(self,name,args)

    def run(self,budget=10000):
        result=super().run(budget)
        result.update(microinstruction_trace=self.hardware_trace,bursts=self.bursts)
        return result
