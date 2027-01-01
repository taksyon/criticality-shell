// plugin/src/itemnamer.cpp
// SPDX-License-Identifier: GPL-3.0-only
#include "itemnamer.h"

#include <QColor>
#include <QCursor>
#include <QDirIterator>
#include <QFile>
#include <QFileInfo>
#include <QGuiApplication>
#include <QJSValue>
#include <QKeyEvent>
#include <QMetaProperty>
#include <QMouseEvent>
#include <QQmlContext>
#include <QQmlEngine>
#include <QRegularExpression>
#include <QScreen>
#include <QTouchEvent>
#include <QUrl>

#include <algorithm>

#ifdef CRITICALITY_QML_PRIVATE
#include <QtQml/private/qqmldata_p.h>
#endif
#ifdef CRITICALITY_QUICK_PRIVATE
#include <QPainterPath>
#include <QPainterPathStroker>
#include <QtQuick/private/qquickpath_p.h>
#endif

namespace {

// (the picker's own marks, drawn inside a window it looks into, carry
// this objectName: they are never what the pointer is on)
const QLatin1String kOwnMark("pickMark");

// Qt's class name for a QML type, made the name it is written by. A type
// from a file is "Name_QMLTYPE_7"; an object given properties or handlers
// where it is written is a class of its own over that, "..._QML_31".
struct NamedType {
    QString name;
    // from a .qml file, not from C++
    bool composite = false;
};

NamedType typeOf(const QObject *object)
{
    static const QRegularExpression inPlace(QStringLiteral("^(.*)_QML_\\d+$"));
    static const QRegularExpression fromFile(QStringLiteral("^(.*)_QMLTYPE_\\d+$"));
    for (const QMetaObject *mo = object->metaObject(); mo; mo = mo->superClass()) {
        const QString name = QString::fromLatin1(mo->className());
        if (inPlace.match(name).hasMatch())
            continue;
        const auto file = fromFile.match(name);
        if (file.hasMatch())
            return {file.captured(1), true};
        QString plain = name.mid(name.lastIndexOf(QLatin1String("::")) + 1);
        if (plain.startsWith(QLatin1Char(':')))
            plain.remove(0, 1);
        if (plain.startsWith(QLatin1String("QQuick")))
            plain.remove(0, 6);
        if (plain == QLatin1String("CanvasItem"))
            plain = QStringLiteral("Canvas");
        return {plain, false};
    }
    return {};
}

int lineOf(const QObject *object)
{
#ifdef CRITICALITY_QML_PRIVATE
    // (the layout of this part is one version of Qt's: on any other than
    // the one built for, nothing is read)
    if (qstrcmp(qVersion(), QT_VERSION_STR) != 0)
        return 0;
    const QQmlData *data = QQmlData::get(object);
    return data ? data->lineNumber : 0;
#else
    Q_UNUSED(object);
    return 0;
#endif
}

QString idOf(QObject *object)
{
    QQmlContext *context = QQmlEngine::contextForObject(object);
    if (!context)
        return {};
    const QUrl file = context->baseUrl();
    // (what a delegate or a Component holds is made in a context of its
    // own under the file's: the name can be in either)
    for (QQmlContext *c = context; c && c->baseUrl() == file; c = c->parentContext()) {
        const QString name = c->nameForObject(object);
        if (!name.isEmpty())
            return name;
    }
    return {};
}

// An object handed to QML as a function's answer. QML takes one with no
// parent for its own, and deletes it once its script has let go of it: a
// window of the shell's, or a row of a list, would go with the card that
// named it. So one that is not QML's to delete is said not to be, in so
// many words, before it is handed over.
template <typename T>
T *lent(T *object)
{
    if (object && QQmlEngine::objectOwnership(object) == QQmlEngine::CppOwnership)
        QQmlEngine::setObjectOwnership(object, QQmlEngine::CppOwnership);
    return object;
}

bool seeThrough(const QColor &colour)
{
    return !colour.isValid() || colour.alpha() == 0;
}

// Does the item put anything on the screen itself? Qt marks the ones that
// can; of those a rectangle with no colour, rim or gradient and words that
// say nothing are left out.
bool draws(const QQuickItem *item)
{
    if (!(item->flags() & QQuickItem::ItemHasContents))
        return false;
    if (item->objectName() == kOwnMark)
        return false;
    if (item->inherits("QQuickRectangle")) {
        const QJSValue gradient = item->property("gradient").value<QJSValue>();
        const bool shaded = !gradient.isUndefined() && !gradient.isNull();
        if (shaded || !seeThrough(item->property("color").value<QColor>()))
            return true;
        const QObject *rim = item->property("border").value<QObject *>();
        return rim && rim->property("width").toReal() > 0 && !seeThrough(rim->property("color").value<QColor>());
    }
    if (item->inherits("QQuickText"))
        return !item->property("text").toString().isEmpty();
    return true;
}

// Is the point on what a Shape draws? Each of its paths is asked: one with
// a fill for what it encloses, one that is only a line for the line (and a
// little beside it). The frame is such a shape, as big as the screen, with
// the desktop in its hollow. The paths' outlines are in a private part of
// Qt: without it (see lineOf) the shape answers for its whole box.
bool inShape(QQuickItem *item, const QPointF &point)
{
#ifdef CRITICALITY_QUICK_PRIVATE
    if (qstrcmp(qVersion(), QT_VERSION_STR) == 0) {
        bool any = false;
        const auto parts = item->children();
        for (QObject *part : parts) {
            auto *path = qobject_cast<QQuickPath *>(part);
            if (!path)
                continue;
            any = true;
            QPainterPath outline = path->path();
            outline.setFillRule(part->property("fillRule").toInt() == int(Qt::WindingFill) ? Qt::WindingFill : Qt::OddEvenFill);
            const bool filled = !seeThrough(part->property("fillColor").value<QColor>()) || part->property("fillGradient").value<QObject *>();
            if (filled) {
                if (outline.contains(point))
                    return true;
                continue;
            }
            const qreal weight = part->property("strokeWidth").toReal();
            if (weight <= 0 || seeThrough(part->property("strokeColor").value<QColor>()))
                continue;
            QPainterPathStroker pen;
            pen.setWidth(weight + 6);
            if (pen.createStroke(outline).contains(point))
                return true;
        }
        if (any)
            return false;
    }
#endif
    Q_UNUSED(point);
    return true;
}

// Is the point on what the item draws, and not only in its box? A
// rectangle that is all rim (a focus edge laid over a whole pane) is its
// rim; a shape is asked whether one of its paths holds the point.
bool onInk(QQuickItem *item, const QPointF &point)
{
    if (item->inherits("QQuickRectangle")) {
        const QJSValue gradient = item->property("gradient").value<QJSValue>();
        if ((!gradient.isUndefined() && !gradient.isNull()) || !seeThrough(item->property("color").value<QColor>()))
            return true;
        const QObject *rim = item->property("border").value<QObject *>();
        // (and a little more: a hairline is hard to point at)
        const qreal reach = (rim ? rim->property("width").toReal() : 0) + 3;
        return point.x() < reach || point.y() < reach || point.x() >= item->width() - reach || point.y() >= item->height() - reach;
    }
    if (item->inherits("QQuickShape"))
        return inShape(item, point);
    return true;
}

bool named(QQuickItem *item)
{
    return typeOf(item).composite || !item->objectName().isEmpty() || !idOf(item).isEmpty();
}

// What is looked for at a point: the topmost item that draws there, or
// (where nothing draws: the bare ground of a window) the topmost that has
// a name and holds other things.
enum class Want { Drawn, Named };

bool wanted(QQuickItem *item, const QPointF &point, Want want)
{
    if (want == Want::Drawn)
        return draws(item) && onInk(item, point);
    return !item->childItems().isEmpty() && named(item);
}

// the topmost such item at `point` (in `item`'s own coordinates), in
// `item` or under it
QQuickItem *deepest(QQuickItem *item, const QPointF &point, Want want)
{
    if (!item->isVisible() || item->opacity() <= 0 || item->objectName() == kOwnMark)
        return nullptr;
    const bool inside = point.x() >= 0 && point.y() >= 0 && point.x() < item->width() && point.y() < item->height();
    if (item->clip() && !inside)
        return nullptr;
    QList<QQuickItem *> kids = item->childItems();
    std::stable_sort(kids.begin(), kids.end(), [](const QQuickItem *a, const QQuickItem *b) { return a->z() < b->z(); });
    // (those under the item, z below 0, are looked at after the item)
    for (auto it = kids.crbegin(); it != kids.crend(); ++it) {
        if ((*it)->z() < 0)
            break;
        if (QQuickItem *hit = deepest(*it, (*it)->mapFromItem(item, point), want))
            return hit;
    }
    if (inside && wanted(item, point, want))
        return item;
    for (auto it = kids.crbegin(); it != kids.crend(); ++it) {
        if ((*it)->z() >= 0)
            continue;
        if (QQuickItem *hit = deepest(*it, (*it)->mapFromItem(item, point), want))
            return hit;
    }
    return nullptr;
}

// The file the first thing in a window is written in: the window's own,
// for a window that is the root of a file. (Quickshell puts an item of its
// own between the window and what the file holds: looked through, and no
// further than that.)
QString rootFile(const QQuickWindow *window)
{
    QList<QQuickItem *> row = window->contentItem()->childItems();
    for (int depth = 0; depth < 3 && !row.isEmpty(); ++depth) {
        QList<QQuickItem *> next;
        for (QQuickItem *item : std::as_const(row)) {
            if (item->objectName() == kOwnMark)
                continue;
            if (QQmlContext *context = QQmlEngine::contextForObject(item))
                return QFileInfo(context->baseUrl().path()).completeBaseName();
            next.append(item->childItems());
        }
        row = next;
    }
    return {};
}

} // namespace

ItemNamer::ItemNamer(QObject *parent) : QObject(parent)
{
    // a frame, more or less: the moves of a fast mouse come by the thousand
    m_soon.setSingleShot(true);
    m_soon.setInterval(16);
    connect(&m_soon, &QTimer::timeout, this, &ItemNamer::look);
}

ItemNamer::~ItemNamer()
{
    setWatching(false);
}

void ItemNamer::setTree(const QString &tree)
{
    QString clean = tree;
    while (clean.size() > 1 && clean.endsWith(QLatin1Char('/')))
        clean.chop(1);
    if (clean == m_root)
        return;
    m_root = clean;
    m_types.clear();
    m_typesRead = false;
    emit treeChanged();
}

void ItemNamer::setWatching(bool on)
{
    if (on == m_watching)
        return;
    m_watching = on;
    if (on) {
        qGuiApp->installEventFilter(this);
        QGuiApplication::setOverrideCursor(QCursor(Qt::CrossCursor));
    } else {
        qGuiApp->removeEventFilter(this);
        QGuiApplication::restoreOverrideCursor();
        m_soon.stop();
        // a window the pointer left meanwhile was never told: it would
        // keep what it had under the pointer lit until the pointer came back
        const auto left = m_left;
        m_left.clear();
        for (const auto &window : left) {
            if (!window)
                continue;
            QEvent leave(QEvent::Leave);
            QCoreApplication::sendEvent(window, &leave);
        }
        setUnder(nullptr, nullptr);
    }
    emit watchingChanged();
}

void ItemNamer::spare(QQuickItem *inIt)
{
    QQuickWindow *window = inIt ? inIt->window() : nullptr;
    if (!window || spared(window))
        return;
    m_spared.removeAll(QPointer<QQuickWindow>());
    m_spared.append(window);
}

bool ItemNamer::spared(const QQuickWindow *window) const
{
    for (const auto &w : m_spared)
        if (w == window)
            return true;
    return false;
}

QQuickItem *ItemNamer::at(QQuickWindow *window, qreal x, qreal y) const
{
    if (!window || !window->contentItem())
        return nullptr;
    if (QQuickItem *drawn = deepest(window->contentItem(), QPointF(x, y), Want::Drawn))
        return lent(drawn);
    // (not in a window laid over the whole screen, the frame's: what holds
    // other things there is as big as the screen, and says nothing of the
    // place)
    const QScreen *screen = window->screen();
    if (screen && window->size() == screen->size())
        return nullptr;
    return lent(deepest(window->contentItem(), QPointF(x, y), Want::Named));
}

QRectF ItemNamer::placeOf(QQuickItem *item) const
{
    if (!item)
        return {};
    return item->mapRectToScene(QRectF(0, 0, item->width(), item->height()));
}

QQuickWindow *ItemNamer::windowOf(QQuickItem *item) const
{
    return item ? lent(item->window()) : nullptr;
}

QQuickItem *ItemNamer::topOf(QQuickItem *item) const
{
    QQuickWindow *window = item ? item->window() : nullptr;
    return window ? lent(window->contentItem()) : nullptr;
}

QString ItemNamer::relative(const QUrl &url) const
{
    QString path = url.isLocalFile() ? url.toLocalFile() : url.path();
    if (path.isEmpty())
        return {};
    if (!m_root.isEmpty() && path.startsWith(m_root + QLatin1Char('/')))
        return path.mid(m_root.size() + 1);
    // Quickshell's own URLs (qs:) and a path through a link: the longest
    // end of it that is a file under the root
    const QStringList parts = path.split(QLatin1Char('/'), Qt::SkipEmptyParts);
    if (!m_root.isEmpty()) {
        for (int i = 0; i < parts.size(); ++i) {
            const QString rest = parts.mid(i).join(QLatin1Char('/'));
            if (QFileInfo::exists(m_root + QLatin1Char('/') + rest))
                return rest;
        }
    }
    return path;
}

QString ItemNamer::typeFile(const QString &type) const
{
    if (!m_typesRead) {
        m_typesRead = true;
        if (!m_root.isEmpty()) {
            QDirIterator files(m_root, {QStringLiteral("*.qml")}, QDir::Files, QDirIterator::Subdirectories);
            while (files.hasNext()) {
                const QString path = files.next();
                const QString rest = path.mid(m_root.size() + 1);
                // (a build's or a tool's copies are not the shell's files)
                if (rest.startsWith(QLatin1Char('.')) || rest.startsWith(QLatin1String("build/")) || rest.startsWith(QLatin1String("result")) || rest.startsWith(QLatin1String("tools/")))
                    continue;
                const QString name = QFileInfo(path).completeBaseName();
                if (!m_types.contains(name))
                    m_types.insert(name, rest);
            }
        }
    }
    return m_types.value(type);
}

namespace {

// The text of the object written at a line of a file: from that line to
// the brace that closes the first one opened there. Braces in strings and
// comments are not counted.
QString blockAt(const QString &text, int line)
{
    int at = 0;
    for (int n = 1; n < line; ++n) {
        at = text.indexOf(QLatin1Char('\n'), at);
        if (at < 0)
            return {};
        ++at;
    }
    int depth = 0;
    for (int i = at; i < text.size(); ++i) {
        const QChar c = text.at(i);
        const QChar next = i + 1 < text.size() ? text.at(i + 1) : QChar();
        if (c == QLatin1Char('/') && next == QLatin1Char('/')) {
            i = text.indexOf(QLatin1Char('\n'), i);
            if (i < 0)
                break;
        } else if (c == QLatin1Char('/') && next == QLatin1Char('*')) {
            i = text.indexOf(QLatin1String("*/"), i + 2);
            if (i < 0)
                break;
            ++i;
        } else if (c == QLatin1Char('"') || c == QLatin1Char('\'') || c == QLatin1Char('`')) {
            for (++i; i < text.size() && text.at(i) != c; ++i) {
                if (text.at(i) == QLatin1Char('\\'))
                    ++i;
            }
        } else if (c == QLatin1Char('{')) {
            ++depth;
        } else if (c == QLatin1Char('}')) {
            if (--depth <= 0)
                return text.mid(at, i + 1 - at);
        }
    }
    return depth > 0 ? text.mid(at) : QString();
}

// the sounds a stretch of QML names, in the order it names them
void soundsNamed(const QString &text, QStringList &out)
{
    static const QRegularExpression named(QStringLiteral(
        R"re((?:\bSounds\.(\w+)\(\s*"([\w-]+)"(?:\s*,\s*"([\w-]+)")?|\b(sound\w*)\s*:\s*"([\w-]+)"))re"));
    static const QStringList quiet = {QStringLiteral("stop"), QStringLiteral("hush"), QStringLiteral("silence"), QStringLiteral("letGo")};
    auto found = named.globalMatch(text);
    while (found.hasNext()) {
        const auto m = found.next();
        QString said;
        if (!m.captured(2).isEmpty()) {
            const QString how = m.captured(1);
            if (quiet.contains(how))
                continue;
            said = m.captured(2);
            if (how == QLatin1String("pick")) {
                if (!m.captured(3).isEmpty())
                    said += QStringLiteral(" or ") + m.captured(3);
            } else if (how != QLatin1String("play")) {
                said += QStringLiteral(" (") + how + QLatin1Char(')');
            }
        } else {
            said = m.captured(5);
            if (m.captured(4) != QLatin1String("sound"))
                said += QStringLiteral(" (") + m.captured(4) + QLatin1Char(')');
        }
        if (!out.contains(said))
            out.append(said);
    }
}

} // namespace

QStringList ItemNamer::sounds(QObject *object) const
{
    QStringList out;
    if (!object || m_root.isEmpty())
        return out;
    // what its own `sound…` properties hold now
    const QMetaObject *meta = object->metaObject();
    for (int i = 0; i < meta->propertyCount(); ++i) {
        const QMetaProperty p = meta->property(i);
        const QString name = QString::fromLatin1(p.name());
        if (!name.startsWith(QLatin1String("sound")) || p.typeId() != QMetaType::QString)
            continue;
        const QString held = p.read(object).toString();
        static const QRegularExpression plain(QStringLiteral("^[\\w-]+$"));
        if (held.isEmpty() || !plain.match(held).hasMatch())
            continue;
        const QString said = name == QLatin1String("sound") ? held : held + QStringLiteral(" (") + name + QLatin1Char(')');
        if (!out.contains(said))
            out.append(said);
    }
    const auto read = [this](const QString &file) {
        QFile f(m_root + QLatin1Char('/') + file);
        return !file.isEmpty() && f.open(QIODevice::ReadOnly) ? QString::fromUtf8(f.readAll()) : QString();
    };
    // the lines it is written in
    const QQmlContext *context = QQmlEngine::contextForObject(object);
    const int line = lineOf(object);
    if (context && line > 0)
        soundsNamed(blockAt(read(relative(context->baseUrl())), line), out);
    // and its type's file, for a type of the shell's own
    const NamedType type = typeOf(object);
    if (type.composite)
        soundsNamed(read(typeFile(type.name)), out);
    return out;
}

QVariantMap ItemNamer::describe(QObject *object) const
{
    QVariantMap out;
    if (!object)
        return out;
    const NamedType type = typeOf(object);
    out.insert(QStringLiteral("type"), type.name);
    out.insert(QStringLiteral("typeFile"), type.composite ? typeFile(type.name) : QString());
    const QQmlContext *context = QQmlEngine::contextForObject(object);
    out.insert(QStringLiteral("file"), context ? relative(context->baseUrl()) : QString());
    out.insert(QStringLiteral("line"), lineOf(object));
    out.insert(QStringLiteral("id"), idOf(object));
    out.insert(QStringLiteral("objectName"), object->objectName());
    const QVariant said = object->property("text");
    QString text = said.typeId() == QMetaType::QString ? said.toString().simplified() : QString();
    if (text.size() > 80)
        text = text.left(79) + QChar(0x2026);
    out.insert(QStringLiteral("text"), text);
    out.insert(QStringLiteral("sounds"), sounds(object));
    if (auto *item = qobject_cast<QQuickItem *>(object)) {
        const QRectF place = placeOf(item);
        out.insert(QStringLiteral("x"), qRound(place.x()));
        out.insert(QStringLiteral("y"), qRound(place.y()));
        out.insert(QStringLiteral("width"), qRound(place.width()));
        out.insert(QStringLiteral("height"), qRound(place.height()));
        const QQuickWindow *window = item->window();
        const QScreen *screen = window ? window->screen() : nullptr;
        out.insert(QStringLiteral("fills"), window && screen && window->size() == screen->size());
        out.insert(QStringLiteral("screen"), screen ? screen->name() : QString());
    }
    return out;
}

QList<QQuickItem *> ItemNamer::within(QQuickItem *item) const
{
    QList<QQuickItem *> out;
    if (!item)
        return out;
    const QQuickWindow *window = item->window();
    const QQuickItem *top = window ? window->contentItem() : nullptr;
    for (QQuickItem *p = item->parentItem(); p && p != top; p = p->parentItem()) {
        if (named(p))
            out.append(lent(p));
    }
    return out;
}

QString ItemNamer::windowName(QQuickWindow *window) const
{
    if (!window)
        return {};
    const QString file = rootFile(window);
    // (an app's window is rooted in the frame every app has: its title
    // says which it is)
    if (!window->title().isEmpty() && (file.isEmpty() || file == QLatin1String("AppWindow")))
        return window->title();
    return file.isEmpty() ? window->title() : file;
}

QQuickWindow *ItemNamer::windowNamed(const QString &name, const QString &screen) const
{
    QQuickWindow *found = nullptr;
    const auto windows = QGuiApplication::allWindows();
    for (QWindow *w : windows) {
        auto *window = qobject_cast<QQuickWindow *>(w);
        if (!window || !window->isVisible() || spared(window))
            continue;
        if (window->title().compare(name, Qt::CaseInsensitive) != 0 && rootFile(window).compare(name, Qt::CaseInsensitive) != 0)
            continue;
        if (!found || (window->screen() && window->screen()->name() == screen && !(found->screen() && found->screen()->name() == screen)))
            found = window;
    }
    return lent(found);
}

void ItemNamer::setUnder(QQuickItem *item, QQuickWindow *window)
{
    if (m_window != window) {
        m_window = window;
        emit windowChanged();
    }
    if (m_under != item) {
        m_under = item;
        emit underChanged();
    }
}

void ItemNamer::look()
{
    if (!m_watching)
        return;
    if (!m_at) {
        setUnder(nullptr, nullptr);
        return;
    }
    setUnder(at(m_at, m_point.x(), m_point.y()), m_at);
    emit moved();
}

bool ItemNamer::eventFilter(QObject *watched, QEvent *event)
{
    switch (event->type()) {
    case QEvent::MouseMove:
    case QEvent::MouseButtonPress:
    case QEvent::MouseButtonRelease:
    case QEvent::MouseButtonDblClick:
    case QEvent::Wheel:
    case QEvent::TouchBegin:
    case QEvent::TouchUpdate:
    case QEvent::TouchEnd:
    case QEvent::TouchCancel:
    case QEvent::TabletPress:
    case QEvent::TabletMove:
    case QEvent::TabletRelease:
    case QEvent::NativeGesture:
    case QEvent::HoverEnter:
    case QEvent::HoverMove:
    case QEvent::HoverLeave:
    case QEvent::Enter:
    case QEvent::Leave:
    case QEvent::KeyPress:
    case QEvent::KeyRelease:
    case QEvent::ShortcutOverride:
        break;
    default:
        return false;
    }
    auto *window = qobject_cast<QQuickWindow *>(watched);
    if (!window || spared(window))
        return false;

    switch (event->type()) {
    case QEvent::KeyPress:
    case QEvent::KeyRelease:
    case QEvent::ShortcutOverride: {
        // Escape alone, unless all are asked for: what is typed goes on to
        // where it was going
        const int key = static_cast<QKeyEvent *>(event)->key();
        if (key != Qt::Key_Escape && !m_allKeys)
            return false;
        if (event->type() == QEvent::KeyPress)
            emit keyed(key);
        event->accept();
        return true;
    }
    case QEvent::Leave:
        if (!m_left.contains(window))
            m_left.append(window);
        if (m_at == window) {
            m_at = nullptr;
            if (!m_soon.isActive())
                m_soon.start();
        }
        return true;
    case QEvent::Enter:
        m_left.removeAll(window);
        return true;
    case QEvent::MouseMove:
        m_at = window;
        m_point = static_cast<QMouseEvent *>(event)->scenePosition();
        if (!m_soon.isActive())
            m_soon.start();
        return true;
    case QEvent::MouseButtonPress: {
        auto *press = static_cast<QMouseEvent *>(event);
        m_at = window;
        m_point = press->scenePosition();
        m_soon.stop();
        look();
        emit pressed(m_under, int(press->button()));
        return true;
    }
    case QEvent::TouchBegin: {
        const auto points = static_cast<QTouchEvent *>(event)->points();
        if (!points.isEmpty()) {
            m_at = window;
            m_point = points.first().scenePosition();
            m_soon.stop();
            look();
            emit pressed(m_under, int(Qt::LeftButton));
        }
        event->accept();
        return true;
    }
    default:
        event->accept();
        return true;
    }
}
