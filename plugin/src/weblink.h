// plugin/src/weblink.h
// SPDX-License-Identifier: GPL-3.0-only
#pragma once

#include <QObject>
#include <QString>
#include <QtQml/qqmlregistration.h>

// A web address before it is handed to a browser (services/Links.qml): one
// argument that is sure to be read as an address, or nothing. And whether
// Ctrl is down, for a click whose signal does not say (a link in a Text).
class WebLink : public QObject
{
    Q_OBJECT
    QML_ELEMENT
    QML_SINGLETON

public:
    explicit WebLink(QObject *parent = nullptr) : QObject(parent) {}

    // The address written out in plain ASCII, all else percent-encoded, so
    // it begins with http:// or https:// and has no space, quote or control
    // character in it; "" for anything that is not http or https with a
    // host, or is longer than a page's address ever is.
    Q_INVOKABLE static QString clean(const QString &url);

    // Ctrl held, as of the last input the shell was given
    Q_INVOKABLE static bool turned();
};
