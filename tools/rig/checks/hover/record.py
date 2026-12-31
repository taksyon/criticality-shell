#!/usr/bin/env python3
# tools/rig/checks/hover/record.py
"""Record what the real language servers say of a word, for
check_editor_hover.py: answers.json beside this, which its stand-in server
(server.py) gives back, so that the checks need no server.

    record.py LANGUAGE [LANGUAGE...]        (of: python cpp java rust javascript qml nix lua go
                                            shellscript cmake csharp)

It asks the server as the editor does (LanguageClient's capabilities, the
settings of serversetup.cpp) and writes that language's answers anew. The
server is the one on PATH, for instance:

    nix shell nixpkgs#rust-analyzer nixpkgs#python3Packages.python-lsp-server \\
        nixpkgs#jdt-language-server -c tools/rig/checks/hover/record.py rust python java

It runs in a scratch folder with a home of its own. rust-analyzer needs a
rustc with its sources (rust-src) on PATH too (one of rustup's wants
RUSTUP_HOME and CARGO_HOME named, the home being a scratch one); qmlls its docs (--doc-dir,
or a build that has them) for the sentence it has of a type.
"""

import json
import os
import queue
import subprocess
import sys
import tempfile
import threading
import time

HERE = os.path.dirname(os.path.abspath(__file__))
ANSWERS = os.path.join(HERE, "answers.json")

# language: (file, its text, the words asked about: "word" where it is first
# in the text, or "word@before" for the first one after `before`)
SAMPLES = {
    "python": ("main.py", """import math
import os.path
from collections import OrderedDict

for i, x in enumerate(sorted([3, 1, 2])):
    print(len(str(x)), math.pi, math.sqrt(2.0))
s = "a b".split()
n = None
d = OrderedDict()
p = os.path.join("a", "b")
""", ["enumerate", "print", "len", "pi", "sqrt", "split", "None", "OrderedDict", "join", "math@len"]),
    "cpp": ("main.cpp", """#include <algorithm>
#include <climits>
#include <cmath>
#include <cstdio>
#include <string>
#include <vector>

constexpr int LIMIT = 40 + 2;

int main()
{
    std::vector<int> v{3, 1, 2};
    std::sort(v.begin(), v.end());
    v.push_back(INT_MAX);
    std::printf("%f\\n", std::sqrt(2.0) * M_PI);
    int *p = nullptr;
    return p ? 1 : LIMIT;
}
""", ["LIMIT", "vector@main", "sort@main", "push_back", "INT_MAX", "printf", "sqrt@printf", "M_PI", "nullptr", "return"]),
    "java": ("Main.java", """import java.util.ArrayList;
import java.util.List;

public class Main {
    public static void main(String[] args) {
        List<String> names = new ArrayList<>();
        names.add("x");
        System.out.println(Math.max(1, Integer.MAX_VALUE));
        double r = Math.PI * 2;
        synchronized (names) {
            return;
        }
    }
}
""", ["List@main", "add@new", "println", "max", "MAX_VALUE", "PI", "synchronized"]),
    "rust": ("src/main.rs", """use std::collections::HashMap;

const LIMIT: u32 = 42;

fn main() {
    let mut m: HashMap<String, i32> = HashMap::new();
    m.insert("a".to_string(), 1);
    let v: Vec<i32> = Vec::with_capacity(4);
    println!("{} {}", i32::MAX, std::f64::consts::PI);
    match v.len() {
        0 => drop(v),
        _ => {}
    }
    let _ = LIMIT;
}

#[derive(Debug)]
struct Point {
    x: i32,
}
""", ["HashMap@main", "insert", "with_capacity", "Vec", "println", "MAX", "PI", "match", "i32", "drop", "LIMIT", "derive"]),
    "javascript": ("main.js", """const xs = [3, 1, 2].map((x) => x * 2);
console.log(Math.max(...xs), Math.PI, JSON.stringify(xs));
const p = Promise.resolve(parseInt("4", 10));
let u = undefined;
if (typeof u === "string" && isNaN(NaN)) {
    throw new TypeError("x");
}
""", ["map", "log", "max", "PI", "stringify", "Promise", "parseInt", "undefined", "typeof", "NaN@isNaN", "throw"]),
    "qml": ("Main.qml", """import QtQuick
import QtQuick.Layouts

Rectangle {
    id: root

    property int count: 0

    width: 200
    color: Qt.rgba(1, 0, 0, 1)
    anchors.fill: parent

    Text {
        text: qsTr("hi") + Math.max(1, 2) + Math.PI
        horizontalAlignment: Text.AlignHCenter
        Layout.fillWidth: true
        // width and Math in a comment are only words
        onTextChanged: root.go()
    }
    Timer {
        interval: 1000
        onTriggered: console.log(JSON.stringify([1, 2].map(x => x)), root.width)
    }
    function go(): void {
        const n = parseInt("4", 10);
        const parts = "a b".split(" ");
        const seen = new Map();
        for (const x of parts)
            seen.set(x, n);
        if (typeof n === "number")
            throw new TypeError(undefined);
        parts.flat();
        root.forceActiveFocus();
    }
}
""", ["Rectangle", "width", "rgba", "fill", "Text", "Timer", "map"]),
    "nix": ("default.nix", """{ pkgs ? import <nixpkgs> { }, name, ... }:
let
  inherit (pkgs) lib;
  # with and let in a comment are only words
  on-if = lib.optional true "if";
in
assert name != null;
rec {
  greeting = ''
    let ${if on-if == [ ] then "a" else toString 2} in
  '';
  names = with lib; map (x: x.id or "none") on-if;
}
""", ["import", "let", "inherit", "true", "assert", "null", "rec", "if@greeting", "toString", "with@names", "map", "or@names"]),
    "lua": ("main.lua", """local t = { 3, 1, 2 }
--[[ while in a comment
is only a word ]]
for i, v in ipairs(t) do
  if v == nil then goto done end
  print(string.format("%d", v), [[repeat]])
end
::done::
local function f(self) return not self end
""", ["local", "for", "ipairs", "nil", "goto", "print", "format", "function", "return", "not"]),
    "go": ("main.go", """package main

import "fmt"

type Shape interface{ Area() float64 }

func main() {
	xs := make([]int, 0, 4)
	xs = append(xs, len(`defer in a raw string`))
	defer fmt.Println(xs, nil)
	ch := make(chan error, 1)
	go func() { ch <- nil }()
	select {
	case err := <-ch:
		fmt.Println(err)
	}
	for i := range xs {
		_ = i
	}
}
""", ["package", "interface", "float64", "func", "make", "append", "len", "defer@raw", "Println", "chan", "error", "go@error", "select", "range"]),
    "shellscript": ("main.sh", """#!/usr/bin/env bash
set -euo pipefail
# for and while in a comment are only words
for f in "$@"; do
  if [[ -f $f && $# -gt 1 ]]; then
    local_name=${IFS}
    echo if "is it $? or for" >&2
  fi
done
cat <<EOF
while in a heredoc
EOF
export PATH=/bin
case $1 in
  a) shift ;;
esac
""", ["set", "for@only words", "in@for f", "do", "if@do", "-f", "-gt", "IFS", "echo", "done", "export", "PATH", "case", "shift"]),
    "cmake": ("CMakeLists.txt", """cmake_minimum_required(VERSION 3.20)
project(probe LANGUAGES CXX)
# foreach in a comment is only a word
set(NAMES a b)
IF(NAMES AND NOT WIN32)
  foreach(n IN LISTS NAMES)
    message(STATUS "if ${n}")
  endforeach()
endif()
add_library(probe STATIC a.cpp)
target_link_libraries(probe PRIVATE m)
""", ["cmake_minimum_required", "project", "set", "IF", "AND", "WIN32", "foreach@IF", "message", "STATUS", "add_library", "PRIVATE"]),
    "csharp": ("Program.cs", """using System.Text;
using System.Collections.Generic;

namespace Probe;

// foreach and string in a comment are only words
public sealed record Reading(string Name, double Value);

public static class Program
{
    public static async Task Main(string[] args)
    {
        var list = new List<int> { 3, 1, 2 };
        list.Add(4);
        foreach (int n in list)
        {
            Console.WriteLine($"return {Math.Max(n, 1)} while");
        }
        StringBuilder text = new();
        text.AppendLine(@"C:\\if");
        await Task.Delay(10);
        string? none = null;
        Console.WriteLine(none ?? string.Join(", ", list));
        int select = list.Count;
    }
}
""", ["using", "namespace", "sealed", "record", "async", "Task@Main", "var", "List@new", "Add", "foreach@list", "Console", "WriteLine", "Max", "StringBuilder", "AppendLine", "await", "Delay", "null", "Join", "string@args", "Count"]),
    # (no server: the shell's own docs alone)
    "vb": ("Module1.vb", """Imports System.Text
Imports System.Collections.Generic

Module Module1
    ' For and Next in a comment are only words
    Sub Main(args As String())
        Dim list As New List(Of Integer) From {3, 1, 2}
        list.Add(4)
        For Each n As Integer In list
            Console.WriteLine($"While {Math.Max(n, 1)} End")
        Next
        Dim text As StringBuilder = New StringBuilder()
        text.AppendLine("say ""If"" twice")
        if list.Count > 2 AndAlso Not args Is Nothing Then
            MsgBox("Then" & vbCrLf & Mid("abc", 2))
        End If
        Dim total = CInt("4") + Integer.Parse("5")
    End Sub
End Module
""", []),
    "sql": ("main.sql", """-- select in a comment is only a word
SELECT o.id, count(*) AS n, coalesce(sum(o.total), 0)
FROM orders o
left join users u ON u.id = o.user_id
WHERE o.note <> 'from here' AND u.left IS NOT NULL
GROUP BY o.id;
""", ["SELECT", "count", "coalesce", "FROM", "left@orders", "IS", "GROUP"]),
}
PROJECT = {"rust": ("Cargo.toml", '[package]\nname = "probe"\nversion = "0.1.0"\nedition = "2021"\n'), "csharp": ("Probe.csproj", '<Project Sdk="Microsoft.NET.Sdk">\n  <PropertyGroup>\n    <OutputType>Exe</OutputType>\n    <TargetFramework>net11.0</TargetFramework>\n    <ImplicitUsings>enable</ImplicitUsings>\n    <Nullable>enable</Nullable>\n  </PropertyGroup>\n</Project>\n'),
           "go": ("go.mod", "module probe\n\ngo 1.24\n")}


def place(text, word):
    """Where a word of SAMPLES is in its text."""
    word, _, before = word.partition("@")
    at = text.index(before) if before else 0
    while True:
        at = text.index(word, at)
        ends = text[at - 1:at], text[at + len(word):at + len(word) + 1]
        if not any(c.isalnum() or c == "_" for c in ends):
            return at
        at += 1


def command(lang, home):
    """(argv, environment, initializationOptions, settings, s to wait)"""
    deno = {"enable": True, "lint": True}
    return {
        "python": (["pylsp"], {}, None, {}, 3),
        "cpp": (["clangd"], {}, None, {}, 5),
        "java": (["jdtls", "-data", os.path.join(home, "jdtls")], {"JAVA_TOOL_OPTIONS": "-Duser.home=" + home}, None, {}, 25),
        "rust": (["rust-analyzer"], {}, None, {}, 30),
        "javascript": (["deno", "lsp"], {"DENO_NO_UPDATE_CHECK": "1"}, deno, {"deno": deno}, 3),
        "qml": (["qmlls", "-E", "--no-cmake-calls"], {"QML_IMPORT_PATH": os.environ.get("NIXPKGS_QT6_QML_IMPORT_PATH", os.environ.get("QML_IMPORT_PATH", ""))}, None, {}, 3),
        "nix": (["nil"], {}, None, {}, 3),
        "lua": (["lua-language-server"], {}, None, {}, 8),
        "go": (["gopls"], {"GOFLAGS": "-mod=mod", "GOTOOLCHAIN": "local", "GOPROXY": "off", "GOTELEMETRY": "off"}, None, {}, 8),
        "shellscript": (["bash-language-server", "start"], {}, None, {}, 4),
        "csharp": (["csharp-ls"], {"DOTNET_CLI_TELEMETRY_OPTOUT": "1", "DOTNET_NOLOGO": "1"}, None, {}, 35),
        "cmake": (["neocmakelsp", "stdio"], {}, None, {}, 6),
    }[lang]


def record(lang, scratch):
    home, root = os.path.join(scratch, "home"), os.path.join(scratch, lang)
    name, text, words = SAMPLES[lang]
    path = os.path.join(root, name)
    os.makedirs(os.path.dirname(path), exist_ok=True)
    os.makedirs(home, exist_ok=True)
    for n, t in [(name, text)] + ([PROJECT[lang]] if lang in PROJECT else []):
        with open(os.path.join(root, n), "w") as f:
            f.write(t)
    argv, env, options, settings, wait = command(lang, home)
    p = subprocess.Popen(argv, cwd=root, stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.DEVNULL,
                         env=dict({"PATH": os.environ["PATH"], "HOME": home, "LANG": "C.UTF-8"},
                                  **{k: os.environ[k] for k in ("RUSTUP_HOME", "CARGO_HOME") if k in os.environ}, **env))
    said = queue.Queue()

    def read():
        while True:
            length = None
            while True:
                line = p.stdout.readline()
                if not line:
                    return said.put(None)
                if not line.strip():
                    break
                if line.lower().startswith(b"content-length"):
                    length = int(line.split(b":")[1])
            said.put(json.loads(p.stdout.read(length)))

    threading.Thread(target=read, daemon=True).start()

    def send(m):
        body = json.dumps(dict({"jsonrpc": "2.0"}, **m)).encode()
        p.stdin.write(b"Content-Length: %d\r\n\r\n" % len(body) + body)
        p.stdin.flush()

    def answer(want, limit):
        end = time.time() + limit
        while time.time() < end:
            try:
                m = said.get(timeout=max(0.01, end - time.time()))
            except queue.Empty:
                break
            if m is None:
                raise SystemExit(argv[0] + " ended")
            if "id" in m and "method" in m:
                result = None
                if m["method"] == "workspace/configuration":
                    result = [settings.get((i.get("section") or "").split(".")[0]) for i in m["params"]["items"]]
                send({"id": m["id"], "result": result})
            elif m.get("id") == want:
                return m
        return None

    uri = "file://" + root
    began = {"id": 1, "method": "initialize", "params": {
        "processId": os.getpid(), "clientInfo": {"name": "criticality-shell"}, "rootUri": uri, "rootPath": root,
        "workspaceFolders": [{"uri": uri, "name": lang}], "initializationOptions": options,
        "capabilities": {
            "general": {"positionEncodings": ["utf-16"]},
            "textDocument": {"synchronization": {"didSave": True}, "hover": {"contentFormat": ["markdown", "plaintext"]}, "publishDiagnostics": {}},
            "window": {"workDoneProgress": True}, "workspace": {"configuration": True, "workspaceFolders": True}}}}
    if options is None:
        del began["params"]["initializationOptions"]
    send(began)
    first = answer(1, 90)
    if not first:
        raise SystemExit(argv[0] + " did not start")
    info = first["result"].get("serverInfo") or {}
    send({"method": "initialized", "params": {}})
    doc = "file://" + path
    send({"method": "textDocument/didOpen", "params": {"textDocument": {"uri": doc, "languageId": lang, "version": 1, "text": text}}})
    # (it reads the project meanwhile; its own questions are answered)
    answer(-1, wait)
    out = {}
    for k, word in enumerate(words, 10):
        at = place(text, word)
        line = text.count("\n", 0, at)
        send({"id": k, "method": "textDocument/hover", "params": {"textDocument": {"uri": doc}, "position": {"line": line, "character": at - (text.rfind("\n", 0, at) + 1)}}})
        got = answer(k, 60) or {}
        result = got.get("result")
        out[word] = json.loads(json.dumps(result).replace(root, "/project").replace(home, "/home")) if result else None
    # (neocmakelsp is gone at shutdown, with no answer)
    try:
        send({"id": 9, "method": "shutdown"})
        answer(9, 5)
        send({"method": "exit"})
    except (SystemExit, BrokenPipeError):
        pass
    try:
        p.wait(5)
    except subprocess.TimeoutExpired:
        p.kill()
    if info.get("version", "").startswith("{"):
        # (gopls says all it was built from)
        info["version"] = json.loads(info["version"]).get("Version", "")
    return {"server": (info.get("name", os.path.basename(argv[0])) + " " + info.get("version", "").split(" (")[0]).strip().split(" linux")[0], "words": out}


def main():
    if len(sys.argv) < 2 or any(a not in SAMPLES or a in ("sql", "vb") for a in sys.argv[1:]):
        sys.exit(__doc__)
    answers = {}
    if os.path.exists(ANSWERS):
        with open(ANSWERS) as f:
            answers = json.load(f)
    with tempfile.TemporaryDirectory(prefix="hover-", ignore_cleanup_errors=True) as scratch:
        for lang in sys.argv[1:]:
            answers[lang] = record(lang, scratch)
            print(lang, answers[lang]["server"], {w: bool(a and a.get("contents")) for w, a in answers[lang]["words"].items()})
    with open(ANSWERS, "w") as f:
        json.dump(answers, f, indent=1, ensure_ascii=False, sort_keys=True)
        f.write("\n")


if __name__ == "__main__":
    main()
