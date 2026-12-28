// plugin/src/portdesk.cpp
// SPDX-License-Identifier: GPL-3.0-only
#include "portdesk.h"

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

constexpr qint64 DeskMostBytes = 512 * 1024;
constexpr int DeskMostModules = 32;
constexpr int DeskMostPorts = 64; // of a module
constexpr int DeskMostIds = 256;

// ---- millimetres -----------------------------------------------------------
// A tower's back, as ATX has it: the board's sockets are 159 by 44 and stand
// on end, the slots are 20.32 apart below them, and the supply is 150 by 86.
constexpr double SlotPitch = 20.32;
constexpr double BracketLong = 120;
constexpr double PartsLeft = 16;
constexpr double BoardTop = 22;
constexpr double SlotsTop = 189;
constexpr double SupplyTop = 352;
constexpr double SupplyTall = 86;

QRectF onTower(double x, double y, double w, double h)
{
    const QSizeF f = faceSize(QStringLiteral("tower"), QStringLiteral("back"));
    return {x / f.width(), y / f.height(), w / f.width(), h / f.height()};
}

double number(const QJsonValue &v, double otherwise)
{
    const double d = v.toDouble(otherwise);
    return std::isfinite(d) ? d : otherwise;
}

int quarter(int turn)
{
    return ((turn / 90) % 4 + 4) % 4 * 90;
}

double thousandth(double v)
{
    return std::round(v * 1000) / 1000;
}

QStringList deskIds(const QJsonValue &v)
{
    QStringList out;
    for (const QJsonValue &e : v.toArray()) {
        const QString id = plainName(e.toString(), 200);
        if (!id.isEmpty() && out.size() < DeskMostIds)
            out << id;
    }
    return out;
}

// what a machine's own file is matched by
QJsonObject deskMachine(const Machine &m)
{
    const QString vendor = realWords(m.vendor), product = realWords(m.product), version = realWords(m.version);
    if (!product.isEmpty())
        return {{QStringLiteral("vendor"), vendor}, {QStringLiteral("product"), product}, {QStringLiteral("version"), version}};
    const QString maker = realWords(m.boardVendor), board = realWords(m.boardName);
    if (!board.isEmpty())
        return {{QStringLiteral("boardVendor"), maker}, {QStringLiteral("boardName"), board}};
    return {{QStringLiteral("name"), QStringLiteral("unknown-machine")}};
}

QString fileWord(QString s)
{
    static const QRegularExpression other(QStringLiteral("[^a-z0-9]+"));
    s = s.toLower().replace(other, QStringLiteral("-"));
    while (s.startsWith(QLatin1Char('-')))
        s.remove(0, 1);
    while (s.endsWith(QLatin1Char('-')))
        s.chop(1);
    return s.left(120);
}

const QRegularExpression &pciAddress()
{
    static const QRegularExpression re(QStringLiteral("[0-9a-f]{4,}:[0-9a-f]{2}:[0-9a-f]{2}\\.[0-7]"));
    return re;
}

// "HDMI-A" of "HDMI-A-1", and the 1
std::pair<QString, int> connectorName(const QString &name)
{
    const qsizetype dash = name.lastIndexOf(QLatin1Char('-'));
    return {name.left(dash), name.mid(dash + 1).toInt()};
}

QString pciOfVideo(const Video &v)
{
    const auto m = pciAddress().match(v.id);
    return m.hasMatch() ? m.captured(0) : QString();
}

// a graphics card's connectors of one kind in their order: the number each
// has counts every card's
QList<const Video *> alike(const Scan &s, const QString &address, const QString &stem)
{
    QList<const Video *> out;
    for (const Video &v : s.videos) {
        if (pciOfVideo(v) == address && connectorName(v.name).first == stem)
            out << &v;
    }
    std::sort(out.begin(), out.end(), [](const Video *a, const Video *b) { return connectorName(a->name).second < connectorName(b->name).second; });
    return out;
}

// the id of what isn't there, made unlike any other module's of the kind
constexpr QLatin1Char Absent('|');

SavedPort readPort(const QJsonObject &p, const QStringList &taken)
{
    SavedPort s;
    const QString type = p.value(QLatin1String("type")).toString();
    if (!deskTypes().contains(type) || !p.value(QLatin1String("x")).isDouble() || !p.value(QLatin1String("y")).isDouble())
        return s;
    s.type = type;
    s.x = std::clamp(number(p.value(QLatin1String("x")), 0.5), 0.0, 1.0);
    s.y = std::clamp(number(p.value(QLatin1String("y")), 0.5), 0.0, 1.0);
    s.turn = quarter(p.value(QLatin1String("turn")).toInt());
    s.label = plainName(p.value(QLatin1String("label")).toString(), 40);
    if (s.label.isEmpty())
        s.label = deskLabel(type, taken);
    for (const auto &[name, field] : idFields())
        s.*field = plainName(p.value(name).toString(), 200);
    return s;
}

// "" (and `out` filled) or what is wrong with it
bool readModule(const QJsonObject &o, Module &out)
{
    static const QStringList kinds{QStringLiteral("board"), QStringLiteral("card"), QStringLiteral("panel"), QStringLiteral("supply"), QStringLiteral("chassis")};
    out.kind = o.value(QLatin1String("kind")).toString();
    if (!kinds.contains(out.kind))
        return false;
    out.id = plainName(o.value(QLatin1String("id")).toString(), 40);
    out.name = plainName(o.value(QLatin1String("name")).toString(), 40);
    const QString face = o.value(QLatin1String("face")).toString();
    out.face = deskFaces().contains(face) ? face : QStringLiteral("back");
    out.turn = quarter(o.value(QLatin1String("turn")).toInt());
    const QJsonArray r = o.value(QLatin1String("rect")).toArray();
    if (r.size() == 4) {
        const double w = std::clamp(number(r.at(2), 0.3), 0.01, 1.0), h = std::clamp(number(r.at(3), 0.1), 0.01, 1.0);
        out.at = QRectF(std::clamp(number(r.at(0), 0), 0.0, 1 - w), std::clamp(number(r.at(1), 0), 0.0, 1 - h), w, h);
    }
    out.is = deskIds(o.value(QLatin1String("is")));
    out.slot = plainName(o.value(QLatin1String("slot")).toString(), 200);
    QStringList taken;
    for (const QJsonValue &v : o.value(QLatin1String("ports")).toArray()) {
        const SavedPort p = readPort(v.toObject(), taken);
        if (p.type.isEmpty() || out.ports.size() >= DeskMostPorts
            || std::any_of(out.ports.begin(), out.ports.end(), [&](const SavedPort &q) { return q.shares(p); }))
            continue;
        taken << p.label;
        out.ports << p;
    }
    return true;
}

// `shared`: for others: plain labels, and nothing of where it is here
QJsonObject writeModule(const Module &m, const Scan &s, bool shared)
{
    QJsonArray ports;
    QStringList taken;
    for (const SavedPort &p : m.ports) {
        const QString label = shared ? deskLabel(p.type, taken) : p.label;
        taken << label;
        QJsonObject o{{QStringLiteral("label"), label}, {QStringLiteral("type"), p.type}, {QStringLiteral("x"), thousandth(p.x)}, {QStringLiteral("y"), thousandth(p.y)}};
        if (p.turn != 0)
            o.insert(QStringLiteral("turn"), p.turn);
        for (const auto &[name, field] : idFields()) {
            const QString id = toFile(p.*field, s, m.address);
            // (one that names a place on this machine's buses is no use to others)
            if (!id.isEmpty() && !(shared && m.kind == QLatin1String("card") && !id.contains(QLatin1String("card."))))
                o.insert(name, id);
        }
        ports.append(o);
    }
    QJsonObject o{{QStringLiteral("kind"), m.kind}, {QStringLiteral("ports"), ports}, {QStringLiteral("is"), QJsonArray::fromStringList(m.is)}};
    if (!shared) {
        o.insert(QStringLiteral("id"), m.id);
        o.insert(QStringLiteral("name"), m.name);
        o.insert(QStringLiteral("face"), m.face);
        o.insert(QStringLiteral("turn"), m.turn);
        o.insert(QStringLiteral("rect"), QJsonArray{thousandth(m.at.x()), thousandth(m.at.y()), thousandth(m.at.width()), thousandth(m.at.height())});
        if (!m.slot.isEmpty())
            o.insert(QStringLiteral("slot"), m.slot);
    }
    return o;
}

QString writeWhole(const QString &path, const QByteArray &text)
{
    QSaveFile out(path);
    if (!out.open(QIODevice::WriteOnly) || out.write(text) != text.size() || !out.commit())
        return QStringLiteral("can't write %1: %2").arg(path, out.errorString());
    return {};
}

QString cardIs(const Pci &p)
{
    return QStringLiteral("%1:%2 %3:%4").arg(p.vendor, p.device, p.subVendor, p.subDevice);
}

QString cardName(const Pci &p)
{
    return p.kind == 0x03 ? QStringLiteral("Graphics card")
        : p.kind == 0x02  ? QStringLiteral("Network card")
        : p.kind == 0x04  ? QStringLiteral("Sound card")
        : p.kind == 0x0c  ? QStringLiteral("USB card")
                          : QStringLiteral("Card");
}

// each card once (its functions share a slot), by where it is
QList<const Pci *> cards(const Scan &s, const Desk &d)
{
    QList<const Pci *> out;
    for (const Pci &p : s.pci) {
        const QString slot = p.slotPath();
        // (what the firmware has on the first bus has no slot)
        if (p.dock || !p.path.contains(QLatin1Char('/')) || d.onBoard.contains(slot) || (p.onBoard && !d.onCard.contains(slot)))
            continue;
        if (std::none_of(out.begin(), out.end(), [&](const Pci *q) { return q->slot() == p.slot(); }))
            out << &p;
    }
    std::sort(out.begin(), out.end(), [](const Pci *a, const Pci *b) { return a->path < b->path; });
    return out;
}

QString freshId(const QString &stem, const QList<Module> &modules)
{
    for (int n = 1;; ++n) {
        const QString id = stem + QLatin1Char('-') + QString::number(n);
        if (std::none_of(modules.begin(), modules.end(), [&](const Module &m) { return m.id == id; }))
            return id;
    }
}

Module cardModule(const Pci &p, const QList<Module> &others)
{
    Module m;
    m.kind = QStringLiteral("card");
    m.id = freshId(QStringLiteral("card"), others);
    m.name = cardName(p);
    QStringList names;
    for (const Module &o : others)
        names << o.name;
    for (int n = 2; names.contains(m.name); ++n)
        m.name = cardName(p) + QLatin1Char(' ') + QString::number(n);
    m.is = {cardIs(p)};
    m.slot = p.slotPath();
    m.address = p.slot();
    m.what = p.name;
    // the first free slot down from the board (its order among several is
    // not known: the user moves it)
    const bool flipped = std::any_of(others.begin(), others.end(), [](const Module &o) { return o.kind == QLatin1String("supply") && o.at.y() < 0.3; });
    const double top = SlotsTop + (flipped ? SupplyTall : 0);
    const int tall = p.kind == 0x03 ? 2 : 1;
    int at = 0;
    for (; at + tall < 7; ++at) {
        const QRectF here = onTower(PartsLeft, top + at * SlotPitch, BracketLong, tall * SlotPitch - 2);
        if (std::none_of(others.begin(), others.end(), [&](const Module &o) { return o.face == QLatin1String("back") && o.at.intersects(here); }))
            break;
    }
    m.at = onTower(PartsLeft, top + at * SlotPitch, BracketLong, tall * SlotPitch - 2);
    return m;
}

} // namespace

const QStringList &deskFaces()
{
    static const QStringList faces{QStringLiteral("back"), QStringLiteral("front"), QStringLiteral("top"), QStringLiteral("left"), QStringLiteral("right")};
    return faces;
}

QSizeF faceSize(const QString &view, const QString &face)
{
    const bool side = face == QLatin1String("left") || face == QLatin1String("right");
    const bool top = face == QLatin1String("top");
    if (view == QLatin1String("compact"))
        return side ? QSizeF(200, 90) : top ? QSizeF(220, 200) : QSizeF(220, 90);
    return side ? QSizeF(420, 450) : top ? QSizeF(210, 420) : QSizeF(210, 450);
}

bool Module::in(const QString &view) const
{
    return kind == QLatin1String("panel") || (kind == QLatin1String("chassis")) == (view == QLatin1String("compact"));
}

bool Module::absent() const
{
    return kind == QLatin1String("card") && (state == QLatin1String("gone") || state == QLatin1String("swapped"));
}

QPointF Module::onFace(double x, double y) const
{
    const QPointF t = turn == 90 ? QPointF(1 - y, x) : turn == 180 ? QPointF(1 - x, 1 - y) : turn == 270 ? QPointF(y, 1 - x) : QPointF(x, y);
    return {at.x() + t.x() * at.width(), at.y() + t.y() * at.height()};
}

QPointF Module::inside(double fx, double fy) const
{
    const double x = std::clamp((fx - at.x()) / std::max(0.001, at.width()), 0.0, 1.0);
    const double y = std::clamp((fy - at.y()) / std::max(0.001, at.height()), 0.0, 1.0);
    return turn == 90 ? QPointF(y, 1 - x) : turn == 180 ? QPointF(1 - x, 1 - y) : turn == 270 ? QPointF(1 - y, x) : QPointF(x, y);
}

bool Desk::placed() const
{
    return std::any_of(modules.begin(), modules.end(), [](const Module &m) { return !m.ports.isEmpty(); });
}

Module *Desk::module(const QString &id)
{
    const auto it = std::find_if(modules.begin(), modules.end(), [&](const Module &m) { return m.id == id; });
    return it == modules.end() ? nullptr : &*it;
}

const Module *Desk::module(const QString &id) const
{
    return const_cast<Desk *>(this)->module(id);
}

QString realWords(const QString &s)
{
    // what boards come with where the builder was to write something
    static const QStringList forms{
        QStringLiteral("default string"),       QStringLiteral("to be filled by o.e.m."), QStringLiteral("to be filled by oem"), QStringLiteral("system product name"),
        QStringLiteral("system version"),       QStringLiteral("system manufacturer"),    QStringLiteral("system name"),         QStringLiteral("base board"),
        QStringLiteral("baseboard"),            QStringLiteral("base board product name"), QStringLiteral("base board manufacturer"), QStringLiteral("base board version"),
        QStringLiteral("product name"),         QStringLiteral("not specified"),          QStringLiteral("not applicable"),      QStringLiteral("not available"),
        QStringLiteral("none"),                 QStringLiteral("n/a"),                    QStringLiteral("unknown"),             QStringLiteral("undefined"),
        QStringLiteral("o.e.m."),               QStringLiteral("oem"),                    QStringLiteral("empty"),               QStringLiteral("invalid"),
        QStringLiteral("all series"),           QStringLiteral("standard"),               QStringLiteral("0123456789"),          QStringLiteral("x.x"),
        QStringLiteral("type2 - board product name"), QStringLiteral("type1productconfigid")};
    static const QRegularExpression something(QStringLiteral("[a-zA-Z1-9]"));
    return forms.contains(s.trimmed().toLower()) || !s.contains(something) ? QString() : s.trimmed();
}

QString guessView(const Machine &m)
{
    if (m.laptop())
        return QStringLiteral("laptop");
    // low and flat ones, all in one with the screen, sticks and bricks
    static const QList<int> small{5, 13, 15, 16, 24, 33, 34, 35, 36};
    if (small.contains(m.chassis))
        return QStringLiteral("compact");
    return m.chassis <= 2 && m.screen ? QStringLiteral("laptop") : QStringLiteral("tower");
}

QString deskLabel(const QString &type, const QStringList &taken)
{
    const QString base = type == QLatin1String("audio") ? QStringLiteral("Audio") : typeName(type);
    QString out = base;
    for (int n = 2; taken.contains(out); ++n)
        out = base + QLatin1Char(' ') + QString::number(n);
    return out;
}

// ---- ids -------------------------------------------------------------------

QString toFile(const QString &id, const Scan &s, const QString &card)
{
    const qsizetype absent = id.indexOf(Absent);
    if (absent >= 0)
        return id.mid(absent + 1); // (as it was in the file)
    QString out = id;
    for (const Video &v : s.videos) {
        if (v.id != id || pciOfVideo(v).isEmpty())
            continue;
        const auto [stem, _] = connectorName(v.name);
        const QList<const Video *> of = alike(s, pciOfVideo(v), stem);
        out = QStringLiteral("pci-%1/%2#%3").arg(pciOfVideo(v), stem).arg(of.indexOf(&v) + 1);
        break;
    }
    for (const Jack &j : s.jacks) {
        if (j.id == id && !j.pci.isEmpty())
            out = QStringLiteral("jack-pci-%1/%2").arg(j.pci, id.section(QLatin1Char('/'), 1));
    }
    const auto m = pciAddress().match(out);
    const qsizetype before = m.hasMatch() ? m.capturedStart() - 4 : -1;
    if (before < 0 || out.mid(before, 4) != QLatin1String("pci-"))
        return out;
    const Pci *p = s.pciAt(m.captured(0));
    if (!p)
        return out;
    const QString name = !card.isEmpty() && p->slot() == card ? QStringLiteral("card.") + p->address.section(QLatin1Char('.'), -1) : QStringLiteral("pci-") + p->path;
    return out.replace(before, 4 + m.capturedLength(), name);
}

QString fromFile(const QString &id, const Scan &s, const QString &card)
{
    static const QRegularExpression named(QStringLiteral("(?:card\\.([0-7])|pci-([0-9a-f]{4,}:[0-9a-f]{2}:[0-9a-f]{2}\\.[0-7](?:/[0-9a-f]{2}\\.[0-7])*))(?=/|#|$)"));
    const auto m = named.match(id);
    if (!m.hasMatch())
        return id;
    QString address;
    if (m.capturedLength(1) > 0) {
        if (!card.isEmpty())
            address = card + QLatin1Char('.') + m.captured(1);
    } else {
        for (const Pci &p : s.pci) {
            if (p.path == m.captured(2))
                address = p.address;
        }
    }
    if (address.isEmpty())
        return id;
    QString out = QString(id).replace(m.capturedStart(), m.capturedLength(), QStringLiteral("pci-") + address);
    if (id.startsWith(QLatin1String("jack-"))) {
        const QString name = out.section(QLatin1Char('/'), 1);
        for (const Jack &j : s.jacks) {
            if (j.pci == address && j.id.section(QLatin1Char('/'), 1) == name)
                return j.id;
        }
        return id;
    }
    static const QRegularExpression nth(QStringLiteral("/([A-Z]+(?:-[A-Z])?)#(\\d+)$"));
    const auto v = nth.match(out);
    if (v.hasMatch()) {
        const QList<const Video *> of = alike(s, address, v.captured(1));
        const int n = v.captured(2).toInt();
        return n >= 1 && n <= of.size() ? of.at(n - 1)->id : id;
    }
    return out;
}

// ---- files -----------------------------------------------------------------

QString deskName(const Machine &m)
{
    const QJsonObject o = deskMachine(m);
    QStringList words;
    for (const char *key : {"vendor", "product", "version", "boardVendor", "boardName", "name"})
        words << o.value(QLatin1String(key)).toString();
    const QString s = fileWord(words.join(QLatin1Char(' ')));
    return (s.isEmpty() ? QStringLiteral("machine") : s) + QStringLiteral(".json");
}

Desk loadDesk(const QString &dir, const Machine &m)
{
    Desk none;
    if (dir.isEmpty())
        return none;
    const QString own = deskName(m);
    const QJsonObject wanted = deskMachine(m);
    QStringList names = QDir(dir).entryList({QStringLiteral("*.json")}, QDir::Files, QDir::Name);
    if (names.removeOne(own))
        names.prepend(own);
    for (const QString &name : std::as_const(names)) {
        const QString path = dir + QLatin1Char('/') + name;
        QByteArray bytes;
        const auto read = criticality::readPlainFile(path, DeskMostBytes, &bytes);
        QJsonParseError parsed;
        const QJsonDocument doc = read == criticality::PlainRead::Ok ? QJsonDocument::fromJson(bytes, &parsed) : QJsonDocument();
        const QJsonObject o = doc.object();
        const int version = o.value(QLatin1String("schemaVersion")).toInt(-1);
        QString wrong;
        if (read != criticality::PlainRead::Ok)
            wrong = QStringLiteral("it can't be read");
        else if (!doc.isObject())
            wrong = parsed.error != QJsonParseError::NoError ? QStringLiteral("it is not JSON (%1)").arg(parsed.errorString()) : QStringLiteral("it is not a layout");
        else if (o.value(QLatin1String("machine")).toObject() != wanted)
            wrong = QStringLiteral("it names another machine");
        // (of another machine, and under another's name: none of ours)
        if (!wrong.isEmpty() && name != own)
            continue;
        if (wrong.isEmpty() && version != DeskSchemaVersion)
            wrong = version > DeskSchemaVersion ? QStringLiteral("it is from a newer version of the shell") : QStringLiteral("it has no schemaVersion this shell knows");
        if (wrong.isEmpty() && !o.value(QLatin1String("modules")).isArray())
            wrong = QStringLiteral("it has no list of modules");
        if (!wrong.isEmpty()) {
            none.file = path;
            none.error = wrong;
            return none;
        }
        Desk out;
        out.found = true;
        out.file = path;
        const QString view = o.value(QLatin1String("view")).toString();
        if (QStringList{QStringLiteral("laptop"), QStringLiteral("tower"), QStringLiteral("compact")}.contains(view))
            out.view = view;
        out.complete = o.value(QLatin1String("complete")).toBool();
        out.hidden = deskIds(o.value(QLatin1String("hidden")));
        out.internal = deskIds(o.value(QLatin1String("internal")));
        out.onBoard = deskIds(o.value(QLatin1String("onBoard")));
        out.onCard = deskIds(o.value(QLatin1String("onCard")));
        out.step = plainName(o.value(QLatin1String("step")).toString(), 20);
        for (const QJsonValue &v : o.value(QLatin1String("modules")).toArray()) {
            Module mod;
            if (out.modules.size() >= DeskMostModules || !readModule(v.toObject(), mod) || mod.at.isEmpty())
                continue;
            if (mod.id.isEmpty() || out.module(mod.id))
                mod.id = freshId(mod.kind, out.modules);
            out.modules << mod;
        }
        return out;
    }
    return none;
}

QByteArray deskJson(const Desk &d, const Scan &s)
{
    const auto lasting = [&](const QStringList &ids) {
        QStringList out;
        for (const QString &id : ids)
            out << toFile(id, s);
        out.removeDuplicates();
        return QJsonArray::fromStringList(out);
    };
    QJsonArray modules;
    for (const Module &m : d.modules)
        modules.append(writeModule(m, s, false));
    QJsonObject o{{QStringLiteral("schemaVersion"), DeskSchemaVersion}, {QStringLiteral("machine"), deskMachine(s.machine)},
                  {QStringLiteral("complete"), d.complete},             {QStringLiteral("modules"), modules},
                  {QStringLiteral("hidden"), lasting(d.hidden)},        {QStringLiteral("internal"), lasting(d.internal)},
                  {QStringLiteral("onBoard"), QJsonArray::fromStringList(d.onBoard)}, {QStringLiteral("onCard"), QJsonArray::fromStringList(d.onCard)}};
    if (!d.view.isEmpty())
        o.insert(QStringLiteral("view"), d.view);
    if (!d.step.isEmpty())
        o.insert(QStringLiteral("step"), d.step);
    return QJsonDocument(o).toJson();
}

QString saveDesk(const QString &dir, const Desk &d, const Scan &s)
{
    if (!QDir().mkpath(dir))
        return QStringLiteral("can't make %1").arg(dir);
    const QString path = dir + QLatin1Char('/') + deskName(s.machine);
    // one that could not be read is put aside, as a laptop's is
    if (QFileInfo::exists(path) && !loadDesk(dir, s.machine).found) {
        const QString aside = path + QStringLiteral(".unreadable");
        QFile::remove(aside);
        if (!QFile::rename(path, aside))
            return QStringLiteral("can't move the unreadable %1 aside").arg(path);
    }
    return writeWhole(path, deskJson(d, s));
}

QString moduleFile(const Module &m)
{
    const QString s = fileWord(m.kind == QLatin1String("panel") ? m.name : m.is.join(QLatin1Char(' ')) + (m.kind == QLatin1String("chassis") ? QLatin1Char(' ') + m.face : QString()));
    return m.kind + QLatin1Char('-') + (s.isEmpty() ? QStringLiteral("unknown") : s) + QStringLiteral(".json");
}

QByteArray moduleJson(const Module &m, const Scan &s, const QString &view)
{
    QJsonObject o = writeModule(m, s, true);
    // its size, from which another case has its rectangle
    const QSizeF face = faceSize(view, m.face);
    const QSizeF lies(m.at.width() * face.width(), m.at.height() * face.height());
    const QSizeF size = m.turn % 180 == 0 ? lies : lies.transposed();
    o.insert(QStringLiteral("size"), QJsonArray{std::round(size.width() * 10) / 10, std::round(size.height() * 10) / 10});
    if (m.kind == QLatin1String("chassis"))
        o.insert(QStringLiteral("face"), m.face);
    if (m.kind == QLatin1String("panel"))
        o.insert(QStringLiteral("name"), m.name);
    return QJsonDocument(QJsonObject{{QStringLiteral("schemaVersion"), DeskSchemaVersion}, {QStringLiteral("module"), o}}).toJson();
}

QList<Module> loadModules(const QString &dir)
{
    QList<Module> out;
    if (dir.isEmpty())
        return out;
    for (const QString &name : QDir(dir).entryList({QStringLiteral("*.json")}, QDir::Files, QDir::Name)) {
        QByteArray bytes;
        if (out.size() >= 512 || criticality::readPlainFile(dir + QLatin1Char('/') + name, DeskMostBytes, &bytes) != criticality::PlainRead::Ok)
            continue;
        const QJsonObject o = QJsonDocument::fromJson(bytes).object();
        Module m;
        // (one that can't be read is one the shell doesn't know, no more)
        if (o.value(QLatin1String("schemaVersion")).toInt(-1) != DeskSchemaVersion || !readModule(o.value(QLatin1String("module")).toObject(), m) || m.is.isEmpty())
            continue;
        const QJsonArray size = o.value(QLatin1String("module")).toObject().value(QLatin1String("size")).toArray();
        // (millimetres, in `at` until it is given a face)
        m.at = size.size() == 2 ? QRectF(0, 0, std::clamp(number(size.at(0), 0), 0.0, 450.0), std::clamp(number(size.at(1), 0), 0.0, 450.0)) : QRectF();
        out << m;
    }
    return out;
}

Desk fromLaptop(const Layout &old, const QString &view)
{
    Desk d;
    if (!old.found)
        return d;
    d.found = true;
    d.hidden = old.hidden;
    d.internal = old.internal;
    for (const QString &side : portSides()) {
        Module m;
        m.kind = QStringLiteral("panel");
        m.face = side;
        const QSizeF face = faceSize(view, side);
        m.at = QRectF(0.05, 0.45, 0.9, std::min(0.5, 24 / face.height()));
        for (SavedPort p : old.ports) {
            if (p.side != side)
                continue;
            // The place along a laptop's edge is told from the hinge, or
            // from the left of one who sits at it, who sees the back's left
            // at the right.
            p.x = side == QLatin1String("back") || side == QLatin1String("right") ? 1 - p.position : p.position;
            p.y = 0.5;
            m.ports << p;
        }
        if (m.ports.isEmpty())
            continue;
        m.id = QStringLiteral("before-") + side;
        m.name = side.left(1).toUpper() + side.mid(1) + QStringLiteral(" ports");
        d.modules << m;
    }
    return d;
}

// ---- as it is now ----------------------------------------------------------

QList<Module> usualModules(const Scan &s, const QString &view, const Desk &d)
{
    QList<Module> out;
    const Machine &machine = s.machine;
    if (view == QLatin1String("compact")) {
        for (const QString &face : {QStringLiteral("back"), QStringLiteral("front")}) {
            Module m;
            m.kind = QStringLiteral("chassis");
            m.id = QStringLiteral("chassis-") + face;
            m.name = face == QLatin1String("back") ? QStringLiteral("Back") : QStringLiteral("Front");
            m.face = face;
            m.at = QRectF(0, 0, 1, 1);
            if (!realWords(machine.product).isEmpty())
                m.is = {realWords(machine.vendor), realWords(machine.product), realWords(machine.version)};
            out << m;
        }
        return out;
    }
    Module board;
    board.kind = board.id = QStringLiteral("board");
    board.name = QStringLiteral("Motherboard");
    board.what = realWords(machine.boardName);
    if (!board.what.isEmpty())
        board.is = {realWords(machine.boardVendor), board.what};
    board.turn = 90;
    board.at = onTower(PartsLeft, BoardTop, 44, 159);
    out << board;
    Module supply;
    supply.kind = supply.id = QStringLiteral("supply");
    supply.name = QStringLiteral("Power supply");
    supply.at = onTower(30, SupplyTop, 150, SupplyTall);
    out << supply;
    for (const Pci *p : cards(s, d))
        out << cardModule(*p, out);
    return out;
}

Desk fit(const Desk &saved, const Scan &s, const QString &view, const QList<Module> &known)
{
    Desk d = saved;
    const auto today = [&](QStringList &ids) {
        for (QString &id : ids)
            id = fromFile(id, s);
    };
    today(d.hidden);
    today(d.internal);

    // ---- which card is which ----
    const QList<const Pci *> there = cards(s, d);
    QStringList claimed;
    const auto claim = [&](Module &m, const Pci &p) {
        m.address = p.slot();
        m.slot = p.slotPath();
        m.what = p.name;
        claimed << p.slot();
    };
    for (Module &m : d.modules) {
        for (const Pci *p : there) {
            if (m.kind == QLatin1String("card") && m.address.isEmpty() && !claimed.contains(p->slot()) && p->slotPath() == m.slot && m.is.contains(cardIs(*p)))
                claim(m, *p);
        }
    }
    for (Module &m : d.modules) {
        if (m.kind != QLatin1String("card") || !m.address.isEmpty())
            continue;
        // the same card in another slot
        for (const Pci *p : there) {
            if (m.address.isEmpty() && !claimed.contains(p->slot()) && m.is.contains(cardIs(*p)))
                claim(m, *p);
        }
        if (!m.address.isEmpty())
            continue;
        m.state = QStringLiteral("gone");
        for (const Pci *p : there) {
            if (p->slotPath() == m.slot) {
                m.state = QStringLiteral("swapped");
                m.there = p->name.isEmpty() ? cardName(*p) : p->name;
            }
        }
    }

    // ---- what the layout lacks ----
    const bool any = std::any_of(d.modules.begin(), d.modules.end(), [&](const Module &m) { return m.in(view) && m.kind != QLatin1String("panel"); });
    for (const Module &m : usualModules(s, view, d)) {
        const bool card = m.kind == QLatin1String("card");
        if (card ? claimed.contains(m.address) : any) {
            for (Module &have : d.modules) {
                if (!card && have.id == m.id && have.what.isEmpty())
                    have.what = m.what;
            }
            continue;
        }
        Module add = m;
        if (card && any) {
            // (a slot that is free in the user's own case)
            for (const Pci *p : there) {
                if (p->slot() == m.address)
                    add = cardModule(*p, d.modules);
            }
            add.state = QStringLiteral("new");
            // (in the place of one that was taken out, where there was one)
            for (Module &old : d.modules) {
                if (old.state == QLatin1String("swapped") && old.slot == add.slot) {
                    add.at = old.at;
                    add.face = old.face;
                    add.turn = old.turn;
                    add.there = old.name;
                }
            }
        }
        if (d.module(add.id))
            add.id = freshId(add.kind, d.modules);
        d.modules << add;
    }

    for (Module &m : d.modules) {
        // a board or a box that isn't the one the layout was made on
        if (m.kind == QLatin1String("board") && !m.is.isEmpty() && !realWords(s.machine.boardName).isEmpty() && m.is.value(1) != realWords(s.machine.boardName)) {
            m.state = QStringLiteral("swapped");
            m.there = realWords(s.machine.boardName);
        }
        m.source = m.ports.isEmpty() ? QString() : QStringLiteral("user");
        if (m.ports.isEmpty() && !m.is.isEmpty() && m.state != QLatin1String("gone") && m.state != QLatin1String("swapped")) {
            for (const Module &k : known) {
                if (k.kind != m.kind || k.is != m.is || (k.kind == QLatin1String("chassis") && k.face != m.face))
                    continue;
                m.ports = k.ports;
                m.source = QStringLiteral("shipped");
                // (its own size, on a module nobody has set up yet)
                if (!k.at.isEmpty() && m.kind != QLatin1String("chassis") && !saved.module(m.id)) {
                    const QSizeF face = faceSize(view, m.face);
                    const QSizeF size = m.turn % 180 == 0 ? k.at.size() : k.at.size().transposed();
                    m.at.setSize({std::min(size.width() / face.width(), 1 - m.at.x()), std::min(size.height() / face.height(), 1 - m.at.y())});
                }
                break;
            }
        }
        const bool absent = m.state == QLatin1String("gone") || m.state == QLatin1String("swapped");
        for (SavedPort &p : m.ports) {
            p.module = m.id;
            p.side = m.face;
            for (const auto &[_, field] : idFields()) {
                QString &id = p.*field;
                if (id.isEmpty())
                    continue;
                if (!absent)
                    id = fromFile(id, s, m.address);
                // (still in the file's words: there is nothing like it here now)
                if (absent || id.contains(QLatin1String("card.")))
                    id = m.id + Absent + id;
            }
        }
    }
    return d;
}

QString moduleOf(const SavedPort &p, const Scan &s, const Desk &d, const QString &view)
{
    QString address;
    for (const QString &id : p.ids()) {
        auto all = pciAddress().globalMatch(id);
        while (all.hasNext())
            address = all.next().captured(0);
        for (const Jack &j : s.jacks) {
            if (j.id == id)
                address = j.pci;
        }
        if (!address.isEmpty())
            break;
    }
    const QString slot = address.section(QLatin1Char('.'), 0, 0);
    QString rest;
    for (const Module &m : d.modules) {
        if (!m.in(view))
            continue;
        if (!slot.isEmpty() && m.address == slot)
            return m.id;
        if (rest.isEmpty() && (m.kind == QLatin1String("board") || m.kind == QLatin1String("chassis")))
            rest = m.id;
    }
    return rest;
}

Resolved resolveDesk(const Scan &s, const Desk &now, const QString &view)
{
    Layout user, shipped;
    user.found = now.found;
    user.complete = now.complete;
    user.hidden = now.hidden;
    user.internal = now.internal;
    for (const Module &m : now.modules) {
        // (a card that isn't there has no ports)
        if (m.in(view) && !m.absent())
            (m.source == QLatin1String("shipped") ? shipped : user).ports << m.ports;
    }
    Resolved out = resolve(s, user, shipped, true);
    for (Row &r : out.rows) {
        r.owner = r.port.module.isEmpty() ? moduleOf(r.port, s, now, view) : r.port.module;
        r.fx = r.port.x;
        r.fy = r.port.y;
        r.turn = r.port.turn;
        for (const Module &m : now.modules) {
            if (m.id != r.port.module)
                continue;
            const QPointF at = m.onFace(r.port.x, r.port.y);
            r.fx = at.x();
            r.fy = at.y();
            r.turn = quarter(m.turn + r.port.turn);
        }
    }
    const auto rank = [](const Row &r) { return r.port.side.isEmpty() ? deskFaces().size() : deskFaces().indexOf(r.port.side); };
    std::stable_sort(out.rows.begin(), out.rows.end(), [&](const Row &a, const Row &b) {
        const auto ra = rank(a), rb = rank(b);
        // (a hair of difference is one row of sockets)
        const int ya = int(std::lround(a.fy * 200)), yb = int(std::lround(b.fy * 200));
        return ra != rb ? ra < rb : ra == deskFaces().size() ? false : ya != yb ? ya < yb : a.fx < b.fx;
    });
    return out;
}

} // namespace portmap
