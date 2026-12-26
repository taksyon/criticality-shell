// plugin/src/pythondocs.cpp
// SPDX-License-Identifier: GPL-3.0-only
#include "pythondocs.h"
#include "childprocess.h"

#include <QCoreApplication>
#include <QJsonDocument>
#include <QJsonObject>
#include <QProcess>
#include <QRegularExpression>
#include <QTimer>

#include <csignal>

namespace {

constexpr int TimeoutMs = 4000;
constexpr int MostKept = 300;

} // namespace

PythonDocs *PythonDocs::instance()
{
    static PythonDocs *one = new PythonDocs(QCoreApplication::instance());
    return one;
}

PythonDocs::~PythonDocs()
{
    forget();
}

void PythonDocs::forget()
{
    if (!m_process)
        return;
    QProcess *p = m_process;
    m_process = nullptr;
    p->disconnect(this);
    if (p->state() == QProcess::NotRunning) {
        p->deleteLater();
        return;
    }
    // (deleted once it is gone, so nothing here waits for it)
    connect(p, &QProcess::finished, p, &QObject::deleteLater);
    criticality::killGroup(*p, SIGKILL);
}

void PythonDocs::ask(const QString &helper, const QString &name, Reply reply)
{
    forget();
    if (const auto it = m_kept.constFind(name); it != m_kept.cend()) {
        reply(*it);
        return;
    }
    static const QRegularExpression dotted(QStringLiteral(R"(^[^\W\d]\w*(\.[^\W\d]\w*){0,8}$)"),
                                           QRegularExpression::UseUnicodePropertiesOption);
    QString program = criticality::findProgram(QStringLiteral("python3"));
    if (program.isEmpty())
        program = criticality::findProgram(qEnvironmentVariable("CRITICALITY_PYTHON"));
    if (program.isEmpty() || helper.isEmpty() || !dotted.match(name).hasMatch()) {
        reply(Answer());
        return;
    }
    auto *p = new QProcess(this);
    m_process = p;
    p->setProcessEnvironment(criticality::scrubbedEnvironment());
    p->setWorkingDirectory(QStringLiteral("/"));
    p->setStandardErrorFile(QProcess::nullDevice());
    criticality::dieWithParent(*p);
    const auto done = [this, p, name, reply = std::move(reply)](bool ok) {
        if (p != m_process)
            return;
        m_process = nullptr;
        const QByteArray said = ok ? p->readAllStandardOutput() : QByteArray();
        p->disconnect(this);
        p->deleteLater();
        const QJsonObject o = QJsonDocument::fromJson(said).object();
        const Answer a{o.value(QStringLiteral("text")).toString(), o.value(QStringLiteral("source")).toString(),
                       o.value(QStringLiteral("constant")).toBool()};
        if (ok) {
            if (m_kept.size() >= MostKept)
                m_kept.clear();
            m_kept.insert(name, a);
        }
        reply(a);
    };
    connect(p, &QProcess::finished, this, [done](int code, QProcess::ExitStatus status) {
        done(status == QProcess::NormalExit && code == 0);
    });
    connect(p, &QProcess::errorOccurred, this, [done](QProcess::ProcessError e) {
        if (e == QProcess::FailedToStart)
            done(false);
    });
    QTimer::singleShot(TimeoutMs, p, [p] { criticality::killGroup(*p, SIGKILL); });
    p->start(program, {QStringLiteral("-I"), QStringLiteral("-S"), QStringLiteral("-B"), helper, name});
    p->closeWriteChannel();
}
