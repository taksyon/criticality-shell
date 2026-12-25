// plugin/src/picturebudget.cpp
// SPDX-License-Identifier: GPL-3.0-only
#include "picturebudget.h"

PictureBudget::Allowance PictureBudget::left() const
{
    return {qMax(0, kMostPictures - m_used.pictures), qMax<qint64>(0, kMostPixels - m_used.pixels), 0};
}

void PictureBudget::take(const Allowance &spent)
{
    if (spent.pictures == 0 && spent.pixels == 0 && spent.refused == 0)
        return;
    m_used.pictures += spent.pictures;
    m_used.pixels += spent.pixels;
    m_used.refused += spent.refused;
    emit changed();
}

void PictureBudget::give(const Allowance &spent)
{
    if (spent.pictures == 0 && spent.pixels == 0 && spent.refused == 0)
        return;
    m_used.pictures = qMax(0, m_used.pictures - spent.pictures);
    m_used.pixels = qMax<qint64>(0, m_used.pixels - spent.pixels);
    m_used.refused = qMax(0, m_used.refused - spent.refused);
    emit changed();
}
