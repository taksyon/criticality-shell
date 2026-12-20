// plugin/src/keyinfo.h
// SPDX-License-Identifier: GPL-3.0-only
#pragma once

#include <QObject>
#include <QString>
#include <QtQml/qqmlregistration.h>

// Names for what a key event carries, for the key interrogator (the tool
// rack): QML gets the numbers, not what they are called.
class KeyInfo : public QObject
{
    Q_OBJECT
    QML_ELEMENT
    QML_SINGLETON

public:
    explicit KeyInfo(QObject *parent = nullptr) : QObject(parent) {}

    // the XKB keysym's name ("Return", "XF86AudioMute", "aacute"); "" for none
    Q_INVOKABLE QString keysymName(quint32 keysym) const;
    // Qt's name for its key code, without the "Key_" ("Return", "VolumeMute")
    Q_INVOKABLE QString qtKeyName(int key) const;
};
