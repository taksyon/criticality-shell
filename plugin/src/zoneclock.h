// plugin/src/zoneclock.h
// SPDX-License-Identifier: GPL-3.0-only
#pragma once

#include <QObject>
#include <QStringList>
#include <QVariantList>
#include <QtQml/qqmlregistration.h>

// Time zones for the converter (modules/tools/ConverterWindow.qml), from
// Qt's own zone data (QTimeZone: the system's tzdata), so a time is read
// with each zone's rules on that day, summer time and all. QML's engine
// has no Intl, and a JS Date knows only UTC and the local zone.
class ZoneClock : public QObject
{
    Q_OBJECT
    QML_ELEMENT
    QML_SINGLETON
    // every zone id the system knows, sorted ("Europe/London", ...)
    Q_PROPERTY(QStringList zones READ zones CONSTANT)
    // the machine's own zone id
    Q_PROPERTY(QString local READ local CONSTANT)

public:
    explicit ZoneClock(QObject *parent = nullptr);

    QStringList zones() const;
    QString local() const;

    // whether a zone id is known
    Q_INVOKABLE bool known(const QString &zone) const;
    // `when` ("yyyy-MM-dd HH:mm", or "" for now) as a wall clock in
    // `from`, shown in each of `to`: a list of { zone, date, time, day
    // (days after or before the date in `from`), abbreviation, offset
    // ("+05:30"), dst, valid }. The first entry is `from` itself, with
    // `moved` true when that wall time does not exist there (the hour
    // skipped as summer time starts: the time is the one it comes to).
    Q_INVOKABLE QVariantList convert(const QString &when, const QString &from, const QStringList &to) const;
};
