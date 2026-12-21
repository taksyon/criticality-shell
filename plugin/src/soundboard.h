// plugin/src/soundboard.h
// SPDX-License-Identifier: GPL-3.0-only
#pragma once

#include <QHash>
#include <QObject>
#include <QString>
#include <QTimer>
#include <QtQml/qqmlregistration.h>

#include <atomic>
#include <memory>
#include <mutex>
#include <vector>

struct pw_thread_loop;
struct pw_stream;

// The shell's sounds: short WAV files from `directory`, mixed into one
// PipeWire playback stream. A sound is read the first time it's played and
// kept; playing it is then a few samples' wait (no process to start, no
// stream to open). The stream is made at the first sound and paused once
// nothing has sounded for a moment, so an idle shell holds no output awake.
//
//   play(name, gain, delayMs, patient)
//                              once, `delayMs` from now
//   loop(name, gain)           round and round until stopped (one per name)
//   stop(name)                 fades out whatever is sounding of that name
//
//   prime()                    wakes the output ahead of a sound
//
// An output that has gone to sleep can take most of a second to wake. A
// sound that waited that long is let go, a click that late answers nothing,
// unless it is `patient`: an announcement (a toast, the charger), which is
// worth hearing late. prime() is for when a click is likely soon (the
// pointer has come onto the bar), so the output is awake by then.
//
// `name` is the file's name without ".wav". 16-bit PCM or 32-bit float, mono
// or stereo, any rate (resampled to 48 kHz as it's read).
class SoundBoard : public QObject
{
    Q_OBJECT
    QML_ELEMENT
    Q_PROPERTY(QString directory READ directory WRITE setDirectory NOTIFY directoryChanged)
    Q_PROPERTY(qreal volume READ volume WRITE setVolume NOTIFY volumeChanged)
    // playback rate: 2 plays every sound twice as fast (and an octave up)
    Q_PROPERTY(qreal speed READ speed WRITE setSpeed NOTIFY speedChanged)

public:
    struct Listener;
    using Clip = std::shared_ptr<const std::vector<float>>;

    explicit SoundBoard(QObject *parent = nullptr);
    ~SoundBoard() override;

    QString directory() const { return m_directory; }
    void setDirectory(const QString &directory);
    qreal volume() const { return m_volume.load(); }
    void setVolume(qreal volume);
    qreal speed() const { return m_speed.load(); }
    void setSpeed(qreal speed);

    Q_INVOKABLE bool play(const QString &name, qreal gain = 1, int delayMs = 0, bool patient = false);
    Q_INVOKABLE void prime();
    Q_INVOKABLE bool loop(const QString &name, qreal gain = 1);
    Q_INVOKABLE void stop(const QString &name);
    Q_INVOKABLE void stopAll();
    // whether the directory holds that sound (asked quietly)
    Q_INVOKABLE bool has(const QString &name);
    // seconds as heard at the current speed; 0 for a sound that isn't there
    Q_INVOKABLE qreal duration(const QString &name);
    // seconds, as heard, until the first sound in it ends (where it first
    // falls quiet after sounding): a horn's beep, against the gap after it
    Q_INVOKABLE qreal firstSound(const QString &name);

    // called on PipeWire's thread
    void mix(float *out, int frames);
    void setBroken() { m_broken = true; }

Q_SIGNALS:
    void directoryChanged();
    void volumeChanged();
    void speedChanged();

private:
    struct Voice {
        Clip clip;
        uint id = 0;
        // in the clip's frames, fractional when the speed isn't 1;
        // negative: output frames still to wait
        double pos = 0;
        float gain = 1;
        bool looping = false;
        int fade = -1; // frames of fade-out left, -1 when not fading
        qint64 queuedAt = 0; // ms, steady clock
        bool started = false;
        bool patient = false; // plays however long the output took to wake
    };

    Clip clip(const QString &name, bool expected = true);
    bool add(const QString &name, qreal gain, int delayMs, bool looping, bool patient = false);
    bool wake();
    void sleep();
    void teardown();
    void idleCheck();

    QString m_directory;
    std::atomic<float> m_volume{1.0f};
    std::atomic<float> m_speed{1.0f};
    QHash<QString, Clip> m_clips;
    QHash<QString, uint> m_ids;
    QHash<uint, qint64> m_lastPlayed;

    pw_thread_loop *m_loop = nullptr;
    pw_stream *m_stream = nullptr;
    std::unique_ptr<Listener> m_listener;
    bool m_awake = false;
    std::atomic<bool> m_broken{false};
    qint64 m_failedAt = 0;

    // shared with the PipeWire thread
    std::mutex m_lock;
    std::vector<Voice> m_voices;

    QTimer m_idle;
    int m_quiet = 0;
};
