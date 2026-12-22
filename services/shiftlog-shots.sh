#!/bin/sh
# services/shiftlog-shots.sh
# Pictures for the shift log's work orders (services/ShiftLog.qml). They
# are kept in DIR under names of their own, so an order's picture stays
# when the file it was taken from goes.
#
#   copy FILE DIR   a picture file, copied into DIR
#   clip DIR        the picture on the clipboard, or the first picture
#                   file copied in a file manager, into DIR
# Either prints "I <name>" (the new file's name in DIR) or "E <why not>".

name() {
    # shot-20261221-183000-<pid>.<ext>, and a letter more if it is taken
    n=shot-$(date +%Y%m%d-%H%M%S)-$$
    s=
    for x in '' b c d e f g h; do
        [ -e "$1/$n$x.$2" ] || { s=$x; break; }
    done
    printf '%s%s.%s' "$n" "$s" "$2"
}

ext() {
    case $(printf %s "$1" | sed 's/.*\.//' | tr A-Z a-z) in
        png) echo png ;;
        jpg | jpeg) echo jpg ;;
        webp) echo webp ;;
        gif) echo gif ;;
    esac
}

copy() {
    f=$1 dir=$2
    [ -f "$f" ] || { echo "E $f is not a file"; return; }
    e=$(ext "$f")
    [ -n "$e" ] || { echo "E not a picture (png, jpg, webp, gif): $f"; return; }
    [ "$(stat -Lc %s "$f")" -le 20000000 ] || { echo "E over 20 MB: $f"; return; }
    mkdir -p "$dir" || { echo "E can't make $dir"; return; }
    n=$(name "$dir" "$e")
    if cp -- "$f" "$dir/$n"; then echo "I $n"; else echo "E can't copy $f"; fi
}

case $1 in
copy)
    copy "$2" "$3"
    ;;
clip)
    dir=$2
    types=$(wl-paste -l 2>/dev/null) || { echo "E nothing on the clipboard"; exit 0; }
    for e in png jpeg webp gif; do
        if printf '%s\n' "$types" | grep -qx "image/$e"; then
            mkdir -p "$dir" || { echo "E can't make $dir"; exit 0; }
            x=$e
            [ "$e" = jpeg ] && x=jpg
            n=$(name "$dir" "$x")
            if wl-paste -t "image/$e" > "$dir/$n" && [ -s "$dir/$n" ]; then
                echo "I $n"
            else
                rm -f -- "$dir/$n"
                echo "E can't read the picture on the clipboard"
            fi
            exit 0
        fi
    done
    if printf '%s\n' "$types" | grep -qx text/uri-list; then
        # the first picture among files copied in a file manager
        wl-paste -t text/uri-list | tr -d '\r' | while IFS= read -r u; do
            case $u in
                file://*)
                    # %20 and the like, back to what they stand for
                    p=$(printf '%b' "$(printf %s "$u" | sed 's|^file://||; s/\\/\\\\/g; s/%\([0-9A-Fa-f][0-9A-Fa-f]\)/\\x\1/g')")
                    if [ -n "$(ext "$p")" ]; then
                        copy "$p" "$dir"
                        exit 3
                    fi
                    ;;
            esac
        done
        [ $? = 3 ] && exit 0
    fi
    echo "E no picture on the clipboard"
    ;;
*)
    echo "E usage: copy FILE DIR | clip DIR"
    ;;
esac
