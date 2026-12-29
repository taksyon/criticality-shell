// plugin/src/codeplaces.h
// SPDX-License-Identifier: GPL-3.0-only
#pragma once

#include <QDir>
#include <QFileInfo>
#include <QJsonArray>
#include <QJsonObject>
#include <QJsonValue>
#include <QList>
#include <QString>
#include <QUrl>

#include <algorithm>

// Files and places in them as language servers name them (CodeAssist's
// definition(), CodeWithin's way to a declaration).
namespace criticality {

// definitions listed when there are several, and how much of a file is read
// for one
constexpr int MaxPlaces = 50;
constexpr qint64 MaxPlaceBytes = 4 << 20;

inline QString uriOf(const QString &path)
{
    return QUrl::fromLocalFile(path).toString(QUrl::FullyEncoded);
}

inline bool samePath(const QString &a, const QString &b)
{
    if (a.isEmpty() || b.isEmpty())
        return false;
    if (QDir::cleanPath(a) == QDir::cleanPath(b))
        return true;
    const QString ca = QFileInfo(a).canonicalFilePath();
    return !ca.isEmpty() && ca == QFileInfo(b).canonicalFilePath();
}

// a place a definition is at
struct Place {
    QString path;
    int line = 0;
    int column = 0;
    QString text;
};

// The places of an answer to textDocument/definition: a Location, a list of
// them, or of LocationLinks (their selection range). One line of a file
// counts once, and what is no file on this machine not at all.
inline QList<Place> placesOf(const QJsonValue &result)
{
    const QJsonArray all = result.isObject() ? QJsonArray{result} : result.toArray();
    QList<Place> out;
    for (const QJsonValue &v : all) {
        const QJsonObject o = v.toObject();
        const bool link = o.contains(QStringLiteral("targetUri"));
        const QUrl url(o.value(link ? QStringLiteral("targetUri") : QStringLiteral("uri")).toString());
        const QString local = url.toLocalFile();
        if (local.isEmpty())
            continue;
        const QString key = !link ? QStringLiteral("range")
            : o.contains(QStringLiteral("targetSelectionRange")) ? QStringLiteral("targetSelectionRange")
                                                                 : QStringLiteral("targetRange");
        const QJsonObject start = o.value(key).toObject().value(QStringLiteral("start")).toObject();
        // cleaned: qmlls answers through the qmldir's ../ path
        const Place p{QDir::cleanPath(local), start.value(QStringLiteral("line")).toInt(),
                      start.value(QStringLiteral("character")).toInt(), QString()};
        const bool known = std::any_of(out.cbegin(), out.cend(), [&p](const Place &q) {
            return q.path == p.path && q.line == p.line;
        });
        if (!known)
            out.append(p);
        if (out.size() >= MaxPlaces)
            break;
    }
    return out;
}

} // namespace criticality
