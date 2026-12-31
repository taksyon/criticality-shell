// plugin/src/codedocument.cpp
// SPDX-License-Identifier: GPL-3.0-only
#include "codedocument.h"
#include "codefiles.h"
#include "codehighlighter.h"
#include "lastcall.h"
#include "plainfile.h"

#include <QAbstractTextDocumentLayout>
#include <QCryptographicHash>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QJsonDocument>
#include <QJsonObject>
#include <QMimeDatabase>
#include <QSaveFile>
#include <QScopedValueRollback>
#include <QStringDecoder>
#include <QTextBlock>
#include <QTextCursor>
#include <QTextDocument>
#include <QTextLayout>
#include <algorithm>
#include <climits>
#include <vector>

namespace {

constexpr int MaxDrawnMatches = 10000;
constexpr qint64 SniffBytes = 64 * 1024;
constexpr int BackupDelayMs = 2000;
// a line diff gives up past this many differing lines and replaces the
// changed middle in one piece
constexpr int MaxDiffSteps = 1500;

bool isWordChar(QChar c)
{
    return c.isLetterOrNumber() || c == u'_';
}

int leadingWhitespace(const QString &s)
{
    int i = 0;
    while (i < s.size() && (s.at(i) == u' ' || s.at(i) == u'\t'))
        ++i;
    return i;
}

bool isBlank(const QString &s)
{
    return leadingWhitespace(s) == s.size();
}

QChar closerOf(QChar c)
{
    switch (c.unicode()) {
    case '{':
        return u'}';
    case '[':
        return u']';
    case '(':
        return u')';
    default:
        return QChar();
    }
}

// lines, each keeping its \n (the last one has none, and may be empty), so
// joining them gives the text back
QStringList splitLines(const QString &t)
{
    QStringList out;
    qsizetype start = 0;
    for (qsizetype i = 0; i < t.size(); ++i) {
        if (t.at(i) == u'\n') {
            out.append(t.mid(start, i - start + 1));
            start = i + 1;
        }
    }
    out.append(t.mid(start));
    return out;
}

struct Hunk
{
    int a1, a2, b1, b2; // old lines [a1, a2) become new lines [b1, b2)
};

// Myers' O(ND) diff over lines: the hunks that turn a into b
QList<Hunk> diffLines(const QStringList &a, const QStringList &b)
{
    QList<Hunk> hunks;
    const int n = a.size(), m = b.size();
    int pre = 0;
    while (pre < n && pre < m && a.at(pre) == b.at(pre))
        ++pre;
    int suf = 0;
    while (suf < n - pre && suf < m - pre && a.at(n - 1 - suf) == b.at(m - 1 - suf))
        ++suf;
    const int N = n - pre - suf, M = m - pre - suf;
    if (N == 0 && M == 0)
        return hunks;
    if (N == 0 || M == 0) {
        hunks.append({pre, pre + N, pre, pre + M});
        return hunks;
    }
    std::vector<size_t> ha(N), hb(M);
    for (int i = 0; i < N; ++i)
        ha[i] = qHash(a.at(pre + i));
    for (int j = 0; j < M; ++j)
        hb[j] = qHash(b.at(pre + j));
    auto same = [&](int x, int y) { return ha[x] == hb[y] && a.at(pre + x) == b.at(pre + y); };

    const int max = N + M;
    const int limit = std::min(max, MaxDiffSteps);
    const int off = max + 1;
    std::vector<int> v(2 * max + 3, 0);
    std::vector<std::vector<int>> trace;
    int found = -1;
    for (int d = 0; d <= limit && found < 0; ++d) {
        for (int k = -d; k <= d; k += 2) {
            int x = (k == -d || (k != d && v[off + k - 1] < v[off + k + 1])) ? v[off + k + 1] : v[off + k - 1] + 1;
            int y = x - k;
            while (x < N && y < M && same(x, y))
                ++x, ++y;
            v[off + k] = x;
            if (x >= N && y >= M) {
                found = d;
                break;
            }
        }
        trace.emplace_back(v.begin() + off - d, v.begin() + off + d + 1);
    }
    if (found < 0) {
        hunks.append({pre, pre + N, pre, pre + M});
        return hunks;
    }
    struct Run
    {
        int x, y, len;
    };
    std::vector<Run> runs;
    int x = N, y = M;
    for (int d = found; d > 0; --d) {
        const std::vector<int> &prev = trace[d - 1];
        auto at = [&](int k) { return prev[k + d - 1]; };
        const int k = x - y;
        const bool down = k == -d || (k != d && at(k - 1) < at(k + 1));
        const int prevK = down ? k + 1 : k - 1;
        const int prevX = at(prevK);
        const int prevY = prevX - prevK;
        const int startX = down ? prevX : prevX + 1;
        const int startY = startX - k;
        if (x > startX)
            runs.push_back({startX, startY, x - startX});
        x = prevX;
        y = prevY;
    }
    if (x > 0)
        runs.push_back({0, 0, x});
    std::reverse(runs.begin(), runs.end());
    int pa = 0, pb = 0;
    for (const Run &r : runs) {
        if (r.x > pa || r.y > pb)
            hunks.append({pre + pa, pre + r.x, pre + pb, pre + r.y});
        pa = r.x + r.len;
        pb = r.y + r.len;
    }
    if (pa < N || pb < M)
        hunks.append({pre + pa, pre + N, pre + pb, pre + M});
    return hunks;
}

// where the cursor at (line, col) of the old lines lands in a changed hunk
// [a1, a2) -> [b1, b2): after as many non-blank characters, counted from the
// hunk's start, as preceded it; and when it sat right before a non-blank
// character, before that character's twin. A formatter that only moves
// whitespace (re-indents, splits or joins lines) so keeps the cursor on its
// token. Returns {line, column} in the new lines.
std::pair<int, int> mapInHunk(const QStringList &a, int line, int col, const QStringList &b, int b1, int b2, int a1)
{
    auto len = [](const QString &s) { return int(s.endsWith(u'\n') ? s.size() - 1 : s.size()); };
    int seen = 0;
    for (int l = a1; l < line; ++l) {
        const QString &s = a.at(l);
        for (int i = 0; i < len(s); ++i)
            seen += s.at(i).isSpace() ? 0 : 1;
    }
    const QString &here = a.at(line);
    for (int i = 0; i < col && i < len(here); ++i)
        seen += here.at(i).isSpace() ? 0 : 1;
    const bool onToken = col < len(here) && !here.at(col).isSpace();

    if (seen == 0 && !onToken) {
        // in blank space before the hunk's first token: the same line of the
        // hunk, at its indentation
        const int nl = b1 + std::min(line - a1, b2 - b1 - 1);
        return {nl, col == 0 ? 0 : std::min(leadingWhitespace(b.at(nl)), len(b.at(nl)))};
    }
    int count = 0;
    for (int l = b1; l < b2; ++l) {
        const QString &s = b.at(l);
        for (int i = 0; i < len(s); ++i) {
            if (s.at(i).isSpace())
                continue;
            if (onToken && count == seen)
                return {l, i};
            ++count;
            if (!onToken && count == seen)
                return {l, i + 1};
        }
    }
    // past the hunk's last token: the end of its last line
    return {b2 - 1, len(b.at(b2 - 1))};
}

// [pos, pos + length) of a document as it is stored (a block's end is
// U+2029, which insertText() makes a block of again)
QString rawRange(QTextDocument *doc, int pos, int length)
{
    if (length <= 0)
        return QString();
    QTextCursor c(doc);
    c.setPosition(pos);
    c.setPosition(pos + length, QTextCursor::KeepAnchor);
    return c.selectedText();
}

// A change made in `from` (QTextDocument's contentsChange: `removed`
// characters at `position` became `added`) put into `to`, whose text was
// the same before it. Only what really differs is replaced, the ends both
// spans share left alone, so a cursor in a span a format or a replace-all
// barely touched stays where it was. QTextDocument's counts can take in
// the last block's end; when what is left of both texts is not the same
// length, the whole of them is compared instead.
//
// typed: the change was typed in a second view (by its TextEdit, not one of
// CodeDocument's own edit blocks) and goes onto the original's undo stack. Text in with nothing taken out, or one code point out, is
// then made as the TextEdit makes a key's (no edit block), so Qt merges a
// run of typing into one undo step just as it does in the original's own
// pane; anything else (a replaced selection, a line break, a cut) is one
// step of its own, as there.
void carryChange(QTextDocument *to, QTextDocument *from, int position, int removed, int added, bool typed)
{
    const int toEnd = to->characterCount() - 1;
    const int fromEnd = from->characterCount() - 1;
    int pos = std::clamp(position, 0, std::min(toEnd, fromEnd));
    removed = std::clamp(removed, 0, toEnd - pos);
    added = std::clamp(added, 0, fromEnd - pos);
    if (toEnd - removed != fromEnd - added) {
        pos = 0;
        removed = toEnd;
        added = fromEnd;
    }
    const QString was = rawRange(to, pos, removed);
    const QString now = rawRange(from, pos, added);
    const qsizetype most = std::min(was.size(), now.size());
    qsizetype head = 0;
    while (head < most && was.at(head) == now.at(head))
        ++head;
    qsizetype tail = 0;
    while (tail < most - head && was.at(was.size() - 1 - tail) == now.at(now.size() - 1 - tail))
        ++tail;
    if (head == was.size() && head == now.size())
        return;
    const int start = pos + int(head);
    const int end = pos + int(was.size() - tail);
    const QString in = now.mid(head, now.size() - head - tail);
    QTextCursor c(to);
    if (typed && start == end) {
        // (insertText() makes its own edit block for a line break)
        c.setPosition(start);
        c.insertText(in);
        return;
    }
    if (typed && in.isEmpty() && (end - start == 1 || (end - start == 2 && was.at(head).isHighSurrogate()))) {
        // one code point out, as Backspace takes it
        c.setPosition(end);
        c.deletePreviousChar();
        return;
    }
    // (the cursor where the change starts: an edit block begun anywhere else
    // puts a cursor move of its own on the undo stack)
    c.setPosition(end);
    c.setPosition(start, QTextCursor::KeepAnchor);
    c.beginEditBlock();
    if (c.hasSelection())
        c.removeSelectedText();
    if (!in.isEmpty())
        c.insertText(in);
    c.endEditBlock();
}

} // namespace

CodeDocument::CodeDocument(QObject *parent) : QObject(parent)
{
    m_dropUndo.setSingleShot(true);
    m_dropUndo.setInterval(0);
    connect(&m_dropUndo, &QTimer::timeout, this, [this] {
        if (m_doc && m_original)
            m_doc->clearUndoRedoStacks();
    });
    m_diskTimer.setSingleShot(true);
    m_diskTimer.setInterval(150);
    connect(&m_diskTimer, &QTimer::timeout, this, &CodeDocument::checkDisk);
    m_backupTimer.setSingleShot(true);
    m_backupTimer.setInterval(BackupDelayMs);
    connect(&m_backupTimer, &QTimer::timeout, this, &CodeDocument::writeBackup);
    m_weighTimer.setSingleShot(true);
    m_weighTimer.setInterval(500);
    connect(&m_weighTimer, &QTimer::timeout, this, &CodeDocument::weigh);
    m_findTimer.setSingleShot(true);
    m_findTimer.setInterval(120);
    connect(&m_findTimer, &QTimer::timeout, this, &CodeDocument::recomputeMatches);
    connect(&m_watcher, &QFileSystemWatcher::fileChanged, this, [this] { m_diskTimer.start(); });
    connect(&m_watcher, &QFileSystemWatcher::directoryChanged, this, [this] { m_diskTimer.start(); });
    // told to go inside the two seconds, it still leaves a copy (while the
    // TextEdit's document is still there to read)
    connect(LastCall::bell(), &LastCall::called, this, &CodeDocument::settle);
}

CodeDocument::~CodeDocument()
{
    // destroyed inside the two seconds: still leave a copy
    if (m_backupTimer.isActive())
        writeBackup();
    if (m_hl) {
        m_hl->detach();
        delete m_hl;
    }
}

// ---- attaching ------------------------------------------------------------

void CodeDocument::setTextDocument(QQuickTextDocument *d)
{
    if (d == m_quick)
        return;
    if (m_doc)
        disconnect(m_doc, nullptr, this, nullptr);
    if (m_hl) {
        m_hl->detach();
        delete m_hl;
    }
    m_quick = d;
    m_doc = d ? d->textDocument() : nullptr;
    if (m_doc) {
        m_hl = new CodeHighlighter(m_doc);
        connect(m_hl, &CodeHighlighter::pendingChanged, this, &CodeDocument::colouringChanged);
        // (queued: the text is where it will be shown once the edit is over)
        connect(m_hl, &CodeHighlighter::pendingChanged, this, &CodeDocument::tellView, Qt::QueuedConnection);
        m_hl->setStyles(m_styles);
        m_hl->setSyntax(m_highlighting ? m_definition : KSyntaxHighlighting::Definition());
        m_seenRevision = m_doc->revision();
        connect(m_doc, &QTextDocument::contentsChange, this, &CodeDocument::onContentsChange);
        connect(m_doc, &QTextDocument::modificationChanged, this, [this](bool modified) {
            Q_EMIT modifiedChanged();
            if (!modified && !m_loading) {
                m_backupTimer.stop();
                removeBackup();
            }
        });
        connect(m_doc, &QTextDocument::blockCountChanged, this, &CodeDocument::lineCountChanged);
        connect(m_doc, &QObject::destroyed, this, [this] {
            m_doc = nullptr;
            Q_EMIT textDocumentChanged();
        });
        if (m_hasPending) {
            // load() ran before the TextEdit was attached
            m_loading = true;
            m_doc->setPlainText(m_pending);
            m_doc->setModified(m_recovered);
            m_loading = false;
            m_pending.clear();
            m_hasPending = false;
            detectIndentation();
        }
    }
    attachOriginal();
    weigh();
    Q_EMIT textDocumentChanged();
    Q_EMIT modifiedChanged();
    Q_EMIT lineCountChanged();
}

// ---- a second view of a file ----------------------------------------------

void CodeDocument::setOriginal(CodeDocument *o)
{
    // (a view of a view would carry each change round in a circle)
    if (o == m_original || o == this || (o && o->m_original))
        return;
    if (m_original)
        disconnect(m_original, nullptr, this, nullptr);
    m_original = o;
    if (o) {
        connect(o, &CodeDocument::contentsChange, this, &CodeDocument::followOriginal);
        // its TextEdit's document came (or went)
        connect(o, &CodeDocument::textDocumentChanged, this, &CodeDocument::attachOriginal);
        connect(o, &CodeDocument::pathChanged, this, [this] {
            m_path = m_original->m_path;
            Q_EMIT pathChanged();
        });
        connect(o, &CodeDocument::languageChanged, this, &CodeDocument::copyLanguage);
        connect(o, &CodeDocument::highlightingChanged, this, &CodeDocument::copyLanguage);
        connect(o, &CodeDocument::indentChanged, this, &CodeDocument::detectIndentation);
        connect(o, &CodeDocument::diagnosticsChanged, this, [this] { setDiagnostics(m_original->diagnostics()); });
        // what is the file's is read from the original (the getters)
        connect(o, &CodeDocument::statusChanged, this, &CodeDocument::statusChanged);
        connect(o, &CodeDocument::modifiedChanged, this, &CodeDocument::modifiedChanged);
        connect(o, &CodeDocument::readOnlyChanged, this, &CodeDocument::readOnlyChanged);
        connect(o, &CodeDocument::changedOnDiskChanged, this, &CodeDocument::changedOnDiskChanged);
        connect(o, &CodeDocument::missingChanged, this, &CodeDocument::missingChanged);
        connect(o, &CodeDocument::recoveredChanged, this, &CodeDocument::recoveredChanged);
        connect(o, &CodeDocument::formatChanged, this, &CodeDocument::formatChanged);
        connect(o, &CodeDocument::reloaded, this, &CodeDocument::reloaded);
        connect(o, &QObject::destroyed, this, [this] {
            Q_EMIT statusChanged();
            Q_EMIT modifiedChanged();
            Q_EMIT originalChanged();
        });
        m_backupTimer.stop();
        m_path = o->m_path;
        Q_EMIT pathChanged();
        copyLanguage();
        detectIndentation();
        setDiagnostics(o->diagnostics());
        attachOriginal();
    }
    Q_EMIT originalChanged();
    Q_EMIT statusChanged();
    Q_EMIT modifiedChanged();
    Q_EMIT readOnlyChanged();
    Q_EMIT changedOnDiskChanged();
    Q_EMIT missingChanged();
    Q_EMIT recoveredChanged();
    Q_EMIT formatChanged();
}

void CodeDocument::attachOriginal()
{
    if (!m_doc || !m_original || !m_original->m_doc)
        return;
    const QString t = m_original->text();
    if (text() != t) {
        m_syncing = true;
        m_doc->setPlainText(t);
        m_syncing = false;
    }
    m_doc->clearUndoRedoStacks();
}

void CodeDocument::followOriginal(int position, int removed, int added)
{
    // (the original telling of a change carried out to it from here)
    if (m_forwarding || !m_doc || !m_original || !m_original->m_doc)
        return;
    m_syncing = true;
    carryChange(m_doc, m_original->m_doc, position, removed, added, false);
    m_syncing = false;
}

void CodeDocument::copyLanguage()
{
    if (!m_original)
        return;
    if (m_definition != m_original->m_definition) {
        m_definition = m_original->m_definition;
        Q_EMIT languageChanged();
    }
    m_size = m_original->m_size;
    updateHighlighting(m_size);
}

void CodeDocument::onContentsChange(int position, int removed, int added)
{
    // a highlighter pass reports its blocks as changed too: only a new
    // revision is an edit
    if (!m_doc || m_doc->revision() == m_seenRevision)
        return;
    m_seenRevision = m_doc->revision();
    ++m_revision;
    Q_EMIT revisionChanged();
    Q_EMIT contentsChange(position, removed, added);
    // (much at once before the next frame draws it; typing as it rests)
    if (added > 1000)
        weigh();
    else
        m_weighTimer.start();
    if (!m_find.pattern().isEmpty())
        m_findTimer.start();
    if (m_original) {
        // typed here: into the original, onto its undo stack as typing in
        // its own pane would go (the recovery copy is its to keep)
        // (a change one of this class's own edit blocks made, as every Vim
        // edit is, stays one step there, as it is in the original's pane)
        if (!m_syncing && m_original->m_doc) {
            m_forwarding = true;
            carryChange(m_original->m_doc, m_doc, position, removed, added, !m_ownEdit);
            m_forwarding = false;
        }
        m_dropUndo.start();
        return;
    }
    if (!m_loading && !m_backupDir.isEmpty() && !m_path.isEmpty())
        m_backupTimer.start();
}

// ---- simple properties ----------------------------------------------------

QString CodeDocument::name() const
{
    return m_path.isEmpty() ? QString() : QFileInfo(m_path).fileName();
}

QString CodeDocument::directory() const
{
    return m_path.isEmpty() ? QString() : QFileInfo(m_path).absolutePath();
}

bool CodeDocument::modified() const
{
    if (m_original)
        return m_original->modified();
    return m_doc && m_doc->isModified();
}

QString CodeDocument::languageId() const
{
    return CodeFiles::languageIdFor(language());
}

QString CodeDocument::commentMarker() const
{
    return m_definition.isValid() ? m_definition.singleLineCommentMarker() : QString();
}

// Whether any DenseLines lines running (more than a window shows) hold more
// than DenseLetters: code has some 4,000 there.
void CodeDocument::weigh()
{
    constexpr int DenseLines = 100;
    constexpr int DenseLetters = 20000;
    m_weighTimer.stop();
    bool dense = false;
    if (m_doc && m_doc->characterCount() > DenseLetters) {
        qint64 held = 0;
        int lines = 0;
        QTextBlock first = m_doc->begin();
        for (QTextBlock last = first; last.isValid() && !dense; last = last.next()) {
            held += last.length();
            if (++lines > DenseLines) {
                held -= first.length();
                first = first.next();
                --lines;
            }
            dense = held > DenseLetters;
        }
    }
    if (dense == m_dense)
        return;
    m_dense = dense;
    Q_EMIT denseChanged();
}

int CodeDocument::lineCount() const
{
    return m_doc ? m_doc->blockCount() : 0;
}

void CodeDocument::setHighlight(bool v)
{
    if (v == m_highlight)
        return;
    m_highlight = v;
    Q_EMIT highlightChanged();
    updateHighlighting(m_size);
}

QVariantMap CodeDocument::styles() const
{
    return m_styles;
}

void CodeDocument::setStyles(const QVariantMap &v)
{
    if (v == m_styles)
        return;
    m_styles = v;
    if (m_hl)
        m_hl->setStyles(v);
    m_markColours.clear();
    for (auto it = v.cbegin(); it != v.cend(); ++it) {
        // the lower-case keys: the marks' colours
        if (it.key().isEmpty() || !it.key().at(0).isLower())
            continue;
        QColor c;
        if (it.value().metaType().id() == QMetaType::QColor)
            c = it.value().value<QColor>();
        else
            c = QColor::fromString(it.value().toString());
        if (c.isValid())
            m_markColours.insert(it.key(), c);
    }
    Q_EMIT stylesChanged();
    Q_EMIT marksChanged();
}

void CodeDocument::setTabWidth(int v)
{
    v = std::clamp(v, 1, 16);
    if (v == m_tabWidth)
        return;
    m_tabWidth = v;
    detectIndentation();
}

void CodeDocument::setInsertSpaces(bool v)
{
    if (v == m_insertSpaces)
        return;
    m_insertSpaces = v;
    detectIndentation();
}

void CodeDocument::setDetectIndent(bool v)
{
    if (v == m_detectIndent)
        return;
    m_detectIndent = v;
    detectIndentation();
}

void CodeDocument::setMaxBytes(qint64 v)
{
    if (v == m_maxBytes)
        return;
    m_maxBytes = v;
    Q_EMIT limitsChanged();
}

void CodeDocument::setHighlightBytes(qint64 v)
{
    if (v == m_highlightBytes)
        return;
    m_highlightBytes = v;
    Q_EMIT limitsChanged();
    updateHighlighting(m_size);
}

void CodeDocument::setBackupDir(const QString &v)
{
    if (v == m_backupDir)
        return;
    m_backupDir = v;
    Q_EMIT backupDirChanged();
    if (!m_original && modified() && !m_backupDir.isEmpty())
        m_backupTimer.start();
}

void CodeDocument::setDiagnostics(const QVariantList &v)
{
    m_diagnostics = v;
    m_faults.clear();
    m_faultLines.clear();
    m_faults.reserve(v.size());
    for (const QVariant &item : v) {
        const QVariantMap m = item.toMap();
        Fault f;
        f.line = m.value(QStringLiteral("line")).toInt();
        f.column = m.value(QStringLiteral("column")).toInt();
        f.endLine = m.value(QStringLiteral("endLine"), f.line).toInt();
        f.endColumn = m.value(QStringLiteral("endColumn"), f.column).toInt();
        f.severity = m.value(QStringLiteral("severity"), 1).toInt();
        f.severity = std::clamp(f.severity, 1, 4);
        if (f.endLine < f.line)
            f.endLine = f.line;
        m_faults.append(f);
        // a fault over a huge range marks its first lines only
        const int last = std::min(f.endLine, f.line + 200);
        for (int line = f.line; line <= last; ++line)
            m_faultLines[line].append(int(m_faults.size()) - 1);
    }
    Q_EMIT diagnosticsChanged();
    Q_EMIT marksChanged();
}

int CodeDocument::faultAt(int line) const
{
    const auto it = m_faultLines.constFind(line);
    if (it == m_faultLines.cend())
        return 0;
    int worst = 5;
    for (int i : it.value())
        worst = std::min(worst, m_faults.at(i).severity);
    return worst;
}

QList<int> CodeDocument::faultsOn(int line) const
{
    return m_faultLines.value(line);
}

bool CodeDocument::colouring() const
{
    return m_hl && m_hl->pending();
}

void CodeDocument::setViewTop(qreal v)
{
    if (qFuzzyCompare(v + 1, m_viewTop + 1))
        return;
    m_viewTop = v;
    Q_EMIT viewChanged();
    tellView();
}

void CodeDocument::setViewHeight(qreal v)
{
    if (qFuzzyCompare(v + 1, m_viewHeight + 1))
        return;
    m_viewHeight = v;
    Q_EMIT viewChanged();
    tellView();
}

// The blocks on show, for the highlighter: only while it has blocks left
// (the layout is asked where they are).
void CodeDocument::tellView()
{
    if (!m_doc || !m_hl || !m_hl->pending() || m_viewHeight <= 0)
        return;
    const QAbstractTextDocumentLayout *layout = m_doc->documentLayout();
    const int first = layout->hitTest(QPointF(1, qMax<qreal>(0, m_viewTop)), Qt::FuzzyHit);
    const int last = layout->hitTest(QPointF(1, qMax<qreal>(0, m_viewTop + m_viewHeight)), Qt::FuzzyHit);
    if (first < 0)
        return;
    m_hl->setView(m_doc->findBlock(first).blockNumber(),
                  last < 0 ? m_doc->blockCount() - 1 : m_doc->findBlock(last).blockNumber());
}

QString CodeDocument::coloursDigest() const
{
    if (!m_doc)
        return QString();
    // by character, so two ways of cutting the same colours into ranges
    // come to the same word
    QCryptographicHash hash(QCryptographicHash::Sha1);
    QList<quint32> line;
    for (QTextBlock block = m_doc->begin(); block.isValid(); block = block.next()) {
        line.fill(0, block.length());
        for (const QTextLayout::FormatRange &r : block.layout()->formats()) {
            const quint32 mark = (r.format.hasProperty(QTextFormat::ForegroundBrush) ? r.format.foreground().color().rgba() : 0)
                                 ^ (r.format.fontWeight() >= QFont::Bold ? 0x1000000u : 0u) ^ (r.format.fontItalic() ? 0x2000000u : 0u);
            for (int i = qMax(0, r.start); i < r.start + r.length && i < line.size(); ++i)
                line[i] = mark | 0x4000000u;
        }
        hash.addData(QByteArrayView(reinterpret_cast<const char *>(line.constData()), line.size() * qsizetype(sizeof(quint32))));
    }
    return QString::fromLatin1(hash.result().toHex().left(16));
}

void CodeDocument::recolour(bool atOnce)
{
    if (m_hl)
        m_hl->recolour(atOnce);
}

QVariantMap CodeDocument::colourTimes() const
{
    return m_hl ? m_hl->times() : QVariantMap();
}

QVariantList CodeDocument::formatsOf(int line) const
{
    QVariantList out;
    if (!m_doc)
        return out;
    const QTextBlock block = m_doc->findBlockByNumber(line);
    if (!block.isValid() || !block.layout())
        return out;
    for (const QTextLayout::FormatRange &r : block.layout()->formats()) {
        const QTextCharFormat &f = r.format;
        const auto style = f.underlineStyle();
        out.append(QVariantMap{
            {QStringLiteral("start"), r.start},
            {QStringLiteral("length"), r.length},
            {QStringLiteral("colour"), f.hasProperty(QTextFormat::ForegroundBrush) ? f.foreground().color().name(QColor::HexArgb) : QString()},
            {QStringLiteral("background"), f.hasProperty(QTextFormat::BackgroundBrush) ? f.background().color().name(QColor::HexArgb) : QString()},
            {QStringLiteral("underline"), style == QTextCharFormat::WaveUnderline ? QStringLiteral("wave")
                                          : style == QTextCharFormat::NoUnderline ? QString()
                                                                                  : QStringLiteral("single")},
            {QStringLiteral("underlineColour"), f.underlineColor().isValid() ? f.underlineColor().name(QColor::HexArgb) : QString()},
            {QStringLiteral("bold"), f.fontWeight() >= QFont::Bold},
        });
    }
    return out;
}

void CodeDocument::setStatus(const QString &status, const QString &error)
{
    if (status == m_status && error == m_error)
        return;
    m_status = status;
    m_error = error;
    Q_EMIT statusChanged();
}

void CodeDocument::setReadOnly(bool v)
{
    if (v == m_readOnly)
        return;
    m_readOnly = v;
    Q_EMIT readOnlyChanged();
}

void CodeDocument::setChangedOnDisk(bool v)
{
    if (v == m_changedOnDisk)
        return;
    m_changedOnDisk = v;
    Q_EMIT changedOnDiskChanged();
}

void CodeDocument::setMissing(bool v)
{
    if (v == m_missing)
        return;
    m_missing = v;
    Q_EMIT missingChanged();
}

void CodeDocument::setRecovered(bool v)
{
    if (v == m_recovered)
        return;
    m_recovered = v;
    Q_EMIT recoveredChanged();
}

void CodeDocument::updateLanguage(qint64 size)
{
    const QString name = CodeFiles::definitionFor(m_path);
    const KSyntaxHighlighting::Definition def =
        name.isEmpty() ? KSyntaxHighlighting::Definition()
                       : criticality::syntaxRepository().definitionForName(name);
    if (def != m_definition) {
        m_definition = def;
        Q_EMIT languageChanged();
    }
    updateHighlighting(size);
}

void CodeDocument::updateHighlighting(qint64 size)
{
    const bool on = m_highlight && m_definition.isValid() && (m_highlightBytes <= 0 || size <= m_highlightBytes);
    if (m_hl)
        m_hl->setSyntax(on ? m_definition : KSyntaxHighlighting::Definition());
    if (on == m_highlighting)
        return;
    m_highlighting = on;
    Q_EMIT highlightingChanged();
}

// ---- reading and writing --------------------------------------------------

CodeDocument::Decoded CodeDocument::decode(const QByteArray &raw) const
{
    Decoded out;
    QByteArrayView bytes(raw);
    if (bytes.startsWith("\xEF\xBB\xBF")) {
        out.bom = true;
        bytes = bytes.sliced(3);
    }
    if (bytes.first(std::min<qsizetype>(bytes.size(), SniffBytes)).contains('\0')) {
        out.error = QStringLiteral("binary");
        return out;
    }
    QStringDecoder utf8(QStringDecoder::Utf8, QStringDecoder::Flag::Stateless);
    out.text = utf8.decode(bytes);
    if (utf8.hasError()) {
        const QMimeType mime =
            QMimeDatabase().mimeTypeForFileNameAndData(m_path, raw.first(std::min<qsizetype>(raw.size(), SniffBytes)));
        if (out.bom || !mime.inherits(QStringLiteral("text/plain"))) {
            out.error = QStringLiteral("binary");
            out.text.clear();
            return out;
        }
        out.latin1 = true;
        out.text = QString::fromLatin1(bytes);
    }
    // CRLF when most line breaks are; the document folds \r\n either way
    const qsizetype lf = out.text.count(u'\n');
    const qsizetype crlf = out.text.count(QStringLiteral("\r\n"));
    out.crlf = crlf > 0 && crlf * 2 >= lf;
    if (crlf > 0)
        out.text.replace(QStringLiteral("\r\n"), QStringLiteral("\n"));
    return out;
}

QByteArray CodeDocument::encode()
{
    QString t = text();
    if (m_crlf)
        t.replace(u'\n', QStringLiteral("\r\n"));
    if (m_latin1) {
        const bool fits = std::all_of(t.cbegin(), t.cend(), [](QChar c) { return c.unicode() < 0x100; });
        if (!fits) {
            // a character Latin-1 can't hold: the file becomes UTF-8
            m_latin1 = false;
            Q_EMIT formatChanged();
        }
    }
    QByteArray out = m_latin1 ? t.toLatin1() : t.toUtf8();
    if (m_bom)
        out.prepend("\xEF\xBB\xBF");
    return out;
}

CodeDocument::Stamp CodeDocument::stampOf(const QByteArray &bytes) const
{
    Stamp s;
    const QFileInfo info(m_path);
    s.size = bytes.size();
    s.modified = info.lastModified();
    s.hash = QCryptographicHash::hash(bytes, QCryptographicHash::Sha1);
    return s;
}

void CodeDocument::refuse(const QString &why)
{
    // unsaved edits are never thrown away by a load that failed: they stay
    // on screen to be copied out
    m_loading = true;
    if (m_doc && !m_doc->isModified()) {
        m_doc->setPlainText(QString());
        m_doc->setModified(false);
    }
    m_loading = false;
    m_pending.clear();
    m_hasPending = false;
    m_size = 0;
    m_stamp = Stamp();
    setStatus(QStringLiteral("refused"), why);
}

bool CodeDocument::load(const QString &path)
{
    if (m_original)
        return false;
    m_diskTimer.stop();
    m_backupTimer.stop();
    if (!m_watcher.files().isEmpty())
        m_watcher.removePaths(m_watcher.files());
    if (!m_watcher.directories().isEmpty())
        m_watcher.removePaths(m_watcher.directories());

    const QString abs = path.isEmpty() ? QString() : QFileInfo(path).absoluteFilePath();
    if (abs != m_path) {
        m_path = abs;
        Q_EMIT pathChanged();
    }
    setChangedOnDisk(false);
    setMissing(false);
    setRecovered(false);

    const QFileInfo info(m_path);
    updateLanguage(info.size());
    if (m_path.isEmpty() || !info.exists()) {
        refuse(QStringLiteral("missing"));
        return false;
    }
    setReadOnly(!QFileInfo(info.canonicalFilePath()).isWritable());
    if (info.isDir()) {
        refuse(QStringLiteral("unreadable"));
        return false;
    }
    if (m_maxBytes > 0 && info.size() > m_maxBytes) {
        refuse(QStringLiteral("large"));
        return false;
    }
    // (only a regular file, and no more than the cap: a device or a pipe
    // says size 0, and a file can grow after the look above)
    QByteArray bytes;
    switch (criticality::readPlainFile(m_path, m_maxBytes, &bytes)) {
    case criticality::PlainRead::Ok:
        break;
    case criticality::PlainRead::Special:
        refuse(QStringLiteral("special"));
        return false;
    case criticality::PlainRead::Large:
        refuse(QStringLiteral("large"));
        return false;
    case criticality::PlainRead::Missing:
        refuse(QStringLiteral("missing"));
        return false;
    case criticality::PlainRead::Unreadable:
        refuse(QStringLiteral("unreadable"));
        return false;
    }
    const Decoded d = decode(bytes);
    if (!d.error.isEmpty()) {
        refuse(d.error);
        return false;
    }
    m_bom = d.bom;
    m_crlf = d.crlf;
    m_latin1 = d.latin1;
    Q_EMIT formatChanged();
    m_stamp = stampOf(bytes);
    m_size = bytes.size();
    updateHighlighting(m_size);

    QString copy;
    bool behind = false;
    m_base = m_stamp.hash;
    const bool recovered = readBackup(&m_stamp, &copy, &behind) && copy != d.text;

    m_loading = true;
    if (m_doc) {
        m_doc->setPlainText(recovered ? copy : d.text);
        m_doc->setModified(recovered);
    } else {
        m_pending = recovered ? copy : d.text;
        m_hasPending = true;
    }
    m_loading = false;
    if (!recovered)
        removeBackup();
    setRecovered(recovered);
    if (recovered && behind)
        m_base.clear();
    // (the edits are of what the file held before: asked about, as it would
    // have been had it changed under the open buffer)
    setChangedOnDisk(recovered && behind);
    detectIndentation();
    setStatus(QStringLiteral("ready"), QString());
    watch();
    return true;
}

void CodeDocument::reloadFrom(const QByteArray &bytes)
{
    if (tooBig(bytes.size())) {
        flagTooBig();
        return;
    }
    const Decoded d = decode(bytes);
    if (!d.error.isEmpty()) {
        Q_EMIT failed(tr("%1 can't be read back: it is no longer text").arg(name()));
        return;
    }
    m_bom = d.bom;
    m_crlf = d.crlf;
    m_latin1 = d.latin1;
    Q_EMIT formatChanged();
    m_stamp = stampOf(bytes);
    m_size = bytes.size();
    updateHighlighting(m_size);
    if (m_doc) {
        // through a diff, so the reload is one undo step and the cursor stays
        applyLines(d.text, -1, nullptr);
        m_doc->setModified(false);
    }
    m_base = m_stamp.hash;
    m_backupTimer.stop();
    removeBackup();
    setChangedOnDisk(false);
    setMissing(false);
    setRecovered(false);
    setReadOnly(!QFileInfo(QFileInfo(m_path).canonicalFilePath()).isWritable());
    Q_EMIT reloaded();
}

bool CodeDocument::reload()
{
    if (m_original)
        return m_original->reload();
    if (m_path.isEmpty())
        return false;
    QFile file(m_path);
    if (!file.exists()) {
        setMissing(true);
        Q_EMIT failed(tr("%1 is gone").arg(name()));
        return false;
    }
    if (m_status != QLatin1String("ready"))
        return load(m_path);
    QByteArray bytes;
    const criticality::PlainRead r = criticality::readPlainFile(m_path, m_maxBytes, &bytes);
    if (r == criticality::PlainRead::Large) {
        Q_EMIT failed(tr("%1 has grown too big to open").arg(name()));
        return false;
    }
    if (r == criticality::PlainRead::Special) {
        Q_EMIT failed(tr("%1 is no longer a plain file").arg(name()));
        return false;
    }
    if (r != criticality::PlainRead::Ok) {
        Q_EMIT failed(tr("%1 can't be read").arg(name()));
        return false;
    }
    reloadFrom(bytes);
    watch();
    return true;
}

bool CodeDocument::writeTo(const QString &path, bool inPlace)
{
    if (path.isEmpty() || !m_doc) {
        Q_EMIT failed(tr("Nowhere to save to"));
        return false;
    }
    const QFileInfo link(path);
    // a link is written through to its target; a dangling one creates it
    QString target = link.exists() ? link.canonicalFilePath() : link.absoluteFilePath();
    if (!link.exists() && link.isSymLink())
        target = link.symLinkTarget();
    const QFileInfo info(target);
    if (info.exists() && !info.isWritable()) {
        setReadOnly(true);
        Q_EMIT failed(tr("%1 is read only").arg(link.fileName()));
        return false;
    }
    const bool existed = info.exists();
    const QFile::Permissions mode = existed ? QFile::permissions(target) : QFile::Permissions();
    const QByteArray bytes = encode();
    QSaveFile out(target);
    // a writable file in a folder we can't create files in: write it in
    // place. Only this document's own file: a write that fails half way
    // leaves the rest of that here to save again, and another file, saved
    // over, would be gone
    out.setDirectWriteFallback(inPlace);
    if (!out.open(QIODevice::WriteOnly) || out.write(bytes) != bytes.size() || !out.commit()) {
        Q_EMIT failed(tr("Couldn't save %1: %2").arg(link.fileName(), out.errorString()));
        return false;
    }
    if (existed && QFile::permissions(target) != mode)
        QFile::setPermissions(target, mode);
    m_stamp = stampOf(bytes);
    m_base = m_stamp.hash;
    m_size = bytes.size();
    updateHighlighting(m_size);
    m_backupTimer.stop();
    m_doc->setModified(false);
    removeBackup();
    setChangedOnDisk(false);
    setMissing(false);
    setRecovered(false);
    setReadOnly(false);
    return true;
}

bool CodeDocument::save()
{
    if (m_original)
        return m_original->save();
    if (m_status == QLatin1String("refused")) {
        Q_EMIT failed(tr("%1 isn't open").arg(name()));
        return false;
    }
    if (m_path.isEmpty()) {
        Q_EMIT failed(tr("Save as: this buffer has no file yet"));
        return false;
    }
    // a new file (create()): made where it is to go, not over another
    if (m_status == QLatin1String("empty"))
        return saveAs(m_path, false);
    if (m_readOnly && QFileInfo::exists(m_path)) {
        Q_EMIT failed(tr("%1 is read only").arg(name()));
        return false;
    }
    // changed elsewhere and no watch event said so (a network mount, the
    // inotify watches used up, inside the debounce): ask, don't overwrite.
    // Once the question is up (changedOnDisk), a save answers it.
    if (m_status == QLatin1String("ready") && !m_changedOnDisk && diskDiffers()) {
        setChangedOnDisk(true);
        Q_EMIT failed(tr("%1 changed on disk: reload it, or keep yours and save again").arg(name()));
        return false;
    }
    if (!writeTo(m_path, true))
        return false;
    watch();
    Q_EMIT saved(m_path);
    return true;
}

bool CodeDocument::saveAs(const QString &path, bool overwrite)
{
    if (m_original)
        return m_original->saveAs(path, overwrite);
    if (path.isEmpty() || !m_doc || m_status == QLatin1String("refused"))
        return false;
    const QString abs = QFileInfo(path).absoluteFilePath();
    const QFileInfo info(abs);
    if (info.isDir()) {
        Q_EMIT failed(tr("%1 is a folder").arg(info.fileName()));
        return false;
    }
    // (a new file isn't on disk yet: one there now is someone else's)
    if (info.exists() && !overwrite && (abs != m_path || m_status == QLatin1String("empty"))) {
        Q_EMIT failed(tr("%1 already exists").arg(info.fileName()));
        return false;
    }
    const QString old = m_path;
    m_path = abs;
    if (!writeTo(abs, abs == old)) {
        // the old name's recovery copy stays until something is written
        m_path = old;
        return false;
    }
    // written: the old name's recovery copy goes (the new name has none)
    if (abs != old) {
        const QString oldCopy = backupPathFor(old);
        if (!oldCopy.isEmpty())
            QFile::remove(oldCopy);
        Q_EMIT pathChanged();
    }
    updateLanguage(m_size);
    setStatus(QStringLiteral("ready"), QString());
    watch();
    Q_EMIT saved(m_path);
    return true;
}

void CodeDocument::keepMine()
{
    if (m_original) {
        m_original->keepMine();
        return;
    }
    // what is on disk now is what the next save overwrites: stop flagging it
    const QFileInfo info(m_path);
    if (tooBig(info.size())) {
        m_stamp.size = info.size();
        m_stamp.modified = info.lastModified();
        m_stamp.hash.clear();
    } else {
        QByteArray bytes;
        if (criticality::readPlainFile(m_path, m_maxBytes, &bytes) == criticality::PlainRead::Ok)
            m_stamp = stampOf(bytes);
    }
    m_base = m_stamp.hash;
    setChangedOnDisk(false);
    // (answered: a copy from before the answer would have it asked again)
    if (modified()) {
        m_backupTimer.stop();
        writeBackup();
    }
}

void CodeDocument::discardRecovery()
{
    if (m_original) {
        m_original->discardRecovery();
        return;
    }
    m_backupTimer.stop();
    removeBackup();
    if (!m_recovered)
        return;
    setRecovered(false);
    if (m_status == QLatin1String("empty")) {
        // a new file, not on disk yet: back to empty
        m_loading = true;
        if (m_doc) {
            m_doc->setPlainText(QString());
            m_doc->setModified(false);
        }
        m_loading = false;
        return;
    }
    QByteArray bytes;
    if (criticality::readPlainFile(m_path, m_maxBytes, &bytes) == criticality::PlainRead::Ok)
        reloadFrom(bytes);
}

void CodeDocument::keepRecovered()
{
    if (m_original) {
        m_original->keepRecovered();
        return;
    }
    setRecovered(false);
}

// ---- the file on disk -----------------------------------------------------

void CodeDocument::watch()
{
    if (m_path.isEmpty())
        return;
    const QFileInfo info(m_path);
    const QString dir = info.absolutePath();
    if (!m_watcher.directories().contains(dir))
        m_watcher.addPath(dir);
    // an atomic save replaces the file: watch the new one
    if (info.exists()) {
        m_watcher.removePath(m_path);
        m_watcher.addPath(m_path);
    }
}

void CodeDocument::checkDisk()
{
    if (m_path.isEmpty() || m_status != QLatin1String("ready"))
        return;
    const QFileInfo info(m_path);
    if (!info.exists()) {
        setMissing(true);
        return;
    }
    const bool wasMissing = m_missing;
    setMissing(false);
    if (!m_watcher.files().contains(m_path))
        m_watcher.addPath(m_path);
    setReadOnly(!QFileInfo(info.canonicalFilePath()).isWritable());
    if (!wasMissing && info.size() == m_stamp.size && info.lastModified() == m_stamp.modified)
        return;
    // grown past maxBytes: not read (on the GUI thread) or put in
    if (tooBig(info.size())) {
        flagTooBig();
        return;
    }
    QByteArray bytes;
    const criticality::PlainRead r = criticality::readPlainFile(m_path, m_maxBytes, &bytes);
    if (r == criticality::PlainRead::Large) {
        flagTooBig();
        return;
    }
    if (r != criticality::PlainRead::Ok)
        return;
    const QByteArray hash = QCryptographicHash::hash(bytes, QCryptographicHash::Sha1);
    if (hash == m_stamp.hash) {
        // touched, or our own save coming back: nothing new
        m_stamp.modified = info.lastModified();
        return;
    }
    if (!modified())
        reloadFrom(bytes);
    else
        setChangedOnDisk(true);
}

bool CodeDocument::tooBig(qint64 size) const
{
    return m_maxBytes > 0 && size > m_maxBytes;
}

void CodeDocument::flagTooBig()
{
    // said once, until the question is answered
    if (m_changedOnDisk)
        return;
    setChangedOnDisk(true);
    Q_EMIT failed(tr("%1 changed on disk and is now too big to read back").arg(name()));
}

bool CodeDocument::diskDiffers()
{
    const QFileInfo info(m_path);
    if (!info.exists())
        return false;
    if (info.size() == m_stamp.size && info.lastModified() == m_stamp.modified)
        return false;
    if (tooBig(info.size()) || m_stamp.hash.isEmpty())
        return true;
    QByteArray bytes;
    const criticality::PlainRead r = criticality::readPlainFile(m_path, m_maxBytes, &bytes);
    if (r == criticality::PlainRead::Large)
        return true;
    if (r != criticality::PlainRead::Ok)
        return false;
    if (QCryptographicHash::hash(bytes, QCryptographicHash::Sha1) != m_stamp.hash)
        return true;
    // touched only
    m_stamp.modified = info.lastModified();
    return false;
}

bool CodeDocument::create(const QString &path)
{
    if (m_original || path.isEmpty() || QFileInfo::exists(path))
        return false;
    m_diskTimer.stop();
    m_backupTimer.stop();
    if (!m_watcher.files().isEmpty())
        m_watcher.removePaths(m_watcher.files());
    if (!m_watcher.directories().isEmpty())
        m_watcher.removePaths(m_watcher.directories());
    const QString abs = QFileInfo(path).absoluteFilePath();
    if (abs != m_path) {
        m_path = abs;
        Q_EMIT pathChanged();
    }
    setChangedOnDisk(false);
    setMissing(false);
    setReadOnly(false);
    m_bom = false;
    m_crlf = false;
    m_latin1 = false;
    Q_EMIT formatChanged();
    m_stamp = Stamp();
    m_base.clear();
    m_size = 0;
    updateLanguage(0);

    // edits typed into it before a restart
    QString copy;
    const bool recovered = readBackup(nullptr, &copy, nullptr) && !copy.isEmpty();
    m_loading = true;
    if (m_doc) {
        m_doc->setPlainText(recovered ? copy : QString());
        m_doc->setModified(recovered);
    } else {
        m_pending = recovered ? copy : QString();
        m_hasPending = true;
    }
    m_loading = false;
    setRecovered(recovered);
    if (recovered)
        detectIndentation();
    setStatus(QStringLiteral("empty"), QString());
    return true;
}

bool CodeDocument::moved(const QString &path)
{
    const QString abs = path.isEmpty() ? QString() : QFileInfo(path).absoluteFilePath();
    if (m_original || abs.isEmpty() || abs == m_path || !QFileInfo::exists(abs))
        return false;
    const QString oldCopy = backupPath();
    m_diskTimer.stop();
    if (!m_watcher.files().isEmpty())
        m_watcher.removePaths(m_watcher.files());
    if (!m_watcher.directories().isEmpty())
        m_watcher.removePaths(m_watcher.directories());
    m_path = abs;
    Q_EMIT pathChanged();
    // the recovery copy goes under the new name
    if (!oldCopy.isEmpty())
        QFile::remove(oldCopy);
    if (modified())
        writeBackup();
    setMissing(false);
    setReadOnly(!QFileInfo(QFileInfo(m_path).canonicalFilePath()).isWritable());
    updateLanguage(m_size);
    watch();
    if (m_status == QLatin1String("ready")) {
        // compare what is there now with what was read (by hash)
        m_stamp.modified = QDateTime();
        checkDisk();
    }
    return true;
}

// ---- recovery copies ------------------------------------------------------

QString CodeDocument::backupPath() const
{
    return backupPathFor(m_path);
}

QString CodeDocument::backupPathFor(const QString &path) const
{
    return copyOf(m_backupDir, path);
}

QString CodeDocument::copyOf(const QString &dir, const QString &path)
{
    if (dir.isEmpty() || path.isEmpty())
        return QString();
    const QByteArray id = QCryptographicHash::hash(path.toUtf8(), QCryptographicHash::Sha1).toHex();
    return QDir(dir).filePath(QString::fromLatin1(id) + QStringLiteral(".txt"));
}

void CodeDocument::writeBackup()
{
    const QString to = backupPath();
    if (m_original || to.isEmpty() || !modified())
        return;
    if (!QDir().mkpath(m_backupDir))
        return;
    QFile::setPermissions(m_backupDir, QFile::ReadOwner | QFile::WriteOwner | QFile::ExeOwner);
    // a line of JSON saying whose it is and what the file held that these
    // are edits of ("": there was no file, or it was too big to read), then
    // the text
    QJsonObject head;
    head[QStringLiteral("path")] = m_path;
    head[QStringLiteral("time")] = QDateTime::currentDateTimeUtc().toString(Qt::ISODateWithMs);
    head[QStringLiteral("base")] = QString::fromLatin1(m_base.toHex());
    QSaveFile out(to);
    if (!out.open(QIODevice::WriteOnly))
        return;
    out.write(QJsonDocument(head).toJson(QJsonDocument::Compact));
    out.write("\n");
    out.write(text().toUtf8());
    out.commit();
}

void CodeDocument::settle()
{
    if (m_backupTimer.isActive()) {
        m_backupTimer.stop();
        writeBackup();
    }
}

void CodeDocument::removeBackup()
{
    const QString at = backupPath();
    if (!m_original && !at.isEmpty())
        QFile::remove(at);
}

bool CodeDocument::readBackup(const Stamp *file, QString *text, bool *behind) const
{
    const QString at = backupPath();
    if (at.isEmpty())
        return false;
    // (the copy is the shell's own, but a link there is still not read
    // through to a device)
    QByteArray all;
    if (criticality::readPlainFile(at, 0, &all) != criticality::PlainRead::Ok)
        return false;
    const qsizetype nl = all.indexOf('\n');
    const QByteArray head = nl < 0 ? all : all.left(nl + 1);
    const QJsonObject meta = QJsonDocument::fromJson(head).object();
    if (meta.value(QStringLiteral("path")).toString() != m_path)
        return false;
    *text = nl < 0 ? QString() : QString::fromUtf8(all.mid(nl + 1));
    if (file && behind) {
        // (a copy of an earlier version's says nothing of the file: there
        // the times do)
        const QJsonValue base = meta.value(QStringLiteral("base"));
        *behind = base.isString() ? base.toString() != QString::fromLatin1(file->hash.toHex())
                                  : QFileInfo(at).lastModified() <= file->modified;
    }
    return true;
}

// ---- indentation ----------------------------------------------------------

int CodeDocument::unitWidth() const
{
    return m_indentUnit == QLatin1String("\t") ? m_tabWidth : std::max<int>(1, m_indentUnit.size());
}

void CodeDocument::detectIndentation()
{
    // a second view indents as the file's own buffer does
    if (m_original) {
        m_indentUnit = m_original->m_indentUnit;
        Q_EMIT indentChanged();
        return;
    }
    QString unit = m_insertSpaces ? QString(m_tabWidth, u' ') : QStringLiteral("\t");
    if (m_detectIndent && m_doc) {
        // the commonest step in indentation between one line and the next
        int tabs = 0, spaced = 0;
        int steps[9] = {};
        int prev = 0;
        int lines = 0;
        for (QTextBlock b = m_doc->begin(); b.isValid() && lines < 10000; b = b.next(), ++lines) {
            const QString t = b.text();
            if (isBlank(t))
                continue;
            if (t.at(0) == u'\t') {
                ++tabs;
                prev = -1;
                continue;
            }
            int n = 0;
            while (n < t.size() && t.at(n) == u' ')
                ++n;
            if (prev >= 0 && n > prev && n - prev <= 8) {
                ++steps[n - prev];
                ++spaced;
            }
            prev = n;
        }
        if (tabs > spaced && tabs > 0) {
            unit = QStringLiteral("\t");
        } else if (spaced > 0) {
            int best = 0;
            for (int s = 1; s <= 8; ++s) {
                if (steps[s] > steps[best] || (steps[s] == steps[best] && (s == 2 || s == 4)))
                    best = steps[s] > 0 ? s : best;
            }
            if (best > 0)
                unit = QString(best, u' ');
        }
    }
    m_indentUnit = unit;
    Q_EMIT indentChanged();
}

// ---- editing helpers ------------------------------------------------------

QVariantMap CodeDocument::span(int start, int end) const
{
    return {{QStringLiteral("start"), start}, {QStringLiteral("end"), end}};
}

int CodeDocument::newline(int start, int end)
{
    const QScopedValueRollback<bool> own(m_ownEdit, true);
    if (!m_doc)
        return start;
    const int max = m_doc->characterCount() - 1;
    start = std::clamp(start, 0, max);
    end = end < 0 ? start : std::clamp(end, 0, max);
    if (end < start)
        std::swap(start, end);
    QTextCursor c(m_doc);
    c.beginEditBlock();
    if (end > start) {
        c.setPosition(start);
        c.setPosition(end, QTextCursor::KeepAnchor);
        c.removeSelectedText();
    }
    const QTextBlock block = m_doc->findBlock(start);
    const QString line = block.text();
    const int col = start - block.position();
    const QString lead = line.left(std::min(leadingWhitespace(line), col));
    const QString before = line.left(col);
    // what follows the cursor: blanks there go (the next line starts at its
    // indentation)
    int skip = 0;
    while (col + skip < line.size() && (line.at(col + skip) == u' ' || line.at(col + skip) == u'\t'))
        ++skip;
    const QString after = line.mid(col + skip);
    int last = before.size() - 1;
    while (last >= 0 && before.at(last).isSpace())
        --last;
    const QChar opener = last >= 0 ? before.at(last) : QChar();
    const bool atEnd = after.isEmpty();
    const bool pair = !closerOf(opener).isNull() && !after.isEmpty() && after.at(0) == closerOf(opener);
    const bool opens = QStringLiteral("{[(:=").contains(opener) && !opener.isNull() && atEnd;

    QString insert = QStringLiteral("\n") + lead;
    int cursorAt = 0;
    if (pair) {
        insert += m_indentUnit;
        cursorAt = insert.size();
        insert += QStringLiteral("\n") + lead;
    } else {
        if (opens)
            insert += m_indentUnit;
        cursorAt = insert.size();
    }
    c.setPosition(start);
    if (skip > 0)
        c.setPosition(start + skip, QTextCursor::KeepAnchor);
    c.insertText(insert);
    c.endEditBlock();
    return start + cursorAt;
}

QVariantMap CodeDocument::indent(int start, int end, bool out)
{
    const QScopedValueRollback<bool> own(m_ownEdit, true);
    if (!m_doc)
        return span(start, end);
    const int max = m_doc->characterCount() - 1;
    start = std::clamp(start, 0, max);
    end = std::clamp(end, 0, max);
    if (end < start)
        std::swap(start, end);
    QTextBlock first = m_doc->findBlock(start);
    QTextBlock last = m_doc->findBlock(end);
    const bool lines = first != last;
    // a selection ending at the start of a line leaves that line alone
    if (lines && end == last.position())
        last = last.previous();

    if (!lines && !out) {
        // indentation up to the next tab stop, in place of the selection
        const QString t = first.text();
        int column = 0;
        for (int i = 0; i < start - first.position(); ++i)
            column = t.at(i) == u'\t' ? (column / m_tabWidth + 1) * m_tabWidth : column + 1;
        QString fill;
        if (m_indentUnit == QLatin1String("\t")) {
            fill = QStringLiteral("\t");
        } else {
            const int w = unitWidth();
            fill = QString(w - column % w, u' ');
        }
        QTextCursor c(m_doc);
        c.beginEditBlock();
        c.setPosition(start);
        c.setPosition(end, QTextCursor::KeepAnchor);
        c.insertText(fill);
        c.endEditBlock();
        return span(start + fill.size(), start + fill.size());
    }

    const bool startAtLineStart = start == first.position();
    QTextCursor from(m_doc), to(m_doc);
    from.setPosition(start);
    to.setPosition(end);
    QTextCursor c(m_doc);
    c.beginEditBlock();
    const int w = unitWidth();
    for (QTextBlock b = first; b.isValid(); b = b.next()) {
        const QString t = b.text();
        if (!out) {
            if (!t.isEmpty() || !lines) {
                c.setPosition(b.position());
                c.insertText(m_indentUnit);
            }
        } else {
            int remove = 0;
            if (t.startsWith(u'\t')) {
                remove = 1;
            } else {
                while (remove < w && remove < t.size() && t.at(remove) == u' ')
                    ++remove;
            }
            if (remove > 0) {
                c.setPosition(b.position());
                c.setPosition(b.position() + remove, QTextCursor::KeepAnchor);
                c.removeSelectedText();
            }
        }
        if (b == last)
            break;
    }
    c.endEditBlock();
    const int newStart = startAtLineStart ? first.position() : from.position();
    return span(newStart, std::max(newStart, to.position()));
}

int CodeDocument::smartBackspace(int pos)
{
    const QScopedValueRollback<bool> own(m_ownEdit, true);
    if (!m_doc || m_indentUnit == QLatin1String("\t"))
        return -1;
    const QTextBlock block = m_doc->findBlock(pos);
    const int col = pos - block.position();
    if (col <= 0)
        return -1;
    const QString t = block.text();
    for (int i = 0; i < col; ++i) {
        if (t.at(i) != u' ')
            return -1;
    }
    const int w = unitWidth();
    const int target = ((col - 1) / w) * w;
    QTextCursor c(m_doc);
    c.beginEditBlock();
    c.setPosition(block.position() + target);
    c.setPosition(pos, QTextCursor::KeepAnchor);
    c.removeSelectedText();
    c.endEditBlock();
    return block.position() + target;
}

QVariantMap CodeDocument::toggleComment(int start, int end)
{
    const QScopedValueRollback<bool> own(m_ownEdit, true);
    const QString marker = commentMarker();
    if (!m_doc || marker.isEmpty())
        return span(start, end);
    const int max = m_doc->characterCount() - 1;
    start = std::clamp(start, 0, max);
    end = std::clamp(end, 0, max);
    if (end < start)
        std::swap(start, end);
    const QTextBlock first = m_doc->findBlock(start);
    QTextBlock last = m_doc->findBlock(end);
    if (first != last && end == last.position())
        last = last.previous();

    bool all = true;
    bool any = false;
    int column = INT_MAX;
    for (QTextBlock b = first; b.isValid(); b = b.next()) {
        const QString t = b.text();
        if (!isBlank(t)) {
            any = true;
            const int lead = leadingWhitespace(t);
            column = std::min(column, lead);
            if (!QStringView(t).sliced(lead).startsWith(marker))
                all = false;
        }
        if (b == last)
            break;
    }
    if (!any)
        return span(start, end);
    if (m_definition.singleLineCommentPosition() == KSyntaxHighlighting::CommentPosition::StartOfLine)
        column = 0;

    QTextCursor from(m_doc), to(m_doc);
    from.setPosition(start);
    to.setPosition(end);
    QTextCursor c(m_doc);
    c.beginEditBlock();
    for (QTextBlock b = first; b.isValid(); b = b.next()) {
        const QString t = b.text();
        if (!isBlank(t)) {
            if (all) {
                const int at = leadingWhitespace(t);
                int len = marker.size();
                if (at + len < t.size() && t.at(at + len) == u' ')
                    ++len;
                c.setPosition(b.position() + at);
                c.setPosition(b.position() + at + len, QTextCursor::KeepAnchor);
                c.removeSelectedText();
            } else {
                c.setPosition(b.position() + column);
                c.insertText(marker + u' ');
            }
        }
        if (b == last)
            break;
    }
    c.endEditBlock();
    return span(from.position(), std::max(from.position(), to.position()));
}

QVariantMap CodeDocument::wordAt(int pos) const
{
    QVariantMap out;
    if (!m_doc)
        return out;
    const QTextBlock block = m_doc->findBlock(pos);
    const QString t = block.text();
    const int col = std::clamp(pos - block.position(), 0, int(t.size()));
    int s = col, e = col;
    while (s > 0 && isWordChar(t.at(s - 1)))
        --s;
    while (e < t.size() && isWordChar(t.at(e)))
        ++e;
    out[QStringLiteral("start")] = block.position() + s;
    out[QStringLiteral("end")] = block.position() + e;
    out[QStringLiteral("text")] = t.mid(s, e - s);
    return out;
}

int CodeDocument::positionOf(int line, int column) const
{
    if (!m_doc)
        return 0;
    const QTextBlock block = m_doc->findBlockByNumber(std::clamp(line, 0, m_doc->blockCount() - 1));
    return block.position() + std::clamp(column, 0, block.length() - 1);
}

QVariantMap CodeDocument::lineColumn(int pos) const
{
    if (!m_doc)
        return {{QStringLiteral("line"), 0}, {QStringLiteral("column"), 0}};
    const QTextBlock block = m_doc->findBlock(std::clamp(pos, 0, m_doc->characterCount() - 1));
    return {{QStringLiteral("line"), block.blockNumber()}, {QStringLiteral("column"), pos - block.position()}};
}

QVariantMap CodeDocument::lineSpan(int line) const
{
    if (!m_doc)
        return span(0, 0);
    const QTextBlock block = m_doc->findBlockByNumber(std::clamp(line, 0, m_doc->blockCount() - 1));
    return span(block.position(), block.position() + block.length() - 1);
}

QString CodeDocument::text() const
{
    if (!m_doc)
        return QString();
    // toPlainText() would turn non-breaking spaces into spaces
    QString t = m_doc->toRawText();
    t.replace(QChar::ParagraphSeparator, u'\n');
    return t;
}

// ---- find -----------------------------------------------------------------

void CodeDocument::setFind(const QString &pattern, bool caseSensitive, bool regex, bool word)
{
    m_findTimer.stop();
    m_findError.clear();
    m_findRegex = regex;
    m_matchAt = -1;
    if (pattern.isEmpty()) {
        m_find = QRegularExpression();
        recomputeMatches();
        return;
    }
    QString source = regex ? pattern : QRegularExpression::escape(pattern);
    if (word)
        source = QStringLiteral("\\b(?:") + source + QStringLiteral(")\\b");
    QRegularExpression::PatternOptions options = QRegularExpression::MultilineOption;
    if (!caseSensitive)
        options |= QRegularExpression::CaseInsensitiveOption;
    m_find = QRegularExpression(source, options);
    if (!m_find.isValid()) {
        m_findError = m_find.errorString();
        // an empty pattern that never matches, so callers see no results
        const QString why = m_findError;
        m_find = QRegularExpression();
        recomputeMatches();
        m_findError = why;
        Q_EMIT matchesChanged();
        return;
    }
    recomputeMatches();
}

void CodeDocument::recomputeMatches()
{
    m_findTimer.stop();
    m_matches.clear();
    m_matchTotal = 0;
    if (!m_find.pattern().isEmpty() && m_doc) {
        const QString t = text();
        auto it = m_find.globalMatch(t);
        while (it.hasNext()) {
            const QRegularExpressionMatch m = it.next();
            if (m.capturedLength() == 0)
                continue;
            ++m_matchTotal;
            if (m_matches.size() < MaxDrawnMatches)
                m_matches.append({int(m.capturedStart()), int(m.capturedEnd())});
            else
                break;
        }
    }
    Q_EMIT marksChanged();
    updateMatchIndex();
    Q_EMIT matchesChanged();
}

void CodeDocument::updateMatchIndex()
{
    m_matchIndex = -1;
    if (m_matchAt < 0)
        return;
    const auto it = std::lower_bound(m_matches.cbegin(), m_matches.cend(), m_matchAt,
                                     [](const QPair<int, int> &m, int pos) { return m.first < pos; });
    if (it != m_matches.cend() && it->first == m_matchAt)
        m_matchIndex = int(it - m_matches.cbegin());
}

QVariantMap CodeDocument::findNext(int from, bool backward)
{
    if (m_findTimer.isActive())
        recomputeMatches();
    if (m_matches.isEmpty())
        return {};
    int i;
    if (!backward) {
        const auto it = std::lower_bound(m_matches.cbegin(), m_matches.cend(), from,
                                         [](const QPair<int, int> &m, int pos) { return m.first < pos; });
        i = it == m_matches.cend() ? 0 : int(it - m_matches.cbegin());
    } else {
        const auto it = std::lower_bound(m_matches.cbegin(), m_matches.cend(), from,
                                         [](const QPair<int, int> &m, int pos) { return m.first < pos; });
        i = it == m_matches.cbegin() ? int(m_matches.size()) - 1 : int(it - m_matches.cbegin()) - 1;
    }
    m_matchAt = m_matches.at(i).first;
    m_matchIndex = i;
    Q_EMIT matchesChanged();
    return span(m_matches.at(i).first, m_matches.at(i).second);
}

QString CodeDocument::expand(const QString &with, const QRegularExpressionMatch &m) const
{
    if (!m_findRegex)
        return with;
    QString out;
    out.reserve(with.size());
    for (int i = 0; i < with.size(); ++i) {
        const QChar ch = with.at(i);
        if (ch != u'\\' || i + 1 >= with.size()) {
            out += ch;
            continue;
        }
        const QChar next = with.at(++i);
        if (next.isDigit())
            out += m.captured(next.digitValue());
        else if (next == u'n')
            out += u'\n';
        else if (next == u't')
            out += u'\t';
        else if (next == u'\\')
            out += u'\\';
        else
            out += ch, out += next;
    }
    return out;
}

QVariantMap CodeDocument::replaceOne(int start, int end, const QString &with)
{
    const QScopedValueRollback<bool> own(m_ownEdit, true);
    if (m_findTimer.isActive())
        recomputeMatches();
    if (!m_doc || m_find.pattern().isEmpty())
        return {};
    const bool isMatch = std::binary_search(m_matches.cbegin(), m_matches.cend(), QPair<int, int>(start, end));
    if (!isMatch)
        return findNext(start, false);
    const QRegularExpressionMatch m =
        m_find.match(text(), start, QRegularExpression::NormalMatch, QRegularExpression::AnchorAtOffsetMatchOption);
    if (!m.hasMatch() || m.capturedEnd() != end)
        return findNext(start, false);
    const QString replacement = expand(with, m);
    QTextCursor c(m_doc);
    c.beginEditBlock();
    c.setPosition(start);
    c.setPosition(end, QTextCursor::KeepAnchor);
    c.insertText(replacement);
    c.endEditBlock();
    recomputeMatches();
    return findNext(start + int(replacement.size()), false);
}

int CodeDocument::replaceAll(const QString &with)
{
    const QScopedValueRollback<bool> own(m_ownEdit, true);
    if (!m_doc || m_find.pattern().isEmpty())
        return 0;
    struct Edit
    {
        int start, end;
        QString text;
    };
    std::vector<Edit> edits;
    auto it = m_find.globalMatch(text());
    while (it.hasNext()) {
        const QRegularExpressionMatch m = it.next();
        if (m.capturedLength() == 0)
            continue;
        edits.push_back({int(m.capturedStart()), int(m.capturedEnd()), expand(with, m)});
    }
    if (edits.empty())
        return 0;
    QTextCursor c(m_doc);
    c.beginEditBlock();
    for (auto e = edits.rbegin(); e != edits.rend(); ++e) {
        c.setPosition(e->start);
        c.setPosition(e->end, QTextCursor::KeepAnchor);
        c.insertText(e->text);
    }
    c.endEditBlock();
    m_matchAt = -1;
    recomputeMatches();
    return int(edits.size());
}

// ---- edits from outside ---------------------------------------------------

QVariantMap CodeDocument::applyEdits(const QVariantList &list, int cursor)
{
    const QScopedValueRollback<bool> own(m_ownEdit, true);
    if (!m_doc)
        return {{QStringLiteral("cursor"), cursor}};
    struct Edit
    {
        int start, end, index;
        QString text;
    };
    std::vector<Edit> edits;
    for (int i = 0; i < list.size(); ++i) {
        const QVariantMap m = list.at(i).toMap();
        int s = positionOf(m.value(QStringLiteral("line")).toInt(), m.value(QStringLiteral("column")).toInt());
        int e = positionOf(m.value(QStringLiteral("endLine")).toInt(), m.value(QStringLiteral("endColumn")).toInt());
        if (e < s)
            std::swap(s, e);
        QString t = m.value(QStringLiteral("text")).toString();
        t.replace(QStringLiteral("\r\n"), QStringLiteral("\n"));
        edits.push_back({s, e, i, t});
    }
    // bottom up, so each edit's positions still hold; at one position the
    // later edit first, so the inserts end up in the order given
    std::sort(edits.begin(), edits.end(), [](const Edit &a, const Edit &b) {
        return a.start != b.start ? a.start > b.start : a.index > b.index;
    });
    QTextCursor follow(m_doc);
    follow.setPosition(std::clamp(cursor, 0, m_doc->characterCount() - 1));
    QTextCursor c(m_doc);
    c.beginEditBlock();
    for (const Edit &e : edits) {
        c.setPosition(e.start);
        c.setPosition(e.end, QTextCursor::KeepAnchor);
        if (c.hasSelection())
            c.removeSelectedText();
        if (!e.text.isEmpty())
            c.insertText(e.text);
    }
    c.endEditBlock();
    return {{QStringLiteral("cursor"), follow.position()}};
}

int CodeDocument::replaceRange(int start, int end, const QString &text)
{
    const QScopedValueRollback<bool> own(m_ownEdit, true);
    if (!m_doc)
        return start;
    const int last = m_doc->characterCount() - 1;
    start = std::clamp(start, 0, last);
    end = std::clamp(end, start, last);
    QTextCursor c(m_doc);
    c.beginEditBlock();
    c.setPosition(start);
    c.setPosition(end, QTextCursor::KeepAnchor);
    if (c.hasSelection())
        c.removeSelectedText();
    if (!text.isEmpty())
        c.insertText(text);
    c.endEditBlock();
    return c.position();
}

int CodeDocument::undoSteps() const
{
    if (m_original)
        return m_original->undoSteps();
    return m_doc ? m_doc->availableUndoSteps() : 0;
}

int CodeDocument::redoSteps() const
{
    if (m_original)
        return m_original->redoSteps();
    return m_doc ? m_doc->availableRedoSteps() : 0;
}

int CodeDocument::undo()
{
    QTextDocument *d = m_original ? m_original->m_doc.data() : m_doc.data();
    if (!d || !d->isUndoAvailable())
        return -1;
    QTextCursor c(d);
    d->undo(&c);
    return c.position();
}

int CodeDocument::redo()
{
    QTextDocument *d = m_original ? m_original->m_doc.data() : m_doc.data();
    // (availableRedoSteps() can say 0 with a step there to redo)
    if (!d || !d->isRedoAvailable())
        return -1;
    QTextCursor c(d);
    d->redo(&c);
    return c.position();
}

void CodeDocument::applyLines(const QString &newText, int cursor, int *newCursor)
{
    const QScopedValueRollback<bool> own(m_ownEdit, true);
    const QString oldText = text();
    const QStringList a = splitLines(oldText);
    const QStringList b = splitLines(newText);
    const QList<Hunk> hunks = diffLines(a, b);

    if (newCursor) {
        // the cursor's line and column, carried over to the new lines
        int line = 0, col = 0;
        {
            int at = 0;
            for (; line < a.size(); ++line) {
                if (cursor < at + a.at(line).size() || line == a.size() - 1)
                    break;
                at += a.at(line).size();
            }
            col = cursor - at;
        }
        int newLine = line, newCol = col;
        int shift = 0;
        for (const Hunk &h : hunks) {
            if (line < h.a1)
                break;
            if (line < h.a2) {
                if (h.b2 > h.b1) {
                    const auto [nl, nc] = mapInHunk(a, line, col, b, h.b1, h.b2, h.a1);
                    newLine = nl;
                    newCol = nc;
                } else {
                    newLine = h.b1;
                    newCol = 0;
                }
                shift = 0;
                break;
            }
            shift += (h.b2 - h.b1) - (h.a2 - h.a1);
            newLine = line + shift;
        }
        newLine = std::clamp(newLine, 0, int(b.size()) - 1);
        int pos = 0;
        for (int i = 0; i < newLine; ++i)
            pos += b.at(i).size();
        const QString &nl = b.at(newLine);
        const int len = nl.endsWith(u'\n') ? nl.size() - 1 : nl.size();
        *newCursor = pos + std::clamp(newCol, 0, len);
    }
    if (hunks.isEmpty())
        return;

    std::vector<int> starts(a.size() + 1, 0);
    for (int i = 0; i < a.size(); ++i)
        starts[i + 1] = starts[i] + a.at(i).size();
    QTextCursor c(m_doc);
    c.beginEditBlock();
    for (auto h = hunks.crbegin(); h != hunks.crend(); ++h) {
        QString with;
        for (int j = h->b1; j < h->b2; ++j)
            with += b.at(j);
        c.setPosition(starts[h->a1]);
        c.setPosition(starts[h->a2], QTextCursor::KeepAnchor);
        if (c.hasSelection())
            c.removeSelectedText();
        if (!with.isEmpty())
            c.insertText(with);
    }
    c.endEditBlock();
}

int CodeDocument::replaceText(const QString &replacement, int cursor)
{
    if (!m_doc)
        return cursor;
    QString t = replacement;
    t.replace(QStringLiteral("\r\n"), QStringLiteral("\n"));
    int at = std::clamp(cursor, 0, m_doc->characterCount() - 1);
    applyLines(t, at, &at);
    return at;
}
