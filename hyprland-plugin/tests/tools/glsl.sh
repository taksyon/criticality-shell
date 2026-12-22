#!/usr/bin/env bash
# hyprland-plugin/tests/tools/glsl.sh
# Check a plugin shader pair the way Hyprland 0.57 will take it, render it
# offscreen, and compare the render with a reference.
#   glsl.sh check VERT FRAG
#   glsl.sh header FILE.hpp NAME OUTFILE
#   glsl.sh render VERT FRAG OUT.png --size W H [--scale S] [--u name=v[,v..]]...
#                  [--tex IMG] [--bg r,g,b] [--premult-out]
#   glsl.sh reference SPEC.json OUT.png [--ss N]
#   glsl.sh compare A B [--diff DIFF.png] [--max-tol T] [--mean-tol T]
# each with --flake REF --host NAME [--out DIR].
# check:     glslangValidator against GLSL ES 3.00 (what the plugin's
#            shaders declare, and what CShader::compileShader hands to the
#            driver unchanged), a link check of the pair, and the rules
#            glslang cannot know: `#version 300 es` on line 1, no #include
#            (Hyprland expands includes only for its own shaders).
# header:    writes the R"#(...)#" string constant NAME of a C++ header
#            (SCRAM_FRAG of shader.hpp, say) to OUTFILE, to check or render.
# render:    render.py: headless EGL (surfaceless: no window, no
#            compositor), writes OUT.png and OUT.png.npy.
# reference: refraster.py: the same picture from its geometry.
# compare:   compare.py: exit 0 within the tolerances, 1 outside, 2 sizes
#            differ.
# Exit status of check: 0 ok, 1 not. 64: no flake or host.
set -uo pipefail
. "$(dirname "${BASH_SOURCE[0]}")/env.sh"
take_args "$@"; set -- "${ARGS[@]}"
cmd=${1:-}; shift || true
case $cmd in check | header | render | reference | compare) ;; *) usage ;; esac
need_flake; need_out
python() { local p; p=$(nix_path python) || exit 2; PY=$p/bin/python3; }
check_one() { # file stage
    local f=$1 st=$2 rc=0
    head -1 "$f" | grep -qx '#version 300 es' || { echo "$f:1: error: first line must be '#version 300 es'"; rc=1; }
    grep -n '^[[:space:]]*#[[:space:]]*include' "$f" | sed "s|^|$f:|;s|$|  <- error: #include is not expanded for plugin shaders|" && rc=1
    cp "$f" "$tmp/s.$st"
    "$GLSLANG" "$tmp/s.$st" | grep -v '^s\.'"$st"'$' | sed "s|$tmp/s.$st|$f|g"
    [ "${PIPESTATUS[0]}" = 0 ] || rc=1
    return $rc
}
case $cmd in
    check)
        [ $# = 2 ] && [ -r "$1" ] && [ -r "$2" ] || usage
        p=$(nix_path glslang) || exit 2
        GLSLANG=$p/bin/glslangValidator
        mkdir -p "$OUT/glsl"; tmp=$(mktemp -d "$OUT/glsl/check.XXXXXX") || exit 2
        trap 'rm -rf "$tmp"' EXIT
        a=0; check_one "$1" vert || a=1; check_one "$2" frag || a=1
        # in and out of the two stages against each other: glslang's -l
        cp "$1" "$tmp/a.vert"; cp "$2" "$tmp/a.frag"
        "$GLSLANG" -l "$tmp/a.vert" "$tmp/a.frag" >"$tmp/log" 2>&1 || { a=1; sed "s|$tmp/a.vert|$1|g; s|$tmp/a.frag|$2|g" "$tmp/log"; }
        [ $a = 0 ] && echo "ok: $1 $2"
        exit $a ;;
    render)
        python
        exec env -u WAYLAND_DISPLAY -u DISPLAY -u HYPRLAND_INSTANCE_SIGNATURE "$PY" -I "$TOOLS/render.py" "$@" ;;
    reference) python; exec "$PY" -I "$TOOLS/refraster.py" "$@" ;;
    compare) python; exec "$PY" -I "$TOOLS/compare.py" "$@" ;;
    header)
        [ $# = 3 ] || usage
        python
        "$PY" -I -c '
import re, sys
s = open(sys.argv[1]).read()
m = re.search(r"\b" + re.escape(sys.argv[2]) + r"\s*=\s*R\"#\((.*?)\)#\"", s, re.S)
if not m: sys.exit("no R\"#(...)#\" constant named " + sys.argv[2])
open(sys.argv[3], "w").write(m.group(1))' "$@" ;;
esac
