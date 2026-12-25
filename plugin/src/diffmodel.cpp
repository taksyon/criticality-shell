// plugin/src/diffmodel.cpp
// SPDX-License-Identifier: GPL-3.0-only
#include "diffmodel.h"

#include "childprocess.h"
#include "fileutil.h"

#include <QFile>
#include <QFileInfo>
#include <QPointer>
#include <QProcess>
#include <QThreadPool>
#include <QVariantMap>

#include <algorithm>
#include <csignal>

namespace {

using Row = DiffModel::Row;
using Cancel = std::shared_ptr<std::atomic_bool>;

// what one git run may print before it is stopped: past this the
// comparison is refused rather than held in memory
constexpr qint64 OutputCap = 96 * 1024 * 1024;
// the word marks of a pair are worked out only while the two lines'
// differing middles are this small (tokens times tokens); past it the
// whole of each line is marked
constexpr qsizetype WordCells = 250000;
constexpr int OverviewSpans = 400;

struct Run
{
    int code = -1;
    QByteArray out;
    QString err;
    bool tooBig = false;
};

Run git(const QStringList &args, const Cancel &cancel)
{
    Run r;
    QProcess p;
    p.setProcessEnvironment(criticality::scrubbedEnvironment());
    criticality::dieWithParent(p);
    p.start(QStringLiteral("git"), args, QIODevice::ReadOnly);
    if (!p.waitForStarted(5000)) {
        r.err = QStringLiteral("git did not start");
        return r;
    }
    p.closeWriteChannel();
    while (p.state() != QProcess::NotRunning) {
        p.waitForReadyRead(100);
        r.out += p.readAllStandardOutput();
        if (*cancel || r.out.size() > OutputCap) {
            r.tooBig = !*cancel;
            criticality::killGroup(p, SIGKILL);
            p.waitForFinished(1000);
            return r;
        }
    }
    r.out += p.readAllStandardOutput();
    r.err = QString::fromUtf8(p.readAllStandardError()).trimmed();
    r.code = p.exitStatus() == QProcess::NormalExit ? p.exitCode() : -1;
    return r;
}

// tabs to four-column stops, and no carriage return
QString expand(QStringView s)
{
    QString out;
    out.reserve(s.size());
    for (QChar c : s) {
        if (c == u'\t') {
            const int n = 4 - int(out.size() % 4);
            out.append(QString(n, u' '));
        } else if (c != u'\r') {
            out.append(c);
        }
    }
    return out;
}

// a word, a run of white space, or one other character
std::vector<std::pair<int, int>> tokens(const QString &s)
{
    std::vector<std::pair<int, int>> t;
    int i = 0;
    const int n = int(s.size());
    while (i < n) {
        const QChar c = s.at(i);
        int j = i + 1;
        if (c.isLetterOrNumber() || c == u'_') {
            while (j < n && (s.at(j).isLetterOrNumber() || s.at(j) == u'_'))
                j++;
        } else if (c.isSpace()) {
            while (j < n && s.at(j).isSpace())
                j++;
        }
        t.emplace_back(i, j - i);
        i = j;
    }
    return t;
}

void addMark(QList<int> &m, int start, int len)
{
    if (len <= 0)
        return;
    // touching the last: one mark
    if (m.size() >= 2 && m[m.size() - 2] + m.last() == start) {
        m.last() += len;
        return;
    }
    m << start << len;
}

// the changed words of a removed line and the added line paired with it
void wordMarks(Row &row)
{
    const QString &a = row.l;
    const QString &b = row.r;
    const auto ta = tokens(a);
    const auto tb = tokens(b);
    auto same = [&](size_t i, size_t j) {
        return QStringView(a).mid(ta[i].first, ta[i].second) == QStringView(b).mid(tb[j].first, tb[j].second);
    };
    size_t pre = 0;
    while (pre < ta.size() && pre < tb.size() && same(pre, pre))
        pre++;
    size_t suf = 0;
    while (suf < ta.size() - pre && suf < tb.size() - pre && same(ta.size() - 1 - suf, tb.size() - 1 - suf))
        suf++;
    const size_t n = ta.size() - pre - suf;
    const size_t m = tb.size() - pre - suf;
    auto markAll = [](const auto &t, size_t from, size_t count, QList<int> &out) {
        for (size_t k = from; k < from + count; k++)
            addMark(out, t[k].first, t[k].second);
    };
    if (n == 0 || m == 0 || qsizetype(n * m) > WordCells) {
        markAll(ta, pre, n, row.lm);
        markAll(tb, pre, m, row.rm);
        return;
    }
    // the longest common run of tokens between the two middles
    std::vector<int> dp((n + 1) * (m + 1), 0);
    auto at = [&](size_t i, size_t j) -> int & { return dp[i * (m + 1) + j]; };
    for (size_t i = n; i-- > 0;)
        for (size_t j = m; j-- > 0;)
            at(i, j) = same(pre + i, pre + j) ? at(i + 1, j + 1) + 1 : std::max(at(i + 1, j), at(i, j + 1));
    size_t i = 0, j = 0;
    while (i < n || j < m) {
        if (i < n && j < m && same(pre + i, pre + j)) {
            i++;
            j++;
        } else if (j >= m || (i < n && at(i + 1, j) >= at(i, j + 1))) {
            addMark(row.lm, ta[pre + i].first, ta[pre + i].second);
            i++;
        } else {
            addMark(row.rm, tb[pre + j].first, tb[pre + j].second);
            j++;
        }
    }
}

bool isChange(DiffModel::Kind k)
{
    return k == DiffModel::Change || k == DiffModel::Del || k == DiffModel::Add;
}

std::vector<int> startsOf(const std::vector<Row> &rows)
{
    std::vector<int> s;
    for (size_t i = 0; i < rows.size(); i++)
        if (isChange(rows[i].kind) && (i == 0 || !isChange(rows[i - 1].kind)))
            s.push_back(int(i));
    return s;
}

// one column: a block's removed lines, then its added ones
std::vector<Row> unify(const std::vector<Row> &split)
{
    std::vector<Row> out;
    out.reserve(split.size() + split.size() / 4);
    size_t i = 0;
    while (i < split.size()) {
        if (!isChange(split[i].kind)) {
            out.push_back(split[i++]);
            continue;
        }
        size_t end = i;
        while (end < split.size() && isChange(split[end].kind))
            end++;
        for (size_t k = i; k < end; k++)
            if (split[k].lno > 0) {
                Row r;
                r.kind = DiffModel::Del;
                r.lno = split[k].lno;
                r.l = split[k].l;
                r.lm = split[k].lm;
                out.push_back(std::move(r));
            }
        for (size_t k = i; k < end; k++)
            if (split[k].rno > 0) {
                Row r;
                r.kind = DiffModel::Add;
                r.rno = split[k].rno;
                r.r = split[k].r;
                r.rm = split[k].rm;
                out.push_back(std::move(r));
            }
        i = end;
    }
    return out;
}

struct Section
{
    QString from;
    QString to;
    QStringList notes;
    std::vector<Row> rows;
};

QString unquote(QString s)
{
    s = s.trimmed();
    const int tab = int(s.indexOf(u'\t'));
    if (tab >= 0)
        s.truncate(tab);
    if (s.startsWith(u'"') && s.endsWith(u'"') && s.size() >= 2)
        s = s.mid(1, s.size() - 2);
    return s;
}

// git's unified diff, with the whole file as context, into side-by-side
// rows: each removed line paired with an added one in order, the rest
// left on one side
void parse(const QByteArray &text, DiffModel::Result &out, const Cancel &cancel)
{
    std::vector<Section> secs;
    std::vector<Row> dels, adds;
    int lno = 0, rno = 0;
    bool inHunk = false;
    auto flush = [&] {
        if (secs.empty())
            return;
        auto &rows = secs.back().rows;
        const size_t n = std::max(dels.size(), adds.size());
        for (size_t k = 0; k < n; k++) {
            Row r;
            if (k < dels.size() && k < adds.size()) {
                r.kind = DiffModel::Change;
                r.lno = dels[k].lno;
                r.l = dels[k].l;
                r.rno = adds[k].rno;
                r.r = adds[k].r;
                wordMarks(r);
            } else if (k < dels.size()) {
                r = std::move(dels[k]);
            } else {
                r = std::move(adds[k]);
            }
            rows.push_back(std::move(r));
        }
        dels.clear();
        adds.clear();
    };
    qsizetype pos = 0;
    const qsizetype size = text.size();
    int lines = 0;
    while (pos < size) {
        qsizetype nl = text.indexOf('\n', pos);
        if (nl < 0)
            nl = size;
        const QByteArrayView line(text.constData() + pos, nl - pos);
        pos = nl + 1;
        if ((++lines & 0xffff) == 0 && *cancel)
            return;
        if (line.startsWith("diff ")) {
            flush();
            secs.emplace_back();
            inHunk = false;
            continue;
        }
        if (secs.empty())
            secs.emplace_back();
        Section &sec = secs.back();
        if (line.startsWith("@@")) {
            flush();
            // @@ -a[,b] +c[,d] @@
            const QList<QByteArray> w = line.toByteArray().split(' ');
            if (w.size() >= 3) {
                lno = w[1].mid(1).split(',').first().toInt();
                rno = w[2].mid(1).split(',').first().toInt();
                // an empty side starts at 0: its first line is 1
                if (lno == 0)
                    lno = 1;
                if (rno == 0)
                    rno = 1;
            }
            if (inHunk) {
                Row gap;
                gap.kind = DiffModel::Note;
                gap.l = QStringLiteral("···");
                sec.rows.push_back(gap);
            }
            inHunk = true;
            continue;
        }
        if (!inHunk) {
            if (line.startsWith("--- "))
                sec.from = unquote(QString::fromUtf8(line.mid(4)));
            else if (line.startsWith("+++ "))
                sec.to = unquote(QString::fromUtf8(line.mid(4)));
            else if (line.startsWith("Binary files") || line.startsWith("new file") || line.startsWith("deleted file")
                     || line.startsWith("old mode") || line.startsWith("new mode") || line.startsWith("rename ")
                     || line.startsWith("similarity"))
                sec.notes << QString::fromUtf8(line);
            continue;
        }
        if (line.isEmpty())
            continue;
        const char c = line.at(0);
        const QString body = expand(QString::fromUtf8(line.mid(1)));
        if (c == ' ') {
            flush();
            Row r;
            r.kind = DiffModel::Same;
            r.lno = lno++;
            r.rno = rno++;
            r.l = body;
            r.r = body;
            sec.rows.push_back(std::move(r));
        } else if (c == '-') {
            if (!adds.empty())
                flush();
            Row r;
            r.kind = DiffModel::Del;
            r.lno = lno++;
            r.l = body;
            dels.push_back(std::move(r));
            out.removed++;
        } else if (c == '+') {
            Row r;
            r.kind = DiffModel::Add;
            r.rno = rno++;
            r.r = body;
            adds.push_back(std::move(r));
            out.added++;
        }
        // "\ No newline at end of file" and the like: nothing to show
    }
    flush();
    const bool titled = secs.size() > 1;
    for (Section &s : secs) {
        if (titled) {
            Row t;
            t.kind = DiffModel::File;
            t.l = s.from == QLatin1String("/dev/null") ? QString() : s.from;
            t.r = s.to == QLatin1String("/dev/null") ? QString() : s.to;
            out.split.push_back(std::move(t));
        }
        for (const QString &n : std::as_const(s.notes)) {
            Row r;
            r.kind = DiffModel::Note;
            r.l = n;
            out.split.push_back(std::move(r));
        }
        for (Row &r : s.rows)
            out.split.push_back(std::move(r));
    }
}

// a file with no difference: all of it, the same on both sides
bool readSame(const QString &path, DiffModel::Result &out)
{
    QFile f(path);
    if (!QFileInfo(path).isFile())
        return true;
    if (f.size() > OutputCap || !f.open(QIODevice::ReadOnly))
        return false;
    const QByteArray all = f.readAll();
    int n = 1;
    for (const QByteArray &line : all.split('\n')) {
        Row r;
        r.kind = DiffModel::Same;
        r.lno = r.rno = n++;
        r.l = r.r = expand(QString::fromUtf8(line));
        out.split.push_back(std::move(r));
    }
    // (the line after a last newline is not a line)
    if (all.endsWith('\n') && !out.split.empty())
        out.split.pop_back();
    return true;
}

void work(const QString &left, const QString &right, const QString &revision, const Cancel &cancel, DiffModel::Result &out)
{
    const QStringList common{QStringLiteral("-c"), QStringLiteral("core.quotePath=false")};
    const QStringList opts{QStringLiteral("diff"), QStringLiteral("--no-color"), QStringLiteral("--no-ext-diff"), QStringLiteral("--no-textconv"),
                           // no a/ and b/: an absolute path keeps its first slash
                           QStringLiteral("--no-prefix"), QStringLiteral("-U99999999")};
    const QFileInfo li(left);
    if (!li.exists()) {
        out.status = QStringLiteral("error");
        out.error = QStringLiteral("No such file: ") + left;
        return;
    }
    Run r;
    if (!right.isEmpty()) {
        if (!QFileInfo::exists(right)) {
            out.status = QStringLiteral("error");
            out.error = QStringLiteral("No such file: ") + right;
            return;
        }
        out.leftTitle = left;
        out.rightTitle = right;
        r = git(common + opts + QStringList{QStringLiteral("--no-index"), QStringLiteral("--"), left, right}, cancel);
        // --no-index: 1 means they differ
        if (r.code == 1)
            r.code = 0;
    } else {
        const QString rev = revision.isEmpty() ? QStringLiteral("HEAD") : revision;
        const QString dir = li.isDir() ? li.absoluteFilePath() : li.absolutePath();
        const QString name = li.isDir() ? QStringLiteral(".") : li.fileName();
        out.leftTitle = rev + QStringLiteral(":") + li.fileName();
        out.rightTitle = li.fileName() + QStringLiteral(" (working)");
        const QStringList at{QStringLiteral("-C"), dir};
        Run inside = git(common + at + QStringList{QStringLiteral("rev-parse"), QStringLiteral("--verify"), QStringLiteral("--quiet"), rev + QStringLiteral("^{commit}")}, cancel);
        if (*cancel)
            return;
        if (inside.code != 0) {
            Run tree = git(common + at + QStringList{QStringLiteral("rev-parse"), QStringLiteral("--is-inside-work-tree")}, cancel);
            out.status = QStringLiteral("error");
            out.error = tree.code != 0 ? QStringLiteral("Not in a git repository: ") + li.absoluteFilePath() : QStringLiteral("No such revision: ") + rev;
            return;
        }
        if (li.isFile()) {
            Run there = git(common + at + QStringList{QStringLiteral("cat-file"), QStringLiteral("-e"), rev + QStringLiteral(":./") + name}, cancel);
            if (*cancel)
                return;
            if (there.code != 0) {
                out.status = QStringLiteral("error");
                out.error = QStringLiteral("Not in ") + rev + QStringLiteral(": ") + li.fileName();
                return;
            }
        }
        r = git(common + at + opts + QStringList{rev, QStringLiteral("--"), name}, cancel);
    }
    if (*cancel)
        return;
    if (r.tooBig || r.code != 0) {
        out.status = QStringLiteral("error");
        out.error = r.tooBig ? QStringLiteral("Too large to compare") : (r.err.isEmpty() ? QStringLiteral("git could not compare them") : r.err.section(u'\n', 0, 0));
        return;
    }
    if (r.out.isEmpty()) {
        out.status = QStringLiteral("same");
        if (!readSame(left, out)) {
            out.status = QStringLiteral("error");
            out.error = QStringLiteral("Could not read ") + left;
        }
    } else {
        parse(r.out, out, cancel);
        out.status = QStringLiteral("ready");
        // git --no-index prints an absolute path without its first slash
        if (!right.isEmpty())
            for (Row &t : out.split)
                if (t.kind == DiffModel::File)
                    for (QString *p : {&t.l, &t.r})
                        if (!p->isEmpty() && !p->startsWith(u'/') && QFileInfo(left).isAbsolute())
                            p->prepend(u'/');
    }
    out.one = unify(out.split);
    out.splitStarts = startsOf(out.split);
    out.oneStarts = startsOf(out.one);
}

} // namespace

DiffModel::DiffModel(QObject *parent)
    : QAbstractListModel(parent)
{
    // left and right set one after the other run once
    m_soon.setSingleShot(true);
    m_soon.setInterval(0);
    connect(&m_soon, &QTimer::timeout, this, &DiffModel::request);
}

DiffModel::~DiffModel()
{
    if (m_cancel)
        *m_cancel = true;
}

int DiffModel::rowCount(const QModelIndex &parent) const
{
    return parent.isValid() ? 0 : int(shown().size());
}

QVariant DiffModel::data(const QModelIndex &index, int role) const
{
    const auto &rows = shown();
    if (!index.isValid() || index.row() < 0 || size_t(index.row()) >= rows.size())
        return {};
    const Row &r = rows[size_t(index.row())];
    switch (role) {
    case KindRole: {
        static const char *names[] = {"same", "change", "del", "add", "file", "note"};
        return QString::fromLatin1(names[r.kind]);
    }
    case LeftNoRole:
        return r.lno;
    case RightNoRole:
        return r.rno;
    case LeftTextRole:
        return r.l;
    case RightTextRole:
        return r.r;
    case LeftMarksRole:
        return QVariant::fromValue(r.lm);
    case RightMarksRole:
        return QVariant::fromValue(r.rm);
    }
    return {};
}

QHash<int, QByteArray> DiffModel::roleNames() const
{
    return {{KindRole, "kind"},          {LeftNoRole, "leftNo"},       {RightNoRole, "rightNo"},      {LeftTextRole, "leftText"},
            {RightTextRole, "rightText"}, {LeftMarksRole, "leftMarks"}, {RightMarksRole, "rightMarks"}};
}

void DiffModel::setLeft(const QString &v)
{
    if (v == m_left)
        return;
    m_left = v;
    Q_EMIT inputChanged();
    schedule();
}

void DiffModel::setRight(const QString &v)
{
    if (v == m_right)
        return;
    m_right = v;
    Q_EMIT inputChanged();
    schedule();
}

void DiffModel::setRevision(const QString &v)
{
    if (v == m_revision)
        return;
    m_revision = v;
    Q_EMIT inputChanged();
    schedule();
}

void DiffModel::setUnified(bool v)
{
    if (v == m_unified)
        return;
    // both layouts are made with the result: a swap, no new run
    beginResetModel();
    m_unified = v;
    endResetModel();
    Q_EMIT unifiedChanged();
    Q_EMIT rowsChanged();
}

void DiffModel::setActive(bool v)
{
    if (v == m_active)
        return;
    m_active = v;
    Q_EMIT activeChanged();
    if (v)
        schedule();
    else
        clear();
}

void DiffModel::reload()
{
    schedule();
}

void DiffModel::schedule()
{
    if (m_active)
        m_soon.start();
}

void DiffModel::clear()
{
    if (m_cancel)
        *m_cancel = true;
    m_cancel.reset();
    m_gen++;
    beginResetModel();
    m_split.clear();
    m_one.clear();
    m_splitStarts.clear();
    m_oneStarts.clear();
    endResetModel();
    m_status = QStringLiteral("idle");
    m_error.clear();
    m_added = m_removed = 0;
    Q_EMIT resultChanged();
    Q_EMIT rowsChanged();
}

void DiffModel::request()
{
    if (!m_active)
        return;
    if (m_cancel)
        *m_cancel = true;
    if (m_left.isEmpty()) {
        clear();
        return;
    }
    m_cancel = std::make_shared<std::atomic_bool>(false);
    const quint64 gen = ++m_gen;
    m_status = QStringLiteral("working");
    Q_EMIT resultChanged();
    const QString left = m_left, right = m_right, revision = m_revision;
    const Cancel cancel = m_cancel;
    QPointer<DiffModel> self(this);
    fileutil::pool()->start([=] {
        auto out = std::make_shared<Result>();
        out->gen = gen;
        work(left, right, revision, cancel, *out);
        if (*cancel)
            return;
        fileutil::post([self, out] {
            if (self)
                self->apply(std::move(*out));
        });
    });
}

void DiffModel::apply(Result &&r)
{
    if (r.gen != m_gen)
        return;
    m_cancel.reset();
    beginResetModel();
    m_split = std::move(r.split);
    m_one = std::move(r.one);
    m_splitStarts = std::move(r.splitStarts);
    m_oneStarts = std::move(r.oneStarts);
    endResetModel();
    m_status = r.status;
    m_error = r.error;
    m_leftTitle = r.leftTitle;
    m_rightTitle = r.rightTitle;
    m_added = r.added;
    m_removed = r.removed;
    m_reads++;
    Q_EMIT resultChanged();
    Q_EMIT rowsChanged();
}

int DiffModel::nextChange(int row, int direction) const
{
    const auto &s = shownStarts();
    if (s.empty())
        return -1;
    if (direction >= 0) {
        auto it = std::upper_bound(s.begin(), s.end(), row);
        return it == s.end() ? s.front() : *it;
    }
    auto it = std::lower_bound(s.begin(), s.end(), row);
    return it == s.begin() ? s.back() : *(it - 1);
}

int DiffModel::changeAt(int row) const
{
    const auto &s = shownStarts();
    return int(std::upper_bound(s.begin(), s.end(), row) - s.begin()) - 1;
}

QVariantList DiffModel::overview() const
{
    const auto &rows = shown();
    const auto &s = shownStarts();
    QVariantList out;
    if (rows.empty())
        return out;
    const double total = double(rows.size());
    int lastBucket = -1;
    for (int start : s) {
        int end = start;
        bool del = false, add = false;
        while (size_t(end) < rows.size() && isChange(rows[size_t(end)].kind)) {
            const Kind k = rows[size_t(end)].kind;
            del |= k != Add;
            add |= k != Del;
            end++;
        }
        const int bucket = int(start / total * OverviewSpans);
        const QString kind = del && add ? QStringLiteral("change") : del ? QStringLiteral("del") : QStringLiteral("add");
        // more blocks than the strip has room for: one span a bucket
        if (bucket == lastBucket && !out.isEmpty()) {
            QVariantMap m = out.last().toMap();
            m[QStringLiteral("len")] = (end / total) - m[QStringLiteral("at")].toDouble();
            if (m[QStringLiteral("kind")].toString() != kind)
                m[QStringLiteral("kind")] = QStringLiteral("change");
            out.last() = m;
            continue;
        }
        lastBucket = bucket;
        out << QVariantMap{{QStringLiteral("at"), start / total}, {QStringLiteral("len"), (end - start) / total}, {QStringLiteral("kind"), kind}};
    }
    return out;
}

QVariantMap DiffModel::rowAt(int row) const
{
    QVariantMap m;
    const QModelIndex i = index(row, 0);
    if (!i.isValid())
        return m;
    const auto names = roleNames();
    for (auto it = names.cbegin(); it != names.cend(); ++it)
        m.insert(QString::fromLatin1(it.value()), data(i, it.key()));
    return m;
}
