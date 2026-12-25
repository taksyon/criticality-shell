# tools/rig/checks/check_widget_pendant.py
"""PENDANT STATION, the desk widget of the keys that start what you pick
for them (modules/widgets/PendantStation.qml).

Until the widget is built this holds its placeholder to little: its name
is on it, and the tab of the bank that is up stands taller than the other
two. Its builder's checks go here: docs/dev/recipes.md, "Add a widget",
says how, and check_widget_lattice.py is the model."""

import widgets

RIG = dict(widgets.RIG)

KEY = "pendant"
WIN = widgets.win(KEY)


def check_it_says_its_name(rig):
    """Out, the widget has its name on its body."""
    mark = rig.mark()
    with widgets.out(rig, KEY, at=(700, 300)):
        legend = rig.probe(WIN + ".legend")
        assert legend == "PENDANT STATION", legend
        assert widgets.spot(rig, KEY, "text", legend), "%r is not on the widget" % legend
    assert not rig.log_errors(since=mark), rig.log_errors(since=mark)


def check_the_bank_that_is_up_stands_taller(rig):
    """The tab of the bank kept in the widget's state reaches the top of
    the window, and the other two stop 14 design px short of it."""
    tabs = [62, 166, 270]
    try:
        with widgets.out(rig, KEY, at=(700, 300)):
            for bank in (2, 0, 1):
                assert rig.probe("Widgets.setState('pendant', 'bank', %d)" % bank) is True
                rig.wait_probe(WIN + ".bank", bank, 5)
                rig.wait_still(widgets.box(rig, KEY))
                up = [not widgets.magenta(rig.pixel(*widgets.design(rig, KEY, x, 7))) for x in tabs]
                assert up == [n == bank for n in range(3)], "bank %d: the tabs that reach the top are %s" % (bank, up)
    finally:
        rig.probe("Widgets.setState('pendant', 'bank', null)")
