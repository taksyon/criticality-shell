#!/usr/bin/env bash
# hyprland-plugin/tests/tools/fuzz.sh
# Fuzz the Hyprland-free logic under ASan and UBSan.
#   fuzz.sh [HARNESS.cpp...] --flake REF --host NAME [--out DIR]
#           [--seconds N] [--seed N] [-- extra g++ flags]
# HARNESS.cpp: harness files (fuzz/fuzz.hpp has how one is written); all of
# fuzz/*_fuzz.cpp without one. A new logic header gets a new file there.
# The plugin's directory is on the include path. --seconds: how long the
# harnesses run, all together (default 20; the compile comes on top).
# --seed: another sequence of inputs than the fixed one.
# First the sanitizers themselves are tried (fuzz/sanitizer_selftest.cpp):
# which kinds of fault this compiler reports is printed, and without ASan
# and UBSan awake nothing is run. UBSan is built to go on after a report,
# each place reported once; nothing aborts, nothing dumps core (env.sh).
# Output and binaries go under --out (fuzz/).
# Exit status: 0 no property violated and no sanitizer report; 1 one or the
# other; 3 a harness did not compile or the sanitizers are not awake; 64 no
# flake or host.
set -uo pipefail
. "$(dirname "${BASH_SOURCE[0]}")/env.sh"
take_args "$@"; set -- "${ARGS[@]}"
seconds=20 seed='' files=() extra=()
while [ $# -gt 0 ]; do
    case $1 in
        --seconds) [ $# -ge 2 ] || usage; seconds=$2; shift 2 ;;
        --seed) [ $# -ge 2 ] || usage; seed=$2; shift 2 ;;
        --) shift; extra=("$@"); break ;;
        -*) usage ;;
        *) files+=("$(realpath "$1")"); shift ;;
    esac
done
[ ${#files[@]} = 0 ] && files=("$TOOLS"/fuzz/*_fuzz.cpp)
for f in "${files[@]}"; do [ -f "$f" ] || { echo "$ME: no harness $f" >&2; exit 2; }; done
need_flake; need_out
o=$OUT/fuzz; mkdir -p "$o"
CXXFLAGS=(-std=c++26 -g -O1 -Wall -Wextra -fno-omit-frame-pointer -fsanitize=address,undefined
    -fsanitize=float-cast-overflow,float-divide-by-zero -fsanitize-recover=undefined)
export ASAN_OPTIONS=${ASAN_OPTIONS:-$SAN_ASAN}
export UBSAN_OPTIONS=${UBSAN_OPTIONS:-print_stacktrace=0:halt_on_error=0:abort_on_error=0}
ulimit -c 0
reports() { grep -acE 'runtime error:|ERROR: (Address|Leak)Sanitizer' "$1"; }

# one nix develop for every compile: the selftest, then each harness
# (arguments: the number of flags, the flags, the harness files)
cmds='nf=$1; shift; flags=("${@:1:nf}"); shift "$nf"
g++ "${flags[@]}" "$TOOLS/fuzz/sanitizer_selftest.cpp" -o "$O/selftest" 2>"$O/selftest.compile.log" || { echo selftest >"$O/failed"; exit 1; }
for f; do
    n=$(basename "$f" .cpp)
    g++ "${flags[@]}" -I"$PLUGIN" -I"$TOOLS/fuzz" "$f" -o "$O/$n" 2>"$O/$n.compile.log" || { echo "$n" >"$O/failed"; exit 1; }
done'
rm -f "$o/failed"
flags=("${CXXFLAGS[@]}" "${extra[@]}")
if ! O=$o PLUGIN=$PLUGIN TOOLS=$TOOLS in_env bash -c "$cmds" _ "${#flags[@]}" "${flags[@]}" "${files[@]}"; then
    n=$(cat "$o/failed" 2>/dev/null || echo selftest)
    echo "$ME: $n did not compile:" >&2; cat "$o/$n.compile.log" >&2
    exit 3
fi
for f in "${files[@]}"; do n=$(basename "$f" .cpp); [ -s "$o/$n.compile.log" ] && cat "$o/$n.compile.log"; done

awake=() asleep=()
for kind in address float-cast float-divide signed-overflow; do
    "$o/selftest" $kind >/dev/null 2>"$o/selftest.$kind.err"
    if [ "$(reports "$o/selftest.$kind.err")" != 0 ]; then awake+=("$kind"); else asleep+=("$kind"); fi
done
echo "sanitizers: reported: ${awake[*]:-none}; NOT reported by this compiler: ${asleep[*]:-none}"
case " ${asleep[*]} " in
    *" address "* | *" float-cast "*) echo "$ME: ASan or UBSan is not awake in this build: a run would say nothing" >&2; exit 3 ;;
    *" signed-overflow "*) echo "  (signed overflow wraps here: nixpkgs' compiler wrapper passes -fno-strict-overflow, to the plugin's own build too. \`-- -fno-wrapv\` has UBSan report it.)" ;;
esac

rc=0
each=$(awk -v s="$seconds" -v n="${#files[@]}" 'BEGIN { print s / n }')
for f in "${files[@]}"; do
    n=$(basename "$f" .cpp)
    echo "== $n"
    "$o/$n" "$each" ${seed:+"$seed"} >"$o/$n.out" 2>"$o/$n.err"; r=$?
    cat "$o/$n.out"
    k=$(reports "$o/$n.err")
    echo "sanitizer reports: $k"
    if [ "$k" != 0 ]; then grep -aE 'runtime error:|ERROR: (Address|Leak)Sanitizer' "$o/$n.err" | head -n 20; echo "(all of it: $o/$n.err)"; fi
    if [ $r != 0 ] || [ "$k" != 0 ]; then rc=1; fi
    if [ $r != 0 ] && [ $r != 1 ]; then echo "the harness ended with status $r"; fi
done
exit $rc
