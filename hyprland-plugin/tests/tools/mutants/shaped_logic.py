# hyprland-plugin/tests/tools/mutants/shaped_logic.py
# Faults for ShapedLogic.hpp, one for each rule its tests are there to
# hold. mutate.py has the format. When the header changes under one of
# them, the mutant is reported as not applied: bring its text up to date.
TARGET = "ShapedLogic.hpp"
BUILD = ["tests/shaped_logic_test.cpp"]
MUTANTS = {
    "name-anywhere": ('name.starts_with("hyprshapes ")', 'name.contains("hyprshapes ")'),
    "name-without-its-space": ('name.starts_with("hyprshapes ")', 'name.starts_with("hyprshapes")'),
    "undecorated-counts": ("!w.decorated || w.x11", "w.x11"),
    "x11-counts": ("|| w.x11 ||", "||"),
    "grouped-counts": ("|| w.grouped ||", "||"),
    "fullscreen-counts": (" || w.fullscreen)", ")"),
    "maximised-always": ("return o.onMaximised;", "return true;"),
    "maximised-as-tiled": ("return o.onMaximised;", "return o.onTiled;"),
    "tiled-always": ("return w.floating || o.onTiled;", "return true;"),
    "tiled-never": ("return w.floating || o.onTiled;", "return w.floating;"),
}
