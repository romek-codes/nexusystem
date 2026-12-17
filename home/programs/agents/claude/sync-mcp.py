"""Write the nix-defined MCP servers into ~/.claude.json.

Keeps everything else in the file. For servers defined in nix, headers and env
values that are already in the file stay (that's where tokens live); nix only
sets the non-secret fields. Servers nix managed last time but no longer defines
are removed; servers added by hand are left alone.
"""

import json
import os
import sys
import tempfile

home = os.path.expanduser("~")
config_path = os.path.join(home, ".claude.json")
state_path = os.path.join(home, ".claude", "nix-managed-mcp.json")

with open(sys.argv[1]) as f:
    servers = json.load(f)

try:
    with open(config_path) as f:
        config = json.load(f)
except FileNotFoundError:
    config = {}

try:
    with open(state_path) as f:
        previously_managed = set(json.load(f))
except (FileNotFoundError, json.JSONDecodeError):
    # First run: the old activation managed these.
    previously_managed = {"nixos", "memory", "playwright", "coolify"}

current = config.get("mcpServers") or {}
managed = set()

for server in servers:
    name = server["name"]
    old = current.get(name) or {}
    if server["url"]:
        entry = {"type": "http", "url": server["url"]}
        if old.get("headers"):
            entry["headers"] = old["headers"]
    else:
        entry = {"type": "stdio", "command": server["command"], "args": server["args"]}
        env = {**(old.get("env") or {}), **server["env"]}
        if env:
            entry["env"] = env
    current[name] = entry
    managed.add(name)

for name in previously_managed - managed:
    current.pop(name, None)

config["mcpServers"] = current

fd, tmp = tempfile.mkstemp(dir=home)
with os.fdopen(fd, "w") as f:
    json.dump(config, f, indent=2)
os.chmod(tmp, 0o600)
os.replace(tmp, config_path)

with open(state_path, "w") as f:
    json.dump(sorted(managed), f)
