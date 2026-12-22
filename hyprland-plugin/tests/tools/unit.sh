#!/usr/bin/env bash
# hyprland-plugin/tests/tools/unit.sh
# Compile plain C++ (no Hyprland header) with ASan and UBSan and run it.
#   unit.sh FILE.cpp... --flake REF --host NAME [--out DIR] [-- extra g++ flags]
# FILE.cpp...: the test files and whatever sources they need, as paths from
# where you stand. Test files include "check.hpp" (TEST, EXPECT,
# EXPECT_NEAR); the tests directory is on the include path and its
# check_main.cpp is added for you. The compiler is the plugin's (the g++ of
# its build environment).
# Exit status: 0 all passed, 1 a failed expectation or a sanitizer report,
# 3 it did not compile, 64 no flake or host. The sanitizers print and exit,
# they do not abort (env.sh), so nothing dumps core. The binary goes under
# --out (unit/).
set -uo pipefail
. "$(dirname "${BASH_SOURCE[0]}")/env.sh"
take_args "$@"; set -- "${ARGS[@]}"
srcs=(); extra=()
while [ $# -gt 0 ]; do
    [ "$1" = -- ] && { shift; extra=("$@"); break; }
    srcs+=("$(realpath "$1")"); shift
done
[ ${#srcs[@]} = 0 ] && usage
need_flake; need_out
mkdir -p "$OUT/unit"
bin=$OUT/unit/test-$(echo "${srcs[*]} ${extra[*]}" | sha1sum | cut -c1-8)
in_env g++ -std=c++26 -g -O1 -Wall -Wextra -fno-omit-frame-pointer -fsanitize=address,undefined \
    -fno-sanitize-recover=undefined -I"$TESTS" "${extra[@]}" "${srcs[@]}" "$TESTS/check_main.cpp" -o "$bin" || exit 3
ulimit -c 0
ASAN_OPTIONS=${ASAN_OPTIONS:-$SAN_ASAN} UBSAN_OPTIONS=${UBSAN_OPTIONS:-$SAN_UBSAN} "$bin"
