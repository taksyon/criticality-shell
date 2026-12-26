// plugin/src/filechooserportal.cpp
// SPDX-License-Identifier: GPL-3.0-only
#include "filechooserportal.h"

#include <QDBusArgument>
#include <QDBusConnection>
#include <QDBusConnectionInterface>
#include <QDBusMetaType>
#include <QDBusServiceWatcher>
#include <QDBusVirtualObject>
#include <QFile>
#include <QFileInfo>
#include <QLoggingCategory>
#include <QUrl>

#include <utility>

Q_LOGGING_CATEGORY(lcPortal, "criticality.portal", QtInfoMsg)

static const QString kPrefix = QStringLiteral("org.freedesktop.impl.portal.desktop.");
static const QString kPath = QStringLiteral("/org/freedesktop/portal/desktop");
static const QString kChooser = QStringLiteral("org.freedesktop.impl.portal.FileChooser");
static const QString kRequest = QStringLiteral("org.freedesktop.impl.portal.Request");

// what a call is answered with
enum Response : uint { Picked = 0, Cancelled = 1, Failed = 2 };

// The portal's own types: a filter is (sa(us)), a name and its rules (0 a
// pattern, 1 a MIME type); a choice (ssa(ss)s), an id, a label, its options
// and the one set; a choice answered (ss)
struct PortalRule {
    uint kind = 0;
    QString text;
};
struct PortalFilter {
    QString name;
    QList<PortalRule> rules;
};
struct PortalPair {
    QString id;
    QString text;
};
struct PortalChoice {
    QString id;
    QString label;
    QList<PortalPair> options;
    QString value;
};
Q_DECLARE_METATYPE(PortalRule)
Q_DECLARE_METATYPE(PortalFilter)
Q_DECLARE_METATYPE(PortalPair)
Q_DECLARE_METATYPE(PortalChoice)

QDBusArgument &operator<<(QDBusArgument &a, const PortalRule &r)
{
    a.beginStructure();
    a << r.kind << r.text;
    a.endStructure();
    return a;
}
const QDBusArgument &operator>>(const QDBusArgument &a, PortalRule &r)
{
    a.beginStructure();
    a >> r.kind >> r.text;
    a.endStructure();
    return a;
}
QDBusArgument &operator<<(QDBusArgument &a, const PortalFilter &f)
{
    a.beginStructure();
    a << f.name << f.rules;
    a.endStructure();
    return a;
}
const QDBusArgument &operator>>(const QDBusArgument &a, PortalFilter &f)
{
    a.beginStructure();
    a >> f.name >> f.rules;
    a.endStructure();
    return a;
}
QDBusArgument &operator<<(QDBusArgument &a, const PortalPair &p)
{
    a.beginStructure();
    a << p.id << p.text;
    a.endStructure();
    return a;
}
const QDBusArgument &operator>>(const QDBusArgument &a, PortalPair &p)
{
    a.beginStructure();
    a >> p.id >> p.text;
    a.endStructure();
    return a;
}
QDBusArgument &operator<<(QDBusArgument &a, const PortalChoice &c)
{
    a.beginStructure();
    a << c.id << c.label << c.options << c.value;
    a.endStructure();
    return a;
}
const QDBusArgument &operator>>(const QDBusArgument &a, PortalChoice &c)
{
    a.beginStructure();
    a >> c.id >> c.label >> c.options >> c.value;
    a.endStructure();
    return a;
}

// An option of a type of the portal's own: the default if it isn't there or
// is of another type (any program on the bus may call)
template<typename T>
static T option(const QVariantMap &options, const char *key, const char *signature)
{
    const QVariant v = options.value(QLatin1String(key));
    if (v.userType() != qMetaTypeId<QDBusArgument>())
        return {};
    const auto a = v.value<QDBusArgument>();
    if (a.currentSignature() != QLatin1String(signature))
        return {};
    return qdbus_cast<T>(a);
}

static QString text(const QVariantMap &options, const char *key)
{
    const QVariant v = options.value(QLatin1String(key));
    // (shown in a window: no application needs more)
    return v.userType() == QMetaType::QString ? v.toString().left(4096) : QString();
}

static bool flag(const QVariantMap &options, const char *key)
{
    const QVariant v = options.value(QLatin1String(key));
    return v.userType() == QMetaType::Bool && v.toBool();
}

// a path comes as bytes with a NUL at the end
static QString pathOf(QByteArray bytes)
{
    if (const auto end = bytes.indexOf('\0'); end >= 0)
        bytes.truncate(end);
    return QFile::decodeName(bytes);
}

static QString path(const QVariantMap &options, const char *key)
{
    const QVariant v = options.value(QLatin1String(key));
    const QString p = v.userType() == QMetaType::QByteArray ? pathOf(v.toByteArray()) : QString();
    return p.startsWith(QLatin1Char('/')) ? p : QString();
}

// an underscore marks a label's key ("_Open"), two of them are one
static QString label(QString s)
{
    s.replace(QLatin1String("__"), QString(QChar(1)));
    s.remove(QLatin1Char('_'));
    return s.replace(QChar(1), QLatin1Char('_'));
}

static QVariantMap filterMap(const PortalFilter &f, int tag)
{
    QStringList kinds;
    for (const PortalRule &r : f.rules)
        if (!r.text.isEmpty())
            kinds << r.text;
    return {{QStringLiteral("name"), f.name}, {QStringLiteral("kinds"), kinds}, {QStringLiteral("tag"), tag}};
}

// The object on the bus, for the portal's own path and the requests' under it.
// Apart from the QML type: QML knows nothing of QDBusVirtualObject.
class PortalObject : public QDBusVirtualObject
{
public:
    explicit PortalObject(FileChooserPortal *portal)
        : QDBusVirtualObject(portal)
        , m_portal(portal)
    {
    }
    bool handleMessage(const QDBusMessage &message, const QDBusConnection &connection) override { return m_portal->handleMessage(message, connection); }
    QString introspect(const QString &path) const override;

private:
    FileChooserPortal *m_portal;
};

QString PortalObject::introspect(const QString &path) const
{
    if (path != kPath)
        return {};
    QString xml = QStringLiteral("<interface name=\"%1\">").arg(kChooser);
    for (const char *call : {"OpenFile", "SaveFile", "SaveFiles"})
        xml += QStringLiteral("<method name=\"%1\">"
                              "<arg type=\"o\" name=\"handle\" direction=\"in\"/><arg type=\"s\" name=\"app_id\" direction=\"in\"/>"
                              "<arg type=\"s\" name=\"parent_window\" direction=\"in\"/><arg type=\"s\" name=\"title\" direction=\"in\"/>"
                              "<arg type=\"a{sv}\" name=\"options\" direction=\"in\"/>"
                              "<arg type=\"u\" name=\"response\" direction=\"out\"/><arg type=\"a{sv}\" name=\"results\" direction=\"out\"/>"
                              "</method>")
                   .arg(QLatin1String(call));
    return xml + QStringLiteral("</interface>");
}

FileChooserPortal::FileChooserPortal(QObject *parent)
    : QObject(parent)
    , m_object(new PortalObject(this))
{
    qDBusRegisterMetaType<PortalRule>();
    qDBusRegisterMetaType<QList<PortalRule>>();
    qDBusRegisterMetaType<PortalFilter>();
    qDBusRegisterMetaType<QList<PortalFilter>>();
    qDBusRegisterMetaType<PortalPair>();
    qDBusRegisterMetaType<QList<PortalPair>>();
    qDBusRegisterMetaType<PortalChoice>();
    qDBusRegisterMetaType<QList<PortalChoice>>();
}

FileChooserPortal::~FileChooserPortal()
{
    // (nothing is told of it: QML is going too)
    blockSignals(true);
    stop();
}

void FileChooserPortal::setEnabled(bool enabled)
{
    if (enabled == m_enabled)
        return;
    m_enabled = enabled;
    if (!enabled)
        stop();
    else if (m_ready)
        start();
    Q_EMIT enabledChanged();
}

void FileChooserPortal::componentComplete()
{
    m_ready = true;
    if (m_enabled)
        start();
}

void FileChooserPortal::setServing(bool serving)
{
    if (serving == m_serving)
        return;
    m_serving = serving;
    Q_EMIT servingChanged();
}

void FileChooserPortal::start()
{
    // a connection of its own: the shared one is Quickshell's, and leaving
    // it takes the name and the object off the bus at once
    static int made = 0;
    m_name = kPrefix + m_desktop;
    m_connectionName = QStringLiteral("criticality-portal-%1").arg(++made);
    QDBusConnection bus = QDBusConnection::connectToBus(QDBusConnection::SessionBus, m_connectionName);
    if (!bus.isConnected()) {
        qCWarning(lcPortal) << "no session bus for the file chooser portal:" << bus.lastError().message();
        return;
    }
    m_callers = new QDBusServiceWatcher(this);
    m_callers->setConnection(bus);
    m_callers->setWatchMode(QDBusServiceWatcher::WatchForUnregistration);
    connect(m_callers, &QDBusServiceWatcher::serviceUnregistered, this, &FileChooserPortal::callerGone);
    connect(bus.interface(), &QDBusConnectionInterface::serviceUnregistered, this, [this](const QString &name) {
        if (name == m_name)
            setServing(false);
    });
    // the object first: a call that waited for the name finds it there
    if (!bus.registerVirtualObject(kPath, m_object, QDBusConnection::SubPath)) {
        qCWarning(lcPortal) << "the file chooser portal could not be put on the bus";
        return;
    }
    const auto reply = bus.interface()->registerService(m_name, QDBusConnectionInterface::ReplaceExistingService, QDBusConnectionInterface::AllowReplacement);
    setServing(reply.isValid() && reply.value() == QDBusConnectionInterface::ServiceRegistered);
    if (!m_serving)
        qCWarning(lcPortal) << m_name << "belongs to another program: the file chooser portal is not the shell's";
}

void FileChooserPortal::stop()
{
    const auto handles = m_pending.keys();
    for (const QString &handle : handles) {
        refuse(handle, Failed);
        Q_EMIT closed(handle);
    }
    if (!m_connectionName.isEmpty()) {
        QDBusConnection bus(m_connectionName);
        if (bus.isConnected()) {
            bus.interface()->unregisterService(m_name);
            bus.unregisterObject(kPath, QDBusConnection::UnregisterTree);
        }
        delete std::exchange(m_callers, nullptr);
        QDBusConnection::disconnectFromBus(m_connectionName);
        m_connectionName.clear();
    }
    setServing(false);
}

void FileChooserPortal::refuse(const QString &handle, uint response)
{
    if (!m_pending.contains(handle))
        return;
    const Pending p = m_pending.take(handle);
    QDBusConnection(m_connectionName).send(p.message.createReply({response, QVariantMap()}));
}

void FileChooserPortal::callerGone(const QString &service)
{
    m_callers->removeWatchedService(service);
    const auto handles = m_pending.keys();
    for (const QString &handle : handles) {
        if (m_pending.value(handle).message.service() != service)
            continue;
        m_pending.remove(handle);
        Q_EMIT closed(handle);
    }
}

bool FileChooserPortal::handleMessage(const QDBusMessage &message, const QDBusConnection &connection)
{
    const QString call = message.member();
    if (message.interface() == kRequest && call == QLatin1String("Close")) {
        const QString handle = message.path();
        const bool known = m_pending.contains(handle);
        connection.send(message.createReply());
        if (known) {
            refuse(handle, Cancelled);
            Q_EMIT closed(handle);
        }
        return true;
    }
    if (message.interface() != kChooser || message.path() != kPath)
        return false;
    const bool several = call == QLatin1String("SaveFiles");
    const bool save = call == QLatin1String("SaveFile");
    if (!save && !several && call != QLatin1String("OpenFile"))
        return false;
    if (message.signature() != QLatin1String("osssa{sv}")) {
        connection.send(message.createErrorReply(QDBusError::InvalidArgs, call + QStringLiteral(" takes osssa{sv}")));
        return true;
    }

    const auto args = message.arguments();
    const QString handle = args.at(0).value<QDBusObjectPath>().path();
    if (m_pending.contains(handle)) {
        connection.send(message.createErrorReply(QDBusError::InvalidArgs, QStringLiteral("that request is out already")));
        return true;
    }
    const QVariantMap options = qdbus_cast<QVariantMap>(args.at(4));
    const bool folder = several || (!save && flag(options, "directory"));
    const bool many = !save && !several && flag(options, "multiple");

    Pending pending{message, {}, {}};
    QVariantMap what{
        {QStringLiteral("mode"), save ? QStringLiteral("save") : folder ? QStringLiteral("folder") : many ? QStringLiteral("many") : QStringLiteral("open")},
        {QStringLiteral("many"), many},
        {QStringLiteral("app"), args.at(1).toString().left(256)},
        {QStringLiteral("title"), args.at(3).toString().left(256)},
        {QStringLiteral("accept"), label(text(options, "accept_label")).left(64)},
    };
    if (const QString p = path(options, "current_folder"); !p.isEmpty())
        what.insert(QStringLiteral("folder"), p);
    if (save) {
        // the file saved before: its folder and name, unless given apart
        const QString file = path(options, "current_file");
        if (!file.isEmpty())
            what.insert(QStringLiteral("path"), file);
        // (a name alone: one with a folder in it would go elsewhere)
        const QString name = text(options, "current_name").section(QLatin1Char('/'), -1);
        if (!name.isEmpty())
            what.insert(QStringLiteral("name"), name);
    }

    if (!folder) {
        auto filters = option<QList<PortalFilter>>(options, "filters", "a(sa(us))");
        const auto current = option<PortalFilter>(options, "current_filter", "(sa(us))");
        // (with no list, the one in force stands by itself)
        if (filters.isEmpty() && !current.rules.isEmpty())
            filters << current;
        QVariantList list;
        int chosen = 0;
        for (const PortalFilter &f : std::as_const(filters)) {
            if (f.name == current.name && !current.rules.isEmpty())
                chosen = int(list.size());
            list << filterMap(f, int(list.size()));
            pending.filters << QVariant::fromValue(f);
        }
        what.insert(QStringLiteral("filters"), list);
        what.insert(QStringLiteral("filter"), chosen);
    }

    QVariantList choices;
    const auto wanted = option<QList<PortalChoice>>(options, "choices", "a(ssa(ss)s)");
    for (const PortalChoice &c : wanted) {
        QVariantList list;
        for (const PortalPair &o : c.options)
            list << QVariant(QVariantList{o.id, o.text});
        QString value = c.value;
        if (value.isEmpty())
            value = c.options.isEmpty() ? QStringLiteral("false") : c.options.first().id;
        choices << QVariantMap{{QStringLiteral("id"), c.id}, {QStringLiteral("label"), c.label}, {QStringLiteral("options"), list}, {QStringLiteral("value"), value}};
    }
    what.insert(QStringLiteral("choices"), choices);

    if (several) {
        const auto names = option<QList<QByteArray>>(options, "files", "aay");
        for (const QByteArray &n : names)
            if (const QString name = pathOf(n).section(QLatin1Char('/'), -1); !name.isEmpty())
                pending.names << name;
        what.insert(QStringLiteral("files"), pending.names);
    }

    message.setDelayedReply(true);
    m_callers->addWatchedService(message.service());
    m_pending.insert(handle, pending);
    Q_EMIT asked(handle, call, what);
    return true;
}

void FileChooserPortal::answer(const QString &handle, const QVariantMap &answer)
{
    if (!m_pending.contains(handle))
        return;
    QStringList paths = answer.value(QStringLiteral("paths")).toStringList();
    if (!answer.value(QStringLiteral("ok")).toBool() || paths.isEmpty()) {
        refuse(handle, Cancelled);
        return;
    }
    const Pending p = m_pending.take(handle);
    if (p.message.member() == QLatin1String("SaveFiles")) {
        // the names in the folder picked, one that is there already with a
        // number: nobody was asked whether it may go
        const QString folder = paths.first() == QLatin1String("/") ? QString() : paths.first();
        paths.clear();
        for (const QString &name : p.names) {
            // (one starting with a dot is all name)
            const auto dot = name.lastIndexOf(QLatin1Char('.'));
            const QString stem = dot > 0 ? name.left(dot) : name;
            const QString end = dot > 0 ? name.mid(dot) : QString();
            QString to = folder + QLatin1Char('/') + name;
            for (int i = 1; paths.contains(to) || QFileInfo(to).isSymLink() || QFileInfo::exists(to); ++i)
                to = QStringLiteral("%1/%2 (%3)%4").arg(folder, stem, QString::number(i), end);
            paths << to;
        }
    }

    QStringList uris;
    for (const QString &path : std::as_const(paths))
        uris << QString::fromLatin1(QUrl::fromLocalFile(path).toEncoded());
    QList<PortalPair> choices;
    const auto chosen = answer.value(QStringLiteral("choices")).toList();
    for (const QVariant &c : chosen)
        if (const auto pair = c.toList(); pair.size() == 2)
            choices << PortalPair{pair.at(0).toString(), pair.at(1).toString()};
    QVariantMap results{
        {QStringLiteral("uris"), uris},
        {QStringLiteral("choices"), QVariant::fromValue(choices)},
    };
    const QVariant tag = answer.value(QStringLiteral("filter")).toMap().value(QStringLiteral("tag"));
    bool number = false;
    if (const int i = tag.toInt(&number); number && i >= 0 && i < p.filters.size())
        results.insert(QStringLiteral("current_filter"), p.filters.at(i));
    if (p.message.member() == QLatin1String("OpenFile"))
        results.insert(QStringLiteral("writable"), true);
    QDBusConnection(m_connectionName).send(p.message.createReply({uint(Picked), results}));
}
