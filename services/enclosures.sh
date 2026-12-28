#!/bin/sh
# services/enclosures.sh
# The files put on a work order or a calendar entry (services/Enclosures.qml):
# copies, each in a folder of its own under DIR so that it keeps its name.
#
#   keep DIR ID/NAME FILE   a copy of FILE as DIR/ID/NAME; exit status 1
#                           and why on stderr when it can't be made
#   drop DIR ID/NAME        that copy to the desktop's trash, and its
#                           folder gone; left where it is with no trash
# (LC_ALL=C: what cp says, in the shell's language)
export LC_ALL=C
at=$2/$3
case $1 in
keep)
    mkdir -p -- "${at%/*}" || exit 1
    # (not its mode: a copy that can be read and written, and not run)
    cp --no-preserve=mode -- "$4" "$at" && exit 0
    rm -f -- "$at"
    rmdir -- "${at%/*}" 2>/dev/null
    exit 1
    ;;
drop)
    gio trash -- "$at" && rmdir -- "${at%/*}"
    ;;
esac
