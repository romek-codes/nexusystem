# Usage Tips

## Essentials (Hyprland)

- Command palette: :material-microsoft-windows: (tap once). All entries: [Command palette](command_palette.md).
- Switch workspace: :material-microsoft-windows: + {number}
- Move window to workspace: SHIFT + :material-microsoft-windows: + {number}
- Program list: :material-microsoft-windows: + P
- Terminal: :material-microsoft-windows: + ENTER
- File manager: :material-microsoft-windows: + E
- Close window: :material-microsoft-windows: + Q
- Toggle fullscreen: :material-microsoft-windows: + F
- Toggle floating: :material-microsoft-windows: + T

More keybindings: [Keybindings](keybindings.md).

## Quick actions

- Rebuild from the command palette (apply changes after modifying config): `Nix helper -> Rebuild`
- Update the system: `Nix helper -> Upgrade`. See [Updating](updating.md).
- Add programs, keybindings and more: [How do I...](how_do_i.md).
- Connect your devices with Tailscale: [How do I...](how_do_i.md#use-tailscale-vpn-between-my-devices).

## Bitwarden setup and usage

`SUPER + B` (or Bitwarden in the command palette) opens `bitwarden-menu`, a rofi picker on top
of the official Bitwarden CLI (`bw`). It searches all unlocked vaults, types or copies logins,
and adds, edits and deletes entries. `bw-vault` keeps vaults unlocked between uses and locks
them after an hour without use. While a vault is unlocked, `bw serve` keeps running on a
private socket (no network port), so opening and saving entries takes well under a second.

### First-time setup

Press `SUPER + B`. With no vault set up yet, it walks you through the setup in rofi:

1. Vault name, e.g. `work` or `personal`.
2. Server: `bitwarden.com`, `bitwarden.eu`, or type your own `https://` URL (self-hosted
   Bitwarden or Vaultwarden).
3. Email and master password, then the two-step code if your account has one.

If the login needs something rofi can't answer (new device check, captcha), pick
"Continue in terminal" and finish there. Add more vaults later with the "+ Add vault" row.

### Keys in the picker

Same keys as rofi-rbw, plus `Alt+e` and `Alt+v`:

- `Enter` / `Alt+m`: open the entry. Every field is a row (name, username, password, TOTP
  code, each URL, each custom field, notes; secrets hidden until "Show password"):
  - `Enter` on a field copies it (a URL opens in the browser), the first row types the login
  - `Alt+e` on a field edits just that field and saves right away
  - "Edit all fields" opens the whole entry in your terminal editor (see below), "Move to
    trash" deletes
  - Works for logins, secure notes, cards, identities and SSH keys (SSH private keys can't
    be edited here)
  - `📎` rows: `Enter` saves the attachment to `~/Downloads` and opens it, `Alt+e` deletes it,
    "Add attachment" uploads a file (bitwarden.com needs Premium for attachments)
  - `🔑 Passkey` rows: can only be deleted (`Alt+e`); passkeys are created in the browser
- "+ New entry" asks for the type (login, secure note, card or identity), then opens the editor
- `Alt+1`: type username, Tab, password
- `Alt+2` / `Alt+3` / `Alt+4`: type username / password / TOTP code
- `Alt+c` / `Alt+u` / `Alt+t`: copy password / username / TOTP code (password and TOTP clear
  after 45 s; copies are marked sensitive, so the clipboard history skips them)
- `Alt+s`: sync
- `Alt+e`: edit the whole entry in your terminal editor
- `Alt+v`: show all vaults, or only one (cycles)

### Editing in your editor

"Edit all fields", `Alt+e` in the list and "+ New entry" open the entry in `$EDITOR` (terminal
editors only; GUI editors such as VS Code keep copies on disk, so nvim is used instead) in its
own floating window. One `Label: value` line per field, `URL:` and `Field <name>:` lines can be
repeated, `Field <name> (hidden): value` for hidden fields, notes below the
`--- Notes (everything below this line) ---` line. Save and quit to apply; quit without saving
or empty the file to cancel. A line that can't be read reopens the editor with the error on top.
The file lives in a private RAM-only folder; for vim/nvim, swap, undo and history are off.
- Rows at the bottom: new entry, sync, unlock another vault, add vault, lock all

All unlocked vaults are listed together, each row labelled with its vault. With several
vaults, the picker asks which one to unlock, and which one a new entry goes to.
A generated password is shown first, so you can take it or generate another.

### Commands

```sh
bw-vault status          # Which vaults exist and are unlocked
bw-vault unlock <vault>  # Unlock (rofi password prompt)
bw-vault lock            # Lock all vaults
bw-vault remove <vault>  # Log out and delete the vault's local data
bw-vault <vault> sync    # Any bw command on an unlocked vault
```

## GitHub keys (SSH + GPG)

These keys let you push to GitHub securely and sign your commits so people can
verify they came from you.

### SSH key (GitHub)

```sh
ssh-keygen -t ed25519 -C "you@example.com"
eval "$(ssh-agent -s)"
ssh-add ~/.ssh/id_ed25519
```

Copy the public key and add it to GitHub:

```sh
cat ~/.ssh/id_ed25519.pub
```

Test:

```sh
ssh -T git@github.com
```

### GPG key (GitHub + commit signing)

Generate a key:

```sh
gpg --full-generate-key
```

Find your key ID (the long hex after `sec`):

```sh
gpg --list-secret-keys --keyid-format=long
```

Export the public key and add it to GitHub:

```sh
gpg --armor --export <KEYID>
```

Set your signing key in `hosts/<your-hostname>/variables.nix`:

```nix
git = {
  signingKey = "<KEYID>";
};
```

Note: use the key ID (not the armored block) for `signingKey`.
