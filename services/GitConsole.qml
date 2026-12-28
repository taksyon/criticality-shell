// services/GitConsole.qml
pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import Criticality

// Configuration control, the git console (modules/gitconsole): status,
// staging, commits, branches and history of one repository. Safe by
// construction: every git call is an argument list run through one Process
// (services/GitRunner; never a shell, never a string put together), paths
// always come after `--`, and the only calls it knows are the ones written
// below. Nothing here pushes, fetches, pulls, resets hard, cleans or
// rebases. Git runs only while the window is open: on opening, after its
// own actions and on REFRESH, never on a timer. Before any of that, and
// before each action, services/GitTrust is asked: a repository that names
// programs of its own (filters, hooks, submodules, ...) is HELD, nothing
// more is run in it, and the pane shows what they are until TRUST is held.
//   crit-shell ipc call gitconsole toggle | open [path] | close
Singleton {
    id: root

    property bool open: false
    // the repository's top folder ("" none chosen yet)
    property string repo: ""
    // the last few repositories opened, newest first
    property var recent: []
    readonly property int recentMax: 6

    // ---- what was read ----------------------------------------------------
    property string branch: ""
    property string upstream: ""
    property int ahead: 0
    property int behind: 0
    // [{ path, orig, code, area }]: area "staged", "unstaged", "untracked"
    // (a conflicted file is unstaged, code "U")
    property var files: []
    readonly property var staged: files.filter(f => f.area === "staged")
    readonly property var unstaged: files.filter(f => f.area === "unstaged")
    readonly property var untracked: files.filter(f => f.area === "untracked")
    // [{ name, current, hash, upstream, subject }]
    property var branches: []
    // [{ hash, short, author, when, subject }], newest first
    property var history: []
    readonly property int historyMax: 300

    // the file chosen, and its diff
    property string chosenPath: ""
    property string chosenArea: ""
    property string diff: ""
    // the commit chosen in the history, its files and its diff
    property string chosenCommit: ""
    property var commitFiles: []
    property string commitDiff: ""
    // a diff longer than this many lines is cut (said at its foot)
    readonly property int diffMax: 4000

    // what the last call said went wrong, and what the last one did
    property string error: ""
    property string notice: ""
    readonly property bool busy: runner.busy || asking > 0
    // GitTrust asks still out
    property int asking: 0
    // the repository is held: it names programs of its own (heldItems, the
    // lines GitTrust listed) and has not been trusted with these
    property bool held: false
    property var heldItems: []
    property string heldPrint: ""
    // how many status reads have come back (the rig waits on it)
    property int reads: 0
    // the window's pane while it is up (modules/gitconsole/GitConsolePane)
    property var pane: null

    onOpenChanged: {
        if (open) {
            if (repo)
                refresh();
            else if (recent.length > 0)
                go(recent[0]);
        } else {
            // (what was read is let go: the next opening reads afresh)
            gen++;
            jobs = [];
            forget();
        }
    }

    function show(path: string): void {
        Windows.summon("gitconsole", false);
        if (path)
            go(path);
    }

    // Back after a restart of the shell (ShellApp.resumes), before the
    // window is open: its opening reads the repository, once GitTrust has
    // let it, and with it the file or the commit that was picked. One gone
    // since is left out.
    function resume(c: var): void {
        const top = String(c.repo ?? "");
        if (!top.startsWith("/") || !FileFacts.exists(top))
            return;
        repo = top;
        chosenPath = String(c.file ?? "");
        chosenArea = ["staged", "unstaged", "untracked"].includes(c.area) ? c.area : "";
        if (chosenArea === "")
            chosenPath = "";
        if (/^[0-9a-f]{7,64}$/.test(c.commit ?? ""))
            chosenCommit = c.commit;
    }

    // ---- the runner -------------------------------------------------------
    // (services/GitRunner: one call at a time, an argument list each; what
    // comes back for an older `gen` is dropped)
    GitRunner {
        id: runner

        dir: root.repo
    }
    property alias jobs: runner.jobs
    property alias gen: runner.gen

    function git(args: var, done: var): void {
        // (nothing at all runs in a held repository)
        if (root.open && !root.held)
            runner.git(args, done);
    }
    function said(err: string): string {
        return runner.said(err);
    }

    // ---- choosing the repository -----------------------------------------
    function go(path: string): void {
        let p = path.trim();
        if (p === "")
            return;
        if (p === "~" || p.startsWith("~/"))
            p = Quickshell.env("HOME") + p.slice(1);
        if (!p.startsWith("/")) {
            error = "A FOLDER IS A FULL PATH: " + p;
            return;
        }
        if (!root.open)
            return;
        gen++;
        jobs = [];
        forget();
        held = false;
        heldItems = [];
        heldPrint = "";
        repo = p;
        error = "";
        notice = "";
        const g = gen;
        asking++;
        GitTrust.ask(p, r => {
            asking--;
            if (g !== root.gen || !root.open)
                return;
            if (r.error) {
                root.error = r.error;
                root.repo = "";
                return;
            }
            const top = r.top;
            root.repo = top;
            root.recent = [top].concat(root.recent.filter(r => r !== top)).slice(0, root.recentMax);
            store.save({
                recent: root.recent
            });
            root.admit(r, () => root.readAll());
        });
    }
    // what GitTrust said: trusted, `then` runs; held, nothing does
    function admit(r: var, then: var): void {
        if (r.error) {
            error = r.error;
            return;
        }
        if (r.trusted) {
            held = false;
            heldItems = [];
            heldPrint = "";
            then();
            return;
        }
        // (what was read before is let go: it is not shown again until
        // the repository is trusted)
        jobs = [];
        forget();
        held = true;
        heldItems = r.items;
        heldPrint = r.print;
    }
    // ask GitTrust again for this repository, then do `then` if it may run
    function vetted(then: var): void {
        if (!repo || !open)
            return;
        const g = gen, at = repo;
        asking++;
        GitTrust.ask(at, r => {
            asking--;
            if (g !== root.gen || root.repo !== at || !root.open)
                return;
            root.admit(r, then);
        });
    }
    // the hold-to-confirm TRUST on the placard: exactly what was listed
    function trustHeld(): void {
        if (!held || !repo || !GitTrust.trust(repo, heldPrint))
            return;
        held = false;
        heldItems = [];
        heldPrint = "";
        notice = "TRUSTED " + repo;
        refresh();
    }
    // the placard's way back: the repository is let go of
    function untrust(): void {
        gen++;
        jobs = [];
        forget();
        held = false;
        heldItems = [];
        heldPrint = "";
        repo = "";
    }
    function forget(): void {
        files = [];
        branches = [];
        history = [];
        branch = "";
        upstream = "";
        ahead = 0;
        behind = 0;
        chosenPath = "";
        chosenArea = "";
        diff = "";
        chosenCommit = "";
        commitFiles = [];
        commitDiff = "";
    }

    // what was done is said for a few seconds, then the header goes back to
    // the branch and the counts (an error stays until the next action or
    // REFRESH: it may need reading)
    onNoticeChanged: {
        if (notice !== "")
            noticeFade.restart();
    }
    Timer {
        id: noticeFade

        interval: 6000
        onTriggered: root.notice = ""
    }

    // REFRESH or F5: read again, and let go of what the last action said
    function reread(): void {
        error = "";
        notice = "";
        refresh();
    }

    // ---- reading ------------------------------------------------------------
    function refresh(): void {
        vetted(() => root.readAll());
    }
    function readAll(): void {
        if (!repo || held)
            return;
        readStatus();
        readBranches();
        readHistory();
        if (chosenPath)
            readDiff();
        if (chosenCommit)
            readCommit();
    }
    function readStatus(): void {
        git(runner.statusCall, (code, out, err) => {
            if (code !== 0) {
                root.error = root.said(err) || "STATUS COULD NOT BE READ";
                root.reads++;
                return;
            }
            const now = runner.status(out);
            const fs = now.files;
            root.files = fs;
            root.branch = now.branch;
            root.upstream = now.upstream;
            root.ahead = now.ahead;
            root.behind = now.behind;
            // the file chosen is gone from where it was: choose nothing
            if (root.chosenPath && !fs.some(f => f.path === root.chosenPath && f.area === root.chosenArea)) {
                root.chosenPath = "";
                root.chosenArea = "";
                root.diff = "";
            }
            root.reads++;
        });
    }
    function readBranches(): void {
        git(["for-each-ref", "--format=%(HEAD)%00%(refname:short)%00%(objectname:short)%00%(upstream:short)%00%(contents:subject)", "refs/heads"], (code, out, err) => {
            if (code !== 0)
                return;
            root.branches = out.split("\n").filter(l => l !== "").map(l => {
                const f = l.split("\0");
                return {
                    current: f[0] === "*",
                    name: f[1] ?? "",
                    hash: f[2] ?? "",
                    upstream: (f[3] ?? "").slice(0, 255),
                    subject: f[4] ?? ""
                };
            });
        });
    }
    function readHistory(): void {
        git(["log", "-n", String(historyMax), "-z", "--format=%H%x1f%h%x1f%an%x1f%ar%x1f%s"], (code, out, err) => {
            // (a branch with no commits yet says so with an error)
            root.history = code !== 0 ? [] : out.split("\0").filter(l => l.trim() !== "").map(l => {
                const f = l.replace(/^\n/, "").split("\x1f");
                return {
                    hash: f[0],
                    short: f[1],
                    author: f[2],
                    when: f[3],
                    subject: f[4] ?? ""
                };
            });
            if (root.chosenCommit && !root.history.some(c => c.hash === root.chosenCommit)) {
                root.chosenCommit = "";
                root.commitFiles = [];
                root.commitDiff = "";
            }
        });
    }
    function cut(text: string): string {
        const lines = text.split("\n");
        if (lines.length <= diffMax)
            return text;
        return lines.slice(0, diffMax).join("\n") + "\n\n… " + (lines.length - diffMax) + " MORE LINES NOT SHOWN";
    }
    // the diff options for every diff it reads: no external diff program and
    // no text conversion (a repository's config could name one to run)
    readonly property var diffFlags: ["--no-color", "--no-ext-diff", "--no-textconv", "--ignore-submodules=all"]

    function choose(path: string, area: string): void {
        chosenPath = path;
        chosenArea = area;
        diff = "";
        readDiff();
    }
    function readDiff(): void {
        const path = chosenPath, area = chosenArea;
        const args = area === "staged" ? ["diff", "--cached"].concat(diffFlags, ["--", path]) : area === "untracked" ? ["diff", "--no-index"].concat(diffFlags, ["--", "/dev/null", path]) : ["diff"].concat(diffFlags, ["--", path]);
        git(args, (code, out, err) => {
            if (root.chosenPath !== path || root.chosenArea !== area)
                return;
            // (--no-index says 1 when there is a difference)
            root.diff = code > 1 ? "" : root.cut(out);
            if (code > 1)
                root.error = root.said(err);
        });
    }
    function chooseCommit(hash: string): void {
        if (!/^[0-9a-f]{7,64}$/.test(hash))
            return;
        chosenCommit = hash;
        commitFiles = [];
        commitDiff = "";
        readCommit();
    }
    function readCommit(): void {
        const hash = chosenCommit;
        git(["show", "--format=", "--name-status", "--no-renames", "-z", hash, "--"], (code, out, err) => {
            if (root.chosenCommit !== hash || code !== 0)
                return;
            const t = out.split("\0").map(s => s.replace(/^\n/, ""));
            const fs = [];
            for (let i = 0; i + 1 < t.length; i += 2) {
                if (t[i] !== "")
                    fs.push({
                        code: t[i],
                        path: t[i + 1]
                    });
            }
            root.commitFiles = fs;
        });
        git(["show"].concat(diffFlags, ["--format=commit %H%nAuthor: %an <%ae>%nDate:   %ad%n%n%w(0,4,4)%B", hash, "--"]), (code, out, err) => {
            if (root.chosenCommit === hash)
                root.commitDiff = code !== 0 ? "" : root.cut(out);
        });
    }

    // ---- actions ------------------------------------------------------------
    // each says what it did, or what git said was wrong, then reads again
    // (GitTrust is asked first: a filter or hook put in since the last
    // read holds the repository, and the action does not run)
    function act(args: var, did: string): void {
        error = "";
        notice = "";
        vetted(() => {
            root.git(args, (code, out, err) => {
                if (code !== 0)
                    root.error = root.said(err) || root.said(out) || "GIT SAID NO";
                else
                    root.notice = did;
            });
            root.readAll();
        });
    }
    function stage(path: string): void {
        act(["add", "--", path], "STAGED " + path);
    }
    function unstage(path: string, orig: string): void {
        // (a renamed file's old name too, or the rename is half undone)
        act(["reset", "-q", "--", path].concat(orig ? [orig] : []), "UNSTAGED " + path);
    }
    function stageAll(): void {
        act(["add", "--all", "--", "."], "STAGED EVERYTHING");
    }
    // the hold-to-confirm DISCARD: the file in the working tree goes back to
    // what is staged (or committed). A file git does not track is never
    // deleted from here.
    function discard(path: string): void {
        if (!unstaged.some(f => f.path === path))
            return;
        act(["restore", "--worktree", "--", path], "DISCARDED THE CHANGES TO " + path);
    }
    function commit(message: string): bool {
        if (message.trim() === "") {
            error = "A COMMIT NEEDS A MESSAGE";
            return false;
        }
        if (staged.length === 0) {
            error = "NOTHING IS STAGED";
            return false;
        }
        act(["commit", "-q", "--cleanup=strip", "-m", message], "COMMITTED");
        return true;
    }
    // a branch name git would take, and not one that reads as an option
    function goodName(name: string): bool {
        return /^[A-Za-z0-9._\/-]+$/.test(name) && !name.startsWith("-") && !name.startsWith("/") && !name.includes("..") && !name.endsWith(".lock") && !name.endsWith("/") && !name.endsWith(".");
    }
    function switchTo(name: string): void {
        if (!branches.some(b => b.name === name))
            return;
        act(["switch", "--", name], "ON " + name);
    }
    function createBranch(name: string): bool {
        if (!goodName(name)) {
            error = "NOT A BRANCH NAME: " + name;
            return false;
        }
        act(["switch", "-c", name], "MADE AND ON " + name);
        return true;
    }
    // the hold-to-confirm DELETE: `branch -d`, which git refuses for a branch
    // not merged, and never the one you are on
    function deleteBranch(name: string): void {
        const b = branches.find(x => x.name === name);
        if (!b || b.current)
            return;
        act(["branch", "-d", "--", name], "DELETED " + name);
    }

    StateFile {
        id: store

        name: "gitconsole.json"
        tag: "gitconsole"
        follow: false
        onTaken: value => {
            if (value && Array.isArray(value.recent))
                root.recent = value.recent.filter(r => typeof r === "string" && r.startsWith("/")).slice(0, root.recentMax);
            if (root.open && !root.repo && root.recent.length > 0)
                root.go(root.recent[0]);
        }
    }

    IpcHandler {
        target: "gitconsole"

        // configuration control, the git console: status, staging, commits,
        // branches and history of one repository
        function toggle(): void {
            if (root.open)
                Windows.summon("gitconsole", true);
            else
                root.show("");
        }
        function close(): void {
            root.open = false;
        }
        // open it on a repository (a folder in it; "" the one it had)
        function open(path: string): void {
            root.show(path);
        }
    }
}
