// plugin/src/codehighlighter.h
// SPDX-License-Identifier: GPL-3.0-only
#pragma once

#include <QHash>
#include <QTextCharFormat>
#include <QVariantMap>
#include <KSyntaxHighlighting/Repository>
#include <KSyntaxHighlighting/SyntaxHighlighter>
#include "codefunctions.h"

namespace criticality {
// The syntax definitions, read once per process (the first call pays for
// it) and shared by every buffer and CodeFiles.
KSyntaxHighlighting::Repository &syntaxRepository();
} // namespace criticality

// The editor's highlighter: KSyntaxHighlighting's parser, coloured from the
// shell's scheme instead of a KDE theme. Not a QML type: CodeDocument makes
// one on the document it is attached to.
//
// Every format the definition asks for is looked up by its text style
// ("Keyword", "String", "Comment", ... the names of Theme::TextStyle) in the
// styles map QML hands CodeDocument: a colour, or {colour, bold, italic}.
// Styles the map leaves out, and Normal text, keep the TextEdit's own colour.
//
// Function names the parser leaves plain are found line by line afterwards
// (CodeFunctions) and take the Function style's colour.
//
// Only syntax colours go through here. Faults and find matches are drawn by
// CodeMarks: a format change on one block makes the document layout redo
// every block after it (10 ms a block deep in a 4 MiB file), and the
// TextEdit draws a wavy underline straight.
//
// KSyntaxHighlighting carries a changed state (an opened comment) on to the
// following blocks through queued calls, so those recolour over the next
// turns of the event loop, not inside the edit.
class CodeHighlighter : public KSyntaxHighlighting::SyntaxHighlighter
{
    Q_OBJECT

public:
    explicit CodeHighlighter(QTextDocument *document);

    void setStyles(const QVariantMap &styles);
    // turn the syntax colours off (an invalid definition) and on
    void setSyntax(const KSyntaxHighlighting::Definition &definition);

protected:
    void highlightBlock(const QString &text) override;
    void applyFormat(int offset, int length, const KSyntaxHighlighting::Format &format) override;

private:
    QVariantMap m_styleMap;
    QHash<int, QTextCharFormat> m_styles;
    CodeFunctions m_functions;
    // the line being coloured: the style of each character, and the names
    // found, kept so a line takes no new memory
    QList<quint8> m_line;
    QList<CodeFunctions::Span> m_names;
};
