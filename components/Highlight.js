// components/Highlight.js
.pragma library

// Syntax colours for the code in Markdown the shell lays out (Markdown.qml).
//
//   html(code, lang, ink)   rich text (spans in a pre-wrap div) for a Text
//                           with textFormat RichText
//
// `lang` is the fence's info string ("```rust"), any case. ```text (and
// txt, plain, plaintext, output, log) is shown as written, uncoloured: it is
// prose or a program's output, and the generic rules read its apostrophes
// as strings, its words as keywords and a path's "/*" as a comment that
// runs to the end. A bare ``` with no name is shown the same way: it is
// most often a note or output, and code comes with its language named. An
// unknown name gets the generic rules (strings, numbers, the commonest
// keywords and C-style comments). `ink` is {text, keyword, string, number,
// comment, fn, type, key, add, del, meta} as "#rrggbb" strings.
//
// One pass over the code with a single regular expression per language:
// each rule is a group in it, and whatever lies between matches is plain
// text. Words are matched as words and sorted afterwards (keyword,
// constant, type, a call, or plain). Unfinished strings and comments run
// to the end, so a reply still being written colours as it comes.

function words(s) {
    const set = {};
    for (const w of s.split(/\s+/))
        if (w)
            set[w] = true;
    return set;
}

const JS = words("break case catch class const continue debugger default delete do else export extends finally for from function get if import in instanceof let new of return set static super switch this throw try typeof var void while with yield async await as interface type enum implements namespace declare readonly private protected public abstract keyof satisfies");
const QML = words("property readonly required alias signal component pragma import on default");
const PY = words("and as assert async await break class continue def del elif else except finally for from global if import in is lambda nonlocal not or pass raise return try while with yield match case print self cls");
const RUST = words("as async await break const continue crate dyn else enum extern fn for if impl in let loop match mod move mut pub ref return self Self static struct super trait type unsafe use where while macro_rules");
const GO = words("break case chan const continue default defer else fallthrough for func go goto if import interface map package range return select struct switch type var");
const C = words("auto break case char const continue default do double else enum extern float for goto if inline int long register restrict return short signed sizeof static struct switch typedef union unsigned void volatile while bool class namespace template typename public private protected virtual override final new delete this throw try catch using operator friend explicit constexpr noexcept nullptr include define ifdef ifndef endif pragma");
const JAVA = words("abstract assert boolean break byte case catch char class const continue default do double else enum extends final finally float for goto if implements import instanceof int interface long native new package private protected public return short static strictfp super switch synchronized this throw throws transient try void volatile while var val fun when object companion data sealed override open internal lateinit is in out suspend using namespace struct readonly ref out params async await get set");
const LUA = words("and break do else elseif end for function goto if in local not or repeat return then until while");
const NIX = words("let in with rec inherit if then else assert import or");
const SH = words("if then else elif fi case esac for while until do done in function select time return exit export local readonly declare unset shift source alias echo printf cd set eval exec trap test read");
const SQL = words("select from where and or not insert into values update set delete create table drop alter add column primary key foreign references index view join left right inner outer full on as group by order having limit offset distinct union all case when then else end is null like in between exists returning with default constraint unique check begin commit rollback transaction asc desc");
const VB = words("addhandler addressof and andalso as async await boolean byref byval byte call case catch char class const continue ctype date decimal delegate dim directcast do double each else elseif end enum event exit finally for friend function get gettype goto handles if implements imports in inherits integer interface is isnot iterator like long loop me mod module mustinherit mustoverride mybase myclass namespace new next not nothing notinheritable object of on option optional or orelse overloads overridable overrides paramarray partial private property protected public raiseevent readonly redim removehandler return sbyte select set shadows shared short single static step string structure sub synclock then throw to try trycast typeof uinteger ulong until ushort using when while with withevents writeonly xor yield");
const CSS = words("important media import supports keyframes from to and not only");
const GENERIC = words("if else for while do return function fn def class struct enum let const var import export from use match case switch break continue try catch finally throw new in of and or not async await yield pub mod impl trait type interface package local then end elif fi done");
const CONSTANTS = words("true false null nil None True False undefined NaN Infinity nullptr this self");

const comment = { block: "/\\*[\\s\\S]*?(?:\\*/|(?![\\s\\S]))", slash: "//[^\\n]*", hash: "#[^\\n]*", dash: "--[^\\n]*" };
const string = {
    dq: "\"(?:[^\"\\\\\\n]|\\\\.)*\"?",
    sq: "'(?:[^'\\\\\\n]|\\\\.)*'?",
    bt: "`(?:[^`\\\\]|\\\\[\\s\\S])*`?",
    triple: "\"\"\"[\\s\\S]*?(?:\"\"\"|(?![\\s\\S]))|'''[\\s\\S]*?(?:'''|(?![\\s\\S]))"
};
const number = "\\b(?:0[xX][\\da-fA-F_]+|0[bB][01_]+|0[oO][0-7_]+|\\d[\\d_]*(?:\\.\\d[\\d_]*)?(?:[eE][+-]?\\d+)?)(?:[a-zA-Z]\\w*)?\\b";
const word = "[A-Za-z_$][\\w$]*";

// [kind, source] in the order they're tried
const FAMILIES = {
    js: { keys: [JS], rules: [["comment", comment.block], ["comment", comment.slash], ["string", string.bt], ["string", string.dq], ["string", string.sq], ["number", number], ["meta", "@[A-Za-z_]\\w*"], ["word", word]] },
    qml: { keys: [JS, QML], rules: [["comment", comment.block], ["comment", comment.slash], ["string", string.bt], ["string", string.dq], ["string", string.sq], ["number", number], ["key", "\\b[a-z]\\w*(?:\\.[a-z]\\w*)*(?=\\s*:(?!:))"], ["word", word]] },
    py: { keys: [PY], rules: [["string", string.triple], ["comment", comment.hash], ["string", "[rbfu]{0,2}" + string.dq], ["string", "[rbfu]{0,2}" + string.sq], ["number", number], ["meta", "@[A-Za-z_][\\w.]*"], ["word", word]] },
    rust: { keys: [RUST], rules: [["comment", comment.block], ["comment", comment.slash], ["string", "b?" + string.dq], ["string", "b?'(?:[^'\\\\\\n]|\\\\.){1,8}'"], ["meta", "#!?\\[[^\\]\\n]*\\]?"], ["meta", "'[a-z_]\\w*\\b"], ["number", number], ["fn", word + "!(?=\\s*[(\\[{])"], ["word", word]] },
    go: { keys: [GO], rules: [["comment", comment.block], ["comment", comment.slash], ["string", string.bt], ["string", string.dq], ["string", string.sq], ["number", number], ["word", word]] },
    c: { keys: [C], rules: [["comment", comment.block], ["comment", comment.slash], ["meta", "^[ \\t]*#[ \\t]*\\w+"], ["string", string.dq], ["string", string.sq], ["number", number], ["word", word]] },
    java: { keys: [JAVA], rules: [["comment", comment.block], ["comment", comment.slash], ["string", string.triple], ["string", "@?\\$?" + string.dq], ["string", string.sq], ["number", number], ["meta", "@[A-Za-z_]\\w*"], ["word", word]] },
    lua: { keys: [LUA], rules: [["comment", "--\\[\\[[\\s\\S]*?(?:\\]\\]|(?![\\s\\S]))"], ["comment", comment.dash], ["string", "\\[\\[[\\s\\S]*?(?:\\]\\]|(?![\\s\\S]))"], ["string", string.dq], ["string", string.sq], ["number", number], ["key", "\\b[A-Za-z_]\\w*(?=\\s*=(?!=))"], ["word", word]] },
    nix: { keys: [NIX], rules: [["comment", comment.block], ["comment", comment.hash], ["string", "''[\\s\\S]*?(?:''(?!['$\\\\])|(?![\\s\\S]))"], ["string", string.dq], ["meta", "\\$\\{"], ["key", "\\b[A-Za-z_][\\w'-]*(?:\\.[A-Za-z_\"][\\w'\"-]*)*(?=\\s*=(?!=))"], ["string", "(?:\\.{0,2}|~)/[\\w./+-]+|<[\\w./+-]+>|https?://[^\\s;]+"], ["number", number], ["word", "[A-Za-z_][\\w'-]*"]] },
    sh: { keys: [SH], rules: [["comment", "(?:^|[ \\t])#[^\\n]*"], ["string", "'[^']*'?"], ["string", string.dq], ["meta", "\\$\\{[^}\\n]*\\}?|\\$\\(|\\$[A-Za-z_]\\w*|\\$[0-9@#?$!*-]"], ["key", "\\b[A-Za-z_]\\w*(?==)"], ["meta", "(?:^|[ \\t])--?[A-Za-z][\\w-]*"], ["number", "\\b\\d+\\b"], ["word", "[A-Za-z_][\\w.-]*"]] },
    sql: { keys: [SQL], fold: true, rules: [["comment", comment.block], ["comment", comment.dash], ["string", string.sq], ["key", string.dq], ["number", number], ["word", word]] },
    vb: { keys: [VB], fold: true, rules: [["comment", "'[^\\n]*"], ["string", "\\$?\"(?:[^\"\\n]|\"\")*\"?"], ["number", number], ["meta", "#[A-Za-z]\\w*"], ["word", word]] },
    json: { keys: [], rules: [["comment", comment.block], ["comment", comment.slash], ["key", string.dq + "(?=\\s*:)"], ["string", string.dq], ["number", "-?" + number], ["word", word]] },
    yaml: { keys: [], rules: [["comment", "(?:^|[ \\t])#[^\\n]*"], ["meta", "^---|^\\.\\.\\.|[&*][\\w-]+|!![\\w]+"], ["key", "^[ \\t]*(?:- +)?[^\\s:#'\"][^:#\\n]*?(?=:(?:\\s|(?![\\s\\S])))"], ["string", string.dq], ["string", string.sq], ["number", number], ["word", word]] },
    toml: { keys: [], rules: [["comment", comment.hash], ["meta", "^[ \\t]*\\[\\[?[^\\]\\n]*\\]\\]?"], ["string", string.triple], ["string", string.dq], ["string", string.sq], ["key", "^[ \\t]*[\\w.\"'-]+(?=\\s*=)"], ["number", number], ["word", word]] },
    html: { keys: [], rules: [["comment", "<!--[\\s\\S]*?(?:-->|(?![\\s\\S]))"], ["meta", "<!\\w[^>]*>?"], ["fn", "</?[A-Za-z][\\w:.-]*|/?>"], ["key", "\\b[A-Za-z_:][\\w:.-]*(?=\\s*=)"], ["string", string.dq], ["string", string.sq], ["meta", "&#?\\w+;"]] },
    css: { keys: [CSS], rules: [["comment", comment.block], ["string", string.dq], ["string", string.sq], ["key", "[A-Za-z-]+(?=\\s*:[^:{;]*[;}\\n])"], ["number", "#[\\da-fA-F]{3,8}\\b|-?\\b\\d+(?:\\.\\d+)?(?:%|[a-z]+)?\\b|-?\\.\\d+(?:%|[a-z]+)?"], ["meta", "@[\\w-]+|![\\w]+"], ["type", "[.#][A-Za-z_-][\\w-]*|::?[\\w-]+"], ["fn", "[\\w-]+(?=\\()"], ["word", "[A-Za-z_-][\\w-]*"]] },
    diff: { keys: [], rules: [["meta", "^(?:@@[^\\n]*|diff [^\\n]*|index [^\\n]*|\\+\\+\\+ [^\\n]*|--- [^\\n]*)"], ["add", "^\\+[^\\n]*"], ["del", "^-[^\\n]*"]] },
    generic: { keys: [GENERIC], rules: [["comment", comment.block], ["comment", comment.slash], ["string", string.dq], ["string", string.sq], ["string", string.bt], ["number", number], ["word", word]] }
};

const ALIASES = {
    js: "js", javascript: "js", jsx: "js", ts: "js", typescript: "js", tsx: "js", mjs: "js", cjs: "js", node: "js",
    qml: "qml",
    py: "py", python: "py", python3: "py", py3: "py",
    rs: "rust", rust: "rust",
    go: "go", golang: "go",
    c: "c", h: "c", cpp: "c", "c++": "c", cc: "c", cxx: "c", hpp: "c", hh: "c", objc: "c", glsl: "c", zig: "c",
    java: "java", kotlin: "java", kt: "java", kts: "java", scala: "java", cs: "java", csharp: "java", "c#": "java", swift: "java", dart: "java", groovy: "java",
    vb: "vb", vbnet: "vb", visualbasic: "vb",
    lua: "lua",
    nix: "nix",
    sh: "sh", bash: "sh", zsh: "sh", shell: "sh", fish: "sh", console: "sh", shellsession: "sh", ksh: "sh",
    sql: "sql", psql: "sql", postgres: "sql", mysql: "sql", sqlite: "sql",
    json: "json", jsonc: "json", json5: "json",
    yaml: "yaml", yml: "yaml",
    toml: "toml", ini: "toml", conf: "toml", cfg: "toml",
    html: "html", xml: "html", svg: "html", xhtml: "html", vue: "html",
    css: "css", scss: "css", sass: "css", less: "css",
    diff: "diff", patch: "diff",
    text: "plain", txt: "plain", plain: "plain", plaintext: "plain", output: "plain", log: "plain"
};

// one regular expression per family, made the first time it's asked for
const built = {};
function family(lang) {
    const name = ALIASES[String(lang || "").trim().split(/[\s{,]/)[0].toLowerCase()] || "generic";
    if (!built[name]) {
        const f = FAMILIES[name];
        built[name] = {
            keys: f.keys,
            fold: !!f.fold,
            kinds: f.rules.map(r => r[0]),
            re: new RegExp(f.rules.map(r => "(" + r[1] + ")").join("|"), "gm"),
            // groups inside the rules (Lua's long brackets) shift the count
            groups: f.rules.map(r => 1 + (new RegExp(r[1] + "|").exec("").length - 1))
        };
    }
    return built[name];
}

function esc(s) {
    return s.replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;").replace(/\t/g, "    ");
}

function paint(s, colour, italic) {
    if (!colour)
        return esc(s);
    return "<span style=\"color:" + colour + (italic ? ";font-style:italic" : "") + "\">" + esc(s) + "</span>";
}

function keyword(f, w) {
    const k = f.fold ? w.toLowerCase() : w;
    for (const set of f.keys)
        if (set[k] === true)
            return true;
    return false;
}

function html(code, lang, ink) {
    const name = String(lang || "").trim().split(/[\s{,]/)[0].toLowerCase();
    if (name === "" || ALIASES[name] === "plain")
        return "<div style=\"white-space:pre-wrap\">" + esc(code) + "</div>";
    const f = family(lang);
    const re = f.re;
    re.lastIndex = 0;
    let out = "";
    let at = 0;
    let m;
    while ((m = re.exec(code)) !== null) {
        if (m[0] === "") {
            re.lastIndex++;
            continue;
        }
        out += esc(code.slice(at, m.index));
        // which rule matched: walk the groups, skipping each rule's own
        let g = 1;
        let kind = "word";
        for (let i = 0; i < f.kinds.length; i++) {
            if (m[g] !== undefined) {
                kind = f.kinds[i];
                break;
            }
            g += f.groups[i];
        }
        const t = m[0];
        if (kind === "word") {
            const after = code.slice(re.lastIndex, re.lastIndex + 40);
            if (CONSTANTS[t] === true)
                out += paint(t, ink.number);
            else if (keyword(f, t))
                out += paint(t, ink.keyword);
            else if (/^\s*\(/.test(after))
                out += paint(t, ink.fn);
            else if (/^[A-Z][a-z0-9]\w*$/.test(t) || /^[A-Z]$/.test(t))
                out += paint(t, ink.type);
            else if (/^[A-Z][A-Z0-9_]{2,}$/.test(t))
                out += paint(t, ink.number);
            else
                out += esc(t);
        } else if (kind === "comment") {
            out += paint(t, ink.comment, true);
        } else {
            out += paint(t, ink[kind] || ink.text);
        }
        at = re.lastIndex;
    }
    out += esc(code.slice(at));
    return "<div style=\"white-space:pre-wrap\">" + out + "</div>";
}
