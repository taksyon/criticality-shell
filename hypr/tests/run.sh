#!/usr/bin/env bash
# hypr/tests/run.sh
# Runs the restart's VM suite (standins-test.nix: this checkout's
# hypr/restart.sh and hypr/standins in a Hyprland inside a QEMU VM, in the
# Nix build sandbox) and gathers what it made. Nothing is started on the
# host but `nix build`. README.md has what the suite proves.
#
#   run.sh --flake REF --host NAME [--out DIR] [--sections LIST]
#          [--committed] [--again]
#
#   --flake REF      the flake whose nixosConfigurations.NAME.pkgs has the
#   --host NAME      Hyprland to test with (your system's flake and host)
#   --out DIR        where the results go; empty or not there yet.
#                    Default: a new directory from mktemp -d
#   --sections LIST  comma list of sections instead of all of them
#   --committed      test the checkout's HEAD commit, not its working tree
#   --again          run even if Nix has this very run cached
#
# Exit status: 0 no check failed; 1 a check failed; 2 the suite did not run
# to its end (see run.log); 64 bad arguments.
set -uo pipefail

here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
flake='' host='' out='' sections=all committed=false nonce=''
usage() { sed -n '8,18p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//' >&2; exit 64; }
while [ $# -gt 0 ]; do
    case $1 in
        --flake) flake=${2-}; shift 2 || usage ;;
        --host) host=${2-}; shift 2 || usage ;;
        --out) out=${2-}; shift 2 || usage ;;
        --sections) sections=${2-}; shift 2 || usage ;;
        --committed) committed=true; shift ;;
        --again) nonce=$(date +%s).$$; shift ;;
        *) usage ;;
    esac
done
[ -n "$flake" ] && [ -n "$host" ] || usage
git -C "$here" rev-parse --is-inside-work-tree > /dev/null 2>&1 || {
    echo "run.sh: not inside a git checkout, which the suite takes the files from" >&2
    exit 2
}
[ -n "$out" ] || out=$(mktemp -d "${TMPDIR:-/tmp}/crit-standins-vm.XXXXXX") || exit 2
mkdir -p "$out" || exit 2
[ -z "$(ls -A "$out")" ] || { echo "run.sh: $out is not empty" >&2; exit 64; }

nix build --impure --no-link --print-out-paths -L -f "$here/standins-test.nix" \
    --argstr flakeRef "$flake" --argstr host "$host" --arg committed "$committed" \
    --argstr sections "$sections" --argstr nonce "$nonce" \
    2>&1 | tee "$out/run.log" | grep --line-buffered -aE '### |CHECK [^ ]+: FAIL|NOTE |SUMMARY: |^error' | cut -c1-600 >&2
store=$(grep -aE '^/nix/store/[^ ]+-vm-test-run-criticality-standins$' "$out/run.log" | tail -n 1)
if [ -z "$store" ] || [ ! -f "$store/results-summary.txt" ]; then
    echo "run.sh: the suite did not run to its end. The last of $out/run.log:" >&2
    tail -n 30 "$out/run.log" | cut -c1-400 >&2
    exit 2
fi
cp -r --no-preserve=mode,ownership "$store"/. "$out"/ || exit 2
head -n 1 "$out/results-summary.txt"
echo "results: $out"
! grep -aq '^FAIL ' "$out/results-summary.txt"
