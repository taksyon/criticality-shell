# tools/rig/checks/check_widget_trefoil.py
"""TREFOIL, the desk widget of the plant's readings
(modules/widgets/Trefoil.qml).

Until the widget is built this holds its placeholder to little: its name
is on it. Its builder's checks go here: docs/dev/recipes.md, "Add a
widget", says how, and check_widget_lattice.py is the model."""

import widgets

RIG = dict(widgets.RIG)

KEY = "trefoil"
WIN = widgets.win(KEY)


def check_it_says_its_name(rig):
    """Out, the widget has its name on its body."""
    mark = rig.mark()
    with widgets.out(rig, KEY, at=(700, 300)):
        legend = rig.probe(WIN + ".legend")
        assert legend == "TREFOIL", legend
        assert widgets.spot(rig, KEY, "text", legend), "%r is not on the widget" % legend
    assert not rig.log_errors(since=mark), rig.log_errors(since=mark)
