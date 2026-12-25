#!/bin/sh
# services/assistant-attach.sh
# What the assistant plate attaches to a message (services/Assistant.qml).
#
#   read FILE TAB   what FILE is, by its name, and the file itself:
#                     "B <media type>" and its base64 on the next line (a
#                       picture, a PDF)
#                     "T" and its text
#                     "P" (TAB is "code": Claude Code reads it itself)
#                     "E <why not>"
#   clip DIR        the clipboard: "E <why not>" for a picture over what a
#                   message may carry, "I <file>" for a picture (saved under
#                   DIR), "F <path>" for each file copied in a file
#                   manager, nothing for anything else

case $1 in
read)
    f=$2
    [ -f "$f" ] || { echo "E is not a file"; exit 0; }
    size=$(stat -Lc %s "$f")
    case $(printf %s "$f" | sed 's/.*\.//' | tr A-Z a-z) in
        png) m=image/png ;;
        jpg | jpeg) m=image/jpeg ;;
        gif) m=image/gif ;;
        webp) m=image/webp ;;
        pdf) m=application/pdf ;;
        *) m= ;;
    esac
    if [ -n "$m" ]; then
        [ "$size" -le 4500000 ] || { echo "E is over 4.5 MB"; exit 0; }
        echo "B $m"
        base64 -w0 "$f"
    elif [ "$3" = code ]; then
        echo P
    elif [ "$size" -gt 300000 ]; then
        echo "E is over 300 kB of text"
    elif [ "$size" -eq 0 ] || grep -Iq . "$f"; then
        echo T
        cat "$f"
    else
        echo "E is not text, a picture or a PDF"
    fi
    ;;
clip)
    types=$(wl-paste -l 2>/dev/null) || exit 0
    for e in png jpeg webp gif; do
        if printf '%s\n' "$types" | grep -qx "image/$e"; then
            mkdir -p "$2"
            f=$2/clipboard-$(date +%H%M%S)-$$.$e
            # (whoever owns the clipboard says how long the picture is:
            # one over what a message may carry is not kept at all)
            wl-paste -t "image/$e" | head -c 4500001 > "$f"
            if [ "$(stat -c %s "$f" 2>/dev/null || echo 0)" -gt 4500000 ] || [ ! -s "$f" ]; then
                rm -f -- "$f"
                echo "E the picture on the clipboard is over 4.5 MB"
            else
                echo "I $f"
            fi
            exit 0
        fi
    done
    if printf '%s\n' "$types" | grep -qx text/uri-list; then
        wl-paste -t text/uri-list | tr -d '\r' | while IFS= read -r u; do
            case $u in
                file://*)
                    # %20 and the like, back to what they stand for
                    p=$(printf '%b' "$(printf %s "$u" | sed 's|^file://||; s/\\/\\\\/g; s/%\([0-9A-Fa-f][0-9A-Fa-f]\)/\\x\1/g')")
                    # (a line is a file here: a name with a line end in it
                    # (%0A) would say a second line of its own choosing, a
                    # picture of ours to be removed after use among them.
                    # No such name is attached by a paste.)
                    if printf %s "$p" | LC_ALL=C grep -q '[[:cntrl:]]' || [ "$(printf %s "$p" | wc -l)" -gt 0 ]; then
                        continue
                    fi
                    printf 'F %s\n' "$p"
                    ;;
            esac
        done
    fi
    ;;
esac
