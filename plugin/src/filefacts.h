// plugin/src/filefacts.h
// SPDX-License-Identifier: GPL-3.0-only
#pragma once

#include <QObject>
#include <QString>
#include <QtQml/qqmlregistration.h>

// What a path is, asked without opening it. A path another program chose
// (a notification's picture, a file handed to the reader) can be a pipe,
// which blocks whoever opens it until somebody writes, or a device that
// never ends: QML cannot tell, and both stop the shell. stat() tells
// without touching the thing.
class FileFacts : public QObject
{
    Q_OBJECT
    QML_ELEMENT
    QML_SINGLETON

public:
    explicit FileFacts(QObject *parent = nullptr);

    // the size in bytes of `path` (a path or a file: URL) when it is a
    // regular file, links followed; -1 for anything else (a folder, a
    // pipe, a device, a socket, nothing there)
    Q_INVOKABLE static qint64 plainSize(const QString &path);
    // whether anything at all is at `path` (a pipe and a device count)
    Q_INVOKABLE static bool exists(const QString &path);
};
