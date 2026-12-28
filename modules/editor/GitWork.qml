// modules/editor/GitWork.qml
import QtQuick
import Quickshell
import Criticality
import qs.services

// What the editor's git tab (GitPanel.qml) knows and does: the repository
// the folder is in, its branch, how far that is ahead and behind, its
// changed files; staging, a commit, and SYNC (fetch, a pull that is a fast
// forward or nothing, push). Every call is an argument list through the git
// console's runner (services/GitRunner), and services/GitTrust is asked
// before each read and each action, as the console does: a repository that
// names programs of its own is held and nothing runs in it. A commit runs
// hooks and a push talks to whatever address the repository has written
// down (one on this disk runs its hooks here), so those two want the folder
// trusted too, as the language servers do (services/EditorTrust). Nothing
// here discards, resets a file, forces or rebases.
//
// It reads when it comes to be seen, after its own actions, and when it is
// told something changed (touch()); never on a timer, and not while `live`
// is false.
Scope {
    id: root

    // the folder asked about, and whether anyone is looking
    property string folder: ""
    property bool live: false

    // ---- what was read ----------------------------------------------------
    // the repository's top folder ("" none)
    property string top: ""
    property string branch: ""
    property string upstream: ""
    property int ahead: 0
    property int behind: 0
    // [{ path, orig, code, area }], as GitRunner.status gives them
    property var files: []
    readonly property var staged: files.filter(f => f.area === "staged")
    readonly property var loose: files.filter(f => f.area !== "staged")
    // it was read at least once: the lists are this folder's
    property bool known: false
    // how many status reads have come back (the rig waits on it)
    property int reads: 0

    // the folder is in no repository, or why it can't be read
    property string absent: ""
    // GitTrust holds it: the programs it names
    property bool held: false
    property var heldItems: []
    // the user trusts the folder the repository is in (EditorTrust): only
    // then a commit or a sync
    readonly property bool trusted: top !== "" && (FolderTrust.folders, FolderTrust.covers(FolderTrust.realPath(top)))
    readonly property bool trustable: top !== "" && FolderTrust.trustable(FolderTrust.realPath(top))

    property string error: ""
    property string notice: ""
    // an action is under way, and which: "stage", "commit", "fetch",
    // "pull", "push"; the folder stays the one it is in until it is done
    property string doing: ""
    property int asking: 0
    readonly property bool busy: doing !== "" || asking > 0 || runner.busy
    // the part of SYNC that waits on a network, which STOP can end
    readonly property bool stoppable: doing === "fetch" || doing === "push"

    // something changed since the last read
    property bool stale: true
    // the folder what was read is of
    property string at: ""

    signal committed

    GitRunner {
        id: runner

        dir: root.top
    }

    onFolderChanged: look()
    onLiveChanged: look()
    onNoticeChanged: if (notice !== "")
        fade.restart()
    Component.onCompleted: look()

    Timer {
        id: fade

        interval: 6000
        onTriggered: root.notice = ""
    }
    Connections {
        target: GitTrust

        // (trusted on the git console's placard, here or in the core)
        function onTrustedChanged(): void {
            if (root.held)
                root.touch();
        }
    }

    // files changed, or may have: read again, now or once it is seen
    function touch(): void {
        stale = true;
        look();
    }
    // REFRESH: what the last action said is let go of too
    function reread(): void {
        error = "";
        notice = "";
        touch();
    }
    function look(): void {
        if (!live || doing !== "")
            return;
        if (folder !== at)
            letGo();
        else if (!stale)
            return;
        stale = false;
        if (folder !== "")
            vetted(() => readStatus(null));
    }
    // another folder: nothing of the last one's is shown for it
    function letGo(): void {
        runner.gen++;
        runner.jobs = [];
        at = folder;
        clear();
        top = "";
        known = false;
        absent = "";
        held = false;
        heldItems = [];
        error = "";
        notice = "";
    }
    function clear(): void {
        branch = "";
        upstream = "";
        ahead = 0;
        behind = 0;
        files = [];
    }

    // GitTrust first, then `then` if git may run there; `not` if it may not
    function vetted(then: var, not: var): void {
        const g = runner.gen;
        asking++;
        GitTrust.ask(at, r => {
            asking--;
            if (g !== runner.gen)
                return;
            if (!r.error && r.trusted) {
                top = r.top;
                absent = "";
                held = false;
                heldItems = [];
                then();
                return;
            }
            clear();
            known = false;
            top = r.error ? "" : r.top;
            absent = r.error ?? "";
            held = !r.error;
            heldItems = r.items ?? [];
            if (not)
                not();
        });
    }
    function readStatus(then: var): void {
        runner.git(runner.statusCall, (code, out, err) => {
            if (code !== 0)
                error = runner.said(err) || "STATUS COULD NOT BE READ";
            else {
                const now = runner.status(out);
                files = now.files;
                branch = now.branch;
                upstream = now.upstream;
                ahead = now.ahead;
                behind = now.behind;
                known = true;
            }
            reads++;
            if (then && code === 0)
                then();
            else if (then)
                over("", error);
        });
    }

    // ---- actions ------------------------------------------------------------
    // one at a time: `what` is its name, `run` what it does once GitTrust
    // has said yes (a hook or a filter put in since the last read holds the
    // repository, and the action does not happen)
    function act(what: string, run: var): void {
        if (doing !== "" || top === "" || held || folder !== at)
            return;
        error = "";
        notice = "";
        stopped = false;
        doing = what;
        vetted(run, () => over("", ""));
    }
    // it is done: what it did, or what was wrong; then the status again
    function over(did: string, wrong: string): void {
        doing = "";
        error = wrong;
        notice = did;
        touch();
    }
    function call(args: var, then: var): void {
        // (STOP came between two calls: the next is not made)
        if (stopped) {
            over("", "STOPPED");
            return;
        }
        runner.git(args, (code, out, err) => {
            if (stopped)
                over("", "STOPPED");
            else if (code !== 0)
                over("", runner.said(err) || runner.said(out) || "GIT SAID NO");
            else
                then(out);
        });
    }

    function stage(path: string): void {
        act("stage", () => call(["add", "--", path], () => over("", "")));
    }
    function unstage(path: string, orig: string): void {
        // (a renamed file's old name too, or the rename is half undone; the
        // index alone: the file stays as it is)
        act("stage", () => call(["reset", "-q", "--", path].concat(orig ? [orig] : []), () => over("", "")));
    }
    function stageAll(): void {
        act("stage", () => call(["add", "--all", "--", "."], () => over("STAGED EVERYTHING", "")));
    }
    function commit(message: string): void {
        if (!trusted || doing !== "")
            return;
        if (message.trim() === "")
            error = "A COMMIT NEEDS A MESSAGE";
        else if (staged.length === 0)
            error = "NOTHING IS STAGED";
        else
            act("commit", () => call(["commit", "-q", "--cleanup=strip", "-m", message], () => {
                    committed();
                    over("COMMITTED", "");
                }));
    }

    // ---- SYNC -----------------------------------------------------------------
    property bool stopped: false
    function stop(): void {
        if (!stoppable)
            return;
        stopped = true;
        runner.stop();
    }
    // Fetch the branch's upstream; behind it, take it in if that is a fast
    // forward, and if it is not say so and do nothing; ahead of it, push.
    // Each names the one branch and where it goes, so a refspec or a mirror
    // setting in the repository's config doesn't widen it.
    function sync(): void {
        if (!trusted)
            return;
        act("fetch", () => {
            // (the branch as it is now: it may have been switched in the vty)
            readStatus(() => {
                if (branch === "" || branch === "(detached)")
                    over("", "NOT ON A BRANCH");
                else
                    call(["for-each-ref", "--format=%(upstream:remotename)%00%(upstream:remoteref)%00%(upstream)", "--", "refs/heads/" + branch], out => reach(branch, out.replace(/\n$/, "").split("\0")));
            });
        });
    }
    function reach(name: string, to: var): void {
        const [remote, ref, tracking] = [to[0] ?? "", to[1] ?? "", to[2] ?? ""];
        if (remote === "" || tracking === "") {
            over("", "NO UPSTREAM YET: PUSH IT ONCE FROM THE VTY");
            return;
        }
        // (a plain branch of a remote's, and no "+", which would force)
        if (!/^refs\/heads\/[^\s:+^~?*\[\\]+$/.test(ref) || !tracking.startsWith("refs/remotes/")) {
            over("", "ITS UPSTREAM IS NOT A REMOTE'S BRANCH");
            return;
        }
        call(["fetch", "-q", "--no-recurse-submodules", "--", remote, ref], () => {
            call(["rev-list", "--left-right", "--count", "refs/heads/" + name + "..." + tracking, "--"], out => {
                const [mine, theirs] = out.trim().split(/\s+/).map(Number);
                if (mine > 0 && theirs > 0)
                    over("", "NOT A FAST FORWARD: " + mine + " HERE, " + theirs + " THERE. NOTHING PULLED OR PUSHED");
                else if (theirs > 0) {
                    doing = "pull";
                    call(["merge", "-q", "--ff-only", "--no-autostash", "--no-stat", tracking], () => over("PULLED " + theirs, ""));
                } else if (mine > 0) {
                    doing = "push";
                    call(["push", "-q", "--recurse-submodules=no", "--", remote, "refs/heads/" + name + ":" + ref], () => over("PUSHED " + mine, ""));
                } else
                    over("IN STEP WITH " + (upstream || remote), "");
            });
        });
    }
}
