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

## A new release

1. Set the version in `CMakeLists.txt` and `nix/package.nix`, commit, then
   `git tag -a vX.Y.Z -m "criticality-shell X.Y.Z"` and push the tag.
2. In `release/PKGBUILD` set `pkgver`, put `pkgrel` back to 1, and run
   `updpkgsums` (pacman-contrib) for the new tarball's checksum.
3. `makepkg --printsrcinfo > .SRCINFO` and commit both files.
