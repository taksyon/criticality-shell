// services/Updates.qml
pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import Criticality
import qs.config

// Update status, for a NixOS system built from a flake: how old the flake's
// inputs are, and whether the system is behind its own source.
//
// A rebuild is pending when a file the build reads has changed: one the
// flake's git repository tracks under the flake's directory, less docs
// (*.md, licences, git's own files) and the live-linked configs (anything
// a link under ~/.config, ~/.local/share or ~/.claude resolves to: in use
// without a rebuild), or a submodule with a commit since (the build takes
// its committed tree, so an uncommitted edit there doesn't count: the
// commits it has come to since are listed by their titles, `commits`). It has
// changed since the running
// system was last switched to (the system profile's link was last set: a
// rebuild that changes nothing makes no new generation), or when the
// lock pins a different nixpkgs from the one the system was built with
// (nixos-version). A restart is pending when the running kernel, initrd or
// modules aren't the switched-to system's. Checked every
// updates.interval minutes, when flake.lock changes, and when the panel
// opens.
//
// REBUILD and UPDATE on the panel run updates.rebuild and updates.update in
// the panel's own terminal (script()). Over IPC they open a terminal
// (launcher.terminal) on the same commands, with {flake} put in for the flake's
// directory (under Hyprland, floating in the middle of the screen); it is
// checked again once that terminal closes.
//   crit-shell ipc call updates status | check | rebuild | update | edit
Singleton {
    id: root

    // the flake's directory: the setting, else where the annunciator's
    // watched flake.lock is
    readonly property string flake: {
        const p = Config.updates.flake;
        if (p)
            return p.startsWith("~") ? Quickshell.env("HOME") + p.slice(1) : p.replace(/\/+$/, "");
        return Alarms.flakePath.replace(/\/[^/]*$/, "");
    }
    // the file EDIT opens: the setting, looked for in that directory when
    // it is not a whole path, else the flake.nix there
    readonly property string flakeFile: {
        const p = Config.updates.flakeFile || "flake.nix";
        if (p.startsWith("~"))
            return Quickshell.env("HOME") + p.slice(1);
        return p.startsWith("/") ? p : flake.replace(/\/+$/, "") + "/" + p;
    }
    readonly property bool enabled: Config.updates.enabled

    // what the last check found
    property bool checked: false
    property bool nixos: false
    property bool checking: false
    property string generation: ""
    // when the running system was switched to (ms); 0 unknown
    property real switched: 0
    // the nixpkgs revision it was built with, and its version
    property string builtRev: ""
    property string version: ""
    property bool reboot: false
    // tracked files changed since the switch: how many, the newest few
    property int changed: 0
    property var changedFiles: []
    property real newest: 0
    // the submodules with commits since the switch, a repository apiece:
    // [{repo, count, titles: [{text, merge}]}], the newest commit first
    // (the newest 40 of them; `merge` marks a merge of a branch)
    property var commits: []
    // the commits of a changed file's line, when it is a submodule's
    function commitsOf(file: string): var {
        const m = file.match(/^(.*) \(new commits\)$/);
        return m ? commits.find(c => c.repo === m[1]) ?? null : null;
    }
    // the flake's inputs: [{name, rev, at (ms), source}], oldest first
    property var inputs: []
    readonly property var nixpkgs: inputs.find(i => i.name === "nixpkgs") ?? null
    readonly property bool lockMoved: !!nixpkgs && builtRev !== "" && !nixpkgs.fullRev.startsWith(builtRev) && !builtRev.startsWith(nixpkgs.fullRev)

    readonly property bool available: enabled && nixos
    // the update panel's terminal is running a command, on some screen
    // (set by the popout drawer that holds it): the panel's keys wait
    property bool panelRun: false
    // the screen it runs on (its name): the panel elsewhere says so
    property string panelRunScreen: ""
    readonly property bool pending: available && (changed > 0 || lockMoved)
    // why, a line apiece
    readonly property var reasons: {
        const out = [];
        if (changed > 0)
            out.push(changed + (changed === 1 ? " FILE" : " FILES") + " CHANGED SINCE THE SWITCH");
        if (lockMoved)
            out.push("NIXPKGS MOVED · " + builtRev.slice(0, 7) + " → " + nixpkgs.rev);
        if (reboot)
            out.push("THE RUNNING KERNEL IS NOT THE SYSTEM'S");
        return out;
    }
    // the oldest input's age, days
    readonly property int oldest: inputs.length > 0 ? Math.floor((Date.now() - inputs[0].at) / 86400000) : 0

    function age(ms: real): string {
        const s = Math.max(0, (Date.now() - ms) / 1000);
        if (s < 3600)
            return Math.floor(s / 60) + " MIN";
        if (s < 86400 * 2)
            return Math.floor(s / 3600) + " H";
        return Math.floor(s / 86400) + " D";
    }

    function check(): void {
        if (!enabled)
            return;
        checking = true;
        probe.running = false;
        probe.running = true;
        lock.reload();
    }

    // the flake file in the default editor. A file that is not there is
    // said: xdg-open on one does nothing that can be seen.
    function edit(): void {
        if (there.running)
            return;
        there.path = flakeFile;
        there.running = true;
    }
    Process {
        id: there

        property string path

        command: ["test", "-f", path]
        onExited: code => {
            if (code === 0)
                Files.open(path);
            else
                Toasts.show("No flake file", path + " is not there. Settings, Update status, Flake file says which one EDIT opens.", "error", "warn", -1);
        }
    }

    // a terminal on one of the commands; checked again when it closes.
    // Under Hyprland it is a window floating in the middle of the screen
    // (Hyprland starts it, with the rules); elsewhere, or if that fails, it
    // is started here and goes wherever the compositor puts a window.
    function run(which: string): void {
        runCommand(which, (which === "update" ? Config.updates.update : Config.updates.rebuild).split("{flake}").join(quote(flake)));
    }
    // one of the commands as a script for the update panel's own terminal
    // (sh -c): it reports how it went, then waits for Enter, and exits with
    // the command's status. "" when the command is set to nothing.
    function script(which: string): string {
        const cmd = (which === "update" ? Config.updates.update : Config.updates.rebuild).split("{flake}").join(quote(flake));
        if (!cmd.trim())
            return "";
        Logger.info("updates", `${which} (panel): ${cmd}`);
        return cmd + "\nst=$?\necho\nif [ $st -eq 0 ]; then printf '\\033[1;32m[ DONE ]\\033[0m  Enter closes this panel.'; else printf '\\033[1;31m[ FAILED: %s ]\\033[0m  Enter closes this panel.' $st; fi\nread -r _\nexit $st";
    }
    // any command, the same way (the plant room's keys: one input's
    // update, a switch to another generation, garbage collection)
    function runCommand(which: string, cmd: string): void {
        if (!cmd.trim())
            return;
        Logger.info("updates", `${which}: ${cmd}`);
        const tail = "\nst=$?\necho\nif [ $st -eq 0 ]; then echo '[ DONE ]  Enter closes this window.'; else echo \"[ FAILED: $st ]  Enter closes this window.\"; fi\nread -r _";
        const hypr = Quickshell.env("HYPRLAND_INSTANCE_SIGNATURE") ? Quickshell.env("XDG_RUNTIME_DIR") : "";
        if (hypr) {
            // Hyprland's child, not the shell's: the terminal leaves a mark
            // when it goes (Enter, or the window closed), and the waiter
            // here ends on it, so the check after it still happens
            const mark = `${hypr}/criticality-updates-${Date.now()}`;
            const script = `trap 'touch "${mark}"' EXIT\ntrap 'exit 129' HUP TERM\n` + cmd + tail;
            const line = [...Config.launcher.prefix, ...Config.launcher.terminal, "sh", "-c", script].map(quote).join(" ");
            if (!line.includes("]==]")) {
                fallback = [...Config.launcher.prefix, ...Config.launcher.terminal, "sh", "-c", cmd + tail];
                term.command = ["sh", "-c", `rm -f "$1"
[ "$(hyprctl eval "$2" 2>/dev/null)" = ok ] || exit 3
while [ ! -e "$1" ]; do sleep 1; done
rm -f "$1"`, "sh", mark, `hl.exec_cmd([==[${line}]==], { float = true, center = true, size = "monitor_w*0.6 monitor_h*0.6" })`];
                term.running = true;
                return;
            }
        }
        term.command = [...Config.launcher.prefix, ...Config.launcher.terminal, "sh", "-c", cmd + tail];
        term.running = true;
    }
    // the plain terminal, for when Hyprland wouldn't start it
    property var fallback: []

    function quote(s: string): string {
        return "'" + s.replace(/'/g, "'\\''") + "'";
    }

    Process {
        id: term

        onExited: code => {
            if (code === 3 && root.fallback.length > 0) {
                command = root.fallback;
                root.fallback = [];
                running = true;
                return;
            }
            root.fallback = [];
            root.check();
        }
    }

    Timer {
        running: root.enabled
        interval: Math.max(1, Config.updates.interval) * 60000
        repeat: true
        triggeredOnStart: true
        onTriggered: root.check()
    }

    // One pass, key=value lines: the running system, its generation and
    // when it was switched to, the kernel, and the files changed since.
    Process {
        id: probe

        command: ["bash", "-c", `
flake=$1
[ -e /run/current-system/nixos-version ] || { echo nixos=0; exit 0; }
echo nixos=1
cur=$(readlink -f /run/current-system)
gen= at=
for l in /nix/var/nix/profiles/system-*-link; do
  [ "$(readlink -f "$l")" = "$cur" ] || continue
  t=$(stat -c %Y "$l")
  [ -n "$at" ] && [ "$t" -le "$at" ] && continue
  n=\${l##*/system-}; gen=\${n%-link}; at=$t
done
[ -n "$at" ] || at=$(stat -c %Y /run/current-system)
# a rebuild that came out the same makes no new generation, but the
# profile's link is set again: that is the last switch
p=/nix/var/nix/profiles/system
if [ "$(readlink -f $p)" = "$cur" ]; then
  t=$(stat -c %Y $p)
  [ "$t" -gt "$at" ] && at=$t
fi
echo generation=$gen
echo switched=$at
echo version=$(cat /run/current-system/nixos-version)
echo json=$(nixos-version --json 2>/dev/null)
reboot=0
for f in kernel initrd kernel-modules; do
  [ "$(readlink -f /run/booted-system/$f)" = "$(readlink -f /run/current-system/$f)" ] || reboot=1
done
echo reboot=$reboot
cd "$flake" 2>/dev/null || exit 0
git rev-parse --is-inside-work-tree >/dev/null 2>&1 || exit 0
top=$(git rev-parse --show-toplevel)
# live-linked: Home Manager links a few configs straight to the checkout
# (liveSource), so an edit there is in use at once. Every link under the
# config dirs that resolves into the repository marks its path as live.
live=$(find "$HOME/.config" "$HOME/.local/share" "$HOME/.claude" -maxdepth 4 -type l 2>/dev/null |
  while read -r l; do
    t=$(readlink -f "$l")
    case "$t" in "$top"/*) echo "$t" ;; esac
  done | sort -u)
# the submodules: the flake builds each from its committed tree, so only
# a commit there (not an edit) needs a rebuild. One not checked out is
# none of this (git there would answer for the flake's own repository).
allsubs=$(git submodule status 2>/dev/null | awk '{ print $2 }')
subs=$(git submodule status 2>/dev/null | awk '$1 !~ /^-/ { print $2 }')
# A submodule since the switch. Where it stood then is in its reflog, and
# what HEAD has come to since is new, whenever it was written (a branch
# fast-forwarded to, a pull); with a reflog that does not go back so far
# (a fresh clone) it is the commits made since. For each: its line among
# the changed files, how many commits, and the titles of the newest 40,
# with a 1 before a merge's (it has two parents).
when=$(date -d "@$at" '+%Y-%m-%d %H:%M:%S')
sublines=
for m in $subs; do
  head=$(git -C "$m" rev-parse -q --verify HEAD 2>/dev/null) || continue
  c=$(git -C "$m" log -1 --format=%ct 2>/dev/null) || continue
  first=$(git -C "$m" log -g --date=unix --format=%gd HEAD 2>/dev/null | tail -n 1 | tr -dc 0-9)
  if [ -n "$first" ] && [ "$first" -le "$at" ] && base=$(git -C "$m" rev-parse -q --verify "HEAD@{$when}" 2>/dev/null); then
    [ "$base" = "$head" ] && continue
    range="$base..HEAD"
    [ "$c" -gt "$at" ] || c=$((at + 1))
  else
    [ "$c" -gt "$at" ] || continue
    range="--max-age=$((at + 1)) HEAD"
  fi
  n=$(git -C "$m" rev-list --count $range 2>/dev/null)
  if [ "\${n:-0}" -gt 0 ]; then
    echo "commits=$m\t$n"
    git -C "$m" log -n 40 --format='%P%x09%s' $range 2>/dev/null |
      awk -F'\t' -v m="$m" '{ t = $0; sub(/^[^\t]*\t/, "", t); print "commit=" m "\t" (index($1, " ") ? 1 : 0) "\t" t }'
    sublines="$sublines$c $m (new commits)
"
  else
    # (gone back to a commit it had before)
    sublines="$sublines$c $m (at another commit)
"
  fi
done
{
  printf '%s' "$sublines"
  git ls-files -z 2>/dev/null | xargs -0 -r stat -c '%Y %n' 2>/dev/null |
    while read -r t f; do
      # what the build never reads: docs, notes, git's own files
      case "$f" in
        *.md | *.MD | LICENSE* | COPYING* | .git* | */.git* | .editorconfig | */TODO* | TODO*) continue ;;
      esac
      for m in $allsubs; do [ "$f" = "$m" ] && continue 2; done
      abs="$PWD/$f"
      if [ -n "$live" ]; then
        while read -r L; do
          case "$abs" in "$L" | "$L"/*) continue 2 ;; esac
        done <<<"$live"
      fi
      echo "$t $f"
    done
} | awk -v at="$at" '$1 > at' | sort -rn | awk '{ n++; if (n <= 30) print "file=" $0 } END { print "changed=" n+0 }'
`, "crit-updates", root.flake]
        stdout: StdioCollector {
            onStreamFinished: {
                const kv = {};
                const files = [];
                const repos = [];
                const repo = name => {
                    let r = repos.find(c => c.repo === name);
                    if (!r)
                        repos.push(r = {
                            repo: name,
                            count: 0,
                            titles: []
                        });
                    return r;
                };
                for (const line of text.split("\n")) {
                    const i = line.indexOf("=");
                    if (i <= 0)
                        continue;
                    const k = line.slice(0, i), v = line.slice(i + 1);
                    if (k === "file") {
                        files.push(v);
                    } else if (k === "commit") {
                        const p = v.split("\t");
                        repo(p[0]).titles.push({
                            // (a tab in a title: a space)
                            text: p.slice(2).join(" "),
                            merge: p[1] === "1"
                        });
                    } else if (k === "commits") {
                        const p = v.split("\t");
                        repo(p[0]).count = Number(p[1] ?? 0);
                    } else {
                        kv[k] = v;
                    }
                }
                root.nixos = kv.nixos === "1";
                root.generation = kv.generation ?? "";
                root.switched = Number(kv.switched ?? 0) * 1000;
                root.version = kv.version ?? "";
                root.reboot = kv.reboot === "1";
                try {
                    root.builtRev = JSON.parse(kv.json).nixpkgsRevision ?? "";
                } catch (e) {
                    // the short one, from the version: 26.05.20261209.a349d4b
                    root.builtRev = (root.version.split(".").pop() ?? "").replace(/[^0-9a-f]/g, "");
                }
                root.changed = Number(kv.changed ?? 0);
                root.newest = files.length > 0 ? Number(files[0].split(" ")[0]) * 1000 : 0;
                root.changedFiles = files.map(f => f.slice(f.indexOf(" ") + 1));
                root.commits = repos;
                root.checked = true;
                root.checking = false;
            }
        }
    }

    // the flake's inputs, from its lock
    FileView {
        id: lock

        path: root.flake + "/flake.lock"
        watchChanges: true
        printErrors: false
        onFileChanged: {
            reload();
            probeLater.restart();
        }
        onLoaded: {
            try {
                const j = JSON.parse(text());
                const nodes = j.nodes ?? {};
                const top = nodes[j.root ?? "root"]?.inputs ?? {};
                const out = [];
                for (const name of Object.keys(top)) {
                    const ref = top[name];
                    // (an input that follows another's is that one's)
                    const node = typeof ref === "string" ? nodes[ref] : null;
                    const l = node?.locked;
                    if (!l || !(l.lastModified > 0))
                        continue;
                    const o = node.original ?? {};
                    out.push({
                        name: name,
                        rev: (l.rev ?? l.narHash ?? "").slice(0, 7),
                        fullRev: l.rev ?? "",
                        at: l.lastModified * 1000,
                        source: o.owner ? o.owner + "/" + o.repo + (o.ref ? " · " + o.ref : "") : o.url ?? o.path ?? o.type ?? "",
                        // the locked input as a flake reference (the
                        // launcher's :nix searches the pinned nixpkgs)
                        ref: l.type === "github" || l.type === "gitlab" || l.type === "sourcehut" ? `${l.type}:${l.owner}/${l.repo}/${l.rev}` : l.type === "path" ? "path:" + l.path : l.type === "git" ? `git+${l.url}?rev=${l.rev}` : l.type === "tarball" ? l.url : ""
                    });
                }
                root.inputs = out.sort((a, b) => a.at - b.at);
            } catch (e) {
                root.inputs = [];
            }
        }
    }
    // (a lock being written: once it has settled)
    Timer {
        id: probeLater

        interval: 1500
        onTriggered: root.check()
    }

    IpcHandler {
        target: "updates"

        // NixOS: whether a rebuild is pending (the files changed, a
        // submodule's new commits by their titles), and the flake's inputs' ages
        function status(): string {
            if (!root.available)
                return root.enabled ? "not a NixOS system built from a flake (updates.flake: " + root.flake + ")" : "off (updates.enabled)";
            const head = root.pending ? "REBUILD PENDING" : "UP TO DATE";
            const lines = [`${head} · generation ${root.generation}, switched ${root.age(root.switched)} ago · ${root.flake}`];
            for (const r of root.reasons)
                lines.push("  " + r);
            for (const f of root.changedFiles) {
                const c = root.commitsOf(f);
                lines.push("    " + (c ? `${c.repo} (${c.count} new ${c.count === 1 ? "commit" : "commits"})` : f));
                for (const t of c?.titles ?? [])
                    lines.push("      " + t.text);
            }
            for (const i of root.inputs)
                lines.push(`  ${i.name.padEnd(24)} ${i.rev}  ${root.age(i.at)}`);
            return lines.join("\n");
        }
        // check again, or open a terminal on the rebuild or the flake update
        function check(): void {
            root.check();
        }
        function rebuild(): void {
            root.run("rebuild");
        }
        function update(): void {
            root.run("update");
        }
        // open the flake file (updates.flakeFile) in the default editor
        function edit(): void {
            root.edit();
        }
    }
}
