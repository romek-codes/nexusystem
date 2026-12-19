# How do I...

Short recipes for common changes. Each one names the file, shows a small
example and ends the same way: **rebuild** to apply it.

## Apply a change (rebuild)

Nothing you edit has an effect until you rebuild.

- Command palette: tap SUPER, then `Nix helper -> Rebuild`.
- Terminal:

    ```sh
    cd ~/nexusystem
    git add .
    nh os switch -H <your-hostname> ~/nexusystem
    ```

`git add .` matters when you created a new file. The build does not see files
that git does not know. More in [Updating](updating.md).

## Find the name of a package

Search on [search.nixos.org/packages](https://search.nixos.org/packages), or
in a terminal:

```sh
nh search <word>
```

The same search is in the command palette: `Nix helper -> Search`.

To try a program once without installing it, put a comma in front of the
command:

```sh
, cowsay hello
```

## Add a program for my user

Most programs go here. They are installed for your user by Home Manager (the
tool that manages your user's programs and settings).

**Only on this machine**:
`hosts/<your-hostname>/home.nix`, the `packages` list.

```nix
# Add extra programs that will only be on this host
packages = with pkgs; [
  gimp
  vlc
];
```

**On all machines**:
[home/shared.nix](https://github.com/romek-codes/nexusystem/blob/main/home/shared.nix),
the `home.packages` list.

```nix
home.packages = with pkgs; [
  obsidian # Note taking app
  gimp
];
```

!!! tip
    Prefer your host's `home.nix`. Upstream changes `home/shared.nix` often,
    so your edits there cause conflicts when you
    [pull upstream changes](git_workflow.md#typical-conflict-spots).

To remove a program, delete its line or put a `#` in front of it.

## Add a system package

Use this for tools that every user and `root` need. For everything else,
prefer the user list above.

**Only on this machine**: `hosts/<your-hostname>/configuration.nix`. Add
`pkgs` to the first line, then the list:

```nix
{ config, pkgs, ... }: {
  imports =
    [ ./variables.nix ../../nixos/shared.nix ./hardware-configuration.nix ];

  home-manager.users."${config.var.username}" = import ./home.nix;

  environment.systemPackages = with pkgs; [ htop ];

  # Don't touch this
  system.stateVersion = "24.05";
}
```

**On all machines**: the `environment.systemPackages` list in
[nixos/utils.nix](https://github.com/romek-codes/nexusystem/blob/main/nixos/utils.nix).

## Add a program with its own settings (a module)

When a program needs configuration, not just installing, give it its own
folder in
[home/programs/](https://github.com/romek-codes/nexusystem/tree/main/home/programs).
A small real example is
[home/programs/btop/default.nix](https://github.com/romek-codes/nexusystem/blob/main/home/programs/btop/default.nix).
It installs `btop` and writes its config file:

```nix
{ pkgs, config, ... }: {
  home.packages = with pkgs;
    [
      (if config.var.gpu.type == "amd" then
      # rocmSupport is so that AMD GPU's can be shown.
        btop.override { rocmSupport = true; }
      else
        btop)
    ];

  xdg.configFile."btop/btop.conf".text = ''
    vim_keys = True
  '';
}
```

To add your own:

1. Create `home/programs/<name>/default.nix`. A minimal module:

    ```nix
    { pkgs, ... }: {
      home.packages = with pkgs; [ htop ];

      xdg.configFile."htop/htoprc".text = ''
        tree_view=1
      '';
    }
    ```

2. Import it. For all machines, add it to the `imports` list in
   `home/shared.nix`, next to the others:

    ```nix
    imports = [
      ./programs/lazygit
      ./programs/btop
      ./programs/<name>
    ];
    ```

    For one machine, add it to the `imports` list in
    `hosts/<your-hostname>/home.nix` as `../../home/programs/<name>`.

3. Run `git add .` and rebuild. Without `git add` the build cannot find the
   new file.

Many programs have ready-made Home Manager options, so you do not write the
config file yourself. Example from
[home/programs/editors/vscode/default.nix](https://github.com/romek-codes/nexusystem/blob/main/home/programs/editors/vscode/default.nix):

```nix
programs.vscode = {
  enable = true;
  profiles.default.userSettings = {
    "workbench.sideBar.location" = "right";
  };
};
```

Look up the available options in the
[Home Manager option search](https://home-manager-options.extranix.com/).

## Turn a program or feature off

**Modules** are switched on by being imported. Put a `#` in front of the
import line. `home/shared.nix` already has one that is turned off:

```nix
./programs/lazygit
# ./programs/photogimp # Gimp with photoshop like UI
./programs/obs-studio
```

System modules (audio, Bluetooth, Docker, printers, ...) are listed the same
way in
[nixos/shared.nix](https://github.com/romek-codes/nexusystem/blob/main/nixos/shared.nix).

!!! warning
    Do not remove imports from
    [home/essentials.nix](https://github.com/romek-codes/nexusystem/blob/main/home/essentials.nix)
    unless you know what depends on them. It holds the parts the desktop
    needs.

**Switches** in `hosts/<your-hostname>/variables.nix` turn whole groups on and
off, for example `withGames`, `isLaptop`, `displaylinkSupport`. All of them
are explained in
[Installation](installation.md#63-edit-variablesnix).

## Choose browsers, editors and music apps

`hosts/<your-hostname>/variables.nix` has three lists:

```nix
browsers = [
  "zen"
  "firefox"
];

editors = [
  "nvim"
  "vscode"
];

musicApps = [
  "youtube-music"
];
```

How they work:

- What is in the list gets installed. Remove a name and the program is gone
  after the next rebuild.
- The **first** browser is the default browser and the one `Open browser` in
  the command palette starts. The first editor becomes `$EDITOR`.
- `zen`, `firefox`, `nvim`, `vscode`, `youtube-music` and `spotify` have their
  own setup in this repo (extensions, theme, settings). It is only active
  while the name is in the list.
- Any other name is installed as the nixpkgs package with that name, without
  extra setup. Use the exact name from
  [search.nixos.org](https://search.nixos.org/packages), for example `brave`
  or `jetbrains.phpstorm`.
- If a browser or editor starts with a command that differs from its package
  name, add it to `browserBinaryMap` or `editorBinaryMap` in
  [helpers/default.nix](https://github.com/romek-codes/nexusystem/blob/main/helpers/default.nix).

## Add a keybinding

File:
[home/system/hyprland/bindings.nix](https://github.com/romek-codes/nexusystem/blob/main/home/system/hyprland/bindings.nix).
Every line in the `bind = [ ... ]` list is one shortcut. Existing lines:

```nix
(bind "${modKey} + E" (exec "uwsm app -- ${pkgs.thunar}/bin/thunar")) # File explorer (thunar)
(bind "${modKey} + C" (exec "rofi -show calc -modi calc -no-show-match -no-sort")) # Calculator
(bind "${shiftModKey} + T" (exec "noctalia-toggle")) # Toggle Noctalia
```

- `${modKey}` is SUPER, `${shiftModKey}` is SUPER + SHIFT, `${ctrlModKey}` is
  SUPER + CTRL.
- `exec "..."` runs a command. Start graphical apps with `uwsm app -- <command>`,
  like the existing lines do.

To open Obsidian with SUPER + O, add this line to the list:

```nix
(bind "${modKey} + O" (exec "uwsm app -- obsidian")) # Obsidian
```

Check [Keybindings](keybindings.md) first, so you do not reuse a key. Then
rebuild.

## Add a command palette entry

See [Command palette, Add your own entry](command_palette.md#add-your-own-entry).

## Change the theme

One line in `hosts/<your-hostname>/variables.nix`:

```nix
imports = [
  # Choose your theme here:
  ../../themes/example.nix
];
```

Replace `example.nix` with another file from
[themes/](https://github.com/romek-codes/nexusystem/tree/main/themes), rebuild,
then run `Reload theme` from the command palette. Details and how to make your
own: [Themes](themes.md).

To switch between light and dark only, use `Toggle light / dark theme` in the
command palette. It rebuilds the system for you.

## Change keyboard layout, time zone or language

All in `hosts/<your-hostname>/variables.nix`: `keyboardLayout`,
`extraKeyboardLayouts`, `timeZone`, `defaultLocale`, `extraLocale`. See
[Installation](installation.md#63-edit-variablesnix).

## Set up my monitors

`monitorConfig` in `hosts/<your-hostname>/variables.nix`. Each entry is one
string: `"<monitor>,<resolution>@<refresh rate>,<position>,<scale>"`.

```nix
monitorConfig = [
  "desc:Acer Technologies X28 ##GTIYMxgwAAt+,2560x1440@144.0,1080x0,1.0" # Main screen
  "desc:Iiyama North America PL2288H 0x01010101,1920x1080@60.0,0x0,1.0" # Vertical monitor
  "desc:Iiyama North America PL2288H 0x01010101,transform,1"
];
```

- Run `hyprctl monitors` to see the name and description of your monitors.
- `desc:<description>` selects a monitor by its description. Write a `#`
  inside a description as `##`.
- `"<monitor>,transform,1"` rotates a monitor.
- Monitors you do not list use their preferred resolution.

## Use Tailscale (VPN between my devices)

[Tailscale](https://tailscale.com) connects your devices in a private network,
wherever they are. The module
[nixos/tailscale.nix](https://github.com/romek-codes/nexusystem/blob/main/nixos/tailscale.nix)
turns it on. The example host does not import it, so add it to the `imports`
in `hosts/<your-hostname>/configuration.nix`:

```nix
imports =
  [ ./variables.nix ../../nixos/shared.nix ../../nixos/tailscale.nix ./hardware-configuration.nix ];
```

Rebuild, then log the machine in once:

```sh
sudo tailscale up
```

The command prints a link. Open it and sign in.

**Self-hosted control server.** Tailscale needs a control server that knows
your devices. By default that is Tailscale's own service. You can use your own
[Headscale](https://headscale.net) server instead. The server is not part of
the config. You choose it per machine when you log in:

```sh
sudo tailscale up --login-server https://<your-headscale-server>
```

If the login shows `headscale auth register --auth-id ... --user USERNAME`,
approve that pending device on the Headscale host. Replace the placeholders
with the request ID shown by the device and the intended Headscale user:

```sh
headscale auth register --auth-id <hskey-authreq-id> --user <headscale-user>
headscale nodes list
```

If Headscale runs in a container, execute those commands inside that container.
If the host has an `hs-approve` helper, use
`hs-approve <hskey-authreq-id> <headscale-user>` there instead; it also lists
the nodes afterward.
The request ID approves one pending registration. Check the new node in the list;
it can show as offline until the device finishes connecting.

**Subnet routes.** The module sets
`services.tailscale.extraSetFlags = [ "--accept-routes" ]`. A device in your
network can offer a route to addresses behind it (a "subnet route"), and you
approve that route on the control server. With `--accept-routes` this machine
uses such routes. Linux clients do not do that by default. Without the flag,
services that are only reachable through such a route do not work from this
machine, even if they work from your other devices.

What else the module does:

- Opens the firewall port Tailscale needs.
- Lets your user run `sudo tailscale ...` without a password.
- Other devices in the VPN are not trusted automatically. They only reach
  ports that this machine's firewall opens.

Check the state with:

```sh
tailscale status
```

!!! note
    `Toggle VPN` in the command palette is for an OpenVPN connection. It has
    nothing to do with Tailscale.

## Resources

Finding packages and options:

- [search.nixos.org/packages](https://search.nixos.org/packages): all
  packages. Use the `unstable` channel, this config follows `nixos-unstable`.
- [search.nixos.org/options](https://search.nixos.org/options): all NixOS
  (system) options.
- [Home Manager option search](https://home-manager-options.extranix.com/):
  all Home Manager (user) options.
- [MyNixOS](https://mynixos.com): packages and options of NixOS and Home
  Manager in one search.
- [Noogle](https://noogle.dev): search for Nix functions (`lib.*`,
  `builtins.*`).

Learning:

- [nix.dev](https://nix.dev): official tutorials and guides.
- [NixOS manual](https://nixos.org/manual/nixos/stable/): the reference for
  the system.
- [Home Manager manual](https://nix-community.github.io/home-manager/).
- [NixOS Wiki](https://wiki.nixos.org): how-tos for single programs and
  hardware.

Parts of this desktop:

- [Hyprland wiki](https://wiki.hypr.land): window manager.
- [Stylix](https://nix-community.github.io/stylix/): theming.
