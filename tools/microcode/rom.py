"""Strict verification and installation of the upstream physical KA750 ROM."""
import hashlib
import json
from pathlib import Path
import re
from .dcs import set_micro_parity
ROOT = Path(__file__).resolve().parents[2]
CACHE = ROOT/'downloads/ka750/upstream-f5d6569'


def manifest():
    return json.loads((ROOT/'firmware/ka750-rom.json').read_text())


def verify(data, kind='unmodified'):
    spec = manifest()
    digest = hashlib.sha256(data).hexdigest()
    if digest != spec['images'][kind]['sha256']:
        raise ValueError('KA750 ROM hash mismatch: '+kind)
    lines = data.decode('ascii').splitlines()
    if len(lines) != spec['words'] or any(not re.fullmatch('[0-9a-fA-F]{20}', line) for line in lines):
        raise ValueError('KA750 ROM shape mismatch')
    words = [int(line,16) for line in lines]
    bad = [f'{i:04x}' for i,w in enumerate(words) if set_micro_parity(w) != w]
    if bad != spec['intentional_parity_errors']:
        raise ValueError('Unexpected KA750 ROM parity exceptions')
    fragment = json.loads((ROOT/'firmware/microverify-bus-fragment.json').read_text())['words81']
    if any(words[int(a,16)] != int(w,16) & ((1<<80)-1) for a,w in fragment.items()):
        raise ValueError('ROM differs from independently scan-verified fragment')
    return words, {'kind':kind, 'sha256':digest, 'words':len(words),
                   'parity_exception_addresses':bad, 'scan_verified_words_matched':len(fragment),
                   'scope':spec['verification_scope']}


def install(rtl):
    spec = manifest()
    source = CACHE/spec['images']['unmodified']['filename']
    data = source.read_bytes()
    words, report = verify(data)
    from scripts.ird_proms import validate_control_store
    validate_control_store(words)
    (rtl/'rom/ucode.hex').write_bytes(data)
    return report
