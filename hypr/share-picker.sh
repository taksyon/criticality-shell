#!/bin/sh
# hypr/share-picker.sh
# The screen-share portal's picker, drawn by the shell: what
# xdg-desktop-portal-hyprland runs to ask what an app may see, set in
# ~/.config/hypr/xdph.conf as
#
#   screencopy {
#       custom_picker_binary = crit-share-picker
#   }
#
# (crit-share-picker runs this; nix/package.nix). xdph gives the windows it
# can share in XDPH_WINDOW_SHARING_LIST, and --allow-token when its
# allow_token_by_default is on; it reads the answer from what this prints:
# "[SELECTION]<flags>/screen:<output>", "/window:<handle>" or
# "/region:<output>@<x>,<y>,<w>,<h>", and nothing (with a failing exit) for
# a refusal. The shell's shutter asks, in share mode
# (modules/shutter/Shutter.qml), and writes the answer to a file this
# waits on, since an IPC call can't wait for a person.
#
# With no shell to ask (not running, or one too old for the share call) it
# hands over to xdph's own picker, hyprland-share-picker, if there is one.

remember=false
for a; do
    [ "$a" = --allow-token ] && remember=true
done

dir=$(mktemp -d "${XDG_RUNTIME_DIR:-/tmp}/crit-share.XXXXXX") || exit 1
trap 'rm -rf -- "$dir"' EXIT
reply=$dir/reply

said=$(crit-shell ipc call share pick "$reply" "${XDPH_WINDOW_SHARING_LIST-}" "$remember" 2>/dev/null)
case $said in
ok) ;;
busy) exit 1 ;;
*)
    if command -v hyprland-share-picker >/dev/null; then
        trap - EXIT
        rm -rf -- "$dir"
        exec hyprland-share-picker "$@"
    fi
    exit 1
    ;;
esac

# Five minutes for a person to choose; the shell writes the file whole, so
# once it is there it is all there. A shell that went away meanwhile never
# answers: the share is refused when the time is up.
n=0
while [ ! -e "$reply" ]; do
    n=$((n + 1))
    [ $n -gt 3000 ] && exit 1
    sleep 0.1
done
answer=$(cat -- "$reply")
case $answer in
"[SELECTION]"*) printf '%s\n' "$answer" ;;
*) exit 1 ;;
esac
