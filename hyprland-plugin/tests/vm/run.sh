#!/usr/bin/env bash
# hyprland-plugin/tests/vm/run.sh
# Runs the plugins' VM suite (plugin-test.nix: a Hyprland with this checkout's
# plugin and hyprshapes inside a QEMU VM, in the Nix build sandbox) and gathers what it
# made. Nothing is started on the host but `nix build`. README.md has what
# the suite proves.
#
#   run.sh --flake REF --host NAME [--out DIR] [--sections LIST]
#          [--committed] [--again] [--jobs N]
#
#   --flake REF      the flake whose nixosConfigurations.NAME.pkgs has the
#   --host NAME      Hyprland to test against (your system's flake and host)
#   --out DIR        where the pictures and results go; must be empty or
#                    not there yet. Default: a new directory from mktemp -d
#   --sections LIST  comma list of sections instead of all of them
#   --committed      test the checkout's HEAD commit, not its working tree
#   --again          run even if Nix has this very run cached
#   --jobs N         nix build --max-jobs (default 2)
#
# Exit status: 0 no check failed; 1 a check failed or Hyprland crashed;
# 2 the suite did not run to its end (see run.log); 64 bad arguments.
set -uo pipefail

here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
flake='' host='' out='' sections=all committed=false nonce='' jobs=2

usage() { sed -n '8,19p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//' >&2; exit 64; }
while [ $# -gt 0 ]; do
    case $1 in
        --flake) flake=${2-}; shift 2 || usage ;;
        --host) host=${2-}; shift 2 || usage ;;
        --out) out=${2-}; shift 2 || usage ;;
        --sections) sections=${2-}; shift 2 || usage ;;
        --jobs) jobs=${2-}; shift 2 || usage ;;
        --committed) committed=true; shift ;;
        --again) nonce=$(date +%s).$$; shift ;;
        *) usage ;;
    esac
done
[ -n "$flake" ] && [ -n "$host" ] || usage

# the plugin and the suite are taken by builtins.fetchGit: that needs git's
# own record of the files, not just the files
if ! git -C "$here" rev-parse --is-inside-work-tree >/dev/null 2>&1; then
    echo "run.sh: $here is not inside a git checkout. The suite takes the plugin and its own scripts from the checkout's tracked files (builtins.fetchGit), so it runs from a clone or a worktree of the repository, not from a tarball or a copy without .git." >&2
    exit 2
fi

if [ -z "$out" ]; then
    out=$(mktemp -d "${TMPDIR:-/tmp}/crit-plugins-vm.XXXXXX") || exit 2
else
    mkdir -p "$out" || exit 2
    if [ -n "$(ls -A "$out")" ]; then
        echo "run.sh: $out is not empty" >&2
        exit 64
    fi
fi
out=$(cd "$out" && pwd)

if pgrep -f qemu-system >/dev/null 2>&1; then
    echo "run.sh: note: a QEMU is already running on this machine; two VMs at once make the timing-sensitive checks unreliable" >&2
fi

echo "run.sh: results in $out (the whole log: $out/run.log)" >&2
# the checks as they come, the rest of the log only in the file
nix build --impure --no-link --print-out-paths --max-jobs "$jobs" -L \
    -f "$here/plugin-test.nix" \
    --argstr flakeRef "$flake" --argstr host "$host" \
    --arg strict false --arg committed "$committed" \
    --argstr sections "$sections" --argstr nonce "$nonce" \
    2>&1 | tee "$out/run.log" | grep --line-buffered -aE '### |CHECK [^ ]+: (FAIL|NOT TESTED)|SUMMARY: |^error' >&2
rc=${PIPESTATUS[0]}

store=$(grep -aE '^/nix/store/[^ ]+-vm-test-run-criticality-plugins$' "$out/run.log" | tail -n 1)
if [ "$rc" != 0 ] || [ -z "$store" ] || [ ! -f "$store/results-summary.txt" ]; then
    echo "run.sh: the suite did not run to its end (nix build: $rc). The last of $out/run.log:" >&2
    tail -n 30 "$out/run.log" | cut -c1-400 >&2
    exit 2
fi

cp -r --no-preserve=mode,ownership "$store"/. "$out"/ || exit 2
echo "$store" > "$out/store-path.txt"
if ! grep -aq 'vm-test-run-criticality-plugins> ' "$out/run.log"; then
    echo "run.sh: Nix had this run cached (same tree, same Hyprland, same sections): these are its results, the VM did not run again. --again runs it." >&2
fi

summary=$out/results-summary.txt
head -n 1 "$summary"
grep -aE '^(FAIL|NOT TESTED) ' "$summary" | cut -c1-600
echo "pictures: $out/*.png, zoomed crops in $out/crops/; every check: $summary"

fails=$(grep -ac '^FAIL ' "$summary")
if [ "$fails" != 0 ] || ! head -n 1 "$summary" | grep -q 'Hyprland crashes 0;'; then
    exit 1
fi
exit 0
