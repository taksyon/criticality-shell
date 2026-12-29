#!/bin/sh
# services/shiftlog-folder.sh
# The files half of the shift log's sync through a shared folder
# (services/ShiftFolder.qml, the shiftlog.syncFolder setting): one that
# something else keeps the same on every machine (Syncthing, a network
# mount). Each machine writes a file of its own there, shiftlog-<host>.json,
# and only reads the others', so no file ever has two writers and the
# folder's syncing has nothing to clash over. The merging is the shell's.
#
#   read DIR          prints "P <this machine's file name>", then for each
#                     shiftlog-*.json "--- file <mtime, s> <name>" and its
#                     text, and last "--- end"
#   write DIR NAME    NAME's new text on stdin, put in place whole (a
#                     hidden temporary file, renamed); prints "S written"
# Either prints "E <why not>" instead when it cannot. The folder is never
# made here: one that is missing is a setting gone wrong, or a sync that
# is not set up yet.
#
# The shell runs this under timeout(1), as it does shiftlog-sync.sh.

die() {
    echo "E $*"
    exit 0
}

dir=$2
[ -n "$dir" ] || die "no folder given"
[ -d "$dir" ] || die "no such folder: $dir"
[ -r "$dir" ] && [ -x "$dir" ] || die "can't read the folder: $dir"

read_folder() {
    echo "P shiftlog-$(uname -n | tr -c 'A-Za-z0-9._\n-' '_').json"
    for f in "$dir"/shiftlog-*.json; do
        [ -f "$f" ] || continue
        [ -r "$f" ] || die "can't read $f"
        echo "--- file $(stat -L -c %Y -- "$f") ${f##*/}"
        cat -- "$f"
        echo
    done
    echo "--- end"
}

write_file() {
    case $1 in
    shiftlog-*.json) ;;
    *) die "not a file of the shift log's: $1" ;;
    esac
    case $1 in */*) die "not a file name: $1" ;; esac
    new=
    trap 'rm -f -- ${new:+"$new"}' EXIT
    trap 'exit 1' HUP INT TERM
    new=$(mktemp -- "$dir/.shiftlog-sync.XXXXXX") || die "can't write in $dir"
    cat >"$new" || die "can't write in $dir"
    # (a shell that died half way through closes the pipe as one that is
    # done does; a line that is only "}" is the text's last and no other)
    [ "$(tail -n 1 -- "$new")" = "}" ] || die "the text was cut short: not written"
    mv -f -- "$new" "$dir/$1" || die "can't write $dir/$1"
    new=
    echo "S written"
}

case $1 in
read) read_folder ;;
write) write_file "$3" ;;
*) die "read or write?" ;;
esac
