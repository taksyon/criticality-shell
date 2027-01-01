// plugin/src/codehighlighter.h
// SPDX-License-Identifier: GPL-3.0-only
#pragma once

#include <QElapsedTimer>
#include <QHash>
#include <QSyntaxHighlighter>
#include <QTextCharFormat>
#include <QTextLayout>
#include <QTimer>
#include <QVariantMap>
#include <KSyntaxHighlighting/AbstractHighlighter>
#include <KSyntaxHighlighting/Repository>
#include <KSyntaxHighlighting/State>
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
// That same price is why a whole file is not coloured the way
// QSyntaxHighlighter does it, a block at a time with the layout told of
// each: 75 KB of Python took 12 ms to parse and colour and 620 ms for the
// layout to be told 1,600 times. Here the layout hears of a run of blocks
// once:
//  - a text set whole (a file read in) is coloured inside the document's
//    own change, for as far as a few milliseconds go, where the layout has
//    still to be made and so costs nothing more;
//  - what is left is coloured from the top in slices between frames, each
//    a few milliseconds with its one word to the layout; the blocks in view
//    (setView) come first, the parser read up to them without colouring;
//  - a change of styles or of language colours again in the same slices.
// `m_done` blocks from the top are coloured; QSyntaxHighlighter still
// colours an edit there as it is typed, inside the edit. An edit below
// them waits for the slices to reach it. A block left in another state
// than it had (a comment opened) has the blocks under it coloured again,
// in the edit while the time lasts and in slices after, until one ends as
// it did before.
class CodeHighlighter : public QSyntaxHighlighter, public KSyntaxHighlighting::AbstractHighlighter
{
    Q_OBJECT

public:
    explicit CodeHighlighter(QTextDocument *document);
    ~CodeHighlighter() override;
    // let go of the document, its colours taken off (before it is deleted)
    void detach();

    void setStyles(const QVariantMap &styles);
    // turn the syntax colours off (an invalid definition) and on
    void setSyntax(const KSyntaxHighlighting::Definition &definition);

    // blocks are still to be coloured
    bool pending() const { return m_pending; }
    // the blocks on show, to be coloured before the rest
    void setView(int first, int last);
    // colour what is pending now, however long it takes
    void finish();
    // Colour the whole document again: in slices, or all at once the way
    // QSyntaxHighlighter does it (what the slices are checked against).
    void recolour(bool atOnce = false);
    // the longest the colouring held the thread in one go, the time it took
    // in all and in how many goes, since the last recolour or text set whole
    QVariantMap times() const;

Q_SIGNALS:
    void pendingChanged();

protected:
    void highlightBlock(const QString &text) override;
    void applyFormat(int offset, int length, const KSyntaxHighlighting::Format &format) override;
    void applyFolding(int offset, int length, KSyntaxHighlighting::FoldingRegion region) override;

private:
    void beforeChange(int position, int removed, int added);
    void afterChange(int position, int removed, int added);
    void tick();
    void schedule();
    // colour from m_done down: until the time is out or `most` blocks have new colours
    void advance(qint64 ns, int most);
    bool viewFirst(qint64 ns);
    KSyntaxHighlighting::State parse(const QString &text, const KSyntaxHighlighting::State &before);
    void runs();
    bool colour(QTextBlock block);
    void dirty(const QTextBlock &block);
    KSyntaxHighlighting::State stateBefore(const QTextBlock &block) const;
    static bool store(QTextBlock block, const KSyntaxHighlighting::State &state);
    void lower(int block);
    void flush();
    void went(qint64 ns);

    QVariantMap m_styleMap;
    QHash<int, QTextCharFormat> m_styles;
    CodeFunctions m_functions;
    // the line being coloured: its text, the style of each character, the
    // names found and the formats they come to, kept so a line takes no
    // new memory
    QStringView m_text;
    QList<quint8> m_line;
    QList<CodeFunctions::Span> m_names;
    QList<QTextLayout::FormatRange> m_ranges;

    QTimer m_tick;
    QElapsedTimer m_clock;
    bool m_sliced = true;
    bool m_quiet = false;   // the parser read for its state alone
    bool m_editing = false; // inside the document's contentsChange
    bool m_pending = false;
    // blocks [0, m_done) are coloured; [0, m_scanned) have their state
    int m_done = 0;
    int m_scanned = 0;
    // While blocks are coloured again under a changed state: where the
    // colours are good again once a block ends as it did (m_resume), and
    // the first block that may be the one (m_firm: the ones before it were
    // edited since).
    int m_resume = 0;
    int m_firm = 0;
    // how many blocks there were before the edit, and the last block of it
    int m_blocks = 1;
    int m_editLast = 0;
    bool m_joined = false;
    int m_viewFirst = 0;
    int m_viewLast = -1;
    bool m_viewWanted = false;
    // blocks a slice takes: follows what the last ones cost
    int m_step = 64;
    // the positions whose formats changed, for the layout
    int m_dirtyFrom = -1;
    int m_dirtyTo = -1;
    int m_changed = 0;
    qint64 m_longest = 0;
    qint64 m_total = 0;
    int m_goes = 0;
    // The blocks a slice coloured out of sight that the TextEdit has not
    // been told of yet (tell), first to last; -1: none. Each word to it
    // makes it draw a frame, and this thread waits for the frame before
    // the next slice: told of every slice, a long file was coloured at the
    // frame rate, a few slices a second where frames are slow. The layout
    // is told of them slice by slice as before, but with its signals held
    // (m_quietFrom: its "draw it all again" is what asked for the frame),
    // and the TextEdit of all of them when they may be seen or are done:
    // as the view comes near them, before an edit, and at the end.
    void tell();
    int m_untoldFirst = -1;
    int m_untoldLast = -1;
    int m_quietFrom = -1;
    int m_quietTo = -1;
    bool m_defer = false; // in a slice: blocks out of sight are told later
    // from the end of one slice to the start of the next (tick)
    QElapsedTimer m_sinceTick;
};
