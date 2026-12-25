// plugin/src/diffmodel.cpp
// SPDX-License-Identifier: GPL-3.0-only
#include "diffmodel.h"

#include "childprocess.h"
#include "fileutil.h"

#include <QCoreApplication>
#include <QFile>
#include <QFileInfo>
#include <QHash>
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
// Memory goes by rows more than by bytes: a Row is 112 bytes before its
// text (an empty line has none), and a short line's text is about another
// 100, so a million rows is about 210 MB, with the vector's growth and the
// raw output beside it at most a few hundred MB more. A line of git's
// output makes at most one row and two make at least one (a removed line
// and the added one paired with it), and a line of the file is one row
// when there is no difference: lines are counted as they come, and the
// comparison refused past this. (Unbounded, 16 MB of newlines compared
// with itself measured 3.5 GB.)
constexpr qsizetype RowCap = 1000000;
// git's own lines (diff, index, ---, +++, @@ of each file) let through on
// top of the cap as it reads; parse() counts rows exactly
constexpr qsizetype HeaderSlack = 4096;
// what is kept of git's error output: only its first line is shown
constexpr qsizetype ErrCap = 64 * 1024;
// a line is cut at this many characters (after its tabs are expanded):
// laying out a line of 1.5 million characters held the shell for 22 s,
// and the word marks of a pair cost eight bytes a character in tokens
constexpr qsizetype LineChars = 5000;
// the word marks of a pair are worked out only while the two lines'
// differing middles are this small (tokens times tokens); past it the
// whole of each line is marked
constexpr qsizetype WordCells = 250000;
constexpr int OverviewSpans = 400;

// Characters held in all rows' text, both sides (a line the same on both
// sides is held once) and two for each word mark's int: 100 million are
// 200 MB as UTF-16. The row cap alone does not bound this: a tab is
// expanded to as many as four spaces before a line is cut at LineChars,
// so 85 MB of tabs became 1.2 GB. Past it the comparison is refused.
constexpr qsizetype CharCap = 100 * 1000 * 1000;

// Settings that make git run a program of the repository's choosing, each
// turned off through the environment (GIT_CONFIG_COUNT outranks every
// config file): a file inside a downloaded repository is only read, never
// a reason to run that repository's code. core.fsmonitor and a hook path
// are fixed names; filter drivers are named by the repository, so the
// ones its config (with includes) defines are listed first, by a run of
// git config that itself runs nothing, and each emptied (git skips an
// empty filter command). --no-ext-diff and --no-textconv cover the diff
// drivers. dir is where the run's own git finds its repository ("" for
// the shell's working folder, as --no-index runs are).
QProcessEnvironment gitEnvironment(const QString &dir)
{
    QProcessEnvironment env = criticality::scrubbedEnvironment();
    QList<std::pair<QString, QString>> off{{QStringLiteral("core.fsmonitor"), QStringLiteral("false")},
                                           {QStringLiteral("core.hooksPath"), QStringLiteral("/dev/null")}};
    QProcess list;
    list.setProcessEnvironment(env);
    criticality::dieWithParent(list);
    QStringList args;
    if (!dir.isEmpty())
        args << QStringLiteral("-C") << dir;
    args << QStringLiteral("config") << QStringLiteral("--includes") << QStringLiteral("-z") << QStringLiteral("--name-only")
         << QStringLiteral("--get-regexp") << QStringLiteral("^filter\\..*\\.(clean|smudge|process)$");
    list.start(QStringLiteral("git"), args, QIODevice::ReadOnly);
    QByteArray names;
    if (list.waitForStarted(5000)) {
        list.closeWriteChannel();
        // (a config of a megabyte of filter names is not read further)
        while (list.state() != QProcess::NotRunning && names.size() < 1024 * 1024) {
            list.waitForReadyRead(100);
            names += list.readAllStandardOutput();
        }
        criticality::killGroup(list, SIGKILL);
        list.waitForFinished(1000);
        names += list.readAllStandardOutput();
    }
    for (const QByteArray &n : names.split('\0'))
        if (!n.isEmpty())
            off.append({QString::fromUtf8(n), QString()});
    for (const auto &k : std::as_const(off)) {
        const QString i = QString::number(&k - off.constData());
        env.insert(QStringLiteral("GIT_CONFIG_KEY_") + i, k.first);
        env.insert(QStringLiteral("GIT_CONFIG_VALUE_") + i, k.second);
    }
    env.insert(QStringLiteral("GIT_CONFIG_COUNT"), QString::number(off.size()));
    return env;
}

struct Run
{
    int code = -1;
    QByteArray out;
    QString err;
    bool tooBig = false;
};

// envs, where given, holds the environment made for each folder in this
// request: its config cannot change between the runs of one request, so
// the git config run that lists its filters is made once, not per run
Run git(const QStringList &args, const Cancel &cancel, QHash<QString, QProcessEnvironment> *envs = nullptr)
{
    Run r;
    QProcess p;
    const qsizetype at = args.indexOf(QStringLiteral("-C"));
    const QString dir = at >= 0 && at + 1 < args.size() ? args.at(at + 1) : QString();
    if (!envs) {
        p.setProcessEnvironment(gitEnvironment(dir));
    } else {
        auto e = envs->constFind(dir);
        if (e == envs->constEnd())
            e = envs->insert(dir, gitEnvironment(dir));
        p.setProcessEnvironment(*e);
    }
    criticality::dieWithParent(p);
    p.start(QStringLiteral("git"), args, QIODevice::ReadOnly);
    if (!p.waitForStarted(5000)) {
        r.err = QStringLiteral("git did not start");
        return r;
    }
    p.closeWriteChannel();
    QByteArray err;
    qsizetype lines = 0;
    // read as it comes, so the caps are tested on what is held, a pipe's
    // worth at a time, never on the whole
    auto take = [&] {
        const QByteArray chunk = p.readAllStandardOutput();
        lines += chunk.count('\n');
        r.out += chunk;
        const QByteArray e = p.readAllStandardError();
        if (err.size() < ErrCap)
            err += e.left(ErrCap - err.size());
        // (a removed line and the added one paired with it make one row)
        return r.out.size() <= OutputCap && lines <= 2 * RowCap + HeaderSlack;
    };
    while (p.state() != QProcess::NotRunning) {
        p.waitForReadyRead(100);
        const bool fits = take();
        if (*cancel || !fits) {
            r.tooBig = !*cancel;
            criticality::killGroup(p, SIGKILL);
            p.waitForFinished(1000);
            return r;
        }
    }
    if (!take()) {
        r.tooBig = true;
        return r;
    }
    r.err = QString::fromUtf8(err).trimmed();
    r.code = p.exitStatus() == QProcess::NormalExit ? p.exitCode() : -1;
    return r;
}

// tabs to four-column stops, and no carriage return; cut at LineChars
QString expand(QByteArrayView bytes, bool *cut = nullptr)
{
    // (four bytes of UTF-8 make at least one character)
    const qsizetype taken = std::min<qsizetype>(bytes.size(), LineChars * 4 + 4);
    const QString s = QString::fromUtf8(bytes.first(taken));
    QString out;
    out.reserve(std::min<qsizetype>(s.size(), LineChars + 4));
    for (QChar c : s) {
        if (out.size() >= LineChars && !c.isLowSurrogate()) {
            out.append(QChar(0x2026));
            if (cut)
                *cut = true;
            return out;
        }
        if (c == u'\t') {
            const int n = 4 - int(out.size() % 4);
            out.append(QString(n, u' '));
        } else if (c != u'\r') {
            out.append(c);
        }
    }
    // (only when what was dropped, carriage returns, made it short)
    if (taken < bytes.size()) {
        out.append(QChar(0x2026));
        if (cut)
            *cut = true;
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

DiffModel::Kind kindIn(const std::vector<Row> &split, quint32 e)
{
    const DiffModel::Kind k = split[e >> 1].kind;
    if (!isChange(k))
        return k;
    return (e & 1) ? DiffModel::Add : DiffModel::Del;
}

template<typename KindAt>
std::vector<int> startsOf(size_t count, KindAt kindAt)
{
    std::vector<int> s;
    bool before = false;
    for (size_t i = 0; i < count; i++) {
        const bool now = isChange(kindAt(i));
        if (now && !before)
            s.push_back(int(i));
        before = now;
    }
    return s;
}

// the strip beside the view: one span a change block, and one a bucket
// when there are more blocks than the strip has room for
template<typename KindAt>
std::vector<DiffModel::Span> spansOf(size_t count, const std::vector<int> &starts, KindAt kindAt)
{
    std::vector<DiffModel::Span> out;
    if (count == 0)
        return out;
    const double total = double(count);
    int lastBucket = -1;
    for (int start : starts) {
        size_t end = size_t(start);
        bool del = false, add = false;
        while (end < count && isChange(kindAt(end))) {
            const DiffModel::Kind k = kindAt(end);
            del |= k != DiffModel::Add;
            add |= k != DiffModel::Del;
            end++;
        }
        const int bucket = int(start / total * OverviewSpans);
        const DiffModel::Kind kind = del && add ? DiffModel::Change : del ? DiffModel::Del : DiffModel::Add;
        if (bucket == lastBucket && !out.empty()) {
            DiffModel::Span &m = out.back();
            m.len = end / total - m.at;
            if (m.kind != kind)
                m.kind = DiffModel::Change;
            continue;
        }
        lastBucket = bucket;
        out.push_back({start / total, (end - start) / total, kind});
    }
    return out;
}

// one column: a block's removed lines, then its added ones, as indexes
// into the side-by-side rows (no row is copied)
std::vector<quint32> unify(const std::vector<Row> &split)
{
    std::vector<quint32> out;
    out.reserve(split.size() + split.size() / 4);
    size_t i = 0;
    while (i < split.size()) {
        if (!isChange(split[i].kind)) {
            out.push_back(quint32(i++) << 1);
            continue;
        }
        size_t end = i;
        while (end < split.size() && isChange(split[end].kind))
            end++;
        for (size_t k = i; k < end; k++)
            if (split[k].lno > 0)
                out.push_back(quint32(k) << 1);
        for (size_t k = i; k < end; k++)
            if (split[k].rno > 0)
                out.push_back((quint32(k) << 1) | 1);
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

// a name from a "--- " or "+++ " line. git puts a name with a control
// character, a quote or a backslash in double quotes with C escapes (a
// newline as \n, a byte as \ooo); a plain name may have a tab after it.
QString unquote(QByteArrayView line)
{
    if (!line.startsWith('"')) {
        const qsizetype tab = line.indexOf('\t');
        return QString::fromUtf8(tab >= 0 ? line.first(tab) : line).trimmed();
    }
    QByteArray out;
    for (qsizetype i = 1; i < line.size(); i++) {
        const char c = line.at(i);
        if (c == '"')
            break;
        if (c != '\\' || i + 1 >= line.size()) {
            out += c;
            continue;
        }
        const char e = line.at(++i);
        if (e >= '0' && e <= '7') {
            int v = 0;
            int n = 0;
            while (n < 3 && i < line.size() && line.at(i) >= '0' && line.at(i) <= '7') {
                v = v * 8 + (line.at(i) - '0');
                i++;
                n++;
            }
            i--;
            out += char(v & 0xff);
            continue;
        }
        switch (e) {
        case 'n': out += '\n'; break;
        case 't': out += '\t'; break;
        case 'r': out += '\r'; break;
        case 'a': out += '\a'; break;
        case 'b': out += '\b'; break;
        case 'f': out += '\f'; break;
        case 'v': out += '\v'; break;
        default: out += e;
        }
    }
    return QString::fromUtf8(out);
}

// git's unified diff, with the whole file as context, into side-by-side
// rows: each removed line paired with an added one in order, the rest
// left on one side. False when there would be more than RowCap rows.
bool parse(const QByteArray &text, DiffModel::Result &out, const Cancel &cancel)
{
    std::vector<Section> secs;
    std::vector<Row> dels, adds;
    int lno = 0, rno = 0;
    bool inHunk = false;
    // rows made so far, the waiting pairs counted as the larger side
    qsizetype made = 0;
    // characters held, as CharCap counts them
    qsizetype chars = 0;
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
                r.lcut = dels[k].lcut;
                r.rcut = adds[k].rcut;
                wordMarks(r);
                chars += 2 * (r.lm.size() + r.rm.size());
                // the two differ past where they were cut
                if (r.lm.isEmpty() && r.rm.isEmpty() && (r.lcut || r.rcut)) {
                    if (r.lcut)
                        addMark(r.lm, int(r.l.size()) - 1, 1);
                    if (r.rcut)
                        addMark(r.rm, int(r.r.size()) - 1, 1);
                }
            } else if (k < dels.size()) {
                r = std::move(dels[k]);
            } else {
                r = std::move(adds[k]);
            }
            rows.push_back(std::move(r));
        }
        made += qsizetype(n);
        dels.clear();
        adds.clear();
    };
    auto tooMany = [&] {
        return made + qsizetype(std::max(dels.size(), adds.size())) + qsizetype(secs.size()) > RowCap || chars > CharCap;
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
            return true;
        if (tooMany())
            return false;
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
                made++;
            }
            inHunk = true;
            continue;
        }
        if (!inHunk) {
            if (line.startsWith("--- "))
                sec.from = unquote(line.mid(4));
            else if (line.startsWith("+++ "))
                sec.to = unquote(line.mid(4));
            else if (line.startsWith("Binary files") || line.startsWith("new file") || line.startsWith("deleted file")
                     || line.startsWith("old mode") || line.startsWith("new mode") || line.startsWith("rename ")
                     || line.startsWith("similarity")) {
                sec.notes << expand(line);
                chars += sec.notes.last().size();
                made++;
            }
            continue;
        }
        if (line.isEmpty())
            continue;
        const char c = line.at(0);
        bool cut = false;
        const QString body = expand(line.mid(1), &cut);
        chars += body.size();
        if (c == ' ') {
            flush();
            Row r;
            r.kind = DiffModel::Same;
            r.lno = lno++;
            r.rno = rno++;
            r.l = body;
            r.r = body;
            r.lcut = r.rcut = cut;
            sec.rows.push_back(std::move(r));
            made++;
        } else if (c == '-') {
            if (!adds.empty())
                flush();
            Row r;
            r.kind = DiffModel::Del;
            r.lno = lno++;
            r.l = body;
            r.lcut = cut;
            dels.push_back(std::move(r));
            out.removed++;
        } else if (c == '+') {
            Row r;
            r.kind = DiffModel::Add;
            r.rno = rno++;
            r.r = body;
            r.rcut = cut;
            adds.push_back(std::move(r));
            out.added++;
        }
        // "\ No newline at end of file" and the like: nothing to show
    }
    flush();
    if (tooMany())
        return false;
    const bool titled = secs.size() > 1;
    size_t all = 0;
    for (const Section &sec : secs)
        all += sec.rows.size() + size_t(sec.notes.size()) + (titled ? 1 : 0);
    out.split.reserve(all);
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
        // (each file's rows are let go as they are moved, not all at the end)
        std::vector<Row>().swap(s.rows);
    }
    return true;
}

// a file with no difference: all of it, the same on both sides. The file
// is read no further than the caps: it may have grown since git read it.
enum class Read { Ok, Failed, TooBig };
Read readSame(const QString &path, DiffModel::Result &out)
{
    QFile f(path);
    if (!QFileInfo(path).isFile())
        return Read::Ok;
    if (!f.open(QIODevice::ReadOnly))
        return Read::Failed;
    const QByteArray all = f.read(OutputCap + 1);
    if (all.size() > OutputCap || all.count('\n') > RowCap)
        return Read::TooBig;
    qsizetype pos = 0;
    int n = 1;
    qsizetype chars = 0;
    // (the line after a last newline is not a line)
    while (pos < all.size()) {
        qsizetype nl = all.indexOf('\n', pos);
        if (nl < 0)
            nl = all.size();
        Row r;
        r.kind = DiffModel::Same;
        r.lno = r.rno = n++;
        r.l = r.r = expand(QByteArrayView(all.constData() + pos, nl - pos));
        // (the two sides share one string)
        chars += r.l.size();
        if (chars > CharCap) {
            out.split.clear();
            return Read::TooBig;
        }
        out.split.push_back(std::move(r));
        pos = nl + 1;
    }
    return Read::Ok;
}

void work(const QString &left, const QString &right, const QString &revision, const Cancel &cancel, DiffModel::Result &out)
{
    // (no fsmonitor, pager or submodule walk of a repository's: ChannelCheck
    // has GitTrust pass the repository first, these are the second line)
    const QStringList common{QStringLiteral("--no-optional-locks"), QStringLiteral("-c"), QStringLiteral("core.quotePath=false"),
                             QStringLiteral("-c"), QStringLiteral("core.fsmonitor=false"), QStringLiteral("-c"), QStringLiteral("core.pager=cat"),
                             QStringLiteral("-c"), QStringLiteral("submodule.recurse=false"), QStringLiteral("-c"), QStringLiteral("diff.ignoreSubmodules=all")};
    const QStringList opts{QStringLiteral("diff"), QStringLiteral("--no-color"), QStringLiteral("--no-ext-diff"), QStringLiteral("--no-textconv"),
                           QStringLiteral("--ignore-submodules=all"),
                           // no a/ and b/: an absolute path keeps its first slash
                           QStringLiteral("--no-prefix"), QStringLiteral("-U99999999")};
    const QFileInfo li(left);
    if (!li.exists()) {
        out.status = QStringLiteral("error");
        out.error = QStringLiteral("No such file: ") + left;
        return;
    }
    // (a pipe is never read to its end: git waited on one for ever, and a
    // device is no file to compare)
    if (!li.isFile() && !li.isDir()) {
        out.status = QStringLiteral("error");
        out.error = QStringLiteral("Not a file or a folder: ") + left;
        return;
    }
    Run r;
    if (!right.isEmpty()) {
        const QFileInfo ri(right);
        if (!ri.exists()) {
            out.status = QStringLiteral("error");
            out.error = QStringLiteral("No such file: ") + right;
            return;
        }
        if (!ri.isFile() && !ri.isDir()) {
            out.status = QStringLiteral("error");
            out.error = QStringLiteral("Not a file or a folder: ") + right;
            return;
        }
        out.leftTitle = left;
        out.rightTitle = right;
        // (from /, with whole paths: run in the shell's folder or by the
        // files, git would read that repository's config and attributes)
        r = git(common + QStringList{QStringLiteral("-C"), QStringLiteral("/")} + opts
                    + QStringList{QStringLiteral("--no-index"), QStringLiteral("--"), li.absoluteFilePath(), QFileInfo(right).absoluteFilePath()},
                cancel);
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
        QHash<QString, QProcessEnvironment> envs;
        Run inside = git(common + at + QStringList{QStringLiteral("rev-parse"), QStringLiteral("--verify"), QStringLiteral("--quiet"), rev + QStringLiteral("^{commit}")}, cancel, &envs);
        if (*cancel)
            return;
        if (inside.code != 0) {
            Run tree = git(common + at + QStringList{QStringLiteral("rev-parse"), QStringLiteral("--is-inside-work-tree")}, cancel, &envs);
            out.status = QStringLiteral("error");
            out.error = tree.code != 0 ? QStringLiteral("Not in a git repository: ") + li.absoluteFilePath() : QStringLiteral("No such revision: ") + rev;
            return;
        }
        if (li.isFile()) {
            Run there = git(common + at + QStringList{QStringLiteral("cat-file"), QStringLiteral("-e"), rev + QStringLiteral(":./") + name}, cancel, &envs);
            if (*cancel)
                return;
            if (there.code != 0) {
                out.status = QStringLiteral("error");
                out.error = QStringLiteral("Not in ") + rev + QStringLiteral(": ") + li.fileName();
                return;
            }
        }
        r = git(common + at + opts + QStringList{rev, QStringLiteral("--"), name}, cancel, &envs);
    }
    if (*cancel)
        return;
    const QString tooBig = QStringLiteral("Too large to compare: more than %1 lines, %2 MB, or %3 million characters once tabs are spread")
                               .arg(RowCap)
                               .arg(OutputCap / (1024 * 1024))
                               .arg(CharCap / 1000000);
    if (r.tooBig || r.code != 0) {
        out.status = QStringLiteral("error");
        out.error = r.tooBig ? tooBig : (r.err.isEmpty() ? QStringLiteral("git could not compare them") : r.err.section(u'\n', 0, 0));
        return;
    }
    if (r.out.isEmpty()) {
        out.status = QStringLiteral("same");
        const Read got = readSame(left, out);
        if (got != Read::Ok) {
            out.status = QStringLiteral("error");
            out.error = got == Read::TooBig ? tooBig : QStringLiteral("Could not read ") + left;
            out.split.clear();
            return;
        }
    } else {
        const bool fits = parse(r.out, out, cancel);
        // the text is no longer needed: free it before the layouts are made
        r.out = QByteArray();
        if (*cancel)
            return;
        if (!fits) {
            out.split = {};
            out.added = out.removed = 0;
            out.status = QStringLiteral("error");
            out.error = tooBig;
            return;
        }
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
    const auto &split = out.split;
    const auto &one = out.one;
    auto splitKind = [&](size_t i) { return split[i].kind; };
    auto oneKind = [&](size_t i) { return kindIn(split, one[i]); };
    out.splitStarts = startsOf(split.size(), splitKind);
    out.oneStarts = startsOf(one.size(), oneKind);
    out.splitSpans = spansOf(split.size(), out.splitStarts, splitKind);
    out.oneSpans = spansOf(one.size(), out.oneStarts, oneKind);
}

// rows freed off the GUI thread: a million of them take tens of
// milliseconds to free, and the shell would stop answering for as long
void freeElsewhere(std::vector<Row> &&rows)
{
    // (at exit the pool may be gone: the rows go here, with the process)
    if (rows.empty() || !qApp || QCoreApplication::closingDown())
        return;
    auto held = std::make_shared<std::vector<Row>>(std::move(rows));
    fileutil::pool()->start([held]() mutable { held.reset(); });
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
    freeElsewhere(std::move(m_split));
}

void DiffModel::letGo()
{
    freeElsewhere(std::move(m_split));
    m_split = {};
    m_one = {};
    m_splitStarts = {};
    m_oneStarts = {};
    m_splitSpans = {};
    m_oneSpans = {};
}

int DiffModel::rowCount(const QModelIndex &parent) const
{
    return parent.isValid() ? 0 : shownCount();
}

QVariant DiffModel::data(const QModelIndex &index, int role) const
{
    if (!index.isValid() || index.row() < 0 || index.row() >= shownCount())
        return {};
    const size_t at = size_t(index.row());
    // in the unified layout a change row shows one half of its pair
    const quint32 e = m_unified ? m_one[at] : quint32(at) << 1;
    const Row &r = m_split[e >> 1];
    const Kind kind = m_unified ? kindIn(m_split, e) : r.kind;
    const bool half = m_unified && isChange(r.kind);
    const bool leftHalf = !half || kind == Del;
    const bool rightHalf = !half || kind == Add;
    switch (role) {
    case KindRole: {
        static const char *names[] = {"same", "change", "del", "add", "file", "note"};
        return QString::fromLatin1(names[kind]);
    }
    case LeftNoRole:
        return leftHalf ? r.lno : 0;
    case RightNoRole:
        return rightHalf ? r.rno : 0;
    case LeftTextRole:
        return leftHalf ? r.l : QString();
    case RightTextRole:
        return rightHalf ? r.r : QString();
    case LeftMarksRole:
        return QVariant::fromValue(leftHalf ? r.lm : QList<int>());
    case RightMarksRole:
        return QVariant::fromValue(rightHalf ? r.rm : QList<int>());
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
    letGo();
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
    letGo();
    m_split = std::move(r.split);
    m_one = std::move(r.one);
    m_splitStarts = std::move(r.splitStarts);
    m_oneStarts = std::move(r.oneStarts);
    m_splitSpans = std::move(r.splitSpans);
    m_oneSpans = std::move(r.oneSpans);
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
    static const char *names[] = {"same", "change", "del", "add", "file", "note"};
    QVariantList out;
    for (const Span &m : m_unified ? m_oneSpans : m_splitSpans)
        out << QVariantMap{{QStringLiteral("at"), m.at}, {QStringLiteral("len"), m.len}, {QStringLiteral("kind"), QString::fromLatin1(names[m.kind])}};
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
