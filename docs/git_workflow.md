# Your own copy and upstream changes

Your system is built from a git repository on your disk. This page shows how
to save your own changes and how to get new changes from the original repo
without losing yours.

!!! note "Words used on this page"
    - **Upstream**: the original repo,
      [romek-codes/nexusystem](https://github.com/romek-codes/nexusystem).
    - **Fork**: your own copy of it on GitHub. You can push to it.
    - **Remote**: a name for a repo on a server. `origin` is your fork,
      `upstream` is the original.

## How it fits together

```text
romek-codes/nexusystem  (upstream)   you only read from it
          |
          |  git fetch upstream
          v
~/nexusystem            (on your PC) you edit and build here
          |
          |  git push
          v
<your-username>/nexusystem (origin)  your backup on GitHub
```

The folder on your disk is the one set as `configDirectory` in
`hosts/<your-hostname>/variables.nix`. By default that is `~/nexusystem`. If
you followed the [Installation](installation.md) guide, you already cloned
your fork there.

## One-time setup

Tell git where the original repo is:

```sh
cd ~/nexusystem
git remote add upstream https://github.com/romek-codes/nexusystem.git
```

Check it:

```sh
git remote -v
```

You should see `origin` (your fork) and `upstream` (the original).

To push to your fork you need an SSH key on GitHub, or you clone and push over
HTTPS with a token. For the SSH key see
[GitHub keys](usage_tips.md#github-keys-ssh-gpg).

## Save your own changes

After you changed something and the rebuild worked:

```sh
cd ~/nexusystem
git add .
git commit -m "add my host"
git push
```

Commit often. A commit is a point you can go back to.

!!! warning "New files must be added before a rebuild"
    A flake (a Nix project like this one) only sees files that git knows
    about. A file you just created does not exist for the build until you run
    `git add`. You do not have to commit, adding is enough:

    ```sh
    git add .
    ```

    `Nix helper -> Rebuild` in the command palette runs `git add .` for you.
    `Nix helper -> Upgrade` and a plain `nh os switch` do not.

!!! note
    The file `theme-variant-state.json` in the repo root changes when you use
    `Toggle light / dark theme`. That is expected. Commit it with your other
    changes.

## Get upstream changes

Do this when you want new features or fixes from the original repo.

1. Make sure your own work is committed. `git status` should show nothing to
   commit.

2. Download the upstream changes and merge them into yours:

    ```sh
    cd ~/nexusystem
    git fetch upstream
    git merge upstream/main
    ```

3. If git reports conflicts, fix them (next section). Then finish the merge:

    ```sh
    git add .
    git commit
    ```

4. Rebuild, so you know the merged config works:

    ```sh
    nh os switch -H <your-hostname> ~/nexusystem
    ```

5. Push the result to your fork:

    ```sh
    git push
    ```

To give up in the middle of a conflict and get your files back as they were:

```sh
git merge --abort
```

If the merge is done, the rebuild fails and you want to go back to the state before the merge:

```sh
git reset --hard ORIG_HEAD
```

!!! warning
    `git reset --hard` throws away uncommitted changes. That is why step 1
    matters.

!!! note "Why merge and not `git pull`"
    This config sets `pull.rebase = true` for git
    ([home/programs/git/default.nix](https://github.com/romek-codes/nexusystem/blob/main/home/programs/git/default.nix)).
    So `git pull upstream main` would rebase: it rewrites your commits on top
    of upstream, and you would then have to force-push to your fork.
    `git merge` keeps your history as it is and a normal `git push` works.

## Typical conflict spots

A conflict happens when you and upstream changed the same lines. Git marks the
place in the file like this:

```text
<<<<<<< HEAD
your version
=======
upstream version
>>>>>>> upstream/main
```

Edit the file so that it contains what you want, remove the three marker
lines, then `git add` the file.

These are the places where it usually happens:

### `flake.nix`

You added your host to `nixosConfigurations`. Upstream sometimes changes the
same block. Keep both: all upstream hosts **and** your own block.

```nix
<your-hostname> = nixpkgs.lib.nixosSystem {
  modules = sharedModules ++ [ ./hosts/<your-hostname>/configuration.nix ];
};
```

### `flake.lock`

This file pins the versions of all dependencies. It conflicts when you updated
(see [Updating](updating.md)) and upstream updated too. Do not edit it by
hand. Take the upstream version:

```sh
git checkout --theirs flake.lock
git add flake.lock
```

If you want newer versions than upstream, run an update after the merge is
done.

### `home/shared.nix`

This is the list of programs shared by all hosts. Upstream changes it often.
If you also edited it, you will get conflicts here again and again.

To avoid that, put your own programs into your host instead:
`hosts/<your-hostname>/home.nix` has a `packages` list for exactly this. See
[How do I...](how_do_i.md#add-a-program-for-my-user).

### `theme-variant-state.json`

Holds the light/dark choice per host name. If it conflicts, keep both lines,
or keep only the line with your host name.

### What does not conflict

- `hosts/<your-hostname>/`: upstream does not have this folder. Your
  `variables.nix`, `configuration.nix`, `home.nix` and
  `hardware-configuration.nix` are never touched by a merge.
- The other folders in `hosts/` (`lenovo-yoga`, `meshify`, `work`) are the
  author's machines. Leave them alone. They do not affect your build.

## New variables after a merge

Upstream sometimes adds a new setting to `hosts/example/variables.nix`. Your
own `variables.nix` does not get it automatically, because it is your file.
Some settings have a fallback, others make the build fail with
`attribute '...' missing`.

After a merge, compare your file with the example and copy what is new:

```sh
diff ~/nexusystem/hosts/example/variables.nix \
  ~/nexusystem/hosts/<your-hostname>/variables.nix
```

## Sending a change back

Found a bug or built something others could use? See
[Contributing](contributing.md). Make the pull request from a branch that
does not contain your host folder.
