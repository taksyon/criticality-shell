# Arch Linux package

`criticality-shell-git` for the AUR: builds the tip of `main`.

The AUR repository holds exactly these three files:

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
