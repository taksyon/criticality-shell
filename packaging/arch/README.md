<!-- packaging/arch/README.md -->
# Arch Linux packages

Two PKGBUILDs, each built from source with `makepkg`:

- `criticality-shell-git` (this directory): builds the tip of `main`.
- `criticality-shell` (`release/`): builds the tagged release from its
  tarball.

Build and install, from either directory:

    makepkg -si

The two packages replace each other. Each directory is complete on its own:
`PKGBUILD`, `.SRCINFO` and `criticality-shell.install`.

After any change to a `PKGBUILD`, regenerate its metadata before committing:

    makepkg --printsrcinfo > .SRCINFO

The git package computes `pkgver` from git at build time, so new commits
need no change here. Bump `pkgrel` when the packaging itself changes
(dependencies, install paths).

## The Hyprland plugins

Neither package has a Hyprland plugin in it: a plugin only loads into the
Hyprland it was built against, so it has to be built on your machine, and
again after every Hyprland update. The shell runs without them. With the
`hyprland` package installed (it has the headers):

1. The shell's own (the SCRAM close, floating windows that let go, palm
   rejection), from a checkout of this repository at the version you
   installed:

       make -C hyprland-plugin

2. [hyprshapes](https://github.com/taksyon/hyprshapes) (window shapes),
   from a checkout of its repository:

       cd packaging/arch && makepkg -si

   which installs `/usr/lib/hyprland/plugins/hyprshapes.so`. Or with
   hyprpm, as its README says; then leave `hyprshapes` out below, since
   hyprpm loads it.

3. In `hyprland.lua`, where you call `setup()`:

       crit.setup({
           plugin = "/path/to/hyprland-plugin/criticality-scram.so",
           hyprshapes = "/usr/lib/hyprland/plugins/hyprshapes.so",
       })

Release 0.10.0 is from before either plugin; this is for the git package,
until the next release.

## A new release

1. Set the version in `CMakeLists.txt` and `nix/package.nix`, commit, then
   `git tag -a vX.Y.Z -m "criticality-shell X.Y.Z"` and push the tag.
2. In `release/PKGBUILD` set `pkgver`, put `pkgrel` back to 1, bring its
   dependencies up to the git package's (`hyprshapes-git` is new since
   0.10.0), and run `updpkgsums` (pacman-contrib) for the
   new tarball's checksum.
3. `makepkg --printsrcinfo > .SRCINFO` and commit both files.
