#!/usr/bin/env bash
# hyprland-plugin/tests/tools/scram_shader.sh
# The SCRAM close's shader, offscreen: does it draw nothing but the window's
# own picture (no backdrop, no box, no glow cut off at the box's edge, nothing
# left after the dot), in valid premultiplied alpha?
#   scram_shader.sh [--shader FILE.hpp] [--main main.cpp] --flake REF --host NAME [--out DIR]
# --shader: the header with SCRAM_VERT and SCRAM_FRAG (default: the plugin's
# shader.hpp); --main: where the options' defaults are read from (default:
# main.cpp beside that header). It takes both constants out with glsl.sh
# header, checks them with glsl.sh check, then scram_shader.py renders them
# with render.py at fixed t over a snapshot it makes (premultiplied, rounded
# see-through corners, a translucent strip, a shadow) and asserts on the
# .npy; its header lists the checks. Pictures land under --out
# (scram-shader/), composited over grey, with the premultiplied .npy beside.
# Exit status: 0 every check passed, 1 a check failed or the shader does not
# compile, 2 could not run, 64 no flake or host.
set -uo pipefail
. "$(dirname "${BASH_SOURCE[0]}")/env.sh"
take_args "$@"; set -- "${ARGS[@]}"
shader=$PLUGIN/shader.hpp main=
while [ $# -gt 0 ]; do
    case $1 in
        --shader) shader=$2; shift 2 ;;
        --main) main=$2; shift 2 ;;
        *) usage ;;
    esac
done
[ -n "$main" ] || main=$(dirname "$shader")/main.cpp
[ -r "$shader" ] && [ -r "$main" ] || { echo "$ME: cannot read $shader or $main" >&2; exit 2; }
need_flake; need_out
o=$OUT/scram-shader; rm -rf "$o"; mkdir -p "$o"
glsl() { "$TOOLS/glsl.sh" "$@" --flake "$FLAKE" --host "$HOST" --out "$OUT"; }

glsl header "$shader" SCRAM_VERT "$o/scram.vert" || exit 2
glsl header "$shader" SCRAM_FRAG "$o/scram.frag" || exit 2
glsl check "$o/scram.vert" "$o/scram.frag" || exit 1
py=$(nix_path python) || exit 2
exec env -u WAYLAND_DISPLAY -u DISPLAY -u HYPRLAND_INSTANCE_SIGNATURE "$py/bin/python3" -I "$TOOLS/scram_shader.py" \
    --vert "$o/scram.vert" --frag "$o/scram.frag" --main "$main" --render "$TOOLS/render.py" --out "$o"
