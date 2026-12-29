// plugin/src/videoexport.cpp
// SPDX-License-Identifier: GPL-3.0-only
#include "videoexport.h"
#include "childprocess.h"
#include "lastcall.h"

#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QProcess>
#include <QRegularExpression>
#include <QTemporaryDir>
#include <QTemporaryFile>
#include <QTimer>

#include <cerrno>
#include <csignal>
#include <cstdio>
#include <cstring>
#include <fcntl.h>
#include <unistd.h>

using namespace videoplan;

namespace {

QList<Clip> clipsOf(const QVariantList &list)
{
    QList<Clip> clips;
    for (const QVariant &v : list) {
        const QVariantMap m = v.toMap();
        Clip c;
        c.path = m.value(QStringLiteral("path")).toString();
        c.facts = fromMap(m.value(QStringLiteral("facts")).toMap());
        const QVariantList runs = m.value(QStringLiteral("runs")).toList();
        for (const QVariant &r : runs) {
            const QVariantList ends = r.toList();
            const double from = ends.value(0).toDouble() / 1000, to = ends.value(1).toDouble() / 1000;
            if (to > from)
                c.runs << qMakePair(from, to);
        }
        const QVariantMap crop = m.value(QStringLiteral("crop")).toMap();
        if (!crop.isEmpty()) {
            const double x = qBound(0.0, crop.value(QStringLiteral("x")).toDouble(), 1.0), y = qBound(0.0, crop.value(QStringLiteral("y")).toDouble(), 1.0);
            c.crop = QRectF(x, y, qBound(0.0, crop.value(QStringLiteral("width")).toDouble(), 1 - x),
                            qBound(0.0, crop.value(QStringLiteral("height")).toDouble(), 1 - y));
        }
        c.speed = qBound(0.1, m.value(QStringLiteral("speed"), 1).toDouble(), 100.0);
        c.gain = qBound(0.0, m.value(QStringLiteral("gain"), 1).toDouble(), 1.0);
        clips << c;
    }
    return clips;
}

Out outOf(const QVariantMap &m)
{
    Out o;
    o.shorter = m.value(QStringLiteral("shorter")).toInt();
    const QString q = m.value(QStringLiteral("quality")).toString();
    o.quality = q == QLatin1String("low") ? Quality::Low : q == QLatin1String("medium") ? Quality::Medium : Quality::High;
    o.megabytes = m.value(QStringLiteral("megabytes")).toDouble();
    o.exact = m.value(QStringLiteral("exact")).toBool();
    return o;
}

// Give `from` the name `to`, which nothing may have. False with errno set:
// EEXIST when something has it.
bool takeName(const QString &from, const QString &to)
{
    const QByteArray a = QFile::encodeName(from), b = QFile::encodeName(to);
    if (renameat2(AT_FDCWD, a.constData(), AT_FDCWD, b.constData(), RENAME_NOREPLACE) == 0)
        return true;
    if (errno != EINVAL && errno != ENOSYS)
        return false;
    // (a filesystem that can't promise it: a link can't be made over
    // anything either)
    if (link(a.constData(), b.constData()) == 0) {
        unlink(a.constData());
        return true;
    }
    if (errno == EEXIST)
        return false;
    if (access(b.constData(), F_OK) == 0) {
        errno = EEXIST;
        return false;
    }
    return std::rename(a.constData(), b.constData()) == 0;
}

// The line of ffmpeg's that says what was wrong: the first of its own, not
// one of those that only say that something was.
QString reasonOf(const QByteArray &err)
{
    static const QRegularExpression who(QStringLiteral("^(\\[[^\\]]* @ 0x[0-9a-f]+\\]\\s*)+"));
    static const QRegularExpression idle(QStringLiteral(
        "^(Conversion failed|Error while|Error sending frames|Task finished with error|Terminating thread|Nothing was written|Error initializing|"
        "Error reinitializing|Error opening output files?:? *$|Error opening input files?:? *$|Failed to inject|Impossible to convert|Last message repeated)"));
    QString last;
    for (const QByteArray &raw : err.split('\n')) {
        QString line = QString::fromUtf8(raw).trimmed();
        line.remove(who);
        if (line.isEmpty())
            continue;
        last = line;
        if (!idle.match(line).hasMatch())
            return line.left(300);
    }
    return last.isEmpty() ? QStringLiteral("ffmpeg gave up and did not say why") : last.left(300);
}

} // namespace

struct VideoExport::Job
{
    QList<Clip> clips;
    Out out;
    bool over = false;
    bool cancelled = false;
    // as it was given, and with its links followed
    QString source;
    QString real;
    QString stem;
    QString ending;
    QFile::Permissions rights;
    Plan plan;
    int pass = 0;
    int tries = 1;
    double squeeze = 1;
    std::unique_ptr<QTemporaryFile> made;
    std::unique_ptr<QTemporaryDir> notes;
    QProcess *process = nullptr;
    QByteArray said;
    QByteArray err;
};

VideoExport::VideoExport(QObject *parent) : QObject(parent)
{
    connect(LastCall::bell(), &LastCall::called, this, &VideoExport::drop);
}

VideoExport::~VideoExport()
{
    drop();
}

QString VideoExport::source() const
{
    return m_job ? m_job->source : QString();
}

bool VideoExport::copying() const
{
    return m_job && m_job->plan.copied;
}

void VideoExport::setProgress(double v)
{
    if (qFuzzyCompare(v + 1, m_progress + 1))
        return;
    m_progress = v;
    Q_EMIT progressChanged();
}

QVariantMap VideoExport::plan(const QVariantList &clips, const QVariantMap &out)
{
    const QList<Clip> list = clipsOf(clips);
    Out o = outOf(out);
    if (!list.isEmpty() && QFileInfo(list.first().path).suffix().compare(QLatin1String("webm"), Qt::CaseInsensitive) == 0)
        o.ending = QStringLiteral("webm");
    const Plan p = videoplan::plan(list, o, QStringLiteral("out.") + o.ending, QStringLiteral("log"));
    QVariantList passes;
    for (const QStringList &a : p.passes)
        passes << QVariant(a);
    const QStringList rate = p.rate.split(u'/');
    return {{QStringLiteral("why"), p.why},
            {QStringLiteral("copied"), p.copied},
            {QStringLiteral("width"), p.frame.width()},
            {QStringLiteral("height"), p.frame.height()},
            {QStringLiteral("rate"), rate.value(0).toDouble() / (rate.size() > 1 ? qMax(1.0, rate.at(1).toDouble()) : 1)},
            {QStringLiteral("seconds"), p.seconds},
            {QStringLiteral("sound"), p.sound},
            {QStringLiteral("videoKbit"), p.videoKbit},
            {QStringLiteral("soundKbit"), p.soundKbit},
            {QStringLiteral("notes"), p.notes},
            {QStringLiteral("passes"), passes}};
}

void VideoExport::start(const QVariantList &clips, const QVariantMap &out, bool over)
{
    if (m_job)
        return;
    auto job = std::make_unique<Job>();
    job->clips = clipsOf(clips);
    job->out = outOf(out);
    job->over = over && job->clips.size() == 1;
    job->source = job->clips.isEmpty() ? QString() : job->clips.first().path;
    const QFileInfo given(job->source);
    job->real = given.canonicalFilePath();
    m_job = std::move(job);
    setProgress(0);
    Q_EMIT busyChanged();
    if (m_job->real.isEmpty())
        return fail(QStringLiteral("The file is gone"));
    if (criticality::findProgram(QStringLiteral("ffmpeg")).isEmpty())
        return fail(QStringLiteral("ffmpeg isn't installed"));

    // (in place of the file itself: where a link points, so that the link
    // stays one)
    const QFileInfo info(m_job->over ? m_job->real : given.absoluteFilePath());
    m_job->rights = QFile::permissions(m_job->real);
    m_job->ending = info.suffix();
    m_job->stem = info.completeBaseName();
    if (m_job->stem.isEmpty()) {
        m_job->stem = info.fileName();
        m_job->ending.clear();
    }
    // What is encoded again goes in a container that takes it. (One that is
    // copied stays in its own.)
    m_job->out.ending = m_job->ending;
    const Plan first = videoplan::plan(m_job->clips, m_job->out, QString(), QString());
    if (!first.why.isEmpty())
        return fail(first.why);
    static const QStringList takes{QStringLiteral("mp4"), QStringLiteral("m4v"), QStringLiteral("mov"), QStringLiteral("mkv"), QStringLiteral("webm")};
    if ((!first.copied && !m_job->over && !takes.contains(m_job->ending, Qt::CaseInsensitive)) || m_job->ending.isEmpty())
        m_job->ending = m_job->out.ending = QStringLiteral("mp4");

    m_job->made = std::make_unique<QTemporaryFile>(info.absolutePath() + QStringLiteral("/.criticality-XXXXXX.") + m_job->ending);
    if (!m_job->made->open())
        return fail(QStringLiteral("Couldn't write beside the video: ") + m_job->made->errorString());
    m_job->made->close();
    if (m_job->out.megabytes > 0) {
        m_job->notes = std::make_unique<QTemporaryDir>(QDir::tempPath() + QStringLiteral("/criticality-video-XXXXXX"));
        if (!m_job->notes->isValid())
            return fail(QStringLiteral("No room for the first pass's notes: ") + m_job->notes->errorString());
    }
    m_job->plan = first;
    m_job->pass = 0;
    // (copying is known only now)
    Q_EMIT busyChanged();
    next();
}

// the next of ffmpeg's runs, or what is made put in its place
void VideoExport::next()
{
    Job &j = *m_job;
    if (j.pass == 0) {
        j.plan = videoplan::plan(j.clips, j.out, j.made->fileName(), j.notes ? j.notes->filePath(QStringLiteral("pass")) : QString(), j.squeeze);
        if (!j.plan.why.isEmpty())
            return fail(j.plan.why);
    }
    if (j.pass >= j.plan.passes.size())
        return place();
    j.said.clear();
    j.err.clear();
    auto *p = new QProcess(this);
    j.process = p;
    p->setProgram(criticality::findProgram(QStringLiteral("ffmpeg")));
    p->setArguments(j.plan.passes.at(j.pass));
    p->setStandardInputFile(QProcess::nullDevice());
    criticality::dieWithParent(*p);
    connect(p, &QProcess::readyReadStandardOutput, this, [this, p] {
        if (!m_job || m_job->process != p)
            return;
        // "out_time_us=1234567" among other lines, a block of them now and
        // then
        m_job->said += p->readAllStandardOutput();
        const qsizetype end = m_job->said.lastIndexOf('\n');
        const QByteArray whole = m_job->said.left(end + 1);
        m_job->said.remove(0, end + 1);
        static const QByteArray key("out_time_us=");
        const qsizetype at = whole.lastIndexOf(key);
        if (at < 0)
            return;
        bool ok = false;
        const double us = whole.mid(at + key.size(), whole.indexOf('\n', at) - at - key.size()).toDouble(&ok);
        if (ok && m_job->plan.seconds > 0)
            setProgress(qBound(m_progress, (m_job->pass + qMin(1.0, us / 1e6 / m_job->plan.seconds)) / double(m_job->plan.passes.size()), 1.0));
    });
    connect(p, &QProcess::readyReadStandardError, this, [this, p] {
        if (!m_job || m_job->process != p)
            return;
        // (the first lines say it; a broken file goes on and on)
        const QByteArray more = p->readAllStandardError();
        if (m_job->err.size() < 32 * 1024)
            m_job->err += more;
    });
    connect(p, &QProcess::finished, this, [this, p](int code, QProcess::ExitStatus status) {
        if (m_job && m_job->process == p)
            ended(code == 0 && status == QProcess::NormalExit);
    });
    connect(p, &QProcess::errorOccurred, this, [this, p](QProcess::ProcessError e) {
        if (e == QProcess::FailedToStart && m_job && m_job->process == p)
            fail(QStringLiteral("ffmpeg can't be started: ") + p->errorString());
    });
    p->start();
}

void VideoExport::ended(bool clean)
{
    Job &j = *m_job;
    j.err += j.process->readAllStandardError();
    j.process->deleteLater();
    j.process = nullptr;
    if (j.cancelled) {
        const QString source = j.source;
        drop();
        Q_EMIT cancelled(source);
        return;
    }
    if (!clean)
        return fail(reasonOf(j.err));
    ++j.pass;
    const qint64 size = QFileInfo(j.made->fileName()).size();
    if (j.pass < j.plan.passes.size())
        return next();
    if (size <= 0)
        return fail(reasonOf(j.err));
    // Over the size it was to stay under: again, held that much lower
    const double most = j.out.megabytes * 1e6;
    if (most > 0 && double(size) > most) {
        if (j.tries >= 3)
            return fail(QStringLiteral("It won't go under %1 MB: it came out at %2").arg(j.out.megabytes).arg(double(size) / 1e6, 0, 'f', 1));
        ++j.tries;
        j.squeeze *= most / double(size) * 0.97;
        j.pass = 0;
        setProgress(0);
    }
    next();
}

// It is whole: its name, and only now anything done to the file it is of.
void VideoExport::place()
{
    Job &j = *m_job;
    const QString made = j.made->fileName();
    // (made for nobody else to read; whole, it is read by whom the video is)
    if (j.rights)
        QFile::setPermissions(made, j.rights | QFile::ReadOwner | QFile::WriteOwner);
    QString note;
    const QString source = j.source;
    if (j.over) {
        const QFileInfo own(j.real);
        if (!QFile::moveToTrash(j.real)) {
            note = QStringLiteral("The original can't go to the trash, so it was left as it is");
        } else if (takeName(made, j.real)) {
            j.made->setAutoRemove(false);
            drop();
            Q_EMIT done(source, source, true, QString());
            return;
        } else {
            note = QStringLiteral("The original is in the trash, but its name was taken meanwhile");
        }
    }
    const QString dir = QFileInfo(made).absolutePath() + u'/';
    // (what could have been copied is trimmed, EXACT or not)
    Out plain = j.out;
    plain.exact = false;
    const bool trimmed = videoplan::plan(j.clips, plain, QString(), QString()).copied;
    const QString what = trimmed ? QStringLiteral("_trim") : QStringLiteral("_edit");
    // (a name of 255 bytes is the longest there is)
    QString stem = j.stem;
    while (QFile::encodeName(stem).size() + QFile::encodeName(j.ending).size() > 240)
        stem.chop(1);
    for (int n = 1; n < 10000; ++n) {
        const QString to = dir + stem + what + (n > 1 ? QString::number(n) : QString()) + u'.' + j.ending;
        if (takeName(made, to)) {
            j.made->setAutoRemove(false);
            drop();
            Q_EMIT done(source, to, false, note);
            return;
        }
        if (errno != EEXIST)
            return fail(QStringLiteral("Couldn't write beside the video: ") + QString::fromLocal8Bit(std::strerror(errno)));
    }
    fail(QStringLiteral("Every name beside the video is taken"));
}

// (`why` a copy: the one it is given may be the job's own)
void VideoExport::fail(QString why)
{
    const QString source = m_job->source;
    drop();
    Q_EMIT failed(source, why);
}

// nothing goes on any more, and what was half made is gone
void VideoExport::drop()
{
    if (!m_job)
        return;
    const std::unique_ptr<Job> job = std::move(m_job);
    if (job->process) {
        job->process->disconnect(this);
        if (job->process->state() != QProcess::NotRunning) {
            criticality::killGroup(*job->process, SIGKILL);
            job->process->waitForFinished(1000);
        }
        job->process->deleteLater();
    }
    // (the half made file and the notes go with the job)
    setProgress(0);
    Q_EMIT busyChanged();
}

void VideoExport::cancel()
{
    if (!m_job || !m_job->process || m_job->cancelled)
        return;
    m_job->cancelled = true;
    QProcess *p = m_job->process;
    // (killed there and then: what it made is thrown away all the same)
    criticality::killGroup(*p, SIGKILL);
}
