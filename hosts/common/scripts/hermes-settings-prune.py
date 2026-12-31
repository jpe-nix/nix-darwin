"""Delete from Hermes's config.yaml the settings that Nix declared last time and declares no longer.

Usage: hermes-settings-prune.py <declared.json> <last-declared.json> <config.yaml>

A key goes only while its value is still the one Nix wrote. Every other key belongs to Hermes and stays.
"""

import json
import os
import shutil
import sys
from pathlib import Path

from ruamel.yaml import YAML


def prune(live, last, declared):
    for key, was in last.items():
        if key not in live:
            continue
        if isinstance(live[key], dict) and isinstance(was, dict):
            now = declared.get(key, {})
            if isinstance(now, dict):
                prune(live[key], was, now)
            if key not in declared and not live[key]:
                del live[key]
        elif key not in declared and live[key] == was:
            del live[key]


def replace(path, write):
    tmp = path.with_name(path.name + ".prune.tmp")
    with open(tmp, "w") as f:
        write(f)
        f.flush()
        os.fsync(f.fileno())
    if path.exists():
        shutil.copymode(path, tmp)
    os.replace(tmp, path)


declared_path, last_path, config_path = map(Path, sys.argv[1:])
declared = json.loads(declared_path.read_text())

if last_path.exists() and config_path.exists():
    # The same YAML settings as Hermes's own merge script, which runs next.
    yaml = YAML(typ="safe", pure=True)
    yaml.version = (1, 1)
    yaml.default_flow_style = False
    yaml.sort_base_mapping_type_on_output = False
    live = yaml.load(config_path.read_text()) or {}
    prune(live, json.loads(last_path.read_text()), declared)
    replace(config_path, lambda f: yaml.dump(live, f))

last_path.parent.mkdir(parents=True, exist_ok=True)
replace(last_path, lambda f: json.dump(declared, f))
