"""Require measured slack and complete internal clock coverage, without waivers."""
import json
import re
from build_mister import ROOT


def validate(result,sta_text):
    if not result.get('fit_successful') or not result.get('rbf_generated'):
        raise RuntimeError('Missing fitted/assembled image')
    if not result.get('analyzed_timing_requirements_met'):
        raise RuntimeError('Analyzed timing requirements failed: '+str(result.get('worst_slack_ns')))
    if result.get('unconstrained_clocks')!=0:
        raise RuntimeError('Internal clock coverage is incomplete: '+str(result.get('unconstrained_clocks')))
    if result.get('combinational_loop_sizes'):
        raise RuntimeError('Combinational loops remain: '+str(result['combinational_loop_sizes']))
    # Independent guard against a summary-parser omission: small loops can
    # produce only 332125, without the large-loop critical warning 332081.
    if re.search(r'Warning\s*\(332(?:125|081)\)',sta_text):
        raise RuntimeError('Combinational loop warning remains in the raw TimeQuest report')


def run():
    report=ROOT/'reports/mister'
    result=json.loads((report/'result.json').read_text())
    validate(result,(report/'vax750.sta.rpt').read_text())
    print('PASS: fitted/assembled image, analyzed setup/hold/recovery/removal, no unconstrained clocks or combinational loops')
    print('External I/O timing coverage and hardware validation remain separately reported.')

if __name__=='__main__':run()
