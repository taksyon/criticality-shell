#!/usr/bin/env bash
# hyprland-plugin/tests/tools/build.sh
# Build the plugin against one exact Hyprland.
#   build.sh dev  [PLUGIN_DIR] --flake REF --host NAME [--out DIR]
#   build.sh real [CHECKOUT]   --flake REF --host NAME [--out DIR]
#   build.sh both [CHECKOUT]   --flake REF --host NAME [--out DIR]
# dev:  fast: out of the tree, incremental, with -Wall -Wextra; every
#       warning and error is listed once and counted (plugin.mk).
# real: the plugin's own derivation (nix build, no result link); prints the
#       .so in the store.
# both: dev, then real if dev built.
# PLUGIN_DIR defaults to the directory with the plugin's Makefile in this
# checkout, CHECKOUT to this checkout; give another worktree's to build
# that one. Objects and logs go under --out (env.sh has the default),
# never into the source tree.
# Exit status: 0 built (warnings do not change it: read the count), other:
# the build failed; 64: no flake or host.
set -uo pipefail
. "$(dirname "${BASH_SOURCE[0]}")/env.sh"
take_args "$@"; set -- "${ARGS[@]}"
mode=${1:-}; arg=${2:-}
case $mode in dev | real | both) ;; *) usage ;; esac
need_flake; need_out

dev() {
    local src; src=$(realpath "${1:-$PLUGIN}") || return 2
    [ -f "$src/Makefile" ] || { echo "$ME: no Makefile in $src" >&2; return 2; }
    local key; key=$(echo -n "$src" | sha1sum | cut -c1-10)
    local out=$OUT/build/$key
    mkdir -p "$out"; local log=$out/build.log
    local t0=$SECONDS
    in_env make -j"$JOBS" -f "$TOOLS/plugin.mk" SRC="$src" OUT="$out" >"$log" 2>&1
    local rc=$?
    grep -E ': (warning|error):' "$log" | sort -u
    echo "warnings: $(grep -E ': warning:' "$log" | sort -u | wc -l)  errors: $(grep -E ': error:' "$log" | sort -u | wc -l)  time: $((SECONDS - t0)) s"
    if [ $rc = 0 ]; then
        echo "ok: $out/$(sed -n 's/^NAME *= *//p' "$src/Makefile").so"
    else
        echo "FAILED (the whole log: $log)"; tail -n 20 "$log"
    fi
    return $rc
}
real() {
    local root; root=$(realpath "${1:-$CHECKOUT}") || return 2
    local log=$OUT/build/real.log
    mkdir -p "$OUT/build"
    local t0=$SECONDS p rc
    nix_args "$root"
    p=$(cd "$OUT" && nix build "${NIX_ARGS[@]}" --no-link --print-out-paths -L plugin 2>"$log")
    rc=$?
    echo "time: $((SECONDS - t0)) s"
    if [ $rc = 0 ]; then
        echo "ok: $(find "$p/lib" -maxdepth 1 -name '*.so' -print -quit)"
    else
        echo "FAILED (the whole log: $log)"; tail -n 30 "$log"
    fi
    return $rc
}
case $mode in
    dev) dev "$arg" ;;
    real) real "$arg" ;;
    both) dev "${arg:+$arg/$(basename "$PLUGIN")}" && real "$arg" ;;
esac
