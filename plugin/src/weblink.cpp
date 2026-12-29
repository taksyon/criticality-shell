// plugin/src/weblink.cpp
// SPDX-License-Identifier: GPL-3.0-only
#include "weblink.h"

#include <QGuiApplication>
#include <QUrl>

namespace {
// (an argument may be 128 KB; an address cut short would lead elsewhere,
// so a longer one is refused)
constexpr qsizetype kLongest = 32000;
}

QString WebLink::clean(const QString &url)
{
    const QString words = url.trimmed();
    if (words.isEmpty() || words.size() > kLongest)
        return {};
    const QUrl to(words, QUrl::TolerantMode);
    const QString scheme = to.scheme();
    if (!to.isValid() || (scheme != QLatin1String("http") && scheme != QLatin1String("https")) || to.host().isEmpty())
        return {};
    QByteArray out = to.toEncoded(QUrl::FullyEncoded);
    // (Firefox has read "a|b" on its command line as two pages)
    out.replace('|', "%7C");
    out.replace('\'', "%27");
    if (out.size() > kLongest || !(out.startsWith("http://") || out.startsWith("https://")))
        return {};
    for (const char c : std::as_const(out))
        if (c <= ' ' || c > '~' || c == '"' || c == '\\' || c == '`' || c == '<' || c == '>')
            return {};
    return QString::fromLatin1(out);
}

bool WebLink::turned()
{
    return QGuiApplication::keyboardModifiers().testFlag(Qt::ControlModifier);
}
