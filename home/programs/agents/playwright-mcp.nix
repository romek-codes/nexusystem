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
  rbw = lib.getExe pkgs.rbw;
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

  # Vaults: "default" = plain rbw, others = rbw profiles (RBW_PROFILE).
  # Never prompt here (MCP start has no user): locked vault = skipped.
  all='[]'
  locked=""
  for p in ''${PLAYWRIGHT_MCP_SECRETS_PROFILES:-personal default}; do
    [ "$p" = default ] && rp="" || rp="$p"
    if RBW_PROFILE="$rp" ${rbw} unlocked >/dev/null 2>&1; then
      all=$({ printf '%s' "$all"; RBW_PROFILE="$rp" ${rbw} list --raw; } | ${jq} -s --arg p "$rp" --arg f "$folder" '
        .[0] + [.[1][] | select(.folder == $f and .type == "Login") + {profile: $p}]')
    else
      locked="$locked $p"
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
      echo "Vaults locked or not set up at start:$locked. Ask the user to run \`rbw unlock\`"
      echo "(\`RBW_PROFILE=<name> rbw unlock\` for a named vault), then restart the agent."
    fi
    echo
    echo "| Vault | Entry | Sites | Username | Password |"
    echo "|---|---|---|---|---|"
    printf '%s' "$entries" | ${jq} -r '.[]
      | "| \(if .profile == "" then "default" else .profile end) | \(.name) | \([.uris[]?] | join(", ")) | \(if .user then "`\(.key)_USER`" else "-" end) | `\(.key)_PASSWORD` |"'
  } > "$index"

  # dotenv: single quotes, else backticks, else double quotes (all literal).
  # A value with all three quote kinds can't be written; that line is skipped.
  env=$(printf '%s' "$entries" | ${jq} -r '.[] | "\(.id)\t\(.key)\t\(.profile)"' | while IFS=$'\t' read -r id key rp; do
    RBW_PROFILE="$rp" ${rbw} get --raw "$id" | ${jq} -r --arg k "$key" --arg sq "'" '
      def q: if (contains($sq) | not) then $sq + . + $sq
        elif (contains("`") | not) then "`" + . + "`"
        elif (contains("\"") | not) then "\"" + . + "\""
        else error("\($k): value has all three quote kinds, skipped") end;
      (if .data.username then "\($k)_USER=\(.data.username | q)" else empty end),
      (if .data.password then "\($k)_PASSWORD=\(.data.password | q)" else empty end)'
  done)
  if [ -n "$env" ]; then
    # fd 3 survives exec (a bare <(...) closes after `set`).
    exec 3< <(printf '%s\n' "$env")
    set -- --secrets /dev/fd/3 "$@"
  fi

  exec ${lib.getExe pkgs.playwright-mcp} "$@"
''
