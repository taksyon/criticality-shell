// plugin/src/hovertidy.h
// SPDX-License-Identifier: GPL-3.0-only
#pragma once

#include "worddocs.h"

#include <QString>

// What a language server says of a word, made ready for the editor's hover
// card: every server lays its answer out in its own way (clangd puts the
// signature last, under a heading and the parameters; rust-analyzer leads
// with the module's path in a block of its own; jdtls ends with where the
// words are from), and the card wants one: how the word is written, what it
// is, and in small print where that comes from.
namespace criticality {

struct Hover
{
    QString text;
    bool markdown = false;
    // where it is from, for the card's last line ("" not said)
    QString source;
};

// The signature first, rules and big headings out, the module or header to
// `source`, documentation marks (@param, @brief) as words, and what is over
// some 16,000 letters cut at a paragraph.
Hover tidyHover(const QString &text, bool markdown, const QString &languageId);

// The server's answer leaves something out (nothing at all, no signature, or
// a signature and no words): worth asking what else is known.
bool hoverLacks(const Hover &server);

// The server's words and the shell's own (worddocs.h) in one. The server
// knows what the name is here, so its words lead; the shell's fill what it
// leaves out: all of it where it says nothing, the prose where it gives a
// bare signature. QML's are the other way round (qmlls has a type's first
// sentence and no more), and so is a Python constant (`constant`: pylsp
// describes the type float for math.pi).
Hover mergeHover(const Hover &server, const WordDoc &words, const QString &languageId, bool constant);

} // namespace criticality
