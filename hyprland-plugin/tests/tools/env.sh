# hyprland-plugin/tests/tools/env.sh
# shellcheck shell=bash disable=SC2034
# Shared settings of the tools in this directory. Sourced, not run.
#
# Which Hyprland: every tool that compiles something or needs a program
# takes
#   --flake REF --host NAME
# anywhere among its arguments (as tests/vm/run.sh does): the flake whose
# nixosConfigurations.NAME.pkgs has the Hyprland the plugin is built
# against. The compiler and every program the tools use come from the same
# pkgs. PLUGIN_FLAKE and PLUGIN_HOST in the environment stand in for the
# two arguments. There is no default.
#
# Where things are written: --out DIR, or PLUGIN_TEST_OUT, or
# ${XDG_CACHE_HOME:-~/.cache}/criticality-shell/plugin-tests. Never the
# source tree, never a `result` link.
#
# JOBS: compiles at once (default 4).
#
# The four lines below are what ties the tools to this repository: where
# the plugin's sources, its tests and its derivation are. For another
# plugin, they and the `plugin` line of env.nix are what to change.
TOOLS=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
TESTS=$(dirname "$TOOLS")      # check.hpp, check_main.cpp, the *_test.cpp
PLUGIN=$(dirname "$TESTS")     # the plugin's sources and Makefile
CHECKOUT=$(dirname "$PLUGIN")  # holds nix/hyprland-plugin.nix

FLAKE=${PLUGIN_FLAKE:-}
HOST=${PLUGIN_HOST:-}
OUT=${PLUGIN_TEST_OUT:-${XDG_CACHE_HOME:-$HOME/.cache}/criticality-shell/plugin-tests}
JOBS=${JOBS:-4}
ME=$(basename "$0")

# How a test binary is run: the sanitizers print and exit non-zero, they
# never abort. handle_abort=1 has ASan take an abort() of the code under
# test too (an uncaught exception, an assert) and end the same way, so
# nothing here dumps core. A caller's own ASAN_OPTIONS / UBSAN_OPTIONS win.
SAN_ASAN=abort_on_error=0:disable_coredump=1:handle_abort=1:detect_leaks=1
SAN_UBSAN=print_stacktrace=1:abort_on_error=0

# take_args "$@": takes --flake, --host and --out out of the arguments and
# leaves the rest in ARGS. Whatever follows a `--` is left as it is.
ARGS=()
take_args() {
    ARGS=()
    while [ $# -gt 0 ]; do
        case $1 in
            --flake | --host | --out)
                [ $# -ge 2 ] || { echo "$ME: $1 needs a value" >&2; exit 64; }
                case $1 in
                    --flake) FLAKE=$2 ;;
                    --host) HOST=$2 ;;
                    --out) OUT=$2 ;;
                esac
                shift 2 ;;
            --) ARGS+=("$@"); break ;;
            *) ARGS+=("$1"); shift ;;
        esac
    done
}

# stops with one line when the flake or the host is missing
need_flake() {
    [ -n "$FLAKE" ] && [ -n "$HOST" ] && return 0
    echo "$ME: give --flake REF --host NAME (or PLUGIN_FLAKE and PLUGIN_HOST): the flake whose nixosConfigurations.NAME.pkgs has the Hyprland to build against" >&2
    exit 64
}

# makes the output directory and gives its full path
need_out() {
    mkdir -p "$OUT" || { echo "$ME: cannot make $OUT" >&2; exit 2; }
    OUT=$(cd "$OUT" && pwd)
}

# nix_args [CHECKOUT]: the arguments that select env.nix's attributes
nix_args() {
    NIX_ARGS=(--impure -f "$TOOLS/env.nix" --argstr flakeRef "$FLAKE" --argstr host "$HOST" --argstr checkout "${1:-$CHECKOUT}")
}

# nix_path ATTR [CHECKOUT]: builds an attribute of env.nix (no result link)
# and prints its store path. What Nix says goes to $OUT/nix.log.
nix_path() {
    local p
    nix_args "${2:-}"
    p=$(cd "$OUT" && nix build "${NIX_ARGS[@]}" --no-link --print-out-paths "$1" 2>"$OUT/nix.log" | tail -n 1)
    if [ -z "$p" ]; then
        echo "$ME: could not build '$1' from --flake $FLAKE --host $HOST. The last of $OUT/nix.log:" >&2
        tail -n 15 "$OUT/nix.log" >&2
        return 1
    fi
    echo "$p"
}

# in_env COMMAND...: runs a command in the build environment of the plugin's
# derivation (its g++, pkg-config and Hyprland's headers)
in_env() {
    nix_args
    (cd "$OUT" && nix develop "${NIX_ARGS[@]}" plugin -c "$@")
}

# the lines of a script's own header from its third to the first one that
# is not a comment, as its usage
usage() {
    sed -n '3,/^[^#]/p' "$0" | sed '$d; s/^# \{0,1\}//' >&2
    exit 2
}
