// services/Vault.qml
pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import Criticality
import qs.config

// The password manager the launcher's :pass looks in: rbw (Bitwarden),
// pass, gopass or op (1Password's CLI), as launcher.passwords says, else
// the first of those installed. The entries' names are read once (the
// manager may ask for its own unlock then) and kept until the launcher
// shuts; a secret is only ever read on the way to the clipboard.
//
// Secrets never pass through the shell's own memory or anyone's argv: a
// small sh script reads one from the manager, hands it to wl-copy on its
// stdin (marked sensitive, so clipboard history leaves it out) and, after
// launcher.clearAfter seconds, clears the clipboard if it still holds it.
Singleton {
    id: root

    // "" until found
    property string manager: ""
    property bool probed: false
    // [{ id, name, user, folder }]
    property var entries: []
    property bool loading: false
    property bool loaded: false
    property string error: ""

    readonly property string managerName: ({
            rbw: "BITWARDEN",
            pass: "PASS",
            gopass: "GOPASS",
            op: "1PASSWORD"
        })[manager] ?? ""

    function probe(): void {
        if (probeProc.running)
            return;
        probeProc.command = ["sh", "-c", `
want=$1
for m in $want rbw pass gopass op; do
    command -v "$m" >/dev/null 2>&1 && { echo "$m"; exit 0; }
    [ -n "$want" ] && exit 0
done
`, "crit-vault", Config.launcher.passwords];
        probeProc.running = true;
    }
    Process {
        id: probeProc

        stdout: StdioCollector {
            onStreamFinished: {
                root.manager = text.trim();
                root.probed = true;
                if (root.wanted)
                    root.load();
            }
        }
    }
    Connections {
        target: Config.launcher

        function onPasswordsChanged(): void {
            root.forget();
            root.probed = false;
            root.manager = "";
        }
    }

    // :pass is open: read the names, if not yet
    property bool wanted: false
    function want(): void {
        wanted = true;
        if (!probed)
            probe();
        else if (!loaded && !loading)
            load();
    }
    // the launcher shut: let the names go
    function forget(): void {
        wanted = false;
        listProc.running = false;
        entries = [];
        loaded = false;
        loading = false;
        error = "";
    }

    function load(): void {
        if (!manager) {
            error = Config.launcher.passwords ? Config.launcher.passwords.toUpperCase() + " NOT INSTALLED" : "NO PASSWORD MANAGER: RBW, PASS, GOPASS OR OP";
            return;
        }
        error = "";
        loading = true;
        listProc.command = ["sh", "-c", `
case $1 in
rbw) exec rbw list --fields id,name,user,folder ;;
pass)
    store=\${PASSWORD_STORE_DIR:-$HOME/.password-store}
    cd "$store" 2>/dev/null || exit 3
    find . -name '*.gpg' -not -path './.git/*' | sed 's|^\\./||; s|\\.gpg$||' | while IFS= read -r p; do
        printf '%s\\t%s\\t\\t%s\\n' "$p" "\${p##*/}" "$(dirname "$p" | sed 's|^\\.$||')"
    done ;;
gopass) gopass ls --flat | while IFS= read -r p; do
        printf '%s\\t%s\\t\\t%s\\n' "$p" "\${p##*/}" "$(dirname "$p" | sed 's|^\\.$||')"
    done ;;
op) exec op item list --format json ;;
esac
`, "crit-vault", manager];
        listProc.running = true;
    }
    Process {
        id: listProc

        property string out
        property string err

        stdout: StdioCollector {
            onStreamFinished: listProc.out = text
        }
        stderr: StdioCollector {
            onStreamFinished: listProc.err = text
        }
        onExited: code => {
            root.loading = false;
            if (code !== 0) {
                const why = listProc.err.trim().split("\n").pop() || "EXIT " + code;
                root.error = (/locked|unlock|sign ?in|not signed|session/i.test(why) ? "LOCKED: " : "") + why.toUpperCase().slice(0, 80);
                Logger.warn("vault", `${root.manager} list failed (${code}): ${listProc.err.trim()}`);
                return;
            }
            const out = [];
            if (root.manager === "op") {
                try {
                    for (const i of JSON.parse(listProc.out || "[]"))
                        out.push({
                            id: String(i.id),
                            name: String(i.title ?? ""),
                            user: String(i.additional_information ?? ""),
                            folder: String(i.vault?.name ?? "")
                        });
                } catch (e) {
                    root.error = "GARBLED LIST";
                    return;
                }
            } else {
                for (const line of listProc.out.split("\n")) {
                    if (!line)
                        continue;
                    const f = line.split("\t");
                    out.push({
                        id: f[0],
                        name: f[1] || f[0],
                        user: f[2] ?? "",
                        folder: f[3] ?? ""
                    });
                }
            }
            out.sort((a, b) => (a.folder + "/" + a.name).localeCompare(b.folder + "/" + b.name));
            root.entries = out;
            root.loaded = true;
        }
    }

    // the entries with every word in their name, user or folder; the
    // name matching first
    function query(text: string): var {
        const words = text.toLowerCase().split(/\s+/).filter(w => w.length > 0);
        const out = [];
        for (const e of entries) {
            const name = e.name.toLowerCase();
            const hay = name + " " + e.user.toLowerCase() + " " + e.folder.toLowerCase();
            if (!words.every(w => hay.includes(w)))
                continue;
            out.push({
                e: e,
                r: words.length === 0 ? 0 : (words.every(w => name.includes(w)) ? 0 : 2) + (name.startsWith(words[0]) ? 0 : 1)
            });
        }
        out.sort((a, b) => a.r - b.r);
        return out.slice(0, 60).map(x => x.e);
    }

    // put an entry's password, user name or one-time code on the clipboard
    function copy(entry: var, what: string): void {
        if (!entry || !manager)
            return;
        if (what === "user" && entry.user) {
            // already known from the list: no need to ask the manager
            Quickshell.execDetached(["wl-copy", "--", entry.user]);
            Toasts.show("User name copied", entry.name, "person", "info", -1);
            return;
        }
        const clear = what === "user" ? 0 : Math.max(0, Config.launcher.clearAfter);
        const p = copyComp.createObject(root, {
            entry: entry,
            what: what
        });
        p.command = ["sh", "-c", `
m=$1 id=$2 what=$3 clear=$4
case $m:$what in
rbw:password) s=$(rbw get -- "$id") ;;
rbw:user) s=$(rbw get --field username -- "$id") ;;
rbw:otp) s=$(rbw code -- "$id") ;;
pass:password) s=$(pass show "$id" | head -n 1) ;;
pass:user) s=$(pass show "$id" | sed -n 's/^\\(user\\|username\\|login\\|email\\): *//Ip' | head -n 1) ;;
pass:otp) s=$(pass otp "$id") ;;
gopass:password) s=$(gopass show -o "$id") ;;
gopass:user) s=$(gopass show "$id" username) ;;
gopass:otp) s=$(gopass otp -o "$id") ;;
op:password) s=$(op item get "$id" --fields password --reveal) ;;
op:user) s=$(op item get "$id" --fields username) ;;
op:otp) s=$(op item get "$id" --otp) ;;
esac
[ -n "$s" ] || exit 4
printf '%s' "$s" | wl-copy --sensitive >/dev/null 2>&1 || exit 5
if [ "$clear" -gt 0 ]; then
    ( sleep "$clear"; [ "$(wl-paste -n 2>/dev/null)" = "$s" ] && wl-copy --clear ) >/dev/null 2>&1 </dev/null &
fi
`, "crit-vault", manager, entry.id, what, String(clear)];
        p.running = true;
    }
    Component {
        id: copyComp

        Process {
            id: proc

            property var entry
            property string what
            property string err

            stderr: StdioCollector {
                onStreamFinished: proc.err = text
            }
            onExited: code => {
                const thing = proc.what === "otp" ? "Code" : proc.what === "user" ? "User name" : "Password";
                if (code === 0) {
                    const clear = proc.what === "user" ? 0 : Config.launcher.clearAfter;
                    Toasts.show(thing + " copied", proc.entry.name + (clear > 0 ? " · cleared in " + clear + " s" : ""), proc.what === "otp" ? "pin" : "key", "info", -1);
                } else {
                    const why = proc.err.trim().split("\n").pop() || (code === 4 ? "nothing there" : "exit " + code);
                    Toasts.show(thing + " not copied", proc.entry.name + " · " + why, "key_off", "error", -1);
                    Logger.warn("vault", `${root.manager} ${proc.what} for ${proc.entry.name} failed (${code}): ${proc.err.trim()}`);
                }
                proc.destroy();
            }
        }
    }
}
