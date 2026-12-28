// plugin/src/jackwatch.h
// SPDX-License-Identifier: GPL-3.0-only
#pragma once

#include "portscan.h"

#include <QList>
#include <QObject>

#include <memory>
#include <vector>

class QSocketNotifier;
typedef struct _snd_ctl snd_ctl_t;

// The sound cards' jack controls ("Headphone Jack"), each on or off, from
// ALSA's control interface: every card there is, by its events and never
// by a timer. Any user who may use the sound cards may read them.
class JackWatch : public QObject
{
    Q_OBJECT

public:
    explicit JackWatch(QObject *parent = nullptr);
    ~JackWatch() override;

    // open every card anew (one came or went) and read its jacks
    void open();
    void close();
    const QList<portmap::RawJack> &jacks() const { return m_jacks; }

Q_SIGNALS:
    void changed();

private:
    struct Card {
        snd_ctl_t *ctl = nullptr;
        std::vector<std::unique_ptr<QSocketNotifier>> notifiers;
        QList<unsigned> numids; // of its jacks, and where each is in m_jacks
        QList<int> at;
    };
    void heard(Card *card);

    std::vector<std::unique_ptr<Card>> m_cards;
    QList<portmap::RawJack> m_jacks;
};
