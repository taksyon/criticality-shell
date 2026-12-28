// services/GitRunner.qml
import QtQuick
import Quickshell
import Quickshell.Io

// The one way the shell runs git in a repository it shows (the git
// console, services/GitConsole, and the editor's git tab,
// modules/editor/GitWork): an argument list each, never a shell, one at a
// time in the order they were asked, so a write and the reads after it
// come in order. It asks nobody's leave: whoever has one asks
// services/GitTrust first, and asks nothing here of a repository held.
Scope {
    id: root

    // the repository's folder
    property string dir: ""
    // goes up when the repository changes or its view shuts: what comes
    // back for an older one is dropped
    property int gen: 0
    property var jobs: []
    property var job: null
    readonly property bool busy: job !== null || jobs.length > 0

    // git, with these words: done(code, out, err)
    function git(args: var, done: var): void {
        jobs = jobs.concat([
            {
                dir: dir,
                args: args,
                done: done,
                gen: gen
            }
        ]);
        next();
    }
    // the call under way is told to end (SIGTERM: git takes its lock files
    // away as it goes)
    function stop(): void {
        proc.running = false;
    }
    function next(): void {
        if (job !== null || jobs.length === 0)
            return;
        const j = jobs[0];
        jobs = jobs.slice(1);
        job = j;
        proc.got = 0;
        proc.code = -1;
        // (settings that would have a repository's own config run a program
        // of its choosing on a read are turned off for every call)
        // (and git is kept out of submodules, which run under their own
        // config: GitTrust lists them, these keep a trusted outer
        // repository's reads from walking into one)
        // (and a remote whose address is a command to run, ext::, is never
        // one to fetch from or push to)
        proc.command = ["git", "-C", j.dir, "--no-optional-locks", "-c", "core.quotepath=off", "-c", "color.ui=never", "-c", "core.fsmonitor=false", "-c", "core.pager=cat", "-c", "submodule.recurse=false", "-c", "diff.ignoreSubmodules=all", "-c", "protocol.ext.allow=never"].concat(j.args);
        proc.running = true;
    }
    function finish(): void {
        const j = job;
        const out = proc.out;
        const err = proc.err;
        const code = proc.code;
        job = null;
        if (j && j.gen === gen && j.done)
            j.done(code, out, err);
        next();
    }

    Process {
        id: proc

        // the two streams and the exit, in whichever order they come
        property int got: 0
        property int code: -1
        property string out: ""
        property string err: ""

        environment: ({
                GIT_TERMINAL_PROMPT: "0",
                GIT_OPTIONAL_LOCKS: "0",
                GIT_PAGER: "cat",
                GIT_EDITOR: "false",
                LC_ALL: "C"
            })
        stdout: StdioCollector {
            onStreamFinished: {
                proc.out = text;
                if (++proc.got === 3)
                    root.finish();
            }
        }
        stderr: StdioCollector {
            onStreamFinished: {
                proc.err = text;
                if (++proc.got === 3)
                    root.finish();
            }
        }
        onExited: code => {
            proc.code = code;
            if (++proc.got === 3)
                root.finish();
        }
    }

    // what git said was wrong, in its one line that says it
    function said(err: string): string {
        const lines = err.trim().split("\n").filter(l => l.trim() !== "");
        const last = lines.find(l => /^(fatal|error):/.test(l)) ?? lines[lines.length - 1] ?? "";
        return last.replace(/^(fatal|error):\s*/, "");
    }

    // ---- the status -------------------------------------------------------
    readonly property var statusCall: ["status", "--porcelain=v2", "--branch", "-z", "--untracked-files=all", "--ignore-submodules=all"]

    // What that call printed: { branch, upstream, ahead, behind, files },
    // the files as [{ path, orig, code, area }]: area "staged", "unstaged",
    // "untracked" (a conflicted file is unstaged, code "U"). One changed
    // again after it was staged is there twice.
    function status(out: string): var {
        const t = out.split("\0");
        const fs = [];
        let ahead = 0, behind = 0, head = "", up = "";
        for (let i = 0; i < t.length; i++) {
            const s = t[i];
            if (s === "")
                continue;
            if (s.startsWith("# branch.head "))
                head = s.slice(14);
            else if (s.startsWith("# branch.upstream "))
                up = s.slice(18);
            else if (s.startsWith("# branch.ab ")) {
                const m = s.match(/\+(\d+) -(\d+)/);
                if (m) {
                    ahead = +m[1];
                    behind = +m[2];
                }
            } else if (s[0] === "1" || s[0] === "2" || s[0] === "u") {
                const parts = s.split(" ");
                const xy = parts[1];
                const skip = s[0] === "1" ? 8 : s[0] === "2" ? 9 : 10;
                const path = parts.slice(skip).join(" ");
                const orig = s[0] === "2" ? t[++i] : "";
                if (s[0] === "u") {
                    fs.push({
                        path: path,
                        orig: "",
                        code: "U",
                        area: "unstaged"
                    });
                    continue;
                }
                if (xy[0] !== ".")
                    fs.push({
                        path: path,
                        orig: orig,
                        code: xy[0],
                        area: "staged"
                    });
                if (xy[1] !== ".")
                    fs.push({
                        path: path,
                        orig: "",
                        code: xy[1],
                        area: "unstaged"
                    });
            } else if (s[0] === "?") {
                fs.push({
                    path: s.slice(2),
                    orig: "",
                    code: "?",
                    area: "untracked"
                });
            }
        }
        return {
            branch: head,
            upstream: up,
            ahead: ahead,
            behind: behind,
            files: fs
        };
    }
}
