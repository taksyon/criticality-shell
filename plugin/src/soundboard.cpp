// plugin/src/soundboard.cpp
// SPDX-License-Identifier: GPL-3.0-only
#include "soundboard.h"

#include <QElapsedTimer>
#include <QFile>
#include <QtEndian>

#include <pipewire/pipewire.h>
#include <spa/param/audio/format-utils.h>

#include <algorithm>
#include <cmath>
#include <cstring>

namespace {
constexpr int Rate = 48000;
// the most sounding at once; a new one past that is dropped
constexpr int MaxVoices = 32;
// a stopped sound fades over this many frames (30 ms), so it doesn't click
constexpr int FadeFrames = Rate * 30 / 1000;
// the same sound again this soon is the same event heard twice (one drawer
// on each of two screens): once is enough
constexpr int EchoMs = 25;
// a sound that waited this long for the stream to start is stale: an output
// that took a second to wake shouldn't then play a second's worth of clicks
constexpr int StaleMs = 400;
// nothing to play for this many checks (one a second) pauses the stream
constexpr int QuietChecks = 2;
// after the stream couldn't be made, wait this long before trying again
constexpr int RetryMs = 5000;
// a sound file longer than this isn't one of ours (30 s at 48 kHz, stereo)
constexpr qint64 MaxBytes = 16 * 1024 * 1024;

std::once_flag pwInit;

qint64 nowMs()
{
    static QElapsedTimer t = [] {
        QElapsedTimer e;
        e.start();
        return e;
    }();
    return t.elapsed();
}

// A WAV file as mono float at 48 kHz, or nothing if it isn't one we read.
SoundBoard::Clip readWav(const QString &path)
{
    QFile f(path);
    if (!f.open(QIODevice::ReadOnly) || f.size() > MaxBytes)
        return {};
    const QByteArray d = f.readAll();
    const auto *p = reinterpret_cast<const uchar *>(d.constData());
    const qsizetype n = d.size();
    if (n < 12 || std::memcmp(p, "RIFF", 4) != 0 || std::memcmp(p + 8, "WAVE", 4) != 0)
        return {};

    int format = 0, channels = 0, rate = 0, bits = 0;
    const uchar *data = nullptr;
    qsizetype dataLen = 0;
    for (qsizetype at = 12; at + 8 <= n;) {
        const quint32 len = qFromLittleEndian<quint32>(p + at + 4);
        const uchar *body = p + at + 8;
        const qsizetype room = n - at - 8;
        if (std::memcmp(p + at, "fmt ", 4) == 0 && len >= 16 && room >= 16) {
            format = qFromLittleEndian<quint16>(body);
            channels = qFromLittleEndian<quint16>(body + 2);
            rate = int(qFromLittleEndian<quint32>(body + 4));
            bits = qFromLittleEndian<quint16>(body + 14);
            // WAVE_FORMAT_EXTENSIBLE: the real format is in the sub-format
            if (format == 0xfffe && len >= 26 && room >= 26)
                format = qFromLittleEndian<quint16>(body + 24);
        } else if (std::memcmp(p + at, "data", 4) == 0) {
            data = body;
            dataLen = std::min<qsizetype>(len, room);
            break;
        }
        at += 8 + qsizetype(len) + (len & 1);
    }
    const bool pcm16 = format == 1 && bits == 16, f32 = format == 3 && bits == 32;
    if (!data || channels < 1 || channels > 8 || rate < 4000 || rate > 384000 || !(pcm16 || f32))
        return {};

    const int width = bits / 8;
    const qsizetype frames = dataLen / (qsizetype(width) * channels);
    std::vector<float> mono(size_t(frames), 0.0f);
    for (qsizetype i = 0; i < frames; ++i) {
        float sum = 0;
        for (int c = 0; c < channels; ++c) {
            const uchar *s = data + (i * channels + c) * width;
            sum += pcm16 ? float(qFromLittleEndian<qint16>(s)) / 32768.0f : qFromLittleEndian<float>(s);
        }
        mono[size_t(i)] = sum / float(channels);
    }
    if (rate == Rate || frames < 2)
        return std::make_shared<const std::vector<float>>(std::move(mono));

    // someone's own sound at another rate: straight-line resampling is
    // plenty for a click
    const auto outFrames = size_t(double(frames) * Rate / rate);
    std::vector<float> out(outFrames, 0.0f);
    for (size_t i = 0; i < outFrames; ++i) {
        const double src = double(i) * rate / Rate;
        const auto k = std::min(size_t(src), size_t(frames) - 2);
        const auto frac = float(src - double(k));
        out[i] = mono[k] * (1 - frac) + mono[k + 1] * frac;
    }
    return std::make_shared<const std::vector<float>>(std::move(out));
}
} // namespace

struct SoundBoard::Listener {
    SoundBoard *board = nullptr;
    pw_stream *stream = nullptr;
    pw_stream_events events{};
};

namespace {
void onProcess(void *data)
{
    auto *l = static_cast<SoundBoard::Listener *>(data);
    pw_buffer *b = pw_stream_dequeue_buffer(l->stream);
    if (!b)
        return;
    spa_data &d = b->buffer->datas[0];
    if (d.data) {
        constexpr int stride = sizeof(float) * 2;
        int frames = int(d.maxsize / stride);
        if (b->requested > 0)
            frames = std::min(frames, int(b->requested));
        l->board->mix(static_cast<float *>(d.data), frames);
        d.chunk->offset = 0;
        d.chunk->stride = stride;
        d.chunk->size = uint32_t(frames * stride);
    }
    pw_stream_queue_buffer(l->stream, b);
}

void onStateChanged(void *data, pw_stream_state, pw_stream_state state, const char *)
{
    if (state == PW_STREAM_STATE_ERROR || state == PW_STREAM_STATE_UNCONNECTED)
        static_cast<SoundBoard::Listener *>(data)->board->setBroken();
}
} // namespace

SoundBoard::SoundBoard(QObject *parent)
    : QObject(parent)
{
    m_voices.reserve(MaxVoices);
    m_idle.setInterval(1000);
    connect(&m_idle, &QTimer::timeout, this, &SoundBoard::idleCheck);
}

SoundBoard::~SoundBoard()
{
    teardown();
}

void SoundBoard::setDirectory(const QString &directory)
{
    if (directory == m_directory)
        return;
    m_directory = directory;
    m_clips.clear();
    Q_EMIT directoryChanged();
}

void SoundBoard::setVolume(qreal volume)
{
    const auto v = float(std::clamp(volume, 0.0, 1.0));
    if (v == m_volume.load())
        return;
    m_volume = v;
    if (v == 0)
        stopAll();
    Q_EMIT volumeChanged();
}

void SoundBoard::setSpeed(qreal speed)
{
    const auto v = float(std::clamp(speed, 0.25, 4.0));
    if (v == m_speed.load())
        return;
    m_speed = v;
    Q_EMIT speedChanged();
}

SoundBoard::Clip SoundBoard::clip(const QString &name, bool expected)
{
    // a name, not a path: nothing outside the directory
    if (name.isEmpty() || name.contains(u'/') || name.startsWith(u'.') || m_directory.isEmpty())
        return {};
    auto it = m_clips.constFind(name);
    if (it != m_clips.constEnd())
        return *it;
    Clip c = readWav(m_directory + u'/' + name + u".wav");
    if (!c || c->empty()) {
        if (expected)
            qWarning("SoundBoard: no sound \"%s\" in %s", qPrintable(name), qPrintable(m_directory));
        c.reset();
    }
    // remembered either way: a missing file is looked for once
    m_clips.insert(name, c);
    return c;
}

bool SoundBoard::has(const QString &name)
{
    return bool(clip(name, false));
}

qreal SoundBoard::duration(const QString &name)
{
    const Clip c = clip(name);
    return c ? qreal(c->size()) / Rate / m_speed.load() : 0;
}

qreal SoundBoard::firstSound(const QString &name)
{
    const Clip c = clip(name);
    if (!c)
        return 0;
    // the level in 5 ms steps; quiet is under a tenth of the loudest
    constexpr size_t Step = Rate / 200;
    std::vector<float> level;
    for (size_t i = 0; i + Step <= c->size(); i += Step) {
        float sum = 0;
        for (size_t j = i; j < i + Step; j++)
            sum += (*c)[j] * (*c)[j];
        level.push_back(std::sqrt(sum / Step));
    }
    const float loudest = level.empty() ? 0 : *std::max_element(level.begin(), level.end());
    size_t end = level.size();
    bool sounding = false;
    for (size_t i = 0; i < level.size(); i++) {
        if (level[i] >= loudest * 0.1f) {
            sounding = true;
        } else if (sounding) {
            end = i;
            break;
        }
    }
    return qreal(std::min(end * Step, c->size())) / Rate / m_speed.load();
}

bool SoundBoard::play(const QString &name, qreal gain, int delayMs, bool patient)
{
    return add(name, gain, delayMs, false, patient);
}

void SoundBoard::prime()
{
    if (m_volume.load() > 0)
        wake();
}

bool SoundBoard::loop(const QString &name, qreal gain)
{
    return add(name, gain, 0, true);
}

bool SoundBoard::add(const QString &name, qreal gain, int delayMs, bool looping, bool patient)
{
    if (m_volume.load() <= 0 || gain <= 0)
        return false;
    const Clip c = clip(name);
    if (!c)
        return false;
    uint &id = m_ids[name];
    if (id == 0)
        id = uint(m_ids.size());

    const qint64 now = nowMs();
    if (delayMs <= 0 && !looping) {
        const auto last = m_lastPlayed.constFind(id);
        if (last != m_lastPlayed.constEnd() && now - *last < EchoMs)
            return false;
        m_lastPlayed.insert(id, now);
    }
    if (!wake())
        return false;

    Voice v;
    v.clip = c;
    v.id = id;
    v.pos = -double(qint64(std::clamp(delayMs, 0, 10000)) * Rate / 1000);
    v.gain = float(std::min(gain, 4.0));
    v.looping = looping;
    v.patient = patient;
    v.queuedAt = now;
    {
        std::lock_guard g(m_lock);
        if (looping) {
            // one loop of a name: already going (and not on its way out)
            for (const Voice &o : m_voices)
                if (o.id == id && o.looping && o.fade < 0)
                    return true;
        }
        if (int(m_voices.size()) >= MaxVoices)
            return false;
        m_voices.push_back(std::move(v));
    }
    return true;
}

void SoundBoard::stop(const QString &name)
{
    const uint id = m_ids.value(name, 0);
    if (id == 0)
        return;
    std::lock_guard g(m_lock);
    for (Voice &v : m_voices)
        if (v.id == id && v.fade < 0)
            v.fade = FadeFrames;
}

void SoundBoard::stopAll()
{
    std::lock_guard g(m_lock);
    for (Voice &v : m_voices)
        if (v.fade < 0)
            v.fade = FadeFrames;
}

void SoundBoard::mix(float *out, int frames)
{
    std::fill(out, out + frames * 2, 0.0f);
    const float volume = m_volume.load();
    const qint64 now = nowMs();

    const double speed = m_speed.load();

    std::lock_guard g(m_lock);
    for (Voice &v : m_voices) {
        const auto &s = *v.clip;
        const auto len = qint64(s.size());
        const auto end = double(len);
        if (!v.started) {
            v.started = true;
            // waited too long for the output to wake: let it go
            if (!v.looping && !v.patient && now - v.queuedAt > StaleMs - qint64(v.pos * 1000 / Rate)) {
                v.pos = end;
                continue;
            }
        }
        for (int i = 0; i < frames; ++i) {
            // a delay is waited out in real time, whatever the speed
            if (v.pos < 0) {
                v.pos = std::min(v.pos + 1, 0.0);
                continue;
            }
            if (v.pos >= end) {
                if (!v.looping)
                    break;
                v.pos = std::fmod(v.pos, end);
            }
            // between two of the clip's samples: drawn from both
            const auto at = qint64(v.pos);
            const auto t = float(v.pos - double(at));
            const float x0 = s[size_t(at)];
            const float x1 = at + 1 < len ? s[size_t(at + 1)] : (v.looping ? s[0] : 0.0f);
            float a = (x0 + (x1 - x0) * t) * v.gain * volume;
            v.pos += speed;
            // the fade is real time too (30 ms at any speed)
            if (v.fade >= 0) {
                a *= float(v.fade) / FadeFrames;
                if (--v.fade < 0) {
                    v.fade = 0;
                    v.looping = false;
                    v.pos = end;
                    break;
                }
            }
            out[i * 2] += a;
            out[i * 2 + 1] += a;
        }
    }
    std::erase_if(m_voices, [](const Voice &v) { return !v.looping && v.pos >= double(v.clip->size()); });

    // several at once can pass full scale: fold the top over softly
    for (int i = 0; i < frames * 2; ++i) {
        const float x = out[i];
        if (x > 0.8f || x < -0.8f)
            out[i] = std::copysign(0.8f + 0.2f * std::tanh((std::abs(x) - 0.8f) / 0.2f), x);
    }
}

bool SoundBoard::wake()
{
    if (m_broken.exchange(false)) {
        teardown();
        m_failedAt = nowMs();
    }
    if (m_stream) {
        if (!m_awake) {
            pw_thread_loop_lock(m_loop);
            pw_stream_set_active(m_stream, true);
            pw_thread_loop_unlock(m_loop);
            m_awake = true;
        }
        m_quiet = 0;
        if (!m_idle.isActive())
            m_idle.start();
        return true;
    }
    if (m_failedAt > 0 && nowMs() - m_failedAt < RetryMs)
        return false;

    std::call_once(pwInit, [] { pw_init(nullptr, nullptr); });
    m_loop = pw_thread_loop_new("criticality-sounds", nullptr);
    if (!m_loop) {
        m_failedAt = nowMs();
        return false;
    }
    m_listener = std::make_unique<Listener>();
    m_listener->board = this;
    m_listener->events.version = PW_VERSION_STREAM_EVENTS;
    m_listener->events.process = onProcess;
    m_listener->events.state_changed = onStateChanged;

    auto *props = pw_properties_new(PW_KEY_MEDIA_TYPE, "Audio", PW_KEY_MEDIA_CATEGORY, "Playback", PW_KEY_MEDIA_ROLE, "Notification",
                                    PW_KEY_NODE_LATENCY, "512/48000", PW_KEY_APP_NAME, "Criticality Shell", PW_KEY_NODE_NAME,
                                    "criticality-sounds", PW_KEY_NODE_DESCRIPTION, "Criticality Shell sounds", PW_KEY_MEDIA_NAME,
                                    "Panel sounds", nullptr);

    int res = -1;
    pw_thread_loop_lock(m_loop);
    m_stream = pw_stream_new_simple(pw_thread_loop_get_loop(m_loop), "criticality-sounds", props, &m_listener->events, m_listener.get());
    m_listener->stream = m_stream;
    if (m_stream) {
        uint8_t buffer[1024];
        spa_pod_builder builder = SPA_POD_BUILDER_INIT(buffer, sizeof(buffer));
        spa_audio_info_raw info{};
        info.format = SPA_AUDIO_FORMAT_F32;
        info.rate = Rate;
        info.channels = 2;
        info.position[0] = SPA_AUDIO_CHANNEL_FL;
        info.position[1] = SPA_AUDIO_CHANNEL_FR;
        const spa_pod *params[1] = {spa_format_audio_raw_build(&builder, SPA_PARAM_EnumFormat, &info)};
        res = pw_stream_connect(m_stream, PW_DIRECTION_OUTPUT, PW_ID_ANY,
                                static_cast<pw_stream_flags>(PW_STREAM_FLAG_AUTOCONNECT | PW_STREAM_FLAG_MAP_BUFFERS
                                                             | PW_STREAM_FLAG_RT_PROCESS),
                                params, 1);
    }
    pw_thread_loop_unlock(m_loop);
    if (!m_stream || res < 0) {
        teardown();
        m_failedAt = nowMs();
        return false;
    }
    pw_thread_loop_start(m_loop);
    m_failedAt = 0;
    m_awake = true;
    m_quiet = 0;
    m_idle.start();
    return true;
}

void SoundBoard::idleCheck()
{
    if (m_broken.load()) {
        m_broken = false;
        teardown();
        m_failedAt = nowMs();
        return;
    }
    bool silent;
    {
        std::lock_guard g(m_lock);
        silent = m_voices.empty();
    }
    m_quiet = silent ? m_quiet + 1 : 0;
    if (m_quiet >= QuietChecks)
        sleep();
}

void SoundBoard::sleep()
{
    m_idle.stop();
    if (m_stream && m_awake) {
        pw_thread_loop_lock(m_loop);
        pw_stream_set_active(m_stream, false);
        pw_thread_loop_unlock(m_loop);
    }
    m_awake = false;
}

void SoundBoard::teardown()
{
    m_idle.stop();
    if (m_loop) {
        pw_thread_loop_stop(m_loop);
        if (m_stream)
            pw_stream_destroy(m_stream);
        pw_thread_loop_destroy(m_loop);
    }
    m_stream = nullptr;
    m_loop = nullptr;
    m_listener.reset();
    m_awake = false;
    std::lock_guard g(m_lock);
    m_voices.clear();
}
