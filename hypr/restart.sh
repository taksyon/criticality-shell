#!/bin/sh
# hypr/restart.sh
# Restart criticality-shell without the screen going bare (Hyprland, Lua
# config):
#
#   restart.sh [command...]        the command starts it; default: crit-shell -d
#
# A restart is a new process, so the old shell's bar, frame and wallpaper
# have to go before the new ones are drawn. Hyprland fades a closing layer
# out from a picture of it: this makes that fade a long hold, so the picture
# stays up while the new shell starts, then drops it once the new shell is
# on screen. The screen edges are Hyprland's own reservation there (the
# shell's services/Reserved.qml), so they stay and no window is resized. Then
# a toast says it is back.
#
# Anywhere that can't be done (another compositor, a hyprland.conf config,
# animations off, no shell running), it is a plain stop and start.

[ $# -gt 0 ] || set -- crit-shell -d
uid=$(id -u)
pattern='[q]uickshell.*/share/criticality-shell'
here=$(dirname "$(readlink -f "$0")")
# the running shells: Quickshell's list by shell ID (it has every build's,
# and a shell Quickshell relaunched after a crash, which has no arguments
# left for the pattern), and the pattern for one that isn't listed. The
# shell itself, and `apps`: the apps of its that run as processes of their
# own (shell IDs criticality-<app>, roots under apps/), which end with the
# shell that started them; one that did not goes too, being the old build
pids() {
    {
        crit-shell list --all 2>/dev/null |
            awk '/Process ID:/ { p = $3 } /Shell ID: criticality$/ { print p }'
        pgrep -u "$uid" -f "$pattern( |\$)"
    } | sort -u
}
apps() {
    {
        crit-shell list --all 2>/dev/null |
            awk '/Process ID:/ { p = $3 } /Shell ID: criticality-[a-z0-9-]+$/ { print p }'
        pgrep -u "$uid" -f "$pattern/apps/"
    } | sort -u
}
shells=$(pids | tr '\n' ' ')
old="$shells$(apps | tr '\n' ' ')"
# any of those still there
left() {
    for p in $old; do
        ! kill -0 "$p" 2>/dev/null || return 0
    done
    return 1
}

stop() {
    # shellcheck disable=SC2086
    [ -z "$old" ] || kill $old 2>/dev/null
    i=0
    while left && [ $i -lt 30 ]; do
        sleep 0.1
        i=$((i + 1))
    done
}
plain() {
    stop
    exec "$@"
}
lua() { [ "$(hyprctl eval "$1" 2>/dev/null)" = ok ]; }

[ -n "$shells" ] && [ -n "$HYPRLAND_INSTANCE_SIGNATURE" ] && command -v hyprctl >/dev/null 2>&1 || plain "$@"
case $(hyprctl getoption animations:enabled 2>/dev/null | head -n 1) in
    *true | *1) ;;
    *) plain "$@" ;;
esac

# What an animation is set to now, as the Lua that puts it back: its own
# setting, or the nearest one above it in the animation tree ($2...)
setting() {
    leaf=$1
    hyprctl animations 2>/dev/null | awk -v leaf="$leaf" -v chain="$*" '
        $1 == "name:" { n = $2 }
        $1 == "overridden:" { o[n] = $2 }
        $1 == "bezier:" { b[n] = $2 }
        $1 == "enabled:" { e[n] = $2 }
        $1 == "speed:" { s[n] = $2 }
        $1 == "style:" { st[n] = $2 }
        END {
            k = split(chain, c, " ")
            for (i = 1; i <= k; i++)
                if (o[c[i]] == 1) {
                    if (e[c[i]] == 1)
                        printf "hl.animation({ leaf = \"%s\", enabled = true, speed = %s, bezier = \"%s\"%s })", leaf, s[c[i]], b[c[i]], (st[leaf] != "" ? ", style = \"" st[leaf] "\"" : "")
                    else
                        printf "hl.animation({ leaf = \"%s\", enabled = false })", leaf
                    exit
                }
        }'
}
fade=$(setting fadeLayersOut fadeLayers layers global)
case $fade in *"enabled = true"*) ;; *) plain "$@" ;; esac
restore=$fade

# hold: nothing of a closing layer's picture goes until the very end of
# 10 s (the longest there is)
lua 'hl.curve("criticalityHold", { type = "bezier", points = { { 1, 0 }, { 1, 0 } } }); hl.animation({ leaf = "fadeLayersOut", enabled = true, speed = 100, bezier = "criticalityHold" })' || plain "$@"
release() {
    # animations off and on again ends the fades under way: the pictures go
    lua 'hl.config({ animations = { enabled = false } })'
    sleep 0.1
    lua "hl.config({ animations = { enabled = true } }); $restore"
}
trap release EXIT
trap 'exit 1' INT TERM HUP

stop
"$@" > /dev/null 2>&1

# the new shell's frame on screen
i=0
up=
while [ $i -lt 85 ]; do
    new=$(pids | head -n 1)
    if [ -n "$new" ] && hyprctl layers 2>/dev/null | grep -q "namespace: criticality-shell, pid: $new\$"; then
        up=1
        break
    fi
    sleep 0.1
    i=$((i + 1))
done
# (and faded in)
[ -z "$up" ] || sleep 0.8
release
trap - EXIT

if [ -z "$up" ]; then
    hyprctl notify 3 10000 0 "criticality-shell didn't come back: start it with crit-shell -d" > /dev/null 2>&1
    exit 1
fi
i=0
while ! "$1" ipc call toast post "Shell restarted" "Back on line" restart_alt ok > /dev/null 2>&1 && [ $i -lt 20 ]; do
    sleep 0.3
    i=$((i + 1))
done
exit 0
