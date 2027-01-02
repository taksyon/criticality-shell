// modules/settings/Schema.qml
import QtQuick
import qs.config
import qs.services

// What the settings window shows: a field for every key of
// config/Config.qml, with the control it is set by and a line on what it
// does. The key itself (its type, default and docs) is made in Config.qml;
// a field takes its default from there, through assets/shell.default.json
// (Config.defaultOf). tools/check-settings.py says when a key has no field
// here, or a field no key, or one of a kind that doesn't fit the key's type.
//
// A page with `custom` holds no fields: the window shows that page's own
// editor in their place ("scheme": SchemeEditor.qml, "snapshots":
// SnapshotsPane.qml), or one of the other
// windows' panes, whole ("network", "bluetooth", "displays", "plant").
//
// A field: { k: "appearance.fontScale", kind, d: default, label, tip } and,
// by kind:
//   switch, check       a bool
//   spin                a number: min, max, step, decimals (0: an int)
//   slider, dial        a number: min, max, step; settle (a slider that
//                       is set when let go, not along the drag)
//   text                a string: hint (the placeholder), pick (a path:
//                       what the file picker is asked for)
//   combo               a string or number: opts (values, or { v, l }),
//                       free (true: any text may be typed too)
//   radio               a string: opts
//   font                a string: a font family
//   list                a list of strings: opts (what may be added; none:
//                       anything), ordered (false: no up and down keys)
//   ints                a list of ints
//   map                 an object of strings: keyLabel, valueLabel
//   records             a list of objects, a row of fields to each: columns
//                       ([{ k, l: heading, hint, kind: "colour", pick }])
//   json                anything else (a list of objects), typed as JSON:
//                       hint
//
// A setting merged switched off until it has been tried on the real thing
// has a line in `trials` below, by its key: what to try. That is its mark:
// the window lists every such setting on one page, To try, and tags it
// TRIAL where it lives.
QtObject {
    id: root

    function f(kind: string, k: string, label: string, tip: string, more: var): var {
        return Object.assign({
            kind: kind,
            k: k,
            d: Config.defaultOf(k),
            label: label,
            tip: tip
        }, more ?? {});
    }
    function sw(k: string, label: string, tip: string): var {
        return f("switch", k, label, tip);
    }
    function ck(k: string, label: string, tip: string): var {
        return f("check", k, label, tip);
    }
    function sp(k: string, label: string, tip: string, min: real, max: real, step, unit, decimals): var {
        return f("spin", k, label, tip, {
            min: min,
            max: max,
            step: step ?? 1,
            unit: unit ?? "",
            decimals: decimals ?? 0
        });
    }
    function sl(k: string, label: string, tip: string, min: real, max: real, step: real, percent, more): var {
        return f("slider", k, label, tip, Object.assign({
            min: min,
            max: max,
            step: step,
            percent: percent ?? false
        }, more ?? {}));
    }
    // pick: what the file picker is asked for by the key beside the field
    // (services/FilePicker.qml), for a setting that is a path
    function tx(k: string, label: string, tip: string, hint, pick): var {
        return f("text", k, label, tip, {
            hint: hint ?? "",
            pick: pick ?? null
        });
    }
    readonly property var aFolder: ({
            mode: "folder"
        })
    readonly property var aFile: ({
            mode: "open"
        })
    readonly property var aPicture: ({
            mode: "open",
            kinds: ["image/*"],
            kindsName: "Pictures"
        })
    function ls(k: string, label: string, tip: string, more: var): var {
        return f("list", k, label, tip, Object.assign({
            ordered: true
        }, more ?? {}));
    }

    readonly property var alarmKeys: ["outlet", "pressure", "load", "battery", "units", "userUnits", "journal", "trip", "volume", "drive", "burnup", "restart", "charger", "dispatch", "netmon", "ids", "firewall"]

    // Settings that were merged switched off because they could not be
    // tried where they were made (a real finger, a real portal, a real
    // Hyprland): the key, and a line on what to try once it is on. One
    // line here is all a new one needs. Taken out again when it has been
    // tried and its default settled.
    readonly property var trials: ({
            "border.toolsRelease": "With the bay rail as the frame's tools: run a finger on the touchpad to the rail and on to a key, and lift. The key it was lifted from should open, with no tap.",
            "recording.sharePicker": "Restart xdg-desktop-portal-hyprland, then share the screen from a browser or a call: the shell's own plate should ask what to share, not Hyprland's window.",
            "tools.pickKeys": "Turn the pick mode on with another program's window focused and press Escape: it should leave. Then open the launcher and turn the mode on: the launcher should stay out, with the outline following the pointer over it.",
            "tools.soundTrimDefault": "Open a sound file from a file manager or with xdg-open: it should come up in TRIM SOUND. Turned off again, what opened it before should be back.",
            "editor.ownProcess": "Restart the shell, then open the editor and work in it for a while: the bar should stay live whatever the editor does, and its files, keys and windows behave as before.",
            "colours.apps": "Change the scheme with a GTK and a Qt program open: both should follow, and Hyprland's borders too. Turned off, the colours from before should come back.",
            "files.pictureDefault": "Open a picture from a file manager or with xdg-open: it should come up in RADIOGRAPHY, the shell's picture viewer. Turned off again, what opened it before should be back.",
            "files.portal": "Open or save a file from a browser or a Flatpak program: the dialog should be the shell's file picker. It needs the portal set up as well (filePortal.enable).",
            "handover.atLogin": "Log out and in: one plate should come up out of the bottom frame with the work orders open, the checklist's items left and the alarms since the login before. It should not come at a restart of the shell."
        })

    // The first section, Common: the settings most often wanted, on one
    // page. Each is a field of one of the `parts` below, by its key, and
    // that part stays its home: the search, the tree and the table of
    // every setting have it there, once. `as` renames one whose label says
    // too little away from home.
    readonly property var common: [
        {
            title: "Look",
            keys: ["appearance.scheme", "appearance.font", "appearance.fontScale", "appearance.transparency", "appearance.animationSpeed"]
        },
        {
            title: "Wallpaper",
            keys: ["wallpaper.enabled", "wallpaper.directory", "wallpaper.live", "colours.fromWallpaper"]
        },
        {
            title: "Bar and clock",
            keys: ["bar.side", "bar.persistent", "bar.clickToOpen", "bar.clock.twentyFourHour", "bar.clock.showSeconds", "bar.clock.showDate"],
            as: {
                "bar.side": "Bar's side",
                "bar.persistent": "Bar always shown",
                "bar.clock.twentyFourHour": "24-hour clock",
                "bar.clock.showSeconds": "Seconds on the clock",
                "bar.clock.showDate": "Date with the clock"
            }
        },
        {
            title: "Windows",
            keys: ["closeEffect.enabled", "windows.tile", "windows.comeBack"]
        },
        {
            title: "Sounds",
            keys: ["sounds.enabled", "sounds.volume", "sounds.geiger"]
        },
        {
            title: "Notifications",
            keys: ["notifications.timeout", "toasts.enabled"]
        },
        {
            title: "Night light",
            keys: ["nightLight.enabled", "nightLight.night", "nightLight.schedule"],
            as: {
                "nightLight.night": "Warmth at night"
            }
        },
        {
            title: "Weather",
            keys: ["dashboard.weather.location", "dashboard.weather.fahrenheit"]
        },
        {
            title: "Touchpad and mouse",
            keys: ["scroll.speed", "pointer.setSpeed", "pointer.speed"],
            as: {
                "scroll.speed": "Scrolling speed"
            }
        },
        {
            title: "Lock and sleep",
            keys: ["idle.enabled", "idle.lock", "idle.screenOff", "idle.sleep", "lock.fingerprint"],
            as: {
                "lock.fingerprint": "Unlock by fingerprint"
            }
        },
        {
            title: "Battery",
            keys: ["battery.autoSaver", "battery.criticalLevel", "battery.criticalAction"]
        },
        {
            title: "Screenshots and recordings",
            keys: ["screenshot.directory", "screenshot.autoSave", "recording.directory"],
            as: {
                "screenshot.directory": "Screenshots folder",
                "recording.directory": "Recordings folder"
            }
        }
    ]

    // what the window has a tab for: Common, then every part
    readonly property var sections: [
        {
            id: "common",
            title: "Common",
            icon: "star",
            pages: [
                {
                    title: "Common",
                    groups: common.map(g => ({
                                title: g.title,
                                fields: g.keys.map(k => g.as?.[k] ? Object.assign({}, byKey[k], {
                                        label: g.as[k]
                                    }) : byKey[k])
                            }))
                }
            ]
        }
    ].concat(parts).concat([
        {
            // every setting this machine has a value of its own for (its
            // entry of `hosts`): the window fills the page from the file
            id: "machine",
            title: "This machine",
            icon: "computer",
            pages: [
                {
                    title: "This machine",
                    groups: []
                }
            ]
        },
        {
            // every setting of `trials`, each in a box of its own with
            // what to try under it
            id: "trials",
            title: "To try",
            icon: "science",
            pages: [
                {
                    title: "To try",
                    groups: fields.filter(fd => fd.trial).map(fd => ({
                                title: parts[fd.section - 1].title + " · " + fd.label,
                                fields: [fd],
                                note: fd.trial
                            }))
                }
            ]
        }
    ])

    // the parts of the shell, and every setting in its place
    readonly property var parts: [
        {
            id: "appearance",
            title: "Appearance",
            icon: "palette",
            pages: [
                {
                    title: "Look",
                    groups: [
                        {
                            title: "Scheme and type",
                            fields: [
                                f("combo", "appearance.scheme", "Colour scheme", "A bundled scheme, or the path of your own: a Caelestia scheme.json, or a \"name hex\" list (the Colours page saves those). A scheme picked with the launcher's :scheme wins over this until another is picked there.", {
                                    opts: Object.keys(Colours.builtins).concat(Colours.saved),
                                    free: true
                                }),
                                f("combo", "appearance.look", "Look", "Reactor: the control room. Plain: modern and quiet, without the theme. Plain is unfinished: only the control panel follows it yet.", {
                                    opts: ["reactor", "plain"]
                                }),
                                f("font", "appearance.font", "Panel font", "The face of every legend and readout. Pick one with digits of one width, so readouts don't shift as they change."),
                                f("font", "appearance.sansFont", "Launcher font", "App names in the launcher."),
                                f("font", "appearance.iconFont", "Icon font", "The Material Symbols face the glyphs are drawn from."),
                                sl("appearance.fontScale", "Text size", "Multiplies every text size. From 0.85 to 1.1 only the text changes; beyond, the whole shell is drawn larger or smaller with it.", 0.5, 2, 0.05, false, {
                                    settle: true
                                })
                            ]
                        },
                        {
                            title: "Motion",
                            fields: [
                                f("dial", "appearance.animationSpeed", "Animation time", "Multiplies every animation's duration: 2 is twice as slow, 0 turns them off.", {
                                    min: 0,
                                    max: 3,
                                    step: 0.05
                                }),
                                ck("appearance.animateCore", "Spin the core and rings", "The bar's core and its rings turn."),
                                sp("appearance.ambientFps", "Ambient frames", "Frames a second for the motion that never stops (the bar's core, the charge sweep, the live wallpaper). Most of the shell's idle CPU: 20 is smooth enough, 0 holds it all still.", 0, 60, 1, "fps")
                            ]
                        },
                        {
                            title: "Glass",
                            fields: [
                                sl("appearance.transparency", "Transparency", "See-through panels: 0 is solid, 30% lets that much of what's behind show through the frame, bar, drawers and panels. Displays and instruments stay solid.", 0, 0.9, 0.05, true),
                                ck("appearance.blur", "Blur what shows through", "Hyprland blurs what shows through (frosted glass). Only while transparency is above 0; needs Hyprland's Lua config."),
                                ck("appearance.windowBorders", "Window borders in the frame's colour", "Hyprland draws window borders in the colour of the frame's line, the focused window's brighter, following the scheme (the borders only). Off: your Hyprland config's own. Needs Hyprland's Lua config.")
                            ]
                        },
                        {
                            title: "Other programs",
                            fields: [
                                sw("colours.apps", "Colours of other programs", "GTK and Qt programs and Hyprland's window borders and shadow follow the colour scheme, light or dark. Hyprland and open Qt programs change at once. An open GTK program has the new colours when it is started again (Thunar: thunar -q); only GTK 4 ones go from dark to light, or back, while they are open. A file that isn't the shell's is left alone, and it says so. Off: the colours from before. Terminals keep their own.")
                            ]
                        },
                        {
                            title: "Window close",
                            fields: [
                                sw("closeEffect.enabled", "SCRAM close", "A closing window loses its picture like a cut monitor feed: it tears and snows, folds to a line and a dot, and only then goes. Needs the shell's Hyprland plugin (the Home Manager module's hyprland.plugin.enable); without it windows close as usual."),
                                sp("closeEffect.duration", "Duration", "The burst, before the window really goes; scaled by the animation speed, and off at speed 0.", 100, 5000, 50, "ms"),
                                sl("closeEffect.intensity", "Intensity", "How hard the picture breaks up: 0 calm to 3 wild.", 0, 3, 0.1),
                                ck("closeEffect.collapse", "Power off", "The tube powers off at the end: the picture folds to a bright line, the line to a dot that cools."),
                                tx("closeEffect.caption", "Plate", "The annunciator plate lit over the picture until the tube folds; empty for none.", "SCRAM"),
                                ck("closeEffect.flash", "Plate flashes", "The plate flashes instead of burning steady."),
                                tx("closeEffect.sound", "Sound", "Played as it starts: a sound's name (assets/sounds, or your own sounds directory's); empty for none.", "glitch"),
                                ck("closeEffect.themed", "Scheme colours", "Amber phosphor, red and teal fringes, a red plate (and the scheme's dead screen, if the plugin's backdrop_alpha is on). Off: the plugin's own colours, or what your Hyprland config sets.")
                            ]
                        },
                        {
                            title: "Window layout and focus",
                            fields: [
                                ck("windows.tile", "Shell windows tile", "The shell's app windows (files, the editor, the assistant, the shift log and the rest) take a tile as they open. Off, they float, centred, at the size they ask for or the one you last gave them. Windows open now follow at once; the darkroom, the file picker and this window always float. Needs Hyprland's Lua config."),
                                ck("windows.unfocusOnLeave", "Floating windows let go", "A focused floating window loses focus, and shows as inactive, when the pointer leaves it for the bare desktop; coming back over it focuses it again. Only a pointer that was over the window and left: one focused from the keyboard keeps focus until then. Needs the shell's Hyprland plugin and Hyprland's follow_mouse at 1."),
                                ck("windows.comeBack", "Windows come back", "The shell's app windows left open when the shell restarts (its restart key, a rebuild, a crash) open again where they were, showing what they showed. Not after a new login, and not one you closed. Off, only the assistant's window comes back."),
                                ck("windows.standIns", "Places held over a restart", "While the shell restarts, a stand-in with its picture holds the place of each app window that was open until the window is back, so nothing beside it moves. Off, the windows beside them grow into the gap and shrink back. Needs Hyprland's Lua config."),
                                sp("windows.keepAlive", "Keep apps loaded", "How long an app that runs as a process of its own stays loaded after its window is closed, so that it opens again at once. Then it ends and gives its memory back, but never with unsaved work. 0 ends it as the window closes, -1 keeps it. Today that is the text editor, with its own process on.", -1, 1440, 5, "min")
                            ]
                        },
                        {
                            title: "Window resizing",
                            fields: [
                                ck("windows.holdTextOnResize", "Hold text while resizing", "While you drag the edge of the editor, the assistant, the shift log or the grapher, its text keeps its width and re-wraps once, a moment after you stop, fading from the old to the new, instead of on every step. The keys and panels still follow the drag; text past the edge is cut until you let go.")
                            ]
                        },
                        {
                            title: "Text fields",
                            fields: [
                                ck("windows.vimFields", "Vim keys in text fields", "Every text field of the shell's windows and panels but the passwords starts in insert mode, as now; Escape goes to normal mode (h j k l w b e 0 $ gg G, i a I A o O, x dd dw d$ cw cc yy p, u, v, counts) and Escape again does what it did before. The mode shows in the field's corner.")
                            ]
                        },
                        {
                            title: "Window shapes",
                            fields: [
                                ck("windows.shapes.enabled", "Shaped windows", "Windows drawn in a shape (a cross, cut corners, an outline of rectangles) and given it by shaped_rule, a hyprshapes window rule or hl.plugin.hyprshapes.set get their border and pointer area along it. For windows made that way, like the darkroom: an ordinary app's picture is never cut. Off, every window is a rectangle again. Needs the hyprshapes Hyprland plugin."),
                                ck("windows.shapes.border", "Outline", "A border along a shaped window's outline, in Hyprland's border colours (with appearance's window borders, the frame's line colour), and its shadow while Hyprland draws shadows."),
                                ck("windows.shapes.passThrough", "Pointer passes through", "The pointer goes through the empty parts of a shaped window to whatever is underneath: clicks, hover and scrolling reach the window or desktop below. A dragged window dropped over one lands on the shaped window's box, not on what is underneath."),
                                ck("windows.shapes.darkroom", "Darkroom", "The screenshot preview is the shape of its plates and trays: with the pointer passing through, the room round them no longer takes clicks, and blur stays behind the plates."),
                                ck("windows.shapes.darkroomBorder", "Darkroom outline", "The darkroom's plates and trays get the border and shadow too, along their exact edges: the cut corners, the trays' gussets and notches. Off, the plates keep only their own lines. This window's plate and trays go by it too."),
                                ck("windows.shapes.plates", "Plate windows", "The shell's windows drawn as one cut-corner plate (the archive, checksum, converter, QR code, regex, scratch pad, trimmers), and this one with its trays, are that shape: see-through round it, the border and the pointer area along its corners."),
                                ck("windows.shapes.tiled", "Shaped in a tile", "Shaped windows keep their shape when tiled, as the shell's windows are while they take a tile, and your own shaped_rule windows too. Off, only floating windows are shaped.")
                            ]
                        },
                        {
                            title: "Touchpad scrolling",
                            fields: [
                                sl("scroll.speed", "Speed", "How far a list moves for how far two fingers go on the touchpad: 1 is as far, 1.5 half as far again. A mouse wheel keeps its own steps.", 0.25, 4, 0.05),
                                ck("scroll.followHyprland", "Undo Hyprland's factors", "Divide out the scroll factors Hyprland sets for the apps (input:touchpad:scroll_factor, a window rule's scroll_touchpad), so the shell keeps its own speed. crit-shell ipc call scroll status shows what it reads."),
                                ck("scroll.coast", "Coast", "A list carries on when the fingers lift, slowing to a stop."),
                                sl("scroll.accel", "Acceleration", "Fast fingers move a list further than they travel, and more with each flick that follows another the same way, so a long list is crossed in a few flicks. Slow fingers move it exactly as far, as before. 0 turns it off.", 0, 3, 0.1)
                            ]
                        },
                        {
                            title: "Night light",
                            fields: [
                                sw("nightLight.enabled", "Night light", "The screen warms in the evening and back in the morning (Hyprland's colour transform, by hyprsunset). The control panel holds it on or off until the sun next turns, and sets the warmth. Not with gammastep or wlsunset running too."),
                                sp("nightLight.night", "Night", "The night's colour temperature; lower is warmer. The control panel's rod moves it too.", 1500, 6500, 100, "K"),
                                sp("nightLight.day", "Day", "The day's; 6500 is neutral.", 3000, 10000, 100, "K"),
                                tx("nightLight.schedule", "Schedule", "\"sun\": by sunrise and sunset where the weather is for (Panels › Dashboard › Weather). Or fixed times, \"21:00-07:00\", with half-hour ramps outside them.", "sun or 21:00-07:00"),
                                sp("nightLight.evening", "Warming starts", "Minutes before sunset the warming starts; the morning's ends as long after sunrise.", 0, 360, 10, "min"),
                                sp("nightLight.dusk", "Full by", "Minutes after sunset it is fully warm; the morning's starts as long before sunrise.", 0, 120, 5, "min")
                            ]
                        }
                    ]
                },
                {
                    // the scheme editor (SchemeEditor.qml): no settings of
                    // its own, it writes scheme files
                    title: "Colours",
                    custom: "scheme",
                    groups: []
                },
                {
                    title: "Frame and wallpaper",
                    groups: [
                        {
                            title: "Frame",
                            fields: [
                                sp("border.thickness", "Thickness", "The screen frame's width.", 0, 40, 1, "px"),
                                sp("border.rounding", "Rounding", "The radius of the frame's inner corners.", 0, 60, 1, "px"),
                                ck("border.brackets", "Corner brackets", "Corner brackets with a red pip, as on the boot screens."),
                                f("combo", "border.tools", "Tools in the frame", "How the event log, assistant, level gauges, calculator, timer and checklist show in the frame. Slots: a lit slot each. Dark: the same slots, unlit until the pointer is against their edge or one wants looking at. Bay: no slots, one rail of labelled keys out of the middle of the tool edge.", {
                                    opts: [
                                        {
                                            v: "slots",
                                            l: "Lit slots"
                                        },
                                        {
                                            v: "dark",
                                            l: "Dark slots"
                                        },
                                        {
                                            v: "bay",
                                            l: "Service bay"
                                        }
                                    ]
                                }),
                                sp("border.toolsDwell", "Wake after", "How long the pointer rests against an edge before dark slots wake or the service bay's rail comes out.", 0, 1000, 10, "ms"),
                                sw("border.toolsRelease", "Open on release", "On a touchpad, run a finger to the service bay's rail and on to a key: the key it is lifted from opens. Needs the input group."),
                                ls("border.toolsOrder", "Order of the tools", "The order the tools stand in: down the service bay's rail, and the calculator's, timer's and checklist's slots. One not listed stands after those that are. A right click on the rail edits this in place.", {
                                    opts: ["log", "assistant", "levels", "calc", "timer", "checklist"]
                                }),
                                ls("border.toolsHidden", "Tools left out", "Tools with no key on the rail and no slot in the frame. They still open by their shortcuts.", {
                                    ordered: false,
                                    opts: ["log", "assistant", "levels", "calc", "timer", "checklist"]
                                })
                            ]
                        },
                        {
                            title: "Wallpaper",
                            fields: [
                                sw("wallpaper.enabled", "Draw the wallpaper", "Off: the background is left to another program."),
                                tx("wallpaper.directory", "Image directory", "Where the launcher's :wallpaper looks for images (and its subfolders). Empty: Wallpapers/ in your XDG pictures directory.", "Pictures/Wallpapers", root.aFolder),
                                tx("wallpaper.colour", "Flat colour", "One flat colour in place of the image: #1a1b26, or \"scheme\" for the scheme's background colour. Empty: the image. A later pick in :wallpaper wins until this changes.", "#rrggbb or scheme"),
                                ck("wallpaper.live", "Live core", "Draw the reactor core in place of the image: assemblies glow with CPU load, coolant flows with memory. Holds still while locked, with the screens off or under a fullscreen window."),
                                ck("colours.fromWallpaper", "Scheme from wallpaper", "Draw the colour scheme from the wallpaper image and switch to it whenever the wallpaper changes.")
                            ]
                        }
                    ]
                }
            ]
        },
        {
            id: "bar",
            title: "Bar",
            icon: "dock_to_right",
            pages: [
                {
                    title: "Layout",
                    groups: [
                        {
                            title: "Bar",
                            fields: [
                                sw("bar.persistent", "Always shown", "Off: the bar hides to a thin strip and slides out on hover."),
                                sp("bar.width", "Width", "The bar's width (never under 40). From about 90 the status lamps sit two abreast.", 40, 160, 1, "px"),
                                f("combo", "bar.side", "Side", "The edge of the screen the bar stands on. The drawers on that edge come out from under it.", {
                                    opts: [
                                        {
                                            v: "left",
                                            l: "Left"
                                        },
                                        {
                                            v: "right",
                                            l: "Right"
                                        },
                                        {
                                            v: "top",
                                            l: "Top"
                                        },
                                        {
                                            v: "bottom",
                                            l: "Bottom"
                                        }
                                    ]
                                }),
                                sw("bar.clickToOpen", "Click to open panels", "The bar's entries open their panels on a click, never on hover (as on a wide bar). A lamp's own click then moves to the middle or right button."),
                                sp("bar.height", "Height", "The bar's height along the top or bottom of the screen (never under 40).", 40, 120, 1, "px"),
                                sp("bar.sideSizes.left", "Kept width on the left", "The width the bar goes back to on the left edge: kept as it leaves it. 0: Width as it is.", 0, 160, 1, "px"),
                                sp("bar.sideSizes.right", "Kept width on the right", "The width the bar goes back to on the right edge: kept as it leaves it. 0: Width as it is.", 0, 160, 1, "px"),
                                sp("bar.sideSizes.top", "Kept height at the top", "The height the bar goes back to along the top: kept as it leaves it. 0: Height as it is.", 0, 120, 1, "px"),
                                sp("bar.sideSizes.bottom", "Kept height at the bottom", "The height the bar goes back to along the bottom: kept as it leaves it. 0: Height as it is.", 0, 120, 1, "px"),
                                ls("bar.entries", "Entries", "What the bar holds, top to bottom.", {
                                    opts: ["logo", "launcher", "workspaces", "activeWindow", "spacer", "tray", "status", "clock", "power"]
                                }),
                                ls("bar.excludedScreens", "Screens without a bar", "Outputs that get no bar, by name (DP-3, eDP-1).", {
                                    ordered: false,
                                    hint: "output name"
                                }),
                                f("map", "bar.screens", "A screen's own bar", "A screen's own entries, side and size in place of the ones above, by output name, as JSON: { \"entries\": [\"workspaces\", \"spacer\", \"clock\"], \"side\": \"bottom\", \"height\": 60 }. Each is optional. EDIT BAR in the bar's right-click menu writes it.", {
                                    keyLabel: "Output name",
                                    valueLabel: "Its bar (JSON)",
                                    json: true
                                }),
                                f("map", "bar.profiles", "Profiles", "Named layouts of the bar, as JSON: the keys of the bar a profile holds ({ \"side\": \"bottom\", \"height\": 60 }), and \"outputs\" for the screens it is put on by itself for. PROFILE on the EDIT BAR page of the bar's right-click menu saves and picks them.", {
                                    keyLabel: "Name",
                                    valueLabel: "Its bar (JSON)",
                                    json: true
                                }),
                                tx("bar.profile", "Profile in force", "The profile last put on the bar. The shell writes this as one is picked.", "none")
                            ]
                        },
                        {
                            title: "Window title, tray and wheel",
                            fields: [
                                sp("bar.activeWindow.maxLength", "App name length", "The longest the app name is drawn; longer names are cut short. On the usual bar this much bar is kept for it under the workspaces; on a wide bar, or along the top or bottom, it stands in the pocket.", 40, 600, 10, "px"),
                                ck("bar.activeWindow.title", "Window title beside the name", "Along a top or bottom bar, the focused window's title after the app's name (under it in the pocket on a wide bar, where the channel is deep enough). Off: the name alone."),
                                ls("bar.tray.hidden", "Hidden tray items", "Tray items left out, by a part of their id or title (any case): \"blueman\" where the Bluetooth panel stands in for Blueman's applet.", {
                                    ordered: false,
                                    hint: "part of an id or title"
                                }),
                                ck("bar.scroll.workspaces", "Wheel over the workspaces changes workspace", "Scrolling on the workspace cells, or in the corner of the screen beside them, steps through them."),
                                ck("bar.scroll.volume", "Wheel over the lamps changes volume", "Scrolling on the status lamps turns the volume.")
                            ]
                        }
                    ]
                },
                {
                    title: "Workspaces",
                    groups: [
                        {
                            title: "Cells",
                            fields: [
                                sp("bar.workspaces.shown", "Cells shown", "Numbered cells on show, and the size of a group (1-6, 7-12, ...).", 1, 20, 1, ""),
                                ck("bar.workspaces.showEmpty", "Show empty cells", "Empty workspaces get a cell too, in groups of the number shown."),
                                ck("bar.workspaces.perMonitor", "Only this monitor's", "Each bar lists only the workspaces on its own monitor."),
                                ck("bar.workspaces.windowPips", "Window pips", "One pip per window under the number (at most 3).")
                            ]
                        },
                        {
                            title: "Special workspaces",
                            fields: [
                                ck("bar.workspaces.specials", "Show special workspaces", "Special workspaces as their own cells under the rest, in yellow, blue and green by turns."),
                                ck("bar.workspaces.spareSpecial", "A spare cell", "One empty cell for a new special workspace, named s1, s2, ... (click it to open it)."),
                                ck("bar.workspaces.tuckSpecials", "Tuck them in a drawer", "The special cells stay in a drawer under the numbered ones, out only while a special workspace is open."),
                                ck("bar.workspaces.specialSign", "Sign on an empty one", "A sign in the middle of the screen while an empty special workspace is open."),
                                ls("bar.workspaces.specialOrder", "Order", "These names first, in this order; then other names alphabetically, then s1, s2, ... Keep it in step with any swipe that cycles special workspaces.", {
                                    hint: "workspace name"
                                })
                            ]
                        }
                    ]
                },
                {
                    title: "Lamps and clock",
                    groups: [
                        {
                            title: "Status lamps",
                            fields: [
                                ck("bar.status.alarms", "Master alarm", "Flashes while an alarm on the annunciator board waits to be acknowledged."),
                                ck("bar.status.lockKeys", "Lock keys", "Caps Lock and Num Lock."),
                                ck("bar.status.audio", "Audio", "The output's volume; click for the audio panel."),
                                ck("bar.status.microphone", "Microphone mute", "A mic-off mark on the audio lamp while the mic is muted."),
                                ck("bar.status.kbLayout", "Keyboard layout", "The active keyboard layout."),
                                ck("bar.status.submap", "Submap", "Lit with the name of Hyprland's submap (a key layer that is locked on) while one is."),
                                ck("bar.status.network", "Network", "Wi-Fi or wired; click for the network panel."),
                                ck("bar.status.vpn", "VPN", "The network lamp shows the VPN: a padlock on the link while one is up (amber while it switches), flashing red when one dropped."),
                                ck("bar.status.bluetooth", "Bluetooth", "Click for the Bluetooth panel."),
                                ck("bar.status.battery", "Battery", "The charge rod; click for the power supply panel."),
                                ck("bar.status.notifications", "Notifications", "Lit while notifications wait unread; click for the log."),
                                ck("bar.status.updates", "Updates", "NixOS: lit while a rebuild is pending; hover for the flake's inputs and the rebuild key."),
                                ck("bar.status.drives", "Drives", "Shown while a removable drive is in, lit while one is mounted; hover to mount, unmount or eject."),
                                ck("bar.status.lamps", "Script lamps", "Lamps lit by scripts (crit-shell ipc call lamps set); click for the list, right-click one to put it out.")
                            ]
                        },
                        {
                            title: "Clock",
                            fields: [
                                ck("bar.clock.twentyFourHour", "24-hour", "Off: a 12-hour clock."),
                                ck("bar.clock.showSeconds", "Seconds", "A third pair of digits."),
                                ck("bar.clock.showDate", "Date", "The day and month under the time.")
                            ]
                        }
                    ]
                }
            ]
        },
        {
            id: "plant",
            title: "Plant",
            icon: "factory",
            pages: [
                {
                    title: "Instruments",
                    groups: [
                        {
                            title: "Plant",
                            fields: [
                                tx("plant.unitName", "Unit name", "The name on the core monitor and the lock screen."),
                                sp("plant.interval", "Sampling interval", "How often load, temperature and memory are read.", 250, 60000, 250, "ms"),
                                tx("plant.sensor", "Temperature sensor", "An hwmon sensor: \"coretemp/Package id 0\", or a temp*_input path. Empty: the shell picks the CPU's.", "coretemp/Package id 0"),
                                sp("plant.tempWarn", "Warn at", "The temperature that reads as high. 0: 5 °C under the sensor's critical limit (85 without one).", 0, 150, 1, "°C"),
                                sp("plant.tempMax", "Full scale", "The top of the temperature dial.", 40, 150, 1, "°C"),
                                sl("plant.loadWarn", "Load warning", "The CPU load that reads as high.", 0, 1, 0.01, true),
                                sp("plant.channels", "Fuel channels", "Processes listed on the fuel channel panel.", 1, 40, 1, ""),
                                f("map", "plant.hosts", "Per machine", "A machine's own warning temperature and sensor, where one shell.json serves several: its host name, and the keys that differ there as JSON, such as { \"tempWarn\": 98 }.", {
                                    keyLabel: "Host name",
                                    valueLabel: "Its settings (JSON)",
                                    json: true
                                })
                            ]
                        },
                        {
                            title: "Battery",
                            fields: [
                                f("ints", "battery.warnLevels", "Warn at", "Charge levels (%) to warn at on the way down, as toasts; the lowest two are alarms.", {
                                    min: 1,
                                    max: 99,
                                    unit: "%"
                                }),
                                sp("battery.criticalLevel", "Critical level", "At or under this, a minute is counted down to the critical action; plugging in calls it off. 0: never.", 0, 50, 1, "%"),
                                f("combo", "battery.criticalAction", "Critical action", "What happens at the critical level: one of the session commands, or only a warning.", {
                                    opts: [
                                        {
                                            v: "hibernate",
                                            l: "Hibernate"
                                        },
                                        {
                                            v: "suspend",
                                            l: "Suspend"
                                        },
                                        {
                                            v: "shutdown",
                                            l: "Shut down"
                                        },
                                        {
                                            v: "",
                                            l: "Only warn"
                                        }
                                    ]
                                }),
                                ck("battery.followPlatformProfile", "Follow the power-mode key", "A power-mode key that only changes the firmware's profile sets the power-profiles daemon's to match."),
                                ck("battery.autoSaver", "Auto saver", "Power saver when the charger comes out, and the mode before back when it goes in. A mode picked by hand on battery is kept.")
                            ]
                        }
                    ]
                }
            ]
        },
        {
            id: "alarms",
            title: "Annunciator",
            icon: "warning",
            pages: [
                {
                    title: "Board",
                    groups: [
                        {
                            title: "Annunciator",
                            fields: [
                                sw("alarms.enabled", "In service", "Off: nothing is checked and the board stays dark."),
                                sp("alarms.interval", "Check every", "Seconds between checks of the slow ones (units, journal, volumes, the restart check).", 10, 3600, 10, "s"),
                                ck("alarms.toast", "Toast when an alarm trips", "A toast as well as the horn, with an ACK key for that alarm."),
                                sp("alarms.history", "Keep on record", "Turns of the windows (trips, ACK, clears, RESET) the alarm history keeps. 0 keeps none.", 0, 10000, 100, "events"),
                                ls("alarms.disabled", "Windows left unfitted", "Alarm windows that are never checked, by key.", {
                                    opts: root.alarmKeys,
                                    ordered: false
                                })
                            ]
                        },
                        {
                            title: "Limits",
                            fields: [
                                sp("alarms.diskPercent", "Volume full at", "A volume this full trips VOLUME LEVEL HI.", 50, 100, 1, "%"),
                                sp("alarms.memoryPercent", "Memory full at", "Memory this full trips PRIMARY PRESS HI.", 50, 100, 1, "%"),
                                sp("alarms.loadPerCore", "Load per core", "The 5 minute load average at or over the core count times this trips NEUTRON FLUX SUSTAINED HI. Raise it if builds and test runs trip it.", 0.5, 4, 0.1, "× cores", 1),
                                sp("alarms.chargerWatts", "Charger at least", "A charger offering fewer watts than this trips OFFSITE POWER DEGRADED, where the port reports it (USB-C). 0 leaves it to the battery draining while plugged in.", 0, 400, 5, "W")
                            ]
                        }
                    ]
                },
                {
                    title: "Journal and pin",
                    groups: [
                        {
                            title: "Journal",
                            fields: [
                                f("combo", "alarms.journalPriority", "Trip at", "Journal messages at this priority or worse trip the journal alarm. Errors take in what some kernels and services write all day.", {
                                    opts: [
                                        {
                                            v: 0,
                                            l: "0 · emergency"
                                        },
                                        {
                                            v: 1,
                                            l: "1 · alert"
                                        },
                                        {
                                            v: 2,
                                            l: "2 · critical"
                                        },
                                        {
                                            v: 3,
                                            l: "3 · error"
                                        },
                                        {
                                            v: 4,
                                            l: "4 · warning"
                                        }
                                    ]
                                }),
                                sp("alarms.journalMinutes", "Look back", "How far back the journal is read.", 1, 1440, 5, "min"),
                                ls("alarms.journalIgnore", "Ignore messages holding", "Messages holding any of these are passed over.", {
                                    ordered: false,
                                    hint: "text in the message"
                                })
                            ]
                        },
                        {
                            title: "Update status",
                            fields: [
                                sw("updates.enabled", "Update status", "NixOS built from a flake: the flake's inputs' ages, and whether the running system is behind its source (the bar's updates lamp)."),
                                tx("updates.flake", "Flake", "The flake's directory. Empty: where the flake.lock below is (/etc/nixos when that is unset). Takes a leading ~.", "/etc/nixos", root.aFolder),
                                tx("updates.flakeFile", "Flake file", "What the panel's EDIT key opens, in your default editor. Empty: flake.nix in the directory above. A relative name is looked for there; takes a leading ~.", "flake.nix", root.aFile),
                                tx("updates.rebuild", "Rebuild", "The REBUILD key's command, run in a terminal (Launcher › Terminal). {flake} is the directory above."),
                                tx("updates.update", "Update", "The UPDATE key's: the flake's inputs brought up to date."),
                                sp("updates.interval", "Check every", "Minutes between checks; also when flake.lock changes and when the panel opens.", 1, 240, 1, "min")
                            ]
                        },
                        {
                            title: "Plant room",
                            fields: [
                                tx("updates.updateInput", "Update one input", "An input's UPDATE key in the plant room. {input} is its name."),
                                tx("updates.switchGeneration", "Switch to a generation", "SWITCH TO: makes {generation} the system's and switches to it (the boot menu's default too)."),
                                tx("updates.deleteGenerations", "Delete generations", "DELETE: {generations} is one or more numbers. The running one is never sent."),
                                tx("updates.collect", "Collect garbage", "COLLECT: deletes what no generation or other root still holds."),
                                tx("updates.purge", "Purge", "PURGE: old generations, then the garbage. {days} is the setting below."),
                                sp("updates.keepDays", "Keep generations for", "PURGE keeps the generations younger than this.", 1, 365, 1, "days")
                            ]
                        },
                        {
                            title: "Flake pin",
                            fields: [
                                tx("alarms.flakeLock", "flake.lock", "A flake.lock whose pin is watched for age. Empty tries /etc/nixos/flake.lock. Takes a leading ~.", "/etc/nixos/flake.lock"),
                                tx("alarms.flakeInput", "Input", "The input in it to go by."),
                                sp("alarms.flakeDays", "Old after", "A pin older than this trips FUEL BURNUP HI. 0: never.", 0, 365, 1, "days")
                            ]
                        }
                    ]
                }
            ]
        },
        {
            id: "sounds",
            title: "Sounds",
            icon: "volume_up",
            pages: [
                {
                    title: "Panel sounds",
                    groups: [
                        {
                            title: "Sounds",
                            fields: [
                                sw("sounds.enabled", "Sounds", "Switches, drawers, the annunciator's horn. They play on the default output as their own stream."),
                                f("radio", "sounds.source", "Whose sounds", "The panel's own sounds with the desktop's event sounds stood down, or the other way round.", {
                                    opts: [
                                        {
                                            v: "shell",
                                            l: "The shell's"
                                        },
                                        {
                                            v: "system",
                                            l: "The desktop's"
                                        }
                                    ]
                                }),
                                f("dial", "sounds.volume", "Volume", "On top of the output's own volume.", {
                                    min: 0,
                                    max: 1,
                                    step: 0.01,
                                    percent: true
                                }),
                                f("dial", "sounds.speed", "Sound speed", "Plays every sound faster or slower: 2 is twice as fast (and higher), 0.5 half.", {
                                    min: 0.25,
                                    max: 4,
                                    step: 0.05
                                }),
                                ck("sounds.followAnimation", "Follow animation time", "Sounds speed up and slow down with the animations, so motion sounds stay with their strokes. Overrides Sound speed."),
                                sp("sounds.horn", "Horn", "Seconds the horn sounds for an alarm nobody acknowledges. 0: no horn. -1: until it is acknowledged.", -1, 600, 1, "s"),
                                ck("sounds.geiger", "Geiger clicks", "The radiation monitor clicks at each count while the core monitor is open."),
                                ls("sounds.muted", "Muted sounds", "Sounds left out. Pick one from the list, or the start several share: \"toast-\" silences every toast, \"geiger-\" all the clicks. Typed, any start of a name will do.", {
                                    ordered: false,
                                    opts: Sounds.mutable,
                                    loose: true,
                                    hint: "a sound, or type to find one"
                                }),
                                tx("sounds.directory", "Your own sounds", "A directory of .wav files to play instead: one with the same name stands in for a bundled sound.", "a directory of .wav files", root.aFolder),
                                f("map", "sounds.own", "Sound by sound", "Every sound with the file it plays now. Pick one to give it a file of yours (any format ffmpeg reads) or another of the shell's own (alarm.wav); the bin puts its usual file back. The Your sounds page does the same with a key to hear each.", {
                                    keyLabel: "Sound",
                                    valueLabel: "File",
                                    names: Sounds.names,
                                    usual: Sounds.usual,
                                    without: "none: a shared sound plays"
                                }),
                                f("radio", "sounds.awake", "Output held awake", "An output that has gone to sleep takes a moment to wake, and a click that late is dropped: the first drawer after a quiet spell. Held awake, none is lost, and the sound card can't power down: a little battery.", {
                                    opts: [
                                        {
                                            v: "never",
                                            l: "Never"
                                        },
                                        {
                                            v: "mains",
                                            l: "Plugged in"
                                        },
                                        {
                                            v: "always",
                                            l: "Always"
                                        }
                                    ]
                                })
                            ]
                        }
                    ]
                },
                {
                    // every sound by name with the file it plays, either
                    // to be changed (SoundMapEditor.qml)
                    title: "Your sounds",
                    custom: "soundmap",
                    groups: []
                }
            ]
        },
        {
            id: "panels",
            title: "Panels",
            icon: "dashboard",
            pages: [
                {
                    title: "Dashboard",
                    groups: [
                        {
                            title: "Dashboard",
                            fields: [
                                sw("dashboard.enabled", "Dashboard", "The console out of the top of the frame."),
                                ck("dashboard.showOnHover", "Open at the top edge", "It opens when the pointer touches the top edge above it."),
                                ck("dashboard.spinCore", "Spin the core", "The core on the first page turns while that page is on screen, even with the bar's held still."),
                                sp("dashboard.swipeDistance", "Page swipe", "How far a two-finger sideways swipe goes before it turns the page, in px of scrolling.", 10, 300, 5, "px")
                            ]
                        },
                        {
                            title: "Weather",
                            fields: [
                                tx("dashboard.weather.location", "Location", "Empty locates you by IP (ip-api.com). Or \"lat,lon\", or a place name, looked up with Open-Meteo's geocoder.", "by IP address"),
                                ck("dashboard.weather.fahrenheit", "Fahrenheit", "Off: Celsius."),
                                sp("dashboard.weather.refreshMinutes", "Refresh every", "How often the forecast is fetched.", 5, 240, 5, "min")
                            ]
                        },
                        {
                            title: "Tape deck",
                            fields: [
                                ls("dashboard.media.preferred", "Preferred players", "With no source picked, the first of these that is playing (or else running) takes the deck. A name matches any part of a player's name, desktop entry or bus name: cider, spotify.", {
                                    hint: "player name"
                                }),
                                ls("dashboard.media.apps", "Music apps", "What SOURCE offers to start when it isn't running, by desktop entry id or name. Empty finds them: the Music category, audio players, and the usual names (Cider, Spotify, ...).", {
                                    hint: "desktop entry id or name"
                                }),
                                ls("dashboard.media.hidden", "Hidden players", "Players left off the deck altogether, matched as above: chromium for a browser's tabs.", {
                                    ordered: false,
                                    hint: "player name"
                                }),
                                tx("dashboard.media.workspace", "App workspace", "The special workspace a music app opens on when SOURCE starts it (Hyprland), so it takes no tile where you are; the view goes to it once it is up. Empty starts it on the current workspace.", "special workspace name"),
                                tx("dashboard.media.ciderToken", "Cider token file", "Optional: a file holding a Cider app token, for the deck's playlists of Cider. Without it the first token made in Cider is used (Settings, Connectivity, Manage External Application Access). Players with the standard playlists interface need none.", "path to a file", root.aFile),
                                sw("dashboard.media.lyrics", "Lyrics", "Under the cover art, when the source gives any: a player's own (MPRIS xesam:asText, plain or LRC), applesauce's, or what ipc call lyrics set was given. Lines with times follow the singing."),
                                sp("dashboard.media.applesaucePort", "applesauce port", "The port of applesauce's control API: the track's lyrics with word times, and the favourite, library and autoplay keys, while applesauce is on the deck and the deck is in view. It wants no token.", 1, 65535, 1, "")
                            ]
                        },
                        {
                            title: "Calendar",
                            fields: [
                                sw("calendar.enabled", "Full calendar", "A window of its own, opened from the dashboard's month, with entries and their reminders."),
                                sl("calendar.size", "Size", "The share of the screen's area its window opens at, until you resize it.", 0.2, 0.9, 0.05, true),
                                ck("calendar.reminders", "Reminders", "Notify when an entry's reminder falls due."),
                                f("records", "calendar.subscriptions", "Subscriptions", "Read-only ICS feeds shown beside your own entries: a name, the feed's URL and the colour its entries take. webcal:// is read as https://; CalDAV through its ICS export URL.", {
                                    columns: [
                                        { k: "name", l: "Name", hint: "Work" },
                                        { k: "url", l: "URL or file", hint: "https://… .ics or ~/file.ics", pick: { mode: "open", kinds: ["ics"], kindsName: "Calendars" } },
                                        { k: "colour", l: "Colour", kind: "colour", hint: "#4fd8c4" }
                                    ]
                                }),
                                sp("calendar.refresh", "Subscription refresh", "Minutes between fetches of the subscriptions.", 5, 1440, 5, "min"),
                                f("json", "clock.zones", "World clocks", "Zones on the clock panel, as JSON: [{ \"label\": \"Tokyo\", \"tz\": \"Asia/Tokyo\" }], tz from the TZ database.", {
                                    hint: "[{ \"label\": …, \"tz\": … }]"
                                })
                            ]
                        },
                        {
                            title: "Shift log",
                            fields: [
                                ls("shiftlog.groups", "Overview groups", "The groups of the shift log's OVERVIEW, by what a work order's title starts with before its first colon (panels for \"panels: …\"), in this order. Empty: one for every start the titles have.", {
                                    ordered: true,
                                    hint: "title prefix"
                                }),
                                tx("shiftlog.syncFolder", "Sync folder", "A folder Syncthing (or the like) keeps the same on your machines: each writes its work orders to a file of its own there and merges in the others', by itself and on the SYNC key; the orders' pictures go along. Empty: off.", "~/Sync/shiftlog", root.aFolder),
                                tx("shiftlog.sync", "Sync file", "Without a sync folder: a file in a git checkout the work orders are carried between machines through. The SYNC key merges them both ways, then commits and pushes that file alone. Empty: off.", "~/notes/shiftlog.json", root.aFile)
                            ]
                        }
                    ]
                },
                {
                    title: "Edges",
                    groups: [
                        {
                            title: "Level gauges",
                            fields: [
                                sw("osd.enabled", "Gauges", "The level gauges out of the right side of the frame."),
                                ck("osd.showOnHover", "Out at the right edge", "They come out when the pointer touches the right edge."),
                                sp("osd.hideDelay", "Stay out for", "How long they stay out after the last change.", 100, 10000, 100, "ms"),
                                ck("osd.brightness", "Brightness gauge", "The screen backlight or, on a machine with none, its monitors together (over DDC/CI)."),
                                tx("osd.backlight", "Backlight device", "Which /sys/class/backlight device. Empty takes the first.", "the first one")
                            ]
                        },
                        {
                            title: "Control panel",
                            fields: [
                                sw("controls.enabled", "Control panel", "The panel out of the bottom frame, near the right corner."),
                                ck("controls.showOnHover", "Out of its corner", "It comes out when the pointer goes into its hot corner of the frame, away from the bar (no mark shows it)."),
                                sl("controls.scale", "Size", "How big the panel's levers, keys and rows are drawn: 1 is their full size, which makes a panel most of a screen tall; 0.7 is about as tall as the apparatus rack.", 0.5, 1, 0.05)
                            ]
                        },
                        {
                            title: "Apparatus rack",
                            fields: [
                                sw("apps.enabled", "Apparatus rack", "The shell's own apps as keys, on a plate out of the bottom frame near the left corner."),
                                ck("apps.showOnHover", "Out of its corner", "It comes out when the pointer goes into its hot corner of the frame, away from the bar (no mark shows it).")
                            ]
                        },
                        {
                            title: "Calculator",
                            fields: [
                                sw("calculator.enabled", "Calculator", "A keypad out of the right frame; sums by bc."),
                                ck("calculator.handle", "Handle", "The lit slot in the right frame, below the gauges, that brings it out.")
                            ]
                        },
                        {
                            title: "Shift handover",
                            fields: [
                                sw("handover.atLogin", "At login", "A plate once as you log in, if there is something to hand over: the work orders open, what is left on the checklist, the alarms since the login before. Never on a restart of the shell."),
                                sw("handover.news", "What is new after a rebuild", "The plate comes by itself after a rebuild with what changed in the shell since the build before, each entry with a key that puts it on the checklist to try.")
                            ]
                        },
                        {
                            title: "Assistant",
                            fields: [
                                sw("assistant.enabled", "Assistant", "Claude on a plate out of the right frame, through the Claude Code CLI and the account it is signed in to; or Codex, or an open model of your own. CLAUDE only talks; the CLAUDE CODE tabs (up to five) read files and run commands, and ask first."),
                                ck("assistant.handle", "Handle", "The lit slot in the right frame that brings it out. It glows while a reply is coming and flashes when leave is asked."),
                                ck("assistant.suggestions", "Suggestions", "What Claude Code thinks you may say next, dim in the empty box to type in after a reply: Tab puts it there. On Claude's own tabs; each is a small request more of your plan."),
                                sp("assistant.width", "Width", "How wide the plate's contents are, before scaling. Never more than half the screen. The conversation's margins come out of it. Dragging the plate's edge sets a width of its own, which a change here lets go.", 320, 1200, 20, "px"),
                                sp("assistant.margin", "Margin", "The room left either side of the conversation, before scaling, so it reads as a column of text.", 0, 160, 4, "px"),
                                sp("assistant.measure", "Text column", "The widest the conversation's text goes, before scaling: it keeps to the middle of a wider plate or window. 0: as wide as there is room.", 0, 2000, 20, "px"),
                                f("combo", "assistant.engine", "Who answers, talking", "On the tab that only talks. Claude: through the Claude Code CLI. Codex: OpenAI's models, through the Codex CLI. Open model: one on a server of your own. A tab can pick another in its model menu. A conversation stays with the one it was begun with.", {
                                    opts: [
                                        {
                                            v: "claude",
                                            l: "Claude"
                                        },
                                        {
                                            v: "codex",
                                            l: "Codex"
                                        },
                                        {
                                            v: "local",
                                            l: "Open model"
                                        }
                                    ]
                                }),
                                f("combo", "assistant.codeEngine", "Who answers, with tools", "The same, for the tabs that read files and run commands.", {
                                    opts: [
                                        {
                                            v: "claude",
                                            l: "Claude"
                                        },
                                        {
                                            v: "codex",
                                            l: "Codex"
                                        },
                                        {
                                            v: "local",
                                            l: "Open model"
                                        }
                                    ]
                                }),
                                tx("assistant.command", "Command", "The Claude Code CLI. An open model is run through it too."),
                                tx("assistant.model", "Model, CLAUDE", "Claude's, on the talking tab: sonnet, opus, haiku or a model's full name. Empty: the CLI's own."),
                                tx("assistant.codeModel", "Model, CLAUDE CODE", "The same, for the CLAUDE CODE tabs."),
                                tx("assistant.nameModel", "Model, names", "Names a conversation with Claude put away with a few words on what it was about. One short turn on your account. Empty: its first message is its name. One with an open model is named by that model, never by Claude."),
                                sp("assistant.outsideSessions", "Claude Code's own", "How many of the conversations Claude Code keeps itself (in a terminal, or on another machine whose ~/.claude is synced here) the history lists beside the panel's own. 0: only the panel's.", 0, 200, 10, ""),
                                tx("assistant.codexCommand", "Codex command", "The Codex CLI. Sign in to it with codex login in a terminal."),
                                tx("assistant.codexModel", "Codex model, talking", "As the tab's model menu names it. Empty: Codex's own."),
                                tx("assistant.codexCodeModel", "Codex model, with tools", "The same, for the tabs that read files and run commands."),
                                tx("assistant.localUrl", "Open model's server", "Where it answers: llama-server, Ollama, LM Studio, vLLM, or any that speaks Anthropic's /v1/messages."),
                                tx("assistant.localModel", "Open model, talking", "As the server lists it. Empty: the first it lists."),
                                tx("assistant.localCodeModel", "Open model, with tools", "The same, for the tabs that read files and run commands."),
                                tx("assistant.localKeyFile", "Open model's key file", "A file with the server's key in it, for a server that wants one. The file, not the key: shell.json is often in a repository others can read.", "", root.aFile),
                                ls("assistant.localTools", "Open model's tools", "The tools it has on a tab with tools, by Claude Code's names, one to a row. Each makes the prompt longer: these six are about 5,000 tokens, all of them about 13,000. Empty: all of them.", {}),
                                tx("assistant.directory", "Directory", "Where CLAUDE CODE works: files in it are read without asking. ~ is the home directory. A code tab given a folder of its own on the plate works there instead.", "", root.aFolder),
                                ck("assistant.notify", "Notify", "A reply that finishes while its tab isn't in view, and leave asked, as a desktop notification. Clicking it opens the plate on the reply."),
                                ck("assistant.focus", "Focus mode", "On the CLAUDE CODE tabs, each stretch of tool calls is one summary row that opens to the calls. What Claude says, failures and its questions always show. The FOCUS key in the header does the same."),
                                ck("assistant.detached", "Outlive the shell", "Claude runs apart from the shell: a turn under way, and agents at work, carry on through a restart, a crash or a rebuild of the shell, which takes them up again. Not through a logout or a reboot. Off: Claude is the shell's own child and stops with it."),
                                tx("assistant.remoteHost", "Remote machine", "The machine crit-remote goes to when it is not told one, as ssh knows it: its assistant, in a terminal here. Empty: it asks to be told."),
                                ls("assistant.dictation", "Dictation command", "One word to a row. The recording (a WAV file) is added to the end, and what the command prints is typed in. Empty: no dictation.", {}),
                                f("font", "assistant.messageFont", "Messages font", "What you said, what Claude said, and the box you type in. Empty: the panel font."),
                                sp("assistant.messageFontSize", "Messages size", "Before the text size setting. 0: the shell's own (14).", 0, 40, 1, "px"),
                                f("font", "assistant.codeFont", "Code font", "The blocks of code in a reply. Empty: the panel font."),
                                sp("assistant.codeFontSize", "Code size", "Before the text size setting. 0: the shell's own (12).", 0, 40, 1, "px"),
                                f("font", "assistant.commandFont", "Commands font", "A tool's row in the conversation, and what leave is asked for. Empty: the panel font."),
                                sp("assistant.commandFontSize", "Commands size", "Before the text size setting. 0: the shell's own (12).", 0, 40, 1, "px"),
                                f("font", "assistant.summaryFont", "Summaries font", "The panel's own notes, messages waiting their turn, and an agent's line in the agents list. Empty: the panel font."),
                                sp("assistant.summaryFontSize", "Summaries size", "Before the text size setting. 0: the shell's own (11).", 0, 40, 1, "px"),
                                ck("assistant.fileLinks", "File links", "Paths in a reply (absolute, ~/, or from a code tab's folder, with a :line or without) are links once they are found to be there. A click opens the file in the desktop's app for it, or a text file given a line in the shell's editor at that line."),
                                tx("assistant.markdown.heading1", "Heading 1 colour", "A # heading in laid-out Markdown. A #rrggbb colour or a scheme colour name. Empty: the scheme's coolant.", "coolant"),
                                tx("assistant.markdown.heading2", "Heading 2 colour", "A ## heading in laid-out Markdown. A #rrggbb colour or a scheme colour name. Empty: the scheme's pink.", "pink"),
                                tx("assistant.markdown.heading3", "Heading 3+ colour", "A ### heading and every smaller one in laid-out Markdown. A #rrggbb colour or a scheme colour name. Empty: the scheme's hazard.", "hazard"),
                                tx("assistant.markdown.strong", "Strong colour", "**Strong** words in laid-out Markdown. A #rrggbb colour or a scheme colour name. Empty: the scheme's bright.", "bright"),
                                tx("assistant.markdown.emphasis", "Emphasis colour", "*Emphasised* words in laid-out Markdown. A #rrggbb colour or a scheme colour name. Empty: the scheme's lavender.", "lavender"),
                                tx("assistant.markdown.link", "Link colour", "A link in laid-out Markdown. A #rrggbb colour or a scheme colour name. Empty: the scheme's sky.", "sky"),
                                tx("assistant.markdown.code", "Inline code colour", "Inline code (a fenced block keeps its language's colours, on the glass) in laid-out Markdown. A #rrggbb colour or a scheme colour name. Empty: the scheme's uranium.", "uranium"),
                                tx("assistant.markdown.quote", "Quote colour", "A > quote in laid-out Markdown. A #rrggbb colour or a scheme colour name. Empty: the scheme's label.", "label"),
                                tx("assistant.markdown.bullet", "Bullet colour", "The markers of a - list in laid-out Markdown. A #rrggbb colour or a scheme colour name. Empty: the scheme's hazard.", "hazard"),
                                tx("assistant.markdown.number", "List number colour", "The numbers of a 1. list in laid-out Markdown. A #rrggbb colour or a scheme colour name. Empty: the scheme's hazard.", "hazard"),
                                tx("assistant.markdown.table", "Table colour", "The words in a table in laid-out Markdown. A #rrggbb colour or a scheme colour name. Empty: the scheme's teal.", "teal")
                            ]
                        },
                        {
                            title: "Timer and stopwatch",
                            fields: [
                                sw("timer.enabled", "Timer and stopwatch", "A plate out of the right frame, below the calculator: a timer with a bell, and a stopwatch with laps."),
                                ck("timer.handle", "Handle", "The lit slot in the right frame, below the calculator's, that brings it out. It glows while one runs and flashes when the timer goes off."),
                                sp("timer.ring", "Bell rings for", "Seconds the bell rings when the timer goes off. 0: no bell (the toast and the flashing slot only); -1: until it is stopped.", -1, 600, 5, "s"),
                                f("ints", "timer.presets", "Preset keys", "Minutes, a key each over the keypad: one starts the timer at once. Four fit.", {
                                    min: 1,
                                    max: 600,
                                    unit: "min"
                                })
                            ]
                        }
                    ]
                },
                {
                    title: "Messages",
                    groups: [
                        {
                            title: "Notifications",
                            fields: [
                                sw("notifications.enabled", "Notification daemon", "Popups at the top right, and the event log from the right edge. Off: notifications are left to another daemon (mako, dunst, ...)."),
                                sp("notifications.timeout", "Popup stays", "How long a popup stays when the app doesn't say; critical ones stay until dismissed.", 1000, 60000, 500, "ms"),
                                sp("notifications.maxPopups", "Popups at once", "The rest wait their turn.", 1, 12, 1, ""),
                                sp("notifications.history", "Log length", "Notifications the log keeps; the oldest go first.", 0, 1000, 10, ""),
                                sp("notifications.logWidth", "Log width", "How wide the log is, before the shell's own scaling.", 300, 900, 20, "px"),
                                ck("notifications.handle", "Handle", "The lit slot at the top of the right frame that brings out the log.")
                            ]
                        },
                        {
                            title: "Toasts",
                            fields: [
                                sw("toasts.enabled", "Toasts", "Short status messages up out of the bottom frame edge, beside the bar."),
                                sp("toasts.timeout", "Toast stays", "Alarms stay twice as long, the annunciator's six times.", 1000, 60000, 500, "ms"),
                                ck("toasts.charger", "Charger", "Plugged in, unplugged."),
                                ck("toasts.audioDevice", "Audio device", "The output or input changing."),
                                ck("toasts.silence", "Silence", "Do-not-disturb going on or off."),
                                ck("toasts.keepAwake", "Keep awake", "The idle inhibitor going on or off."),
                                ck("toasts.powerProfile", "Power mode", "The power mode changing (the panel's keys, or the laptop's own power-mode key).")
                            ]
                        }
                    ]
                },
                {
                    title: "Drives and network",
                    groups: [
                        {
                            title: "Removable drives",
                            fields: [
                                sw("drives.enabled", "Drives", "Removable drives on the bar's drive lamp and its panel: mount, unmount, unlock, eject (through UDisks)."),
                                ck("drives.automount", "Mount when plugged in", "Mount a drive's volumes as it comes in. An encrypted one waits for its passphrase."),
                                ck("drives.openOnMount", "Open once mounted", "Open the file manager on a volume as it is mounted from the shell."),
                                ck("drives.toast", "Toasts", "A toast as a drive comes in, and once it is safe to pull.")
                            ]
                        },
                        {
                            title: "File manager",
                            fields: [
                                f("radio", "files.folders", "Folders open in", "Wherever the shell opens a folder. Automatic: the desktop's default when that is a file manager (not an editor that took folders over), else another one installed, else the shell's own, Fuel handling. The desktop's default: whatever xdg-open picks.", {
                                    opts: [
                                        {
                                            v: "auto",
                                            l: "Automatic"
                                        },
                                        {
                                            v: "system",
                                            l: "The desktop's default"
                                        },
                                        {
                                            v: "shell",
                                            l: "The shell's file manager"
                                        }
                                    ]
                                }),
                                tx("files.startIn", "Opens in", "The folder the file manager opens in. Empty: where each pane was left.", "where it was left", root.aFolder),
                                ck("files.vimKeys", "Vim keys in the file manager", "h j k l, gg/G, / to search, yy dd p, v for a range, r to rename, a/A for a new file or folder, D to the trash, u to undo. Typing then no longer starts a search; the usual keys still work. F1 (or ?) lists them all."),
                                ck("files.swipe", "Two-finger swipe", "Two fingers across the touchpad go back (to the right) and forward (to the left), in the file manager and the file picker: one step a swipe, as the fingers lift."),
                                ck("files.foldersFirst", "Folders first", "Folders before files, whatever the sort."),
                                ck("files.fullDates", "Whole dates", "The Changed column with the whole date and time. Off: the time for today, the day for this year, the date before that."),
                                f("combo", "files.rows", "Rows", "How tall the rows of the list are.", {
                                    opts: [
                                        {
                                            v: "compact",
                                            l: "Compact"
                                        },
                                        {
                                            v: "normal",
                                            l: "Normal"
                                        },
                                        {
                                            v: "roomy",
                                            l: "Roomy"
                                        }
                                    ]
                                }),
                                sp("files.recent", "Recent folders and files", "How many of the folders last visited the places list, and of an application's recent files the file picker lists among them. 0 lists and keeps none.", 0, 20),
                                ck("files.preview", "File preview", "A picture, or a video's poster frame, at the foot of the file manager's places for the file under the cursor. Its head folds it away."),
                                ck("files.pictureDefault", "Open pictures in the shell's viewer", "PNG, JPEG, WebP, GIF, SVG, BMP and the like open in RADIOGRAPHY, the shell's picture viewer, from anywhere on the desktop (a file manager's double click, xdg-open). Off: in whatever opened them before."),
                                ck("files.portal", "Other applications' file dialogs", "Answer the open and save dialogs of applications that go through xdg-desktop-portal with the shell's file picker. The portal has to be told too (filePortal.enable in the Home Manager or NixOS module, or portals.conf): the manual says how.")
                            ]
                        },
                        {
                            title: "Web links",
                            fields: [
                                f("radio", "links.open", "Web links open in", "A web link clicked anywhere in the shell. The link window: a small portrait Firefox with a profile of its own, not logged in anywhere, which forgets what it was shown when it closes. Hold Ctrl on the click to go the other way.", {
                                    opts: [
                                        {
                                            v: "browser",
                                            l: "The default browser"
                                        },
                                        {
                                            v: "window",
                                            l: "The link window"
                                        }
                                    ]
                                }),
                                sp("links.width", "Link window width", "From the next time it opens. Pages lay themselves out as for a phone up to about 600.", 360, 2000, 20, "px"),
                                sp("links.height", "Link window height", "From the next time it opens. Never more than nine tenths of the screen, as its width is.", 400, 2000, 20, "px")
                            ]
                        },
                        {
                            title: "VPN",
                            fields: [
                                sw("network.vpn.alarm", "VPN dropped alarm", "Trip the annunciator's VPN window when a VPN goes down without the shell's lever and stays down for 10 seconds.")
                            ]
                        },
                        {
                            title: "Parameter display",
                            fields: [
                                sp("sysmon.interval", "Read every", "Milliseconds between reads of the tab on show, in the system monitor's window. The window's RATE key steps it.", 250, 60000, 250, "ms"),
                                sp("sysmon.span", "Charts go back", "Seconds of history the system monitor's charts show. The window's SPAN key steps it.", 10, 3600, 30, "s")
                            ]
                        },
                        {
                            title: "Site survey",
                            fields: [
                                tx("maps.tiles", "Map tiles", "The tile server the maps' pictures come from, with {z}, {x} and {y} in its address. OpenStreetMap's own by default; another has rules of its own.", "https://tile.openstreetmap.org/{z}/{x}/{y}.png")
                            ]
                        },
                        {
                            title: "Effluent monitor",
                            fields: [
                                sw("netmon.watch", "Watch in the background", "Read the sockets every few seconds even with the window shut, and trip the annunciator's EFFLUENT RADIATION HI window on a red mark. Off: nothing is read while the window is shut."),
                                sp("netmon.interval", "Watch every", "Seconds between reads in the background.", 2, 600, 1, "s"),
                                sp("netmon.refresh", "Refresh every", "Seconds between reads while the window is open.", 1, 60, 1, "s"),
                                f("ints", "netmon.ports", "Watched ports", "Remote ports marked red: telnet, IRC, mining pools, the usual backdoors. Amber on the LAN.", {
                                    min: 1,
                                    max: 65535,
                                    unit: ""
                                }),
                                tx("netmon.blocklist", "Blocklist", "A file of IP addresses and CIDR ranges to mark red, one a line, # for comments. Nothing is downloaded.", "~/.config/criticality/blocklist.txt", root.aFile),
                                sp("netmon.fanout", "Hosts a minute", "Internet hosts one program may reach in a minute before it is marked as scanning or beaconing. 0: never.", 0, 1000, 5, ""),
                                ck("netmon.resolve", "Look up host names", "Show internet hosts by name (a reverse DNS lookup through getent), while the window is open.")
                            ]
                        },
                        {
                            title: "Packet detector",
                            fields: [
                                sw("netmon.ids.enabled", "Follow the detector", "Follow Suricata's alerts as they are written, list them in the effluent monitor, mark connections to the addresses they name, and trip the annunciator's PERIMETER INTRUSION window."),
                                tx("netmon.ids.eve", "Alert log", "Suricata's eve.json. It has to be readable by you; until it is, the monitor shows the detector OFFLINE.", "/var/log/suricata/eve.json"),
                                sp("netmon.ids.minSeverity", "Ring at severity", "Alerts this bad or worse trip the window: 1 only the worst (red), 2 adds the middling ones (amber), 3 every alert.", 1, 3, 1, ""),
                                sp("netmon.ids.hold", "Hold alerts for", "Minutes an alert stays listed and marks its address, and before the same signature from the same address rings again.", 1, 1440, 5, "min"),
                                ls("netmon.ids.quiet", "Quiet signatures", "Signatures that are listed but never ring: any part of the name, or the rule's number. For rules your own machine sets off, like SSDP Amplification.", {
                                    ordered: false,
                                    hint: "part of a signature, or its number"
                                })
                            ]
                        },
                        {
                            title: "Firewall log",
                            fields: [
                                sw("netmon.firewall.enabled", "Follow the firewall", "Follow the connections the firewall refuses (the kernel's log), list them in the effluent monitor, and trip CONTAINMENT PRESSURE HI on a burst from one source."),
                                sp("netmon.firewall.burst", "Burst of", "Refused connections from one source that trip the window.", 2, 1000, 1, ""),
                                sp("netmon.firewall.window", "Inside", "Seconds the burst has to come in.", 1, 3600, 5, "s"),
                                sp("netmon.firewall.hold", "Hold bursts for", "Minutes a burst stays on the board, and before the same source rings again.", 1, 1440, 5, "min"),
                                f("ints", "netmon.firewall.ignorePorts", "Ignored ports", "Refused on these ports isn't listed or counted: the LAN's DHCP, NetBIOS, SSDP, mDNS and LLMNR chatter. Multicast and broadcast are always ignored.", {
                                    min: 1,
                                    max: 65535,
                                    unit: ""
                                })
                            ]
                        }
                    ]
                },
                {
                    title: "Settings",
                    groups: [
                        {
                            title: "Settings window",
                            fields: [
                                sl("settings.size", "Opening size", "The share of the screen's area this window's tablet opens at, with its panels beside it; the other app windows open at it whole. They can be resized from there.", 0.1, 0.9, 0.05, true),
                                sp("settings.snapshots", "Copies to go back to", "How many copies of shell.json are kept, as it stood before it was changed (by the shell or by hand), one a minute at the most: the Go back page lists them. 0: none are made.", 0, 50, 1, "")
                            ]
                        },
                        {
                            title: "Per machine",
                            fields: [
                                f("map", "hosts", "Machines", "Settings a machine has of its own, where one shell.json serves several: its host name, and the part of shell.json that differs there as JSON, such as { \"bar\": { \"side\": \"left\" } }. A field this machine has its own value for carries a HOST tag, and the This machine tab lists them; the tag is a key on the setting under the pointer, which gives it one or goes back to the shared value.", {
                                    keyLabel: "Host name",
                                    valueLabel: "Its settings (JSON)",
                                    json: true
                                })
                            ]
                        }
                    ]
                },
                {
                    // shell.json as it stood before, to go back to
                    // (SnapshotsPane.qml)
                    title: "Go back",
                    custom: "snapshots",
                    groups: []
                }
            ]
        },
        {
            id: "launcher",
            title: "Launcher",
            icon: "apps",
            pages: [
                {
                    title: "Launcher",
                    groups: [
                        {
                            title: "Launcher",
                            fields: [
                                sw("launcher.enabled", "Launcher", "The app launcher out of the bottom of the frame."),
                                ck("launcher.handle", "Handle", "A lit slot in the bottom frame: click it, or drag it up."),
                                ck("launcher.showOnHover", "Up at the bottom edge", "It comes up when the pointer touches the bottom edge under it, and goes again when the pointer leaves, unless you've typed in it."),
                                ck("launcher.vimKeys", "Vim keys", "Escape goes to normal mode (j/k into the results, i/a to type again) instead of closing."),
                                tx("launcher.nixpkgs", "Package catalogue", ":nix searches this flake. Empty: the nixpkgs pinned by the flake the update status watches (already fetched, and quick after the first search), else the registry's nixpkgs.", "the pinned nixpkgs"),
                                ck("launcher.files", "Files", "Search your files too, from the third letter typed: plocate's database, else fd. Hidden folders are left out."),
                                ck("launcher.currency", "Currencies", "Convert currencies as well as units (20 usd in eur), at the ECB's rates: fetched from frankfurter.app once a day, the first time one is asked for."),
                                tx("launcher.webSearch", "Web search", "The last row of every search: {} is where the words go. Empty leaves it off.", "https://duckduckgo.com/?q={}"),
                                f("combo", "launcher.passwords", "Password manager", ":pass looks in this one. Automatic takes the first installed of rbw, pass, gopass and op.", {
                                    opts: [
                                        {
                                            v: "",
                                            l: "Automatic"
                                        },
                                        {
                                            v: "rbw",
                                            l: "Bitwarden (rbw)"
                                        },
                                        {
                                            v: "pass",
                                            l: "pass"
                                        },
                                        {
                                            v: "gopass",
                                            l: "gopass"
                                        },
                                        {
                                            v: "op",
                                            l: "1Password (op)"
                                        }
                                    ]
                                }),
                                sp("launcher.clearAfter", "Clear passwords after", "A password :pass copies is wiped from the clipboard after this long. 0: it stays.", 0, 600, 5, "s"),
                                sp("launcher.shown", "Rows", "Rows on show before the list scrolls.", 3, 20, 1, ""),
                                sp("launcher.width", "Width", "How wide the launcher is, before the shell's own scaling.", 420, 1400, 20, "px"),
                                ls("launcher.terminal", "Terminal command", "Runs apps marked Terminal=true; the app's command is appended. One word of the command to a row.", {
                                    hint: "argument"
                                }),
                                ls("launcher.prefix", "Launch prefix", "Put in front of every launch (app2unit --, or uwsm app --), so apps get their own systemd unit instead of living under the shell's process.", {
                                    hint: "argument"
                                })
                            ]
                        }
                    ]
                },
                {
                    title: "Tools",
                    groups: [
                        {
                            title: "Tool rack",
                            fields: [
                                sw("tools.enabled", "Tool rack", "The tool rack and its clipboard history."),
                                ck("tools.paste", "Paste a clipboard pick", "A clipboard entry picked with Enter is pasted into the window that had the keyboard (Hyprland presses Ctrl+V). Off: it only goes back on the clipboard."),
                                f("map", "tools.keyNames", "Key names", "The key trace's names for keys that have none, by XKB key code.", {
                                    keyLabel: "Key code",
                                    valueLabel: "Name"
                                }),
                                ls("tools.zones", "Converter time zones", "The zones the converter shows a time in, by their IANA names (Asia/Tokyo), in that order.", {
                                    hint: "zone name"
                                }),
                                ck("tools.soundTrimDefault", "Open sound files in Trim sound", "WAV, MP3, FLAC, Ogg, M4A and the like open in TRIM SOUND from anywhere on the desktop (a file manager's double click, xdg-open). Off: in whatever opened them before."),
                                ck("tools.pickKeys", "Pick mode takes the keyboard", "While the pick mode is on (what a thing on the screen is called in the code) the shell takes the keyboard, so Escape leaves it wherever the keyboard was and its card's keys work; nothing can be typed elsewhere meanwhile. Off: the keys go where they went, and Escape leaves it only while a panel or window of the shell has the keyboard.")
                            ]
                        },
                        {
                            title: "Emoji picker",
                            fields: [
                                ck("emoji.type", "Paste the pick", "The pick is pasted into the window that had the keyboard (Hyprland presses Ctrl+V). Off: it only goes on the clipboard."),
                                f("font", "emoji.font", "Emoji font", "The emoji font family. Empty: Noto Color Emoji."),
                                sp("emoji.columns", "Columns", "Glyphs across the picker.", 8, 28, 1, ""),
                                sp("emoji.rows", "Rows", "Rows of glyphs on show before the grid scrolls.", 3, 14, 1, "")
                            ]
                        }
                    ]
                }
            ]
        },
        {
            id: "fuelmap",
            title: "Fuel map",
            icon: "view_carousel",
            pages: [
                {
                    title: "Fuel map",
                    groups: [
                        {
                            title: "Fuel map",
                            fields: [
                                sw("fuelmap.enabled", "Fuel map", "The line of workspaces, drawn out of the screen by a four-finger swipe up: swipe on sideways to pick one and let go to go there."),
                                sp("fuelmap.swipeDistance", "Swipe per workspace", "How far the fingers go sideways, in touchpad units, to move one workspace along the line. Smaller is quicker.", 30, 400, 10, ""),
                                sp("fuelmap.riseDistance", "Swipe up to open", "How far the fingers go up, in touchpad units, to draw the map all the way out of the screen. Smaller opens it with a shorter swipe.", 30, 240, 10, ""),
                                sw("fuelmap.instantSwitch", "Instant switch", "The map zooms into the card and the workspace is there at once, without Hyprland's own slide between workspaces behind it. Needs a Lua config.")
                            ]
                        }
                    ]
                }
            ]
        },
        {
            id: "terminal",
            title: "Terminal",
            icon: "terminal",
            pages: [
                {
                    title: "Terminal tray",
                    groups: [
                        {
                            title: "Terminal",
                            fields: [
                                sw("terminal.enabled", "Terminal", "A tray out from under the dashboard, from the key at the right of its selector."),
                                sp("terminal.columns", "Columns", "The grid's width.", 40, 240, 1, ""),
                                sp("terminal.rows", "Rows", "The grid's height; the rows give way on a screen too short for them.", 6, 80, 1, ""),
                                sp("terminal.fontSize", "Font size", "Before the text size setting.", 6, 40, 1, "px"),
                                tx("terminal.shell", "Shell", "What it runs. Empty: $SHELL.", "$SHELL"),
                                sp("terminal.scrollback", "Scrollback", "Lines kept above the screen.", 0, 100000, 500, "lines")
                            ]
                        }
                    ]
                }
            ]
        },
        {
            id: "editor",
            title: "Procedures",
            icon: "code",
            pages: [
                {
                    title: "Text editor",
                    groups: [
                        {
                            title: "Procedures",
                            fields: [
                                sw("editor.enabled", "Text editor", "PROCEDURES: a text editor with syntax colours, language servers and formatters, the file tree down its left and a vty along its bottom. From the launcher (:edit), the apparatus rack, Fuel handling's EDIT key or crit-shell ipc call editor."),
                                ck("editor.ownProcess", "In its own process", "The editor runs beside the shell instead of in it, so it can't hold the bar up, and gives its memory back a while after it is closed (Keep apps loaded, under Windows). The bench can't hold it then: the editor's keys open its window. Takes effect when the shell next starts."),
                                ck("editor.bench", "Bench key", "The editor's key left of the assistant plate's tabs, which slides the editor out from under it: the bench. Its shortcut and crit-shell ipc call editor bench work without it. The bench needs the assistant: with it off, they open the window."),
                                tx("editor.directory", "Opens on", "The folder it opens on with nothing else to go on. Empty: the home directory. Takes a leading ~.", "home", root.aFolder),
                                ck("editor.restore", "Reopen the last session", "The folder, the open files and where you were in each, and whether the tree and the vty were out."),
                                ck("editor.recovery", "Recovery copies", "Unsaved edits are copied aside two seconds after you stop typing, and offered back when the file is next opened after a crash."),
                                ck("editor.openText", "Open text files here", "Text files opened from Fuel handling (Enter) and from the launcher's file results go to the editor instead of the desktop's own app.")
                            ]
                        },
                        {
                            title: "Text",
                            fields: [
                                f("font", "editor.font", "Font", "The code's face, and that of a tab of nvim or Vim. Empty: the panel font when its letters are all one width, else the system's monospace, so a sans panel font doesn't reach the code."),
                                sp("editor.fontSize", "Font size", "Of the code, before the text size setting.", 8, 32, 1, "px"),
                                sp("editor.tabWidth", "Tab width", "Columns to a tab stop, and to a level of indentation.", 1, 16, 1, ""),
                                ck("editor.insertSpaces", "Indent with spaces", "Off: with tabs. A file's own indentation wins while the next is on."),
                                ck("editor.detectIndent", "Follow the file's indentation", "Tabs or spaces, and how many, as the file already does it."),
                                ck("editor.wrap", "Wrap long lines", "Off: they run off to the right, and the view scrolls sideways."),
                                ck("editor.lineNumbers", "Line numbers", "Down the gutter. Faults are marked there either way."),
                                ck("editor.highlight", "Syntax colours", "From KSyntaxHighlighting's definitions, in the scheme's display colours. Never for files over 1 MiB."),
                                sp("editor.maxFileMiB", "Largest file", "Bigger files are not opened.", 1, 64, 1, "MiB")
                            ]
                        },
                        {
                            title: "File tree and vty",
                            fields: [
                                ck("editor.tree", "Tree out at first", "The file tree is out when the editor first opens; after that it stays as you left it."),
                                ck("editor.vty", "Vty up at first", "The vty (a shell in the folder) is up when the editor first opens; after that it stays as you left it."),
                                ck("editor.hidden", "Dot files", "Show names starting with a dot in the tree (Ctrl+H there)."),
                                ck("editor.treeSingleClick", "One click opens", "A click in the tree opens the file or the folder. Off, a click picks the row and a double click opens, as in Fuel handling."),
                                sp("editor.treeFontSize", "Tree font size", "Of the names in the tree, before the text size setting; its rows and icons go with it.", 6, 40, 1, "px"),
                                ls("editor.ignore", "Left out of the tree", "Names never shown in the tree, nor read.", {
                                    ordered: false,
                                    hint: "a file or folder name"
                                })
                            ]
                        },
                        {
                            title: "Language servers and formatters",
                            fields: [
                                ck("editor.lsp", "Language servers", "Faults, completion, hover and go to definition from the language's server, where one is installed (nil, clangd, qmlls, ...). Missing servers are skipped quietly."),
                                f("map", "editor.servers", "Servers", "A language's server, by LSP language id (nix, cpp, python, ...), over the built-in table: the command, split like a shell would without expansions. Empty turns that language's server off.", {
                                    keyLabel: "Language",
                                    valueLabel: "Command"
                                }),
                                f("map", "editor.formatters", "Formatters", "A language's formatter, over the built-in table: the command reads the text on its input and prints it formatted, or names it with {temp} (a copy in a temporary file). {file}, {ext} and {dir} are the file's path, ending and folder. Empty turns one off.", {
                                    keyLabel: "Language",
                                    valueLabel: "Command"
                                }),
                                ck("editor.formatOnSave", "Format on save", "Format each file just before it is saved, with its server or formatter (Format on save in the editor's EDIT menu flips this too). A file that can't be formatted is saved as it is.")
                            ]
                        },
                        {
                            title: "Vim",
                            fields: [
                                ck("editor.vim", "Vim keys", "Vim's modes in the text: normal, insert, visual and replace, counts, registers, the dot, motions, operators and text objects, searches, marks, macros and : commands (:w :q :e :s :set ...). In the file tree, j k h l, gg G, / n N, dd yy p and the rest. The mode shows under the text."),
                                f("map", "editor.vimMaps", "Maps", "Keys that stand for others, in Vim's names: the modes (n normal, i insert, v visual; none is n), a space and the keys typed, to what they do. \"i jk\" to \"<Esc>\" leaves insert mode with jk.", {
                                    keyLabel: "Modes and keys",
                                    valueLabel: "Stands for"
                                }),
                                f("combo", "editor.engine", "Editing with", "builtin: this editor. nvim or vim: your own Neovim or Vim, with your config, plugins and keys, in a terminal tab (nvim takes every file into one, through a socket of its own; vim gets a tab a file); the tree, the vty and the bench work beside it. Or a command of your own, given +line and the file. Without it installed, the built-in editor, with a note.", {
                                    opts: ["builtin", "nvim", "vim"],
                                    free: true
                                })
                            ]
                        }
                    ]
                }
            ]
        },
        {
            id: "lock",
            title: "Lock and session",
            icon: "lock",
            pages: [
                {
                    title: "Lock screen",
                    groups: [
                        {
                            title: "Lock screen",
                            fields: [
                                sw("lock.enabled", "Lock screen", "Off: no lock screen (locking is left to hyprlock, swaylock, ...)."),
                                ck("lock.beforeSleep", "Lock before sleep", "Lock when logind says the machine is about to sleep. The shell holds sleep back, for at most 2 s, until the doors have shut."),
                                ck("lock.fingerprint", "Fingerprint", "Unlock with an enrolled finger too, when fprintd has one."),
                                tx("lock.pamService", "PAM service", "Empty uses the bundled assets/pam.d/criticality; a name (login, swaylock, ...) one from /etc/pam.d.", "bundled"),
                                tx("lock.fingerprintPamService", "Fingerprint PAM service", "Empty uses the bundled assets/pam.d/criticality-fingerprint; a name one from /etc/pam.d.", "bundled"),
                                ck("lock.face", "Face", "Unlock with your face too, where Howdy is installed: one look when the lock goes up, on waking, and on a key after a while."),
                                tx("lock.facePamService", "Face PAM service", "Empty uses the bundled assets/pam.d/criticality-face; a name one from /etc/pam.d.", "bundled"),
                                tx("lock.avatar", "Operator photo", "Empty tries ~/.face, then AccountsService's icon.", "~/.face", root.aPicture),
                                tx("lock.consoleScreen", "Console screen", "The output that gets the operator console (DP-3). Empty uses the focused monitor; other screens get the core.", "the focused monitor")
                            ]
                        },
                        {
                            title: "Authorisation",
                            fields: [
                                sw("polkit.enabled", "Polkit agent", "The plate that asks for your password when a program needs the system's leave (mounting a disk, pkexec, a printer). Only one agent can serve a session: turn this off to keep another (hyprpolkitagent, polkit-gnome).")
                            ]
                        }
                    ]
                },
                {
                    title: "Idle",
                    groups: [
                        {
                            title: "Vigilance device",
                            fields: [
                                sw("idle.enabled", "Idle timeouts", "The shell dims, locks, turns the screens off and suspends as nobody touches the machine. Turn hypridle's own timeouts off with this on. Keep-awake holds it all."),
                                sp("idle.dim", "Dim after", "Seconds without input before the backlight dims. 0: never.", 0, 7200, 10, "s"),
                                sp("idle.dimLevel", "Dim to", "The backlight while dimmed.", 1, 100, 1, "%"),
                                sp("idle.lock", "Lock after", "Seconds without input before the lock. 0: never.", 0, 14400, 10, "s"),
                                sp("idle.warning", "Count before the lock", "A plate counts this many seconds down first; any input, or ACKNOWLEDGE, stops it. 0: lock without one.", 0, 120, 1, "s"),
                                sp("idle.screenOff", "Screens off after", "Seconds without input before the screens go off (DPMS). 0: never.", 0, 14400, 10, "s"),
                                sp("idle.sleep", "Sleep after", "Seconds without input before the machine suspends. 0: never.", 0, 86400, 60, "s"),
                                ls("idle.sleepCommand", "Sleep command", "Run instead of suspending, one word to a row (systemctl, suspend-then-hibernate). Empty: the session's suspend.", {
                                    hint: "argument"
                                }),
                                sw("idle.holdOnAudio", "Wait while sound plays", "No dimming, lock or sleep while an app is making sound. The counts start again when it stops."),
                                sw("idle.holdOnVideo", "Wait while media plays", "The same while a media player says it is playing: a video in a browser or a player, with sound or without."),
                                f("map", "idle.hosts", "Per machine", "A machine's own timeouts, where one shell.json serves several: its host name, and the keys that differ there as JSON, such as { \"lock\": 600, \"dim\": 0 }.", {
                                    keyLabel: "Host name",
                                    valueLabel: "Its settings (JSON)",
                                    json: true
                                })
                            ]
                        }
                    ]
                },
                {
                    title: "Session commands",
                    groups: [
                        {
                            title: "Power keys",
                            fields: [
                                sp("session.holdMs", "Hold to confirm", "How long a power key is held before it acts.", 0, 5000, 50, "ms")
                            ]
                        },
                        {
                            title: "Commands",
                            fields: [
                                ls("session.lock", "Lock", "The command behind LOCK, one word to a row.", {
                                    hint: "argument"
                                }),
                                ls("session.logout", "Log out", "Stops the compositor so the display manager's session ends cleanly. Not `loginctl terminate-session`: SDDM takes that as a failed login and never restarts the greeter.", {
                                    hint: "argument"
                                }),
                                ls("session.suspend", "Suspend", "The command behind SUSPEND.", {
                                    hint: "argument"
                                }),
                                ls("session.hibernate", "Hibernate", "The command behind COLD STANDBY. Empty: the power panel has no such key.", {
                                    hint: "argument"
                                }),
                                ls("session.reboot", "Restart", "The command behind RESTART.", {
                                    hint: "argument"
                                }),
                                ls("session.shutdown", "Shut down", "The command behind SHUT DOWN.", {
                                    hint: "argument"
                                })
                            ]
                        }
                    ]
                }
            ]
        },
        {
            id: "capture",
            title: "Capture",
            icon: "screenshot_region",
            pages: [
                {
                    title: "Screenshots and recording",
                    groups: [
                        {
                            title: "Screenshots",
                            fields: [
                                tx("screenshot.directory", "Directory", "Where shots are saved. Empty: Screenshots/ in the XDG pictures directory. Takes a leading ~.", "Pictures/Screenshots", root.aFolder),
                                ck("screenshot.autoSave", "Save every shot", "Every shot is saved as soon as it's taken. Off: shots are kept in memory until you save one from the preview."),
                                ck("screenshot.fullscreen", "Preview fullscreen", "The preview a shot opens in fills the screen. Off: it floats as a window. F11 in it goes from one to the other."),
                                tx("screenshot.textLanguages", "Text grab languages", "For tesseract's -l: eng, eng+deu, ... (each needs its tesseract language data)."),
                                ck("screenshot.smartShapes", "Smart shapes", "In the editor, a pen stroke held still at its end becomes the line, arrow (straight or curved), rectangle, ellipse, triangle or star it was drawn as."),
                                ls("screenshot.editor", "Outside editor", "Run by Shift+E in the preview. {file} is the shot, {dir} the directory above; without a {file} the shot's path is appended. Empty for none.", {
                                    hint: "argument"
                                })
                            ]
                        },
                        {
                            title: "Screen recording",
                            fields: [
                                tx("recording.directory", "Directory", "Where recordings go. Empty: Recordings/ in the XDG videos directory. Takes a leading ~.", "Videos/Recordings", root.aFolder),
                                ck("recording.hardware", "Encode on the GPU", "VA-API when it can; software if not."),
                                ck("recording.trimAfter", "Trim after recording", "A finished recording opens in TRIM VIDEO, to cut and save it. Off: only the notification."),
                                ck("recording.sharePicker", "Screen sharing in the shell's plate", "A program that asks to share the screen is answered from the shell, not from Hyprland's picker. Needs the portal set to run crit-share-picker.")
                            ]
                        }
                    ]
                }
            ]
        },
        {
            id: "screens",
            title: "Screens",
            icon: "desktop_windows",
            pages: [
                {
                    // the displays window's own page (DisplaysPane.qml)
                    title: "Arrangement",
                    custom: "displays",
                    groups: []
                },
                {
                    title: "Options",
                    groups: [
                        {
                            title: "Displays window",
                            fields: [
                                sp("displays.confirm", "Keep or put back", "Seconds a change in the displays window waits to be kept before the screens go back as they were. 0: kept at once.", 0, 120, 1, "s"),
                                ck("displays.restore", "Make kept layouts again", "At start, after Hyprland reloads its config (which puts its own monitor rules back) and when a screen is plugged in.")
                            ]
                        }
                    ]
                },
                {
                    title: "Tablet",
                    groups: [
                        {
                            title: "Convertible",
                            fields: [
                                sw("tablet.enabled", "Tablet side", "The hinge's tablet-mode switch and the accelerometer, where there are any."),
                                f("radio", "tablet.autoRotate", "Auto-rotate", "Turn the built-in screen with the machine: in tablet mode only, always, or never. The control panel's ROTATION LOCK holds it.", {
                                    opts: [
                                        {
                                            v: "tablet",
                                            l: "In tablet mode"
                                        },
                                        {
                                            v: "always",
                                            l: "Always"
                                        },
                                        {
                                            v: "never",
                                            l: "Never"
                                        }
                                    ]
                                }),
                                tx("tablet.output", "Screen", "The output that turns. Empty: the built-in one (eDP, LVDS, DSI).", "the built-in screen"),
                                ck("tablet.keyboard", "Keyboard in tablet mode", "Folding into tablet mode counts as a touch, so a focused text field brings up the on-screen keyboard.")
                            ]
                        },
                        {
                            title: "Palm rejection",
                            fields: [
                                sw("touch.palmRejection", "Palm rejection", "Tell a hand resting on the touchscreen from a finger meaning it. The pen rules and the reach keep touches from every app, through the shell's Hyprland plugin; the grip and cluster rules keep the shell's edge zones and the gesture daemon from taking a hand for a tap, a stroke or a gesture."),
                                ck("touch.penGuard", "Whole screen while the pen is near", "While the screen's own pen is in range, a touch anywhere on the screen is the hand holding it, and the gesture daemon makes no gestures. libinput alone only drops a patch beside the pen. Needs the shell's Hyprland plugin for the apps."),
                                sp("touch.penGrace", "After the pen goes", "And for this long after the pen leaves range: the heel of the hand lands as the pen lifts away.", 0, 5000, 50, "ms"),
                                sp("touch.palmReach", "Reach", "A touch landing this close to one already held back is the same hand (its knuckles, its little finger). 0: no.", 0, 200, 5, "mm"),
                                sp("touch.holdTime", "Grip", "A finger that rests still this long is a grip (a thumb holding the tablet, a hand on the lid's edge): no tap when it lifts, no stroke if it slides, not one of a gesture's fingers. A tap has to lift sooner.", 100, 3000, 50, "ms"),
                                sp("touch.clusterDistance", "Cluster distance", "Touches landing closer together than this, within the cluster time, are parts of one hand: two fingertips can't land that close. The gesture daemon leaves them out of its finger counts.", 0, 50, 1, "mm"),
                                sp("touch.clusterTime", "Cluster time", "How close in time those landings are. The shell's edge zones also take any two fingers on one zone, or a second landing on it this soon after the first, for a hand.", 0, 2000, 10, "ms"),
                                ck("touch.clusterApps", "Cluster rule for the apps", "Hold back from the apps a touch landing that close to another, too. Off by default: a pinch can start with the fingers together, and losing the second finger turns a zoom into a pan.")
                            ]
                        },
                        {
                            title: "Touch test",
                            // (a key under the fields: it opens that app)
                            tool: {
                                key: "touchtest",
                                label: "Open the touch test",
                                tip: "A page that shows each finger on the screen, the gesture daemon's last gestures, the frame's touch zones and the on-screen keyboard's cue"
                            },
                            fields: [
                                tx("touch.gestureFile", "Gesture file", "A file a touchscreen gesture daemon writes each gesture to, for the touch test page: one line, \"<n> <kind> <fingers> <direction>\", n counted up. Read only while that page is open. Empty: $XDG_RUNTIME_DIR/criticality-gestures.", "$XDG_RUNTIME_DIR/criticality-gestures")
                            ]
                        }
                    ]
                },
                {
                    title: "Pointer",
                    groups: [
                        {
                            title: "Mouse",
                            fields: [
                                sw("pointer.setSpeed", "Set the pointer speed", "Off: the speed is whatever your Hyprland config says. Needs a Lua config (Hyprland 0.57+)."),
                                sl("pointer.speed", "Pointer speed", "Hyprland's input sensitivity, applied as you let the slider go: -1 slowest, 0 libinput's own, 1 fastest. Every mouse and touchpad alike.", -1, 1, 0.05, false, {
                                    settle: true
                                })
                            ]
                        }
                    ]
                }
            ]
        },
        {
            // the network and Bluetooth settings windows, as pages
            // (NetworkPane.qml, BluetoothPane.qml)
            id: "network",
            title: "Network",
            icon: "lan",
            pages: [
                {
                    title: "Network",
                    custom: "network",
                    groups: []
                }
            ]
        },
        {
            id: "bluetooth",
            title: "Bluetooth",
            icon: "bluetooth",
            pages: [
                {
                    title: "Bluetooth",
                    custom: "bluetooth",
                    groups: []
                }
            ]
        },
        {
            id: "osk",
            title: "Keyboard",
            icon: "keyboard",
            pages: [
                {
                    title: "On-screen keyboard",
                    groups: [
                        {
                            title: "On-screen keyboard",
                            fields: [
                                sw("osk.enabled", "On-screen keyboard", "It floats over the windows and types through the Wayland input method. While on it holds the seat's input method, so leave it off to use fcitx5 or ibus."),
                                f("radio", "osk.show", "Opens", "What brings it up by itself: a tap on the touchscreen in a text field (a tap anywhere else brings nothing), every field that takes focus, or nothing: only by hand (ipc call osk toggle).", {
                                    opts: [
                                        {
                                            v: "touch",
                                            l: "A tap in a field"
                                        },
                                        {
                                            v: "always",
                                            l: "Always"
                                        },
                                        {
                                            v: "never",
                                            l: "By hand"
                                        }
                                    ]
                                }),
                                sl("osk.width", "Width", "Its width, as a share of the screen's.", 0.2, 1, 0.05, true),
                                tx("osk.layout", "Layout", "The XKB layout of the keys it sends: match the keyboard's."),
                                ck("osk.preview", "Key preview", "A magnified key over the finger while it's down (never in a password field)."),
                                ck("osk.swipe", "Swipe typing", "Draw a finger across a word's letters without lifting: the word goes in when the finger lifts, with the runners-up in the keyboard's header. Never in a password field."),
                                tx("osk.words", "Swipe word list", "A file of words for swipe typing, one a line as \"word frequency\" (the frequency optional), commonest first. Empty: the English list the package builds.", "assets/words/en.txt", root.aFile),
                                tx("osk.inputFile", "Input file", "A file a touchscreen gesture daemon writes \"touch\" to at every tap on the screen, and \"keys\" at a hardware key or the pointer. Empty: $XDG_RUNTIME_DIR/criticality-input.", "$XDG_RUNTIME_DIR/criticality-input")
                            ]
                        }
                    ]
                }
            ]
        },
        {
            id: "logging",
            title: "Logging",
            icon: "receipt_long",
            pages: [
                {
                    title: "Log file",
                    groups: [
                        {
                            title: "Log",
                            fields: [
                                sw("logging.enabled", "Log file", "$XDG_STATE_HOME/criticality/shell.log, or $CRITICALITY_LOG. It outlives a crash or a hard reboot."),
                                f("radio", "logging.level", "Level", "The least the shell's own lines are written at. Qt's and Quickshell's messages: warnings up, whatever this says.", {
                                    opts: ["debug", "info", "warn", "error"]
                                }),
                                ls("logging.debugCategories", "Debug categories", "Categories written down to debug whatever the level says: action, hypr, clipboard, ...", {
                                    ordered: false,
                                    hint: "category"
                                }),
                                sp("logging.maxSizeKb", "Rotate at", "The file rotates at this size.", 64, 65536, 64, "KB"),
                                sp("logging.keep", "Old files kept", "Rotated files kept beside it.", 0, 20, 1, ""),
                                sp("logging.heartbeat", "Heartbeat", "Seconds between heartbeat lines (load, free memory, the shell's size, how late it ran). 0: none.", 0, 3600, 10, "s"),
                                sp("logging.stallSeconds", "Stall watchdog", "Seconds the shell's main thread may hang before the watchdog writes it down. 0: off.", 0, 120, 1, "s")
                            ]
                        }
                    ]
                }
            ]
        },
        {
            // the plant room (PlantPane.qml): NixOS generations, the
            // flake's inputs, the store
            id: "nixos",
            title: "Plant room",
            icon: "factory",
            pages: [
                {
                    title: "Plant room",
                    custom: "plant",
                    groups: []
                }
            ]
        }
    ]

    // every field, in the order of `parts`, each knowing where it lives
    // (`section` counts in `sections`, where Common is before them)
    readonly property var fields: {
        const out = [];
        parts.forEach((sec, si) => sec.pages.forEach((page, pi) => page.groups.forEach(g => g.fields.forEach(fd => {
            fd.section = si + 1;
            fd.page = pi;
            fd.group = g.title;
            fd.trial = trials[fd.k] ?? "";
            out.push(fd);
        }))));
        return out;
    }
    readonly property var byKey: {
        const out = {};
        for (const fd of fields)
            out[fd.k] = fd;
        return out;
    }
}
