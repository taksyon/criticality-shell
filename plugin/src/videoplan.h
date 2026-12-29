// plugin/src/videoplan.h
// SPDX-License-Identifier: GPL-3.0-only
#pragma once

#include <QByteArray>
#include <QList>
#include <QRectF>
#include <QSize>
#include <QString>
#include <QStringList>
#include <QVariantMap>

// What TRIM VIDEO asks of ffmpeg, as plain functions with nothing run and
// nothing kept: what ffprobe says of a file made into facts, and an edit
// (clips in their order, what stays of each, how each is shown and heard,
// and the size it is to come out at) made into ffmpeg's argument lists.
// VideoFacts and VideoExport run them.
namespace videoplan {

// one file, as the player and ffmpeg's decoder show it: turned the way its
// rotation says, before any crop
struct Facts
{
    // "" when it can be used, else why not
    QString why;
    // seconds
    double length = 0;
    // the decoded picture, in pixels
    int width = 0;
    int height = 0;
    // how much wider than high one of its pixels is shown (1 for nearly
    // everything; a DVD's are not square)
    double pixel = 1;
    // its frame rate as a fraction ("30000/1001"); for a file whose frames
    // come at no steady rate, the steady one it is given
    QString rate;
    bool variable = false;
    bool hdr = false;
    // it is HDR and does not say which colours its numbers are of
    bool unsaid = false;
    // the matrix its colours go by when it does not say ("" when it does,
    // or when they are not YUV)
    QString matrix;
    bool sound = false;
    int channels = 0;
    // the streams, as ffmpeg counts them
    int videoStream = 0;
    int soundStream = 0;
};

// ffprobe's arguments for `path`, and its answer read
QStringList probeArguments(const QString &path);
Facts readFacts(const QByteArray &json);
QVariantMap toMap(const Facts &facts);
Facts fromMap(const QVariantMap &map);

struct Clip
{
    QString path;
    Facts facts;
    // the stretches that stay, in order, [from, to] in seconds of the file
    QList<QPair<double, double>> runs;
    // the part of the picture that stays, 0 to 1 of it either way
    QRectF crop = QRectF(0, 0, 1, 1);
    double speed = 1;
    // 0 (silence) to 1 (its own level)
    double gain = 1;
};

enum class Quality { High, Medium, Low };

struct Out
{
    // the most its shorter side may have (1080 for "1080p"); 0: the first
    // clip's own size
    int shorter = 0;
    Quality quality = Quality::High;
    // the size the file is to stay under, in MB (a million bytes); 0: by
    // the quality
    double megabytes = 0;
    // encoded again though it could be copied, to begin on the very frame
    bool exact = false;
    // the ending of the file to be made: "webm" is VP9 and Opus, the
    // others are H.264 and AAC
    QString ending = QStringLiteral("mp4");
};

struct Plan
{
    // "" when it can be made, else why not
    QString why;
    // the streams are copied and nothing is encoded
    bool copied = false;
    QSize frame;
    QString rate;
    // the length of what comes out, in seconds
    double seconds = 0;
    bool sound = false;
    // kbit/s, with a size to stay under
    int videoKbit = 0;
    int soundKbit = 0;
    // what changes on the way that was not asked for, in words
    QStringList notes;
    // ffmpeg's arguments, a list for each run of it, in order; the last
    // one writes the file
    QList<QStringList> passes;
};

// The edit made into ffmpeg's runs, writing to `target`. `log` is where the
// two passes of a size to stay under keep their notes, and `squeeze` what
// the bit rate is held to beyond the sum (a second try at one that came out
// too large).
Plan plan(const QList<Clip> &clips, const Out &out, const QString &target, const QString &log, double squeeze = 1);

} // namespace videoplan
