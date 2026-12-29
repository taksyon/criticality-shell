// plugin/src/codewithin.h
// SPDX-License-Identifier: GPL-3.0-only
#pragma once

#include "hovertidy.h"
#include "worddocs.h"

#include <QJsonObject>
#include <QList>
#include <QObject>
#include <QPointer>
#include <QString>
#include <QTimer>
#include <QVariantMap>

class CodeAssist;
class LanguageClient;

// "What is this word" of a word on the hover card itself (internal to
// CodeAssist; codehover.h asks it of the text): a type in the signature,
// and then a word on the card that brings.
//
// A card's words stand in no file, so they are found in the one they were
// taken from: the server is asked where the name the card is about is
// declared, the word is looked for in that declaration (declaredAt), and the
// server is asked what it is there. That is the same name, not one written
// alike somewhere else. Where the declaration does not have the word, or has
// it in two parts and the card does not tell which, nothing is said: no
// project-wide search by name is made, nor a guess from the open file. A
// file that no buffer has open is opened on the server for as long as the
// cards are up (clangd answers for no other).
//
// Beside it the shell's own docs (worddocs.h) read the card's code as they
// read a file's: keywords, built-ins. Of the types they know by name alone
// (.NET's, Qt's) only on a card that is theirs, where the names are too.
//
// `word`, as asked:
//   about   the card's answer's own `about` {path, line, column, word, ours}:
//           what it is about, and where that stands ("" nowhere the server
//           can be asked of); `ours`: it is from the shell's own docs
//   code    the block of code the word is in, or the inline code
//   pos     the word's place in it
//   lang    the language it is in ("rust", "ts", a server's id)
//   kind    "head": how the name is written, the card's first block;
//           "block": code further down, an example; "inline": in the words
//   plain   the card is no Markdown: a docstring may be all there is of it
class CodeWithin : public QObject
{
    Q_OBJECT

public:
    explicit CodeWithin(CodeAssist *assist);
    ~CodeWithin() override;

    void ask(int ticket, const QVariantMap &word);
    void cancel();
    // the cards are gone: the files opened for them are closed again
    void done();
    // the server has gone, or another takes its place: a card that waits
    // for it has what the shell's own docs say
    void serverGone();

    // a buffer is about to open this file on the server: whoever has it
    // open for a card closes it
    static void letGo(const LanguageClient *client, const QString &path);

private:
    struct Opened {
        QPointer<LanguageClient> client;
        QString path;
        QString uri;
        QString text;
    };

    void askWords();
    void askPython(const QString &name);
    void askWhere();
    void onWhere(const QJsonValue &result, const QJsonObject &error);
    void lookIn(const QString &path, int line, int column, const QString &text);
    void askServer();
    void onReply(const QJsonValue &result, const QJsonObject &error);
    bool busy() const;
    // asked again in a moment, if it is worth it; false if not
    bool again(const QJsonObject &error, void (CodeWithin::*what)());
    void serverDone();
    void settle();
    void say(bool whole);
    QString uriFor(const QString &path);
    const Opened *opened(const QString &path) const;
    void close(const QString &path);

    CodeAssist *m_assist;
    QTimer m_again;
    QTimer m_patience;
    void (CodeWithin::*m_what)() = nullptr;
    int m_tries = 0;

    int m_seq = 0;
    bool m_active = false;
    int m_ticket = 0;
    int m_id = -1;
    QPointer<LanguageClient> m_asked;

    // what was asked
    QString m_word;
    QString m_code;
    int m_pos = 0;
    QString m_lang;
    QString m_kind;
    QString m_aboutPath;
    int m_aboutLine = 0;
    int m_aboutColumn = 0;
    QString m_aboutWord;
    bool m_ours = false;
    bool m_plain = false;

    // where the word stands, once found
    QString m_path;
    int m_line = 0;
    int m_column = 0;

    bool m_serverDone = false;
    bool m_wordsDone = false;
    bool m_constant = false;
    criticality::Hover m_server;
    criticality::WordDoc m_words;
    QString m_said;

    QList<Opened> m_opened;
};

namespace criticality {

// The word at `pos` of `code` (how a name is written, as a card shows it)
// in the declaration of that name, which stands at `at` in `text`: its place
// there, or -1 when it is not there, or in several parts of it that the
// words round it do not tell apart. `inlined`: `code` is a word from the
// card's prose, with nothing round it to go by.
int declaredAt(const QString &text, const QString &languageId, int at, const QString &code, int pos, bool inlined);

} // namespace criticality
