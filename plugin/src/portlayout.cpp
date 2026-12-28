// plugin/src/portlayout.cpp
// SPDX-License-Identifier: GPL-3.0-only
#include "portlayout.h"

#include "plainfile.h"

#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QRegularExpression>
#include <QSaveFile>

#include <algorithm>
#include <cmath>
#include <utility>

namespace portmap {

namespace {

constexpr qint64 LayoutMostBytes = 256 * 1024;
constexpr int LayoutMostPorts = 64;
constexpr int LayoutMostIds = 256;

QStringList idList(const QJsonValue &v)
{
    QStringList out;
    for (const QJsonValue &e : v.toArray()) {
        const QString id = plainName(e.toString(), 200);
        if (!id.isEmpty() && out.size() < LayoutMostIds)
            out << id;
    }
    return out;
}

bool sameMachine(const QJsonObject &o, const Machine &m)
{
    const QJsonObject said = o.value(QLatin1String("machine")).toObject();
    if (!m.known())
        return said.value(QLatin1String("name")).toString() == QLatin1String("unknown-machine");
    return said.value(QLatin1String("vendor")).toString() == m.vendor && said.value(QLatin1String("product")).toString() == m.product
        && said.value(QLatin1String("version")).toString() == m.version;
}

// the ports of a file that is known to be this machine's; "" or what is wrong
QString readPorts(const QJsonObject &o, Layout &out)
{
    const QJsonValue version = o.value(QLatin1String("schemaVersion"));
    if (version.toInt(-1) != SchemaVersion)
        return version.toInt(-1) > SchemaVersion ? QStringLiteral("it is from a newer version of the shell") : QStringLiteral("it has no schemaVersion this shell knows");
    if (!o.value(QLatin1String("ports")).isArray())
        return QStringLiteral("it has no list of ports");
    for (const QJsonValue &v : o.value(QLatin1String("ports")).toArray()) {
        if (out.ports.size() >= LayoutMostPorts)
            break;
        const QJsonObject p = v.toObject();
        SavedPort s;
        s.type = knownType(p.value(QLatin1String("type")).toString());
        s.side = p.value(QLatin1String("side")).toString();
        const QJsonValue at = p.value(QLatin1String("position"));
        // (one port that can't be read costs that port, not the layout)
        if (s.type.isEmpty() || !portSides().contains(s.side) || !at.isDouble() || !std::isfinite(at.toDouble()))
            continue;
        s.position = std::clamp(at.toDouble(), 0.0, 1.0);
        s.label = plainName(p.value(QLatin1String("label")).toString(), 40);
        if (s.label.isEmpty())
            s.label = plainLabel(s.type, s.side);
        for (const auto &[name, field] : idFields())
            s.*field = plainName(p.value(name).toString(), 200);
        bool twice = false;
        for (const SavedPort &other : std::as_const(out.ports))
            twice = twice || other.shares(s);
        if (!twice)
            out.ports << s;
    }
    out.complete = o.value(QLatin1String("complete")).toBool();
    out.internal = idList(o.value(QLatin1String("internal")));
    out.hidden = idList(o.value(QLatin1String("hidden")));
    out.controllers = idList(o.value(QLatin1String("controllers")));
    return {};
}

} // namespace

const QList<std::pair<QString, QString SavedPort::*>> &idFields()
{
    static const QList<std::pair<QString, QString SavedPort::*>> fields{
        {QStringLiteral("usb2"), &SavedPort::usb2},   {QStringLiteral("usb3"), &SavedPort::usb3}, {QStringLiteral("typec"), &SavedPort::typec},
        {QStringLiteral("jack"), &SavedPort::jack},   {QStringLiteral("video"), &SavedPort::video}, {QStringLiteral("net"), &SavedPort::net},
        {QStringLiteral("sd"), &SavedPort::sd},       {QStringLiteral("power"), &SavedPort::power}};
    return fields;
}

QStringList SavedPort::ids() const
{
    QStringList out;
    for (const auto &[name, field] : idFields()) {
        if (!(this->*field).isEmpty())
            out << this->*field;
    }
    return out;
}

bool SavedPort::shares(const SavedPort &other) const
{
    for (const auto &[name, field] : idFields()) {
        if (!(this->*field).isEmpty() && this->*field == other.*field)
            return true;
    }
    return false;
}

bool SavedPort::fits(const SavedPort &other) const
{
    for (const auto &[name, field] : idFields()) {
        if (!(this->*field).isEmpty() && !(other.*field).isEmpty())
            return false;
    }
    return true;
}

void SavedPort::fill(const SavedPort &other)
{
    for (const auto &[name, field] : idFields()) {
        if ((this->*field).isEmpty())
            this->*field = other.*field;
    }
}

const QStringList &portTypes()
{
    static const QStringList types{QStringLiteral("usb-a"),       QStringLiteral("usb-c"),    QStringLiteral("audio"), QStringLiteral("hdmi"),
                                   QStringLiteral("displayport"), QStringLiteral("ethernet"), QStringLiteral("sd"),    QStringLiteral("power"),
                                   QStringLiteral("other")};
    return types;
}

const QStringList &deskTypes()
{
    static const QStringList types = portTypes()
        + QStringList{QStringLiteral("dvi"), QStringLiteral("vga"), QStringLiteral("ps2"), QStringLiteral("serial"), QStringLiteral("optical")};
    return types;
}

const QStringList &portSides()
{
    static const QStringList sides{QStringLiteral("left"), QStringLiteral("right"), QStringLiteral("back"), QStringLiteral("front")};
    return sides;
}

QString knownType(const QString &s)
{
    return portTypes().contains(s) ? s : QString();
}

QString typeName(const QString &type)
{
    static const QStringList names{QStringLiteral("USB-A"),       QStringLiteral("USB-C"),    QStringLiteral("Headphones"), QStringLiteral("HDMI"),
                                   QStringLiteral("DisplayPort"), QStringLiteral("Ethernet"), QStringLiteral("SD card"),    QStringLiteral("Power"),
                                   QStringLiteral("Port"),        QStringLiteral("DVI"),      QStringLiteral("VGA"),        QStringLiteral("PS/2"),
                                   QStringLiteral("Serial"),      QStringLiteral("Optical audio")};
    const qsizetype i = deskTypes().indexOf(type);
    return i < 0 ? QStringLiteral("Port") : names.at(i);
}

QString plainLabel(const QString &type, const QString &side, const QStringList &taken)
{
    const QString name = typeName(type);
    const QString base = side.isEmpty() ? name : side.left(1).toUpper() + side.mid(1) + QLatin1Char(' ') + name;
    QString out = base;
    for (int n = 2; taken.contains(out); ++n)
        out = base + QLatin1Char(' ') + QString::number(n);
    return out;
}

QString layoutName(const Machine &m)
{
    if (!m.known())
        return QStringLiteral("unknown-machine.json");
    static const QRegularExpression other(QStringLiteral("[^a-z0-9]+"));
    QString s = (m.vendor + QLatin1Char('-') + m.product + QLatin1Char('-') + m.version).toLower();
    s.replace(other, QStringLiteral("-"));
    while (s.startsWith(QLatin1Char('-')))
        s.remove(0, 1);
    while (s.endsWith(QLatin1Char('-')))
        s.chop(1);
    return (s.isEmpty() ? QStringLiteral("machine") : s.left(120)) + QStringLiteral(".json");
}

Layout loadLayout(const QString &dir, const Machine &m)
{
    Layout none;
    if (dir.isEmpty())
        return none;
    const QString own = layoutName(m);
    // its own name first, so that a second file for the machine is never
    // the one that counts
    QStringList names = QDir(dir).entryList({QStringLiteral("*.json")}, QDir::Files, QDir::Name);
    if (names.removeOne(own))
        names.prepend(own);
    for (const QString &name : std::as_const(names)) {
        const QString path = dir + QLatin1Char('/') + name;
        QByteArray bytes;
        const auto read = criticality::readPlainFile(path, LayoutMostBytes, &bytes);
        QJsonParseError parsed;
        const QJsonDocument doc = read == criticality::PlainRead::Ok ? QJsonDocument::fromJson(bytes, &parsed) : QJsonDocument();
        if (!doc.isObject()) {
            if (name == own) {
                none.file = path;
                none.error = read != criticality::PlainRead::Ok ? QStringLiteral("it can't be read")
                    : parsed.error != QJsonParseError::NoError ? QStringLiteral("it is not JSON (%1)").arg(parsed.errorString())
                                                               : QStringLiteral("it is not a layout");
                return none;
            }
            continue;
        }
        const QJsonObject o = doc.object();
        if (!sameMachine(o, m)) {
            if (name == own) {
                none.file = path;
                none.error = QStringLiteral("it names another machine");
                return none;
            }
            continue;
        }
        Layout out;
        out.file = path;
        out.error = readPorts(o, out);
        out.found = out.error.isEmpty();
        if (!out.found) {
            none.file = path;
            none.error = out.error;
            return none;
        }
        return out;
    }
    return none;
}

QByteArray layoutJson(const Layout &l, const Machine &m, bool shared)
{
    QJsonObject machine;
    if (m.known()) {
        machine.insert(QStringLiteral("vendor"), m.vendor);
        machine.insert(QStringLiteral("product"), m.product);
        machine.insert(QStringLiteral("version"), m.version);
    } else {
        machine.insert(QStringLiteral("name"), QStringLiteral("unknown-machine"));
    }
    QJsonArray ports;
    QStringList taken;
    for (const SavedPort &p : l.ports) {
        const QString label = shared ? plainLabel(p.type, p.side, taken) : p.label;
        taken << label;
        QJsonObject o{{QStringLiteral("label"), label},
                      {QStringLiteral("type"), p.type},
                      {QStringLiteral("side"), p.side},
                      {QStringLiteral("position"), std::round(p.position * 1000) / 1000}};
        for (const auto &[name, field] : idFields()) {
            if (!(p.*field).isEmpty())
                o.insert(name, p.*field);
        }
        ports.append(o);
    }
    QJsonObject o{{QStringLiteral("schemaVersion"), SchemaVersion}, {QStringLiteral("machine"), machine}, {QStringLiteral("ports"), ports}};
    if (!shared) {
        o.insert(QStringLiteral("complete"), l.complete);
        o.insert(QStringLiteral("hidden"), QJsonArray::fromStringList(l.hidden));
        o.insert(QStringLiteral("controllers"), QJsonArray::fromStringList(l.controllers));
    }
    o.insert(QStringLiteral("internal"), QJsonArray::fromStringList(l.internal));
    return QJsonDocument(o).toJson();
}

QString saveLayout(const QString &dir, const Layout &l, const Machine &m)
{
    if (!QDir().mkpath(dir))
        return QStringLiteral("can't make %1").arg(dir);
    const QString path = dir + QLatin1Char('/') + layoutName(m);
    // one that could not be read is put aside, not written over: it may be
    // mended by hand yet
    if (QFileInfo::exists(path) && !loadLayout(dir, m).found) {
        const QString aside = path + QStringLiteral(".unreadable");
        QFile::remove(aside);
        if (!QFile::rename(path, aside))
            return QStringLiteral("can't move the unreadable %1 aside").arg(path);
    }
    QSaveFile out(path);
    const QByteArray text = layoutJson(l, m, false);
    if (!out.open(QIODevice::WriteOnly) || out.write(text) != text.size() || !out.commit())
        return QStringLiteral("can't write %1: %2").arg(path, out.errorString());
    return {};
}

} // namespace portmap
