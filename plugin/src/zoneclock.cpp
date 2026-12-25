// plugin/src/zoneclock.cpp
// SPDX-License-Identifier: GPL-3.0-only
#include "zoneclock.h"

#include <QDateTime>
#include <QTimeZone>
#include <QVariantMap>

#include <algorithm>

namespace {

QString offsetText(int seconds)
{
    const QChar sign = seconds < 0 ? QLatin1Char('-') : QLatin1Char('+');
    seconds = std::abs(seconds);
    return QStringLiteral("%1%2:%3").arg(sign).arg(seconds / 3600, 2, 10, QLatin1Char('0')).arg((seconds % 3600) / 60, 2, 10, QLatin1Char('0'));
}

QVariantMap face(const QDateTime &at, const QString &zone, const QDate &home)
{
    const QTimeZone tz(zone.toUtf8());
    QVariantMap m;
    m.insert(QStringLiteral("zone"), zone);
    if (!tz.isValid() || !at.isValid()) {
        m.insert(QStringLiteral("valid"), false);
        return m;
    }
    const QDateTime there = at.toTimeZone(tz);
    m.insert(QStringLiteral("valid"), true);
    m.insert(QStringLiteral("date"), there.date().toString(QStringLiteral("yyyy-MM-dd")));
    m.insert(QStringLiteral("weekday"), there.date().toString(QStringLiteral("ddd")));
    m.insert(QStringLiteral("time"), there.time().toString(QStringLiteral("HH:mm")));
    m.insert(QStringLiteral("day"), int(home.daysTo(there.date())));
    m.insert(QStringLiteral("abbreviation"), tz.abbreviation(there));
    m.insert(QStringLiteral("offset"), offsetText(tz.offsetFromUtc(there)));
    m.insert(QStringLiteral("dst"), tz.isDaylightTime(there));
    return m;
}

} // namespace

ZoneClock::ZoneClock(QObject *parent)
    : QObject(parent)
{
}

QStringList ZoneClock::zones() const
{
    QStringList out;
    for (const QByteArray &id : QTimeZone::availableTimeZoneIds())
        out.append(QString::fromUtf8(id));
    std::sort(out.begin(), out.end());
    return out;
}

QString ZoneClock::local() const
{
    return QString::fromUtf8(QTimeZone::systemTimeZoneId());
}

bool ZoneClock::known(const QString &zone) const
{
    return !zone.isEmpty() && QTimeZone::isTimeZoneIdAvailable(zone.toUtf8());
}

QVariantList ZoneClock::convert(const QString &when, const QString &from, const QStringList &to) const
{
    QVariantList out;
    const QTimeZone tz(from.toUtf8());
    QDateTime at;
    bool moved = false;
    if (!tz.isValid())
        return out;
    if (when.trimmed().isEmpty()) {
        at = QDateTime::currentDateTime().toTimeZone(tz);
    } else {
        const QDateTime asked = QDateTime::fromString(when.trimmed(), QStringLiteral("yyyy-MM-dd HH:mm"));
        if (!asked.isValid())
            return out;
        // a wall time in the gap as summer time starts comes forward to
        // the time it becomes; in the hour that repeats as it ends, the
        // first of the two
        at = QDateTime(asked.date(), asked.time(), tz, QDateTime::TransitionResolution::RelativeToBefore);
        moved = at.isValid() && at.time() != asked.time();
    }
    const QDate home = at.date();
    QVariantMap first = face(at, from, home);
    first.insert(QStringLiteral("moved"), moved);
    out.append(first);
    for (const QString &z : to)
        out.append(face(at, z, home));
    return out;
}
