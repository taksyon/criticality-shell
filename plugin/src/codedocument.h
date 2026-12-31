// plugin/src/codedocument.h
// SPDX-License-Identifier: GPL-3.0-only
#pragma once

#include <QByteArray>
#include <QColor>
#include <QHash>
#include <QDateTime>
#include <QFileSystemWatcher>
#include <QList>
#include <QObject>
#include <QPair>
#include <QPointer>
#include <QQuickTextDocument>
#include <QRegularExpression>
#include <QString>
#include <QTimer>
#include <QVariantList>
#include <QVariantMap>
#include <QtQml/qqmlregistration.h>
#include <KSyntaxHighlighting/Definition>

class CodeHighlighter;
class QTextDocument;

// One buffer of the text editor: the file behind a QML TextEdit.
//
// Attach it to the TextEdit's document (textDocument: edit.textDocument) and
// load() a file. The TextEdit keeps doing the typing, selection, input
// methods and undo; this does what a TextEdit can't:
//
// - File IO. UTF-8 (a BOM is kept) or Latin-1 text, CRLF folded to \n on load
//   and written back on save, so an untouched file saves byte for byte. Saves
//   are atomic (QSaveFile), go to a symlink's target and keep its mode. Big
//   and binary files are refused (status "refused", error says why); a target
//   that can't be written (a Home Manager link into the store) is readOnly.
// - The file on disk. A watcher on the file and its folder: when it changes
//   under an unmodified buffer the buffer reloads in place (undoably), under
//   a modified one changedOnDisk is set; missing when it goes away. Its own
//   saves don't count.
// - Recovery copies. While modified, the text goes to backupDir two seconds
//   after the last change, or as the process is told to go; load() offers
//   the copy (recovered, and the buffer modified), with changedOnDisk set
//   as well where the file is no longer the one those edits were made in.
//   Saving or going back to the saved text removes it, and nothing else.
// - Syntax colours (CodeHighlighter: KSyntaxHighlighting, coloured by
//   styles), and the marks CodeMarks draws: diagnostics (squiggles) and find
//   matches (boxes), in the styles' "error" ... "match" colours.
// - Editing helpers for the keys: auto-indent, indent/outdent, backspace to
//   the tab stop, line comments, LSP edits and whole-text replacements
//   (formatters) that keep the cursor. Each is one undo step on the
//   TextEdit's own stack; each returns where the cursor (or selection)
//   should go.
// - Find and replace over the whole text, with regex captures (\1).
// - A second view of a file (the split showing one file in both panes): set
//   original to the file's own CodeDocument. Its TextEdit keeps its own
//   cursor, selection and scroll; the text is the original's, carried over
//   both ways (only the span that changed), and each typed change goes onto
//   the original's undo stack (a run of typing merged into one step, as in
//   the original's own TextEdit), so undo() and redo() here work that one
//   history. The file itself (saving, the disk, recovery copies, the
//   modified flag, readOnly) is the original's: those calls and properties
//   go to it, and load(), create() and moved() refuse.
//
// Lines and columns are 0-based, columns in UTF-16 units (a TextEdit's
// positions, and the LSP's default).
class CodeDocument : public QObject
{
    Q_OBJECT
    QML_ELEMENT

    Q_PROPERTY(QQuickTextDocument *textDocument READ textDocument WRITE setTextDocument NOTIFY textDocumentChanged)
    // the file's own CodeDocument, when this is a second view of it
    Q_PROPERTY(CodeDocument *original READ original WRITE setOriginal NOTIFY originalChanged)

    Q_PROPERTY(QString path READ path NOTIFY pathChanged)
    Q_PROPERTY(QString name READ name NOTIFY pathChanged)
    Q_PROPERTY(QString directory READ directory NOTIFY pathChanged)
    // "empty" (nothing loaded), "ready", "refused"
    Q_PROPERTY(QString status READ status NOTIFY statusChanged)
    // why: "", "large", "binary", "unreadable", "missing"
    Q_PROPERTY(QString error READ error NOTIFY statusChanged)
    Q_PROPERTY(bool modified READ modified NOTIFY modifiedChanged)
    Q_PROPERTY(bool readOnly READ readOnly NOTIFY readOnlyChanged)
    Q_PROPERTY(bool changedOnDisk READ changedOnDisk NOTIFY changedOnDiskChanged)
    Q_PROPERTY(bool missing READ missing NOTIFY missingChanged)
    Q_PROPERTY(bool recovered READ recovered NOTIFY recoveredChanged)

    // the syntax definition's name ("C++") and the LSP's id ("cpp")
    Q_PROPERTY(QString language READ language NOTIFY languageChanged)
    Q_PROPERTY(QString languageId READ languageId NOTIFY languageChanged)
    Q_PROPERTY(QString commentMarker READ commentMarker NOTIFY languageChanged)
    // colours are on: a definition, highlight, and not too big
    Q_PROPERTY(bool highlighting READ highlighting NOTIFY highlightingChanged)
    Q_PROPERTY(bool highlight READ highlight WRITE setHighlight NOTIFY highlightChanged)
    // Colours are still on their way: a long text is coloured in slices
    // between frames (codehighlighter.h), what is in view first.
    Q_PROPERTY(bool colouring READ colouring NOTIFY colouringChanged)
    // What of the text is on show, in the text's own pixels from its top:
    // the part coloured first.
    Q_PROPERTY(qreal viewTop READ viewTop WRITE setViewTop NOTIFY viewChanged)
    Q_PROPERTY(qreal viewHeight READ viewHeight WRITE setViewHeight NOTIFY viewChanged)
    // TextStyle name -> colour or {colour, bold, italic}; and the marks'
    // colours "error", "warning", "info", "hint", "match"
    Q_PROPERTY(QVariantMap styles READ styles WRITE setStyles NOTIFY stylesChanged)

    Q_PROPERTY(int tabWidth READ tabWidth WRITE setTabWidth NOTIFY indentChanged)
    Q_PROPERTY(bool insertSpaces READ insertSpaces WRITE setInsertSpaces NOTIFY indentChanged)
    Q_PROPERTY(bool detectIndent READ detectIndent WRITE setDetectIndent NOTIFY indentChanged)
    // what one level of indentation is here: "\t" or some spaces
    Q_PROPERTY(QString indentUnit READ indentUnit NOTIFY indentChanged)

    // "LF" or "CRLF"; a UTF-8 byte order mark; "UTF-8" or "Latin-1"
    Q_PROPERTY(QString lineEnding READ lineEnding NOTIFY formatChanged)
    Q_PROPERTY(bool bom READ bom NOTIFY formatChanged)
    Q_PROPERTY(QString encoding READ encoding NOTIFY formatChanged)
    Q_PROPERTY(int lineCount READ lineCount NOTIFY lineCountChanged)
    // Some screenful of it holds far more letters than code does (a
    // minified file, a log of JSON): drawn from outlines, at about 37 KB a
    // letter, that is gigabytes, and past 2 GB Qt crashes.
    Q_PROPERTY(bool dense READ dense NOTIFY denseChanged)
    // goes up on every change to the text
    Q_PROPERTY(int revision READ revision NOTIFY revisionChanged)

    // refuse files bigger than this (0: no limit)
    Q_PROPERTY(qint64 maxBytes READ maxBytes WRITE setMaxBytes NOTIFY limitsChanged)
    // no colours for files bigger than this
    Q_PROPERTY(qint64 highlightBytes READ highlightBytes WRITE setHighlightBytes NOTIFY limitsChanged)
    // where recovery copies go; "" keeps none
    Q_PROPERTY(QString backupDir READ backupDir WRITE setBackupDir NOTIFY backupDirChanged)

    // [{line, column, endLine, endColumn, severity 1..4, message}]
    Q_PROPERTY(QVariantList diagnostics READ diagnostics WRITE setDiagnostics NOTIFY diagnosticsChanged)

    // find: how many matches (drawn up to 10 000), which one findNext()
    // last landed on (-1 none), and why a pattern doesn't compile
    Q_PROPERTY(int matchCount READ matchCount NOTIFY matchesChanged)
    Q_PROPERTY(int matchIndex READ matchIndex NOTIFY matchesChanged)
    Q_PROPERTY(QString findError READ findError NOTIFY matchesChanged)

public:
    // where the recovery copy of `path` is, in `dir`, whether there is one
    // or not ("": none is kept)
    static QString copyOf(const QString &dir, const QString &path);

    // a diagnostic, for CodeMarks and CodeGutter
    struct Fault
    {
        int line = 0;
        int column = 0;
        int endLine = 0;
        int endColumn = 0;
        int severity = 1; // 1 error, 2 warning, 3 info, 4 hint
    };

    explicit CodeDocument(QObject *parent = nullptr);
    ~CodeDocument() override;

    QQuickTextDocument *textDocument() const { return m_quick; }
    void setTextDocument(QQuickTextDocument *d);
    // the attached document (null until attached)
    QTextDocument *document() const { return m_doc; }
    CodeDocument *original() const { return m_original; }
    void setOriginal(CodeDocument *o);

    QString path() const { return m_path; }
    QString name() const;
    QString directory() const;
    QString status() const { return m_original ? m_original->status() : m_status; }
    QString error() const { return m_original ? m_original->error() : m_error; }
    bool modified() const;
    bool readOnly() const { return m_original ? m_original->readOnly() : m_readOnly; }
    bool changedOnDisk() const { return m_original ? m_original->changedOnDisk() : m_changedOnDisk; }
    bool missing() const { return m_original ? m_original->missing() : m_missing; }
    bool recovered() const { return m_original ? m_original->recovered() : m_recovered; }
    QString language() const { return m_definition.isValid() ? m_definition.name() : QString(); }
    QString languageId() const;
    QString commentMarker() const;
    bool highlighting() const { return m_highlighting; }
    bool colouring() const;
    qreal viewTop() const { return m_viewTop; }
    void setViewTop(qreal v);
    qreal viewHeight() const { return m_viewHeight; }
    void setViewHeight(qreal v);
    bool highlight() const { return m_highlight; }
    void setHighlight(bool v);
    QVariantMap styles() const;
    void setStyles(const QVariantMap &v);
    int tabWidth() const { return m_tabWidth; }
    void setTabWidth(int v);
    bool insertSpaces() const { return m_insertSpaces; }
    void setInsertSpaces(bool v);
    bool detectIndent() const { return m_detectIndent; }
    void setDetectIndent(bool v);
    QString indentUnit() const { return m_indentUnit; }
    QString lineEnding() const
    {
        if (m_original)
            return m_original->lineEnding();
        return m_crlf ? QStringLiteral("CRLF") : QStringLiteral("LF");
    }
    bool bom() const { return m_original ? m_original->bom() : m_bom; }
    QString encoding() const
    {
        if (m_original)
            return m_original->encoding();
        return m_latin1 ? QStringLiteral("Latin-1") : QStringLiteral("UTF-8");
    }
    int lineCount() const;
    bool dense() const { return m_dense; }
    int revision() const { return m_revision; }
    qint64 maxBytes() const { return m_maxBytes; }
    void setMaxBytes(qint64 v);
    qint64 highlightBytes() const { return m_highlightBytes; }
    void setHighlightBytes(qint64 v);
    QString backupDir() const { return m_backupDir; }
    void setBackupDir(const QString &v);
    QVariantList diagnostics() const { return m_diagnostics; }
    void setDiagnostics(const QVariantList &v);
    int matchCount() const { return m_matchTotal; }
    int matchIndex() const { return m_matchIndex; }
    QString findError() const { return m_findError; }

    // the worst diagnostic severity on a line (1 error .. 4 hint), 0 none
    Q_INVOKABLE int faultAt(int line) const;
    // for CodeMarks: the faults, which of them touch a line, the find
    // matches drawn ([start, end) positions, sorted), and the marks'
    // colours from styles ("error", "match", ...)
    const QList<Fault> &faults() const { return m_faults; }
    QList<int> faultsOn(int line) const;
    const QList<QPair<int, int>> &matches() const { return m_matches; }
    QColor markColour(const QString &name) const { return m_markColours.value(name); }
    // what the highlighter laid on a line, for checks and tests:
    // [{start, length, colour, background, underline ("" "single" "wave"),
    //   underlineColour, bold}]
    Q_INVOKABLE QVariantList formatsOf(int line) const;
    // For the checks. The colours of the whole text as one word (two texts
    // coloured alike give the same one); the text coloured again, in slices
    // or all at once the way it was before there were slices; and how long
    // the colouring held the thread: {longestMs, totalMs, goes}.
    Q_INVOKABLE QString coloursDigest() const;
    Q_INVOKABLE void recolour(bool atOnce);
    Q_INVOKABLE QVariantMap colourTimes() const;

    // file IO
    Q_INVOKABLE bool load(const QString &path);
    Q_INVOKABLE bool reload();
    Q_INVOKABLE bool save();
    Q_INVOKABLE bool saveAs(const QString &path, bool overwrite = false);
    // the disk copy changed under edits: keep these (the next save wins)
    Q_INVOKABLE void keepMine();
    // the recovery copy that is due in the next two seconds, now
    Q_INVOKABLE void settle();
    // drop the recovery copy; a recovered buffer goes back to the file
    Q_INVOKABLE void discardRecovery();
    // keep the recovered text (the prompt is answered; still modified)
    Q_INVOKABLE void keepRecovered();
    // a new file at path, not on disk yet (status "empty"): the first save
    // makes it. Its recovery copy comes back if one was left. False when
    // the path is taken.
    Q_INVOKABLE bool create(const QString &path);
    // the file was moved or renamed to path: the buffer follows it, its
    // text, edits and undo kept (the disk copy is compared, as after a
    // change). False when nothing is at path.
    Q_INVOKABLE bool moved(const QString &path);

    // editing helpers: each one undo step, returning the cursor or {start, end}
    // Enter: replaces [start, end), then a line break with the line's
    // indentation (one level more after an opener, and a closer right after
    // the cursor goes to its own line)
    Q_INVOKABLE int newline(int start, int end = -1);
    // Tab / Shift+Tab: whole lines when the selection spans lines (or out),
    // else the selection becomes indentation to the next tab stop
    Q_INVOKABLE QVariantMap indent(int start, int end, bool out);
    // Backspace in leading spaces: back to the previous tab stop; -1 when it
    // doesn't apply (let the TextEdit delete one character)
    Q_INVOKABLE int smartBackspace(int pos);
    Q_INVOKABLE QVariantMap toggleComment(int start, int end);
    // the identifier at or just before pos: {start, end, text}
    Q_INVOKABLE QVariantMap wordAt(int pos) const;
    Q_INVOKABLE int positionOf(int line, int column) const;
    Q_INVOKABLE QVariantMap lineColumn(int pos) const;
    // the line's text range, its line break left out: {start, end}
    Q_INVOKABLE QVariantMap lineSpan(int line) const;

    // find and replace
    Q_INVOKABLE void setFind(const QString &pattern, bool caseSensitive, bool regex, bool word);
    // the next match at or after from (backward: the last one before),
    // wrapping round: {start, end}, or {} when there is none
    Q_INVOKABLE QVariantMap findNext(int from, bool backward = false);
    // replaces [start, end) when it is a match; returns the next match
    Q_INVOKABLE QVariantMap replaceOne(int start, int end, const QString &with);
    Q_INVOKABLE int replaceAll(const QString &with);

    // LSP TextEdits [{line, column, endLine, endColumn, text}] against the
    // current text: {cursor}
    Q_INVOKABLE QVariantMap applyEdits(const QVariantList &edits, int cursor);
    // the whole text replaced (a formatter's output), changing only the
    // lines that differ; returns the cursor, kept on its line and token
    Q_INVOKABLE int replaceText(const QString &text, int cursor);
    Q_INVOKABLE QString text() const;
    // [start, end) replaced by text, one undo step (the vim keys' edits);
    // returns the position after what went in
    Q_INVOKABLE int replaceRange(int start, int end, const QString &text);
    // how many steps the undo stack holds, back and forward: the vim keys
    // undo a whole change (an operator and what was typed after it) by
    // going back to the count it started at
    Q_INVOKABLE int undoSteps() const;
    Q_INVOKABLE int redoSteps() const;
    // a step back (or forward) on the undo stack, the original's for a
    // second view: where the cursor goes, -1 when there was none
    Q_INVOKABLE int undo();
    Q_INVOKABLE int redo();

Q_SIGNALS:
    void textDocumentChanged();
    void originalChanged();
    void pathChanged();
    void statusChanged();
    void modifiedChanged();
    void readOnlyChanged();
    void changedOnDiskChanged();
    void missingChanged();
    void recoveredChanged();
    void languageChanged();
    void highlightingChanged();
    void colouringChanged();
    void viewChanged();
    void highlightChanged();
    void stylesChanged();
    void indentChanged();
    void formatChanged();
    void lineCountChanged();
    void denseChanged();
    void revisionChanged();
    void limitsChanged();
    void backupDirChanged();
    void diagnosticsChanged();
    void matchesChanged();

    void saved(const QString &path);
    // something went wrong, in words for a toast
    void failed(const QString &message);
    // the text was replaced from the file (reload(), or a change on disk)
    void reloaded();
    // the text changed (QTextDocument's, without format-only changes)
    void contentsChange(int position, int removed, int added);
    // faults, matches or their colours changed
    void marksChanged();

private:
    struct Stamp
    {
        qint64 size = -1;
        QDateTime modified;
        QByteArray hash;
    };
    struct Decoded
    {
        QString text;
        bool bom = false;
        bool crlf = false;
        bool latin1 = false;
        QString error;
    };

    Decoded decode(const QByteArray &bytes) const;
    QByteArray encode();
    Stamp stampOf(const QByteArray &bytes) const;
    // `inPlace`: where no file can be made beside it, written straight onto
    bool writeTo(const QString &path, bool inPlace);
    void refuse(const QString &why);
    void setStatus(const QString &status, const QString &error);
    void setReadOnly(bool v);
    void setChangedOnDisk(bool v);
    void setMissing(bool v);
    void setRecovered(bool v);
    void updateLanguage(qint64 size);
    void updateHighlighting(qint64 size);
    void tellView();
    void detectIndentation();
    void watch();
    void checkDisk();
    void reloadFrom(const QByteArray &bytes);
    void onContentsChange(int position, int removed, int added);
    void weigh();
    // a second view: the original's text in, and its changes after
    void attachOriginal();
    void followOriginal(int position, int removed, int added);
    void copyLanguage();

    QString backupPath() const;
    QString backupPathFor(const QString &path) const;
    bool tooBig(qint64 size) const;
    void flagTooBig();
    bool diskDiffers();
    void writeBackup();
    void removeBackup();
    // the copy's text; `behind`: `file` is not what its edits are edits of
    bool readBackup(const Stamp *file, QString *text, bool *behind) const;

    void recomputeMatches();
    void updateMatchIndex();
    QString expand(const QString &with, const QRegularExpressionMatch &m) const;
    // both ends of a selection, followed through edits
    QVariantMap span(int start, int end) const;
    int unitWidth() const;
    void applyLines(const QString &text, int cursor, int *newCursor);

    QPointer<QQuickTextDocument> m_quick;
    QPointer<QTextDocument> m_doc;
    QPointer<CodeDocument> m_original;
    // a change is being carried in from the original, or out to it
    bool m_syncing = false;
    bool m_forwarding = false;
    // inside one of this class's own edit blocks (replaceRange, indent...):
    // a second view carries such a change to the original as one step
    bool m_ownEdit = false;
    // a second view's own undo stack is emptied after each change: the
    // history is the original's
    QTimer m_dropUndo;
    QPointer<CodeHighlighter> m_hl;
    QVariantMap m_styles;

    QString m_path;
    QString m_status = QStringLiteral("empty");
    QString m_error;
    bool m_readOnly = false;
    bool m_changedOnDisk = false;
    bool m_missing = false;
    bool m_recovered = false;
    bool m_loading = false;
    // text load()ed before a document was attached
    QString m_pending;
    bool m_hasPending = false;
    KSyntaxHighlighting::Definition m_definition;
    bool m_highlight = true;
    bool m_highlighting = false;
    qreal m_viewTop = 0;
    qreal m_viewHeight = 0;
    int m_tabWidth = 4;
    bool m_insertSpaces = true;
    bool m_detectIndent = true;
    QString m_indentUnit = QStringLiteral("    ");
    bool m_crlf = false;
    bool m_bom = false;
    bool m_latin1 = false;
    int m_revision = 0;
    int m_seenRevision = -1;
    qint64 m_maxBytes = 4 * 1024 * 1024;
    qint64 m_highlightBytes = 1024 * 1024;
    qint64 m_size = 0;
    QString m_backupDir;
    QVariantList m_diagnostics;
    QList<Fault> m_faults;
    QHash<int, QList<int>> m_faultLines; // line -> indexes into m_faults
    QHash<QString, QColor> m_markColours;

    Stamp m_stamp;
    // the hash of what the file held that the edits here are edits of: the
    // stamp's, but for a recovered copy of an older one (none then: it is
    // behind whatever the file holds)
    QByteArray m_base;
    QFileSystemWatcher m_watcher;
    QTimer m_diskTimer;
    QTimer m_backupTimer;

    QRegularExpression m_find;
    bool m_findRegex = false;
    QTimer m_findTimer;
    QTimer m_weighTimer;
    bool m_dense = false;
    QList<QPair<int, int>> m_matches;
    int m_matchTotal = 0;
    int m_matchIndex = -1;
    int m_matchAt = -1; // start of the match findNext() last returned
    QString m_findError;
};
