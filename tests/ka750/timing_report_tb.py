"""Reject raw small-loop warnings even if a summary incorrectly reports none."""
from pathlib import Path
import sys
sys.path.insert(0,str(Path(__file__).resolve().parents[2]/'scripts'))
from check_mister_timing import validate

clean={'fit_successful':True,'rbf_generated':True,
       'analyzed_timing_requirements_met':True,'unconstrained_clocks':0,
       'combinational_loop_sizes':[]}
validate(clean,'TimeQuest Timing Analyzer Summary')
for warning in (
    'Warning (332125): Found combinational loop of 4 nodes',
    'Critical Warning (332081): Design contains combinational loop of 173 nodes.'):
    try:validate(clean,warning)
    except RuntimeError:pass
    else:raise AssertionError('Raw loop warning escaped the timing gate')
for field,value in [('unconstrained_clocks',1),('unconstrained_clocks',None),
                    ('analyzed_timing_requirements_met',False),
                    ('combinational_loop_sizes',[4]),('rbf_generated',False)]:
    try:validate({**clean,field:value},'')
    except RuntimeError:pass
    else:raise AssertionError('Invalid timing evidence escaped the gate: '+field)
print('PASS: raw small/large loop warnings, clock coverage and timing evidence negative probes')
