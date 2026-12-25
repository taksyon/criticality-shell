// plugin/src/foldertrust.cpp
// SPDX-License-Identifier: GPL-3.0-only
#include "foldertrust.h"

#include <QDir>
#include <QFileInfo>
#include <QJSEngine>

FolderTrust::FolderTrust(QObject *parent) : QObject(parent) {}

FolderTrust *FolderTrust::instance()
{
    // (never deleted: the gates ask it until the process ends)
    static FolderTrust *one = new FolderTrust;
    return one;
}

FolderTrust *FolderTrust::create(QQmlEngine *, QJSEngine *)
{
    FolderTrust *one = instance();
    QJSEngine::setObjectOwnership(one, QJSEngine::CppOwnership);
    return one;
}

void FolderTrust::setFolders(const QStringList &v)
{
    QStringList out;
    for (const QString &f : v) {
        const QString clean = QDir::cleanPath(f);
        if (trustable(clean) && !out.contains(clean))
            out << clean;
    }
    if (out == m_folders)
        return;
    m_folders = out;
    Q_EMIT foldersChanged();
}

QString FolderTrust::realPath(const QString &path) const
{
    if (path.isEmpty())
        return QString();
    QString at = QDir::cleanPath(QFileInfo(path).absoluteFilePath());
    QString tail;
    // up to the nearest part that is there, resolved, and the rest put back
    while (true) {
        const QString real = QFileInfo(at).canonicalFilePath();
        if (!real.isEmpty())
            return tail.isEmpty() ? real : QDir::cleanPath(real + u'/' + tail);
        const int slash = at.lastIndexOf(u'/');
        if (slash <= 0)
            return QDir::cleanPath(path);
        const QString name = at.mid(slash + 1);
        tail = tail.isEmpty() ? name : name + u'/' + tail;
        at = at.left(slash);
    }
}

bool FolderTrust::trustable(const QString &folder) const
{
    if (!folder.startsWith(u'/'))
        return false;
    const QString f = QDir::cleanPath(folder);
    if (f == QLatin1String("/"))
        return false;
    const QString home = QDir::cleanPath(QDir::homePath());
    const QString realHome = QFileInfo(home).canonicalFilePath();
    return f != home && f != realHome;
}

bool FolderTrust::covers(const QString &realFolder) const
{
    if (!realFolder.startsWith(u'/'))
        return false;
    const QString p = QDir::cleanPath(realFolder);
    for (const QString &f : m_folders) {
        if (p == f || p.startsWith(f + u'/'))
            return true;
    }
    return false;
}
