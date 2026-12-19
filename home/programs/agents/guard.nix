# PreToolUse guard for shell commands, shared by Claude Code and Codex.
# Usage: guard.sh [claude|codex] < hook-json
# Codex does not support permissionDecision "ask" in PreToolUse. Configured
# tool approval modes handle external writes; publishing goes to the user via
# reviewer = "user" prompt rules in codex/guard.rules (patched codex).
{ writeShellScript, jq, gnugrep }:
writeShellScript "agent-guard" ''
  agent="''${1:-claude}"
  input=$(cat)
  tool=$(printf '%s' "$input" | ${jq}/bin/jq -r '.tool_name // empty')
  cmd=$(printf '%s' "$input" | ${jq}/bin/jq -r '.tool_input.command // empty')

  block() {
    echo "agent-guard: $1" >&2
    exit 2
  }
  ask() {
    ${jq}/bin/jq -n --arg r "$1" '{hookSpecificOutput: {hookEventName: "PreToolUse", permissionDecision: "ask", permissionDecisionReason: $r}}'
    exit 0
  }

  # Writes to external services via MCP (Jira, Confluence, Zabbix, Grafana, Sentry, XWiki, n8n, ...).
  # Local/personal servers (memory, playwright, nixos, Claude Docs) are left alone.
  case "$tool" in
    mcp__memory__* | mcp__playwright__* | mcp__nixos__* | mcp__claude_ai_Claude_Docs__* | mcp__*__executeRead | mcp__sentry__execute_sentry_tool) ;;
    mcp__*)
      if printf '%s' "''${tool#mcp__*__}" | ${gnugrep}/bin/grep -qiE \
        'create|update|edit|add|delete|remove|transition|upload|write|destructive|mass|acknowledge|push|send|import|install|clear|unblock|reset|provision|confirm|execute|publish|manage'; then
        [ "$agent" = codex ] || ask "external write: $tool"
      fi
      ;;
  esac

  # Text an agent sends: shell command, function or code (MCP tools).
  payload=$(printf '%s' "$input" | ${jq}/bin/jq -r '[.tool_input.command, .tool_input.function, .tool_input.code] | map(select(. != null)) | join("\n")')

  # Unlocked Bitwarden vaults: session keys and entry lists of bw-vault (any tool, any path form).
  path=$(printf '%s' "$input" | ${jq}/bin/jq -r '.tool_input.file_path // .tool_input.path // empty')
  if printf '%s\n%s' "$payload" "$path" | ${gnugrep}/bin/grep -qE 'run/user/[0-9]+/bitwarden-vault|RUNTIME_DIR\}?/bitwarden-vault'; then
    block "Bitwarden vault sessions are off limits; type the secret NAMES from ~/.config/playwright-mcp/secrets.md into the browser instead"
  fi

  [ -z "$cmd" ] && exit 0

  # Unsigned commits.
  if printf '%s' "$cmd" | ${gnugrep}/bin/grep -qiE -- '--no-gpg-sign|-c[[:space:]]*commit\.gpgsign|gpgsign([[:space:]]+|=)(false|0|no|off)\b'; then
    block "unsigned commits are not allowed; keep GPG signing on"
  fi

  # AI co-author trailer.
  if printf '%s' "$cmd" | ${gnugrep}/bin/grep -qE '\bgit\b.*\bcommit\b' \
    && printf '%s' "$cmd" | ${gnugrep}/bin/grep -qiE 'co-authored-by:.*(claude|codex|anthropic|openai)'; then
    block "no AI Co-Authored-By trailers in commits"
  fi
  # AI session links (remote sessions are told to append them to commits and PR bodies).
  if printf '%s' "$cmd" | ${gnugrep}/bin/grep -qE '\bgit\b.*\bcommit\b|\bgh\b.*\bpr\b.*\b(create|edit)\b' \
    && printf '%s' "$cmd" | ${gnugrep}/bin/grep -qiE 'claude-session:|claude\.ai/code/session'; then
    block "no Claude-Session trailers or AI session links in commit messages or PR bodies"
  fi

  q="(\"[^\"]*\"|'[^']*'|[^[:space:]]+)"
  # Codex's command rules inspect shell segments. Anchor this hook at the start
  # so search patterns containing '|git push' are not mistaken for commands.
  if [ "$agent" = codex ]; then
    start="^[[:space:]]*"
  else
    start="(^|[;&|(\`[:space:]])"
  fi
  end="([[:space:];&|)]|$)"
  opts="([[:space:]]+(-[Cc][[:space:]]+$q|--[a-z-]+(=$q)?|-[a-zA-Z]+))"

  # Vault values stay out of context; logins go through Playwright MCP secrets.
  # Each bw / bw-vault call in command position (also with a path or VAR=x in front);
  # only `bw generate|status` and `bw-vault status|unlocked|vaults` pass.
  if printf '%s' "$cmd" | ${gnugrep}/bin/grep -oE "(^|[;&|(\`])[[:space:]]*(sudo[[:space:]]+)?(env[[:space:]]+)?([A-Za-z_][A-Za-z0-9_]*=[^[:space:]]*[[:space:]]+)*([^[:space:];&|]*/)?(bw|bw-vault)([[:space:]]+[a-z-]+)?([[:space:];&|)]|$)" \
    | ${gnugrep}/bin/grep -qvE "(bw[[:space:]]+(generate|status)|bw-vault[[:space:]]+(status|unlocked|vaults))[[:space:];&|)]*$"; then
    block "no bw / bw-vault for agents; type the secret NAMES from ~/.config/playwright-mcp/secrets.md into the browser instead"
  fi

  # Git global options in front of push (git -C x push) miss prefix rules.
  # Claude asks here. Codex can't ask from a hook, so it is sent back to a
  # plain `git push`, which guard.rules routes to the user.
  if printf '%s' "$cmd" | ${gnugrep}/bin/grep -qE "''${start}git$opts+[[:space:]]+push$end"; then
    if [ "$agent" = codex ]; then
      block "run a plain 'git push' from the repo directory (no git options before push) so it goes to user approval"
    fi
    ask "git push needs explicit approval"
  fi

  exit 0
''
