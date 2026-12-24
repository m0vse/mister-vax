"""Stage a successful CI image on a MiSTer over SSH without launching it."""
import argparse
import hashlib
import json
import re
from pathlib import Path
import subprocess
import tempfile
from check_mister_timing import validate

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

def stage(run_id, host, port, known_hosts):
    info = json.loads(subprocess.check_output([
        'gh','run','view',str(run_id),'--json','workflowName,headSha,status,conclusion,createdAt,jobs']))
    required = {'quartus','provenance','diagnostics','regression (rdm)','regression (integration)'}
    if (info['workflowName']!='MiSTer Quartus fit' or info['status']!='completed'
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
        if json.loads((path/'inputs.json').read_text())['source_revision']!=revision:
            raise SystemExit('Wrong source revision in fit')
        validate(json.loads((path/'result.json').read_text()),(path/'vax750.sta.rpt').read_text())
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
    args=parser.parse_args()
    stage(args.run,args.host,args.port,args.known_hosts)
