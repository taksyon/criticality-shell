// plugin/src/formatter.cpp
// SPDX-License-Identifier: GPL-3.0-only
#include "formatter.h"
#include "childprocess.h"
#include "foldertrust.h"
#include "plainfile.h"

#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QPointer>
#include <QProcess>
#include <QRegularExpression>
#include <QStandardPaths>
#include <QTemporaryFile>
#include <QTimer>

#include <csignal>

namespace {

// the last few lines of stderr, for a toast
QString tail(const QByteArray &bytes)
{
    QStringList lines = QString::fromUtf8(bytes).split(u'\n', Qt::SkipEmptyParts);
    for (QString &l : lines)
        l = l.trimmed();
    lines.removeAll(QString());
    if (lines.size() > 4)
        lines = lines.mid(lines.size() - 4);
    QString out = lines.join(u'\n');
    if (out.size() > 600)
        out = QStringLiteral("…") + out.right(600);
    return out;
}

// the Rust edition of the crate a file is in: the first `edition = "..."`
// in a Cargo.toml above it (a member that takes its workspace's finds it
// there), else 2021
QString rustEdition(const QString &path)
{
    static const QRegularExpression edition(QStringLiteral(R"rx(^\s*edition\s*=\s*"(\d{4})")rx"),
                                            QRegularExpression::MultilineOption);
    if (!path.isEmpty()) {
        QDir dir(QFileInfo(path).absolutePath());
        while (true) {
            QByteArray head;
            if (criticality::readPlainHead(dir.filePath(QStringLiteral("Cargo.toml")), 256 * 1024, &head)
                == criticality::PlainRead::Ok) {
                const auto m = edition.match(QString::fromUtf8(head));
                if (m.hasMatch())
                    return m.captured(1);
            }
            if (dir.isRoot() || !dir.cdUp())
                break;
        }
    }
    return QStringLiteral("2021");
}

} // namespace

Formatter::Formatter(QObject *parent) : QObject(parent) {}

Formatter::~Formatter()
{
    for (auto it = m_jobs.begin(); it != m_jobs.end(); ++it) {
        Job &job = it.value();
        if (job.process) {
            job.process->disconnect(this);
            if (job.process->state() != QProcess::NotRunning) {
                criticality::killGroup(*job.process, SIGKILL);
                job.process->waitForFinished(500);
            }
            delete job.process;
        }
        delete job.temp;
    }
}

void Formatter::setTimeout(int v)
{
    if (v == m_timeout)
        return;
    m_timeout = v;
    Q_EMIT timeoutChanged();
}

QStringList Formatter::expand(const QString &commandTemplate, const QString &given) const
{
    // (the real path, as the folder it runs in is the real one: through a
    // link from an untrusted folder its settings would come from there)
    const QString path = FolderTrust::instance()->realPath(given);
    const QFileInfo info(path);
    QStringList words = criticality::splitCommand(commandTemplate);
    for (QString &w : words) {
        w.replace(QLatin1String("{file}"), path.isEmpty() ? QString() : info.absoluteFilePath());
        w.replace(QLatin1String("{ext}"), info.suffix());
        w.replace(QLatin1String("{dir}"), path.isEmpty() ? QString() : info.absolutePath());
        if (w.contains(QLatin1String("{edition}")))
            w.replace(QLatin1String("{edition}"), rustEdition(path));
    }
    return words;
}

int Formatter::run(const QString &commandTemplate, const QString &text, const QString &path)
{
    const int id = ++m_nextId;
    QStringList argv = expand(commandTemplate, path);
    const QString program = argv.isEmpty() ? QString() : criticality::findProgram(argv.first());
    const bool wasBusy = busy();
    Job &job = m_jobs[id];
    if (wasBusy != busy())
        Q_EMIT busyChanged();

    if (argv.isEmpty()) {
        QTimer::singleShot(0, this, [this, id] { finish(id, false, QString(), QStringLiteral("no formatter")); });
        return id;
    }
    // the folder it runs in, links resolved; an unsaved buffer's formatter
    // runs in the runtime folder, which holds nobody's project
    QString runDir;
    if (!path.isEmpty()) {
        runDir = QFileInfo(FolderTrust::instance()->realPath(path)).absolutePath();
        // nothing runs in a folder the user has not trusted (FolderTrust)
        if (!FolderTrust::instance()->allows(runDir)) {
            QTimer::singleShot(0, this, [this, id] {
                finish(id, false, QString(), QStringLiteral("held: this folder is not trusted"));
            });
            return id;
        }
    }
    if (program.isEmpty()) {
        const QString name = argv.first();
        QTimer::singleShot(0, this, [this, id, name] {
            finish(id, false, QString(), QStringLiteral("%1 is not installed").arg(name));
        });
        return id;
    }

    const QByteArray bytes = text.toUtf8();
    bool viaTemp = false;
    for (const QString &w : std::as_const(argv)) {
        if (w.contains(QLatin1String("{temp}")))
            viaTemp = true;
    }
    if (viaTemp) {
        QString dir = QStandardPaths::writableLocation(QStandardPaths::RuntimeLocation);
        if (dir.isEmpty())
            dir = QDir::tempPath();
        const QString suffix = QFileInfo(path).suffix();
        job.temp = new QTemporaryFile(dir + QStringLiteral("/crit-format-XXXXXX")
                                      + (suffix.isEmpty() ? QString() : QStringLiteral(".") + suffix));
        if (!job.temp->open() || job.temp->write(bytes) != bytes.size() || !job.temp->flush()) {
            const QString why = job.temp->errorString();
            QTimer::singleShot(0, this, [this, id, why] {
                finish(id, false, QString(), QStringLiteral("no temporary file: ") + why);
            });
            return id;
        }
        job.temp->close();
        for (QString &w : argv)
            w.replace(QLatin1String("{temp}"), job.temp->fileName());
    }

    auto *p = new QProcess(this);
    job.process = p;
    p->setProgram(program);
    p->setArguments(argv.mid(1));
    p->setProcessChannelMode(QProcess::SeparateChannels);
    p->setProcessEnvironment(criticality::scrubbedEnvironment());
    QString idle = QStandardPaths::writableLocation(QStandardPaths::RuntimeLocation);
    if (idle.isEmpty())
        idle = QDir::tempPath();
    p->setWorkingDirectory(!runDir.isEmpty() && QFileInfo(runDir).isDir() ? runDir : idle);
    if (viaTemp)
        p->setStandardInputFile(QProcess::nullDevice());
    criticality::dieWithParent(*p);
    connect(p, &QProcess::readyReadStandardOutput, this, [this, id] {
        auto it = m_jobs.find(id);
        if (it != m_jobs.end() && it->process)
            it->out += it->process->readAllStandardOutput();
    });
    connect(p, &QProcess::readyReadStandardError, this, [this, id] {
        auto it = m_jobs.find(id);
        if (it != m_jobs.end() && it->process) {
            it->err += it->process->readAllStandardError();
            if (it->err.size() > 64 * 1024)
                it->err.remove(0, it->err.size() - 64 * 1024);
        }
    });
    connect(p, &QProcess::finished, this, [this, id] { ended(id); });
    connect(p, &QProcess::errorOccurred, this, [this, id](QProcess::ProcessError e) {
        if (e != QProcess::FailedToStart)
            return;
        auto it = m_jobs.find(id);
        const QString why = it != m_jobs.end() && it->process ? it->process->errorString() : QString();
        finish(id, false, QString(), QStringLiteral("did not start: ") + why);
    });

    job.timer = new QTimer(p);
    job.timer->setSingleShot(true);
    connect(job.timer, &QTimer::timeout, this, [this, id] {
        auto it = m_jobs.find(id);
        if (it == m_jobs.end() || !it->process)
            return;
        it->timedOut = true;
        criticality::killGroup(*it->process, SIGKILL);
    });
    job.timer->start(m_timeout);

    p->start();
    if (!viaTemp) {
        p->write(bytes);
        p->closeWriteChannel();
    }
    return id;
}

void Formatter::cancel(int id)
{
    auto it = m_jobs.find(id);
    if (it == m_jobs.end())
        return;
    if (it->process && it->process->state() != QProcess::NotRunning) {
        it->cancelled = true;
        criticality::killGroup(*it->process, SIGKILL);
    } else {
        finish(id, false, QString(), QStringLiteral("cancelled"));
    }
}

void Formatter::ended(int id)
{
    auto it = m_jobs.find(id);
    if (it == m_jobs.end() || !it->process)
        return;
    QProcess *p = it->process;
    it->out += p->readAllStandardOutput();
    it->err += p->readAllStandardError();
    const bool normal = p->exitStatus() == QProcess::NormalExit;
    const int code = p->exitCode();
    if (it->cancelled) {
        finish(id, false, QString(), QStringLiteral("cancelled"));
    } else if (it->timedOut) {
        finish(id, false, QString(), QStringLiteral("took longer than %1 s").arg(m_timeout / 1000.0));
    } else if (normal && code == 0 && !it->out.isEmpty()) {
        finish(id, true, QString::fromUtf8(it->out), QString());
    } else {
        QString why = tail(it->err);
        if (why.isEmpty())
            why = !normal ? QStringLiteral("crashed") : code != 0 ? QStringLiteral("exited %1").arg(code)
                                                                  : QStringLiteral("gave no output");
        finish(id, false, QString(), why);
    }
}

void Formatter::finish(int id, bool ok, const QString &output, const QString &error)
{
    auto it = m_jobs.find(id);
    if (it == m_jobs.end())
        return;
    Job job = it.value();
    m_jobs.erase(it);
    if (job.process) {
        job.process->disconnect(this);
        if (job.process->state() != QProcess::NotRunning)
            criticality::killGroup(*job.process, SIGKILL);
        job.process->deleteLater();
    }
    delete job.temp; // removes the file
    QPointer<Formatter> self(this);
    Q_EMIT finished(id, ok, output, error);
    if (self && m_jobs.isEmpty())
        Q_EMIT busyChanged();
}
