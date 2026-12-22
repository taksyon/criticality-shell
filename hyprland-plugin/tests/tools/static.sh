#!/usr/bin/env bash
# hyprland-plugin/tests/tools/static.sh
# Static checks of plugin sources, in the plugin's build environment.
#   static.sh tidy|cppcheck|analyzer FILE.cpp... --flake REF --host NAME [--out DIR]
# tidy:     clang-tidy with the check set below (Hyprland's own .clang-tidy
#           is tuned for Hyprland and noisy on plugin code)
# cppcheck: cppcheck on the plugin's files only (Hyprland's headers are not
#           analysed: with -I it takes minutes)
# analyzer: g++ -fanalyzer with the plugin's flags (-fsyntax-only is not
#           enough for the analyzer, so it compiles to /dev/null)
# What they find goes to the terminal; nothing is written beside the
# sources. Read the output: the exit status is the tool's own for the last
# file and says little. 64: no flake or host.
set -uo pipefail
. "$(dirname "${BASH_SOURCE[0]}")/env.sh"
take_args "$@"; set -- "${ARGS[@]}"
tool=${1:-}; shift || true
case $tool in tidy | cppcheck | analyzer) ;; *) usage ;; esac
[ $# = 0 ] && usage
need_flake; need_out
files=(); for f in "$@"; do files+=("$(realpath "$f")"); done
dir=$(dirname "${files[0]}")
inenv() { in_env bash -c "$1" _ "${files[@]}"; }
FLAGS='-fPIC -std=c++26 -O2 $(pkg-config --cflags pixman-1 libdrm hyprland)'
case $tool in
    tidy)
        CHECKS='-*,bugprone-*,-bugprone-easily-swappable-parameters,-bugprone-narrowing-conversions,performance-*,clang-analyzer-*,-clang-analyzer-optin.*,misc-redundant-expression,readability-container-size-empty'
        TIDY=$(command -v clang-tidy) || { p=$(nix_path clang-tools) || exit 2; TIDY=$p/bin/clang-tidy; }
        inenv "for f; do \"$TIDY\" --quiet --checks='$CHECKS' --header-filter='$dir/.*' \"\$f\" -- $FLAGS -x c++ 2>&1 | grep -v '^[0-9]* warnings generated'; done" ;;
    cppcheck)
        p=$(nix_path cppcheck) || exit 2
        "$p/bin/cppcheck" --std=c++20 --language=c++ --enable=warning,performance,portability --inline-suppr --quiet \
            --suppress=missingIncludeSystem --suppress=missingInclude -I"$dir" "${files[@]}" ;;
    analyzer)
        inenv "for f; do g++ $FLAGS -fanalyzer -Wall -Wextra -c \"\$f\" -o /dev/null; done" ;;
esac
