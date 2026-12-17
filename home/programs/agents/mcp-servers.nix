# MCP servers for Claude Code and Codex, per host.
#
# Each entry is either a stdio server (command/args/env) or an HTTP server (url).
# `clients` limits which agents get it (default: both).
# Secrets never go here: tokens are read from files at runtime, and for Claude the
# activation script keeps any headers/env values already present in ~/.claude.json.
{
  lib,
  pkgs,
  config,
}:
let
  memoryFilePath = "${config.home.homeDirectory}/.local/share/agent-memory/memory.json";
  playwrightMcp = pkgs.callPackage ./playwright-mcp.nix { };
  workFile = ./mcp-servers-work.nix;

  shared = {
    nixos.command = lib.getExe pkgs.mcp-nixos;

    memory = {
      command = lib.getExe pkgs.mcp-server-memory;
      env.MEMORY_FILE_PATH = memoryFilePath;
    };

    playwright = {
      command = "${playwrightMcp}";
      # Codex strips the env for MCP servers: without these the browser runs headless or on
      # XWayland (class "Chromium-browser"), which misses the Hyprland no-focus rule.
      codexEnvVars = [
        "WAYLAND_DISPLAY"
        "DISPLAY"
        "XDG_RUNTIME_DIR"
        "XDG_SESSION_TYPE"
        "NIXOS_OZONE_WL"
        "ELECTRON_OZONE_PLATFORM_HINT"
      ];
    };

    coolify = {
      command = pkgs.runtimeShell;
      args = [
        "-c"
        ''export COOLIFY_ACCESS_TOKEN="$(tr -d "[:space:]" < "$HOME/.config/coolify/token")"; exec ${pkgs.nodejs}/bin/npx -y @masonator/coolify-mcp''
      ];
      # Over the headscale VPN (coolify-home), so the API allowlist only needs 100.64.0.0/10.
      env.COOLIFY_BASE_URL = "http://100.64.0.2:8000";
    };

    # OAuth in the browser on first use (Codex: `codex mcp login klarlist`).
    klarlist.url = "https://klarlist.app/api/mcp/klarlist";

    # OAuth in the browser on first use (Codex: `codex mcp login fastmail`, read-only scope).
    fastmail.url = "https://api.fastmail.com/mcp";

    # Klarlist errors/analytics live in PostHog EU. OAuth in the browser.
    posthog.url = "https://mcp-eu.posthog.com/mcp";

    # Official hosted Resend MCP (mail deliveries, bounces, domains). OAuth in the browser.
    resend.url = "https://mcp.resend.com/mcp";
  };

  # Company servers live in an untracked-for-public file; see AGENTS.md "[private]" commits.
  work = lib.optionalAttrs (config.var.hostname == "work" && builtins.pathExists workFile) (
    import workFile { inherit lib pkgs; }
  );

  normalize = name: server: {
    inherit name;
    clients = server.clients or [
      "claude"
      "codex"
    ];
    url = server.url or null;
    command = server.command or null;
    args = server.args or [ ];
    env = server.env or { };
    codexEnvVars = server.codexEnvVars or [ ];
  };
in
lib.mapAttrsToList normalize (shared // work)
