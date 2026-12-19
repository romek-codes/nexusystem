# Updating

On NixOS, "update" can mean two different things. It helps to keep them apart.

| | What happens | When you need it |
| -- | -- | -- |
| **Rebuild** | Builds the system from the config as it is now and switches to it. Program versions stay the same. | After every change to the config. |
| **Update** | Changes `flake.lock`, the file that pins the exact version of nixpkgs and all other dependencies ("flake inputs"). Nothing is installed yet. | When you want newer program versions. |
| **Upgrade** | Update + rebuild in one step. | The usual way to update the system. |

Every successful rebuild creates a new **generation**: a complete, numbered
version of your system. Older generations stay on disk for a while, so you can
go back.

## From the command palette

Open the [command palette](command_palette.md) (tap SUPER) and pick
`Nix helper`. A second menu opens:

| Entry | Command it runs | What it does |
| -- | -- | -- |
| `Rebuild` | `git add .`, then `nh os switch -j 1 --cores 2 -H <hostname> <configDirectory>` | Applies your config changes. |
| `Upgrade` | `nh os switch --update -j 1 --cores 2 -H <hostname> <configDirectory>` | Updates all flake inputs, then rebuilds. |
| `Update` | `nix flake update` | Only updates `flake.lock`. Run `Rebuild` afterwards to install the new versions. |
| `Search` | `nh search <term>` | Asks for a word and searches nixpkgs for packages. |
| `Clean` | `nh clean all --keep 3 --keep-since 4d` | Deletes old generations and unused packages, but keeps the 3 newest generations and everything from the last 4 days. See [Cleaning up](#cleaning-up). |
| `List generations` | `sudo nix-env -p /nix/var/nix/profiles/system --list-generations` | Lists the system generations with number and date. |

Each entry opens a terminal, runs the command and waits for RETURN at the end,
so you can read the output. After `Rebuild` and `Upgrade` you see a list of
the packages that were added, removed or changed.

The hostname and the config folder come from `hostname` and `configDirectory`
in your `variables.nix`. `-j 1 --cores 2` limits the build to one job on two
CPU cores. That is slower than the terminal commands below, which use all
cores.

## From a terminal

Rebuild:

```sh
cd ~/nexusystem
git add .
nh os switch -H <your-hostname> ~/nexusystem
```

Upgrade everything:

```sh
nh os switch --update -H <your-hostname> ~/nexusystem
```

Update only one input, for example nixpkgs:

```sh
nh os switch --update-input nixpkgs -H <your-hostname> ~/nexusystem
```

Or update `flake.lock` without rebuilding:

```sh
cd ~/nexusystem
nix flake update            # all inputs
nix flake update nixpkgs    # one input
```

`nh` is a friendlier front end for `nixos-rebuild`. This config sets its
default flake to your `configDirectory`
([home/programs/nh/default.nix](https://github.com/romek-codes/nexusystem/blob/main/home/programs/nh/default.nix)),
and `nh` uses the machine's hostname when you leave out `-H`. So after the
first build the short form works too:

```sh
nh os switch
nh os switch --update
```

Useful variants:

```sh
nh os switch --ask    # show what will change and ask before switching
nh os switch --dry    # only show what would be done
nh os boot            # build now, activate on the next boot
```

!!! note "Commit `flake.lock`"
    An update changes `flake.lock`. When the upgraded system works, commit the
    file. Then your repo describes exactly the system you are running, and you
    can go back to this state later.

    ```sh
    cd ~/nexusystem
    git add flake.lock
    git commit -m "update flake inputs"
    ```

### Automatic upgrades

If `autoUpgrade = true` in your `variables.nix`, the system upgrades itself
every night at 04:00: it updates nixpkgs, commits `flake.lock` and rebuilds.
It never reboots on its own. The example host has this turned off, and that is
the recommended setting while you are new to NixOS.

## Rolling back

If something is broken after a rebuild or upgrade, go back to the generation
before it.

### From the running system

```sh
nh os rollback
```

This switches back to the previous generation. To go to a specific one, look
up its number and pass it:

```sh
nh os info
nh os rollback --to <number>
```

The classic command does the same as the first one:

```sh
sudo nixos-rebuild switch --rollback
```

### From the boot menu

If the system does not start any more, reboot. The boot menu (systemd-boot)
lists the last 8 generations. Pick an older one with the arrow keys and press
ENTER.

Booting an old generation this way is temporary. To make it the default, run
`nh os rollback` once you are logged in, or fix the config and rebuild.

!!! warning "A rollback does not change your files"
    Rolling back changes the running system, not the config in
    `~/nexusystem`. The next rebuild builds the broken state again. Fix the
    config first, or undo the change in git. After a bad upgrade:

    ```sh
    cd ~/nexusystem
    git restore flake.lock
    ```

## Cleaning up

Old generations take disk space. The config cleans up in three ways:

- **Weekly garbage collection**: with `autoGarbageCollector = true` in
  `variables.nix`, generations older than 7 days and packages nothing uses any
  more are deleted once a week
  ([nixos/nix.nix](https://github.com/romek-codes/nexusystem/blob/main/nixos/nix.nix)).
- **`nh` cleaner**: also enabled. It keeps at least the 3 newest generations
  and everything from the last 4 days.
- **Boot menu**: only the last 8 generations are listed.

To clean by hand, pick `Nix helper -> Clean` in the command palette or run
the same command yourself:

```sh
nh clean all --keep 3 --keep-since 4d
```

Both keep the same generations as the `nh` cleaner, so you can still roll
back afterwards.

!!! warning "Plain `nh clean all` removes your way back"
    Without the options, `nh clean all` keeps only the current generation.
    After it you cannot roll back any more.

## When an update fails to build

First: nothing is broken. A build that fails does not touch the running
system.

1. **Read the end of the output.** The last lines name the package or the
   file and line that failed.

2. **An option error after an update** (`The option ... does not exist`,
   `... has been renamed`): this config follows `nixos-unstable`, where
   options change. Check whether upstream already fixed it and
   [merge the upstream changes](git_workflow.md#get-upstream-changes).

3. **A single package fails to build**: comment it out with `#` where it is
   listed (for example in
   [home/shared.nix](https://github.com/romek-codes/nexusystem/blob/main/home/shared.nix))
   and rebuild. Try again after a later update.

4. **Go back to the versions that worked.** If you committed `flake.lock`
   after the last good upgrade:

    ```sh
    cd ~/nexusystem
    git restore flake.lock
    nh os switch -H <your-hostname> ~/nexusystem
    ```

5. **Update less at once.** Update only nixpkgs and leave the rest:

    ```sh
    nix flake update nixpkgs
    ```

6. **A file was not found**: you created a file and did not run `git add .`.

7. **More detail**: add `--show-trace` to see where in the config an error
   comes from.

    ```sh
    nh os switch --show-trace -H <your-hostname> ~/nexusystem
    ```

If the build worked but the new system misbehaves, see
[Rolling back](#rolling-back).
