#!/usr/bin/env bash
# hyprland-plugin/tests/tools/example/run.sh
# The worked example of the render check, and a test of the tools
# themselves: a cross (three rectangles as one shape), filled, with a 2 px
# stroke round its outline, at scale 1.6.
#   example/run.sh --flake REF --host NAME [--out DIR]
# cross.json is the picture as geometry, for the reference rasteriser.
# cross.frag draws it right: the distance is to the outline's segments.
# cross-minsdf.frag draws it the well-known wrong way, a min() of one box
# distance per rectangle, which strokes the seams inside the cross.
# The right one has to come out within tolerance and the wrong one outside,
# or the tools are not telling the two apart. Pictures and diffs land under
# --out (example/).
# Exit status: 0 both as expected, 1 not, 64 no flake or host.
set -uo pipefail
. "$(dirname "${BASH_SOURCE[0]}")/../env.sh"
take_args "$@"
need_flake; need_out
here=$TOOLS/example; o=$OUT/example; mkdir -p "$o"
glsl() { "$TOOLS/glsl.sh" "$@" --flake "$FLAKE" --host "$HOST" --out "$OUT"; }
rects=100,0,100,200,0,40,100,80,200,40,100,80
# the cross's outline, one segment a line: x0,y0,x1,y1
segs=100,0,200,0,200,0,200,40,200,40,300,40,300,40,300,120,300,120,200,120,200,120,200,200
segs+=,200,200,100,200,100,200,100,120,100,120,0,120,0,120,0,40,0,40,100,40,100,40,100,0
common=(--size 300 200 --scale 1.6 --u "rects=$rects" --u fillCol=0.1,0.12,0.14,0.9 --u strokeCol=1,0.7,0.3,1 --u width=2)

glsl check "$here/quad.vert" "$here/cross.frag" || exit 1
glsl check "$here/quad.vert" "$here/cross-minsdf.frag" || exit 1
glsl reference "$here/cross.json" "$o/cross-ref.png" || exit 1
glsl render "$here/quad.vert" "$here/cross.frag" "$o/cross.png" "${common[@]}" --u "segs=$segs" --u nSegs=12 || exit 1
glsl render "$here/quad.vert" "$here/cross-minsdf.frag" "$o/cross-minsdf.png" "${common[@]}" || exit 1

# An edge antialiased as a ramp one device px wide is up to about 0.26 off
# the exact coverage at edges and concave corners: the mean is what judges.
rc=0
echo "== cross.frag against the reference (expected: within tolerance)"
glsl compare "$o/cross.png.npy" "$o/cross-ref.png.npy" --diff "$o/cross-diff.png" --max-tol 0.3 --mean-tol 0.002 || { echo "UNEXPECTED: outside tolerance"; rc=1; }
echo "== cross-minsdf.frag against the reference (expected: outside tolerance, the seams)"
if glsl compare "$o/cross-minsdf.png.npy" "$o/cross-ref.png.npy" --diff "$o/cross-minsdf-diff.png" --max-tol 0.3 --mean-tol 0.002; then
    echo "UNEXPECTED: within tolerance"; rc=1
fi
[ $rc = 0 ] && echo "ok: the right shader passes and the wrong one is caught (pictures in $o)"
exit $rc
