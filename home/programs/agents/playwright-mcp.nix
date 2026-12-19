{ lib, pkgs }:

# Isolated per session (parallel-safe), but seeded with saved cookies so SSO
# logins survive across browsers. Agents save the file after a manual login
# (see SYSTEM-AGENTS.md). Holds live session cookies: dir stays 0700.
#
# Logins from the Bitwarden folder "Agents" (one or more vaults) are passed as --secrets: agents type
# the secret NAME, the MCP types the value and redacts it from tool output.
# Values only travel through a pipe; agents read the names from secrets.md.
let
  # Dark color scheme for every page (prefers-color-scheme: dark).
  config = pkgs.writeText "playwright-mcp-config.json" (
    builtins.toJSON { browser.contextOptions.colorScheme = "dark"; }
  );
  jq = lib.getExe pkgs.jq;
  bwVault = "${import ../../scripts/bitwarden/bw-vault.nix { inherit pkgs; }}/bin/bw-vault";
in
pkgs.writeShellScript "playwright-mcp" ''
  dir="$HOME/.config/playwright-mcp"
  state="$dir/storage-state.json"
  index="$dir/secrets.md"
  folder="''${PLAYWRIGHT_MCP_SECRETS_FOLDER:-Agents}"
  mkdir -p -m 700 "$dir"
  set -- --isolated --config ${config} --init-script ${./playwright-highlight.js} "$@"
  if [ -s "$state" ]; then
    chmod 600 "$state"
    set -- --storage-state "$state" "$@"
  fi

  # Vaults from bw-vault (official bw CLI), unlocked by the user via SUPER + B.
  # Never prompt here (MCP start has no user): locked vault = skipped.
  # Only the folder's items are fetched; values stay in pipes and variables.
  all='[]'
  locked=""
  for v in ''${PLAYWRIGHT_MCP_SECRETS_VAULTS:-$(${bwVault} vaults)}; do
    if ${bwVault} unlocked "$v"; then
      fid=$(${bwVault} "$v" list folders 2>/dev/null | ${jq} -r --arg f "$folder" 'map(select(.name == $f))[0].id // ""')
      [ -z "$fid" ] && continue
      all=$({ printf '%s' "$all"; ${bwVault} "$v" list items --folderid "$fid"; } | ${jq} -s --arg v "$v" '
        .[0] + [.[1][] | select(.type == 1)
          | {id, name, uris: [.login.uris[]?.uri], user: .login.username, password: .login.password, vault: $v}]')
    else
      locked="$locked $v"
    fi
  done

  # NAME from the entry name, duplicates get _2, _3, ...
  entries=$(printf '%s' "$all" | ${jq} '
    reduce .[] as $e ({seen: {}, out: []};
      ($e.name | ascii_upcase | gsub("[^A-Z0-9]+"; "_") | ltrimstr("_") | rtrimstr("_")) as $n
      | (.seen[$n] // 0) as $c
      | .seen[$n] = $c + 1
      | .out += [$e + {key: (if $c == 0 then $n else "\($n)_\($c + 1)" end)}])
    | .out')

  {
    echo "# Playwright MCP secrets"
    echo
    echo "Generated at MCP start from Bitwarden folder \"$folder\". Type the NAME into a field"
    echo "with browser_type / browser_fill_form; the MCP fills in the real value."
    if [ -n "$locked" ]; then
      echo
      echo "Vaults locked or not set up at start:$locked. Ask the user to unlock them"
      echo "(SUPER + B, \"Unlock <vault>\" row), then restart the agent."
    fi
    echo
    echo "| Vault | Entry | Sites | Username | Password |"
    echo "|---|---|---|---|---|"
    printf '%s' "$entries" | ${jq} -r '.[]
      | "| \(.vault) | \(.name) | \([.uris[]?] | join(", ")) | \(if .user then "`\(.key)_USER`" else "-" end) | `\(.key)_PASSWORD` |"'
  } > "$index"

  # dotenv: single quotes, else backticks, else double quotes (all literal).
  # A value with all three quote kinds can't be written; that entry is skipped.
  env=$(printf '%s' "$entries" | ${jq} -r --arg sq "'" '
    def q: if (contains($sq) | not) then $sq + . + $sq
      elif (contains("`") | not) then "`" + . + "`"
      elif (contains("\"") | not) then "\"" + . + "\""
      else null end;
    .[] | .key as $k
    | (if .user then (.user | q) as $u | if $u then "\($k)_USER=\($u)" else empty end else empty end),
      (if .password then (.password | q) as $p | if $p then "\($k)_PASSWORD=\($p)" else empty end else empty end)')
  if [ -n "$env" ]; then
    # fd 3 survives exec (a bare <(...) closes after `set`).
    exec 3< <(printf '%s\n' "$env")
    set -- --secrets /dev/fd/3 "$@"
  fi

  exec ${lib.getExe pkgs.playwright-mcp} "$@"
''
