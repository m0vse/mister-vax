"""Resolve machine-specific RTL for simulation, synthesis and MiSTer staging."""
import argparse
import json
from pathlib import Path
import re

ROOT = Path(__file__).resolve().parents[1]


def component(name):
    if not re.fullmatch(r'[a-z][a-z0-9_-]*', name):
        raise ValueError(f'Invalid component name {name!r}')
    return name


ALIASES = {'ka750': 'vax-11-750', 'ka42a': 'vaxstation-3100-m30'}


def profile(model):
    model = ALIASES.get(model, model)
    config = json.loads((ROOT / 'profiles' / (component(model) + '.json')).read_text())
    if model != config['name'] or len(set(config['devices'])) != len(config['devices']):
        raise ValueError(f'Invalid model or duplicate device in {model}')
    return config


def sources(model):
    cfg = profile(model)
    if cfg['stage'] != 'rtl':
        raise ValueError(f"{model} currently supports {cfg['stage']} only")
    folders = [Path('cpus') / component(cfg['cpu']), Path('models') / component(cfg['board'])]
    folders.extend(Path('devices') / component(d) for d in cfg['devices'])
    # The Quartus build stages a flat directory, so names must be unique.
    files = {}
    for folder in folders:
        paths = sorted((ROOT / folder).glob('*.v'))
        if not paths:
            raise ValueError(f'No Verilog sources for {folder}')
        for path in paths:
            if path.name in files:
                raise ValueError(f'Duplicate RTL filename {path.name}')
            files[path.name] = folder / path.name
    return [files[name] for name in sorted(files)]


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('model')
    args = parser.parse_args()
    try:
        for path in sources(args.model):
            print(path)
    except (ValueError, OSError) as exc:
        parser.error(str(exc))
