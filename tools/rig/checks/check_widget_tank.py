# tools/rig/checks/check_widget_tank.py
"""DECAY TANK, the desk widget of the timer
(modules/widgets/DecayTank.qml).

Until the widget is built this holds its placeholder to little: its name
is on it, and its neck is open to the desktop while the timer stands and
glass while it runs. Its builder's checks go here: docs/dev/recipes.md,
"Add a widget", says how, and check_widget_lattice.py is the model."""

import widgets

RIG = dict(widgets.RIG)

KEY = "tank"
WIN = widgets.win(KEY)


def check_it_says_its_name(rig):
    """Out, the widget has its name on its body."""
    mark = rig.mark()
    with widgets.out(rig, KEY, at=(700, 300)):
        legend = rig.probe(WIN + ".legend")
        assert legend == "DECAY TANK", legend
        assert widgets.spot(rig, KEY, "text", legend), "%r is not on the widget" % legend
    assert not rig.log_errors(since=mark), rig.log_errors(since=mark)


def check_the_neck_opens_and_shuts(rig):
    """Standing, the slot across the neck shows the desktop; running, the
    neck is glass."""
    with widgets.out(rig, KEY, at=(700, 300)):
        neck = widgets.design(rig, KEY, 110, 190)
        assert rig.probe(WIN + ".running") is False
        rig.wait_for(lambda: widgets.magenta(rig.pixel(*neck)), 5, what="the desktop through the neck")
        rig.probe(WIN + ".running = true")
        rig.wait_for(lambda: not widgets.magenta(rig.pixel(*neck)), 5, what="the neck glass")
