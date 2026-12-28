// plugin/src/jackwatch.cpp
// SPDX-License-Identifier: GPL-3.0-only
#include "jackwatch.h"

#include <QSocketNotifier>

#include <alsa/asoundlib.h>
#include <poll.h>

namespace {

bool jackOn(snd_ctl_t *ctl, unsigned numid)
{
    snd_ctl_elem_value_t *value;
    snd_ctl_elem_value_alloca(&value);
    snd_ctl_elem_value_set_numid(value, numid);
    return snd_ctl_elem_read(ctl, value) >= 0 && snd_ctl_elem_value_get_boolean(value, 0) != 0;
}

} // namespace

JackWatch::JackWatch(QObject *parent)
    : QObject(parent)
{
}

JackWatch::~JackWatch()
{
    close();
}

void JackWatch::close()
{
    for (const auto &card : m_cards) {
        card->notifiers.clear();
        snd_ctl_close(card->ctl);
    }
    m_cards.clear();
    m_jacks.clear();
}

void JackWatch::open()
{
    close();
    int number = -1;
    while (snd_card_next(&number) >= 0 && number >= 0) {
        snd_ctl_t *ctl = nullptr;
        if (snd_ctl_open(&ctl, QByteArray("hw:" + QByteArray::number(number)).constData(), SND_CTL_NONBLOCK | SND_CTL_READONLY) < 0)
            continue;
        auto card = std::make_unique<Card>();
        card->ctl = ctl;

        snd_ctl_card_info_t *info;
        snd_ctl_card_info_alloca(&info);
        const QString id = snd_ctl_card_info(ctl, info) >= 0 ? QString::fromUtf8(snd_ctl_card_info_get_id(info)) : QString::number(number);

        snd_ctl_elem_list_t *list;
        snd_ctl_elem_list_alloca(&list);
        if (snd_ctl_elem_list(ctl, list) >= 0 && snd_ctl_elem_list_alloc_space(list, snd_ctl_elem_list_get_count(list)) >= 0) {
            if (snd_ctl_elem_list(ctl, list) >= 0) {
                for (unsigned i = 0; i < snd_ctl_elem_list_get_used(list); ++i) {
                    const QString name = QString::fromUtf8(snd_ctl_elem_list_get_name(list, i));
                    if (snd_ctl_elem_list_get_interface(list, i) != SND_CTL_ELEM_IFACE_CARD || !name.endsWith(QLatin1String(" Jack")))
                        continue;
                    const unsigned numid = snd_ctl_elem_list_get_numid(list, i);
                    card->numids << numid;
                    card->at << int(m_jacks.size());
                    m_jacks << portmap::RawJack{id, name, jackOn(ctl, numid)};
                }
            }
            snd_ctl_elem_list_free_space(list);
        }
        // (a card without a jack has nothing to say)
        if (card->numids.isEmpty() || snd_ctl_subscribe_events(ctl, 1) < 0) {
            snd_ctl_close(ctl);
            continue;
        }
        std::vector<pollfd> fds(size_t(std::max(0, snd_ctl_poll_descriptors_count(ctl))));
        snd_ctl_poll_descriptors(ctl, fds.data(), unsigned(fds.size()));
        Card *own = card.get();
        for (const pollfd &p : fds) {
            auto notifier = std::make_unique<QSocketNotifier>(p.fd, QSocketNotifier::Read);
            connect(notifier.get(), &QSocketNotifier::activated, this, [this, own] { heard(own); });
            card->notifiers.push_back(std::move(notifier));
        }
        m_cards.push_back(std::move(card));
    }
}

void JackWatch::heard(Card *card)
{
    snd_ctl_event_t *event;
    snd_ctl_event_alloca(&event);
    bool any = false;
    int got = 0;
    while ((got = snd_ctl_read(card->ctl, event)) > 0) {
        if (snd_ctl_event_get_type(event) != SND_CTL_EVENT_ELEM)
            continue;
        const qsizetype i = card->numids.indexOf(snd_ctl_event_elem_get_numid(event));
        if (i < 0)
            continue;
        const bool on = jackOn(card->ctl, card->numids.at(i));
        any = any || on != m_jacks.at(card->at.at(i)).on;
        m_jacks[card->at.at(i)].on = on;
    }
    if (got < 0 && got != -EAGAIN && got != -EINTR) {
        // the card is gone: its socket would say so for ever (udev's word of
        // it has the rest opened anew)
        for (const auto &n : card->notifiers)
            n->setEnabled(false);
        for (const int at : std::as_const(card->at)) {
            any = any || m_jacks.at(at).on;
            m_jacks[at].on = false;
        }
    }
    if (any)
        Q_EMIT changed();
}
