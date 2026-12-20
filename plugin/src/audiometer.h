// plugin/src/audiometer.h
// SPDX-License-Identifier: GPL-3.0-only
#pragma once

#include <QList>
#include <QObject>
#include <QTimer>
#include <QtQml/qqmlregistration.h>

#include <atomic>
#include <memory>
#include <mutex>
#include <vector>

struct pw_thread_loop;
struct pw_stream;

// What the speakers are playing, measured: a PipeWire capture of the
// default output's monitor, read only while `active` (the stream exists only
// then, so nothing is captured, and nothing shows in a mixer, otherwise).
// The stream is passive, so it never keeps an idle output awake.
//
//   left, right   VU readings: RMS as a ratio of the 0 VU level (-18 dBFS,
//                 the EBU alignment level), through VU-meter ballistics (a
//                 needle that reaches 99% in 300 ms and overshoots ~1.5%).
//                 1 is 0 VU; a meter's scale runs to 1.413 (+3 VU).
//   peakLeft/Right  a sample came within 1 dB of full scale lately (held
//                 ~400 ms): the peak lamp.
//   bands         `bandCount` levels, 0..1, log-spaced 40 Hz..16 kHz:
//                 the spectrum, rising at once and falling back slowly.
//   tone          the strongest frequency in Hz, 0 when it's quiet.
class AudioMeter : public QObject
{
    Q_OBJECT
    QML_ELEMENT
    Q_PROPERTY(bool active READ active WRITE setActive NOTIFY activeChanged)
    Q_PROPERTY(bool connected READ connected NOTIFY connectedChanged)
    Q_PROPERTY(int bandCount READ bandCount WRITE setBandCount NOTIFY bandCountChanged)
    Q_PROPERTY(qreal left READ left NOTIFY levelsChanged)
    Q_PROPERTY(qreal right READ right NOTIFY levelsChanged)
    Q_PROPERTY(bool peakLeft READ peakLeft NOTIFY levelsChanged)
    Q_PROPERTY(bool peakRight READ peakRight NOTIFY levelsChanged)
    Q_PROPERTY(QList<qreal> bands READ bands NOTIFY bandsChanged)
    Q_PROPERTY(qreal tone READ tone NOTIFY bandsChanged)

public:
    // the PipeWire callbacks' context
    struct Listener;

    explicit AudioMeter(QObject *parent = nullptr);
    ~AudioMeter() override;

    bool active() const { return m_active; }
    void setActive(bool active);
    bool connected() const { return m_connected; }
    int bandCount() const { return m_bandCount; }
    void setBandCount(int count);
    qreal left() const { return m_needle[0]; }
    qreal right() const { return m_needle[1]; }
    bool peakLeft() const { return m_peakHold[0] > 0; }
    bool peakRight() const { return m_peakHold[1] > 0; }
    QList<qreal> bands() const { return m_bands; }
    qreal tone() const { return m_tone; }

    // called on PipeWire's thread
    void feed(const float *samples, int frames, int channels);
    void setStreamState(bool streaming);

Q_SIGNALS:
    void activeChanged();
    void connectedChanged();
    void bandCountChanged();
    void levelsChanged();
    void bandsChanged();

private:
    void start();
    void stop();
    void tick();
    void analyse();

    bool m_active = false;
    bool m_connected = false;
    int m_bandCount = 24;

    pw_thread_loop *m_loop = nullptr;
    pw_stream *m_stream = nullptr;
    std::unique_ptr<Listener> m_listener;

    // shared with the PipeWire thread
    std::mutex m_lock;
    std::vector<float> m_ring; // mono mix, the last FftSize samples
    int m_ringPos = 0;
    double m_sumSq[2] = {0, 0};
    float m_peak[2] = {0, 0};
    int m_count = 0;
    bool m_fresh = false;
    std::atomic<bool> m_streaming{false};

    // main thread
    QTimer m_timer;
    double m_rms[2] = {0, 0};
    double m_needle[2] = {0, 0};
    double m_velocity[2] = {0, 0};
    int m_peakHold[2] = {0, 0};
    QList<qreal> m_bands;
    qreal m_tone = 0;
    int m_tick = 0;
    int m_quiet = 0;
};
