#!/usr/bin/env bash
# hypr/share-picker.sh
# The screen-share portal's picker: xdg-desktop-portal-hyprland runs it as
# its screencopy:custom_picker_binary (installed as crit-share-picker). When
# the recorder has just picked a window in the switcher, it answers with
# that window and shows nothing; every other share (a browser, a call) is
# asked in the shell's own plate (services/SharePicker.qml,
# recording.sharePicker). With that off, or no shell to answer, it gets
# Hyprland's own picker, so that sharing never depends on the shell.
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

# Ask the shell: 0 with the choice in $answer ("cancel" for none), 1 when
# it can't be had from there. The lists go in files, not in the call: they
# can be longer than a call takes. The answer is a file too, put there whole.
dir=
trap '[ -z "$dir" ] || rm -rf -- "$dir"' EXIT
trap 'exit 1' HUP INT TERM
ask_shell() {
    command -v crit-shell >/dev/null || return 1
    dir=$(mktemp -d "${XDG_RUNTIME_DIR:-/run/user/$(id -u)}/criticality-share-ask.XXXXXX") || return 1
    printf '%s' "$XDPH_OUTPUT_SHARING_LIST" >"$dir/outputs"
    printf '%s' "$XDPH_WORKSPACE_SHARING_LIST_V2" >"$dir/workspaces"
    [ "$token" = 0 ] || : >"$dir/token"
    printf '%s' "$XDPH_WINDOW_SHARING_LIST" >"$dir/windows" || return 1
    [ "$(timeout 5 crit-shell ipc call sharePicker ask "$dir" 2>/dev/null)" = up ] || return 1
    local n=0
    while [ ! -e "$dir/answer" ]; do
        sleep 0.1
        n=$((n + 1))
        # still up, every few seconds: the shell may have been restarted
        if [ $((n % 30)) = 0 ] && [ "$(timeout 5 crit-shell ipc call sharePicker waiting "$dir" 2>/dev/null)" != yes ] &&
            [ ! -e "$dir/answer" ]; then
            return 1
        fi
    done
    # (its first line; the second is the request, for the shell's sake)
    IFS= read -r answer <"$dir/answer"
}

if [ -z "$addr" ]; then
    # not the recorder's
    token=0
    case " $* " in *" --allow-token "*) token=1 ;; esac
    if ask_shell; then
        case $answer in
        "[SELECTION]"*)
            printf '%s\n' "$answer"
            exit 0
            ;;
        *) exit 1 ;;
        esac
    fi
    # the portal's own picker, as without this one (exec: no trap runs)
    [ -z "$dir" ] || rm -rf -- "$dir"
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
