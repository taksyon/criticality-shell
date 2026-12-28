// plugin/src/codefunctions.h
// SPDX-License-Identifier: GPL-3.0-only
#pragma once

#include <QList>
#include <QString>
#include <QStringView>

// Finds the names of functions and methods in a line of code: where one is
// defined, and where one is called. KSyntaxHighlighting's definitions leave
// them as plain text in many languages (C++, Python, Go, Rust, Nix), so
// CodeHighlighter colours what this finds over the parser's own colours.
//
// It reads one line and what the parser made of it, never the text around
// it, and passes over the line once with a bounded look ahead: the price of
// a line is its length, whatever the file is. So it goes by shape ("a name
// before a bracket"), not by meaning: `QString s(x)` counts as a call.
//
// Languages it has no rules for are left alone: prose and markup, those
// where a bracket is also an index (Fortran, MATLAB, BASIC), and those that
// call by writing the words side by side (Haskell, OCaml, Lisp), except Nix.
class CodeFunctions
{
public:
    struct Span {
        int offset;
        int length;
    };

    // the rules for a definition by its KSyntaxHighlighting name
    void setLanguage(const QString &definition);
    bool active() const { return m_rules != 0; }

    // Names the parser itself has under another style, though in this
    // language that style is a method's (Ruby's `list.each`).
    bool isMethodStyle(int textStyle) const;
    // Text outside the code that shares its file with it (the HTML around
    // a `<?php`) comes as plain text too, told apart by the format's name.
    bool isProse(const QString &formatName) const;

    // `styles` holds, for every character of the line, the parser's
    // Theme::TextStyle, 0 (Normal) for plain text, or Barred.
    static constexpr quint8 Barred = 0xff;
    void find(QStringView line, const QList<quint8> &styles, QList<Span> &out) const;

private:
    quint32 m_rules = 0;
    int m_over = 0; // a style beside Normal that a function's name may have
};
