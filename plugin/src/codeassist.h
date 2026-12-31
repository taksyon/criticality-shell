// plugin/src/codeassist.h
// SPDX-License-Identifier: GPL-3.0-only
#pragma once

#include <QJsonArray>
#include <QJsonObject>
#include <QList>
#include <QObject>
#include <QPointer>
#include <QString>
#include <QTimer>
#include <QVariantList>
#include <QVariantMap>
#include <QtQml/qqmlregistration.h>

#include "codedocument.h"
#include "formatter.h"
#include "languageclient.h"

class CodeHover;
class CodeWithin;

// One editor buffer's link to its language server and formatter.
//
// Give it the buffer's CodeDocument and the client LanguagePool picked for
// it (`pool.revision, pool.clientFor(doc.languageId, doc.path)`), and the
// formatter command for its language (pool.formatterFor). It holds the client
// while it uses it, so the pool keeps the server running.
//
// The server sees the buffer as open (didOpen) once both are ready, and every
// change as the full text 150 ms after the last edit (any request first sends
// what is pending), each save (didSave), and the end (didClose: on a new
// client or path, or when this goes). Files larger than the document's
// highlightBytes are never sent.
//
// Its diagnostics are kept sorted by line, counted, and handed to the
// document, which draws them. What a compiler says after it has lost its
// footing is left out: clang's "too many errors emitted, stopping now"
// (which it pins to line 1), and, when a header was not found, every other
// error of the file (they follow from the missing header: unknown types
// down the whole file). `hidden` counts those and hiddenWhy names the first
// missing header. complete(), hover() and definition() answer
// with signals, hover() also from the shell's own docs and once the server is
// ready for it (codehover.h), and hoverWithin() for a word on its card
// (codewithin.h); a newer request of the same kind cancels the older one, and a
// completion or hover answer that arrives after the text has changed is
// dropped (stale(kind) says so). format() uses the server when it can format
// and falls back to the formatter command when it can't or answers with an
// error (nil without its formatting setting); either way the result goes in
// as one undo step with the cursor kept on its token. A format given a
// budget (the one before a save) is given up when that runs out, whoever
// was at it: formatted(false, ...) and the text as it was.
class CodeAssist : public QObject
{
    Q_OBJECT
    QML_ELEMENT

    Q_PROPERTY(CodeDocument *document READ document WRITE setDocument NOTIFY documentChanged)
    Q_PROPERTY(LanguageClient *client READ client WRITE setClient NOTIFY clientChanged)
    // the formatter command template for this language ("" none)
    Q_PROPERTY(QString formatter READ formatter WRITE setFormatter NOTIFY formatterChanged)
    // ms a format may take (the server's answer, or the formatter's run)
    Q_PROPERTY(int formatTimeout READ formatTimeout WRITE setFormatTimeout NOTIFY formatTimeoutChanged)
    // the buffer is open on a ready server
    Q_PROPERTY(bool connected READ connected NOTIFY connectedChanged)
    // [{line, column, endLine, endColumn, severity, message, source, code}],
    // sorted by position
    Q_PROPERTY(QVariantList diagnostics READ diagnostics NOTIFY diagnosticsChanged)
    Q_PROPERTY(int errors READ errors NOTIFY diagnosticsChanged)
    Q_PROPERTY(int warnings READ warnings NOTIFY diagnosticsChanged)
    // errors left out as the fallout of a missing header, and that header's
    // fault ("'QtCore/qprocess.h' file not found"; "" when none are hidden)
    Q_PROPERTY(int hidden READ hidden NOTIFY diagnosticsChanged)
    Q_PROPERTY(QString hiddenWhy READ hiddenWhy NOTIFY diagnosticsChanged)
    // there is something to format with: a server that formats, or an
    // installed formatter
    Q_PROPERTY(bool canFormat READ canFormat NOTIFY canFormatChanged)
    Q_PROPERTY(bool formatting READ formatting NOTIFY formattingChanged)
    // the shell's own docs for hover(): the folder of the tables
    // (assets/docs; "" none), and the script Python's own come through
    // (modules/editor/python_docs.py)
    Q_PROPERTY(QString docsFolder READ docsFolder WRITE setDocsFolder NOTIFY docsChanged)
    Q_PROPERTY(QString pythonHelper READ pythonHelper WRITE setPythonHelper NOTIFY docsChanged)

public:
    explicit CodeAssist(QObject *parent = nullptr);
    ~CodeAssist() override;

    CodeDocument *document() const { return m_document; }
    void setDocument(CodeDocument *d);
    LanguageClient *client() const { return m_client; }
    void setClient(LanguageClient *c);
    QString formatter() const { return m_formatterCommand; }
    void setFormatter(const QString &v);
    int formatTimeout() const { return m_formatter.timeout(); }
    void setFormatTimeout(int v);
    bool connected() const { return m_open; }
    QVariantList diagnostics() const { return m_diagnostics; }
    int errors() const { return m_errors; }
    int warnings() const { return m_warnings; }
    int hidden() const { return m_hidden; }
    QString hiddenWhy() const { return m_hiddenWhy; }
    bool canFormat() const;
    bool formatting() const { return m_formatting; }
    QString docsFolder() const { return m_docsFolder; }
    void setDocsFolder(const QString &v);
    QString pythonHelper() const { return m_pythonHelper; }
    void setPythonHelper(const QString &v);

    // completions(pos, items, incomplete); items: [{label, detail, kind,
    // insertText, filterText, sortText, documentation, edit: {line, column,
    // endLine, endColumn, text} or null, extraEdits: [...]}], sorted
    Q_INVOKABLE void complete(int pos);
    // hovered(pos, answer); its text "" when there is nothing. It works
    // without a server, from the shell's own docs, and may answer more
    // than once: `waits` says what is still waited for
    // ("rust-analyzer: Indexing"), "" with the last one. `keyed`: at the
    // cursor, where the word ending there counts
    Q_INVOKABLE void hover(int pos, bool keyed = false);
    // located(path, line, column), places(list) when there are several, or
    // notFound(). Nothing is started for a file named in an answer: its
    // line is read, no more
    Q_INVOKABLE void definition(int pos);
    // formatted(ok, message, cursor): cursor is where the cursor at
    // `cursor` went (-1 when nothing changed hands). With a budget (ms) it
    // is given up after that long; one already going takes the budget on
    Q_INVOKABLE void format(int cursor = -1, int budget = 0);
    // the text is small enough to format unasked (within the document's
    // highlightBytes, as for the server)
    Q_INVOKABLE bool formatsUnasked() const;
    // puts a completion item in at pos (its edit, stretched over what was
    // typed since; else over the word before pos): the new cursor
    Q_INVOKABLE int accept(const QVariantMap &item, int pos);
    // forget a completion or hover asked for (the popup closed)
    Q_INVOKABLE void cancel();
    // the hover alone, and what was asked of the words on its card
    Q_INVOKABLE void cancelHover();
    // what a word on a hover card is (codewithin.h, which says what `word`
    // holds): hoveredWithin(ticket, answer), as hovered(). A newer one takes
    // the older one's place
    Q_INVOKABLE void hoverWithin(int ticket, const QVariantMap &word);
    // the one asked for last, no longer wanted
    Q_INVOKABLE void cancelWithin();
    // For the checks: what the hover card makes of a language server's
    // answer in Markdown, in a language (hovertidy.h).
    Q_INVOKABLE QString tidiedHover(const QString &text, const QString &languageId) const;
    // a character typed here opens completion (the server's trigger
    // characters)
    Q_INVOKABLE bool triggers(const QString &typed) const;

Q_SIGNALS:
    void documentChanged();
    void clientChanged();
    void formatterChanged();
    void formatTimeoutChanged();
    void connectedChanged();
    void diagnosticsChanged();
    void canFormatChanged();
    void formattingChanged();

    void completions(int pos, const QVariantList &items, bool incomplete);
    void docsChanged();
    // {text, markdown, source (where the words are from, for small print),
    // waits, word (the place is a name in the code, not in a comment, a
    // string or between words), about (what hoverWithin() is told of the
    // card)}
    void hovered(int pos, const QVariantMap &answer);
    void hoveredWithin(int ticket, const QVariantMap &answer);
    void located(const QString &path, int line, int column);
    // [{path, line, column, text (the line, trimmed)}], in the server's order
    void places(const QVariantList &list);
    void notFound();
    void formatted(bool ok, const QString &message, int cursor);
    // a format's text is about to go in (the view notes where it stands)
    void replacing();
    // an answer came too late to use ("completion", "hover")
    void stale(const QString &kind);

private:
    friend class CodeHover;
    friend class CodeWithin;

    // the buffers there are, and the one that has a file open on a server
    static QList<CodeAssist *> &everyAssist();
    static CodeAssist *openOn(const LanguageClient *client, const QString &path);

    bool ready() const;
    // the formatter may run in the file's folder (FolderTrust)
    bool formatterTrusted() const;
    bool wanted() const;
    void sync();
    void openNow();
    void closeNow();
    void onChanged();
    void flushChange();
    void onSaved();
    void onDiagnostics(const QString &path, const QVariantList &list);
    void setDiagnostics(const QVariantList &list);
    void clearDiagnostics();
    void onClientGone();
    QJsonObject position(int pos) const;
    QJsonObject textDocumentId() const;
    void formatExternal(int revision, int cursor, const QString &why);
    void formatDone(bool ok, const QString &message, int cursor);
    QString applyToText(const QJsonArray &edits) const;

    static QVariantList toItems(const QJsonValue &result, bool *incomplete);
    static QVariantMap toEdit(const QJsonObject &edit);
    static QString hoverText(const QJsonValue &contents, bool *markdown);

    QPointer<CodeDocument> m_document;
    QPointer<LanguageClient> m_client;
    QString m_formatterCommand;
    bool m_formatterInstalled = false;
    Formatter m_formatter;

    bool m_open = false;
    QString m_uri;
    QString m_openPath;
    int m_version = 0;
    QTimer m_changeTimer;
    bool m_changePending = false;

    QVariantList m_diagnostics;
    int m_errors = 0;
    int m_warnings = 0;
    int m_hidden = 0;
    QString m_hiddenWhy;

    int m_completeId = -1;
    int m_completeSeq = 0;
    CodeHover *m_hover;
    CodeWithin *m_within;
    QString m_docsFolder;
    QString m_pythonHelper;
    int m_definitionId = -1;
    int m_definitionSeq = 0;

    bool m_formatting = false;
    int m_formatSeq = 0;
    int m_formatId = -1;   // the server's request
    int m_formatJob = -1;  // the formatter's run
    int m_formatRevision = -1;
    int m_formatCursor = -1;
    QTimer m_formatTimer;
    QTimer m_budgetTimer;
};
