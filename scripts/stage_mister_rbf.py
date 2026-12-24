"""Stage a successful CI image on a MiSTer over SSH without launching it."""
import argparse
import hashlib
import json
import re
from pathlib import Path
import subprocess
import tempfile
from check_mister_timing import ROOT, validate

# Never expose a partial RBF to the menu or the SSH launcher's glob.
INSTALL = r'''
set -eu
cd /media/fat/_Computer
check() {
    actual=$(sha256sum "$1")
    [ "${actual%% *}" = "$expected" ]
}
if [ -e "$image" ]; then
    check "$image" || { echo "Refusing to overwrite a different image" >&2; exit 1; }
else
    tmp=$(mktemp .vax750-upload.XXXXXXXX)
    trap 'rm -f "$tmp"' EXIT
    cat > "$tmp"
    check "$tmp" || { echo "RBF transfer checksum failed" >&2; exit 1; }
    mv -n "$tmp" "$image"
    check "$image"
fi
sha256sum "$image"
'''

def verify_test_spans(inputs, reports, spans):
    """Accept targeted UART tests only on the same prepared design as the fit."""
    local = json.loads((reports/'inputs.json').read_text())
    for key in ('source_revision','generated_source_sha256','configuration_sha256','source_files'):
        if not inputs.get(key) or local.get(key)!=inputs[key]:
            raise SystemExit('Local build differs from fit: '+key)
    for span in spans:
        if not re.fullmatch(r'[0-9a-f]{3}-[0-9a-f]{3}',span):
            raise SystemExit('Use a hexadecimal span such as 01f-020')
        start,end = span.upper().split('-')
        directory = reports/'native-dpm'/span
        run = json.loads((directory/'execution.json').read_text())
        if (not run.get('passed') or not run.get('firmware_verified')
                or run.get('returncode')!=0 or (run.get('start'),run.get('end'))!=(start,end)
                or run.get('source_revision')!=inputs['source_revision']
                or run.get('generated_source_sha256')!=inputs['generated_source_sha256']):
            raise SystemExit('Missing passing monitor evidence for '+span)
        transcript = (directory/'terminal.txt').read_bytes()
        if (not transcript or transcript!=(directory/'serial.txt').read_bytes()
                or transcript!=run['terminal'].encode('ascii')):
            raise SystemExit('Serial evidence mismatch for '+span)


def stage(run_id, host, port, known_hosts, test_spans=()):
    info = json.loads(subprocess.check_output([
        'gh','run','view',str(run_id),'--json','workflowName,headSha,status,conclusion,createdAt,jobs']))
    required = {'quartus','provenance','diagnostics','regression (rdm)','regression (integration)'}
    if info['workflowName']!='MiSTer Quartus fit':
        raise SystemExit('Unexpected workflow')
    if test_spans:
        if not any(j['name']=='quartus' and j['conclusion']=='success' for j in info['jobs']):
            raise SystemExit('Require a successful Quartus job for test images')
    elif (info['status']!='completed'
            or info['conclusion']!='success' or not required.issubset({j['name'] for j in info['jobs']})
            or any(j['conclusion']!='success' for j in info['jobs'])):
        raise SystemExit('Require a completed green fit, monitor regressions and provenance')
    revision = info['headSha']
    date = info['createdAt'][:10].replace('-','')
    if not re.fullmatch('[0-9a-f]{40}',revision) or not re.fullmatch('[0-9]{8}',date):
        raise SystemExit('Cannot identify build')
    name = f'VAX750_{date}_{revision[:7]}.rbf'
    with tempfile.TemporaryDirectory() as folder:
        path = Path(folder)
        subprocess.run(['gh','run','download',str(run_id),'-n','mister-quartus-raw','-D',folder],check=True)
        inputs = json.loads((path/'inputs.json').read_text())
        if inputs['source_revision']!=revision:
            raise SystemExit('Wrong source revision in fit')
        validate(json.loads((path/'result.json').read_text()),(path/'vax750.sta.rpt').read_text())
        if test_spans:
            verify_test_spans(inputs,ROOT/'reports/mister',test_spans)
            print('Test image only. Full CI status:',info['status'],info['conclusion'],flush=True)
        data = (path/'vax750.rbf').read_bytes()
        if not data:
            raise SystemExit('Empty RBF')
        sha = hashlib.sha256(data).hexdigest()
        ssh = ['ssh','-p',str(port),'-o','BatchMode=yes','-o','StrictHostKeyChecking=yes',
               '-o','ConnectTimeout=10']
        if known_hosts:
            ssh += ['-o','UserKnownHostsFile='+str(known_hosts)]
        subprocess.run(ssh+['--',host,f'image={name}\nexpected={sha}\n'+INSTALL],
                       input=data,check=True,timeout=180)

if __name__=='__main__':
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument('run',type=int)
    parser.add_argument('host',help='root@MiSTer-address')
    parser.add_argument('--port',type=int,default=22)
    parser.add_argument('--known-hosts',type=Path)
    parser.add_argument('--test-span', action='append', default=[], type=str.lower,
                        help='Stage a test image after timing and this local UART span, independently of full CI (repeatable)')
    args=parser.parse_args()
    stage(args.run,args.host,args.port,args.known_hosts,args.test_span)
