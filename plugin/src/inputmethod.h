// plugin/src/inputmethod.h
#pragma once

#include <QHash>
#include <QObject>
#include <QPointF>
#include <QString>
#include <QTimer>
#include <QtQml/qqmlregistration.h>

#include <memory>

class QQuickItem;
class QQuickWindow;
struct xkb_context;
struct xkb_keymap;

namespace criticality::im {
class InputMethodManager;
class InputMethodObject;
class VirtualKeyboardManager;
class VirtualKeyboardObject;
} // namespace criticality::im

// The on-screen keyboard's link to the compositor. Two Wayland protocols:
//
//   input-method-unstable-v2   tells it when a text field takes focus
//                              (`active`) and what it wants (`purpose`,
//                              `sensitive`), and commits text the keymap
//                              can't type (accents, symbols)
//   virtual-keyboard-unstable-v1  types: key presses from a keymap of its
//                              own (`layout`), so apps see a keyboard
//
// It also says when the keyboard is asked for by a finger, from what is
// known already and nothing more: `spoke` each time the focused field
// sends its state again (which a tap in it makes it do), and `fieldTapped`
// for a finger lifted from a focused text field of the shell's own, whose
// touches come to this process (services/Osk.qml puts the two together
// with the gesture daemon's word that the screen was tapped).
//
// Only one input method can hold a seat. If another holds it (squeekboard,
// fcitx5), `available` stays false and it tries again every few seconds.
// With `enabled` false it holds nothing.
class InputMethod : public QObject {
    Q_OBJECT
    QML_ELEMENT

    Q_PROPERTY(bool enabled READ enabled WRITE setEnabled NOTIFY enabledChanged)
    Q_PROPERTY(QString layout READ layout WRITE setLayout NOTIFY layoutChanged)
    // the input method is bound (no other one holds the seat)
    Q_PROPERTY(bool available READ available NOTIFY availableChanged)
    // the virtual keyboard is ready to type
    Q_PROPERTY(bool typing READ typing NOTIFY typingChanged)
    // a text field has focus
    Q_PROPERTY(bool active READ active NOTIFY activeChanged)
    // what the field holds: normal, alpha, digits, number, phone, url,
    // email, name, password, pin, date, time, datetime, terminal
    Q_PROPERTY(QString purpose READ purpose NOTIFY contentChanged)
    // a password or other hidden or sensitive text
    Q_PROPERTY(bool sensitive READ sensitive NOTIFY contentChanged)
    Q_PROPERTY(bool multiline READ multiline NOTIFY contentChanged)

public:
    enum Modifier { Shift = 1, Ctrl = 2, Alt = 4, Super = 8 };
    Q_ENUM(Modifier)

    explicit InputMethod(QObject *parent = nullptr);
    ~InputMethod() override;

    bool enabled() const { return m_enabled; }
    void setEnabled(bool on);
    QString layout() const { return m_layout; }
    void setLayout(const QString &layout);
    bool available() const { return m_available; }
    bool typing() const { return m_typing; }
    bool active() const { return m_active; }
    QString purpose() const { return m_purpose; }
    bool sensitive() const { return m_sensitive; }
    bool multiline() const { return m_multiline; }

    // Types text: each character the keymap has as a key press (with Shift
    // if it needs it, plus `modifiers`), the rest committed through the
    // input method while a field has focus. False if any of it couldn't go.
    Q_INVOKABLE bool type(const QString &text, int modifiers = 0);
    // Presses and releases one key by its XKB keysym name (BackSpace,
    // Return, Tab, Escape, Left, Delete, Home, F5...), with `modifiers`.
    Q_INVOKABLE bool key(const QString &name, int modifiers = 0);
    // A finger tapped `item` at x, y (the item's own): true, with
    // `fieldTapped`, if the item is a text field that has the keys and
    // takes typing, and the point is on it. What a touch let go in one of
    // the shell's windows is put to (and a check, which has no finger).
    Q_INVOKABLE bool tapped(QQuickItem *item, qreal x, qreal y);

    bool eventFilter(QObject *watched, QEvent *event) override;

    // from the protocol objects
    void imActivate();
    void imDeactivate();
    void imContentType(uint32_t hint, uint32_t purpose);
    void imDone();
    void imUnavailable();

signals:
    void enabledChanged();
    void layoutChanged();
    void availableChanged();
    void typingChanged();
    void activeChanged();
    void contentChanged();
    // The field that has focus sent its state again: its cursor moved, its
    // text changed, or its toolkit asked for the keyboard once more (GTK
    // does on a tap in a field that has focus already). Not as it takes
    // focus: that is `active`.
    void spoke();
    // a finger tapped a text field of the shell's own that has focus
    void fieldTapped();

private:
    struct Stroke {
        uint32_t code; // evdev key code
        uint32_t level; // 0 plain, 1 Shift
    };

    void connectAll();
    void disconnectAll();
    void touchedAt(QQuickWindow *window, const QPointF &scene);
    bool loadKeymap();
    void press(uint32_t code, uint32_t mods);
    uint32_t modMask(int modifiers) const;
    uint32_t now() const;
    void setAvailable(bool on);
    void setTyping(bool on);

    bool m_enabled = false;
    bool m_filtering = false;
    QString m_layout = QStringLiteral("us");
    bool m_available = false;
    bool m_typing = false;
    bool m_active = false;
    QString m_purpose = QStringLiteral("normal");
    bool m_sensitive = false;
    bool m_multiline = false;

    // state as it comes in, applied on `done`
    bool m_pendingActive = false;
    uint32_t m_pendingHint = 0;
    uint32_t m_pendingPurpose = 0;
    uint32_t m_serial = 0;

    std::unique_ptr<criticality::im::InputMethodManager> m_imManager;
    std::unique_ptr<criticality::im::VirtualKeyboardManager> m_vkManager;
    std::unique_ptr<criticality::im::InputMethodObject> m_im;
    std::unique_ptr<criticality::im::VirtualKeyboardObject> m_vk;
    QTimer m_retry;

    xkb_context *m_xkb = nullptr;
    xkb_keymap *m_keymap = nullptr;
    QHash<char32_t, Stroke> m_chars;
    QHash<uint32_t, Stroke> m_syms;
    uint32_t m_shift = 0, m_ctrl = 0, m_alt = 0, m_super = 0;
};
