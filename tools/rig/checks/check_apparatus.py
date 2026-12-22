# tools/rig/checks/check_apparatus.py
"""The apparatus rack as a picker: what's typed puts the best answers
first, the plate keeps its height while a search thins the keys, and the
picked key is lit lighter than the rest with a legend that reads."""

RIG = {"group": "apparatus", "timeout": 120}

RACK = "root.panel('apps', '')"


def _open(rig):
    rig.ipc("apps", "open")
    rig.wait_plate("apps")
    rig.wait_probe(RACK + ".reveal", 1)


def _found(rig, query):
    rig.probe("%s.query = %s" % (RACK, '"%s"' % query))
    return rig.probe(RACK + ".shown.map(a => a.key)")


def check_ranked(rig):
    """A name that starts with what's typed beats a key that only goes by
    it; initials find a key; nothing typed is the rack's order."""
    _open(rig)
    try:
        assert _found(rig, "net")[:2] == ["network", "netmon"], _found(rig, "net")
        assert _found(rig, "sl")[0] == "shiftlog", _found(rig, "sl")
        assert _found(rig, "el")[0] == "notifs", _found(rig, "el")
        assert _found(rig, "time")[0] == "timer", _found(rig, "time")
        # every word typed somewhere still finds (the oldest rule)
        assert "netmon" in _found(rig, "traffic"), _found(rig, "traffic")
        assert _found(rig, "zzzz") == []
        every = rig.probe(RACK + ".rack.available.map(a => a.key)")
        assert _found(rig, "") == every
    finally:
        rig.ipc("apps", "close")


def check_height_kept(rig):
    """The plate is as tall with two keys found, or none, as with all."""
    _open(rig)
    try:
        full = rig.probe(RACK + ".bodyHeight")
        for q in ("net", "zzzz"):
            _found(rig, q)
            rig.wait_probe(RACK + ".shown.length", lambda n: n < 5)
            assert rig.probe(RACK + ".bodyHeight") == full, (q, rig.probe(RACK + ".bodyHeight"), full)
    finally:
        rig.ipc("apps", "close")


def check_pick_lit(rig):
    """For every lamp in every scheme: the lit face stands 2:1 from a key
    at rest, and its legend reads on it 4.5:1."""
    schemes = rig.probe("Object.keys(Colours.builtins)")
    assert len(schemes) > 4, schemes
    # (a scheme picked in the launcher would win over the file's)
    rig.probe("Colours.picked = ''")
    try:
        for scheme in schemes:
            rig.write_config({"appearance": {"scheme": scheme}})
            rig.wait_probe("Colours.current", scheme)
            lamps = rig.probe(RACK + ".rack.apps.map(a => [a.key, Colours.contrast(Colours.lampLit(a.lamp), Colours.surfaceContainer),"
                              " Colours.contrast(Colours.lampLit(a.lamp), Colours.lampInk(a.lamp)),"
                              " Colours.contrast(Colours.lampLit(a.lamp), Colours.mix(Colours.surfaceContainer, a.lamp, 0.5))])")
            for key, lift, ink, drift in lamps:
                assert lift >= 2, (scheme, key, lift)
                assert ink >= 4.5, (scheme, key, ink)
                # the lamp's own hue is kept, not given up for the text's
                assert drift < 3, (scheme, key, drift)
    finally:
        rig.write_config({"appearance": {"scheme": "dark"}})
