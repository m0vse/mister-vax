"""Require measured slack and complete internal clock coverage, without waivers."""
import json
from build_mister import ROOT


def run():
    result=json.loads((ROOT/'reports/mister/result.json').read_text())
    if not result.get('fit_successful') or not result.get('rbf_generated'):
        raise RuntimeError('Missing fitted/assembled image')
    if not result.get('analyzed_timing_requirements_met'):
        raise RuntimeError('Analyzed timing requirements failed: '+str(result.get('worst_slack_ns')))
    if result.get('unconstrained_clocks')!=0:
        raise RuntimeError('Internal clock coverage is incomplete: '+str(result.get('unconstrained_clocks')))
    if result.get('combinational_loop_sizes'):
        raise RuntimeError('Combinational loops remain: '+str(result['combinational_loop_sizes']))
    print('PASS: fitted/assembled image, analyzed setup/hold/recovery/removal, no unconstrained clocks or combinational loops')
    print('External I/O timing coverage and hardware validation remain separately reported.')

if __name__=='__main__':run()
