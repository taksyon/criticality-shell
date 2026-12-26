// plugin/src/filechooserportal.h
// SPDX-License-Identifier: GPL-3.0-only
#pragma once

#include <QDBusMessage>
#include <QHash>
#include <QObject>
#include <QQmlParserStatus>
#include <QString>
#include <QVariantMap>
#include <QtQml/qqmlregistration.h>

class QDBusConnection;
class QDBusServiceWatcher;
class PortalObject;

// The backend of xdg-desktop-portal's file chooser: other applications'
// open and save dialogs, answered by the shell's picker
// (services/FilePortal.qml, off unless files.portal is on).
//
// While `enabled` it owns org.freedesktop.impl.portal.desktop.criticality on
// a session bus connection of its own, and each OpenFile, SaveFile or
// SaveFiles call comes out as asked(handle, call, what), `what` being what
// FilePicker.ask takes. The caller waits until answer(handle, ...) is called,
// however long that is. closed(handle) says that nobody waits any more: the
// application took its request back, or the portal went.
//
// The name is taken from whoever has it: with the shell away it is
// helper/crit-portal.cpp's, which D-Bus starts and which passes the calls on
// to another backend.
class FileChooserPortal : public QObject, public QQmlParserStatus
{
    Q_OBJECT
    Q_INTERFACES(QQmlParserStatus)
    QML_ELEMENT
    Q_PROPERTY(bool enabled READ enabled WRITE setEnabled NOTIFY enabledChanged)
    // the backend it is, by the end of its name (org.freedesktop.impl.portal.
    // desktop.<desktop>), set before it is enabled. The checks have one
    // stand in for GTK's
    Q_PROPERTY(QString desktop MEMBER m_desktop)
    // the name is this shell's: calls come here
    Q_PROPERTY(bool serving READ serving NOTIFY servingChanged)

public:
    explicit FileChooserPortal(QObject *parent = nullptr);
    ~FileChooserPortal() override;

    bool enabled() const { return m_enabled; }
    void setEnabled(bool enabled);
    bool serving() const { return m_serving; }

    // (nothing is put on the bus until the name to take is known)
    void classBegin() override {}
    void componentComplete() override;

    // What was picked: FilePicker's answer ({ ok, paths, filter, choices }).
    // Once; a handle already answered or closed is left alone.
    Q_INVOKABLE void answer(const QString &handle, const QVariantMap &answer);

Q_SIGNALS:
    void enabledChanged();
    void servingChanged();
    void asked(const QString &handle, const QString &call, const QVariantMap &what);
    void closed(const QString &handle);

private:
    friend class PortalObject;

    struct Pending {
        QDBusMessage message;
        // SaveFiles: the names to be saved in the folder picked
        QStringList names;
        // the filters as they came, to be handed back as they were
        QVariantList filters;
    };

    bool handleMessage(const QDBusMessage &message, const QDBusConnection &connection);
    void start();
    void stop();
    void setServing(bool serving);
    void refuse(const QString &handle, uint response);
    void callerGone(const QString &service);

    QString m_desktop = QStringLiteral("criticality");
    // the name taken, while enabled
    QString m_name;
    bool m_enabled = false;
    bool m_ready = false;
    bool m_serving = false;
    QString m_connectionName;
    PortalObject *m_object = nullptr;
    QDBusServiceWatcher *m_callers = nullptr;
    QHash<QString, Pending> m_pending;
};
