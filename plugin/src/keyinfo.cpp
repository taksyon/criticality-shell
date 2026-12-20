// plugin/src/keyinfo.cpp
// SPDX-License-Identifier: GPL-3.0-only
#include "keyinfo.h"

#include <QMetaEnum>

#include <xkbcommon/xkbcommon.h>

QString KeyInfo::keysymName(quint32 keysym) const
{
    if (keysym == 0)
        return {};
    char name[96];
    const int n = xkb_keysym_get_name(keysym, name, sizeof name);
    return n > 0 ? QString::fromUtf8(name) : QString();
}

QString KeyInfo::qtKeyName(int key) const
{
    const char *name = QMetaEnum::fromType<Qt::Key>().valueToKey(key);
    if (!name)
        return {};
    const QString s = QString::fromLatin1(name);
    return s.startsWith(QLatin1String("Key_")) ? s.mid(4) : s;
}
