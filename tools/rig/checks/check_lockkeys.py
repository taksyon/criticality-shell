# tools/rig/checks/check_lockkeys.py
"""The bar's Caps and Num Lock lamps read the keyboard LEDs only while the
screens are on, and read them again the moment they come back."""

LAMPS = "root.find(null, 'lockKeysPolling', %s)"


def _polling(rig, want):
    return rig.probe("(%s) !== null" % (LAMPS % ("true" if want else "false")))


def check_lock_lamps_rest_with_screens_off(rig):
    rig.wait_for(lambda: _polling(rig, True), 10, what="the lock lamps polled with the screens on")
    try:
        rig.probe("Idle.screensOff = true")
        rig.wait_for(lambda: _polling(rig, False) and not _polling(rig, True), 5, what="no lock lamps polled with the screens off")
    finally:
        rig.probe("Idle.screensOff = false")
    rig.wait_for(lambda: _polling(rig, True), 5, what="the lock lamps polled again")
