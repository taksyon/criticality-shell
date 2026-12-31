// plugin/src/inputmethod.cpp
#include "inputmethod.h"

#include <QDebug>
#include <QDateTime>
#include <QGuiApplication>
#include <QInputMethodQueryEvent>
#include <QPointer>
#include <QQuickItem>
#include <QQuickWindow>
#include <QTouchEvent>
#include <QtGui/qguiapplication_platform.h>
#include <QtWaylandClient/qwaylandclientextension.h>

#include <xkbcommon/xkbcommon.h>

#include <sys/mman.h>
#include <unistd.h>

#include "qwayland-input-method-unstable-v2.h"
#include "qwayland-virtual-keyboard-unstable-v1.h"

namespace criticality::im {

class InputMethodManager
    : public QWaylandClientExtensionTemplate<InputMethodManager>
    , public QtWayland::zwp_input_method_manager_v2 {
public:
    InputMethodManager() : QWaylandClientExtensionTemplate(1) { initialize(); }
    ~InputMethodManager() override
    {
        if (isInitialized())
            destroy();
    }
};

class VirtualKeyboardManager
    : public QWaylandClientExtensionTemplate<VirtualKeyboardManager>
    , public QtWayland::zwp_virtual_keyboard_manager_v1 {
public:
    VirtualKeyboardManager() : QWaylandClientExtensionTemplate(1) { initialize(); }
    // the manager has no destructor request: the proxy goes with the display
};

class InputMethodObject : public QtWayland::zwp_input_method_v2 {
public:
    InputMethodObject(::zwp_input_method_v2 *object, InputMethod *owner)
        : QtWayland::zwp_input_method_v2(object), m_owner(owner)
    {
    }
    ~InputMethodObject() override
    {
        if (isInitialized())
            destroy();
    }

protected:
    void zwp_input_method_v2_activate() override { m_owner->imActivate(); }
    void zwp_input_method_v2_deactivate() override { m_owner->imDeactivate(); }
    void zwp_input_method_v2_content_type(uint32_t hint, uint32_t purpose) override
    {
        m_owner->imContentType(hint, purpose);
    }
    void zwp_input_method_v2_done() override { m_owner->imDone(); }
    void zwp_input_method_v2_unavailable() override { m_owner->imUnavailable(); }

private:
    InputMethod *m_owner;
};

class VirtualKeyboardObject : public QtWayland::zwp_virtual_keyboard_v1 {
public:
    explicit VirtualKeyboardObject(::zwp_virtual_keyboard_v1 *object)
        : QtWayland::zwp_virtual_keyboard_v1(object)
    {
    }
    ~VirtualKeyboardObject() override
    {
        if (isInitialized())
            destroy();
    }
};

} // namespace criticality::im

using namespace criticality::im;

namespace {

// zwp_text_input_v3.content_purpose, in order
const char *const kPurposes[] = {
    "normal", "alpha", "digits", "number", "phone", "url", "email",
    "name", "password", "pin", "date", "time", "datetime", "terminal",
};
constexpr uint32_t kHintHidden = 0x40, kHintSensitive = 0x80, kHintMultiline = 0x200;
constexpr uint32_t kKeymapFormatXkbV1 = 1; // wl_keyboard.keymap_format.xkb_v1
// how far a finger may wander between landing and lifting and still have
// tapped (px in the window; past it, it dragged or scrolled)
constexpr qreal kTapSlop = 16;

::wl_seat *seat()
{
    auto *app = qGuiApp ? qGuiApp->nativeInterface<QNativeInterface::QWaylandApplication>() : nullptr;
    return app ? app->seat() : nullptr;
}

} // namespace

InputMethod::InputMethod(QObject *parent) : QObject(parent)
{
    m_retry.setInterval(5000);
    m_retry.setSingleShot(true);
    connect(&m_retry, &QTimer::timeout, this, [this] {
        if (m_enabled && !m_available) {
            m_im.reset();
            connectAll();
        }
    });
}

InputMethod::~InputMethod()
{
    disconnectAll();
    if (m_keymap)
        xkb_keymap_unref(m_keymap);
    if (m_xkb)
        xkb_context_unref(m_xkb);
}

void InputMethod::setEnabled(bool on)
{
    if (m_enabled == on)
        return;
    m_enabled = on;
    if (on)
        connectAll();
    else
        disconnectAll();
    // the shell's own touches, only while there is a keyboard to bring up
    if (qGuiApp && on != m_filtering) {
        m_filtering = on;
        if (on)
            qGuiApp->installEventFilter(this);
        else
            qGuiApp->removeEventFilter(this);
    }
    emit enabledChanged();
}

// Every event of the shell passes here while the keyboard is enabled: one
// comparison for all but the end of a touch.
bool InputMethod::eventFilter(QObject *watched, QEvent *event)
{
    if (event->type() != QEvent::TouchEnd)
        return false;
    auto *window = qobject_cast<QQuickWindow *>(watched);
    const auto *touch = static_cast<QTouchEvent *>(event);
    if (!window || touch->pointCount() != 1)
        return false;
    const QEventPoint &point = touch->points().first();
    if ((point.scenePosition() - point.scenePressPosition()).manhattanLength() > kTapSlop)
        return false;
    // once the window has had the touch: the field under it may take
    // focus only as the finger lifts
    const QPointF scene = point.scenePosition();
    QTimer::singleShot(0, this, [this, scene, held = QPointer<QQuickWindow>(window)] {
        if (held)
            touchedAt(held, scene);
    });
    return false;
}

void InputMethod::touchedAt(QQuickWindow *window, const QPointF &scene)
{
    QQuickItem *item = window->activeFocusItem();
    if (!item)
        return;
    const QPointF at = item->mapFromScene(scene);
    tapped(item, at.x(), at.y());
}

bool InputMethod::tapped(QQuickItem *item, qreal x, qreal y)
{
    if (!m_enabled || !item || !item->hasActiveFocus() || !(item->flags() & QQuickItem::ItemAcceptsInputMethod))
        return false;
    if (!item->contains(QPointF(x, y)))
        return false;
    // (a field that only shows its text, or one switched off, takes none)
    QInputMethodQueryEvent query(Qt::ImEnabled);
    QCoreApplication::sendEvent(item, &query);
    if (!query.value(Qt::ImEnabled).toBool())
        return false;
    emit fieldTapped();
    return true;
}

void InputMethod::setLayout(const QString &layout)
{
    if (m_layout == layout)
        return;
    m_layout = layout;
    emit layoutChanged();
    if (m_vk && loadKeymap())
        setTyping(true);
}

void InputMethod::connectAll()
{
    if (!seat()) {
        qWarning() << "InputMethod: not on Wayland, no seat";
        return;
    }
    if (!m_imManager) {
        m_imManager = std::make_unique<InputMethodManager>();
        m_vkManager = std::make_unique<VirtualKeyboardManager>();
        // the globals may be announced after this; take them when they are
        connect(m_imManager.get(), &QWaylandClientExtension::activeChanged, this, [this] {
            if (m_enabled)
                connectAll();
        });
        connect(m_vkManager.get(), &QWaylandClientExtension::activeChanged, this, [this] {
            if (m_enabled)
                connectAll();
        });
    }
    if (!m_im && m_imManager->isActive()) {
        m_serial = 0;
        m_im = std::make_unique<InputMethodObject>(m_imManager->get_input_method(seat()), this);
        // `unavailable` comes at once if another input method holds the
        // seat; until it does, take this one as held
        setAvailable(true);
    }
    if (!m_vk && m_vkManager->isActive()) {
        m_vk = std::make_unique<VirtualKeyboardObject>(m_vkManager->create_virtual_keyboard(seat()));
        setTyping(loadKeymap());
    }
    if (!m_imManager->isActive())
        qWarning() << "InputMethod: the compositor has no zwp_input_method_manager_v2";
    if (!m_vkManager->isActive())
        qWarning() << "InputMethod: the compositor has no zwp_virtual_keyboard_manager_v1";
}

void InputMethod::disconnectAll()
{
    m_retry.stop();
    m_im.reset();
    m_vk.reset();
    setAvailable(false);
    setTyping(false);
    if (m_active) {
        m_active = false;
        emit activeChanged();
    }
}

bool InputMethod::loadKeymap()
{
    if (!m_xkb)
        m_xkb = xkb_context_new(XKB_CONTEXT_NO_FLAGS);
    if (!m_xkb)
        return false;
    const QByteArray layout = m_layout.toUtf8();
    xkb_rule_names names{};
    names.rules = "evdev";
    names.model = "pc105";
    names.layout = layout.constData();
    xkb_keymap *keymap = xkb_keymap_new_from_names(m_xkb, &names, XKB_KEYMAP_COMPILE_NO_FLAGS);
    if (!keymap) {
        qWarning() << "InputMethod: no XKB layout" << m_layout;
        return false;
    }
    if (m_keymap)
        xkb_keymap_unref(m_keymap);
    m_keymap = keymap;

    // what each key types at its first two levels (plain, Shift), first
    // key found wins; keysyms too, for the keys that type nothing
    m_chars.clear();
    m_syms.clear();
    for (xkb_keycode_t kc = xkb_keymap_min_keycode(keymap); kc <= xkb_keymap_max_keycode(keymap); ++kc) {
        if (kc < 8)
            continue;
        for (uint32_t level = 0; level < 2; ++level) {
            const xkb_keysym_t *syms = nullptr;
            const int n = xkb_keymap_key_get_syms_by_level(keymap, kc, 0, level, &syms);
            if (n != 1)
                continue;
            const Stroke stroke{kc - 8, level};
            if (!m_syms.contains(syms[0]))
                m_syms.insert(syms[0], stroke);
            const char32_t ch = xkb_keysym_to_utf32(syms[0]);
            if (ch >= 0x20 && ch != 0x7f && !m_chars.contains(ch))
                m_chars.insert(ch, stroke);
        }
    }
    const auto bit = [keymap](const char *name) {
        const xkb_mod_index_t i = xkb_keymap_mod_get_index(keymap, name);
        return i == XKB_MOD_INVALID ? 0u : 1u << i;
    };
    m_shift = bit(XKB_MOD_NAME_SHIFT);
    m_ctrl = bit(XKB_MOD_NAME_CTRL);
    m_alt = bit(XKB_MOD_NAME_ALT);
    m_super = bit(XKB_MOD_NAME_LOGO);

    char *text = xkb_keymap_get_as_string(keymap, XKB_KEYMAP_FORMAT_TEXT_V1);
    if (!text)
        return false;
    const size_t size = strlen(text) + 1;
    const int fd = memfd_create("criticality-keymap", MFD_CLOEXEC);
    bool ok = fd >= 0 && ftruncate(fd, off_t(size)) == 0;
    for (size_t done = 0; ok && done < size;) {
        const ssize_t n = write(fd, text + done, size - done);
        ok = n > 0;
        done += ok ? size_t(n) : 0;
    }
    free(text);
    if (ok)
        m_vk->keymap(kKeymapFormatXkbV1, fd, uint32_t(size));
    if (fd >= 0)
        close(fd);
    return ok;
}

uint32_t InputMethod::modMask(int modifiers) const
{
    uint32_t mask = 0;
    if (modifiers & Shift)
        mask |= m_shift;
    if (modifiers & Ctrl)
        mask |= m_ctrl;
    if (modifiers & Alt)
        mask |= m_alt;
    if (modifiers & Super)
        mask |= m_super;
    return mask;
}

uint32_t InputMethod::now() const
{
    return uint32_t(QDateTime::currentMSecsSinceEpoch() & 0xffffffff);
}

void InputMethod::press(uint32_t code, uint32_t mods)
{
    const uint32_t t = now();
    m_vk->modifiers(mods, 0, 0, 0);
    m_vk->key(t, code, 1);
    m_vk->key(t, code, 0);
    if (mods)
        m_vk->modifiers(0, 0, 0, 0);
}

bool InputMethod::type(const QString &text, int modifiers)
{
    bool all = true;
    QString pending; // what goes through the input method, sent together
    const auto flush = [this, &pending, &all] {
        if (pending.isEmpty())
            return;
        if (m_im && m_active) {
            m_im->commit_string(pending);
            m_im->commit(m_serial);
        } else {
            all = false;
        }
        pending.clear();
    };
    for (const char32_t ch : text.toUcs4()) {
        if (ch == '\n' || ch == '\t') {
            flush();
            all = key(ch == '\n' ? QStringLiteral("Return") : QStringLiteral("Tab"), modifiers) && all;
            continue;
        }
        const auto it = m_vk && m_typing ? m_chars.constFind(ch) : m_chars.constEnd();
        if (it == m_chars.constEnd()) {
            // a modifier with a character the keymap lacks means nothing
            pending += QString::fromUcs4(&ch, 1);
            continue;
        }
        flush();
        const uint32_t level = it->level == 1 ? m_shift : 0;
        press(it->code, level | modMask(modifiers));
    }
    flush();
    return all;
}

bool InputMethod::key(const QString &name, int modifiers)
{
    if (!m_vk || !m_typing)
        return false;
    const xkb_keysym_t sym = xkb_keysym_from_name(name.toUtf8().constData(), XKB_KEYSYM_NO_FLAGS);
    const auto it = m_syms.constFind(sym);
    if (sym == XKB_KEY_NoSymbol || it == m_syms.constEnd()) {
        qWarning() << "InputMethod: no key for" << name;
        return false;
    }
    press(it->code, (it->level == 1 ? m_shift : 0) | modMask(modifiers));
    return true;
}

void InputMethod::imActivate()
{
    m_pendingActive = true;
    // activate resets the field's state; the rest comes before `done`
    m_pendingHint = 0;
    m_pendingPurpose = 0;
}

void InputMethod::imDeactivate() { m_pendingActive = false; }

void InputMethod::imContentType(uint32_t hint, uint32_t purpose)
{
    m_pendingHint = hint;
    m_pendingPurpose = purpose;
}

void InputMethod::imDone()
{
    ++m_serial;
    const QString purpose = m_pendingPurpose < std::size(kPurposes) ? QString::fromLatin1(kPurposes[m_pendingPurpose]) : QStringLiteral("normal");
    const bool sensitive = (m_pendingHint & (kHintHidden | kHintSensitive)) || purpose == QStringLiteral("password") || purpose == QStringLiteral("pin");
    const bool multiline = m_pendingHint & kHintMultiline;
    if (purpose != m_purpose || sensitive != m_sensitive || multiline != m_multiline) {
        m_purpose = purpose;
        m_sensitive = sensitive;
        m_multiline = multiline;
        emit contentChanged();
    }
    if (m_pendingActive != m_active) {
        m_active = m_pendingActive;
        emit activeChanged();
    } else if (m_active) {
        emit spoke();
    }
}

void InputMethod::imUnavailable()
{
    qWarning() << "InputMethod: another input method holds the seat; trying again in 5 s";
    // not from inside the object's own event: drop it once that returns
    QTimer::singleShot(0, this, [this] { m_im.reset(); });
    setAvailable(false);
    if (m_active) {
        m_active = false;
        emit activeChanged();
    }
    m_retry.start();
}

void InputMethod::setAvailable(bool on)
{
    if (m_available == on)
        return;
    m_available = on;
    emit availableChanged();
}

void InputMethod::setTyping(bool on)
{
    if (m_typing == on)
        return;
    m_typing = on;
    emit typingChanged();
}
