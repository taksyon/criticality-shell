// plugin/src/videoplan.cpp
// SPDX-License-Identifier: GPL-3.0-only
#include "videoplan.h"

#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QVariantList>

#include <algorithm>
#include <cmath>

namespace videoplan {
namespace {

// a fraction as ffprobe writes one ("30000/1001"); 0 for none
double fractionOf(const QString &text)
{
    const QStringList parts = text.split(u'/');
    const double over = parts.value(0).toDouble();
    const double under = parts.size() > 1 ? parts.at(1).toDouble() : 1;
    return over > 0 && under > 0 ? over / under : 0;
}

// a number as ffmpeg reads one, whatever the locale
QString num(double v, int places = 6)
{
    QString s = QString::number(v, 'f', places);
    if (s.contains(u'.')) {
        while (s.endsWith(u'0'))
            s.chop(1);
        if (s.endsWith(u'.'))
            s.chop(1);
    }
    return s;
}

// (H.264's usual pictures have colour for every other pixel, so both sides
// are even)
int evenOf(double v, int least = 16)
{
    return std::max(least, int(std::lround(v / 2)) * 2);
}

// The steady rate for a file whose frames come when they come: the one its
// time stamps are counted in, if that is a rate at all, else the next usual
// one over what it has on average.
QString steadyRate(const QString &counted, double average)
{
    const double c = fractionOf(counted);
    if (c >= average * 0.99 && c >= 10 && c <= 144.5)
        return counted;
    for (const auto &[rate, text] : {std::pair{24.0, "24"}, {25.0, "25"}, {30.0, "30"}, {50.0, "50"}, {60.0, "60"}, {120.0, "120"}}) {
        if (rate >= average * 0.99 && rate >= 24)
            return QString::fromLatin1(text);
    }
    return QStringLiteral("120");
}

// ffmpeg takes what stands before a colon in a name as a protocol: this one
// says it is a file, whatever its name begins with
QString named(const QString &path)
{
    return QStringLiteral("file:") + path;
}

// what every run begins with; how far it has come is told on stdout
QStringList opening()
{
    return {QStringLiteral("-v"), QStringLiteral("error"), QStringLiteral("-nostdin"), QStringLiteral("-y"),
            QStringLiteral("-nostats"), QStringLiteral("-progress"), QStringLiteral("pipe:1")};
}

struct Cropped
{
    // in decoded pixels
    int x, y, w, h;
    bool whole;
    // as shown
    double wide, high;
};

Cropped croppedOf(const Clip &c)
{
    const int pw = c.facts.width, ph = c.facts.height;
    Cropped r;
    r.w = std::min(pw, evenOf(pw * c.crop.width()));
    r.h = std::min(ph, evenOf(ph * c.crop.height()));
    r.x = std::clamp(int(std::lround(pw * c.crop.x() / 2)) * 2, 0, pw - r.w);
    r.y = std::clamp(int(std::lround(ph * c.crop.y() / 2)) * 2, 0, ph - r.h);
    r.whole = c.crop.width() > 0.999 && c.crop.height() > 0.999;
    if (r.whole)
        r = {0, 0, pw, ph, true, 0, 0};
    r.wide = r.w * c.facts.pixel;
    r.high = r.h;
    return r;
}

double lengthOf(const Clip &c)
{
    double s = 0;
    for (const auto &r : c.runs)
        s += r.second - r.first;
    return s / c.speed;
}

// The tempo of a sound, which keeps its pitch. (One filter goes from half
// the speed up.)
QString tempo(double speed)
{
    QString f;
    while (speed < 0.5) {
        f += QStringLiteral("atempo=0.5,");
        speed /= 0.5;
    }
    return std::abs(speed - 1) < 1e-6 ? f : f + QStringLiteral("atempo=%1,").arg(num(speed));
}

// One clip's picture on the frame that comes out: the crop, scaled to fit,
// the rest black, in the colours of a plain video.
QString pictureOf(const Clip &c, const QSize &frame)
{
    const Cropped r = croppedOf(c);
    QStringList f;
    if (!r.whole)
        f << QStringLiteral("crop=%1:%2:%3:%4").arg(r.w).arg(r.h).arg(r.x).arg(r.y);
    const double k = std::min(frame.width() / r.wide, frame.height() / r.high);
    // (a pixel or two off the frame's shape is the evening out: fill it)
    int w = evenOf(r.wide * k, 2), h = evenOf(r.high * k, 2);
    if (w > frame.width() - 4)
        w = frame.width();
    if (h > frame.height() - 4)
        h = frame.height();
    if (c.facts.hdr) {
        // (what it does not say of its colours is what HDR has: zscale
        // gives up on a picture that says only half)
        if (c.facts.unsaid)
            f << QStringLiteral("setparams=color_primaries=bt2020");
        if (!c.facts.matrix.isEmpty())
            f << QStringLiteral("setparams=colorspace=%1").arg(c.facts.matrix);
        f << QStringLiteral("scale=%1:%2").arg(w).arg(h)
          << QStringLiteral("zscale=t=linear:npl=100") << QStringLiteral("format=gbrpf32le") << QStringLiteral("zscale=p=bt709")
          << QStringLiteral("tonemap=tonemap=hable:desat=0") << QStringLiteral("zscale=t=bt709:m=bt709:r=tv");
    } else {
        f << QStringLiteral("scale=%1:%2:%3out_color_matrix=bt709:out_range=tv")
                 .arg(w)
                 .arg(h)
                 .arg(c.facts.matrix.isEmpty() ? QString() : QStringLiteral("in_color_matrix=%1:").arg(c.facts.matrix));
    }
    f << QStringLiteral("format=yuv420p") << QStringLiteral("setsar=1");
    if (w != frame.width() || h != frame.height())
        f << QStringLiteral("pad=%1:%2:%3:%4").arg(frame.width()).arg(frame.height()).arg((frame.width() - w) / 4 * 2).arg((frame.height() - h) / 4 * 2);
    f << QStringLiteral("setparams=range=tv:color_primaries=bt709:color_trc=bt709:colorspace=bt709");
    return f.join(u',');
}

struct Graph
{
    QStringList inputs;
    QString text;
};

// The whole edit as one filter graph, from the clips to [v] and [a]. Every
// stretch that stays is cut to a whole number of the frames that come out,
// counted along the whole so that no error adds up, and its sound to the
// very same length: picture and sound can't drift apart however many there
// are.
Graph graphOf(const QList<Clip> &clips, const Plan &p)
{
    Graph g;
    const double rate = fractionOf(p.rate);
    const QString frames = QStringLiteral("fps=%1:start_time=0").arg(p.rate);
    QStringList parts;
    QString joined;
    int pieces = 0;
    double at = 0;
    int input = 0;
    for (const Clip &c : clips) {
        const QString v = QStringLiteral("%1:%2").arg(input).arg(c.facts.videoStream);
        const QString a = QStringLiteral("%1:%2").arg(input).arg(c.facts.soundStream);
        const bool heard = p.sound && c.facts.sound && c.gain > 0;
        // Read from a little before the first stretch, the cuts themselves
        // being the filters', which end the reading too. It begins where a
        // frame does, so that none of them lies halfway between two places
        // of the steady rate and goes now to the one, now to the other.
        // Not the accurate way, which throws away what is before that
        // place: a recording of a screen that stood still has no frame for
        // a minute at a time, and the one on show there is the last from
        // before. What comes from before is at times under 0, and the
        // filters take the last of it (fps) or none (aresample).
        const double read = fractionOf(c.facts.rate);
        const double from = std::floor(std::max(0.0, c.runs.first().first - 2) * read) / read;
        g.inputs << QStringLiteral("-noaccurate_seek") << QStringLiteral("-ss") << num(from) << QStringLiteral("-i") << named(c.path);
        const qsizetype n = c.runs.size();
        // (Steady first, whatever the file says of itself: not every one
        // that has gaps tells.)
        QString picture = QStringLiteral("[%1]fps=%2:start_time=0,").arg(v, c.facts.rate);
        picture += pictureOf(c, p.frame);
        // (laid over silence as long as the picture: a sound that begins
        // late, ends early or has a hole in it leaves nothing short)
        const QString form = QStringLiteral("aformat=sample_fmts=fltp:channel_layouts=stereo");
        QString sound = QStringLiteral("[%1]aresample=48000:async=1:first_pts=0,%5%2[h%3];anullsrc=r=48000:cl=stereo,atrim=end=%4,%2[z%3];"
                                       "[z%3][h%3]amix=inputs=2:duration=first:normalize=0")
                            .arg(a, form)
                            .arg(input)
                            .arg(num(c.runs.last().second - from + 1))
                            // (one channel made two by itself comes out 3 dB down)
                            .arg(c.facts.channels == 1 ? QStringLiteral("pan=stereo|c0=c0|c1=c0,") : QString());
        if (n > 1) {
            picture += QStringLiteral(",split=%1").arg(n);
            sound += QStringLiteral(",asplit=%1").arg(n);
        }
        QStringList own;
        for (qsizetype i = 0; i < n; ++i) {
            const double start = c.runs.at(i).first - from, end = c.runs.at(i).second - from;
            const double next = at + (end - start) / c.speed;
            const long long count = std::llround(next * rate) - std::llround(at * rate);
            at = next;
            const QString tag = QStringLiteral("%1_%2").arg(input).arg(i);
            picture += QStringLiteral("[p%1]").arg(tag);
            if (heard)
                sound += QStringLiteral("[s%1]").arg(tag);
            // (shorter than a frame: nothing of it to see)
            if (count < 1) {
                own << QStringLiteral("[p%1]nullsink").arg(tag);
                if (heard)
                    own << QStringLiteral("[s%1]anullsink").arg(tag);
                continue;
            }
            const QString length = num(count / rate, 9);
            own << QStringLiteral("[p%1]trim=start=%2:end=%3,setpts=(PTS-STARTPTS)/%4,%5,tpad=stop=-1:stop_mode=clone,trim=end_frame=%6,setpts=PTS-STARTPTS[v%1]")
                       .arg(tag, num(start), num(end), num(c.speed), frames)
                       .arg(count);
            joined += QStringLiteral("[v%1]").arg(tag);
            if (p.sound) {
                if (heard) {
                    // 5 ms of fade at a cut, or it clicks
                    QString fades;
                    const double lasts = count / rate, join = 0.005;
                    if (i > 0 && lasts > 2 * join)
                        fades += QStringLiteral("afade=t=in:d=%1,").arg(num(join));
                    if (i < n - 1 && lasts > 2 * join)
                        fades += QStringLiteral("afade=t=out:st=%1:d=%2,").arg(num(lasts - join), num(join));
                    own << QStringLiteral("[s%1]atrim=start=%2:end=%3,asetpts=PTS-STARTPTS,%4%5%6apad,atrim=end=%7,asetpts=PTS-STARTPTS[a%1]")
                               .arg(tag, num(start), num(end), tempo(c.speed),
                                    c.gain < 1 ? QStringLiteral("volume=%1,").arg(num(c.gain)) : QString(), fades, length);
                } else {
                    own << QStringLiteral("anullsrc=r=48000:cl=stereo,atrim=end=%1,aformat=sample_fmts=fltp[a%2]").arg(length, tag);
                }
                joined += QStringLiteral("[a%1]").arg(tag);
            }
            ++pieces;
        }
        parts << picture;
        if (heard)
            parts << sound;
        parts += own;
        ++input;
    }
    parts << QStringLiteral("%1concat=n=%2:v=1:a=%3[v]%4")
                 .arg(joined)
                 .arg(pieces)
                 .arg(p.sound ? 1 : 0)
                 .arg(p.sound ? QStringLiteral("[a]") : QString());
    g.text = parts.join(u';');
    return g;
}

} // namespace

QStringList probeArguments(const QString &path)
{
    return {QStringLiteral("-v"), QStringLiteral("error"), QStringLiteral("-print_format"), QStringLiteral("json"),
            QStringLiteral("-show_entries"),
            QStringLiteral("format=duration:stream=index,codec_type,width,height,sample_aspect_ratio,avg_frame_rate,r_frame_rate,"
                           "duration,pix_fmt,color_space,color_transfer,color_primaries,channels:stream_disposition=attached_pic:stream_side_data=rotation"),
            named(path)};
}

Facts readFacts(const QByteArray &json)
{
    Facts f;
    const QJsonObject all = QJsonDocument::fromJson(json).object();
    const QJsonArray streams = all.value(QLatin1String("streams")).toArray();
    double own = 0;
    bool seen = false;
    for (const QJsonValue &value : streams) {
        const QJsonObject s = value.toObject();
        const QString kind = s.value(QLatin1String("codec_type")).toString();
        if (kind == QLatin1String("audio") && !f.sound) {
            f.sound = true;
            f.soundStream = s.value(QLatin1String("index")).toInt();
            f.channels = s.value(QLatin1String("channels")).toInt();
        }
        // (a cover picture is a video stream too)
        if (kind != QLatin1String("video") || seen || s.value(QLatin1String("disposition")).toObject().value(QLatin1String("attached_pic")).toInt() == 1)
            continue;
        seen = true;
        f.videoStream = s.value(QLatin1String("index")).toInt();
        f.width = s.value(QLatin1String("width")).toInt();
        f.height = s.value(QLatin1String("height")).toInt();
        own = s.value(QLatin1String("duration")).toString().toDouble();
        const double shape = fractionOf(s.value(QLatin1String("sample_aspect_ratio")).toString().replace(u':', u'/'));
        f.pixel = shape > 0 ? shape : 1;
        for (const QJsonValue &side : s.value(QLatin1String("side_data_list")).toArray()) {
            const int turn = std::abs(side.toObject().value(QLatin1String("rotation")).toInt()) % 180;
            if (turn > 45 && turn < 135) {
                std::swap(f.width, f.height);
                f.pixel = 1 / f.pixel;
            }
        }
        const QString average = s.value(QLatin1String("avg_frame_rate")).toString();
        const QString counted = s.value(QLatin1String("r_frame_rate")).toString();
        const double a = fractionOf(average), c = fractionOf(counted);
        f.variable = a <= 0 || a > 240 || std::abs(a - c) / std::max(a, 1.0) > 0.005;
        f.rate = f.variable ? steadyRate(counted, a > 240 ? 60 : a) : counted;
        const QString transfer = s.value(QLatin1String("color_transfer")).toString();
        f.hdr = transfer == QLatin1String("smpte2084") || transfer == QLatin1String("arib-std-b67");
        const QString primaries = s.value(QLatin1String("color_primaries")).toString();
        f.unsaid = f.hdr && (primaries.isEmpty() || primaries == QLatin1String("unknown"));
        const QString format = s.value(QLatin1String("pix_fmt")).toString();
        const QString space = s.value(QLatin1String("color_space")).toString();
        const bool yuv = format.startsWith(QLatin1String("yuv")) || format.startsWith(QLatin1String("nv")) || format.startsWith(QLatin1String("p0"));
        if (yuv && (space.isEmpty() || space == QLatin1String("unknown")))
            f.matrix = f.hdr ? QStringLiteral("bt2020nc") : std::min(f.width, f.height) >= 720 ? QStringLiteral("bt709") : QStringLiteral("bt601");
    }
    f.length = all.value(QLatin1String("format")).toObject().value(QLatin1String("duration")).toString().toDouble();
    if (f.length <= 0)
        f.length = own;
    if (!seen || f.width < 2 || f.height < 2)
        f.why = QStringLiteral("There is no video in it");
    else if (f.length <= 0)
        f.why = QStringLiteral("Its length can't be read");
    return f;
}

QVariantMap toMap(const Facts &f)
{
    return {{QStringLiteral("why"), f.why},
            {QStringLiteral("length"), f.length},
            {QStringLiteral("width"), f.width},
            {QStringLiteral("height"), f.height},
            {QStringLiteral("pixel"), f.pixel},
            {QStringLiteral("rate"), f.rate},
            {QStringLiteral("variable"), f.variable},
            {QStringLiteral("hdr"), f.hdr},
            {QStringLiteral("unsaid"), f.unsaid},
            {QStringLiteral("matrix"), f.matrix},
            {QStringLiteral("sound"), f.sound},
            {QStringLiteral("channels"), f.channels},
            {QStringLiteral("videoStream"), f.videoStream},
            {QStringLiteral("soundStream"), f.soundStream}};
}

Facts fromMap(const QVariantMap &m)
{
    Facts f;
    f.why = m.value(QStringLiteral("why")).toString();
    f.length = m.value(QStringLiteral("length")).toDouble();
    f.width = m.value(QStringLiteral("width")).toInt();
    f.height = m.value(QStringLiteral("height")).toInt();
    f.pixel = m.value(QStringLiteral("pixel"), 1).toDouble();
    f.rate = m.value(QStringLiteral("rate")).toString();
    f.variable = m.value(QStringLiteral("variable")).toBool();
    f.hdr = m.value(QStringLiteral("hdr")).toBool();
    f.unsaid = m.value(QStringLiteral("unsaid")).toBool();
    f.matrix = m.value(QStringLiteral("matrix")).toString();
    f.sound = m.value(QStringLiteral("sound")).toBool();
    f.channels = m.value(QStringLiteral("channels")).toInt();
    f.videoStream = m.value(QStringLiteral("videoStream")).toInt();
    f.soundStream = m.value(QStringLiteral("soundStream")).toInt();
    return f;
}

Plan plan(const QList<Clip> &clips, const Out &out, const QString &target, const QString &log, double squeeze)
{
    Plan p;
    for (const Clip &c : clips) {
        if (!c.facts.why.isEmpty() || c.facts.width < 2 || c.facts.height < 2 || fractionOf(c.facts.rate) <= 0)
            p.why = c.facts.why.isEmpty() ? QStringLiteral("A clip has yet to be read") : c.facts.why;
        else if (c.runs.isEmpty() || lengthOf(c) <= 0 || !(c.speed > 0))
            p.why = QStringLiteral("Nothing is left of a clip");
        p.seconds += c.runs.isEmpty() || !(c.speed > 0) ? 0 : lengthOf(c);
    }
    if (clips.isEmpty())
        p.why = QStringLiteral("There is no clip");
    if (!p.why.isEmpty())
        return p;

    const Clip &first = clips.first();
    const Cropped lead = croppedOf(first);
    const double k = out.shorter > 0 ? std::min(1.0, out.shorter / std::min(lead.wide, lead.high)) : 1;
    p.frame = QSize(evenOf(lead.wide * k), evenOf(lead.high * k));
    p.rate = first.facts.rate;
    for (const Clip &c : clips)
        p.sound = p.sound || (c.facts.sound && c.gain > 0);

    if (p.seconds * fractionOf(p.rate) < 1) {
        p.why = QStringLiteral("What is left is shorter than a frame");
        return p;
    }

    // One clip with only its ends off (or its sound) goes as it is, which
    // is at once and loses nothing.
    p.copied = clips.size() == 1 && first.runs.size() == 1 && lead.whole && std::abs(first.speed - 1) < 1e-6
        && (first.gain >= 1 || first.gain <= 0 || !first.facts.sound) && k >= 1 && out.shorter <= 0 && out.quality == Quality::High && out.megabytes <= 0
        && !out.exact;
    if (p.copied) {
        const auto [from, to] = first.runs.first();
        p.frame = QSize(first.facts.width, first.facts.height);
        QStringList a = opening();
        a << QStringLiteral("-ss") << num(from) << QStringLiteral("-i") << named(first.path) << QStringLiteral("-t") << num(to - from)
          << QStringLiteral("-map") << QStringLiteral("0:v");
        if (first.gain > 0)
            a << QStringLiteral("-map") << QStringLiteral("0:a?");
        a << QStringLiteral("-c") << QStringLiteral("copy") << QStringLiteral("-avoid_negative_ts") << QStringLiteral("make_zero") << named(target);
        p.passes = {a};
        return p;
    }

    if (first.facts.variable)
        p.notes << QStringLiteral("Its uneven frame rate comes out steady, at %1 a second").arg(num(fractionOf(p.rate), 2));
    bool hdr = false, bars = false, surround = false;
    for (const Clip &c : clips) {
        hdr = hdr || c.facts.hdr;
        surround = surround || (c.gain > 0 && c.facts.channels > 2);
        const Cropped r = croppedOf(c);
        bars = bars || std::abs(r.wide / r.high * p.frame.height() / p.frame.width() - 1) > 0.02;
    }
    if (hdr)
        p.notes << QStringLiteral("HDR comes out as SDR");
    if (surround)
        p.notes << QStringLiteral("Surround sound comes out in stereo");
    if (bars)
        p.notes << QStringLiteral("A clip of another shape has black bars");

    const bool webm = out.ending.compare(QLatin1String("webm"), Qt::CaseInsensitive) == 0;
    QStringList video, sound;
    if (out.megabytes > 0) {
        // (3% for the container, and for a rate that is only held to on
        // the whole)
        const double kbit = out.megabytes * 8000 * 0.97 * squeeze / p.seconds;
        p.soundKbit = !p.sound ? 0 : kbit >= 1000 ? 128 : kbit >= 500 ? 96 : kbit >= 200 ? 64 : 32;
        p.videoKbit = int(kbit) - p.soundKbit;
        if (p.videoKbit < 30) {
            p.why = QStringLiteral("%1 MB is too little for its length").arg(num(out.megabytes, 1));
            return p;
        }
        video << QStringLiteral("-b:v") << QStringLiteral("%1k").arg(p.videoKbit);
    }
    const int step = int(out.quality);
    if (webm) {
        video = QStringList{QStringLiteral("-c:v"), QStringLiteral("libvpx-vp9"), QStringLiteral("-row-mt"), QStringLiteral("1"),
                            QStringLiteral("-deadline"), QStringLiteral("good"), QStringLiteral("-cpu-used"), QStringLiteral("4")}
            + (p.videoKbit > 0 ? video : QStringList{QStringLiteral("-crf"), QString::number(30 + step * 7), QStringLiteral("-b:v"), QStringLiteral("0")});
        sound << QStringLiteral("-c:a") << QStringLiteral("libopus") << QStringLiteral("-b:a")
              << QStringLiteral("%1k").arg(p.soundKbit > 0 ? p.soundKbit : 160 - step * 32);
    } else {
        video = QStringList{QStringLiteral("-c:v"), QStringLiteral("libx264"), QStringLiteral("-preset"),
                            p.videoKbit > 0 ? QStringLiteral("medium") : QStringLiteral("veryfast")}
            + (p.videoKbit > 0 ? video : QStringList{QStringLiteral("-crf"), QString::number(18 + step * 5)});
        sound << QStringLiteral("-c:a") << QStringLiteral("aac") << QStringLiteral("-b:a")
              << QStringLiteral("%1k").arg(p.soundKbit > 0 ? p.soundKbit : 192 - step * 32);
    }
    video << QStringLiteral("-pix_fmt") << QStringLiteral("yuv420p");

    const auto run = [&](int pass) {
        Plan q = p;
        // (the first pass looks at the picture alone)
        if (pass == 1)
            q.sound = false;
        const Graph g = graphOf(clips, q);
        QStringList a = opening();
        a << g.inputs << QStringLiteral("-filter_complex") << g.text << QStringLiteral("-map") << QStringLiteral("[v]");
        if (q.sound)
            a << QStringLiteral("-map") << QStringLiteral("[a]");
        a << video;
        if (pass > 0)
            a << QStringLiteral("-pass") << QString::number(pass) << QStringLiteral("-passlogfile") << log;
        if (pass == 1)
            return a << QStringLiteral("-f") << QStringLiteral("null") << QStringLiteral("-");
        if (q.sound)
            a << sound;
        // (the chapters were the source's, at its times)
        a << QStringLiteral("-map_chapters") << QStringLiteral("-1");
        if (!webm && out.ending.compare(QLatin1String("mkv"), Qt::CaseInsensitive) != 0)
            a << QStringLiteral("-movflags") << QStringLiteral("+faststart");
        return a << named(target);
    };
    if (p.videoKbit > 0)
        p.passes = {run(1), run(2)};
    else
        p.passes = {run(0)};
    return p;
}

} // namespace videoplan
