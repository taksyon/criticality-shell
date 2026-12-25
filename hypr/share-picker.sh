#!/usr/bin/env bash
# hypr/share-picker.sh
# The screen-share portal's picker for the shell's window recording:
# xdg-desktop-portal-hyprland runs it as its screencopy:custom_picker_binary
# (installed as crit-share-picker). When the recorder has just picked a
# window in the switcher, it answers with that window and shows nothing;
# every other share (a browser, a call) gets Hyprland's own picker.
#
# The recorder (services/Recorder.qml) leaves the window's address in
# $XDG_RUNTIME_DIR/criticality-share-pick as it starts gpu-screen-recorder.
# The file is taken at the first ask, and only while fresh, so a share that
# something else asks for later is never answered with it. The portal lists
# the windows in XDPH_WINDOW_SHARING_LIST, an entry each:
#   <id>[HC>]<class>[HT>]<title>[HE>]<address>[HA>]
# and takes `[SELECTION]/window:<id>` on stdout.

# (the recorder writes it by the same rule, XDG_RUNTIME_DIR set or not)
pick=${XDG_RUNTIME_DIR:-/run/user/$(id -u)}/criticality-share-pick
# how old the file may be, in seconds: the portal asks within a second or
# two of the recorder starting, and the recorder removes it once capture
# starts or the recording is given up
fresh=10

addr=
if [ -f "$pick" ]; then
    made=$(stat -c %Y -- "$pick" 2>/dev/null || echo 0)
    addr=$(head -n 1 -- "$pick")
    rm -f -- "$pick"
    [ $(($(date +%s) - made)) -le "$fresh" ] || addr=
fi

if [ -z "$addr" ]; then
    # not the recorder's: the portal's own picker, as without this one
    exec hyprland-share-picker "$@"
fi

# the address as hyprctl writes it (0x55d4d8a1b2c0); the portal writes
# the same number in decimal
hex=${addr#0x}
hex=${hex,,}
if ! [[ $hex =~ ^[0-9a-f]{1,15}$ ]]; then
    echo "crit-share-picker: not a window address: $addr" >&2
    exit 1
fi
want=$((16#$hex))

list=$XDPH_WINDOW_SHARING_LIST
while [[ $list == *"[HA>]"* ]]; do
    entry=${list%%"[HA>]"*}
    list=${list#*"[HA>]"}
    id=${entry%%"[HC>]"*}
    at=${entry##*"[HE>]"}
    at=${at,,}
    if [ "$at" = "$want" ] || [ "${at#0x}" = "$hex" ]; then
        printf '[SELECTION]/window:%s\n' "$id"
        exit 0
    fi
done

# the window is gone (closed since it was picked): no selection, so the
# share is refused and the recorder says it failed
echo "crit-share-picker: window $addr is not among the portal's windows" >&2
exit 1
