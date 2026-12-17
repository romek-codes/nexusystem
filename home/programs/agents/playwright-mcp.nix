{ lib, pkgs }:

# Isolated per session (parallel-safe), but seeded with saved cookies so SSO
# logins survive across browsers. Agents save the file after a manual login
# (see SYSTEM-AGENTS.md). Holds live session cookies: dir stays 0700.
pkgs.writeShellScript "playwright-mcp" ''
  dir="$HOME/.config/playwright-mcp"
  state="$dir/storage-state.json"
  mkdir -p -m 700 "$dir"
  set -- --isolated --init-script ${./playwright-highlight.js} "$@"
  if [ -s "$state" ]; then
    chmod 600 "$state"
    set -- --storage-state "$state" "$@"
  fi
  exec ${lib.getExe pkgs.playwright-mcp} "$@"
''
