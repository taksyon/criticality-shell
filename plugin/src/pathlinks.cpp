// plugin/src/pathlinks.cpp
// SPDX-License-Identifier: GPL-3.0-only
#include "pathlinks.h"
#include "codefiles.h"
#include "plainfile.h"

#include <QCoreApplication>
#include <QDateTime>
#include <QDir>
#include <QFileInfo>
#include <QPointer>
#include <QRegularExpression>
#include <QStringList>
#include <QThreadPool>
#include <QUrl>

#include <algorithm>
#include <atomic>
#include <utility>

namespace {

// a path kept this long is asked again the next time it is wanted (a file
// Claude has just written, or just removed); a miss sooner
constexpr qint64 kKeepThere = 120 * 1000;
constexpr qint64 kKeepMissing = 10 * 1000;
// at most this many asked at once, and kept: past it, the oldest go
constexpr int kMaxAsking = 128;
constexpr int kMaxKept = 4096;
// an ask refused (kMaxAsking at once) is tried again this much later
constexpr qint64 kRefusedAgain = 1000;
// nothing longer is a path anyone wrote in a reply
constexpr int kMaxPath = 1024;

std::atomic<bool> s_quitting{false};

// Two threads of their own: a stat on a mount that has stopped answering
// holds one, the file manager's pool none.
QThreadPool *pool()
{
    static QThreadPool *p = [] {
        // (never deleted: a thread stuck in a stat goes with the process)
        auto *made = new QThreadPool();
        made->setMaxThreadCount(2);
        made->setExpiryTimeout(30000);
        if (qApp)
            QObject::connect(qApp, &QCoreApplication::aboutToQuit, qApp, [made] {
                s_quitting = true;
                made->clear();
            });
        return made;
    }();
    return p;
}

// Not glued to what is before it (a word, a URL's "://"); then ~/, / or
// ./ ../ (or nothing, relative), the parts, and a :line (and :column).
const QRegularExpression &pattern()
{
    static const QRegularExpression re(
        QStringLiteral("(?<![\\w~/.\\-+@%=:])((?:~/|/|\\.\\.?/)?[\\w.+@%=,\\-]+(?:/[\\w.+@%=,\\-]*)*)(?::(\\d+)(?::\\d+)?)?"),
        QRegularExpression::UseUnicodePropertiesOption);
    return re;
}

// a name with an extension: README.md, a.cpp (not 1.2, not a word)
const QRegularExpression &named()
{
    static const QRegularExpression re(QStringLiteral("^[\\w+@=,\\-][\\w.+@=,\\-]*\\.[A-Za-z][A-Za-z0-9_]{0,9}$"),
                                       QRegularExpression::UseUnicodePropertiesOption);
    return re;
}

// the absolute path a token names, "" when it names none
QString resolve(QString token, const QString &folder)
{
    if (token.isEmpty() || token.size() > kMaxPath || token.startsWith(QLatin1String("//")))
        return {};
    QString base = folder;
    if (base.startsWith(QLatin1String("~/")) || base == QLatin1String("~"))
        base = QDir::homePath() + base.mid(1);
    if (token.startsWith(QLatin1String("~/")))
        token = QDir::homePath() + token.mid(1);
    else if (!token.startsWith(QLatin1Char('/'))) {
        // a bare word is no path: it needs a / in it or a name.ext
        const bool dotted = token.startsWith(QLatin1String("./")) || token.startsWith(QLatin1String("../"));
        if (!dotted && !token.contains(QLatin1Char('/')) && !named().match(token).hasMatch())
            return {};
        if (base.isEmpty() || !base.startsWith(QLatin1Char('/')))
            return {};
        token = base + QLatin1Char('/') + token;
    }
    const QString clean = QDir::cleanPath(token);
    return clean == QLatin1String("/") ? QString() : clean;
}

} // namespace

namespace pathlinks {

QList<Found> find(const QString &text, const QString &folder, bool whole)
{
    QList<Found> out;
    if (text.isEmpty())
        return out;
    auto it = pattern().globalMatch(text);
    int lead = 0;
    if (whole) {
        while (lead < text.size() && text.at(lead).isSpace())
            ++lead;
    }
    const int end = [&] {
        int e = text.size();
        while (whole && e > lead && text.at(e - 1).isSpace())
            --e;
        return e;
    }();
    while (it.hasNext()) {
        const QRegularExpressionMatch m = it.next();
        QString token = m.captured(1);
        int length = m.capturedLength(0);
        int line = m.captured(2).toInt();
        // a full stop or a comma after the path is the sentence's
        int cut = 0;
        while (!token.isEmpty() && (token.endsWith(QLatin1Char('.')) || token.endsWith(QLatin1Char(','))) && !token.endsWith(QLatin1String(".."))) {
            token.chop(1);
            ++cut;
        }
        if (cut > 0) {
            length = token.size();
            line = 0;
        }
        if (whole && (m.capturedStart(0) != lead || m.capturedStart(0) + length != end))
            continue;
        const QString path = resolve(token, folder);
        if (path.isEmpty())
            continue;
        out.append(Found{int(m.capturedStart(0)), length, path, line});
        if (out.size() >= 64)
            break;
    }
    return out;
}

Found fromHref(const QString &href, const QString &folder)
{
    QString h = href.trimmed();
    int line = 0;
    if (h.startsWith(QLatin1String("file:"), Qt::CaseInsensitive)) {
        const QUrl u(h);
        if (!u.isLocalFile())
            return {};
        // (#L42, or #42 as jdtls writes it)
        static const QRegularExpression frag(QStringLiteral("^L?(\\d+)"));
        const QRegularExpressionMatch f = frag.match(u.fragment());
        line = f.hasMatch() ? f.captured(1).toInt() : 0;
        h = u.toLocalFile();
    } else {
        // any other scheme (http, mailto) is not a path
        static const QRegularExpression scheme(QStringLiteral("^[A-Za-z][A-Za-z0-9+.\\-]*:(?!\\d)"));
        if (scheme.match(h).hasMatch())
            return {};
        static const QRegularExpression at(QStringLiteral("(?::(\\d+)(?::\\d+)?|#L(\\d+)(?:-L?\\d+)?)$"));
        const QRegularExpressionMatch m = at.match(h);
        if (m.hasMatch()) {
            line = (m.captured(1).isEmpty() ? m.captured(2) : m.captured(1)).toInt();
            h.chop(m.capturedLength(0));
        }
        h = QUrl::fromPercentEncoding(h.toUtf8());
    }
    const QString path = resolve(h, folder);
    if (path.isEmpty())
        return {};
    return Found{0, 0, path, line};
}

QString href(const QString &path, int line, bool dir)
{
    QUrl u = QUrl::fromLocalFile(path);
    if (line > 0 && !dir)
        u.setFragment(QStringLiteral("L%1").arg(line));
    return u.toString(QUrl::FullyEncoded);
}

} // namespace pathlinks

PathProbe *PathProbe::instance()
{
    // (never deleted either: a worker may still post to it at exit)
    static PathProbe *one = new PathProbe();
    return one;
}

PathProbe::PathProbe(QObject *parent) : QObject(parent)
{
    m_timer.setSingleShot(true);
    connect(&m_timer, &QTimer::timeout, this, &PathProbe::again);
}

PathProbe::State PathProbe::state(const QString &path)
{
    const State s = look(path);
    // not there (or not known yet): asked again when that runs out, if
    // anyone still waits on it then
    if (!there(s) && !s_quitting && !m_again.contains(path)) {
        const qint64 now = QDateTime::currentMSecsSinceEpoch();
        qint64 at = -1;
        if (!m_asking.contains(path)) {
            const auto it = m_known.constFind(path);
            // a miss still fresh runs out when it does; an ask refused
            // (kMaxAsking at once) is tried again soon
            if (it != m_known.cend() && it->state == Missing && now - it->at < kKeepMissing)
                at = it->at + kKeepMissing;
            else
                at = now + kRefusedAgain;
            arm(at, now);
        }
        m_again.insert(path, at);
    }
    return s;
}

void PathProbe::arm(qint64 at, qint64 now)
{
    const qint64 in = std::max<qint64>(0, at - now) + 50;
    if (!m_timer.isActive() || in < m_timer.remainingTime())
        m_timer.start(int(in));
}

// The misses that have run out: each said again (known), so whoever still
// waits on one asks for it (state), which asks the file system again and
// puts it back here while it is still not there. Nobody waiting: nothing
// asked, and the timer is not armed again.
void PathProbe::again()
{
    const qint64 now = QDateTime::currentMSecsSinceEpoch();
    QStringList ripe;
    qint64 next = -1;
    for (auto it = m_again.begin(); it != m_again.end();) {
        if (it.value() >= 0 && it.value() <= now) {
            ripe.append(it.key());
            it = m_again.erase(it);
            continue;
        }
        if (it.value() >= 0 && (next < 0 || it.value() < next))
            next = it.value();
        ++it;
    }
    if (next >= 0)
        arm(next, now);
    for (const QString &path : std::as_const(ripe))
        emit known(path);
}

PathProbe::State PathProbe::look(const QString &path)
{
    const qint64 now = QDateTime::currentMSecsSinceEpoch();
    const auto it = m_known.constFind(path);
    State had = Unknown;
    if (it != m_known.cend()) {
        had = it->state;
        if (now - it->at < (there(had) ? kKeepThere : kKeepMissing))
            return had;
    }
    if (m_asking.contains(path) || m_asking.size() >= kMaxAsking || s_quitting)
        return had;
    m_asking.insert(path);
    ++m_asked;
    QPointer<PathProbe> self(this);
    pool()->start([self, path] {
        // a stat, and for a plain file the first bytes (is it text?): a pipe
        // or a device is never opened (readPlainHead), and counts as none
        State s = Missing;
        const QFileInfo info(path);
        if (info.isDir())
            s = Dir;
        else if (info.isFile()) {
            QByteArray head;
            const criticality::PlainRead r = criticality::readPlainHead(path, 4096, &head);
            if (r == criticality::PlainRead::Ok)
                s = CodeFiles::sniff(head, path) == QLatin1String("binary") ? File : Text;
            else if (r == criticality::PlainRead::Unreadable)
                s = File;
        }
        if (s_quitting)
            return;
        QMetaObject::invokeMethod(self, [self, path, s] {
            if (!self)
                return;
            self->m_asking.remove(path);
            if (self->m_known.size() >= kMaxKept)
                self->m_known.clear();
            const State before = self->m_known.value(path).state;
            const qint64 now = QDateTime::currentMSecsSinceEpoch();
            self->m_known.insert(path, Entry{s, now});
            if (there(s))
                self->m_again.remove(path);
            else if (self->m_again.contains(path)) {
                self->m_again.insert(path, now + kKeepMissing);
                self->arm(now + kKeepMissing, now);
            }
            if (s != before)
                emit self->known(path);
        }, Qt::QueuedConnection);
    });
    return had;
}

QVariantMap PathLinks::target(const QString &href) const
{
    const pathlinks::Found f = pathlinks::fromHref(href, QString());
    if (f.path.isEmpty() || !href.startsWith(QLatin1String("file:"), Qt::CaseInsensitive))
        return {};
    const PathProbe::State s = PathProbe::instance()->state(f.path);
    if (!PathProbe::there(s))
        return {};
    return QVariantMap{
        {QStringLiteral("path"), f.path},
        {QStringLiteral("line"), s == PathProbe::Dir ? 0 : f.line},
        {QStringLiteral("dir"), s == PathProbe::Dir},
        {QStringLiteral("text"), s == PathProbe::Text},
    };
}

int PathLinks::asked() const
{
    return PathProbe::instance()->asked();
}

PathLink::PathLink(QObject *parent) : QObject(parent)
{
    connect(PathProbe::instance(), &PathProbe::known, this, [this](const QString &path) {
        if (path == m_waiting)
            update();
    });
}

void PathLink::setText(const QString &t)
{
    if (t == m_text)
        return;
    m_text = t;
    emit textChanged();
    update();
}

void PathLink::setFolder(const QString &f)
{
    if (f == m_folder)
        return;
    m_folder = f;
    emit folderChanged();
    update();
}

void PathLink::setActive(bool on)
{
    if (on == m_active)
        return;
    m_active = on;
    emit activeChanged();
    update();
}

void PathLink::update()
{
    QString made;
    m_waiting.clear();
    // (one line only: a block of several lines is code, whatever it holds)
    if (m_active && !m_text.trimmed().contains(QLatin1Char('\n'))) {
        const QList<pathlinks::Found> found = pathlinks::find(m_text, m_folder, true);
        if (found.size() == 1) {
            const pathlinks::Found &f = found.first();
            const PathProbe::State s = PathProbe::instance()->state(f.path);
            m_waiting = f.path;
            if (PathProbe::there(s))
                made = pathlinks::href(f.path, f.line, s == PathProbe::Dir);
        }
    }
    if (made == m_href)
        return;
    m_href = made;
    emit hrefChanged();
}
