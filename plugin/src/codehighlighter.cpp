// plugin/src/codehighlighter.cpp
// SPDX-License-Identifier: GPL-3.0-only
#include "codehighlighter.h"

#include <QAbstractTextDocumentLayout>
#include <QColor>
#include <QSignalBlocker>
#include <QMetaEnum>
#include <QTextBlock>
#include <QTextDocument>
#include <limits>
#include <algorithm>
#include <utility>
#include <KSyntaxHighlighting/Definition>
#include <KSyntaxHighlighting/FoldingRegion>
#include <KSyntaxHighlighting/Format>
#include <KSyntaxHighlighting/Theme>

namespace criticality {
KSyntaxHighlighting::Repository &syntaxRepository()
{
    static KSyntaxHighlighting::Repository repository;
    return repository;
}
} // namespace criticality

namespace {

QColor colourOf(const QVariant &v)
{
    if (v.metaType().id() == QMetaType::QColor)
        return v.value<QColor>();
    if (v.metaType().id() == QMetaType::QString)
        return QColor::fromString(v.toString());
    return QColor();
}

// what a block was left in, kept on the block
struct BlockState : QTextBlockUserData {
    KSyntaxHighlighting::State state;
};

// inside the document's own change: the layout is told once whatever is coloured
constexpr qint64 EditNs = 8'000'000;
// a slice between frames, its word to the layout counted in
constexpr qint64 SliceNs = 6'000'000;
// and the longest one, where the time between two slices is long anyway
constexpr qint64 SliceMostNs = 150'000'000;
// the most blocks coloured ahead for the view
constexpr int ViewBlocks = 150;

} // namespace

CodeHighlighter::CodeHighlighter(QTextDocument *document) : QSyntaxHighlighter(static_cast<QObject *>(document))
{
    setTheme(criticality::syntaxRepository().defaultTheme(KSyntaxHighlighting::Repository::DarkTheme));
    m_tick.setSingleShot(true);
    m_tick.setInterval(0);
    connect(&m_tick, &QTimer::timeout, this, &CodeHighlighter::tick);
    if (!document)
        return;
    // (either side of QSyntaxHighlighter's own: the order they are connected in)
    m_blocks = document->blockCount();
    connect(document, &QTextDocument::contentsChange, this, &CodeHighlighter::beforeChange);
    setDocument(document);
    connect(document, &QTextDocument::contentsChange, this, &CodeHighlighter::afterChange);
    // QSyntaxHighlighter colours no edit until the whole pass it puts off
    // to the next turn of the loop has run: have it now, while it is over
    // nothing (no block is coloured yet, so highlightBlock passes them by)
    QMetaObject::invokeMethod(this, "_q_delayedRehighlight", Qt::DirectConnection);
    recolour();
}

CodeHighlighter::~CodeHighlighter()
{
    detach();
}

void CodeHighlighter::detach()
{
    m_tick.stop();
    // (before QSyntaxHighlighter takes the colours off, which the document
    // tells of as a change: nothing is to be coloured again in it)
    if (document())
        disconnect(document(), nullptr, this, nullptr);
    setDocument(nullptr);
    m_done = m_scanned = m_resume = m_firm = 0;
    schedule();
}

void CodeHighlighter::setStyles(const QVariantMap &styles)
{
    if (styles == m_styleMap)
        return;
    m_styleMap = styles;
    m_styles.clear();
    const QMetaEnum names = QMetaEnum::fromType<KSyntaxHighlighting::Theme::TextStyle>();
    for (auto it = styles.cbegin(); it != styles.cend(); ++it) {
        bool ok = false;
        const int style = names.keyToValue(it.key().toLatin1().constData(), &ok);
        // lower-case keys are the marks' colours (CodeMarks), not styles
        if (!ok || style == KSyntaxHighlighting::Theme::Normal)
            continue;
        const QVariant &v = it.value();
        QTextCharFormat format;
        QColor colour;
        if (v.metaType().id() == QMetaType::QVariantMap) {
            const QVariantMap m = v.toMap();
            colour = colourOf(m.value(QStringLiteral("colour"), m.value(QStringLiteral("color"))));
            if (m.value(QStringLiteral("bold")).toBool())
                format.setFontWeight(QFont::Bold);
            if (m.value(QStringLiteral("italic")).toBool())
                format.setFontItalic(true);
        } else {
            colour = colourOf(v);
        }
        if (colour.isValid())
            format.setForeground(colour);
        if (format.propertyCount() > 0)
            m_styles.insert(style, format);
    }
    recolour();
}

void CodeHighlighter::setSyntax(const KSyntaxHighlighting::Definition &definition)
{
    m_functions.setLanguage(definition.isValid() ? definition.name() : QString());
    if (definition == this->definition())
        return;
    setDefinition(definition);
    recolour();
}

void CodeHighlighter::setView(int first, int last)
{
    m_viewFirst = qMax(0, first);
    m_viewLast = qMin(last, m_viewFirst + ViewBlocks);
    // (what was coloured out of sight may be in it now)
    if (m_untoldFirst >= 0 && m_untoldFirst <= m_viewLast + ViewBlocks && m_untoldLast >= m_viewFirst - ViewBlocks)
        tell();
    // (not while blocks are coloured again after an edit: those slices
    // stop at the first block that ends as it did)
    m_viewWanted = m_pending && m_resume == 0 && m_viewFirst > m_done;
}

void CodeHighlighter::recolour(bool atOnce)
{
    m_done = m_scanned = m_resume = m_firm = 0;
    m_longest = m_total = 0;
    m_goes = 0;
    if (!document())
        return;
    if (atOnce) {
        m_tick.stop();
        m_sliced = false;
        QElapsedTimer clock;
        clock.start();
        rehighlight();
        went(clock.nsecsElapsed());
        m_sliced = true;
        m_done = m_scanned = document()->blockCount();
    }
    m_viewWanted = m_viewFirst > m_done;
    schedule();
}

void CodeHighlighter::finish()
{
    while (m_pending) {
        advance(std::numeric_limits<qint64>::max(), std::numeric_limits<int>::max());
        flush();
        schedule();
    }
}

QVariantMap CodeHighlighter::times() const
{
    return {{QStringLiteral("longestMs"), m_longest / 1e6},
            {QStringLiteral("totalMs"), m_total / 1e6},
            {QStringLiteral("goes"), m_goes}};
}

void CodeHighlighter::went(qint64 ns)
{
    m_longest = qMax(m_longest, ns);
    m_total += ns;
    ++m_goes;
}

void CodeHighlighter::schedule()
{
    const bool pending = document() && m_done < document()->blockCount();
    if (!pending) {
        m_resume = m_firm = 0;
        m_viewWanted = false;
        m_tick.stop();
        tell();
    } else if (!m_tick.isActive()) {
        m_tick.start(0);
    }
    if (pending == m_pending)
        return;
    m_pending = pending;
    Q_EMIT pendingChanged();
}

// ---- an edit ---------------------------------------------------------------

void CodeHighlighter::beforeChange(int position, int removed, int added)
{
    m_editing = true;
    m_joined = false;
    m_clock.start();
    const QTextDocument *doc = document();
    // the blocks not told of yet have moved with the edit, by as many as
    // it put in or took out: all they may be now are told
    if (m_untoldFirst >= 0) {
        const int by = doc->blockCount() - m_blocks;
        m_untoldFirst = qMax(0, qMin(m_untoldFirst, m_untoldFirst + by));
        m_untoldLast += qMax(0, by);
        tell();
    }
    // (a text set whole: nothing of the old one is left)
    if (position == 0 && added >= doc->characterCount() - 1) {
        m_done = m_scanned = m_resume = m_firm = 0;
        m_longest = m_total = 0;
        m_goes = 0;
        return;
    }
    // the blocks under the edit have moved by as many as it put in or took out
    const int first = doc->findBlock(position).blockNumber();
    const int delta = doc->blockCount() - m_blocks;
    const auto moved = [first, delta](int &at) {
        if (at > first)
            at = qMax(first, at + delta);
    };
    moved(m_done);
    moved(m_scanned);
    moved(m_resume);
    moved(m_firm);
    if (first >= m_done) {
        // not coloured yet: the slices take it, and no block under it is
        // known to be good
        m_resume = qMin(m_resume, first);
        m_scanned = qMin(m_scanned, qMax(first, m_done));
    }
    m_editLast = doc->findBlock(position + added).blockNumber();
    // Lines taken out or put in for others: the block the edit ends in is
    // not the one whose state was kept on it, so that it ends as "it" did
    // says nothing of the block under it.
    m_joined = removed > 0 && (delta != 0 || m_editLast > first);
}

void CodeHighlighter::afterChange(int position, int removed, int added)
{
    Q_UNUSED(position)
    Q_UNUSED(removed)
    m_editing = false;
    const QTextDocument *doc = document();
    m_blocks = doc->blockCount();
    // The layout hears of this change once, after it, whatever was coloured
    // in it. A text set whole has all of its layout to make anyway, so
    // colouring costs the parser's time alone; under an edit every block
    // coloured is one more to lay out again.
    const bool whole = position == 0 && added >= doc->characterCount() - 1;
    const qint64 left = EditNs - m_clock.nsecsElapsed();
    if (left > 0 && m_done < m_blocks)
        advance(left, whole ? std::numeric_limits<int>::max() : m_step);
    went(m_clock.nsecsElapsed());
    // (the document tells the layout of these itself)
    m_dirtyFrom = m_dirtyTo = -1;
    schedule();
}

void CodeHighlighter::lower(int block)
{
    if (block >= m_done)
        return;
    m_resume = qMax(m_resume, m_done);
    if (m_editing)
        m_firm = qMax(m_firm, m_editLast + 1);
    m_done = block;
    m_scanned = block;
    m_viewWanted = false;
}

void CodeHighlighter::highlightBlock(const QString &text)
{
    QTextBlock block = currentBlock();
    const int n = block.blockNumber();
    if (m_sliced) {
        // The blocks not reached yet are the slices' (QSyntaxHighlighter
        // takes the colours off a block passed by: it has none, or ones
        // that are about to be made again), and so is the rest of an edit
        // that takes too long, a long paste or a comment opened over a
        // long file.
        // (and nothing ahead of them is coloured but in an edit: the whole
        // pass QSyntaxHighlighter owes a new document is the slices' too)
        if (n > m_scanned || (m_editing ? m_clock.nsecsElapsed() > EditNs : n >= m_done)) {
            lower(n);
            // (passed by, whatever comes into it now: its state is not known)
            m_scanned = qMin(m_scanned, qMax(n, m_done));
            // Its colours are off now. If it is one of those still held
            // to be good while blocks above are coloured again, the slices
            // may not leap over it from a block above that ends as it did.
            if (n < m_resume)
                m_firm = qMax(m_firm, n + 1);
            return;
        }
    }
    const KSyntaxHighlighting::State after = parse(text, stateBefore(block));
    runs();
    for (const QTextLayout::FormatRange &r : std::as_const(m_ranges))
        setFormat(r.start, r.length, r.format);
    const bool changed = store(block, after) || (m_editing && m_joined && n == m_editLast);
    if (!m_sliced)
        return;
    if (n >= m_done) {
        // ahead of the slices, its state known: coloured as it is typed
        m_scanned = changed ? n + 1 : qMax(m_scanned, n + 1);
        if (n == m_done) {
            // (the next one: a text set whole is coloured so, block by block)
            ++m_done;
            if (m_done >= m_resume)
                m_resume = m_firm = 0;
        }
        return;
    }
    // left in another state: the next block is coloured again too (a
    // changed number is what QSyntaxHighlighter goes on for)
    if (changed && block.next().isValid())
        setCurrentBlockState(currentBlockState() == 1 ? 0 : 1);
}

// ---- the slices ------------------------------------------------------------

void CodeHighlighter::tick()
{
    if (!document())
        return;
    // What a slice leaves behind can cost far more than the slice: with
    // the view far down a long file the layout lays out again all that lies
    // between the blocks a slice changed and the view, before the next
    // frame, and a frame of a long file is slow to draw where there is no
    // graphics card. Slices of 6 ms then took most of a second each, a
    // minute and more for a file. So a slice is as long as a quarter of
    // the wait since the last one: the shell answers no slower for it, and
    // there are that many fewer waits.
    const qint64 slice = m_sinceTick.isValid() ? qBound(SliceNs, m_sinceTick.nsecsElapsed() / 4, SliceMostNs) : SliceNs;
    m_clock.start();
    m_changed = 0;
    // (half the slice to parse in: the layout takes the rest, and more of
    // it the deeper in the file)
    if (!viewFirst(slice / 2)) {
        m_defer = true;
        advance(slice / 2, int(qMin<qint64>(qint64(m_step) * slice / SliceNs, 1 << 20)));
        m_defer = false;
    }
    const int changed = m_changed;
    flush();
    const qint64 took = m_clock.nsecsElapsed();
    went(took);
    // as many blocks given new colours next time as would have filled the
    // slice (ones that keep theirs cost the layout nothing)
    if (changed >= 8)
        m_step = int(qBound<qint64>(qint64(8), changed * SliceNs / qMax<qint64>(took, 100'000), qint64(4096)));
    schedule();
    if (m_pending)
        m_sinceTick.start();
    else
        m_sinceTick.invalidate();
}

// The blocks in view, when the slices are not there yet: the parser is read
// up to them for its state alone (a tenth of a millisecond a KB), then they
// are coloured. True while it had something to do.
bool CodeHighlighter::viewFirst(qint64 ns)
{
    if (!m_viewWanted)
        return false;
    QTextDocument *doc = document();
    if (m_resume != 0 || m_viewFirst <= m_done || m_viewFirst >= doc->blockCount()) {
        m_viewWanted = false;
        return false;
    }
    m_scanned = qMax(m_scanned, m_done);
    QTextBlock block = doc->findBlockByNumber(m_scanned);
    m_quiet = true;
    while (block.isValid() && m_scanned < m_viewFirst && m_clock.nsecsElapsed() < ns) {
        m_line.clear();
        store(block, highlightLine(block.text(), stateBefore(block)));
        ++m_scanned;
        block = block.next();
    }
    m_quiet = false;
    if (m_scanned < m_viewFirst)
        return true;
    block = doc->findBlockByNumber(m_viewFirst);
    for (int n = m_viewFirst; block.isValid() && n <= m_viewLast; ++n, block = block.next()) {
        colour(block);
        m_scanned = qMax(m_scanned, n + 1);
    }
    m_viewWanted = false;
    return true;
}

void CodeHighlighter::advance(qint64 ns, int most)
{
    QTextDocument *doc = document();
    QElapsedTimer clock;
    clock.start();
    QTextBlock block = doc->findBlockByNumber(m_done);
    const int before = m_changed;
    for (int did = 0; block.isValid() && m_changed - before < most; ++did) {
        const bool changed = colour(block);
        const int n = m_done++;
        block = block.next();
        if (m_done < m_resume && !changed && n >= m_firm) {
            // it ends as it did: the blocks under it are as good as they were
            m_done = m_resume;
            block = doc->findBlockByNumber(m_done);
        }
        if (m_done >= m_resume)
            m_resume = m_firm = 0;
        // (the clock is not read for every block of a short one)
        if ((did & 7) == 7 && clock.nsecsElapsed() > ns)
            break;
    }
    m_scanned = qMax(m_scanned, m_done);
}

KSyntaxHighlighting::State CodeHighlighter::stateBefore(const QTextBlock &block) const
{
    const QTextBlock before = block.previous();
    if (before.isValid()) {
        if (const auto *data = static_cast<const BlockState *>(before.userData()))
            return data->state;
    }
    return KSyntaxHighlighting::State();
}

bool CodeHighlighter::store(QTextBlock block, const KSyntaxHighlighting::State &state)
{
    auto *data = static_cast<BlockState *>(block.userData());
    if (!data) {
        data = new BlockState;
        data->state = state;
        block.setUserData(data);
        return true;
    }
    if (data->state == state)
        return false;
    data->state = state;
    return true;
}

// One block coloured without QSyntaxHighlighter: its formats put on its
// layout, and the layout told later of all of them at once (flush). True if
// it was left in another state than it had.
bool CodeHighlighter::colour(QTextBlock block)
{
    QTextLayout *layout = block.layout();
    if (!definition().isValid()) {
        // syntax colours off: nothing to parse
        m_ranges.clear();
    } else {
        const KSyntaxHighlighting::State after = parse(block.text(), stateBefore(block));
        runs();
        const bool changed = store(block, after);
        // (a block with text still being composed in it keeps what it has:
        // the edit that ends the composing colours it)
        if (!layout->preeditAreaText().isEmpty() || layout->formats() == m_ranges)
            return changed;
        layout->setFormats(m_ranges);
        dirty(block);
        return changed;
    }
    if (layout->preeditAreaText().isEmpty() && !layout->formats().isEmpty()) {
        layout->clearFormats();
        dirty(block);
    }
    return false;
}

void CodeHighlighter::dirty(const QTextBlock &block)
{
    ++m_changed;
    // The TextEdit draws a block again only when it hears of a change of
    // the text (contentsChange, which this is not) or of that block from
    // the layout. Without this the block had its colours and went on being
    // drawn as it was: whatever the slices coloured stayed plain on screen.
    // A block a slice colours out of sight is told of later, with the
    // others (tell): every word to the TextEdit costs a frame, in which
    // it builds its picture of the whole text again.
    if (m_defer) {
        const int n = block.blockNumber();
        if (n < m_viewFirst - ViewBlocks || n > m_viewLast + ViewBlocks) {
            m_untoldFirst = m_untoldFirst < 0 ? n : qMin(m_untoldFirst, n);
            m_untoldLast = qMax(m_untoldLast, n);
            m_quietFrom = m_quietFrom < 0 ? block.position() : qMin(m_quietFrom, block.position());
            m_quietTo = qMax(m_quietTo, block.position() + block.length());
            return;
        }
    }
    m_dirtyFrom = m_dirtyFrom < 0 ? block.position() : qMin(m_dirtyFrom, block.position());
    m_dirtyTo = qMax(m_dirtyTo, block.position() + block.length());
    Q_EMIT document()->documentLayout()->updateBlock(block);
}

// The TextEdit told of every block coloured since the last time (one that
// kept its colours among them is drawn again for nothing, which is cheap).
void CodeHighlighter::tell()
{
    if (m_untoldFirst < 0 || !document())
        return;
    QTextDocument *doc = document();
    QAbstractTextDocumentLayout *layout = doc->documentLayout();
    QTextBlock block = doc->findBlockByNumber(m_untoldFirst);
    for (int n = m_untoldFirst; block.isValid() && n <= m_untoldLast; ++n, block = block.next())
        Q_EMIT layout->updateBlock(block);
    m_untoldFirst = m_untoldLast = -1;
}

void CodeHighlighter::flush()
{
    if (m_dirtyFrom >= 0 && document())
        document()->markContentsDirty(m_dirtyFrom, m_dirtyTo - m_dirtyFrom);
    m_dirtyFrom = m_dirtyTo = -1;
    // blocks out of sight: the layout takes their new formats in, and says
    // nothing (colours alone move no line; tell() has them drawn)
    if (m_quietFrom >= 0 && document()) {
        const QSignalBlocker hush(document()->documentLayout());
        document()->markContentsDirty(m_quietFrom, m_quietTo - m_quietFrom);
    }
    m_quietFrom = m_quietTo = -1;
}

// ---- a line ----------------------------------------------------------------

// The style of every character of a line into m_line, the names of
// functions over the parser's own.
KSyntaxHighlighting::State CodeHighlighter::parse(const QString &text, const KSyntaxHighlighting::State &before)
{
    m_text = text;
    m_line.fill(0, text.size());
    KSyntaxHighlighting::State after = highlightLine(text, before);
    if (m_functions.active() && m_styles.contains(KSyntaxHighlighting::Theme::Function)) {
        m_names.clear();
        m_functions.find(text, m_line, m_names);
        for (const CodeFunctions::Span &name : std::as_const(m_names)) {
            const qsizetype end = qMin<qsizetype>(m_line.size(), qsizetype(name.offset) + name.length);
            std::fill(m_line.begin() + qMin<qsizetype>(name.offset, end), m_line.begin() + end,
                      quint8(KSyntaxHighlighting::Theme::Function));
        }
    }
    return after;
}

// m_line as formats: a range for every run of characters of one format
void CodeHighlighter::runs()
{
    m_ranges.clear();
    const qsizetype size = m_line.size();
    for (qsizetype i = 0; i < size;) {
        const quint8 style = m_line.at(i);
        qsizetype j = i + 1;
        while (j < size && m_line.at(j) == style)
            ++j;
        const auto format = style == 0 || style == CodeFunctions::Barred ? m_styles.cend() : m_styles.constFind(style);
        if (format != m_styles.cend()) {
            if (!m_ranges.isEmpty() && m_ranges.constLast().start + m_ranges.constLast().length == i
                && m_ranges.constLast().format == format.value())
                m_ranges.last().length += int(j - i);
            else
                m_ranges.append({int(i), int(j - i), format.value()});
        }
        i = j;
    }
}

void CodeHighlighter::applyFormat(int offset, int length, const KSyntaxHighlighting::Format &format)
{
    if (m_quiet || length <= 0 || !format.isValid())
        return;
    int style = format.textStyle();
    quint8 mark = quint8(style);
    if (m_functions.isMethodStyle(style)) {
        mark = quint8(KSyntaxHighlighting::Theme::Function);
        // its dot comes with it
        if (length > 1 && offset < m_text.size() && m_text.at(offset) == u'.') {
            ++offset;
            --length;
        }
    } else if (style == KSyntaxHighlighting::Theme::Normal && m_functions.isProse(format.name())) {
        mark = CodeFunctions::Barred;
    }
    const qsizetype end = qMin<qsizetype>(m_line.size(), qsizetype(offset) + length);
    std::fill(m_line.begin() + qMin<qsizetype>(offset, end), m_line.begin() + end, mark);
}

void CodeHighlighter::applyFolding(int offset, int length, KSyntaxHighlighting::FoldingRegion region)
{
    // the editor folds nothing
    Q_UNUSED(offset)
    Q_UNUSED(length)
    Q_UNUSED(region)
}
