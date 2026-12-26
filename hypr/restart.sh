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
# The shell's app windows come back too, and until each has, a stand-in with
# its picture holds its place, so that no window beside it moves
# (hypr/standins/, a small process of its own, started here). The setting
# windows.standIns turns that off; so does CRITICALITY_STAND_INS=0 here, for
# once. They take about half a second, the first of a session longer; one
# that has not got them after six seconds (CRITICALITY_STAND_INS_WAIT, a part
# of a second counted as a whole one) goes on without.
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
# One restart at a time: another under way is let finish first (its shell
# may be an older build's, so this one still has to be). Two at once would
# each start a shell.
turn=${XDG_RUNTIME_DIR:-/run/user/$uid}/criticality-restart
mine() { [ "$(readlink "$turn" 2>/dev/null)" != $$ ] || rm -f "$turn"; }
i=0
while ! ln -s $$ "$turn" 2>/dev/null && [ $i -lt 100 ]; do
    other=$(readlink "$turn" 2>/dev/null)
    if [ -n "$other" ] && kill -0 "$other" 2>/dev/null; then
        sleep 0.2
    else
        rm -f "$turn"
    fi
    i=$((i + 1))
done
trap mine EXIT
trap 'exit 1' INT TERM HUP

lua() { [ "$(hyprctl eval "$1" 2>/dev/null)" = ok ]; }

# The stand-ins of a restart just before this one may be up yet, with some of
# its windows still to come: they are let finish, as no others can be put up
# beside them. After 6 s the places nothing came for are given up.
i=0
while [ -n "$HYPRLAND_INSTANCE_SIGNATURE" ] && [ $i -lt 48 ] &&
    lua 'assert(_G.criticalityStandIns and _G.criticalityStandIns.alive())'; do
    [ $i -ne 24 ] || lua '_G.criticalityStandIns.finish(0)'
    sleep 0.25
    i=$((i + 1))
done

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
    ready
    stop
    if [ -z "$standins" ]; then
        mine
        exec "$@"
    fi
    "$@" > /dev/null 2>&1
    came=$?
    back
    exit $came
}

# the new shell's frame on screen, or not within 10 s: `up` says. The
# stand-ins no window has come for by a while after are closed
back() {
    late=$(($(date +%s) + 10))
    up=
    while [ "$(date +%s)" -lt $late ]; do
        new=$(pids | head -n 1)
        if [ -n "$new" ] && hyprctl layers 2>/dev/null | grep -q "namespace: criticality-shell, pid: $new\$"; then
            up=1
            break
        fi
        sleep 0.1
    done
    [ -z "$standins" ] || lua "if _G.criticalityStandIns then _G.criticalityStandIns.finish(${up:+300}0) end"
}

# The stand-ins, started and seen up before the old shell goes. `standins`
# is their process, empty without: turned off, no window open, a Hyprland
# without the Lua config, or no such command (`crit-shell standins`).
standins=
wait=$(echo "${CRITICALITY_STAND_INS_WAIT:-6}" | awk '{ w = $1 + 0; print (w > 0 ? int(w + 0.999) : 6) }')
wanted() {
    case ${CRITICALITY_STAND_INS:-} in
        0 | off | false) return 1 ;;
        1 | on | true) return 0 ;;
    esac
    # the settings in force, or your file where the old shell wrote none
    for f in "${XDG_RUNTIME_DIR:-/run/user/$uid}/criticality/shell.in-force.json" "${XDG_CONFIG_HOME:-$HOME/.config}/criticality/shell.json"; do
        [ -r "$f" ] || continue
        ! tr -d ' \t\r\n' < "$f" | grep -q '"standIns":false'
        return
    done
}
stand() {
    wanted && lua 'return' || return
    hyprctl clients 2>/dev/null | awk -v old="$old" '
        BEGIN { split(old, p, " "); for (i in p) of[p[i]] = 1 }
        $1 == "pid:" && ($2 in of) { found = 1 }
        END { exit !found }' || return
    locked=
    [ "$(hyprctl locked 2>/dev/null)" != true ] || locked=1
    # (they watch over this script, and go with it whatever becomes of it)
    CRITICALITY_STANDINS=$old CRITICALITY_STANDINS_FOR=$$ CRITICALITY_STANDINS_LOCKED=$locked CRITICALITY_STAND_INS_WAIT=$wait QS_DISABLE_CRASH_HANDLER=1 \
        crit-shell standins > /dev/null 2>&1 &
    standins=$!
}
ready() {
    [ -n "$standins" ] || return
    # (in ms: by whole seconds up to one of them would be missing)
    late=$(($(date +%s%3N) + wait * 1000))
    while [ "$(date +%s%3N)" -lt $late ]; do
        ! lua 'assert(_G.criticalityStandIns and _G.criticalityStandIns.ready())' || return
        kill -0 "$standins" 2>/dev/null || break
        sleep 0.04
    done
    # none, or not in time: without them
    kill "$standins" 2>/dev/null
    standins=
}

[ -n "$shells" ] && [ -n "$HYPRLAND_INSTANCE_SIGNATURE" ] && command -v hyprctl >/dev/null 2>&1 || plain "$@"
stand
case $(hyprctl getoption animations:enabled 2>/dev/null | head -n 1) in
    *true | *1) ;;
    *) plain "$@" ;;
esac

# What an animation is set to now, as the Lua that puts it back: its own
# setting, or the nearest one above it in the animation tree ($2...).
# (Hyprland can set one but not unset it: one that went by those above it
# has their values for its own from then on, until a config reload.)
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
trap 'release; mine' EXIT

ready
stop
"$@" > /dev/null 2>&1
back
# (and faded in)
[ -z "$up" ] || sleep 0.8
release
trap mine EXIT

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
