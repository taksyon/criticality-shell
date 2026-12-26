// plugin/src/logger.cpp
// SPDX-License-Identifier: GPL-3.0-only
#include "logger.h"
#include "lastcall.h"

#include <QByteArray>
#include <QCoreApplication>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QSet>
#include <QTimer>

#include <algorithm>
#include <atomic>
#include <chrono>
#include <condition_variable>
#include <cstdio>
#include <cstring>
#include <ctime>
#include <deque>
#include <memory>
#include <mutex>
#include <thread>
#include <vector>

#include <cerrno>
#include <csignal>
#include <fcntl.h>
#include <sys/stat.h>
#include <unistd.h>

#ifndef CRITICALITY_VERSION
#define CRITICALITY_VERSION "unknown"
#endif

namespace {

enum Level : int { Debug = 0, Info = 1, Warn = 2, Error = 3 };

constexpr char LevelChar[] = {'D', 'I', 'W', 'E'};
// past this many lines in one second the rest are counted, not written
constexpr int RateCap = 200;
// lines tail() can give back
constexpr size_t RecentMax = 500;
// write out once the buffer holds this much, without waiting for the tick
constexpr qsizetype BufferMax = 64 * 1024;
// what's kept from before start() (the settings aren't in yet)
constexpr qsizetype PendingMax = 256 * 1024;
// how long a shell told to go waits for its main thread to take the last
// call, and for that to be done once it has (hypr/restart.sh waits three
// seconds for the process to be gone)
constexpr int AnswerMs = 1500;
constexpr int WriteMs = 2500;

qint64 monoMs()
{
    using namespace std::chrono;
    return duration_cast<milliseconds>(steady_clock::now().time_since_epoch()).count();
}

QByteArray stamp()
{
    timespec ts{};
    clock_gettime(CLOCK_REALTIME, &ts);
    tm t{};
    localtime_r(&ts.tv_sec, &t);
    char buf[40];
    const int n = std::snprintf(buf, sizeof buf, "%04d-%02d-%02d %02d:%02d:%02d.%03ld", t.tm_year + 1900,
                                t.tm_mon + 1, t.tm_mday, t.tm_hour, t.tm_min, t.tm_sec, ts.tv_nsec / 1000000);
    return QByteArray(buf, n);
}

QByteArray readFile(const QString &path, qint64 tailBytes = 0)
{
    QFile f(path);
    if (!f.open(QIODevice::ReadOnly))
        return {};
    if (tailBytes > 0 && f.size() > tailBytes)
        f.seek(f.size() - tailBytes);
    return tailBytes > 0 ? f.readAll() : f.read(4096);
}

QString bootId()
{
    return QString::fromLatin1(readFile(QStringLiteral("/proc/sys/kernel/random/boot_id")).trimmed()).remove(u'-');
}

// "quickshell 0.3.2, " (the version only if the app gives one)
QByteArray runnerName()
{
    QByteArray out = QCoreApplication::applicationName().toUtf8();
    const QByteArray version = QCoreApplication::applicationVersion().toUtf8();
    if (!version.isEmpty())
        out += ' ' + version;
    return out.isEmpty() ? out : out + ", ";
}

int levelFromName(const QString &name)
{
    const QString n = name.trimmed().toLower();
    if (n == u"debug")
        return Debug;
    if (n == u"warn" || n == u"warning")
        return Warn;
    if (n == u"error")
        return Error;
    return Info;
}

// a line written lately, and how often it came again since
struct Seen
{
    int level;
    QString category;
    QString message;
    int repeats;
};
// how many of those are watched for repeats
constexpr size_t SeenMax = 8;

// The log itself: one per process, never destroyed (Qt messages can come
// from other threads until the very end).
class Sink
{
public:
    static Sink &get()
    {
        static Sink *sink = new Sink;
        return *sink;
    }

    // ---- settings (atomics: read without the lock on every message)
    std::atomic<int> level{Info};
    std::atomic<bool> anyDebugCategories{false};
    std::atomic<int> heartbeatSec{60};
    std::atomic<int> stallSec{5};
    std::atomic<qint64> maxBytes{2048 * 1024};
    std::atomic<int> keep{3};

    QString path;
    // how the session before this one ended, worked out in start(): "" (it
    // logged its stop, or there was none), "crashed" (no stop, this boot) or
    // "machine" (no stop, and the machine has booted since)
    QString previousEnd;
    // the last line that session wrote: "2026-12-15 05:03:40.117"
    QString previousLast;
    const QByteArray bornAt = stamp();

    // The least a line is written at: the shell's own go by `level`; Qt's
    // and Quickshell's never below warnings (their info and debug are
    // chatter: a line per IPC call, every D-Bus property). A category in
    // `debugCategories` is written down to debug either way.
    int floorFor(bool fromQt) const
    {
        const int l = level.load(std::memory_order_relaxed);
        return fromQt ? std::max<int>(l, Warn) : l;
    }

    // cheap pre-check, before a message is even turned into a string
    bool mightWant(int lvl, bool fromQt) const
    {
        return lvl >= floorFor(fromQt) || anyDebugCategories.load(std::memory_order_relaxed);
    }

    void setDebugCategories(const QStringList &cats)
    {
        std::lock_guard lock(m_mutex);
        m_debugCats = QSet<QString>(cats.begin(), cats.end());
        anyDebugCategories = !m_debugCats.isEmpty();
    }

    QStringList debugCategories() const
    {
        std::lock_guard lock(m_mutex);
        return QStringList(m_debugCats.begin(), m_debugCats.end());
    }

    bool wants(const QString &category) const
    {
        if (level.load() <= Debug)
            return true;
        std::lock_guard lock(m_mutex);
        return listedLocked(category);
    }

    // `fromQt`: a Qt message (see floorFor). `echo`: also say it on stderr
    // (Qt's own messages already are)
    void log(int lvl, const QString &category, const QString &message, bool fromQt = false, bool echo = false)
    {
        if (!mightWant(lvl, fromQt))
            return;
        {
            std::lock_guard lock(m_mutex);
            if (lvl < floorFor(fromQt) && !listedLocked(category))
                return;
            if (m_started && m_fd < 0)
                return; // turned off
            appendLocked(lvl, category, message);
        }
        if (echo && lvl >= Warn)
            std::fprintf(stderr, "criticality %c [%s] %s\n", LevelChar[lvl], qUtf8Printable(category),
                         qUtf8Printable(message));
    }

    bool enabled() const
    {
        std::lock_guard lock(m_mutex);
        return m_enabled;
    }

    bool started() const
    {
        std::lock_guard lock(m_mutex);
        return m_started;
    }

    void setEnabled(bool on)
    {
        std::lock_guard lock(m_mutex);
        if (on == m_enabled)
            return;
        m_enabled = on;
        if (!m_started)
            return;
        if (on) {
            openLocked();
            writeLineLocked(Info, QStringLiteral("log"), QStringLiteral("logging turned on"));
        } else {
            writeLineLocked(Info, QStringLiteral("log"), QStringLiteral("logging turned off"));
            writeOutLocked();
            closeLocked();
        }
    }

    void start()
    {
        std::lock_guard lock(m_mutex);
        if (m_started) {
            writeLineLocked(Info, QStringLiteral("log"), QStringLiteral("shell config reloaded"));
            return;
        }
        m_started = true;
        if (!m_enabled || path.isEmpty()) {
            m_buffer.clear();
        } else {
            const QString previous = previousSessionLocked();
            openLocked();
            // the start line goes first, stamped with when the process got here
            m_buffer.prepend(bornAt + " I [log] ==== start pid=" +
                             QByteArray::number(QCoreApplication::applicationPid()) + " boot=" + bootId().toLatin1() +
                             " criticality-shell " CRITICALITY_VERSION ", " + runnerName() + "Qt " + qVersion() +
                             '\n');
            if (!previous.isEmpty())
                writeLineLocked(Warn, QStringLiteral("log"), previous);
            writeOutLocked();
        }

        auto *app = QCoreApplication::instance();
        m_tick = new QTimer(app);
        m_tick->setInterval(1000);
        // a coarse timer may run 5% late on its own, which reads as lag
        m_tick->setTimerType(Qt::PreciseTimer);
        QObject::connect(m_tick, &QTimer::timeout, app, [this] { tick(); });
        m_tick->start();
        m_lastTick = m_lastHeartbeat = monoMs();
        m_beat = m_lastTick;
        QObject::connect(app, &QCoreApplication::aboutToQuit, app, [this] { stop(); });
        m_watchdog = std::thread([this] { watch(); });
        watchSignals();
    }

    // ---- being told to go: SIGTERM is how a shell usually ends (the
    // session stopping at logout or shutdown, a restart's pkill), and by
    // default it kills the process where it stands: no stop line, so every
    // shutdown would read as the machine going down under the shell, and
    // what waited to be written lost. So: the handler passes the signal to a
    // thread, which logs the stop, has the main thread make the last call
    // (LastCall), and lets the signal do what it would have. A main thread
    // that is stuck is waited for a moment, no more.

    static inline int signalPipe[2] = {-1, -1};

    static void onSignal(int sig)
    {
        const int saved = errno;
        const unsigned char byte = static_cast<unsigned char>(sig);
        if (::write(signalPipe[1], &byte, 1) < 0) {
            // nobody to tell: go at once
            ::signal(sig, SIG_DFL);
            ::raise(sig);
        }
        errno = saved;
    }

    void watchSignals()
    {
        if (::pipe2(signalPipe, O_CLOEXEC) != 0)
            return;
        bool any = false;
        for (const int sig : {SIGTERM, SIGINT, SIGHUP}) {
            // only where nothing else has taken the signal over
            struct sigaction old {};
            if (::sigaction(sig, nullptr, &old) != 0 || (old.sa_flags & SA_SIGINFO) || old.sa_handler != SIG_DFL)
                continue;
            struct sigaction act {};
            act.sa_handler = &Sink::onSignal;
            sigemptyset(&act.sa_mask);
            act.sa_flags = SA_RESTART;
            any = ::sigaction(sig, &act, nullptr) == 0 || any;
        }
        if (!any)
            return;
        std::thread([this] {
            unsigned char byte = 0;
            ssize_t n;
            while ((n = ::read(signalPipe[0], &byte, 1)) < 0 && errno == EINTR) {
            }
            if (n != 1)
                return;
            const int sig = byte;
            // (before the call: should the rest go wrong, this was a stop)
            sayStop(sig);
            lastCall();
            // never wait long for the lock: going is what matters
            if (std::unique_lock lock(m_mutex, std::defer_lock); lockSoon(lock)) {
                flushRepeatsLocked();
                writeOutLocked();
                closeLocked();
            }
            ::signal(sig, SIG_DFL);
            ::kill(::getpid(), sig);
        }).detach();
    }

    // the stop line, written out: once, by whoever hears of the stop first
    void sayStop(int sig)
    {
        std::unique_lock lock(m_mutex, std::defer_lock);
        if (!lockSoon(lock))
            return;
        sayStopLocked(sig);
        writeOutLocked();
    }

    void flush()
    {
        std::lock_guard lock(m_mutex);
        flushRepeatsLocked();
        writeOutLocked();
    }

    QString tail(int lines) const
    {
        std::lock_guard lock(m_mutex);
        const size_t n = std::min<size_t>(std::max(lines, 0), m_recent.size());
        QByteArray out;
        for (size_t i = m_recent.size() - n; i < m_recent.size(); ++i)
            out += m_recent[i];
        return QString::fromUtf8(out);
    }

private:
    Sink()
    {
        const QByteArray env = qgetenv("CRITICALITY_LOG");
        if (env == "off" || env == "0") {
            path.clear();
        } else if (!env.isEmpty()) {
            path = QString::fromLocal8Bit(env);
        } else {
            QString state = qEnvironmentVariable("XDG_STATE_HOME");
            if (state.isEmpty())
                state = QDir::homePath() + QStringLiteral("/.local/state");
            path = state + QStringLiteral("/criticality/shell.log");
        }
    }

    // the lock, or not after a quarter of a second
    static bool lockSoon(std::unique_lock<std::mutex> &lock)
    {
        for (int i = 0; i < 25 && !lock.try_lock(); ++i)
            std::this_thread::sleep_for(std::chrono::milliseconds(10));
        return lock.owns_lock();
    }

    // (the signal's thread) The last call, made on the main thread, which
    // goes no further then: what it did next would be cut off anywhere. Back
    // once that is done, or has taken too long.
    void lastCall()
    {
        auto *app = QCoreApplication::instance();
        if (!app || LastCall::over())
            return;
        // (the thread that waits may have given up and the process be going:
        // both ends keep this alive)
        struct Turn
        {
            std::mutex mutex;
            std::condition_variable cv;
            bool taken = false;
            bool done = false;
        };
        const auto turn = std::make_shared<Turn>();
        const auto say = [turn](bool Turn::*what) {
            {
                std::lock_guard lock(turn->mutex);
                (*turn).*what = true;
            }
            turn->cv.notify_all();
        };
        QMetaObject::invokeMethod(
            app,
            [say] {
                say(&Turn::taken);
                LastCall::ring();
                say(&Turn::done);
                for (;;)
                    ::pause();
            },
            Qt::QueuedConnection);
        const auto from = std::chrono::steady_clock::now();
        std::unique_lock lock(turn->mutex);
        const bool answered = turn->cv.wait_until(lock, from + std::chrono::milliseconds(AnswerMs), [&] { return turn->taken; });
        const bool done = answered && turn->cv.wait_until(lock, from + std::chrono::milliseconds(WriteMs), [&] { return turn->done; });
        lock.unlock();
        if (done)
            return;
        std::unique_lock log(m_mutex, std::defer_lock);
        if (lockSoon(log))
            writeLineLocked(Warn, QStringLiteral("log"),
                            answered ? QStringLiteral("writing what was waiting took over %1 ms: the rest is not written").arg(WriteMs)
                                     : QStringLiteral("the main thread did not answer in %1 ms: what was waiting is not written").arg(AnswerMs));
    }

    // ---- under m_mutex

    void sayStopLocked(int sig)
    {
        if (m_stopSaid || m_fd < 0)
            return;
        m_stopSaid = true;
        flushRepeatsLocked();
        noteDroppedLocked();
        QString line = QStringLiteral("==== stop pid=%1").arg(QCoreApplication::applicationPid());
        if (sig != 0)
            line += QStringLiteral(" signal=%1").arg(sig);
        writeLineLocked(Info, QStringLiteral("log"), line);
    }

    // in debugCategories, itself or under one ("qs.dbus" covers
    // "qs.dbus.properties")
    bool listedLocked(const QString &category) const
    {
        if (m_debugCats.isEmpty())
            return false;
        if (m_debugCats.contains(category))
            return true;
        for (const QString &c : m_debugCats) {
            if (category.size() > c.size() && category.startsWith(c) && category[c.size()] == u'.')
                return true;
        }
        return false;
    }

    void appendLocked(int lvl, const QString &category, const QString &message)
    {
        // a line written in the last second, again (alone, or taking turns
        // with others): count it, and say how often once the second is up
        for (Seen &seen : m_seen) {
            if (seen.level == lvl && seen.message == message && seen.category == category) {
                ++seen.repeats;
                return;
            }
        }

        const qint64 second = monoMs() / 1000;
        if (second != m_rateSecond) {
            m_rateSecond = second;
            m_rateCount = 0;
            noteDroppedLocked();
        }
        if (++m_rateCount > RateCap && lvl < Error) {
            ++m_dropped;
            return;
        }
        if (m_seen.size() >= SeenMax) {
            noteRepeatsLocked(m_seen.front());
            m_seen.erase(m_seen.begin());
        }
        writeLineLocked(lvl, category, message);
        m_seen.push_back({lvl, category, message, 0});
    }

    void noteRepeatsLocked(const Seen &seen)
    {
        if (seen.repeats == 0)
            return;
        QString text = seen.message.section(u'\n', 0, 0);
        if (text.size() > 100)
            text = text.left(100) + u'…';
        writeLineLocked(seen.level, seen.category,
                        QStringLiteral("(%1 more time%2) %3")
                            .arg(seen.repeats)
                            .arg(seen.repeats == 1 ? QLatin1StringView() : QLatin1StringView("s"), text));
    }

    void flushRepeatsLocked()
    {
        for (const Seen &seen : m_seen)
            noteRepeatsLocked(seen);
        m_seen.clear();
    }

    void noteDroppedLocked()
    {
        if (m_dropped == 0)
            return;
        const int n = m_dropped;
        m_dropped = 0;
        writeLineLocked(Warn, QStringLiteral("log"),
                        QStringLiteral("%1 lines not written (over %2 a second)").arg(n).arg(RateCap));
    }

    void writeLineLocked(int lvl, const QString &category, const QString &message)
    {
        QByteArray line;
        line.reserve(40 + category.size() + message.size());
        line += stamp();
        line += ' ';
        line += LevelChar[lvl];
        line += " [";
        line += category.toUtf8();
        line += "] ";
        QByteArray text = message.toUtf8();
        while (text.endsWith('\n'))
            text.chop(1);
        line += text.replace('\n', "\n    ");
        line += '\n';

        m_recent.push_back(line);
        if (m_recent.size() > RecentMax)
            m_recent.pop_front();

        m_buffer += line;
        if (!m_started) {
            if (m_buffer.size() > PendingMax) {
                const qsizetype cut = m_buffer.indexOf('\n', m_buffer.size() - PendingMax);
                m_buffer.remove(0, cut < 0 ? m_buffer.size() : cut + 1);
            }
            return;
        }
        if (lvl >= Warn || m_buffer.size() >= BufferMax)
            writeOutLocked();
    }

    void writeOutLocked()
    {
        if (m_fd < 0 || m_buffer.isEmpty())
            return;
        const char *p = m_buffer.constData();
        qsizetype left = m_buffer.size();
        while (left > 0) {
            const ssize_t n = ::write(m_fd, p, size_t(left));
            if (n < 0) {
                if (errno == EINTR)
                    continue;
                break; // disk full or gone: drop it rather than grow
            }
            p += n;
            left -= n;
            m_size += n;
        }
        m_buffer.clear();
        if (m_size > maxBytes.load())
            rotateLocked();
    }

    void openLocked()
    {
        if (m_fd >= 0 || path.isEmpty())
            return;
        QDir().mkpath(QFileInfo(path).absolutePath());
        const QByteArray p = QFile::encodeName(path);
        m_fd = ::open(p.constData(), O_WRONLY | O_CREAT | O_APPEND | O_CLOEXEC, 0600);
        struct stat st{};
        m_size = (m_fd >= 0 && ::fstat(m_fd, &st) == 0) ? st.st_size : 0;
        if (m_fd < 0)
            std::fprintf(stderr, "criticality: can't write the log at %s: %s\n", p.constData(), std::strerror(errno));
    }

    void closeLocked()
    {
        if (m_fd >= 0)
            ::close(m_fd);
        m_fd = -1;
    }

    // shell.log -> shell.log.1 -> ... -> shell.log.<keep>, the oldest gone
    void rotateLocked()
    {
        closeLocked();
        const int k = keep.load();
        const auto name = [this](int i) { return QFile::encodeName(i == 0 ? path : path + u'.' + QString::number(i)); };
        if (k <= 0) {
            ::unlink(name(0).constData());
        } else {
            ::unlink(name(k).constData());
            for (int i = k - 1; i >= 0; --i)
                ::rename(name(i).constData(), name(i + 1).constData());
        }
        openLocked();
    }

    // Did the last session in the file log its stop? If not, say when it
    // went quiet, and whether the machine went down with it.
    QString previousSessionLocked()
    {
        const QByteArray tailText = readFile(path, 64 * 1024);
        if (tailText.isEmpty())
            return {};
        const QList<QByteArray> lines = tailText.split('\n');
        qsizetype start = -1;
        for (qsizetype i = lines.size() - 1; i >= 0; --i) {
            if (lines[i].contains(" [log] ==== start ")) {
                start = i;
                break;
            }
        }
        if (start < 0)
            return {};
        QByteArray last;
        for (qsizetype i = start; i < lines.size(); ++i) {
            if (lines[i].contains(" [log] ==== stop"))
                return {};
            if (lines[i].size() >= 23 && lines[i][0] != ' ')
                last = lines[i].left(23);
        }
        const QByteArray &s = lines[start];
        const auto field = [&s](const QByteArray &key) {
            const qsizetype at = s.indexOf(key);
            if (at < 0)
                return QByteArray();
            const qsizetype from = at + key.size();
            const qsizetype end = s.indexOf(' ', from);
            return s.mid(from, end < 0 ? -1 : end - from);
        };
        const QByteArray pid = field(" pid=");
        const QByteArray boot = field(" boot=");
        previousLast = QString::fromLatin1(last);
        previousEnd = !boot.isEmpty() && boot != bootId().toLatin1() ? QStringLiteral("machine")
                                                                     : QStringLiteral("crashed");
        if (previousEnd == QLatin1String("machine"))
            return QStringLiteral("the last session (pid %1, boot %2) never logged its stop: the machine went down "
                                  "under it (power, a freeze, SysRq). Its last line was at %3")
                .arg(QString::fromLatin1(pid), QString::fromLatin1(boot), QString::fromLatin1(last));
        return QStringLiteral("the last session (pid %1, this boot) never logged its stop: it was killed or "
                              "crashed. Its last line was at %2")
            .arg(QString::fromLatin1(pid), QString::fromLatin1(last));
    }

    // ---- main thread, once a second

    void tick()
    {
        const qint64 now = monoMs();
        const qint64 late = now - m_lastTick - 1000;
        m_lastTick = now;
        m_beat = now;
        m_maxLate = std::max(m_maxLate, late);
        const int stall = stallSec.load();
        if (stall > 0 && late >= stall * 1000)
            log(Warn, QStringLiteral("watchdog"),
                QStringLiteral("the main thread ran %1 s late (blocked, or starved of CPU)")
                    .arg(double(late) / 1000, 0, 'f', 1));

        std::lock_guard lock(m_mutex);
        flushRepeatsLocked();
        if (monoMs() / 1000 != m_rateSecond)
            noteDroppedLocked();
        const int hb = heartbeatSec.load();
        if (hb > 0 && m_fd >= 0 && now - m_lastHeartbeat >= hb * 1000) {
            m_lastHeartbeat = now;
            writeLineLocked(Info, QStringLiteral("heartbeat"), heartbeatText());
            m_maxLate = 0;
        }
        writeOutLocked();
    }

    QString heartbeatText() const
    {
        const QList<QByteArray> load = readFile(QStringLiteral("/proc/loadavg")).split(' ');
        qint64 availKb = -1;
        for (const QByteArray &line : readFile(QStringLiteral("/proc/meminfo"), 0).split('\n')) {
            if (line.startsWith("MemAvailable:")) {
                availKb = line.mid(13).trimmed().split(' ').value(0).toLongLong();
                break;
            }
        }
        const qint64 rssPages = readFile(QStringLiteral("/proc/self/statm")).split(' ').value(1).toLongLong();
        const double rssMb = double(rssPages) * double(sysconf(_SC_PAGESIZE)) / (1024 * 1024);
        return QStringLiteral("load %1 %2 %3, %4 GiB free, shell %5 MiB, main thread late by up to %6 ms")
            .arg(QString::fromLatin1(load.value(0)), QString::fromLatin1(load.value(1)),
                 QString::fromLatin1(load.value(2)))
            .arg(double(availKb) / (1024 * 1024), 0, 'f', 1)
            .arg(rssMb, 0, 'f', 0)
            .arg(std::max<qint64>(m_maxLate, 0));
    }

    // ---- the watchdog thread: notices a stuck main thread while it's stuck

    void watch()
    {
        std::unique_lock lock(m_watchMutex);
        qint64 reportedAt = 0;
        while (!m_watchStop) {
            m_watchCv.wait_for(lock, std::chrono::seconds(1));
            if (m_watchStop)
                break;
            const int stall = stallSec.load();
            const qint64 quiet = monoMs() - m_beat.load();
            if (stall <= 0 || quiet < stall * 1000 + 1000) {
                reportedAt = 0;
                continue;
            }
            // once, then every 30 s while it stays stuck
            if (reportedAt == 0 || quiet - reportedAt >= 30000) {
                reportedAt = quiet;
                log(Warn, QStringLiteral("watchdog"),
                    QStringLiteral("the main thread hasn't run for %1 s").arg(quiet / 1000));
            }
        }
    }

    void stop()
    {
        {
            std::lock_guard lock(m_watchMutex);
            m_watchStop = true;
        }
        m_watchCv.notify_all();
        if (m_watchdog.joinable())
            m_watchdog.join();
        std::lock_guard lock(m_mutex);
        flushRepeatsLocked();
        noteDroppedLocked();
        sayStopLocked(0);
        writeOutLocked();
        closeLocked();
    }

    mutable std::mutex m_mutex;
    QSet<QString> m_debugCats;
    bool m_enabled = true;
    bool m_started = false;
    bool m_stopSaid = false;
    int m_fd = -1;
    qint64 m_size = 0;
    QByteArray m_buffer;
    std::deque<QByteArray> m_recent;

    // the last distinct lines written this second, oldest first
    std::vector<Seen> m_seen;
    qint64 m_rateSecond = 0;
    int m_rateCount = 0;
    int m_dropped = 0;

    QTimer *m_tick = nullptr;
    qint64 m_lastTick = 0;
    qint64 m_lastHeartbeat = 0;
    qint64 m_maxLate = 0;
    std::atomic<qint64> m_beat{0};

    std::thread m_watchdog;
    std::mutex m_watchMutex;
    std::condition_variable m_watchCv;
    bool m_watchStop = false;
};

// ---- Qt's messages: Quickshell's handler still gets every one

QtMessageHandler previousHandler = nullptr;
thread_local bool inHandler = false;

void onQtMessage(QtMsgType type, const QMessageLogContext &context, const QString &message)
{
    if (!inHandler) {
        inHandler = true;
        const int lvl = type == QtDebugMsg ? Debug : type == QtInfoMsg ? Info : type == QtWarningMsg ? Warn : Error;
        Sink &sink = Sink::get();
        if (sink.mightWant(lvl, true)) {
            QString category;
            if (!context.category || std::strcmp(context.category, "default") == 0)
                category = QStringLiteral("qt");
            else if (std::strncmp(context.category, "quickshell.", 11) == 0)
                category = QStringLiteral("qs.") + QLatin1StringView(context.category + 11);
            else
                category = QLatin1StringView(context.category);
            // console.* in QML: say where from (QML's own errors already do)
            QString text = message;
            if (lvl >= Warn && context.file && context.line > 0 && !message.contains(u".qml:")) {
                const QString file = QString::fromUtf8(context.file);
                text += QStringLiteral(" (%1:%2)").arg(file.mid(file.lastIndexOf(u'/') + 1)).arg(context.line);
            }
            sink.log(lvl, category, text, true);
            if (type == QtFatalMsg)
                sink.flush();
        }
        inHandler = false;
    }
    if (previousHandler)
        previousHandler(type, context, message);
}

// Installed as soon as the plugin loads, so messages from building the shell
// are kept until start() knows where (and whether) to write them.
void installHandler()
{
    Sink::get();
    previousHandler = qInstallMessageHandler(onQtMessage);
}

} // namespace

Q_COREAPP_STARTUP_FUNCTION(installHandler)

void criticality::logStop(int sig)
{
    Sink::get().sayStop(sig);
}

void criticality::logLine(const QString &text)
{
    Sink::get().log(Info, QStringLiteral("log"), text);
}

// ---- the QML face

Logger::Logger(QObject *parent)
    : QObject(parent)
{
}

QString Logger::level() const
{
    static const char *const names[] = {"debug", "info", "warn", "error"};
    return QString::fromLatin1(names[Sink::get().level.load()]);
}

void Logger::setLevel(const QString &level)
{
    const int l = levelFromName(level);
    if (Sink::get().level.exchange(l) != l)
        Q_EMIT settingsChanged();
}

QStringList Logger::debugCategories() const
{
    return Sink::get().debugCategories();
}

void Logger::setDebugCategories(const QStringList &categories)
{
    Sink::get().setDebugCategories(categories);
    Q_EMIT settingsChanged();
}

int Logger::maxSizeKb() const
{
    return int(Sink::get().maxBytes.load() / 1024);
}

void Logger::setMaxSizeKb(int kb)
{
    const qint64 bytes = qint64(std::max(kb, 64)) * 1024;
    if (Sink::get().maxBytes.exchange(bytes) != bytes)
        Q_EMIT settingsChanged();
}

int Logger::keep() const
{
    return Sink::get().keep.load();
}

void Logger::setKeep(int keep)
{
    keep = std::clamp(keep, 0, 20);
    if (Sink::get().keep.exchange(keep) != keep)
        Q_EMIT settingsChanged();
}

int Logger::heartbeat() const
{
    return Sink::get().heartbeatSec.load();
}

void Logger::setHeartbeat(int seconds)
{
    seconds = std::max(seconds, 0);
    if (Sink::get().heartbeatSec.exchange(seconds) != seconds)
        Q_EMIT settingsChanged();
}

int Logger::stallSeconds() const
{
    return Sink::get().stallSec.load();
}

void Logger::setStallSeconds(int seconds)
{
    seconds = std::max(seconds, 0);
    if (Sink::get().stallSec.exchange(seconds) != seconds)
        Q_EMIT settingsChanged();
}

bool Logger::enabled() const
{
    return Sink::get().enabled();
}

void Logger::setEnabled(bool enabled)
{
    if (enabled == Sink::get().enabled())
        return;
    Sink::get().setEnabled(enabled);
    Q_EMIT settingsChanged();
}

bool Logger::started() const
{
    return Sink::get().started();
}

QString Logger::path() const
{
    return Sink::get().path;
}

QString Logger::previousEnd() const
{
    return Sink::get().previousEnd;
}

QString Logger::previousLast() const
{
    return Sink::get().previousLast;
}

void Logger::start()
{
    const bool was = started();
    Sink::get().start();
    if (!was)
        Q_EMIT startedChanged();
}

void Logger::debug(const QString &category, const QString &message)
{
    Sink::get().log(Debug, category, message);
}

void Logger::info(const QString &category, const QString &message)
{
    Sink::get().log(Info, category, message);
}

void Logger::warn(const QString &category, const QString &message)
{
    Sink::get().log(Warn, category, message, false, true);
}

void Logger::error(const QString &category, const QString &message)
{
    Sink::get().log(Error, category, message, false, true);
}

bool Logger::wants(const QString &category) const
{
    return Sink::get().wants(category);
}

QString Logger::tail(int lines) const
{
    return Sink::get().tail(lines);
}

void Logger::flush()
{
    Sink::get().flush();
}
