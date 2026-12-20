// plugin/src/audiometer.cpp
// SPDX-License-Identifier: GPL-3.0-only
#include "audiometer.h"

#include <pipewire/pipewire.h>
#include <spa/param/audio/format-utils.h>

#include <algorithm>
#include <cmath>
#include <complex>
#include <numbers>

namespace {
constexpr int Rate = 48000;
// 4096 samples: 11.7 Hz bins, fine enough to tell bass notes apart
constexpr int FftSize = 4096;
// needles move at 60 Hz; the spectrum is worked out every other tick
constexpr int TickMs = 16;
// 0 VU: -14 dBFS RMS, the level streaming services normalise music to, so
// a typical track swings the needles around 0 and loud masters into the red
const double ZeroVu = std::pow(10.0, -14.0 / 20.0);
// the needle: a damped spring, 99% of a step in ~300 ms with ~1.5%
// overshoot, as IEC 60268-17 asks of a VU meter
constexpr double Omega = 13.5;
constexpr double Zeta = 0.8;
// the needle's end stops, past +3 VU (1.413) and below the scale
constexpr double PinHigh = 1.55;
// peak lamp: within 1 dB of full scale, held 400 ms
const float PeakLevel = std::pow(10.0f, -1.0f / 20.0f);
constexpr int PeakHoldTicks = 25;
// spectrum: 40 Hz to 16 kHz, -60 dB to -6 dB full scale
constexpr double LowHz = 40, HighHz = 16000, FloorDb = -60, CeilDb = -6;
// how fast a band falls back, per analysis (~30 a second)
constexpr double BandFall = 0.03;

void fft(std::vector<std::complex<float>> &a)
{
    const auto n = a.size();
    for (size_t i = 1, j = 0; i < n; ++i) {
        size_t bit = n >> 1;
        for (; j & bit; bit >>= 1)
            j ^= bit;
        j ^= bit;
        if (i < j)
            std::swap(a[i], a[j]);
    }
    for (size_t len = 2; len <= n; len <<= 1) {
        const float ang = -2 * std::numbers::pi_v<float> / float(len);
        const std::complex<float> step(std::cos(ang), std::sin(ang));
        for (size_t i = 0; i < n; i += len) {
            std::complex<float> w(1);
            for (size_t k = 0; k < len / 2; ++k) {
                const auto u = a[i + k], v = a[i + k + len / 2] * w;
                a[i + k] = u + v;
                a[i + k + len / 2] = u - v;
                w *= step;
            }
        }
    }
}

// A-weighting in dB: how loud a frequency sounds, so the tone readout picks
// what you hear (a voice, a lead) rather than the bass that carries the energy
double aWeight(double f)
{
    const double f2 = f * f;
    const double ra = (12194.0 * 12194.0 * f2 * f2)
        / ((f2 + 20.6 * 20.6) * std::sqrt((f2 + 107.7 * 107.7) * (f2 + 737.9 * 737.9)) * (f2 + 12194.0 * 12194.0));
    return 20 * std::log10(ra) + 2.0;
}

std::once_flag pwInit;
} // namespace

struct AudioMeter::Listener {
    AudioMeter *meter = nullptr;
    pw_stream *stream = nullptr;
    spa_hook hook{};
    pw_stream_events events{};
};

namespace {
void onProcess(void *data)
{
    auto *l = static_cast<AudioMeter::Listener *>(data);
    pw_buffer *b = pw_stream_dequeue_buffer(l->stream);
    if (!b)
        return;
    const spa_data &d = b->buffer->datas[0];
    if (d.data && d.chunk) {
        const uint32_t offset = std::min(d.chunk->offset, d.maxsize);
        const uint32_t size = std::min(d.chunk->size, d.maxsize - offset);
        const auto *samples = reinterpret_cast<const float *>(static_cast<const uint8_t *>(d.data) + offset);
        l->meter->feed(samples, int(size / (sizeof(float) * 2)), 2);
    }
    pw_stream_queue_buffer(l->stream, b);
}

void onStateChanged(void *data, pw_stream_state, pw_stream_state state, const char *)
{
    static_cast<AudioMeter::Listener *>(data)->meter->setStreamState(state == PW_STREAM_STATE_STREAMING);
}
} // namespace

AudioMeter::AudioMeter(QObject *parent)
    : QObject(parent)
    , m_ring(FftSize, 0.0f)
{
    m_bands = QList<qreal>(m_bandCount, 0.0);
    m_timer.setInterval(TickMs);
    m_timer.setTimerType(Qt::PreciseTimer);
    connect(&m_timer, &QTimer::timeout, this, &AudioMeter::tick);
}

AudioMeter::~AudioMeter()
{
    stop();
}

void AudioMeter::setActive(bool active)
{
    if (active == m_active)
        return;
    m_active = active;
    if (active)
        start();
    else
        stop();
    Q_EMIT activeChanged();
}

void AudioMeter::setBandCount(int count)
{
    count = std::clamp(count, 1, 128);
    if (count == m_bandCount)
        return;
    m_bandCount = count;
    m_bands = QList<qreal>(count, 0.0);
    Q_EMIT bandCountChanged();
    Q_EMIT bandsChanged();
}

void AudioMeter::start()
{
    std::call_once(pwInit, [] { pw_init(nullptr, nullptr); });

    m_loop = pw_thread_loop_new("criticality-meter", nullptr);
    if (!m_loop)
        return;
    m_listener = std::make_unique<Listener>();
    m_listener->meter = this;
    m_listener->events.version = PW_VERSION_STREAM_EVENTS;
    m_listener->events.process = onProcess;
    m_listener->events.state_changed = onStateChanged;

    // Capture the default output's monitor (stream.capture.sink), following
    // it when the default changes. Passive: the link never wakes the output.
    auto *props = pw_properties_new(PW_KEY_MEDIA_TYPE, "Audio", PW_KEY_MEDIA_CATEGORY, "Capture", PW_KEY_MEDIA_ROLE, "Music",
                                    PW_KEY_STREAM_CAPTURE_SINK, "true", PW_KEY_NODE_PASSIVE, "true", PW_KEY_NODE_LATENCY, "1024/48000",
                                    PW_KEY_APP_NAME, "Criticality Shell", PW_KEY_NODE_NAME, "criticality-meter",
                                    PW_KEY_NODE_DESCRIPTION, "Criticality Shell level meters", nullptr);

    pw_thread_loop_lock(m_loop);
    m_stream = pw_stream_new_simple(pw_thread_loop_get_loop(m_loop), "criticality-meter", props, &m_listener->events, m_listener.get());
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
        pw_stream_connect(m_stream, PW_DIRECTION_INPUT, PW_ID_ANY,
                          static_cast<pw_stream_flags>(PW_STREAM_FLAG_AUTOCONNECT | PW_STREAM_FLAG_MAP_BUFFERS), params, 1);
    }
    pw_thread_loop_unlock(m_loop);
    pw_thread_loop_start(m_loop);
    m_timer.start();
}

void AudioMeter::stop()
{
    m_timer.stop();
    if (m_loop) {
        pw_thread_loop_lock(m_loop);
        if (m_stream)
            pw_stream_destroy(m_stream);
        pw_thread_loop_unlock(m_loop);
        pw_thread_loop_stop(m_loop);
        pw_thread_loop_destroy(m_loop);
    }
    m_stream = nullptr;
    m_loop = nullptr;
    m_listener.reset();
    m_streaming = false;

    // drop the needles and bars at once: nothing is being measured
    {
        std::lock_guard g(m_lock);
        std::fill(m_ring.begin(), m_ring.end(), 0.0f);
        m_sumSq[0] = m_sumSq[1] = 0;
        m_peak[0] = m_peak[1] = 0;
        m_count = 0;
        m_fresh = false;
    }
    for (int c = 0; c < 2; ++c) {
        m_needle[c] = m_velocity[c] = m_rms[c] = 0;
        m_peakHold[c] = 0;
    }
    m_bands.fill(0.0);
    m_tone = 0;
    Q_EMIT levelsChanged();
    Q_EMIT bandsChanged();
    if (m_connected) {
        m_connected = false;
        Q_EMIT connectedChanged();
    }
}

void AudioMeter::setStreamState(bool streaming)
{
    m_streaming = streaming;
}

void AudioMeter::feed(const float *samples, int frames, int channels)
{
    std::lock_guard g(m_lock);
    for (int i = 0; i < frames; ++i) {
        const float l = samples[i * channels];
        const float r = channels > 1 ? samples[i * channels + 1] : l;
        m_sumSq[0] += double(l) * l;
        m_sumSq[1] += double(r) * r;
        m_peak[0] = std::max(m_peak[0], std::abs(l));
        m_peak[1] = std::max(m_peak[1], std::abs(r));
        m_ring[m_ringPos] = 0.5f * (l + r);
        m_ringPos = (m_ringPos + 1) % FftSize;
    }
    m_count += frames;
    m_fresh = true;
}

void AudioMeter::tick()
{
    if (m_streaming != m_connected) {
        m_connected = m_streaming;
        Q_EMIT connectedChanged();
    }

    double sumSq[2];
    float peak[2];
    int count;
    {
        std::lock_guard g(m_lock);
        sumSq[0] = m_sumSq[0];
        sumSq[1] = m_sumSq[1];
        peak[0] = m_peak[0];
        peak[1] = m_peak[1];
        count = m_count;
        m_sumSq[0] = m_sumSq[1] = 0;
        m_peak[0] = m_peak[1] = 0;
        m_count = 0;
    }

    bool changed = false;
    for (int c = 0; c < 2; ++c) {
        // no samples this tick (paused, or between buffers): hold the last
        // reading briefly, then read silence
        if (count > 0)
            m_rms[c] = std::sqrt(sumSq[c] / count);
        else if (m_quiet > 4)
            m_rms[c] = 0;
        const double target = std::min(m_rms[c] / ZeroVu, 2.0);

        double x = m_needle[c], v = m_velocity[c];
        // 1 ms steps: stable for the stiff spring, cheap for two needles
        for (int s = 0; s < TickMs; ++s) {
            const double a = Omega * Omega * (target - x) - 2 * Zeta * Omega * v;
            v += a * 0.001;
            x += v * 0.001;
            if (x > PinHigh) {
                x = PinHigh;
                v = std::min(v, 0.0);
            } else if (x < 0) {
                x = 0;
                v = std::max(v, 0.0);
            }
        }
        if (std::abs(x) < 1e-4 && std::abs(v) < 1e-3 && target == 0)
            x = v = 0;
        if (std::abs(x - m_needle[c]) > 1e-5)
            changed = true;
        m_needle[c] = x;
        m_velocity[c] = v;

        const int hold = peak[c] >= PeakLevel ? PeakHoldTicks : std::max(0, m_peakHold[c] - 1);
        if ((hold > 0) != (m_peakHold[c] > 0))
            changed = true;
        m_peakHold[c] = hold;
    }
    m_quiet = count > 0 ? 0 : m_quiet + 1;
    if (changed)
        Q_EMIT levelsChanged();

    if (++m_tick % 2 == 0)
        analyse();
}

void AudioMeter::analyse()
{
    bool fresh;
    std::vector<std::complex<float>> buf(FftSize);
    {
        std::lock_guard g(m_lock);
        fresh = m_fresh;
        m_fresh = false;
        // oldest sample first, through a Hann window
        for (int i = 0; i < FftSize; ++i) {
            const float w = 0.5f - 0.5f * std::cos(2 * std::numbers::pi_v<float> * float(i) / float(FftSize - 1));
            buf[i] = m_ring[(m_ringPos + i) % FftSize] * w;
        }
    }
    const bool idle = std::all_of(m_bands.cbegin(), m_bands.cend(), [](qreal b) { return b == 0; }) && m_tone == 0;
    if (!fresh && idle)
        return;
    if (!fresh) {
        // nothing new (paused): let what's there fall away
        std::fill(buf.begin(), buf.end(), std::complex<float>(0));
        std::lock_guard g(m_lock);
        std::fill(m_ring.begin(), m_ring.end(), 0.0f);
    }

    fft(buf);
    const double binHz = double(Rate) / FftSize;
    // amplitude of a full-scale sine through the Hann window: N / 4
    auto amp = [&](int k) { return std::abs(buf[k]) * 4.0 / FftSize; };
    auto toDb = [](double a) { return 20 * std::log10(std::max(a, 1e-9)); };

    bool changed = false;
    const int n = m_bandCount;
    for (int b = 0; b < n; ++b) {
        const double f0 = LowHz * std::pow(HighHz / LowHz, double(b) / n);
        const double f1 = LowHz * std::pow(HighHz / LowHz, double(b + 1) / n);
        int k0 = int(std::floor(f0 / binHz)), k1 = int(std::ceil(f1 / binHz));
        k1 = std::max(k1, k0 + 1);
        double a = 0;
        for (int k = k0; k < k1 && k < FftSize / 2; ++k)
            a = std::max(a, amp(k));
        const double target = std::clamp((toDb(a) - FloorDb) / (CeilDb - FloorDb), 0.0, 1.0);
        const double old = m_bands[b];
        double next = target > old ? old + (target - old) * 0.7 : std::max(target, old - BandFall);
        if (next < 0.005)
            next = 0;
        if (std::abs(next - old) > 1e-4) {
            m_bands[b] = next;
            changed = true;
        }
    }

    // the loudest-sounding frequency, 40 Hz..8 kHz, refined between bins
    int best = -1;
    double bestDb = -1e9;
    for (int k = int(LowHz / binHz) + 1; k < int(8000 / binHz); ++k) {
        const double db = toDb(amp(k)) + aWeight(k * binHz);
        if (db > bestDb) {
            bestDb = db;
            best = k;
        }
    }
    qreal tone = 0;
    if (best > 0 && toDb(amp(best)) > -55) {
        const double a = toDb(amp(best - 1)), b = toDb(amp(best)), c = toDb(amp(best + 1));
        const double den = a - 2 * b + c;
        const double delta = den != 0 ? std::clamp(0.5 * (a - c) / den, -0.5, 0.5) : 0;
        tone = (best + delta) * binHz;
    }
    if (std::abs(tone - m_tone) > 0.5) {
        m_tone = tone;
        changed = true;
    }

    if (changed)
        Q_EMIT bandsChanged();
}
