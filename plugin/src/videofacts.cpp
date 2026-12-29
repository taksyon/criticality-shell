// plugin/src/videofacts.cpp
// SPDX-License-Identifier: GPL-3.0-only
#include "videofacts.h"
#include "childprocess.h"
#include "videoplan.h"

#include <QFileInfo>
#include <QProcess>
#include <QTimer>

#include <csignal>

VideoFacts::VideoFacts(QObject *parent) : QObject(parent) {}

VideoFacts::~VideoFacts()
{
    for (QProcess *p : std::as_const(m_running)) {
        p->disconnect(this);
        criticality::killGroup(*p, SIGKILL);
        p->waitForFinished(300);
    }
}

void VideoFacts::fail(const QString &path, const QString &why)
{
    videoplan::Facts f;
    f.why = why;
    QTimer::singleShot(0, this, [this, path, f] { Q_EMIT got(path, videoplan::toMap(f)); });
}

void VideoFacts::read(const QString &path)
{
    // (a pipe would hold ffprobe for ever)
    if (!QFileInfo(path).isFile())
        return fail(path, QStringLiteral("The file isn't there"));
    const QString program = criticality::findProgram(QStringLiteral("ffprobe"));
    if (program.isEmpty())
        return fail(path, QStringLiteral("ffmpeg isn't installed"));
    auto *p = new QProcess(this);
    m_running.insert(p);
    p->setProgram(program);
    p->setArguments(videoplan::probeArguments(path));
    p->setStandardInputFile(QProcess::nullDevice());
    p->setStandardErrorFile(QProcess::nullDevice());
    criticality::dieWithParent(*p);
    // (a file on a mount that stopped answering)
    QTimer::singleShot(20000, p, [p] { criticality::killGroup(*p, SIGKILL); });
    const auto over = [this, p, path](const QString &why) {
        if (!m_running.remove(p))
            return;
        videoplan::Facts f;
        if (why.isEmpty())
            f = videoplan::readFacts(p->readAllStandardOutput());
        else
            f.why = why;
        p->deleteLater();
        Q_EMIT got(path, videoplan::toMap(f));
    };
    connect(p, &QProcess::finished, this, [over](int code, QProcess::ExitStatus status) {
        over(code == 0 && status == QProcess::NormalExit ? QString() : QStringLiteral("ffmpeg can't read it"));
    });
    connect(p, &QProcess::errorOccurred, this, [over](QProcess::ProcessError e) {
        if (e == QProcess::FailedToStart)
            over(QStringLiteral("ffmpeg can't be started"));
    });
    p->start();
}
