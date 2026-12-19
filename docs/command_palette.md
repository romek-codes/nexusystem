# Command palette

The command palette is one searchable list of almost everything the desktop
can do: open programs, change settings, control music, rebuild the system. You
do not have to remember a shortcut for each action.

## Open it

Tap the SUPER key (:material-microsoft-windows:, the Windows key) once: press
and release it without another key.

- Type to filter the list. The search is fuzzy: the letters you type only
  have to appear in the right order, not next to each other.
- UP / DOWN to move, ENTER to run, ESC to close.
- Entries also match hidden keywords. `wifi` finds `Network`, `passwords`
  finds `Bitwarden`, `update` finds `Nix helper`.
- Some entries show a shortcut in brackets, for example
  `File explorer (SUPER + E)`. That shortcut does the same without the
  palette.

You can also start it from a terminal with `command-palette`.

## All entries

Every host that uses this config has the same entries. Some only do something
useful on certain hardware. That is noted in the tables.

### System and Nix

| Entry | What it does |
| -- | -- |
| Nix helper | Opens a second menu: `Rebuild`, `Search`, `Clean`, `Upgrade`, `Update`, `List generations`. Explained in [Updating](updating.md#from-the-command-palette). |
| Optimize disk space | Opens QDirStat, which shows what takes up space on your disk. |
| Display settings | Opens ddcui: brightness, contrast and other settings of external monitors. |
| Network | Menu to connect to Wi-Fi and manage network connections. |
| Bluetooth | Opens the Bluetooth manager (Blueman). |
| Toggle VPN | Connects or disconnects the OpenVPN connection named `home` in NetworkManager. Needs your own setup, see the note below. |
| Toggle suspend & screenlock | Turns automatic screen lock and suspend off or on again. Useful while watching a film or presenting. |

!!! note "Toggle VPN needs your own setup"
    The script expects a NetworkManager OpenVPN connection with the name
    `home` and a password file. Both values are set at the top of
    [home/scripts/openvpn/default.nix](https://github.com/romek-codes/nexusystem/blob/main/home/scripts/openvpn/default.nix)
    (`id` and `password-file`). Change them to yours, otherwise the entry does
    nothing useful.

### Programs

| Entry | What it does |
| -- | -- |
| Open browser | Starts your main browser: the first entry of `browsers` in `variables.nix`. |
| Search apps (SUPER + P) | List of all installed programs. Type and press ENTER to start one. |
| Open terminal (SUPER + ENTER) | Opens a terminal with tmux (several terminals in one window). If tmux sessions exist, you first choose between a new one and an existing one. |
| File explorer (SUPER + E) | Opens the file manager (Thunar). |
| Bitwarden (SUPER + B) | Password search. Needs a one-time setup, see [Usage tips](usage_tips.md#bitwarden-rbw-setup-and-important-commands). |
| Calculator (SUPER + C) | Type a calculation, see the result. |
| Color picker | Click any pixel on the screen. Its color code is copied to the clipboard. |
| Close tmux session | Pick one tmux session and close it, after a confirmation. |
| Close all tmux sessions | Closes every tmux session, after a confirmation. |

### Files

| Entry | What it does |
| -- | -- |
| Search files | Browse folders. See [Search files](#search-files) below. |
| Search files recursively | Search by name through a folder and everything below it. |

### Windows

| Entry | What it does |
| -- | -- |
| Search open windows (SUPER/ALT + TAB) | List of all open windows. ENTER jumps to the window. |
| Toggle fullscreen (SUPER + F) | Makes the active window fullscreen, or back. |
| Toggle floating (SUPER + T) | Lets the active window float freely, or puts it back into the tiling layout. |
| Close window (SUPER + Q) | Closes the active window. The palette entry force-kills it, so save your work first. The shortcut closes it the normal way. |
| Toggle zen mode | Focus mode: hides the bar, removes gaps, shadows, blur and animations, and turns on do not disturb. Run it again to go back. |
| Toggle screen mirror (SUPER + M) | Shows the same picture on all screens (for a projector or TV). Run it again to go back to separate screens. |

### Look and screen

| Entry | What it does |
| -- | -- |
| Toggle light / dark theme | Switches the theme between light and dark. This rebuilds the system, so it takes a moment. |
| Reload theme | Restarts the themed parts (wallpaper, terminal, Hyprland, tmux). Run it after you changed the theme. Open terminal windows close; tmux sessions keep running, so you can attach to them again. |
| Toggle blue light filter (SUPER + F2) | Makes the screen colors warmer, or normal again. |
| Toggle night mode | Dims external monitors and turns the blue light filter on. Run it again for day mode. External monitors only, see the note below. |
| Set brightness | Asks for a number from 0 to 100 and sets the brightness of the built-in screen (laptops). |
| Toggle Noctalia / bar (SUPER + SHIFT + T) | Hides or shows the bar. |
| Restart Noctalia / bar | Restarts the bar when it hangs or looks wrong. |

!!! note "Night mode and new monitors"
    Night mode controls monitors over DDC/CI, a way to change monitor settings
    through the cable. It only works with external monitors that support it.
    The list of monitors is saved in `/tmp/ddcutil_buses`. If you plug in a
    new monitor, delete that file (or reboot) so the monitor is found.

### Clipboard, pickers and screenshots

| Entry | What it does |
| -- | -- |
| Clipboard history (SUPER + V) | Everything you copied recently. ENTER copies an entry again. |
| Clear clipboard history | Empties the clipboard history. |
| Emoji picker | Search and insert an emoji. |
| Nerdfont picker | Search and insert an icon or symbol from the Nerd Font. |
| Screenshot (SUPER + A / ALT + PRINTSCREEN) | Select an area with the mouse. The picture opens in an editor (Swappy) where you can draw on it, copy or save it. Screenshots are stored in `~/Pictures`. |

### Music and sound

These control whatever player is running (browser, Spotify, YouTube Music,
...).

| Entry | What it does |
| -- | -- |
| Play/Pause | Pauses or continues playback. |
| Next | Next track. |
| Previous | Previous track. |
| Skip back seconds | Asks for a number and jumps back that many seconds. |
| Skip forward seconds | Asks for a number and jumps forward that many seconds. |
| Jump to timestamp | Asks for a position in seconds and jumps there. |
| Mute | Mutes or unmutes the sound. |
| Set volume | Asks for a number from 0 to 100 and sets the volume. |

### Notifications

| Entry | What it does |
| -- | -- |
| Clear notifications | Removes all current notifications and the notification history. |
| Toggle do not disturb | Turns notification pop-ups off or on. |

### Session and power

| Entry | What it does |
| -- | -- |
| Lock screen (SUPER + CTRL + L) | Locks the screen. |
| Logout | Ends your session and returns to the login screen. Asks first. |
| Suspend | Puts the computer to sleep. Asks first. |
| Reboot | Restarts the computer. Asks first. |
| Shutdown | Turns the computer off. Asks first. |
| Go to BIOS | Restarts straight into the firmware (BIOS/UEFI) settings. Asks first. |

## Search files

**Search files** is a file browser inside the palette:

1. Open the palette, type `files`, pick `Search files`.
2. You see the content of a folder. Type to filter it.
3. ENTER on a folder goes into it. `..` goes one level up.
4. ENTER on a file hands it to Thunar, the file manager.

**Search files recursively** does not make you walk through folders. It lists
the files of a folder and of all folders below it. Type part of the file name
and press ENTER.

!!! tip
    Use `Search files` when you know where something is, and
    `Search files recursively` when you only know part of its name.

## Add your own entry

File:
[home/scripts/command-palette/command-palette.sh](https://github.com/romek-codes/nexusystem/blob/main/home/scripts/command-palette/command-palette.sh).
An entry needs two small additions.

**1. The line in the list.** At the top of the file, add a `printf` block next
to the others. The three values are the text, the icon name and the hidden
search keywords:

```bash
	printf "%s\0icon\x1f%s\x1fmeta\x1f%s\n" \
		"Open notes" "obsidian" "notes markdown write"
```

**2. What it runs.** Further down, add an `elif` block next to the others:

```bash
elif [[ "$selected" == *"Open notes"* ]]; then
	uwsm app -- obsidian
	command_found=1
```

Then rebuild (`Nix helper -> Rebuild`).

Things to know:

- The blocks are checked from top to bottom, and `*"Open notes"*` matches any
  entry that **contains** this text. Pick a text that is not part of another
  entry's text, or put your block above the other one.
- Without `command_found=1` you get a "No matching command found"
  notification.
- Start graphical programs with `uwsm app -- <command>`, like the existing
  entries.
- The icon is a name from the icon theme. If the name does not exist, the
  entry simply has no icon.
- To ask before a dangerous action, use the existing helper, as `Reboot`
  does:

    ```bash
    if confirm_action "Reboot" "Reboot now?"; then
    	systemctl reboot
    fi
    ```

To change the entries of the `Nix helper` menu, edit
[home/scripts/rofi-nix-helper/rofi-nix-helper.sh](https://github.com/romek-codes/nexusystem/blob/main/home/scripts/rofi-nix-helper/rofi-nix-helper.sh).
