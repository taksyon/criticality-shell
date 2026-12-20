// plugin/src/terminal.h
// SPDX-License-Identifier: GPL-3.0-only
#pragma once

#include <QByteArray>
#include <QColor>
#include <QFont>
#include <QList>
#include <QPoint>
#include <QString>
#include <QStringList>
#include <QTimer>
#include <QVariantList>
#include <QtQml/qqmlregistration.h>
#include <deque>
#include <vector>
#include "lazypainted.h"

extern "C" {
#include <vterm.h>
}

class QSocketNotifier;

// A terminal: a shell on a pseudo-terminal, its screen kept by libvterm and
// painted as a grid of cells. The dashboard's terminal tray.
//
// It takes the keyboard while it has active focus, and the mouse: a drag
// selects (a double click, a word), the wheel runs through the scrollback,
// and a program that asks for the mouse gets it instead (Shift held keeps it
// here). Copy and paste are asked for, not done: a layer surface can't own
// the clipboard reliably, so QML runs wl-copy / wl-paste (copyRequested,
// pasteRequested, then paste()).
//
// The size in cells follows the item's: columns and rows are what fits.
// Size the item from cellSize to get a grid of your choosing.
class Terminal : public LazyPaintedItem
{
    Q_OBJECT
    QML_ELEMENT

    Q_PROPERTY(QFont font READ font WRITE setFont NOTIFY fontChanged)
    Q_PROPERTY(QSizeF cellSize READ cellSize NOTIFY fontChanged)
    Q_PROPERTY(QColor foreground READ foreground WRITE setForeground NOTIFY coloursChanged)
    // behind text that names no background: transparent lets what the item
    // sits on show
    Q_PROPERTY(QColor background READ background WRITE setBackground NOTIFY coloursChanged)
    Q_PROPERTY(QColor cursorColor READ cursorColor WRITE setCursorColor NOTIFY coloursChanged)
    Q_PROPERTY(QColor selectionColor READ selectionColor WRITE setSelectionColor NOTIFY coloursChanged)
    // the 16 ANSI colours: black red green yellow blue magenta cyan white,
    // then the bright eight. Fewer keeps xterm's for the rest.
    Q_PROPERTY(QVariantList palette READ palette WRITE setPalette NOTIFY coloursChanged)
    // what to run: "" is $SHELL
    Q_PROPERTY(QString program READ program WRITE setProgram NOTIFY programChanged)
    // what to pass it, after its name (read at start())
    Q_PROPERTY(QStringList arguments READ arguments WRITE setArguments NOTIFY argumentsChanged)
    // where the program starts (empty: home); read at start()
    Q_PROPERTY(QString workingDirectory READ workingDirectory WRITE setWorkingDirectory NOTIFY workingDirectoryChanged)
    Q_PROPERTY(int scrollback READ scrollback WRITE setScrollback NOTIFY scrollbackChanged)
    Q_PROPERTY(bool running READ running NOTIFY runningChanged)
    Q_PROPERTY(QString title READ title NOTIFY titleChanged)
    Q_PROPERTY(int columns READ columns NOTIFY sizeChanged)
    Q_PROPERTY(int rows READ rows NOTIFY sizeChanged)
    // lines scrolled back from the bottom
    Q_PROPERTY(int scrolled READ scrolled NOTIFY scrolledChanged)

public:
    explicit Terminal(QQuickItem *parent = nullptr);
    ~Terminal() override;

    void paint(QPainter *painter) override;

    QFont font() const { return m_font; }
    void setFont(const QFont &f);
    QSizeF cellSize() const { return QSizeF(m_cw, m_ch); }
    QColor foreground() const { return m_fg; }
    void setForeground(const QColor &c);
    QColor background() const { return m_bg; }
    void setBackground(const QColor &c);
    QColor cursorColor() const { return m_cursor; }
    void setCursorColor(const QColor &c);
    QColor selectionColor() const { return m_selection; }
    void setSelectionColor(const QColor &c);
    QVariantList palette() const { return m_palette; }
    void setPalette(const QVariantList &p);
    QString program() const { return m_program; }
    void setProgram(const QString &p);
    QStringList arguments() const { return m_args; }
    void setArguments(const QStringList &a);
    QString workingDirectory() const { return m_workDir; }
    void setWorkingDirectory(const QString &d);
    int scrollback() const { return m_limit; }
    void setScrollback(int lines);
    bool running() const { return m_pid > 0; }
    QString title() const { return m_title; }
    int columns() const { return m_cols; }
    int rows() const { return m_rows; }
    int scrolled() const { return m_scroll; }

    // start the program (nothing if it's running); stop hangs it up
    Q_INVOKABLE void start();
    Q_INVOKABLE void stop();
    // type text at it as it is; paste() brackets it when the program asks
    Q_INVOKABLE void send(const QString &text);
    Q_INVOKABLE void paste(const QString &text);
    Q_INVOKABLE QString selectedText() const;
    Q_INVOKABLE void clearSelection();
    Q_INVOKABLE void scrollBy(int lines);
    Q_INVOKABLE void scrollToBottom();
    // the shell itself is in the foreground (at its prompt, nothing it
    // started running): safe to type a command into
    Q_INVOKABLE bool idle() const;

Q_SIGNALS:
    void fontChanged();
    void coloursChanged();
    void programChanged();
    void argumentsChanged();
    void workingDirectoryChanged();
    void scrollbackChanged();
    void runningChanged();
    void titleChanged();
    void sizeChanged();
    void scrolledChanged();
    void bell();
    // a mouse button went down on it (it takes the focus itself)
    void pressed();
    // the program ended (its exit status, or -1)
    void exited(int status);
    // Ctrl+Shift+C: selectedText() is what to copy
    void copyRequested();
    // a selection was finished with the mouse: the primary selection
    void selected(const QString &text);
    // Ctrl+Shift+V (clipboard); Shift+Insert, the middle button (primary)
    void pasteRequested(bool primary);

protected:
    void geometryChange(const QRectF &newGeometry, const QRectF &oldGeometry) override;
    void keyPressEvent(QKeyEvent *event) override;
    void mousePressEvent(QMouseEvent *event) override;
    void mouseMoveEvent(QMouseEvent *event) override;
    void mouseReleaseEvent(QMouseEvent *event) override;
    void mouseDoubleClickEvent(QMouseEvent *event) override;
    void hoverMoveEvent(QHoverEvent *event) override;
    void wheelEvent(QWheelEvent *event) override;
    void focusInEvent(QFocusEvent *event) override;
    void focusOutEvent(QFocusEvent *event) override;

private:
    using Row = std::vector<VTermScreenCell>;

    static int onDamage(VTermRect rect, void *user);
    static int onMoveCursor(VTermPos pos, VTermPos old, int visible, void *user);
    static int onTermProp(VTermProp prop, VTermValue *val, void *user);
    static int onBell(void *user);
    static int onPushLine(int cols, const VTermScreenCell *cells, void *user);
    static int onPopLine(int cols, VTermScreenCell *cells, void *user);
    static int onClearScrollback(void *user);
    static void onOutput(const char *bytes, size_t len, void *user);

    void measure();
    void fit();
    void applyColours();
    void readable();
    void flushPending();
    void write(const QByteArray &bytes);
    void finished();
    void reap(int pid);
    void setScroll(int lines);
    // a cell by its line in scrollback + screen
    VTermScreenCell cellAt(int line, int col) const;
    QPoint cellUnder(const QPointF &pos) const;
    bool isSelected(int line, int col) const;
    bool mouseWanted(Qt::KeyboardModifiers mods) const;
    QColor colour(VTermColor c) const;

    VTerm *m_vt = nullptr;
    VTermScreen *m_screen = nullptr;
    VTermState *m_state = nullptr;

    int m_fd = -1;
    int m_pid = 0;
    QSocketNotifier *m_reader = nullptr;
    QSocketNotifier *m_writer = nullptr;
    QByteArray m_pending;

    QFont m_font;
    qreal m_cw = 8;
    qreal m_ch = 16;
    qreal m_ascent = 12;
    QColor m_fg = QColor(0xd4, 0xda, 0xd2);
    QColor m_bg = Qt::transparent;
    QColor m_cursor = QColor(0x4f, 0xd8, 0xc4);
    QColor m_selection = QColor(0x4f, 0xd8, 0xc4, 0x60);
    QVariantList m_palette;
    QString m_program;
    QStringList m_args;
    QString m_workDir;
    QString m_title;
    QByteArray m_titleBuf;

    int m_cols = 80;
    int m_rows = 24;
    std::deque<Row> m_lines; // scrollback, oldest first
    int m_limit = 2000;
    int m_scroll = 0;

    bool m_cursorVisible = true;
    int m_cursorShape = VTERM_PROP_CURSORSHAPE_BLOCK;
    bool m_cursorBlinks = true;
    bool m_blinkOn = true;
    QTimer m_blink;
    bool m_altScreen = false;
    int m_mouseMode = VTERM_PROP_MOUSE_NONE;

    // selection: (column, line), anchor to head; none when m_selecting is
    // false and the two are equal
    QPoint m_anchor;
    QPoint m_head;
    bool m_hasSelection = false;
    bool m_selecting = false;
    qreal m_wheel = 0;
};
