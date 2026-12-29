// components/TextSearch.qml
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell.Io

// A search of the contents of the files under a folder, drawing nothing:
// the editor's search panel and the file manager's both run theirs here.
//
// ripgrep does the searching when it is on PATH, so a project's
// .gitignore and its hidden files are left out as they are in most
// editors; grep (which the package brings) does it otherwise, leaving out
// .git and node_modules. Either one's lines are cut down here to `limit`,
// each to `wide` characters: a search of a large tree must not swamp the
// window it is drawn in. A search stopped for the next one (the query
// typed on) takes its tool with it, and nothing is searched while `live`
// is false: a search asked for then is made once it is true again, and
// one running as it turns false is stopped.
Item {
    id: engine

    // the folder searched
    property string root: ""
    property string query: ""
    property bool caseSensitive: false
    property bool regex: false
    property bool word: false
    // false while what shows the results is away
    property bool live: true
    property int limit: 2000
    property int wide: 400
    // false: grep even where ripgrep is (the checks of the grep branch)
    property bool ripgrep: true

    // [{path, rel, hits: [{line, text}]}], by path; text is the line as it
    // is in the file (its tabs too: the column of the match is counted in it)
    property var results: []
    property int hitCount: 0
    property bool truncated: false
    property string error: ""
    readonly property bool busy: search.running

    // a search came back (or was emptied): new results
    signal took

    // a search asked for while one runs: that one is stopped and this one
    // follows it
    property bool again: false
    // asked for while not live
    property bool stale: false
    // a search stopped to be forgotten: what it printed is not taken
    property bool dropping: false

    function run(): void {
        if (!live) {
            stale = true;
            return;
        }
        stale = false;
        if (search.running) {
            again = true;
            search.running = false;
            return;
        }
        if (query === "" || root === "") {
            clear();
            return;
        }
        search.workingDirectory = root;
        search.command = ["bash", "-c", script, "search", query, caseSensitive ? "1" : "0", regex ? "1" : "0", word ? "1" : "0", String(limit + 1), ripgrep ? "1" : "0"];
        search.running = true;
    }
    // stop what runs and forget what was found
    function clear(): void {
        again = false;
        if (search.running) {
            dropping = true;
            search.running = false;
        }
        results = [];
        hitCount = 0;
        truncated = false;
        error = "";
        took();
    }

    onCaseSensitiveChanged: run()
    onRegexChanged: run()
    onWordChanged: run()
    onRootChanged: run()
    onLiveChanged: {
        if (live && stale)
            run();
        else if (!live && search.running) {
            // (made again once it is back)
            again = false;
            dropping = true;
            search.running = false;
            stale = true;
        }
    }

    // rg when it is there (and `ripgrep` is true), grep when not; each
    // prints path NUL line:text newline. (grep's -P is closest to
    // ripgrep's and JavaScript's patterns.) Whichever runs, its lines go
    // through cut, which keeps no more than `wide` characters and a
    // longest path of each (in bytes: a character cut in half is decoded
    // as a mark), and head, which keeps `limit` lines and 4 MB at most: a
    // file of one 50 MB line reaches the shell as a few kilobytes. The
    // tool runs behind the shell, which waits for the last head: stopped
    // (TERM), or once head has its lines, the shell ends the tool, which
    // would otherwise read the rest of the tree with nobody listening.
    // (setpriv: where the shell is killed before it can, as when the window
    // closes and takes this with it, the tool goes as well.)
    // The query is always after -e and the folder is ".", so neither is
    // ever read as an option.
    readonly property string script: 'q=$1 c=$2 r=$3 w=$4 n=$5 g=$6\n' + 'b=$((' + wide + ' * 4 + 4200))\n' + 'trap \'kill $(jobs -pr) 2>/dev/null\' TERM\n' + 'if [ "$g" = 1 ] && command -v rg >/dev/null 2>&1; then\n' + '  a=(--line-number --no-heading --color=never --null --max-columns=' + wide + ' --max-columns-preview)\n' + '  [ "$c" = 1 ] && a+=(-s) || a+=(-i); [ "$r" = 1 ] || a+=(-F); [ "$w" = 1 ] && a+=(-w)\n' + '  setpriv --pdeathsig TERM rg "${a[@]}" -e "$q" . | cut -b "-$b" | head -n "$n" | head -c 4194304 &\n' + 'else\n' + '  a=(-rnHI --null --color=never --exclude-dir=.git --exclude-dir=node_modules)\n' + '  [ "$c" = 1 ] || a+=(-i); [ "$r" = 1 ] && a+=(-P) || a+=(-F); [ "$w" = 1 ] && a+=(-w)\n' + '  setpriv --pdeathsig TERM grep "${a[@]}" -e "$q" . | cut -b "-$b" | head -n "$n" | head -c 4194304 &\n' + 'fi\n' + 'wait $!\n' + 'kill $(jobs -pr) 2>/dev/null\n' + 'exit 0\n'

    // Read by NUL, not by line: a file's name may hold newlines, tabs and
    // colons, never a NUL, and a line of text holds no newline and (the
    // tools leave binary files out) no NUL. So each piece after a NUL is
    // "line:text", a newline, and the next path. A path the tools did
    // not print (they print every one as ./ and steps that are not ..)
    // is dropped: no name can make a hit for a file outside the folder.
    function parse(out: string, err: string): void {
        const files = [];
        const byPath = {};
        const pieces = out.split("\0");
        let hits = 0;
        let path = pieces[0];
        for (let i = 1; i < pieces.length; i++) {
            const piece = pieces[i];
            const nl = piece.indexOf("\n");
            const body = nl < 0 ? piece : piece.slice(0, nl);
            const at = path;
            path = nl < 0 ? "" : piece.slice(nl + 1);
            if (hits >= limit) {
                truncated = true;
                break;
            }
            if (!at.startsWith("./") || at.split("/").some(s => s === ".." || s === ""))
                continue;
            const rel = at.slice(2);
            const colon = body.indexOf(":");
            const line = parseInt(body.slice(0, colon));
            if (colon < 0 || isNaN(line))
                continue;
            let f = byPath[rel];
            if (!f) {
                f = byPath[rel] = {
                    path: root.replace(/\/$/, "") + "/" + rel,
                    rel: rel,
                    hits: []
                };
                files.push(f);
            }
            f.hits.push({
                line: line,
                text: body.slice(colon + 1, colon + 1 + wide)
            });
            hits++;
        }
        if (hits < limit)
            truncated = false;
        hitCount = hits;
        // (by path: ripgrep searches files side by side and prints them as
        // they finish, another order each time)
        files.sort((a, b) => a.rel < b.rel ? -1 : a.rel > b.rel ? 1 : 0);
        results = files;
        // a bad pattern says so on stderr and finds nothing
        error = hits === 0 ? fault(err) : "";
        took();
    }

    // what the tool said was wrong, in a few words: the last line of
    // ripgrep's four on a bad pattern ("error: unclosed group"), else the
    // first line, without the tool's name. A file that could not be read
    // is no fault of the query's: such lines are left out.
    function fault(said: string): string {
        const lines = said.split("\n").filter(l => l.trim() !== "" && l.indexOf("Permission denied") < 0 && !/\(os error \d+\)\s*$/.test(l));
        if (lines.length === 0)
            return "";
        const line = lines[0].indexOf("regex parse error") >= 0 ? lines[lines.length - 1] : lines[0];
        return line.trim().replace(/^(rg|grep|error): */, "");
    }

    // where the query is in a line, for its light: a RegExp, or null
    readonly property var finder: {
        if (query === "")
            return null;
        try {
            const body = regex ? query : query.replace(/[.*+?^${}()|[\]\\]/g, "\\$&");
            return new RegExp(word ? "\\b(?:" + body + ")\\b" : body, caseSensitive ? "" : "i");
        } catch (e) {
            return null;
        }
    }
    // [start, end] of the query in a line, or null
    function span(text: string): var {
        const m = finder ? finder.exec(text) : null;
        return m && m[0].length > 0 ? [m.index, m.index + m[0].length] : null;
    }

    visible: false

    Process {
        id: search

        stdout: StdioCollector {
            id: out
        }
        stderr: StdioCollector {
            id: err
        }
        onExited: {
            if (engine.dropping)
                engine.dropping = false;
            else if (engine.again) {
                engine.again = false;
                Qt.callLater(engine.run);
            } else
                engine.parse(out.text, err.text);
        }
    }
}
