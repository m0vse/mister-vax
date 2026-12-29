"""Add the VAX bridge to a clean upstream Main_MiSTer tree."""
from pathlib import Path
import shutil
import sys

root = Path(sys.argv[1])
src = root / 'user_io.cpp'
body = src.read_text()
target = root / 'support/vax'
if target.exists() or 'vax_enet' in body or 'is_vax(' in body:
    sys.exit('Existing VAX integration found. Check upstream before applying the bridge.')
hooks = [
    ('#include "user_io.h"', '#include "user_io.h"\n#include "support/vax/vax_enet.h"'),
    ('\tnext_enet_stop();', '\tvax_enet_stop();\n\tnext_enet_stop();'),
    ('if (is_next()) next_enet_start();', 'vax_enet_start();\n\t\t\t\tif (is_next()) next_enet_start();'),
    ('cfgstr[j++] = 0;\n\tDisableIO();', 'cfgstr[j++] = 0;\n\tDisableIO();\n\tvax_enet_menu(cfgstr, sizeof(cfgstr));'),
    ('void user_io_poll()\n{', 'void user_io_poll()\n{\n\tvax_enet_poll();'),
]
for old, new in hooks:
    if body.count(old) != 1:
        sys.exit(f'Upstream hook changed or ambiguous in {src}: {old!r}')
    body = body.replace(old, new)
target.mkdir()
for name in ['vax_enet.cpp', 'vax_enet.h']:
    shutil.copyfile(Path(__file__).with_name(name), target / name)
src.write_text(body)
