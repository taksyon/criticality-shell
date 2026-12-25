#!/bin/sh
# services/shiftlog-sync.sh
# The git half of the shift log's SYNC (services/ShiftLog.qml): the work
# orders carried between machines in a file of a git checkout (the
# shiftlog.sync setting). The merging is the shell's; this reads and
# writes the file and talks to git. Nothing else in the checkout is
# touched: with other changes there it is neither pulled nor rebased, and
# only the file is ever committed.
#
#   read FILE    pull, fast-forward only and only when the checkout has no
#                change but FILE's, then print "P <how>" (pulled, current,
#                held, diverged, dirty, offline, no-upstream, detached);
#                when the upstream holds a version of FILE other than the
#                one checked out, "--- upstream" and its text; last
#                "--- file" and FILE's text, or "--- none"
#   write FILE   FILE's new text on stdin: written, committed alone and
#                pushed (a refused push is fetched, rebased and tried once
#                more); prints "S nothing", "S pushed", or "S again" when
#                the rebase found the upstream's FILE changed meanwhile:
#                ours was kept and pushed, and theirs follows, after
#                "--- file", for the shell to merge in and write again
# Either prints "E <why not>" instead when it cannot.

# (no prompt for a password or a passphrase: there is no one to answer)
GIT_TERMINAL_PROMPT=0
GIT_EDITOR=true
export GIT_TERMINAL_PROMPT GIT_EDITOR

die() {
    echo "E $*"
    exit 0
}

f=$2
[ -n "$f" ] || die "no file given"
case $f in
/*) ;;
*) die "not a full path: $f" ;;
esac
dir=$(dirname -- "$f")
[ -d "$dir" ] || die "no such directory: $dir"
top=$(git -C "$dir" rev-parse --show-toplevel 2>/dev/null)
[ -n "$top" ] || die "$dir is not in a git checkout"
rel=$(git -C "$dir" rev-parse --show-prefix 2>/dev/null)$(basename -- "$f")
err=$(mktemp) || die "can't make a temporary file"
up=$(mktemp) || die "can't make a temporary file"
mine=$(mktemp) || die "can't make a temporary file"
trap 'rm -f -- "$err" "$up" "$mine"' EXIT

g() {
    git -C "$top" -c core.quotepath=off -c color.ui=never -c advice.detachedHead=false "$@"
}
# git's last line of complaint, for the "E" line
said() {
    grep -v '^hint:' "$err" | tail -n 1
}
# a checked-out file git-crypt has not decrypted: a locked checkout
locked() {
    [ -f "$1" ] && [ "$(head -c 9 -- "$1" | tr '\000' '@')" = "@GITCRYPT" ]
}
# what is changed in the checkout apart from the file (untracked files
# are not counted: neither a fast-forward nor a rebase touches them)
others() {
    g status --porcelain --untracked-files=no -- ":(top,exclude,literal)$rel"
}

locked "$f" && die "$f is locked (git-crypt): unlock the checkout first"

branch=$(g symbolic-ref --quiet --short HEAD 2>/dev/null)
remote=
merge=
if [ -n "$branch" ]; then
    remote=$(g config "branch.$branch.remote")
    merge=$(g config "branch.$branch.merge")
fi
# ssh asks nothing either (unless the checkout says how to reach it)
if [ -z "$GIT_SSH_COMMAND" ] && [ -z "$(g config core.sshCommand)" ]; then
    GIT_SSH_COMMAND="ssh -o BatchMode=yes"
    export GIT_SSH_COMMAND
fi

read_file() {
    if [ -z "$branch" ]; then
        how=detached
    elif [ -z "$remote" ] || [ -z "$merge" ]; then
        how=no-upstream
    elif [ -n "$(others)" ]; then
        how=dirty
    elif ! g fetch --quiet "$remote" 2>"$err"; then
        how="offline $(said)"
    else
        u=$(g rev-parse -q --verify '@{u}')
        if [ -z "$u" ]; then
            how=no-upstream
        elif [ "$(g rev-parse HEAD)" = "$u" ]; then
            how=current
        elif ! g merge-base --is-ancestor HEAD "$u"; then
            how=diverged
        elif g merge --ff-only --quiet "$u" >/dev/null 2>"$err"; then
            how=pulled
        else
            # (the file changed here and there: the shell merges the two)
            how=held
        fi
        if [ -n "$u" ] && [ "$(g rev-parse HEAD)" != "$u" ] &&
            g cat-file -e "$u:$rel" 2>/dev/null; then
            g cat-file --filters "$u:$rel" >"$up" 2>/dev/null || : >"$up"
            locked "$up" && die "the upstream's $rel is locked (git-crypt): unlock the checkout first"
        fi
    fi
    locked "$f" && die "$f is locked (git-crypt): unlock the checkout first"
    echo "P $how"
    if [ -s "$up" ]; then
        echo "--- upstream"
        cat -- "$up"
        echo
    fi
    if [ -f "$f" ]; then
        echo "--- file"
        cat -- "$f"
    else
        echo "--- none"
    fi
}

# every commit not yet pushed changes the file alone: the rebase moves
# nothing of the user's
only_ours() {
    ! g log --format= --name-only '@{u}..HEAD' | grep -v '^$' | grep -qvxF -- "$rel"
}

rebasing() {
    [ -d "$(g rev-parse --path-format=absolute --git-path rebase-merge)" ] ||
        [ -d "$(g rev-parse --path-format=absolute --git-path rebase-apply)" ]
}

# fetch, and put the commits not pushed (the sync's own) on the
# upstream's; when the upstream changed the file too, ours is kept and
# "again" is set
rebase() {
    g fetch --quiet "$remote" 2>"$err" || die "the push was refused, and fetching failed: $(said)"
    [ -z "$(others)" ] || die "the push was refused, and the checkout has other changes, so it was not rebased: committed here only"
    only_ours || die "the push was refused, and there are other commits not pushed here, so it was not rebased: committed here only"
    # (theirs, kept for the shell: the rebase keeps ours on a clash)
    if g cat-file -e "@{u}:$rel" 2>/dev/null; then
        g cat-file --filters "@{u}:$rel" >"$up" 2>/dev/null || : >"$up"
    fi
    g rebase --quiet '@{u}' >/dev/null 2>"$err"
    n=0
    while rebasing; do
        n=$((n + 1))
        clash=$(g diff --name-only --diff-filter=U)
        if [ -n "$clash" ] && [ "$clash" != "$rel" ] || [ $n -gt 20 ]; then
            g rebase --abort >/dev/null 2>&1
            die "the push was refused, and the rebase clashed: committed here only"
        fi
        if [ -n "$clash" ]; then
            # (the one being replayed is the sync's: --theirs, in a rebase)
            g checkout --theirs -- ":(top,literal)$rel" 2>"$err" &&
                g add -- ":(top,literal)$rel" 2>"$err" || {
                g rebase --abort >/dev/null 2>&1
                die "the push was refused, and the rebase clashed: $(said)"
            }
            again=1
        fi
        if ! g rebase --continue >/dev/null 2>"$err"; then
            # (a commit that came out empty is dropped)
            if g diff --cached --quiet && [ -z "$(g diff --name-only --diff-filter=U)" ]; then
                g rebase --skip >/dev/null 2>"$err"
            fi
        fi
    done
    # (never a push from half a rebase)
    [ "$(g symbolic-ref --quiet --short HEAD 2>/dev/null)" = "$branch" ] ||
        die "the push was refused, and the rebase did not finish"
    # The file is the shell's merge, never git's: a JSON file merged line
    # by line need not be JSON. Ours goes back on our own last commit,
    # and theirs to the shell.
    if ! cmp -s -- "$mine" "$f" && [ "$(g rev-parse HEAD)" != "$(g rev-parse '@{u}')" ]; then
        cat -- "$mine" >"$f" &&
            g commit --quiet --amend --no-edit -- ":(top,literal)$rel" >/dev/null 2>"$err" ||
            die "the push was refused, and the rebased commit could not be put right: $(said)"
    fi
    if [ -s "$up" ] && ! cmp -s -- "$up" "$mine"; then
        again=1
    fi
}

write_file() {
    new=$(mktemp -- "$dir/.shiftlog-sync.XXXXXX") || die "can't write in $dir"
    cat >"$new"
    if [ ! -s "$new" ]; then
        rm -f -- "$new"
        die "nothing to write"
    fi
    if cmp -s -- "$new" "$f"; then
        rm -f -- "$new"
    else
        [ -f "$f" ] && chmod --reference="$f" -- "$new"
        mv -f -- "$new" "$f" || {
            rm -f -- "$new"
            die "can't write $f"
        }
    fi
    g add -- ":(top,literal)$rel" 2>"$err" || die "git add: $(said)"
    committed=
    if ! g diff --cached --quiet -- ":(top,literal)$rel"; then
        # (the file alone: whatever else is staged stays staged)
        g commit --quiet -m "shift log: sync from $(uname -n)" -- ":(top,literal)$rel" >/dev/null 2>"$err" ||
            die "git commit: $(said)"
        committed=1
    fi
    if [ -z "$branch" ] || [ -z "$remote" ] || [ -z "$merge" ] || [ -z "$(g rev-parse -q --verify '@{u}')" ]; then
        [ -n "$committed" ] && die "committed here, but the branch has no upstream to push to"
        echo "S nothing"
        return
    fi
    if [ "$(g rev-list --count '@{u}..HEAD')" = 0 ]; then
        echo "S nothing"
        return
    fi
    again=
    if ! g push --quiet "$remote" "HEAD:$merge" >/dev/null 2>"$err"; then
        cp -- "$f" "$mine"
        rebase
        g push --quiet "$remote" "HEAD:$merge" >/dev/null 2>"$err" || die "the push was refused twice: $(said)"
    fi
    if [ -n "$again" ] && [ -s "$up" ] && ! locked "$up"; then
        echo "S again"
        echo "--- file"
        cat -- "$up"
    else
        echo "S pushed"
    fi
}

case $1 in
read) read_file ;;
write) write_file ;;
*) die "read or write?" ;;
esac
