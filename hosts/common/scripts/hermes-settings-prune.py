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


def same(a, b):
    # Plain == counts 1 and True as equal.
    if type(a) is not type(b):
        return False
    if isinstance(a, dict):
        return a.keys() == b.keys() and all(same(a[k], b[k]) for k in a)
    if isinstance(a, list):
        return len(a) == len(b) and all(map(same, a, b))
    return a == b


def prune(live, last, declared):
    for key, was in last.items():
        if key not in live:
            continue
        if isinstance(live[key], dict) and isinstance(was, dict):
            now = declared.get(key, {})
            was_empty = not live[key]
            if isinstance(now, dict):
                prune(live[key], was, now)
            if key not in declared and not live[key] and (was == {} or not was_empty):
                del live[key]
        elif key not in declared and same(live[key], was):
            del live[key]


declared_path, last_path, config_path = map(Path, sys.argv[1:])
if last_path.exists() and config_path.exists():
    # The same YAML settings as Hermes's own merge script, which runs next.
    yaml = YAML(typ="safe", pure=True)
    yaml.version = (1, 1)
    yaml.default_flow_style = False
    yaml.sort_base_mapping_type_on_output = False
    live = yaml.load(config_path.read_text()) or {}
    prune(
        live, json.loads(last_path.read_text()), json.loads(declared_path.read_text())
    )
    tmp = config_path.with_name("config.yaml.prune.tmp")
    with open(tmp, "w") as f:
        yaml.dump(live, f)
        f.flush()
        os.fsync(f.fileno())
    shutil.copymode(config_path, tmp)
    os.replace(tmp, config_path)
