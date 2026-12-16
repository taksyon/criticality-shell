#!/bin/sh
# Restart criticality-shell without the screen going bare (Hyprland, Lua
# config):
#
#   restart.sh [command...]        the command starts it; default: crit-shell -d
#
# A restart is a new process, so the old shell's bar, frame and wallpaper
# have to go before the new ones are drawn. Hyprland fades a closing layer
# out from a picture of it: this makes that fade a long hold, so the picture
# stays up while the new shell starts, then drops it once the new shell is
# on screen. A stand-in (hold.qml) keeps the screen edges reserved
# meanwhile, so the windows stay put. Then a toast says it is back.
#
# Anywhere that can't be done (another compositor, a hyprland.conf config,
# animations off, no shell running), it is a plain stop and start.

[ $# -gt 0 ] || set -- crit-shell -d
uid=$(id -u)
pattern='[q]uickshell.*/share/criticality-shell'
here=$(dirname "$(readlink -f "$0")")
old=$(pgrep -u "$uid" -f "$pattern" | tr '\n' ' ')

stop() {
    # shellcheck disable=SC2086
    [ -z "$old" ] || kill $old 2>/dev/null
    i=0
    while [ -n "$old" ] && kill -0 $old 2>/dev/null && [ $i -lt 30 ]; do
        sleep 0.1
        i=$((i + 1))
    done
}
plain() {
    stop
    exec "$@"
}
lua() { [ "$(hyprctl eval "$1" 2>/dev/null)" = ok ]; }

[ -n "$old" ] && [ -n "$HYPRLAND_INSTANCE_SIGNATURE" ] && command -v hyprctl >/dev/null 2>&1 || plain "$@"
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
move=$(setting windowsMove windows global)
case $fade in *"enabled = true"*) ;; *) plain "$@" ;; esac
restore="$fade${move:+; $move}"

# Hold: nothing of a closing layer's picture goes until the very end of
# 10 s (the longest there is). The windows' moves are held the same way: the
# stand-in and the shell's own reservations change hands a frame or two
# apart, and without this the windows start for the frame's space and turn
# back.
lua 'hl.curve("criticalityHold", { type = "bezier", points = { { 1, 0 }, { 1, 0 } } }); hl.animation({ leaf = "fadeLayersOut", enabled = true, speed = 100, bezier = "criticalityHold" })' || plain "$@"
[ -z "$move" ] || lua 'hl.animation({ leaf = "windowsMove", enabled = true, speed = 100, bezier = "criticalityHold" })'

hold=
release() {
    [ -z "$hold" ] || kill "$hold" 2>/dev/null
    # animations off and on again ends the fades under way: the pictures go
    lua 'hl.config({ animations = { enabled = false } })'
    sleep 0.1
    lua "hl.config({ animations = { enabled = true } }); $restore"
}
trap release EXIT
trap 'exit 1' INT TERM HUP

# the stand-in, run by the same quickshell from a copy of its file (so the
# shell's own process pattern doesn't match it)
first=${old%% *}
qs=$(tr '\0' '\n' < "/proc/$first/cmdline" 2>/dev/null | head -n 1)
dir=${XDG_RUNTIME_DIR:-/tmp}/criticality-hold
if [ -x "$qs" ] && [ -r "$here/hold.qml" ] && mkdir -p "$dir" && cp -f "$here/hold.qml" "$dir/shell.qml"; then
    "$qs" -p "$dir" > /dev/null 2>&1 &
    hold=$!
    i=0
    while ! hyprctl layers 2>/dev/null | grep -q 'namespace: criticality-hold' && [ $i -lt 25 ]; do
        sleep 0.1
        i=$((i + 1))
    done
    sleep 0.3
fi

stop
"$@" > /dev/null 2>&1

# the new shell's frame on screen
i=0
up=
while [ $i -lt 85 ]; do
    new=$(pgrep -u "$uid" -f "$pattern" | head -n 1)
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
