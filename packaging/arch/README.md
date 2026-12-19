# Arch Linux packages

Two packages for the AUR:

- `criticality-shell-git` (this directory): builds the tip of `main`.
- `criticality-shell` (`release/`): builds the tagged release from its
  tarball.

Each AUR repository holds exactly these three files from its directory:

- `PKGBUILD`
- `.SRCINFO`
- `criticality-shell.install`

Build and install locally:

    makepkg -si

After any change to `PKGBUILD`, regenerate the metadata before committing:

    makepkg --printsrcinfo > .SRCINFO

`pkgver` is computed from git at build time, so a new commit upstream needs
no push to the AUR. Bump `pkgrel` when the packaging itself changes
(dependencies, install paths).

## A new release

1. Set the version in `CMakeLists.txt` and `nix/package.nix`, commit, then
   `git tag -a vX.Y.Z -m "criticality-shell X.Y.Z"` and push the tag.
2. In `release/PKGBUILD` set `pkgver`, put `pkgrel` back to 1, and run
   `updpkgsums` (pacman-contrib) for the new tarball's checksum.
3. `makepkg --printsrcinfo > .SRCINFO`, then push the three files to the
   `criticality-shell` AUR repository.
