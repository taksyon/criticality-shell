#!/usr/bin/env bash
# hyprland-plugin/tests/tools/mutate.sh
# Mutation testing: would the unit tests notice if the logic were wrong?
#   mutate.sh [SET...] --flake REF --host NAME [--out DIR]
#             [--only NAME] [--timeout S] [--list]
# SET: a name from mutants/ (shaped_logic for mutants/shaped_logic.py) or a
# path to a set; all of mutants/*.py without one. mutate.py has what a set
# is and how a mutant is judged; a new logic file gets a new set there.
# --only NAME runs one mutant, --list prints them. JOBS mutants are built
# at once (default 4). Copies and logs go under --out (mutate/).
# Exit status: 0 every mutant killed, 1 one survived, 2 a set cannot be
# used as it is (mutate.py), 64 no flake or host.
set -uo pipefail
. "$(dirname "${BASH_SOURCE[0]}")/env.sh"
take_args "$@"; set -- "${ARGS[@]}"
sets=(); pass=()
while [ $# -gt 0 ]; do
    case $1 in
        --only | --timeout) [ $# -ge 2 ] || usage; pass+=("$1" "$2"); shift 2 ;;
        --list) pass+=("$1"); shift ;;
        -*) usage ;;
        *) if [ -f "$TOOLS/mutants/$1.py" ]; then sets+=("$TOOLS/mutants/$1.py"); else sets+=("$(realpath "$1")"); fi; shift ;;
    esac
done
[ ${#sets[@]} = 0 ] && sets=("$TOOLS"/mutants/*.py)
for s in "${sets[@]}"; do [ -f "$s" ] || { echo "$ME: no set $s" >&2; exit 2; }; done
need_flake; need_out
p=$(nix_path python) || exit 2
export ASAN_OPTIONS=${ASAN_OPTIONS:-$SAN_ASAN} UBSAN_OPTIONS=${UBSAN_OPTIONS:-$SAN_UBSAN}
in_env "$p/bin/python3" -I "$TOOLS/mutate.py" --plugin "$PLUGIN" --out "$OUT" --jobs "$JOBS" "${pass[@]}" "${sets[@]}"
