// plugin/src/terminal.cpp
// SPDX-License-Identifier: GPL-3.0-only
#include "terminal.h"

#include <QFontMetricsF>
#include <QGuiApplication>
#include <QKeyEvent>
#include <QPainter>
#include <QSocketNotifier>
#include <QStyleHints>
#include <algorithm>
#include <cerrno>
#include <cmath>
#include <csignal>
#include <cstring>
#include <fcntl.h>
#include <pty.h>
#include <string>
#include <sys/ioctl.h>
#include <sys/prctl.h>
#include <sys/wait.h>
#include <thread>
#include <unistd.h>

extern char **environ;

namespace {

VTermModifier vtMods(Qt::KeyboardModifiers m)
{
    int mod = VTERM_MOD_NONE;
    if (m & Qt::ShiftModifier)
        mod |= VTERM_MOD_SHIFT;
    if (m & Qt::AltModifier)
        mod |= VTERM_MOD_ALT;
    if (m & Qt::ControlModifier)
        mod |= VTERM_MOD_CTRL;
    return static_cast<VTermModifier>(mod);
}

bool blank(const VTermScreenCell &c)
{
    return c.chars[0] == 0 || c.chars[0] == static_cast<uint32_t>(-1) || c.chars[0] == ' ';
}

// The environment for the program: the shell's own, as a terminal's. The
// shell's wrapper puts its QML plugin first on the import paths, which is
// nothing a program started here should inherit; nor what the root file says
// this process is (config/Role.qml).
std::vector<std::string> childEnvironment()
{
    std::vector<std::string> env;
    for (char **e = environ; e && *e; ++e) {
        std::string entry(*e);
        const auto eq = entry.find('=');
        const std::string name = entry.substr(0, eq);
        if (name == "TERM" || name == "COLORTERM" || name == "TERM_PROGRAM" || name == "COLUMNS" || name == "LINES"
            || name == "CRITICALITY_ROLE" || name == "CRITICALITY_APP")
            continue;
        if (name == "QML_IMPORT_PATH" || name == "QML2_IMPORT_PATH") {
            std::string kept;
            size_t at = eq + 1;
            while (at <= entry.size()) {
                size_t end = entry.find(':', at);
                if (end == std::string::npos)
                    end = entry.size();
                const std::string part = entry.substr(at, end - at);
                if (!part.empty() && part.find("criticality-shell") == std::string::npos)
                    kept += (kept.empty() ? "" : ":") + part;
                at = end + 1;
            }
            if (kept.empty())
                continue;
            entry = name + "=" + kept;
        }
        env.push_back(std::move(entry));
    }
    env.emplace_back("TERM=xterm-256color");
    env.emplace_back("COLORTERM=truecolor");
    env.emplace_back("TERM_PROGRAM=criticality-shell");
    return env;
}

} // namespace

Terminal::Terminal(QQuickItem *parent) : LazyPaintedItem(parent)
{
    setAcceptedMouseButtons(Qt::LeftButton | Qt::MiddleButton | Qt::RightButton);
    setAcceptHoverEvents(true);
    setFlag(ItemIsFocusScope, false);
    setFillColor(Qt::transparent);

    m_font.setStyleHint(QFont::Monospace);
    m_font.setFixedPitch(true);
    measure();

    m_vt = vterm_new(m_rows, m_cols);
    vterm_set_utf8(m_vt, 1);
    vterm_output_set_callback(m_vt, &Terminal::onOutput, this);
    m_state = vterm_obtain_state(m_vt);
    m_screen = vterm_obtain_screen(m_vt);

    static const VTermScreenCallbacks callbacks = {
        .damage = &Terminal::onDamage,
        .moverect = nullptr,
        .movecursor = &Terminal::onMoveCursor,
        .settermprop = &Terminal::onTermProp,
        .bell = &Terminal::onBell,
        .resize = nullptr,
        .sb_pushline = &Terminal::onPushLine,
        .sb_popline = &Terminal::onPopLine,
        .sb_clear = &Terminal::onClearScrollback,
    };
    vterm_screen_set_callbacks(m_screen, &callbacks, this);
    vterm_screen_set_damage_merge(m_screen, VTERM_DAMAGE_SCROLL);
    vterm_screen_enable_altscreen(m_screen, 1);
    vterm_screen_enable_reflow(m_screen, true);
    vterm_screen_reset(m_screen, 1);
    applyColours();

    m_blink.setInterval(530);
    connect(&m_blink, &QTimer::timeout, this, [this] {
        m_blinkOn = !m_blinkOn;
        refresh();
    });
}

Terminal::~Terminal()
{
    stop();
    vterm_free(m_vt);
}

// ---- properties ----------------------------------------------------------

void Terminal::setFont(const QFont &f)
{
    if (f == m_font)
        return;
    m_font = f;
    measure();
    Q_EMIT fontChanged();
    fit();
    refresh();
}

void Terminal::measure()
{
    const QFontMetricsF fm(m_font);
    m_cw = std::max<qreal>(1, fm.horizontalAdvance(QLatin1Char('M')));
    m_ch = std::max<qreal>(1, std::ceil(fm.lineSpacing()));
    m_ascent = fm.ascent() + (m_ch - fm.height()) / 2;
}

void Terminal::setForeground(const QColor &c)
{
    if (c == m_fg)
        return;
    m_fg = c;
    applyColours();
    Q_EMIT coloursChanged();
}

void Terminal::setBackground(const QColor &c)
{
    if (c == m_bg)
        return;
    m_bg = c;
    applyColours();
    Q_EMIT coloursChanged();
}

void Terminal::setCursorColor(const QColor &c)
{
    if (c == m_cursor)
        return;
    m_cursor = c;
    refresh();
    Q_EMIT coloursChanged();
}

void Terminal::setSelectionColor(const QColor &c)
{
    if (c == m_selection)
        return;
    m_selection = c;
    refresh();
    Q_EMIT coloursChanged();
}

void Terminal::setPalette(const QVariantList &p)
{
    if (p == m_palette)
        return;
    m_palette = p;
    applyColours();
    Q_EMIT coloursChanged();
}

void Terminal::applyColours()
{
    if (!m_state)
        return;
    VTermColor fg, bg;
    vterm_color_rgb(&fg, m_fg.red(), m_fg.green(), m_fg.blue());
    vterm_color_rgb(&bg, m_bg.red(), m_bg.green(), m_bg.blue());
    vterm_state_set_default_colors(m_state, &fg, &bg);
    for (int i = 0; i < std::min<int>(16, m_palette.size()); ++i) {
        const QColor c = m_palette.at(i).value<QColor>();
        if (!c.isValid())
            continue;
        VTermColor v;
        vterm_color_rgb(&v, c.red(), c.green(), c.blue());
        vterm_state_set_palette_color(m_state, i, &v);
    }
    refresh();
}

void Terminal::setProgram(const QString &p)
{
    if (p == m_program)
        return;
    m_program = p;
    Q_EMIT programChanged();
}

void Terminal::setArguments(const QStringList &a)
{
    if (a == m_args)
        return;
    m_args = a;
    Q_EMIT argumentsChanged();
}

void Terminal::setScrollback(int lines)
{
    lines = std::clamp(lines, 0, 100000);
    if (lines == m_limit)
        return;
    m_limit = lines;
    while (static_cast<int>(m_lines.size()) > m_limit)
        m_lines.pop_front();
    setScroll(m_scroll);
    Q_EMIT scrollbackChanged();
}

// ---- the grid ------------------------------------------------------------

void Terminal::geometryChange(const QRectF &newGeometry, const QRectF &oldGeometry)
{
    LazyPaintedItem::geometryChange(newGeometry, oldGeometry);
    if (newGeometry.size() != oldGeometry.size())
        fit();
}

void Terminal::fit()
{
    if (width() <= 0 || height() <= 0)
        return;
    const int cols = std::clamp(static_cast<int>(std::floor((width() + 0.01) / m_cw)), 2, 500);
    const int rows = std::clamp(static_cast<int>(std::floor((height() + 0.01) / m_ch)), 1, 300);
    if (cols == m_cols && rows == m_rows)
        return;
    m_cols = cols;
    m_rows = rows;
    m_hasSelection = false;
    vterm_set_size(m_vt, rows, cols);
    vterm_screen_flush_damage(m_screen);
    if (m_fd >= 0) {
        struct winsize ws = {};
        ws.ws_row = rows;
        ws.ws_col = cols;
        ioctl(m_fd, TIOCSWINSZ, &ws);
    }
    setScroll(m_scroll);
    Q_EMIT sizeChanged();
    refresh();
}

void Terminal::setScroll(int lines)
{
    lines = m_altScreen ? 0 : std::clamp(lines, 0, static_cast<int>(m_lines.size()));
    if (lines == m_scroll)
        return;
    m_scroll = lines;
    Q_EMIT scrolledChanged();
    refresh();
}

void Terminal::scrollBy(int lines)
{
    setScroll(m_scroll + lines);
}

void Terminal::scrollToBottom()
{
    setScroll(0);
}

VTermScreenCell Terminal::cellAt(int line, int col) const
{
    VTermScreenCell cell;
    const int stored = static_cast<int>(m_lines.size());
    if (line >= 0 && line < stored) {
        const Row &row = m_lines[line];
        if (col < static_cast<int>(row.size()))
            return row[col];
    } else if (line >= stored && line < stored + m_rows) {
        if (vterm_screen_get_cell(m_screen, VTermPos{line - stored, col}, &cell))
            return cell;
    }
    std::memset(&cell, 0, sizeof cell);
    cell.width = 1;
    vterm_state_get_default_colors(m_state, &cell.fg, &cell.bg);
    return cell;
}

QColor Terminal::colour(VTermColor c) const
{
    vterm_screen_convert_color_to_rgb(m_screen, &c);
    return QColor(c.rgb.red, c.rgb.green, c.rgb.blue);
}

void Terminal::paint(QPainter *p)
{
    p->setRenderHint(QPainter::Antialiasing, false);
    p->setRenderHint(QPainter::TextAntialiasing, true);
    if (m_bg.alpha() > 0)
        p->fillRect(QRectF(0, 0, width(), height()), m_bg);

    QFont fonts[4] = {m_font, m_font, m_font, m_font};
    fonts[1].setBold(true);
    fonts[2].setItalic(true);
    fonts[3].setBold(true);
    fonts[3].setItalic(true);
    int current = -1;

    const int first = static_cast<int>(m_lines.size()) - m_scroll;
    VTermPos cursor = {0, 0};
    vterm_state_get_cursorpos(m_state, &cursor);
    const bool focused = hasActiveFocus();
    const bool cursorShown = m_cursorVisible && m_scroll == 0 && running();
    // snapped to whole device pixels, so neighbouring cells meet without a
    // seam at a fractional scale
    const qreal dpr = p->device() ? p->device()->devicePixelRatioF() : 1;
    const auto snap = [dpr](qreal v) { return std::round(v * dpr) / dpr; };

    for (int row = 0; row < m_rows; ++row) {
        const int line = first + row;
        const qreal y = row * m_ch;
        for (int col = 0; col < m_cols;) {
            const VTermScreenCell cell = cellAt(line, col);
            const int span = std::max<int>(1, cell.width);
            const qreal x0 = snap(col * m_cw);
            const QRectF box(x0, y, snap((col + span) * m_cw) - x0, m_ch);

            bool defaultBg = VTERM_COLOR_IS_DEFAULT_BG(&cell.bg);
            QColor fg = VTERM_COLOR_IS_DEFAULT_FG(&cell.fg) ? m_fg : colour(cell.fg);
            QColor bg = defaultBg ? m_bg : colour(cell.bg);
            if (cell.attrs.reverse) {
                std::swap(fg, bg);
                if (bg.alpha() == 0)
                    bg = m_fg;
                if (fg.alpha() == 0)
                    fg = QColor(0, 0, 0);
                defaultBg = false;
            }
            if (!defaultBg)
                p->fillRect(box, bg);
            if (m_hasSelection && isSelected(line, col))
                p->fillRect(box, m_selection);

            const bool underCursor = cursorShown && row == cursor.row && col == cursor.col;
            if (underCursor && focused && m_cursorShape == VTERM_PROP_CURSORSHAPE_BLOCK && (m_blinkOn || !m_cursorBlinks)) {
                p->fillRect(box, m_cursor);
                // what's under a block cursor is read against it
                fg = m_cursor.lightnessF() > 0.5 ? QColor(0, 0, 0) : QColor(255, 255, 255);
            }

            if (!blank(cell) && !cell.attrs.conceal) {
                int n = 0;
                while (n < VTERM_MAX_CHARS_PER_CELL && cell.chars[n])
                    ++n;
                const int want = (cell.attrs.bold ? 1 : 0) | (cell.attrs.italic ? 2 : 0);
                if (want != current) {
                    p->setFont(fonts[want]);
                    current = want;
                }
                p->setPen(fg);
                p->drawText(QPointF(x0, y + m_ascent), QString::fromUcs4(reinterpret_cast<const char32_t *>(cell.chars), n));
            }
            if (cell.attrs.underline)
                p->fillRect(QRectF(box.x(), y + m_ascent + 1, box.width(), 1), fg);
            if (cell.attrs.strike)
                p->fillRect(QRectF(box.x(), y + m_ascent * 0.68, box.width(), 1), fg);

            if (underCursor) {
                if (!focused) {
                    p->setPen(QPen(m_cursor, 1));
                    p->drawRect(box.adjusted(0.5, 0.5, -0.5, -0.5));
                } else if (m_cursorShape == VTERM_PROP_CURSORSHAPE_UNDERLINE && (m_blinkOn || !m_cursorBlinks)) {
                    p->fillRect(QRectF(box.x(), box.bottom() - 2, box.width(), 2), m_cursor);
                } else if (m_cursorShape == VTERM_PROP_CURSORSHAPE_BAR_LEFT && (m_blinkOn || !m_cursorBlinks)) {
                    p->fillRect(QRectF(box.x(), y, 2, m_ch), m_cursor);
                }
            }
            col += span;
        }
    }
}

// ---- libvterm's side -----------------------------------------------------

int Terminal::onDamage(VTermRect, void *user)
{
    static_cast<Terminal *>(user)->refresh();
    return 1;
}

int Terminal::onMoveCursor(VTermPos, VTermPos, int, void *user)
{
    static_cast<Terminal *>(user)->refresh();
    return 1;
}

int Terminal::onTermProp(VTermProp prop, VTermValue *val, void *user)
{
    auto *t = static_cast<Terminal *>(user);
    switch (prop) {
    case VTERM_PROP_TITLE:
        if (val->string.initial)
            t->m_titleBuf.clear();
        // (a title is whatever the program writes, in as many pieces as
        // it likes and with no end if it likes: a title's length is kept)
        if (t->m_titleBuf.size() < 4096)
            t->m_titleBuf.append(val->string.str,
                                 qMin(static_cast<qsizetype>(val->string.len), 4096 - t->m_titleBuf.size()));
        if (val->string.final) {
            const QString title = QString::fromUtf8(t->m_titleBuf);
            if (title != t->m_title) {
                t->m_title = title;
                Q_EMIT t->titleChanged();
            }
        }
        break;
    case VTERM_PROP_CURSORVISIBLE:
        t->m_cursorVisible = val->boolean;
        break;
    case VTERM_PROP_CURSORBLINK:
        t->m_cursorBlinks = val->boolean;
        break;
    case VTERM_PROP_CURSORSHAPE:
        t->m_cursorShape = val->number;
        break;
    case VTERM_PROP_ALTSCREEN:
        t->m_altScreen = val->boolean;
        t->m_hasSelection = false;
        t->setScroll(0);
        break;
    case VTERM_PROP_MOUSE:
        t->m_mouseMode = val->number;
        break;
    default:
        return 0;
    }
    t->refresh();
    return 1;
}

int Terminal::onBell(void *user)
{
    Q_EMIT static_cast<Terminal *>(user)->bell();
    return 1;
}

int Terminal::onPushLine(int cols, const VTermScreenCell *cells, void *user)
{
    auto *t = static_cast<Terminal *>(user);
    if (t->m_limit <= 0)
        return 0;
    // without the run of blanks at its end
    int used = cols;
    while (used > 0 && blank(cells[used - 1]) && VTERM_COLOR_IS_DEFAULT_BG(&cells[used - 1].bg))
        --used;
    t->m_lines.emplace_back(cells, cells + used);
    if (static_cast<int>(t->m_lines.size()) > t->m_limit) {
        t->m_lines.pop_front();
        // what's selected is one line nearer the start now
        t->m_anchor.ry() -= 1;
        t->m_head.ry() -= 1;
    } else if (t->m_scroll > 0) {
        // keep what's being read where it is
        t->m_scroll += 1;
        Q_EMIT t->scrolledChanged();
    }
    return 1;
}

int Terminal::onPopLine(int cols, VTermScreenCell *cells, void *user)
{
    auto *t = static_cast<Terminal *>(user);
    if (t->m_lines.empty())
        return 0;
    const Row row = std::move(t->m_lines.back());
    t->m_lines.pop_back();
    VTermScreenCell empty;
    std::memset(&empty, 0, sizeof empty);
    empty.width = 1;
    vterm_state_get_default_colors(t->m_state, &empty.fg, &empty.bg);
    for (int i = 0; i < cols; ++i)
        cells[i] = i < static_cast<int>(row.size()) ? row[i] : empty;
    if (t->m_scroll > static_cast<int>(t->m_lines.size())) {
        t->m_scroll = static_cast<int>(t->m_lines.size());
        Q_EMIT t->scrolledChanged();
    }
    return 1;
}

int Terminal::onClearScrollback(void *user)
{
    auto *t = static_cast<Terminal *>(user);
    t->m_lines.clear();
    t->m_hasSelection = false;
    t->setScroll(0);
    return 1;
}

void Terminal::onOutput(const char *bytes, size_t len, void *user)
{
    static_cast<Terminal *>(user)->write(QByteArray(bytes, static_cast<qsizetype>(len)));
}

// ---- the program ---------------------------------------------------------

void Terminal::setWorkingDirectory(const QString &d)
{
    if (d == m_workDir)
        return;
    m_workDir = d;
    Q_EMIT workingDirectoryChanged();
}

bool Terminal::idle() const
{
    return m_pid > 0 && m_fd >= 0 && tcgetpgrp(m_fd) == m_pid;
}

void Terminal::start()
{
    if (m_pid > 0)
        return;

    QByteArray shell = m_program.toLocal8Bit();
    if (shell.isEmpty())
        shell = qgetenv("SHELL");
    if (shell.isEmpty())
        shell = "/bin/sh";
    const QByteArray home = qgetenv("HOME");
    const QByteArray dir = m_workDir.toLocal8Bit();
    const QByteArray name = shell.mid(shell.lastIndexOf('/') + 1);

    // everything the child needs, made before the fork: after it, only
    // system calls
    std::vector<std::string> env = childEnvironment();
    std::vector<char *> envp;
    for (auto &e : env)
        envp.push_back(e.data());
    envp.push_back(nullptr);
    std::vector<QByteArray> args{name};
    for (const QString &a : m_args)
        args.push_back(a.toLocal8Bit());
    std::vector<char *> argv;
    for (auto &a : args)
        argv.push_back(a.data());
    argv.push_back(nullptr);

    // a new session starts on a clean screen
    vterm_screen_reset(m_screen, 1);
    applyColours();
    m_lines.clear();
    m_hasSelection = false;
    m_altScreen = false;
    m_mouseMode = VTERM_PROP_MOUSE_NONE;
    m_cursorVisible = true;
    setScroll(0);

    struct winsize ws = {};
    ws.ws_row = m_rows;
    ws.ws_col = m_cols;
    int fd = -1;
    const pid_t pid = forkpty(&fd, nullptr, nullptr, &ws);
    if (pid < 0) {
        qWarning("terminal: forkpty: %s", std::strerror(errno));
        return;
    }
    if (pid == 0) {
        close_range(3, ~0U, 0);
        for (int s = 1; s < NSIG; ++s)
            signal(s, SIG_DFL);
        sigset_t none;
        sigemptyset(&none);
        sigprocmask(SIG_SETMASK, &none, nullptr);
        // hung up if the shell dies without reaping it
        prctl(PR_SET_PDEATHSIG, SIGHUP);
        if ((dir.isEmpty() || chdir(dir.constData()) != 0) && (home.isEmpty() || chdir(home.constData()) != 0)) {
            if (chdir("/") != 0)
                _exit(126);
        }
        execve(shell.constData(), argv.data(), envp.data());
        _exit(127);
    }

    m_fd = fd;
    m_pid = pid;
    fcntl(fd, F_SETFL, fcntl(fd, F_GETFL) | O_NONBLOCK);
    fcntl(fd, F_SETFD, fcntl(fd, F_GETFD) | FD_CLOEXEC);
    m_reader = new QSocketNotifier(fd, QSocketNotifier::Read, this);
    connect(m_reader, &QSocketNotifier::activated, this, &Terminal::readable);
    m_writer = new QSocketNotifier(fd, QSocketNotifier::Write, this);
    m_writer->setEnabled(false);
    connect(m_writer, &QSocketNotifier::activated, this, &Terminal::flushPending);
    Q_EMIT runningChanged();
    refresh();
}

void Terminal::readable()
{
    char buf[32768];
    // a few bufferfuls at a time, so a program that never stops writing
    // doesn't hold the shell's own event loop
    for (int i = 0; i < 4; ++i) {
        const ssize_t n = read(m_fd, buf, sizeof buf);
        if (n > 0) {
            vterm_input_write(m_vt, buf, static_cast<size_t>(n));
            continue;
        }
        if (n < 0 && (errno == EAGAIN || errno == EINTR))
            break;
        // end of file, or EIO: the last of the program's side has closed
        vterm_screen_flush_damage(m_screen);
        finished();
        return;
    }
    vterm_screen_flush_damage(m_screen);
}

void Terminal::write(const QByteArray &bytes)
{
    if (m_fd < 0 || bytes.isEmpty())
        return;
    m_pending.append(bytes);
    flushPending();
}

void Terminal::flushPending()
{
    while (m_fd >= 0 && !m_pending.isEmpty()) {
        const ssize_t n = ::write(m_fd, m_pending.constData(), static_cast<size_t>(m_pending.size()));
        if (n > 0) {
            m_pending.remove(0, n);
            continue;
        }
        if (n < 0 && errno == EINTR)
            continue;
        if (n < 0 && errno != EAGAIN)
            m_pending.clear();
        break;
    }
    // a paste bigger than the kernel's buffer goes out as there's room,
    // but never without bound
    if (m_pending.size() > (8 << 20))
        m_pending.clear();
    if (m_writer)
        m_writer->setEnabled(!m_pending.isEmpty());
}

void Terminal::reap(int pid)
{
    // in the background: a shell that ignores the hangup must not hold the
    // event loop, and mustn't be left a zombie either
    std::thread([pid] {
        int status = 0;
        waitpid(pid, &status, 0);
    }).detach();
}

void Terminal::finished()
{
    const int pid = m_pid;
    // (not deleted outright: this may be running from the reader's signal)
    for (QSocketNotifier *n : {m_reader, m_writer}) {
        if (n) {
            n->setEnabled(false);
            n->deleteLater();
        }
    }
    m_reader = nullptr;
    m_writer = nullptr;
    if (m_fd >= 0)
        close(m_fd);
    m_fd = -1;
    m_pid = 0;
    m_pending.clear();

    int code = -1;
    if (pid > 0) {
        int status = 0;
        pid_t done = 0;
        for (int i = 0; i < 20 && done == 0; ++i) {
            done = waitpid(pid, &status, WNOHANG);
            if (done == 0)
                usleep(1000);
        }
        if (done == pid && WIFEXITED(status))
            code = WEXITSTATUS(status);
        else if (done == 0)
            reap(pid);
    }
    Q_EMIT runningChanged();
    Q_EMIT exited(code);
    refresh();
}

void Terminal::stop()
{
    if (m_pid <= 0)
        return;
    const int pid = m_pid;
    // (not deleted outright: this may be running from the reader's signal)
    for (QSocketNotifier *n : {m_reader, m_writer}) {
        if (n) {
            n->setEnabled(false);
            n->deleteLater();
        }
    }
    m_reader = nullptr;
    m_writer = nullptr;
    // closing its terminal hangs the session up; the signal says so to a
    // shell that wasn't the one holding it
    close(m_fd);
    m_fd = -1;
    m_pid = 0;
    m_pending.clear();
    kill(pid, SIGHUP);
    reap(pid);
    Q_EMIT runningChanged();
    refresh();
}

void Terminal::send(const QString &text)
{
    scrollToBottom();
    write(text.toUtf8());
}

void Terminal::paste(const QString &text)
{
    if (text.isEmpty() || m_fd < 0)
        return;
    scrollToBottom();
    QString t = text;
    t.replace(QLatin1String("\r\n"), QLatin1String("\r"));
    t.replace(QLatin1Char('\n'), QLatin1Char('\r'));
    // Control characters other than tab and return are dropped: an ESC in
    // the clipboard could end the paste brackets early (ESC[201~) and have
    // the rest run as typed, and the C1 range holds the 8-bit CSI.
    t.removeIf([](QChar c) {
        const ushort u = c.unicode();
        return (u < 0x20 && u != '\t' && u != '\r') || (u >= 0x7f && u <= 0x9f);
    });
    if (t.isEmpty())
        return;
    // (the brackets only reach a program that asked for them)
    vterm_keyboard_start_paste(m_vt);
    write(t.toUtf8());
    vterm_keyboard_end_paste(m_vt);
}

// ---- keys ----------------------------------------------------------------

void Terminal::keyPressEvent(QKeyEvent *e)
{
    const Qt::KeyboardModifiers mods = e->modifiers();
    const bool ctrl = mods & Qt::ControlModifier;
    const bool shift = mods & Qt::ShiftModifier;
    const bool alt = mods & Qt::AltModifier;
    const int key = e->key();
    e->accept();

    if (ctrl && shift && key == Qt::Key_C) {
        Q_EMIT copyRequested();
        return;
    }
    if (ctrl && shift && key == Qt::Key_V) {
        Q_EMIT pasteRequested(false);
        return;
    }
    if (shift && !ctrl && key == Qt::Key_Insert) {
        Q_EMIT pasteRequested(true);
        return;
    }
    if (shift && !ctrl && !m_altScreen && (key == Qt::Key_PageUp || key == Qt::Key_PageDown)) {
        scrollBy((key == Qt::Key_PageUp ? 1 : -1) * std::max(1, m_rows - 1));
        return;
    }
    if (m_fd < 0)
        return;

    VTermKey vk = VTERM_KEY_NONE;
    // these send a plain byte: with Shift or Ctrl libvterm would send the
    // CSI u form instead, which most shells don't read
    bool literal = false;
    switch (key) {
    case Qt::Key_Return:
    case Qt::Key_Enter: vk = VTERM_KEY_ENTER; literal = true; break;
    case Qt::Key_Tab: vk = VTERM_KEY_TAB; break;
    case Qt::Key_Backtab: vk = VTERM_KEY_TAB; break;
    case Qt::Key_Backspace: vk = VTERM_KEY_BACKSPACE; literal = true; break;
    case Qt::Key_Escape: vk = VTERM_KEY_ESCAPE; literal = true; break;
    case Qt::Key_Up: vk = VTERM_KEY_UP; break;
    case Qt::Key_Down: vk = VTERM_KEY_DOWN; break;
    case Qt::Key_Left: vk = VTERM_KEY_LEFT; break;
    case Qt::Key_Right: vk = VTERM_KEY_RIGHT; break;
    case Qt::Key_Insert: vk = VTERM_KEY_INS; break;
    case Qt::Key_Delete: vk = VTERM_KEY_DEL; break;
    case Qt::Key_Home: vk = VTERM_KEY_HOME; break;
    case Qt::Key_End: vk = VTERM_KEY_END; break;
    case Qt::Key_PageUp: vk = VTERM_KEY_PAGEUP; break;
    case Qt::Key_PageDown: vk = VTERM_KEY_PAGEDOWN; break;
    default:
        if (key >= Qt::Key_F1 && key <= Qt::Key_F12)
            vk = static_cast<VTermKey>(VTERM_KEY_FUNCTION(key - Qt::Key_F1 + 1));
        break;
    }

    QByteArray out;
    if (vk != VTERM_KEY_NONE) {
        int mod = vtMods(mods);
        if (key == Qt::Key_Backtab)
            mod |= VTERM_MOD_SHIFT;
        if (literal)
            mod &= VTERM_MOD_ALT;
        else if (vk == VTERM_KEY_TAB)
            mod &= ~VTERM_MOD_CTRL;
        if (literal && ctrl && key == Qt::Key_Backspace)
            out = QByteArray(alt ? "\x1b\x17" : "\x17"); // erase a word
        else
            vterm_keyboard_key(m_vt, vk, static_cast<VTermModifier>(mod));
    } else if (ctrl && !e->text().isEmpty() && e->text().at(0).unicode() < 0x20) {
        // Ctrl+letter and friends arrive as the control character already
        out = e->text().toUtf8();
    } else if (ctrl && key >= Qt::Key_A && key <= Qt::Key_Z) {
        out = QByteArray(1, static_cast<char>(key - Qt::Key_A + 1));
    } else if (ctrl && (key == Qt::Key_Space || key == Qt::Key_At || key == Qt::Key_2)) {
        out = QByteArray(1, '\0');
    } else if (ctrl && key >= Qt::Key_BracketLeft && key <= Qt::Key_Underscore) {
        out = QByteArray(1, static_cast<char>(key - Qt::Key_BracketLeft + 0x1b));
    } else if (ctrl && (key == Qt::Key_Question || key == Qt::Key_Slash)) {
        out = QByteArray(1, key == Qt::Key_Slash ? '\x1f' : '\x7f');
    } else if (!e->text().isEmpty()) {
        out = e->text().toUtf8();
    } else {
        return; // a modifier by itself
    }

    if (!out.isEmpty()) {
        if (alt && vk == VTERM_KEY_NONE)
            out.prepend('\x1b');
        write(out);
    }
    m_hasSelection = false;
    scrollToBottom();
    m_blinkOn = true;
    if (m_blink.isActive())
        m_blink.start();
    refresh();
}

void Terminal::focusInEvent(QFocusEvent *e)
{
    LazyPaintedItem::focusInEvent(e);
    m_blinkOn = true;
    m_blink.start();
    refresh();
}

void Terminal::focusOutEvent(QFocusEvent *e)
{
    LazyPaintedItem::focusOutEvent(e);
    m_blink.stop();
    refresh();
}

// ---- mouse ---------------------------------------------------------------

QPoint Terminal::cellUnder(const QPointF &pos) const
{
    const int col = std::clamp(static_cast<int>(std::floor(pos.x() / m_cw)), 0, m_cols - 1);
    const int row = std::clamp(static_cast<int>(std::floor(pos.y() / m_ch)), 0, m_rows - 1);
    return QPoint(col, row);
}

bool Terminal::mouseWanted(Qt::KeyboardModifiers mods) const
{
    return m_mouseMode != VTERM_PROP_MOUSE_NONE && !(mods & Qt::ShiftModifier) && m_fd >= 0;
}

bool Terminal::isSelected(int line, int col) const
{
    QPoint a = m_anchor, b = m_head;
    if (a.y() > b.y() || (a.y() == b.y() && a.x() > b.x()))
        std::swap(a, b);
    if (line < a.y() || line > b.y())
        return false;
    if (line == a.y() && col < a.x())
        return false;
    if (line == b.y() && col > b.x())
        return false;
    return true;
}

QString Terminal::selectedText() const
{
    if (!m_hasSelection)
        return QString();
    QPoint a = m_anchor, b = m_head;
    if (a.y() > b.y() || (a.y() == b.y() && a.x() > b.x()))
        std::swap(a, b);
    QStringList lines;
    for (int line = a.y(); line <= b.y(); ++line) {
        QString text;
        const int from = line == a.y() ? a.x() : 0;
        const int to = line == b.y() ? b.x() : m_cols - 1;
        for (int col = from; col <= to;) {
            const VTermScreenCell cell = cellAt(line, col);
            if (blank(cell)) {
                text += QLatin1Char(' ');
            } else {
                int n = 0;
                while (n < VTERM_MAX_CHARS_PER_CELL && cell.chars[n])
                    ++n;
                text += QString::fromUcs4(reinterpret_cast<const char32_t *>(cell.chars), n);
            }
            col += std::max<int>(1, cell.width);
        }
        while (text.endsWith(QLatin1Char(' ')))
            text.chop(1);
        lines << text;
    }
    return lines.join(QLatin1Char('\n'));
}

void Terminal::clearSelection()
{
    if (!m_hasSelection)
        return;
    m_hasSelection = false;
    refresh();
}

void Terminal::mousePressEvent(QMouseEvent *e)
{
    forceActiveFocus(Qt::MouseFocusReason);
    Q_EMIT pressed();
    e->accept();
    const QPoint at = cellUnder(e->position());
    if (mouseWanted(e->modifiers())) {
        const int button = e->button() == Qt::LeftButton ? 1 : e->button() == Qt::MiddleButton ? 2 : 3;
        vterm_mouse_move(m_vt, at.y(), at.x(), vtMods(e->modifiers()));
        vterm_mouse_button(m_vt, button, true, vtMods(e->modifiers()));
        return;
    }
    if (e->button() == Qt::MiddleButton) {
        Q_EMIT pasteRequested(true);
        return;
    }
    if (e->button() != Qt::LeftButton)
        return;
    m_anchor = m_head = QPoint(at.x(), static_cast<int>(m_lines.size()) - m_scroll + at.y());
    m_selecting = true;
    m_hasSelection = false;
    refresh();
}

void Terminal::mouseMoveEvent(QMouseEvent *e)
{
    e->accept();
    const QPoint at = cellUnder(e->position());
    if (!m_selecting) {
        if (mouseWanted(e->modifiers()))
            vterm_mouse_move(m_vt, at.y(), at.x(), vtMods(e->modifiers()));
        return;
    }
    const QPoint head(at.x(), static_cast<int>(m_lines.size()) - m_scroll + at.y());
    if (head == m_head)
        return;
    m_head = head;
    m_hasSelection = m_head != m_anchor;
    refresh();
}

void Terminal::mouseReleaseEvent(QMouseEvent *e)
{
    e->accept();
    if (m_selecting) {
        m_selecting = false;
        if (m_hasSelection)
            Q_EMIT selected(selectedText());
        return;
    }
    if (mouseWanted(e->modifiers())) {
        const int button = e->button() == Qt::LeftButton ? 1 : e->button() == Qt::MiddleButton ? 2 : 3;
        vterm_mouse_button(m_vt, button, false, vtMods(e->modifiers()));
    }
}

void Terminal::mouseDoubleClickEvent(QMouseEvent *e)
{
    e->accept();
    if (e->button() != Qt::LeftButton || mouseWanted(e->modifiers()))
        return;
    // the word under the pointer
    const QPoint at = cellUnder(e->position());
    const int line = static_cast<int>(m_lines.size()) - m_scroll + at.y();
    if (blank(cellAt(line, at.x())))
        return;
    int from = at.x(), to = at.x();
    while (from > 0 && !blank(cellAt(line, from - 1)))
        --from;
    while (to < m_cols - 1 && !blank(cellAt(line, to + 1)))
        ++to;
    m_anchor = QPoint(from, line);
    m_head = QPoint(to, line);
    m_hasSelection = true;
    m_selecting = false;
    refresh();
    Q_EMIT selected(selectedText());
}

void Terminal::hoverMoveEvent(QHoverEvent *e)
{
    if (m_mouseMode == VTERM_PROP_MOUSE_MOVE && mouseWanted(e->modifiers())) {
        const QPoint at = cellUnder(e->position());
        vterm_mouse_move(m_vt, at.y(), at.x(), vtMods(e->modifiers()));
    }
    // (only looked at: an accepted one goes no further, and a HoverHandler
    // on what the screen is in would never hear of the pointer)
    e->ignore();
}

void Terminal::wheelEvent(QWheelEvent *e)
{
    // sideways scrolling is the dashboard's (it turns the page)
    if (std::abs(e->angleDelta().x()) > std::abs(e->angleDelta().y())) {
        e->ignore();
        return;
    }
    e->accept();
    m_wheel += e->angleDelta().y() / 120.0 * 3;
    const int lines = static_cast<int>(m_wheel);
    if (lines == 0)
        return;
    m_wheel -= lines;
    if (mouseWanted(e->modifiers())) {
        const QPoint at = cellUnder(e->position());
        vterm_mouse_move(m_vt, at.y(), at.x(), vtMods(e->modifiers()));
        for (int i = 0; i < std::abs(lines); ++i)
            vterm_mouse_button(m_vt, lines > 0 ? 4 : 5, true, vtMods(e->modifiers()));
    } else if (m_altScreen && m_fd >= 0) {
        // a pager has no scrollback of ours to run through: arrow keys
        for (int i = 0; i < std::abs(lines); ++i)
            vterm_keyboard_key(m_vt, lines > 0 ? VTERM_KEY_UP : VTERM_KEY_DOWN, VTERM_MOD_NONE);
    } else {
        scrollBy(lines);
    }
}
