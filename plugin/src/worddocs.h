// plugin/src/worddocs.h
// SPDX-License-Identifier: GPL-3.0-only
#pragma once

#include <QString>
#include <QStringList>

// What the editor's hover card knows of a word by itself, for where a
// language server has nothing to say (a keyword, None, all of JavaScript
// and most of Qt inside QML) or there is no server.
//
// The words come from the tables in assets/docs (tools/gen-docs.py makes
// them, README.md there has the sources and licences): qml.tsv (Qt's own
// documentation of the QML types), js.tsv (JavaScript's built-ins), rust.tsv
// (Rust's keywords, primitive types and standard macros), dotnet.tsv (.NET's types and their
// members) and words.tsv (the keywords and
// constants of the rest: C, C++, C#, Java, Python, Visual Basic, Nix, Lua, Go,
// CMake, SQL and the shell). A table is read the first time a word asks for
// it and kept. What a Python name is, is not in them: python names it, and
// PythonDocs asks the python that is installed.
//
// Which word is meant is read from the text alone, a light scan of its
// tokens (comments, strings, templates and regular expressions stepped
// over), never from the project's other files:
//   - in QML, the object a name is written in (its type and what that
//     inherits), `anchors.fill` and `anchors { fill }`, handlers
//     (onTriggered: the signal; onWidthChanged: the property), attached
//     ones (Layout.fillWidth, Component.onCompleted), an id's object
//     (root.width), an enum's value (Text.AlignHCenter: the property that
//     takes it), and what the file itself declares;
//   - in JavaScript, in QML and out of it, the globals and their members
//     (Math.max) and the methods of a value whose type the text does not
//     say (xs.map): every built-in type that has one, each named;
//   - in Python, what the file's imports make of the name (np.x, a name
//     imported from a module), the builtins and a literal's methods;
//   - in the shell, whether a command begins there (`echo if` is only a
//     word), the variables ($?, IFS=) and what stands in a [ ] test;
//   - in C# and Visual Basic, .NET's types, and their members by the type
//     the text gives a variable;
//   - in CMake, the command a word is given to (message's STATUS);
//   - in Rust, the parts of a macro_rules! (its marks too: `$x:expr`,
//     `$( ),+`, `=>`), and the standard library's macros (println!).
// A name the text declares itself (a variable called `map`) is not taken
// for a built-in one.
namespace criticality {

struct WordQuery
{
    // the language server's id ("qml", "python")
    QString languageId;
    QString text;
    int pos = 0;
    // the folder the tables are in
    QString folder;
};

struct WordDoc
{
    // Markdown: how it is written in a fence, then what it is ("" nothing)
    QString text;
    // where that is from ("Qt 6.12 documentation, QtQuick")
    QString source;
    // for a member of a JavaScript built-in: "Array.flat", to be asked of
    // the QML engine, which has not all of them
    QStringList builtins;
    // the Python name to ask for ("math.pi", "builtins.len")
    QString python;
    // the place is in a comment or a string: nothing is meant by it
    bool prose = false;
};

// Any thread; a file read the first time, some ms for a long text.
WordDoc wordDoc(const WordQuery &query);

} // namespace criticality
