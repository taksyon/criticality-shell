// services/GitTrust.qml
pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io

// The trust gate for git: what the git console (services/GitConsole) and
// the channel check (services/ChannelCheck) ask before any git command that
// could run a program a repository names. A folder that was unpacked,
// copied or synced can carry a .git/config of a stranger's, and git runs
// what it names: a filter on status, add and restore, an fsmonitor, hooks
// on commit and switch, and the same inside any submodule. Filters cannot
// just be turned off (git-crypt and git-lfs are filters: with them off,
// STAGE would put the plaintext of a secret into the index), so a
// repository that names programs of its own is held until the user has
// seen the list and trusted it.
//
// The reading runs nothing of the repository's (each command below was
// tried against one that names a marker program for every setting git
// has): rev-parse for the top and the git folder, `config --list` of the
// local and worktree scopes only (the user's own global and system settings
// are theirs, never counted), the executable files in its hooks folder,
// and the index's submodules. A setting is fine only when it is on the
// list below of keys that name no program and do not move the work tree;
// anything else, every hook and every submodule is listed. Trust is kept
// in gittrust.json by the repository's real top folder and the exact list
// shown (hooks by their contents too): one more line, or one changed,
// asks again.
Singleton {
    id: root

    // top folder -> the fingerprint trusted
    property var trusted: ({})
    // goes up when the user trusts a repository (a held view asks again)
    property int trusts: 0
    readonly property bool busy: job !== null || jobs.length > 0

    // keys known to name no program and not to move the work tree
    readonly property var plainKeys: ["core.repositoryformatversion", "core.filemode", "core.bare", "core.logallrefupdates", "core.ignorecase", "core.precomposeunicode", "core.symlinks", "core.autocrlf", "core.eol", "core.safecrlf", "core.checkstat", "core.trustctime", "core.untrackedcache", "core.splitindex", "core.sparsecheckout", "core.sparsecheckoutcone", "core.commitgraph", "core.multipackindex", "core.abbrev", "core.compression", "core.loosecompression", "core.whitespace", "core.quotepath", "core.warnambiguousrefs", "user.name", "user.email", "pull.rebase", "pull.ff", "push.default", "push.autosetupremote", "fetch.prune", "init.defaultbranch", "index.version", "index.threads", "index.skiphash", "extensions.objectformat", "extensions.compatobjectformat", "extensions.refstorage", "extensions.worktreeconfig", "extensions.preciousobjects", "lfs.repositoryformatversion", "gc.auto", "gc.autodetach", "gc.autopacklimit", "gc.writecommitgraph", "pack.window", "pack.depth", "pack.threads", "pack.compression", "feature.manyfiles", "feature.experimental", "color.pager", "rerere.enabled", "rerere.autoupdate", "advice.detachedhead", "status.showuntrackedfiles", "status.branch", "status.short", "merge.conflictstyle", "merge.ff", "diff.renames", "diff.algorithm", "diff.colormoved", "commit.verbose", "commit.cleanup"]
    // section.subsection.key forms of the same kind (the subsection is a
    // remote's, a branch's or a submodule's name)
    readonly property var plainPatterns: [/^remote\.[^\n]+\.(url|fetch|pushurl|push|tagopt|prune|mirror)$/, /^branch\.[^\n]+\.(remote|merge|rebase|pushremote|description)$/, /^submodule\.[^\n]+\.(url|active|branch)$/, /^color\.[a-z0-9-]+$/, /^color\.[a-z0-9-]+\.[a-z0-9.-]+$/]

    // (A whole section is never let through by its name: gc.* held
    // gc.recentObjectsHook, a command `git gc` runs, and a commit runs
    // `git gc --auto`; and gc.repackFilterTo, a folder git writes to. A
    // key that by its name runs or places something is never plain,
    // whatever the lists say.)
    readonly property var never: /(hook|command|cmd|program|driver|helper|editor|pager|askpass|proxy|exec|filterto|path|file|dir)$/

    function plain(key: string): bool {
        // (a key in the list was read through by name; one let in by a
        // pattern is held to the names test too)
        return plainKeys.includes(key) || (!never.test(key) && plainPatterns.some(p => p.test(key)));
    }

    // ---- the runner: one call at a time ---------------------------------
    property var jobs: []
    property var job: null

    function run(command: var, done: var): void {
        jobs = jobs.concat([
            {
                command: command,
                done: done
            }
        ]);
        next();
    }
    function next(): void {
        if (job !== null || jobs.length === 0)
            return;
        job = jobs[0];
        jobs = jobs.slice(1);
        proc.got = 0;
        proc.command = job.command;
        proc.running = true;
    }
    function finish(): void {
        const j = job;
        const out = proc.out, code = proc.code;
        job = null;
        if (j)
            j.done(code, out);
        next();
    }

    Process {
        id: proc

        property int got: 0
        property int code: -1
        property string out: ""

        environment: ({
                GIT_TERMINAL_PROMPT: "0",
                GIT_OPTIONAL_LOCKS: "0",
                LC_ALL: "C"
            })
        stdout: StdioCollector {
            onStreamFinished: {
                proc.out = text;
                if (++proc.got === 2)
                    root.finish();
            }
        }
        onExited: code => {
            proc.code = code;
            if (++proc.got === 2)
                root.finish();
        }
    }

    // ---- asking ---------------------------------------------------------
    // what `path` (a folder, absolute) is: done({ error }) when it is not in
    // a repository, else done({ top, items, print, trusted }): `items` the
    // lines to show, `print` what trust is kept against
    function ask(path: string, done: var): void {
        const git = ["git", "--no-optional-locks", "-c", "core.fsmonitor=false"];
        const parse = ["rev-parse", "--path-format=absolute", "--show-toplevel", "--git-common-dir", "--git-path", "hooks"];
        // (asked twice. Every later command runs from the top folder, so
        // what is read here must be what git finds from there: a git folder
        // can name another repository's work tree as its own
        // (core.worktree), and its hooks and settings are not the ones
        // git then runs.)
        run(git.concat(["-C", path], parse), (code, first) => {
            const from = first.split("\n")[0];
            if (code !== 0 || !from.startsWith("/")) {
                done({
                    error: "NOT A REPOSITORY: " + path
                });
                return;
            }
            run(git.concat(["-C", from], parse), (code, out) => {
                const at = out.split("\n");
                if (code !== 0 || at.length < 3 || at[0] !== from) {
                    done({
                        error: "NOT A REPOSITORY: " + path
                    });
                    return;
                }
                const top = at[0], common = at[1];
                const items = [], print = [];
                // (the hooks folder git really runs from, and files a listed
                // value names: their contents are kept with the trust, so a
                // script changed in the work tree asks again)
                let hooksDir = common + "/hooks";
                const named = [];
                run(git.concat(["-C", top, "config", "--list", "--show-scope", "-z", "--includes"]), (code, out) => {
                    // (settings that cannot be read are not settings that are
                    // fine: the repository is held)
                    if (code !== 0) {
                        items.push("its settings could not be read");
                        print.push("config unread");
                    }
                    // (each entry is "scope\0key\nvalue\0": scope and entry
                    // alternate in the split)
                    const t = out.split("\0");
                    for (let i = 0; i + 1 < t.length; i += 2) {
                        const scope = t[i], kv = t[i + 1];
                        if (scope !== "local" && scope !== "worktree")
                            continue;
                        const nl = kv.indexOf("\n");
                        const key = nl < 0 ? kv : kv.slice(0, nl);
                        if (root.plain(key))
                            continue;
                        const value = nl < 0 ? "" : kv.slice(nl + 1);
                        // (git takes core.hooksPath from the closest scope: one
                        // set here is the one it uses)
                        if (key === "core.hookspath")
                            hooksDir = at[2];
                        for (const w of value.split(/[\s'"=;|&()<>]+/))
                            if (w.includes("/") || w === value.split(/\s+/)[0])
                                if (w !== "" && !w.startsWith("~") && !w.startsWith("-"))
                                    named.push(w.startsWith("/") ? w : top + "/" + w);
                        const line = nl < 0 ? key : key + " = " + value;
                        items.push(line.replace(/[\n\r\t]/g, " "));
                        print.push("config " + line);
                    }
                    run(["find", "-L", hooksDir, "-mindepth", "1", "-maxdepth", "1", "-type", "f", "-executable", "!", "-name", "*.sample", "-exec", "sha256sum", "-z", "--", "{}", "+"], (code, out) => {
                        const hooks = out.split("\0").filter(s => s !== "").map(s => {
                            const sp = s.indexOf("  ");
                            return {
                                sum: s.slice(0, sp),
                                name: s.slice(sp + 2).split("/").pop()
                            };
                        }).sort((a, b) => a.name < b.name ? -1 : 1);
                        for (const h of hooks) {
                            items.push("hook " + h.name.replace(/[\n\r\t]/g, " "));
                            print.push("hook " + h.name + " " + h.sum);
                        }
                        // (a path that is no file is left out: find only reads)
                        run(["find", "-L"].concat(named.length ? [...new Set(named)].sort() : ["/dev/null/none"], ["-maxdepth", "0", "-type", "f", "-exec", "sha256sum", "-z", "--", "{}", "+"]), (code, out) => {
                            for (const s of out.split("\0").filter(s => s !== "")) {
                                const sp = s.indexOf("  ");
                                print.push("file " + s.slice(sp + 2) + " " + s.slice(0, sp));
                            }
                            run(git.concat(["-C", top, "ls-files", "--stage", "-z"]), (code, out) => {
                                if (code !== 0) {
                                    items.push("its index could not be read");
                                    print.push("index unread");
                                }
                                for (const s of out.split("\0")) {
                                    if (s.startsWith("160000 ")) {
                                        const name = s.slice(s.indexOf("\t") + 1);
                                        items.push("submodule " + name.replace(/[\n\r\t]/g, " "));
                                        print.push("submodule " + name);
                                    }
                                }
                                const p = print.join("\n");
                                done({
                                    top: top,
                                    items: items,
                                    print: p,
                                    trusted: items.length === 0 || root.trusted[top] === p
                                });
                            });
                        });
                    });
                });
            });
        });
    }

    // the user held TRUST on what was shown
    function trust(top: string, print: string): bool {
        if (!store.canChange())
            return false;
        const t = Object.assign({}, trusted);
        t[top] = print;
        trusted = t;
        store.save({
            trusted: t
        });
        trusts++;
        return true;
    }

    StateFile {
        id: store

        name: "gittrust.json"
        tag: "gittrust"
        onTaken: value => {
            const t = {};
            if (value && value.trusted && typeof value.trusted === "object")
                for (const k of Object.keys(value.trusted))
                    if (k.startsWith("/") && typeof value.trusted[k] === "string")
                        t[k] = value.trusted[k];
            root.trusted = t;
        }
    }
}
