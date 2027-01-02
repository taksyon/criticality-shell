// plugin/src/lyricsheet.h
// SPDX-License-Identifier: GPL-3.0-only
#pragma once

#include <QObject>
#include <QString>
#include <QVariantMap>
#include <QtQml/qqmlregistration.h>

// A track's lyrics read into lines, for the tape deck (services/Lyrics.qml):
// from plain text or LRC (what a player sends as `xesam:asText`, or what is
// pushed over IPC), and from the JSON applesauce answers with.
//
// Both give the same sheet: { synced, lines }. `synced` is "word" (some line
// has times for its words), "line" (lines have a start) or "none". A line is
// { start, end, text, part, words, marks }, times in seconds from the track's
// start and -1 where there is none; a word is { start, end, text }, and
// `marks` has for each word where in the line's text it ends, so that the
// part sung so far is the text up to a mark. Timed lines
// come in order of their start, and a line with no end of its own ends where
// the next begins. A timed line with no words to it (a break in the singing)
// is kept, with an empty text: nothing is lit while it is the current one.
class LyricSheet : public QObject
{
    Q_OBJECT
    QML_ELEMENT
    QML_SINGLETON

public:
    explicit LyricSheet(QObject *parent = nullptr) : QObject(parent) {}

    // Plain text, a line to a line, or LRC: "[mm:ss.xx]words", several stamps
    // before one line (it is sung at each), tags such as "[ar:...]" left
    // out, "[offset:ms]" applied, and "<mm:ss.xx>" before a word inside a
    // line for the word's own time. With no stamp in it anywhere the text is
    // plain, and none of it is taken for a tag.
    Q_INVOKABLE static QVariantMap fromText(const QString &text);
    // applesauce's /api/v1/lyrics: { status, synced, lines: [{ start, end,
    // part, text, words: [{ start, end, text }] }] }. Anything else, or a
    // status that is not "ok", is a sheet with no lines. The sheet has the
    // song's `id` too, as the answer names it.
    Q_INVOKABLE static QVariantMap fromApplesauce(const QString &json);
};
