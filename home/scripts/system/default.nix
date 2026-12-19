{ pkgs, config, lib, ... }:
let
  helpers = import ../../../helpers { inherit lib; };
  wallpaperPath = if helpers.isEmpty config.theme.backgroundImage then
    null
  else
    "$HOME/.config/wallpaper/${builtins.baseNameOf config.theme.backgroundImage}";
  lock = pkgs.writeShellScriptBin "lock"
    # bash
    ''
      ${if (!helpers.isEmpty config.theme.backgroundImage)
      && (!helpers.isStaticImage config.theme.backgroundImage) then ''
        # Animated background - use mpvpaper overlay
        uwsm app -- ${pkgs.mpvpaper}/bin/mpvpaper -vs -o "no-audio --loop --panscan=1.0" --layer overlay ALL "${wallpaperPath}" & OVERLAY_PID=$!;
        sleep 0.5 # Sleep so that mpvpaper starts before hyprlock, otherwise it looks weird.
        uwsm app -- ${pkgs.hyprlock}/bin/hyprlock
        kill $OVERLAY_PID
      '' else ''
        # Static image or no background - just run hyprlock
        uwsm app -- ${pkgs.hyprlock}/bin/hyprlock
      ''}
    '';

  appMenu = pkgs.writeShellScriptBin "app-menu"
    # bash
    ''
      rofi -modes drun -show drun -show-icons -matching fuzzy -sorting-method fzf -sort
    '';

  openedWindows = pkgs.writeShellScriptBin "opened-windows"
    # bash
    ''
      rofi -modes window -show window -matching fuzzy -sorting-method fzf -sort
    '';

  tmuxSessionPicker = pkgs.writeShellScriptBin "tmux-session-picker"
    # bash
    ''
      set -euo pipefail

      LOG_DIR="$HOME/Workspace/logs"
      LOG_FILE="$LOG_DIR/$(date +%Y-%m-%d).log"
      mkdir -p "$LOG_DIR"
      log() {
        printf '%s %s\n' "$(date '+%Y-%m-%d %H:%M:%S')" "$*" >> "$LOG_FILE"
      }
      log "tmux-session-picker start"

      if ! command -v tmux >/dev/null 2>&1; then
        log "tmux-session-picker error=tmux-not-found"
        echo "tmux not found."
        exit 1
      fi

      sessions=$(tmux list-sessions -F '#{session_name}' 2>/dev/null || true)
      if [[ -z "$sessions" ]]; then
        log "tmux-session-picker no-sessions"
        echo "No tmux sessions found."
        exit 0
      fi

      if command -v rofi >/dev/null 2>&1; then
        sleep 0.2
        selected=$(printf "%s\n" "$sessions" | rofi -dmenu -p "Tmux session")
      else
        printf "Tmux session: "
        read -r selected
      fi

      if [[ -z "$selected" ]]; then
        log "tmux-session-picker cancelled"
        exit 0
      fi

      log "tmux-session-picker selected=$selected"
      uwsm app -- footclient -e env ZSH_TMUX_AUTOSTART_DISABLE=1 sh -lc "tmux attach -t \"$selected\" || exec \\$SHELL"
    '';

  tmuxSessionCloseAll = pkgs.writeShellScriptBin "tmux-session-close-all"
    # bash
    ''
      set -euo pipefail

      LOG_DIR="$HOME/Workspace/logs"
      LOG_FILE="$LOG_DIR/$(date +%Y-%m-%d).log"
      mkdir -p "$LOG_DIR"
      log() {
        printf '%s %s\n' "$(date '+%Y-%m-%d %H:%M:%S')" "$*" >> "$LOG_FILE"
      }
      log "tmux-session-close-all start"

      if ! command -v tmux >/dev/null 2>&1; then
        log "tmux-session-close-all error=tmux-not-found"
        echo "tmux not found."
        exit 1
      fi

      sessions=$(tmux list-sessions -F '#{session_name}' 2>/dev/null || true)
      if [[ -z "$sessions" ]]; then
        log "tmux-session-close-all no-sessions"
        echo "No tmux sessions found."
        exit 0
      fi

      if [[ "''${SKIP_CONFIRM:-0}" != "1" ]]; then
        if command -v rofi >/dev/null 2>&1; then
          confirm=$(printf "Cancel\nClose all\n" | rofi -dmenu -p "Close all tmux sessions?" -l 0)
          [[ "$confirm" == "Close all" ]] || { log "tmux-session-close-all cancelled"; exit 0; }
        else
          printf "Close all tmux sessions? [y/N]: "
          read -r confirm
          [[ "$confirm" == "y" || "$confirm" == "Y" ]] || { log "tmux-session-close-all cancelled"; exit 0; }
        fi
      fi

      log "tmux-session-close-all confirmed"
      tmux kill-server
      # Otherwise the next terminal would restore the sessions that were just closed.
      rm -f "$HOME/.tmux/resurrect/last"
    '';

  tmuxSessionClose = pkgs.writeShellScriptBin "tmux-session-close"
    # bash
    ''
      set -euo pipefail

      LOG_DIR="$HOME/Workspace/logs"
      LOG_FILE="$LOG_DIR/$(date +%Y-%m-%d).log"
      mkdir -p "$LOG_DIR"
      log() {
        printf '%s %s\n' "$(date '+%Y-%m-%d %H:%M:%S')" "$*" >> "$LOG_FILE"
      }
      log "tmux-session-close start"

      if ! command -v tmux >/dev/null 2>&1; then
        log "tmux-session-close error=tmux-not-found"
        echo "tmux not found."
        exit 1
      fi

      sessions=$(tmux list-sessions -F '#{session_name}' 2>/dev/null || true)
      if [[ -z "$sessions" ]]; then
        log "tmux-session-close no-sessions"
        echo "No tmux sessions found."
        exit 0
      fi

      if command -v rofi >/dev/null 2>&1; then
        selected=$(printf "%s\n" "$sessions" | rofi -dmenu -p "Close tmux session")
      else
        printf "Close tmux session: "
        read -r selected
      fi

      if [[ -z "$selected" ]]; then
        log "tmux-session-close cancelled"
        exit 0
      fi

      if command -v rofi >/dev/null 2>&1; then
        confirm=$(printf "Cancel\nClose %s\n" "$selected" | rofi -dmenu -p "Close tmux session?")
        [[ "$confirm" == "Close $selected" ]] || { log "tmux-session-close cancelled"; exit 0; }
      else
        printf "Close tmux session '%s'? [y/N]: " "$selected"
        read -r confirm
        [[ "$confirm" == "y" || "$confirm" == "Y" ]] || { log "tmux-session-close cancelled"; exit 0; }
      fi

      log "tmux-session-close session=$selected"
      tmux kill-session -t "$selected"
      # Last session closed: nothing should come back on the next terminal.
      tmux has-session 2>/dev/null || rm -f "$HOME/.tmux/resurrect/last"
    '';

  tmuxNewTerminal = pkgs.writeShellScriptBin "tmux-new-terminal"
    # bash
    ''
      set -euo pipefail

      LOG_DIR="$HOME/Workspace/logs"
      LOG_FILE="$LOG_DIR/$(date +%Y-%m-%d).log"
      mkdir -p "$LOG_DIR"
      log() {
        printf '%s %s\n' "$(date '+%Y-%m-%d %H:%M:%S')" "$*" >> "$LOG_FILE"
      }
      log "tmux-new-terminal start"

      if ! command -v tmux >/dev/null 2>&1; then
        log "tmux-new-terminal error=tmux-not-found"
        echo "tmux not found."
        exit 1
      fi

      sessions=$(tmux list-sessions -F '#{session_name}' 2>/dev/null || true)
      if [[ -n "$sessions" ]] && command -v rofi >/dev/null 2>&1; then
        choice=$(printf "New terminal session\n%s\n" "$sessions" | rofi -dmenu -p "Tmux sessions")
        if [[ -z "$choice" ]]; then
          log "tmux-new-terminal cancelled"
          exit 0
        fi
        if [[ "$choice" != "New terminal session" ]]; then
          log "tmux-new-terminal attach=$choice"
          uwsm app -- footclient -e env ZSH_TMUX_AUTOSTART_DISABLE=1 sh -lc "tmux attach -t \"$choice\" || exec \\$SHELL"
          exit 0
        fi
      fi

      idx=1
      session="tmux-1"
      while tmux has-session -t "$session" 2>/dev/null; do
        idx=$((idx + 1))
        session="tmux-$idx"
      done

      log "tmux-new-terminal session=$session"
      uwsm app -- footclient -e tmux new-session -A -s "$session"
    '';

in { home.packages = [ appMenu openedWindows lock tmuxSessionPicker tmuxSessionClose tmuxSessionCloseAll tmuxNewTerminal ]; }
