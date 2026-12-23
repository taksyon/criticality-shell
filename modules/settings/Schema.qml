// modules/settings/Schema.qml
import QtQuick
import qs.services

// What the settings window shows: every key of config/Config.qml, with its
// default, the control it is set by and a line on what it does. A key added
// to Config.qml needs a line here too (tools/check-settings.py compares the
// two, defaults and all).
//
// A page with `custom` holds no fields: the window shows that page's own
// editor in their place ("scheme": SchemeEditor.qml), or one of the other
// windows' panes, whole ("network", "bluetooth", "displays", "plant").
//
// A field: { k: "appearance.fontScale", kind, d: default, label, tip } and,
// by kind:
//   switch, check       a bool
//   spin                a number: min, max, step, decimals (0: an int)
//   slider, dial        a number: min, max, step; settle (a slider that
//                       is set when let go, not along the drag)
//   text                a string: hint (the placeholder)
//   combo               a string or number: opts (values, or { v, l }),
//                       free (true: any text may be typed too)
//   radio               a string: opts
//   font                a string: a font family
//   list                a list of strings: opts (what may be added; none:
//                       anything), ordered (false: no up and down keys)
//   ints                a list of ints
//   map                 an object of strings: keyLabel, valueLabel
//   records             a list of objects, a row of fields to each: columns
//                       ([{ k, l: heading, hint, kind: "colour" }])
//   json                anything else (a list of objects), typed as JSON:
//                       hint
QtObject {
    id: root

    function f(kind: string, k: string, d: var, label: string, tip: string, more: var): var {
        return Object.assign({
            kind: kind,
            k: k,
            d: d,
            label: label,
            tip: tip
        }, more ?? {});
    }
    function sw(k: string, d: bool, label: string, tip: string): var {
        return f("switch", k, d, label, tip);
    }
    function ck(k: string, d: bool, label: string, tip: string): var {
        return f("check", k, d, label, tip);
    }
    function sp(k: string, d: real, label: string, tip: string, min: real, max: real, step, unit, decimals): var {
        return f("spin", k, d, label, tip, {
            min: min,
            max: max,
            step: step ?? 1,
            unit: unit ?? "",
            decimals: decimals ?? 0
        });
    }
    function sl(k: string, d: real, label: string, tip: string, min: real, max: real, step: real, percent, more): var {
        return f("slider", k, d, label, tip, Object.assign({
            min: min,
            max: max,
            step: step,
            percent: percent ?? false
        }, more ?? {}));
    }
    function tx(k: string, d: string, label: string, tip: string, hint): var {
        return f("text", k, d, label, tip, {
            hint: hint ?? ""
        });
    }
    function ls(k: string, d: var, label: string, tip: string, more: var): var {
        return f("list", k, d, label, tip, Object.assign({
            ordered: true
        }, more ?? {}));
    }

    readonly property var alarmKeys: ["outlet", "pressure", "load", "battery", "units", "userUnits", "journal", "trip", "volume", "drive", "burnup", "restart", "charger", "dispatch", "netmon", "ids", "firewall"]

    readonly property var sections: [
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
                                f("combo", "appearance.scheme", "dark", "Colour scheme", "A bundled scheme, or the path of your own: a Caelestia scheme.json, or a \"name hex\" list (the Colours page saves those). A scheme picked with the launcher's :scheme wins over this until another is picked there.", {
                                    opts: Object.keys(Colours.builtins).concat(Colours.saved),
                                    free: true
                                }),
                                f("font", "appearance.font", "Hack Nerd Font Propo", "Panel font", "The face of every legend and readout. Pick one with digits of one width, so readouts don't shift as they change."),
                                f("font", "appearance.sansFont", "Hack Nerd Font Propo", "Launcher font", "App names in the launcher."),
                                f("font", "appearance.iconFont", "Material Symbols Sharp", "Icon font", "The Material Symbols face the glyphs are drawn from."),
                                sl("appearance.fontScale", 1, "Text size", "Multiplies every text size. From 0.85 to 1.1 only the text changes; beyond, the whole shell is drawn larger or smaller with it.", 0.5, 2, 0.05, false, {
                                    settle: true
                                })
                            ]
                        },
                        {
                            title: "Motion",
                            fields: [
                                f("dial", "appearance.animationSpeed", 1, "Animation time", "Multiplies every animation's duration: 2 is twice as slow, 0 turns them off.", {
                                    min: 0,
                                    max: 3,
                                    step: 0.05
                                }),
                                ck("appearance.animateCore", true, "Spin the core and rings", "The bar's core and its rings turn."),
                                sp("appearance.ambientFps", 20, "Ambient frames", "Frames a second for the motion that never stops (the bar's core, the charge sweep). Most of the shell's idle CPU: 20 is smooth enough, 0 holds it all still.", 0, 60, 1, "fps")
                            ]
                        },
                        {
                            title: "Glass",
                            fields: [
                                sl("appearance.transparency", 0, "Transparency", "See-through panels: 0 is solid, 30% lets that much of what's behind show through the frame, bar, drawers and panels. Displays and instruments stay solid.", 0, 0.9, 0.05, true),
                                ck("appearance.blur", true, "Blur what shows through", "Hyprland blurs what shows through (frosted glass). Only while transparency is above 0; needs Hyprland's Lua config."),
                                ck("appearance.windowBorders", false, "Window borders in the frame's colour", "Hyprland draws window borders in the colour of the frame's line, the focused window's brighter, following the scheme (the borders only). Off: your Hyprland config's own. Needs Hyprland's Lua config.")
                            ]
                        },
                        {
                            title: "Window close",
                            fields: [
                                sw("closeEffect.enabled", true, "SCRAM close", "A closing window loses its picture like a cut monitor feed: it tears and snows, folds to a line and a dot, and only then goes. Needs the shell's Hyprland plugin (the Home Manager module's hyprland.plugin.enable); without it windows close as usual."),
                                sp("closeEffect.duration", 650, "Duration", "The burst, before the window really goes; scaled by the animation speed, and off at speed 0.", 100, 5000, 50, "ms"),
                                sl("closeEffect.intensity", 1, "Intensity", "How hard the picture breaks up: 0 calm to 3 wild.", 0, 3, 0.1),
                                ck("closeEffect.collapse", true, "Power off", "The tube powers off at the end: the picture folds to a bright line, the line to a dot that cools."),
                                tx("closeEffect.caption", "SCRAM", "Plate", "The annunciator plate lit over the picture until the tube folds; empty for none.", "SCRAM"),
                                ck("closeEffect.flash", true, "Plate flashes", "The plate flashes instead of burning steady."),
                                tx("closeEffect.sound", "glitch", "Sound", "Played as it starts: a sound's name (assets/sounds, or your own sounds directory's); empty for none.", "glitch"),
                                ck("closeEffect.themed", true, "Scheme colours", "Amber phosphor, a red plate, the scheme's dead screen. Off: the plugin's own colours, or what your Hyprland config sets.")
                            ]
                        },
                        {
                            title: "Window focus",
                            fields: [
                                ck("windows.unfocusOnLeave", true, "Floating windows let go", "A focused floating window loses focus, and shows as inactive, when the pointer leaves it for the bare desktop; coming back over it focuses it again. Only a pointer that was over the window and left: one focused from the keyboard keeps focus until then. Needs the shell's Hyprland plugin and Hyprland's follow_mouse at 1.")
                            ]
                        },
                        {
                            title: "Window shapes",
                            fields: [
                                ck("windows.shapes.enabled", true, "Shaped windows", "Windows drawn in a shape (a cross, cut corners, an outline of rectangles) and given it by a crit_shape window rule or hl.plugin.shape.set get their border and pointer area along it. For windows made that way, like the darkroom: an ordinary app's picture is never cut. Off, every window is a rectangle again. Needs the shell's Hyprland plugin."),
                                ck("windows.shapes.border", true, "Outline", "A border along a shaped window's outline, in Hyprland's border colours (with appearance's window borders, the frame's line colour), and its shadow while Hyprland draws shadows."),
                                ck("windows.shapes.passThrough", false, "Pointer passes through", "The pointer goes through the empty parts of a shaped window to whatever is underneath: clicks, hover and scrolling reach the window or desktop below. A dragged window dropped over one lands on the shaped window's box, not on what is underneath."),
                                ck("windows.shapes.darkroom", true, "Darkroom", "The screenshot preview is the shape of its plates and trays: with the pointer passing through, the room round them no longer takes clicks, and blur stays behind the plates.")
                            ]
                        },
                        {
                            title: "Touchpad scrolling",
                            fields: [
                                sl("scroll.speed", 1, "Speed", "How far a list moves for how far two fingers go on the touchpad: 1 is as far, 1.5 half as far again. A mouse wheel keeps its own steps.", 0.25, 4, 0.05),
                                ck("scroll.followHyprland", true, "Undo Hyprland's factors", "Divide out the scroll factors Hyprland sets for the apps (input:touchpad:scroll_factor, a window rule's scroll_touchpad), so the shell keeps its own speed. crit-shell ipc call scroll status shows what it reads."),
                                ck("scroll.coast", true, "Coast", "A list carries on when the fingers lift, slowing to a stop.")
                            ]
                        },
                        {
                            title: "Night light",
                            fields: [
                                sw("nightLight.enabled", true, "Night light", "The screen warms in the evening and back in the morning (Hyprland's colour transform, by hyprsunset). The control panel holds it on or off until the sun next turns, and sets the warmth. Not with gammastep or wlsunset running too."),
                                sp("nightLight.night", 3400, "Night", "The night's colour temperature; lower is warmer. The control panel's rod moves it too.", 1500, 6500, 100, "K"),
                                sp("nightLight.day", 6500, "Day", "The day's; 6500 is neutral.", 3000, 10000, 100, "K"),
                                tx("nightLight.schedule", "sun", "Schedule", "\"sun\": by sunrise and sunset where the weather is for (Panels › Dashboard › Weather). Or fixed times, \"21:00-07:00\", with half-hour ramps outside them.", "sun or 21:00-07:00"),
                                sp("nightLight.evening", 150, "Warming starts", "Minutes before sunset the warming starts; the morning's ends as long after sunrise.", 0, 360, 10, "min"),
                                sp("nightLight.dusk", 30, "Full by", "Minutes after sunset it is fully warm; the morning's starts as long before sunrise.", 0, 120, 5, "min")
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
                                sp("border.thickness", 8, "Thickness", "The screen frame's width.", 0, 40, 1, "px"),
                                sp("border.rounding", 14, "Rounding", "The radius of the frame's inner corners.", 0, 60, 1, "px"),
                                ck("border.brackets", true, "Corner brackets", "Corner brackets with a red pip, as on the boot screens."),
                                f("combo", "border.tools", "slots", "Tools in the frame", "How the event log, assistant, level gauges, calculator and timer show in the frame. Slots: a lit slot each. Dark: the same slots, unlit until the pointer is against their edge or one wants looking at. Bay: no slots, one rail of labelled keys out of the middle of the tool edge.", {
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
                                sp("border.toolsDwell", 180, "Wake after", "How long the pointer rests against an edge before dark slots wake or the service bay's rail comes out.", 0, 1000, 10, "ms")
                            ]
                        },
                        {
                            title: "Wallpaper",
                            fields: [
                                sw("wallpaper.enabled", true, "Draw the wallpaper", "Off: the background is left to another program."),
                                tx("wallpaper.directory", "", "Image directory", "Where the launcher's :wallpaper looks for images (and its subfolders). Empty: Wallpapers/ in your XDG pictures directory.", "Pictures/Wallpapers"),
                                tx("wallpaper.colour", "", "Flat colour", "One flat colour in place of the image: #1a1b26, or \"scheme\" for the scheme's background colour. Empty: the image. A later pick in :wallpaper wins until this changes.", "#rrggbb or scheme"),
                                ck("wallpaper.live", false, "Live core", "Draw the reactor core in place of the image: assemblies glow with CPU load, coolant flows with memory. Holds still while locked, with the screens off or under a fullscreen window."),
                                ck("colours.fromWallpaper", false, "Scheme from wallpaper", "Draw the colour scheme from the wallpaper image and switch to it whenever the wallpaper changes.")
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
                                sw("bar.persistent", true, "Always shown", "Off: the bar hides to a thin strip and slides out on hover."),
                                sp("bar.width", 52, "Width", "The bar's width (never under 40). From about 90 the status lamps sit two abreast.", 40, 160, 1, "px"),
                                f("combo", "bar.side", "left", "Side", "The edge of the screen the bar stands on. The drawers on that edge come out from under it.", {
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
                                sw("bar.clickToOpen", false, "Click to open panels", "The bar's entries open their panels on a click, never on hover (as on a wide bar). A lamp's own click then moves to the middle or right button."),
                                sp("bar.height", 44, "Height", "The bar's height along the top or bottom of the screen (never under 40).", 40, 120, 1, "px"),
                                sp("bar.sideSizes.left", 0, "Kept width on the left", "The width the bar goes back to on the left edge: kept as it leaves it. 0: Width as it is.", 0, 160, 1, "px"),
                                sp("bar.sideSizes.right", 0, "Kept width on the right", "The width the bar goes back to on the right edge: kept as it leaves it. 0: Width as it is.", 0, 160, 1, "px"),
                                sp("bar.sideSizes.top", 0, "Kept height at the top", "The height the bar goes back to along the top: kept as it leaves it. 0: Height as it is.", 0, 120, 1, "px"),
                                sp("bar.sideSizes.bottom", 0, "Kept height at the bottom", "The height the bar goes back to along the bottom: kept as it leaves it. 0: Height as it is.", 0, 120, 1, "px"),
                                ls("bar.entries", ["logo", "workspaces", "activeWindow", "spacer", "tray", "status", "clock", "power"], "Entries", "What the bar holds, top to bottom.", {
                                    opts: ["logo", "launcher", "workspaces", "activeWindow", "spacer", "tray", "status", "clock", "power"]
                                }),
                                ls("bar.excludedScreens", [], "Screens without a bar", "Outputs that get no bar, by name (DP-3, eDP-1).", {
                                    ordered: false,
                                    hint: "output name"
                                })
                            ]
                        },
                        {
                            title: "Window title, tray and wheel",
                            fields: [
                                sp("bar.activeWindow.maxLength", 180, "App name length", "The longest the app name is drawn; longer names are cut short. On the usual bar this much bar is kept for it under the workspaces; on a wide bar, or along the top or bottom, it stands in the pocket.", 40, 600, 10, "px"),
                                ck("bar.activeWindow.title", false, "Window title beside the name", "Along a top or bottom bar, the focused window's title after the app's name (under it in the pocket on a wide bar, where the channel is deep enough). Off: the name alone."),
                                ls("bar.tray.hidden", [], "Hidden tray items", "Tray items left out, by a part of their id or title (any case): \"blueman\" where the Bluetooth panel stands in for Blueman's applet.", {
                                    ordered: false,
                                    hint: "part of an id or title"
                                }),
                                ck("bar.scroll.workspaces", true, "Wheel over the workspaces changes workspace", "Scrolling on the workspace cells steps through them."),
                                ck("bar.scroll.volume", true, "Wheel over the lamps changes volume", "Scrolling on the status lamps turns the volume.")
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
                                sp("bar.workspaces.shown", 6, "Cells shown", "Numbered cells on show, and the size of a group (1-6, 7-12, ...).", 1, 20, 1, ""),
                                ck("bar.workspaces.showEmpty", true, "Show empty cells", "Empty workspaces get a cell too, in groups of the number shown."),
                                ck("bar.workspaces.perMonitor", false, "Only this monitor's", "Each bar lists only the workspaces on its own monitor."),
                                ck("bar.workspaces.windowPips", true, "Window pips", "One pip per window under the number (at most 3).")
                            ]
                        },
                        {
                            title: "Special workspaces",
                            fields: [
                                ck("bar.workspaces.specials", true, "Show special workspaces", "Special workspaces as their own cells under the rest, in yellow, blue and green by turns."),
                                ck("bar.workspaces.spareSpecial", true, "A spare cell", "One empty cell for a new special workspace, named s1, s2, ... (click it to open it)."),
                                ck("bar.workspaces.tuckSpecials", true, "Tuck them in a drawer", "The special cells stay in a drawer under the numbered ones, out only while a special workspace is open."),
                                ck("bar.workspaces.specialSign", true, "Sign on an empty one", "A sign in the middle of the screen while an empty special workspace is open."),
                                ls("bar.workspaces.specialOrder", ["special"], "Order", "These names first, in this order; then other names alphabetically, then s1, s2, ... Keep it in step with any swipe that cycles special workspaces.", {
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
                                ck("bar.status.alarms", true, "Master alarm", "Flashes while an alarm on the annunciator board waits to be acknowledged."),
                                ck("bar.status.lockKeys", true, "Lock keys", "Caps Lock and Num Lock."),
                                ck("bar.status.audio", true, "Audio", "The output's volume; click for the audio panel."),
                                ck("bar.status.microphone", true, "Microphone mute", "A mic-off mark on the audio lamp while the mic is muted."),
                                ck("bar.status.kbLayout", false, "Keyboard layout", "The active keyboard layout."),
                                ck("bar.status.submap", true, "Submap", "Lit with the name of Hyprland's submap (a key layer that is locked on) while one is."),
                                ck("bar.status.network", true, "Network", "Wi-Fi or wired; click for the network panel."),
                                ck("bar.status.vpn", true, "VPN", "The network lamp shows the VPN: a padlock on the link while one is up (amber while it switches), flashing red when one dropped."),
                                ck("bar.status.bluetooth", true, "Bluetooth", "Click for the Bluetooth panel."),
                                ck("bar.status.battery", true, "Battery", "The charge rod; click for the power supply panel."),
                                ck("bar.status.notifications", true, "Notifications", "Lit while notifications wait unread; click for the log."),
                                ck("bar.status.updates", true, "Updates", "NixOS: lit while a rebuild is pending; hover for the flake's inputs and the rebuild key."),
                                ck("bar.status.drives", true, "Drives", "Shown while a removable drive is in, lit while one is mounted; hover to mount, unmount or eject."),
                                ck("bar.status.lamps", true, "Script lamps", "Lamps lit by scripts (crit-shell ipc call lamps set); click for the list, right-click one to put it out.")
                            ]
                        },
                        {
                            title: "Clock",
                            fields: [
                                ck("bar.clock.twentyFourHour", true, "24-hour", "Off: a 12-hour clock."),
                                ck("bar.clock.showSeconds", true, "Seconds", "A third pair of digits."),
                                ck("bar.clock.showDate", true, "Date", "The day and month under the time.")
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
                                tx("plant.unitName", "UNIT 01", "Unit name", "The name on the core monitor and the lock screen."),
                                sp("plant.interval", 2000, "Sampling interval", "How often load, temperature and memory are read.", 250, 60000, 250, "ms"),
                                tx("plant.sensor", "", "Temperature sensor", "An hwmon sensor: \"coretemp/Package id 0\", or a temp*_input path. Empty: the shell picks the CPU's.", "coretemp/Package id 0"),
                                sp("plant.tempWarn", 0, "Warn at", "The temperature that reads as high. 0: 5 °C under the sensor's critical limit (85 without one).", 0, 150, 1, "°C"),
                                sp("plant.tempMax", 105, "Full scale", "The top of the temperature dial.", 40, 150, 1, "°C"),
                                sl("plant.loadWarn", 0.85, "Load warning", "The CPU load that reads as high.", 0, 1, 0.01, true),
                                sp("plant.channels", 8, "Fuel channels", "Processes listed on the fuel channel panel.", 1, 40, 1, ""),
                                f("map", "plant.hosts", ({}), "Per machine", "A machine's own warning temperature and sensor, where one shell.json serves several: its host name, and the keys that differ there as JSON, such as { \"tempWarn\": 98 }.", {
                                    keyLabel: "Host name",
                                    valueLabel: "Its settings (JSON)",
                                    json: true
                                })
                            ]
                        },
                        {
                            title: "Battery",
                            fields: [
                                f("ints", "battery.warnLevels", [20, 10, 5], "Warn at", "Charge levels (%) to warn at on the way down, as toasts; the lowest two are alarms.", {
                                    min: 1,
                                    max: 99,
                                    unit: "%"
                                }),
                                sp("battery.criticalLevel", 3, "Critical level", "At or under this, a minute is counted down to the critical action; plugging in calls it off. 0: never.", 0, 50, 1, "%"),
                                f("combo", "battery.criticalAction", "hibernate", "Critical action", "What happens at the critical level: one of the session commands, or only a warning.", {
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
                                ck("battery.followPlatformProfile", true, "Follow the power-mode key", "A power-mode key that only changes the firmware's profile sets the power-profiles daemon's to match.")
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
                                sw("alarms.enabled", true, "In service", "Off: nothing is checked and the board stays dark."),
                                sp("alarms.interval", 60, "Check every", "Seconds between checks of the slow ones (units, journal, volumes, the restart check).", 10, 3600, 10, "s"),
                                ck("alarms.toast", true, "Toast when an alarm trips", "A toast as well as the horn."),
                                sp("alarms.history", 500, "Keep on record", "Turns of the windows (trips, ACK, clears, RESET) the alarm history keeps. 0 keeps none.", 0, 10000, 100, "events"),
                                ls("alarms.disabled", [], "Windows left unfitted", "Alarm windows that are never checked, by key.", {
                                    opts: root.alarmKeys,
                                    ordered: false
                                })
                            ]
                        },
                        {
                            title: "Limits",
                            fields: [
                                sp("alarms.diskPercent", 90, "Volume full at", "A volume this full trips VOLUME LEVEL HI.", 50, 100, 1, "%"),
                                sp("alarms.memoryPercent", 92, "Memory full at", "Memory this full trips PRIMARY PRESS HI.", 50, 100, 1, "%"),
                                sp("alarms.chargerWatts", 0, "Charger at least", "A charger offering fewer watts than this trips OFFSITE POWER DEGRADED, where the port reports it (USB-C). 0 leaves it to the battery draining while plugged in.", 0, 400, 5, "W")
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
                                f("combo", "alarms.journalPriority", 2, "Trip at", "Journal messages at this priority or worse trip the journal alarm. Errors take in what some kernels and services write all day.", {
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
                                sp("alarms.journalMinutes", 15, "Look back", "How far back the journal is read.", 1, 1440, 5, "min"),
                                ls("alarms.journalIgnore", [], "Ignore messages holding", "Messages holding any of these are passed over.", {
                                    ordered: false,
                                    hint: "text in the message"
                                })
                            ]
                        },
                        {
                            title: "Update status",
                            fields: [
                                sw("updates.enabled", true, "Update status", "NixOS built from a flake: the flake's inputs' ages, and whether the running system is behind its source (the bar's updates lamp)."),
                                tx("updates.flake", "", "Flake", "The flake's directory. Empty: where the flake.lock below is (/etc/nixos when that is unset). Takes a leading ~.", "/etc/nixos"),
                                tx("updates.rebuild", "sudo nixos-rebuild switch --flake {flake}", "Rebuild", "The REBUILD key's command, run in a terminal (Launcher › Terminal). {flake} is the directory above."),
                                tx("updates.update", "nix flake update --flake {flake}", "Update", "The UPDATE key's: the flake's inputs brought up to date."),
                                sp("updates.interval", 10, "Check every", "Minutes between checks; also when flake.lock changes and when the panel opens.", 1, 240, 1, "min")
                            ]
                        },
                        {
                            title: "Plant room",
                            fields: [
                                tx("updates.updateInput", "nix flake update {input} --flake {flake}", "Update one input", "An input's UPDATE key in the plant room. {input} is its name."),
                                tx("updates.switchGeneration", "sudo nix-env -p /nix/var/nix/profiles/system --switch-generation {generation} && sudo /nix/var/nix/profiles/system/bin/switch-to-configuration switch", "Switch to a generation", "SWITCH TO: makes {generation} the system's and switches to it (the boot menu's default too)."),
                                tx("updates.deleteGenerations", "sudo nix-env -p /nix/var/nix/profiles/system --delete-generations {generations} && sudo /run/current-system/bin/switch-to-configuration boot", "Delete generations", "DELETE: {generations} is one or more numbers. The running one is never sent."),
                                tx("updates.collect", "nix-store --gc", "Collect garbage", "COLLECT: deletes what no generation or other root still holds."),
                                tx("updates.purge", "sudo nix-collect-garbage --delete-older-than {days}d && sudo /run/current-system/bin/switch-to-configuration boot", "Purge", "PURGE: old generations, then the garbage. {days} is the setting below."),
                                sp("updates.keepDays", 14, "Keep generations for", "PURGE keeps the generations younger than this.", 1, 365, 1, "days")
                            ]
                        },
                        {
                            title: "Flake pin",
                            fields: [
                                tx("alarms.flakeLock", "", "flake.lock", "A flake.lock whose pin is watched for age. Empty tries /etc/nixos/flake.lock. Takes a leading ~.", "/etc/nixos/flake.lock"),
                                tx("alarms.flakeInput", "nixpkgs", "Input", "The input in it to go by."),
                                sp("alarms.flakeDays", 30, "Old after", "A pin older than this trips FUEL BURNUP HI. 0: never.", 0, 365, 1, "days")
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
                                sw("sounds.enabled", true, "Sounds", "Switches, drawers, the annunciator's horn. They play on the default output as their own stream."),
                                f("radio", "sounds.source", "shell", "Whose sounds", "The panel's own sounds with the desktop's event sounds stood down, or the other way round.", {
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
                                f("dial", "sounds.volume", 0.5, "Volume", "On top of the output's own volume.", {
                                    min: 0,
                                    max: 1,
                                    step: 0.01,
                                    percent: true
                                }),
                                f("dial", "sounds.speed", 1, "Sound speed", "Plays every sound faster or slower: 2 is twice as fast (and higher), 0.5 half.", {
                                    min: 0.25,
                                    max: 4,
                                    step: 0.05
                                }),
                                ck("sounds.followAnimation", false, "Follow animation time", "Sounds speed up and slow down with the animations, so motion sounds stay with their strokes. Overrides Sound speed."),
                                sp("sounds.horn", 6, "Horn", "Seconds the horn sounds for an alarm nobody acknowledges. 0: no horn. -1: until it is acknowledged.", -1, 600, 1, "s"),
                                ck("sounds.geiger", true, "Geiger clicks", "The radiation monitor clicks at each count while the core monitor is open."),
                                ls("sounds.muted", [], "Muted sounds", "Sounds left out, by name or the start of one: \"geiger\" silences geiger-1..3, \"toast\" every toast. The names are the files in assets/sounds.", {
                                    ordered: false,
                                    hint: "sound name"
                                }),
                                tx("sounds.directory", "", "Your own sounds", "A directory of .wav files to play instead: one with the same name stands in for a bundled sound.", "a directory of .wav files"),
                                f("radio", "sounds.awake", "never", "Output held awake", "An output that has gone to sleep takes a moment to wake, and a click that late is dropped: the first drawer after a quiet spell. Held awake, none is lost, and the sound card can't power down: a little battery.", {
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
                                sw("dashboard.enabled", true, "Dashboard", "The console out of the top of the frame."),
                                ck("dashboard.showOnHover", true, "Open at the top edge", "It opens when the pointer touches the top edge above it."),
                                sp("dashboard.swipeDistance", 45, "Page swipe", "How far a two-finger sideways swipe goes before it turns the page, in px of scrolling.", 10, 300, 5, "px")
                            ]
                        },
                        {
                            title: "Weather",
                            fields: [
                                tx("dashboard.weather.location", "", "Location", "Empty locates you by IP (ip-api.com). Or \"lat,lon\", or a place name, looked up with Open-Meteo's geocoder.", "by IP address"),
                                ck("dashboard.weather.fahrenheit", false, "Fahrenheit", "Off: Celsius."),
                                sp("dashboard.weather.refreshMinutes", 20, "Refresh every", "How often the forecast is fetched.", 5, 240, 5, "min")
                            ]
                        },
                        {
                            title: "Tape deck",
                            fields: [
                                ls("dashboard.media.preferred", [], "Preferred players", "With no source picked, the first of these that is playing (or else running) takes the deck. A name matches any part of a player's name, desktop entry or bus name: cider, spotify.", {
                                    hint: "player name"
                                }),
                                ls("dashboard.media.apps", [], "Music apps", "What SOURCE offers to start when it isn't running, by desktop entry id or name. Empty finds them: the Music category, audio players, and the usual names (Cider, Spotify, ...).", {
                                    hint: "desktop entry id or name"
                                }),
                                ls("dashboard.media.hidden", [], "Hidden players", "Players left off the deck altogether, matched as above: chromium for a browser's tabs.", {
                                    ordered: false,
                                    hint: "player name"
                                }),
                                tx("dashboard.media.workspace", "music", "App workspace", "The special workspace a music app opens on when SOURCE starts it (Hyprland), so it takes no tile where you are; the view goes to it once it is up. Empty starts it on the current workspace.", "special workspace name"),
                                tx("dashboard.media.ciderToken", "~/.config/criticality/cider-token", "Cider token file", "Optional: a file holding a Cider app token, for the deck's playlists of Cider. Without it the first token made in Cider is used (Settings, Connectivity, Manage External Application Access). Players with the standard playlists interface need none.", "path to a file")
                            ]
                        },
                        {
                            title: "Calendar",
                            fields: [
                                sw("calendar.enabled", true, "Full calendar", "A window of its own, opened from the dashboard's month, with entries and their reminders."),
                                sl("calendar.size", 0.5, "Size", "The share of the screen's area its window opens at, until you resize it.", 0.2, 0.9, 0.05, true),
                                ck("calendar.reminders", true, "Reminders", "Notify when an entry's reminder falls due."),
                                f("records", "calendar.subscriptions", [], "Subscriptions", "Read-only ICS feeds shown beside your own entries: a name, the feed's URL and the colour its entries take. webcal:// is read as https://; CalDAV through its ICS export URL.", {
                                    columns: [
                                        { k: "name", l: "Name", hint: "Work" },
                                        { k: "url", l: "URL or file", hint: "https://… .ics or ~/file.ics" },
                                        { k: "colour", l: "Colour", kind: "colour", hint: "#4fd8c4" }
                                    ]
                                }),
                                sp("calendar.refresh", 30, "Subscription refresh", "Minutes between fetches of the subscriptions.", 5, 1440, 5, "min"),
                                f("json", "clock.zones", [], "World clocks", "Zones on the clock panel, as JSON: [{ \"label\": \"Tokyo\", \"tz\": \"Asia/Tokyo\" }], tz from the TZ database.", {
                                    hint: "[{ \"label\": …, \"tz\": … }]"
                                })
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
                                sw("osd.enabled", true, "Gauges", "The level gauges out of the right side of the frame."),
                                ck("osd.showOnHover", true, "Out at the right edge", "They come out when the pointer touches the right edge."),
                                sp("osd.hideDelay", 900, "Stay out for", "How long they stay out after the last change.", 100, 10000, 100, "ms"),
                                ck("osd.brightness", true, "Backlight gauge", "A gauge for the screen backlight, where there is one."),
                                tx("osd.backlight", "", "Backlight device", "Which /sys/class/backlight device. Empty takes the first.", "the first one")
                            ]
                        },
                        {
                            title: "Control panel",
                            fields: [
                                sw("controls.enabled", true, "Control panel", "The panel out of the bottom frame, near the right corner."),
                                ck("controls.showOnHover", true, "Out of its corner", "It comes out when the pointer goes into its hot corner of the frame, away from the bar (no mark shows it).")
                            ]
                        },
                        {
                            title: "Apparatus rack",
                            fields: [
                                sw("apps.enabled", true, "Apparatus rack", "The shell's own apps as keys, on a plate out of the bottom frame near the left corner."),
                                ck("apps.showOnHover", true, "Out of its corner", "It comes out when the pointer goes into its hot corner of the frame, away from the bar (no mark shows it).")
                            ]
                        },
                        {
                            title: "Calculator",
                            fields: [
                                sw("calculator.enabled", true, "Calculator", "A keypad out of the right frame; sums by bc."),
                                ck("calculator.handle", true, "Handle", "The lit slot in the right frame, below the gauges, that brings it out.")
                            ]
                        },
                        {
                            title: "Assistant",
                            fields: [
                                sw("assistant.enabled", true, "Assistant", "Claude on a plate out of the right frame, through the Claude Code CLI and the account it is signed in to. Two tabs: CLAUDE only talks; CLAUDE CODE reads files and runs commands, and asks first."),
                                ck("assistant.handle", true, "Handle", "The lit slot in the right frame that brings it out. It glows while a reply is coming and flashes when leave is asked."),
                                sp("assistant.width", 520, "Width", "How wide the plate's text is, before scaling. Never more than half the screen.", 320, 1200, 20, "px"),
                                tx("assistant.command", "claude", "Command", "The Claude Code CLI."),
                                tx("assistant.model", "", "Model, CLAUDE", "sonnet, opus, haiku or a model's full name. Empty: the CLI's own."),
                                tx("assistant.codeModel", "", "Model, CLAUDE CODE", "The same, for the CLAUDE CODE tab."),
                                tx("assistant.directory", "~", "Directory", "Where CLAUDE CODE works: files in it are read without asking. ~ is the home directory."),
                                ck("assistant.notify", true, "Notify", "A reply that finishes while its tab isn't in view, and leave asked, as a desktop notification. Clicking it opens the plate on the reply."),
                                ck("assistant.detached", true, "Outlive the shell", "Claude runs apart from the shell: a turn under way, and agents at work, carry on through a restart, a crash or a rebuild of the shell, which takes them up again. Not through a logout or a reboot. Off: Claude is the shell's own child and stops with it."),
                                ls("assistant.dictation", ["whisper-cli", "-nt", "-np", "-m", "~/.local/share/whisper/ggml-base.en.bin", "-f"], "Dictation command", "One word to a row. The recording (a WAV file) is added to the end, and what the command prints is typed in. Empty: no dictation.", {}),
                                f("font", "assistant.messageFont", "", "Messages font", "What you said, what Claude said, and the box you type in. Empty: the panel font."),
                                sp("assistant.messageFontSize", 0, "Messages size", "Before the text size setting. 0: the shell's own (14).", 0, 40, 1, "px"),
                                f("font", "assistant.codeFont", "", "Code font", "The blocks of code in a reply. Empty: the panel font."),
                                sp("assistant.codeFontSize", 0, "Code size", "Before the text size setting. 0: the shell's own (12).", 0, 40, 1, "px"),
                                f("font", "assistant.commandFont", "", "Commands font", "A tool's row in the conversation, and what leave is asked for. Empty: the panel font."),
                                sp("assistant.commandFontSize", 0, "Commands size", "Before the text size setting. 0: the shell's own (12).", 0, 40, 1, "px"),
                                f("font", "assistant.summaryFont", "", "Summaries font", "The panel's own notes, messages waiting their turn, and an agent's line in the agents list. Empty: the panel font."),
                                sp("assistant.summaryFontSize", 0, "Summaries size", "Before the text size setting. 0: the shell's own (11).", 0, 40, 1, "px")
                            ]
                        },
                        {
                            title: "Timer and stopwatch",
                            fields: [
                                sw("timer.enabled", true, "Timer and stopwatch", "A plate out of the right frame, below the calculator: a timer with a bell, and a stopwatch with laps."),
                                ck("timer.handle", true, "Handle", "The lit slot in the right frame, below the calculator's, that brings it out. It glows while one runs and flashes when the timer goes off."),
                                sp("timer.ring", 30, "Bell rings for", "Seconds the bell rings when the timer goes off. 0: no bell (the toast and the flashing slot only); -1: until it is stopped.", -1, 600, 5, "s"),
                                f("ints", "timer.presets", [1, 5, 10, 25], "Preset keys", "Minutes, a key each over the keypad: one starts the timer at once. Four fit.", {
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
                                sw("notifications.enabled", true, "Notification daemon", "Popups at the top right, and the event log from the right edge. Off: notifications are left to another daemon (mako, dunst, ...)."),
                                sp("notifications.timeout", 6000, "Popup stays", "How long a popup stays when the app doesn't say; critical ones stay until dismissed.", 1000, 60000, 500, "ms"),
                                sp("notifications.maxPopups", 4, "Popups at once", "The rest wait their turn.", 1, 12, 1, ""),
                                sp("notifications.history", 100, "Log length", "Notifications the log keeps; the oldest go first.", 0, 1000, 10, ""),
                                sp("notifications.logWidth", 400, "Log width", "How wide the log is, before the shell's own scaling.", 300, 900, 20, "px"),
                                ck("notifications.handle", true, "Handle", "The lit slot at the top of the right frame that brings out the log.")
                            ]
                        },
                        {
                            title: "Toasts",
                            fields: [
                                sw("toasts.enabled", true, "Toasts", "Short status messages up out of the bottom frame edge, beside the bar."),
                                sp("toasts.timeout", 5000, "Toast stays", "Alarms stay twice as long.", 1000, 60000, 500, "ms"),
                                ck("toasts.charger", true, "Charger", "Plugged in, unplugged."),
                                ck("toasts.audioDevice", true, "Audio device", "The output or input changing."),
                                ck("toasts.silence", true, "Silence", "Do-not-disturb going on or off."),
                                ck("toasts.keepAwake", true, "Keep awake", "The idle inhibitor going on or off."),
                                ck("toasts.powerProfile", true, "Power mode", "The power mode changing (the panel's keys, or the laptop's own power-mode key).")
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
                                sw("drives.enabled", true, "Drives", "Removable drives on the bar's drive lamp and its panel: mount, unmount, unlock, eject (through UDisks)."),
                                ck("drives.automount", false, "Mount when plugged in", "Mount a drive's volumes as it comes in. An encrypted one waits for its passphrase."),
                                ck("drives.openOnMount", false, "Open once mounted", "Open the file manager on a volume as it is mounted from the shell."),
                                ck("drives.toast", true, "Toasts", "A toast as a drive comes in, and once it is safe to pull."),
                                ck("files.inShell", false, "Shell file manager", "Open folders in the shell's own file manager (Fuel handling) rather than the desktop's."),
                                ck("files.vimKeys", false, "Vim keys in the file manager", "h j k l, gg/G, / to search, yy dd p, v for a range, r to rename, a/A for a new file or folder, D to the trash, u to undo. Typing then no longer starts a search; the usual keys still work. F1 (or ?) lists them all.")
                            ]
                        },
                        {
                            title: "VPN",
                            fields: [
                                sw("network.vpn.alarm", true, "VPN dropped alarm", "Trip the annunciator's VPN window when a VPN goes down without the shell's lever and stays down for 10 seconds.")
                            ]
                        },
                        {
                            title: "Effluent monitor",
                            fields: [
                                sw("netmon.watch", false, "Watch in the background", "Read the sockets every few seconds even with the window shut, and trip the annunciator's EFFLUENT RADIATION HI window on a red mark. Off: nothing is read while the window is shut."),
                                sp("netmon.interval", 10, "Watch every", "Seconds between reads in the background.", 2, 600, 1, "s"),
                                sp("netmon.refresh", 2, "Refresh every", "Seconds between reads while the window is open.", 1, 60, 1, "s"),
                                f("ints", "netmon.ports", [23, 1337, 3333, 4444, 5555, 6667, 6668, 6669, 7777, 14444, 31337], "Watched ports", "Remote ports marked red: telnet, IRC, mining pools, the usual backdoors. Amber on the LAN.", {
                                    min: 1,
                                    max: 65535,
                                    unit: ""
                                }),
                                tx("netmon.blocklist", "", "Blocklist", "A file of IP addresses and CIDR ranges to mark red, one a line, # for comments. Nothing is downloaded.", "~/.config/criticality/blocklist.txt"),
                                sp("netmon.fanout", 60, "Hosts a minute", "Internet hosts one program may reach in a minute before it is marked as scanning or beaconing. 0: never.", 0, 1000, 5, ""),
                                ck("netmon.resolve", true, "Look up host names", "Show internet hosts by name (a reverse DNS lookup through getent), while the window is open.")
                            ]
                        },
                        {
                            title: "Packet detector",
                            fields: [
                                sw("netmon.ids.enabled", false, "Follow the detector", "Follow Suricata's alerts as they are written, list them in the effluent monitor, mark connections to the addresses they name, and trip the annunciator's PERIMETER INTRUSION window."),
                                tx("netmon.ids.eve", "/var/log/suricata/eve.json", "Alert log", "Suricata's eve.json. It has to be readable by you; until it is, the monitor shows the detector OFFLINE.", "/var/log/suricata/eve.json"),
                                sp("netmon.ids.minSeverity", 2, "Ring at severity", "Alerts this bad or worse trip the window: 1 only the worst (red), 2 adds the middling ones (amber), 3 every alert.", 1, 3, 1, ""),
                                sp("netmon.ids.hold", 30, "Hold alerts for", "Minutes an alert stays listed and marks its address, and before the same signature from the same address rings again.", 1, 1440, 5, "min"),
                                ls("netmon.ids.quiet", [], "Quiet signatures", "Signatures that are listed but never ring: any part of the name, or the rule's number. For rules your own machine sets off, like SSDP Amplification.", {
                                    ordered: false,
                                    hint: "part of a signature, or its number"
                                })
                            ]
                        },
                        {
                            title: "Firewall log",
                            fields: [
                                sw("netmon.firewall.enabled", false, "Follow the firewall", "Follow the connections the firewall refuses (the kernel's log), list them in the effluent monitor, and trip CONTAINMENT PRESSURE HI on a burst from one source."),
                                sp("netmon.firewall.burst", 10, "Burst of", "Refused connections from one source that trip the window.", 2, 1000, 1, ""),
                                sp("netmon.firewall.window", 60, "Inside", "Seconds the burst has to come in.", 1, 3600, 5, "s"),
                                sp("netmon.firewall.hold", 30, "Hold bursts for", "Minutes a burst stays on the board, and before the same source rings again.", 1, 1440, 5, "min"),
                                f("ints", "netmon.firewall.ignorePorts", [67, 68, 137, 138, 139, 1900, 5353, 5355], "Ignored ports", "Refused on these ports isn't listed or counted: the LAN's DHCP, NetBIOS, SSDP, mDNS and LLMNR chatter. Multicast and broadcast are always ignored.", {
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
                                sl("settings.size", 0.25, "Opening size", "The share of the screen's area this window opens at. It's a window like any other, and can be resized from there.", 0.1, 0.9, 0.05, true)
                            ]
                        }
                    ]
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
                                sw("launcher.enabled", true, "Launcher", "The app launcher out of the bottom of the frame."),
                                ck("launcher.handle", true, "Handle", "A lit slot in the bottom frame: click it, or drag it up."),
                                ck("launcher.showOnHover", false, "Up at the bottom edge", "It comes up when the pointer touches the bottom edge under it, and goes again when the pointer leaves, unless you've typed in it."),
                                ck("launcher.vimKeys", false, "Vim keys", "Escape goes to normal mode (j/k into the results, i/a to type again) instead of closing."),
                                tx("launcher.nixpkgs", "", "Package catalogue", ":nix searches this flake. Empty: the nixpkgs pinned by the flake the update status watches (already fetched, and quick after the first search), else the registry's nixpkgs.", "the pinned nixpkgs"),
                                ck("launcher.files", true, "Files", "Search your files too, from the third letter typed: plocate's database, else fd. Hidden folders are left out."),
                                ck("launcher.currency", true, "Currencies", "Convert currencies as well as units (20 usd in eur), at the ECB's rates: fetched from frankfurter.app once a day, the first time one is asked for."),
                                tx("launcher.webSearch", "https://duckduckgo.com/?q={}", "Web search", "The last row of every search: {} is where the words go. Empty leaves it off.", "https://duckduckgo.com/?q={}"),
                                f("combo", "launcher.passwords", "", "Password manager", ":pass looks in this one. Automatic takes the first installed of rbw, pass, gopass and op.", {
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
                                sp("launcher.clearAfter", 45, "Clear passwords after", "A password :pass copies is wiped from the clipboard after this long. 0: it stays.", 0, 600, 5, "s"),
                                sp("launcher.shown", 7, "Rows", "Rows on show before the list scrolls.", 3, 20, 1, ""),
                                sp("launcher.width", 640, "Width", "How wide the launcher is, before the shell's own scaling.", 420, 1400, 20, "px"),
                                ls("launcher.terminal", ["xdg-terminal-exec"], "Terminal command", "Runs apps marked Terminal=true; the app's command is appended. One word of the command to a row.", {
                                    hint: "argument"
                                }),
                                ls("launcher.prefix", [], "Launch prefix", "Put in front of every launch (app2unit --, or uwsm app --), so apps get their own systemd unit instead of living under the shell's process.", {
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
                                sw("tools.enabled", true, "Tool rack", "The tool rack and its clipboard history."),
                                ck("tools.paste", true, "Paste a clipboard pick", "A clipboard entry picked with Enter is pasted into the window that had the keyboard (Hyprland presses Ctrl+V). Off: it only goes back on the clipboard."),
                                f("map", "tools.keyNames", ({}), "Key names", "The key trace's names for keys that have none, by XKB key code.", {
                                    keyLabel: "Key code",
                                    valueLabel: "Name"
                                })
                            ]
                        },
                        {
                            title: "Emoji picker",
                            fields: [
                                ck("emoji.type", true, "Paste the pick", "The pick is pasted into the window that had the keyboard (Hyprland presses Ctrl+V). Off: it only goes on the clipboard."),
                                f("font", "emoji.font", "", "Emoji font", "The emoji font family. Empty: Noto Color Emoji."),
                                sp("emoji.columns", 14, "Columns", "Glyphs across the picker.", 8, 28, 1, ""),
                                sp("emoji.rows", 6, "Rows", "Rows of glyphs on show before the grid scrolls.", 3, 14, 1, "")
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
                                sw("fuelmap.enabled", true, "Fuel map", "The line of workspaces, drawn out of the screen by a four-finger swipe up: swipe on sideways to pick one and let go to go there."),
                                sp("fuelmap.swipeDistance", 110, "Swipe per workspace", "How far the fingers go sideways, in touchpad units, to move one workspace along the line. Smaller is quicker.", 30, 400, 10, ""),
                                sp("fuelmap.riseDistance", 80, "Swipe up to open", "How far the fingers go up, in touchpad units, to draw the map all the way out of the screen. Smaller opens it with a shorter swipe.", 30, 240, 10, ""),
                                sw("fuelmap.instantSwitch", true, "Instant switch", "The map zooms into the card and the workspace is there at once, without Hyprland's own slide between workspaces behind it. Needs a Lua config.")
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
                                sw("terminal.enabled", true, "Terminal", "A tray out from under the dashboard, from the key at the right of its selector."),
                                sp("terminal.columns", 80, "Columns", "The grid's width.", 40, 240, 1, ""),
                                sp("terminal.rows", 18, "Rows", "The grid's height; the rows give way on a screen too short for them.", 6, 80, 1, ""),
                                sp("terminal.fontSize", 13, "Font size", "Before the text size setting.", 6, 40, 1, "px"),
                                tx("terminal.shell", "", "Shell", "What it runs. Empty: $SHELL.", "$SHELL"),
                                sp("terminal.scrollback", 2000, "Scrollback", "Lines kept above the screen.", 0, 100000, 500, "lines")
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
                                sw("editor.enabled", true, "Text editor", "PROCEDURES: a text editor with syntax colours, language servers and formatters, the file tree down its left and a vty along its bottom. From the launcher (:edit), the apparatus rack, Fuel handling's EDIT key or crit-shell ipc call editor."),
                                ck("editor.bench", true, "Bench key", "The EDITOR key beside the assistant plate's tabs, which slides the editor out from under it, across the rest of the screen: the bench. Its shortcut and crit-shell ipc call editor bench work without it. The bench needs the assistant: with it off, they open the window."),
                                tx("editor.directory", "", "Opens on", "The folder it opens on with nothing else to go on. Empty: the home directory. Takes a leading ~.", "home"),
                                ck("editor.restore", true, "Reopen the last session", "The folder, the open files and where you were in each, and whether the tree and the vty were out."),
                                ck("editor.recovery", true, "Recovery copies", "Unsaved edits are copied aside two seconds after you stop typing, and offered back when the file is next opened after a crash."),
                                ck("editor.openText", false, "Open text files here", "Text files opened from Fuel handling (Enter) and from the launcher's file results go to the editor instead of the desktop's own app.")
                            ]
                        },
                        {
                            title: "Text",
                            fields: [
                                sp("editor.fontSize", 13, "Font size", "Of the code, before the text size setting.", 8, 32, 1, "px"),
                                sp("editor.tabWidth", 4, "Tab width", "Columns to a tab stop, and to a level of indentation.", 1, 16, 1, ""),
                                ck("editor.insertSpaces", true, "Indent with spaces", "Off: with tabs. A file's own indentation wins while the next is on."),
                                ck("editor.detectIndent", true, "Follow the file's indentation", "Tabs or spaces, and how many, as the file already does it."),
                                ck("editor.wrap", false, "Wrap long lines", "Off: they run off to the right, and the view scrolls sideways."),
                                ck("editor.lineNumbers", true, "Line numbers", "Down the gutter. Faults are marked there either way."),
                                ck("editor.highlight", true, "Syntax colours", "From KSyntaxHighlighting's definitions, in the scheme's display colours. Never for files over 1 MiB."),
                                sp("editor.maxFileMiB", 4, "Largest file", "Bigger files are not opened.", 1, 64, 1, "MiB")
                            ]
                        },
                        {
                            title: "File tree and vty",
                            fields: [
                                ck("editor.tree", true, "Tree out at first", "The file tree is out when the editor first opens; after that it stays as you left it."),
                                ck("editor.vty", false, "Vty up at first", "The vty (a shell in the folder) is up when the editor first opens; after that it stays as you left it."),
                                ck("editor.hidden", true, "Dot files", "Show names starting with a dot in the tree (Ctrl+H there)."),
                                ck("editor.treeSingleClick", false, "One click opens", "A click in the tree opens the file or the folder. Off, a click picks the row and a double click opens, as in Fuel handling."),
                                ls("editor.ignore", [".git", "node_modules", "result", ".direnv", "__pycache__"], "Left out of the tree", "Names never shown in the tree, nor read.", {
                                    ordered: false,
                                    hint: "a file or folder name"
                                })
                            ]
                        },
                        {
                            title: "Language servers and formatters",
                            fields: [
                                ck("editor.lsp", true, "Language servers", "Faults, completion, hover and go to definition from the language's server, where one is installed (nil, clangd, qmlls, ...). Missing servers are skipped quietly."),
                                f("map", "editor.servers", ({}), "Servers", "A language's server, by LSP language id (nix, cpp, python, ...), over the built-in table: the command, split like a shell would without expansions. Empty turns that language's server off.", {
                                    keyLabel: "Language",
                                    valueLabel: "Command"
                                }),
                                f("map", "editor.formatters", ({}), "Formatters", "A language's formatter, over the built-in table: the command reads the text on its input and prints it formatted, or names it with {temp} (a copy in a temporary file). {file}, {ext} and {dir} are the file's path, ending and folder. Empty turns one off.", {
                                    keyLabel: "Language",
                                    valueLabel: "Command"
                                }),
                                ck("editor.formatOnSave", false, "Format on save", "Format each file just before it is saved, with its server or formatter (the editor's ON SAVE key flips this too). A file that can't be formatted is saved as it is.")
                            ]
                        },
                        {
                            title: "Vim",
                            fields: [
                                ck("editor.vim", false, "Vim keys", "Vim's modes in the text: normal, insert, visual and replace, counts, registers, the dot, motions, operators and text objects, searches, marks, macros and : commands (:w :q :e :s :set ...). In the file tree, j k h l, gg G, / n N, dd yy p and the rest. The mode shows under the text."),
                                f("map", "editor.vimMaps", ({}), "Maps", "Keys that stand for others, in Vim's names: the modes (n normal, i insert, v visual; none is n), a space and the keys typed, to what they do. \"i jk\" to \"<Esc>\" leaves insert mode with jk.", {
                                    keyLabel: "Modes and keys",
                                    valueLabel: "Stands for"
                                }),
                                f("combo", "editor.engine", "builtin", "Editing with", "builtin: this editor. nvim or vim: your own Neovim or Vim, with your config, plugins and keys, in a terminal tab (nvim takes every file into one, through a socket of its own; vim gets a tab a file); the tree, the vty and the bench work beside it. Or a command of your own, given +line and the file. Without it installed, the built-in editor, with a note.", {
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
                                sw("lock.enabled", true, "Lock screen", "Off: no lock screen (locking is left to hyprlock, swaylock, ...)."),
                                ck("lock.beforeSleep", true, "Lock before sleep", "Lock when logind says the machine is about to sleep. The shell takes no sleep delay, so pair it with hypridle's before_sleep_cmd."),
                                ck("lock.fingerprint", true, "Fingerprint", "Unlock with an enrolled finger too, when fprintd has one."),
                                tx("lock.pamService", "", "PAM service", "Empty uses the bundled assets/pam.d/criticality; a name (login, swaylock, ...) one from /etc/pam.d.", "bundled"),
                                tx("lock.fingerprintPamService", "", "Fingerprint PAM service", "Empty uses the bundled assets/pam.d/criticality-fingerprint; a name one from /etc/pam.d.", "bundled"),
                                ck("lock.face", true, "Face", "Unlock with your face too, where Howdy is installed: one look when the lock goes up, on waking, and on a key after a while."),
                                tx("lock.facePamService", "", "Face PAM service", "Empty uses the bundled assets/pam.d/criticality-face; a name one from /etc/pam.d.", "bundled"),
                                tx("lock.avatar", "", "Operator photo", "Empty tries ~/.face, then AccountsService's icon.", "~/.face"),
                                tx("lock.consoleScreen", "", "Console screen", "The output that gets the operator console (DP-3). Empty uses the focused monitor; other screens get the core.", "the focused monitor")
                            ]
                        },
                        {
                            title: "Authorisation",
                            fields: [
                                sw("polkit.enabled", true, "Polkit agent", "The plate that asks for your password when a program needs the system's leave (mounting a disk, pkexec, a printer). Only one agent can serve a session: turn this off to keep another (hyprpolkitagent, polkit-gnome).")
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
                                sw("idle.enabled", false, "Idle timeouts", "The shell dims, locks, turns the screens off and suspends as nobody touches the machine. Turn hypridle's own timeouts off with this on. Keep-awake holds it all."),
                                sp("idle.dim", 0, "Dim after", "Seconds without input before the backlight dims. 0: never.", 0, 7200, 10, "s"),
                                sp("idle.dimLevel", 10, "Dim to", "The backlight while dimmed.", 1, 100, 1, "%"),
                                sp("idle.lock", 600, "Lock after", "Seconds without input before the lock. 0: never.", 0, 14400, 10, "s"),
                                sp("idle.warning", 20, "Count before the lock", "A plate counts this many seconds down first; any input, or ACKNOWLEDGE, stops it. 0: lock without one.", 0, 120, 1, "s"),
                                sp("idle.screenOff", 0, "Screens off after", "Seconds without input before the screens go off (DPMS). 0: never.", 0, 14400, 10, "s"),
                                sp("idle.sleep", 0, "Sleep after", "Seconds without input before the machine suspends. 0: never.", 0, 86400, 60, "s"),
                                ls("idle.sleepCommand", [], "Sleep command", "Run instead of suspending, one word to a row (systemctl, suspend-then-hibernate). Empty: the session's suspend.", {
                                    hint: "argument"
                                }),
                                sw("idle.holdOnAudio", true, "Wait while sound plays", "No dimming, lock or sleep while an app is making sound. The counts start again when it stops."),
                                sw("idle.holdOnVideo", true, "Wait while media plays", "The same while a media player says it is playing: a video in a browser or a player, with sound or without."),
                                f("map", "idle.hosts", ({}), "Per machine", "A machine's own timeouts, where one shell.json serves several: its host name, and the keys that differ there as JSON, such as { \"lock\": 600, \"dim\": 0 }.", {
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
                                sp("session.holdMs", 900, "Hold to confirm", "How long a power key is held before it acts.", 0, 5000, 50, "ms")
                            ]
                        },
                        {
                            title: "Commands",
                            fields: [
                                ls("session.lock", ["loginctl", "lock-session"], "Lock", "The command behind LOCK, one word to a row.", {
                                    hint: "argument"
                                }),
                                ls("session.logout", ["sh", "-c", "if uwsm check is-active 2>/dev/null; then exec uwsm stop; elif [ \"$(hyprctl dispatch 'hl.dsp.exit()')\" != ok ]; then hyprctl dispatch exit; fi"], "Log out", "Stops the compositor so the display manager's session ends cleanly. Not `loginctl terminate-session`: SDDM takes that as a failed login and never restarts the greeter.", {
                                    hint: "argument"
                                }),
                                ls("session.suspend", ["systemctl", "suspend"], "Suspend", "The command behind SUSPEND.", {
                                    hint: "argument"
                                }),
                                ls("session.hibernate", ["systemctl", "hibernate"], "Hibernate", "The command behind HIBERNATE.", {
                                    hint: "argument"
                                }),
                                ls("session.reboot", ["systemctl", "reboot"], "Restart", "The command behind RESTART.", {
                                    hint: "argument"
                                }),
                                ls("session.shutdown", ["systemctl", "poweroff"], "Shut down", "The command behind SHUT DOWN.", {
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
                                tx("screenshot.directory", "", "Directory", "Where shots are saved. Empty: Screenshots/ in the XDG pictures directory. Takes a leading ~.", "Pictures/Screenshots"),
                                ck("screenshot.autoSave", false, "Save every shot", "Every shot is saved as soon as it's taken. Off: shots are kept in memory until you save one from the preview."),
                                tx("screenshot.textLanguages", "eng", "Text grab languages", "For tesseract's -l: eng, eng+deu, ... (each needs its tesseract language data)."),
                                ck("screenshot.smartShapes", true, "Smart shapes", "In the editor, a pen stroke held still at its end becomes the line, arrow (straight or curved), rectangle, ellipse, triangle or star it was drawn as."),
                                ls("screenshot.editor", [], "Outside editor", "Run by Shift+E in the preview. {file} is the shot, {dir} the directory above; without a {file} the shot's path is appended. Empty for none.", {
                                    hint: "argument"
                                })
                            ]
                        },
                        {
                            title: "Screen recording",
                            fields: [
                                tx("recording.directory", "", "Directory", "Where recordings go. Empty: Recordings/ in the XDG videos directory. Takes a leading ~.", "Videos/Recordings"),
                                ck("recording.hardware", true, "Encode on the GPU", "VA-API when it can; software if not."),
                                ck("recording.trimAfter", true, "Trim after recording", "A finished recording opens in the trimmer, to cut off its ends. Off: only the notification.")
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
                                sp("displays.confirm", 15, "Keep or put back", "Seconds a change in the displays window waits to be kept before the screens go back as they were. 0: kept at once.", 0, 120, 1, "s"),
                                ck("displays.restore", true, "Make kept layouts again", "At start, after Hyprland reloads its config (which puts its own monitor rules back) and when a screen is plugged in.")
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
                                sw("tablet.enabled", true, "Tablet side", "The hinge's tablet-mode switch and the accelerometer, where there are any."),
                                f("radio", "tablet.autoRotate", "tablet", "Auto-rotate", "Turn the built-in screen with the machine: in tablet mode only, always, or never. The control panel's ROTATION LOCK holds it.", {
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
                                tx("tablet.output", "", "Screen", "The output that turns. Empty: the built-in one (eDP, LVDS, DSI).", "the built-in screen"),
                                ck("tablet.keyboard", true, "Keyboard in tablet mode", "Folding into tablet mode counts as a touch, so a focused text field brings up the on-screen keyboard.")
                            ]
                        },
                        {
                            title: "Palm rejection",
                            fields: [
                                sw("touch.palmRejection", true, "Palm rejection", "Tell a hand resting on the touchscreen from a finger meaning it. The pen rules and the reach keep touches from every app, through the shell's Hyprland plugin; the grip and cluster rules keep the shell's edge zones and the gesture daemon from taking a hand for a tap, a stroke or a gesture."),
                                ck("touch.penGuard", true, "Whole screen while the pen is near", "While the screen's own pen is in range, a touch anywhere on the screen is the hand holding it, and the gesture daemon makes no gestures. libinput alone only drops a patch beside the pen. Needs the shell's Hyprland plugin for the apps."),
                                sp("touch.penGrace", 500, "After the pen goes", "And for this long after the pen leaves range: the heel of the hand lands as the pen lifts away.", 0, 5000, 50, "ms"),
                                sp("touch.palmReach", 30, "Reach", "A touch landing this close to one already held back is the same hand (its knuckles, its little finger). 0: no.", 0, 200, 5, "mm"),
                                sp("touch.holdTime", 500, "Grip", "A finger that rests still this long is a grip (a thumb holding the tablet, a hand on the lid's edge): no tap when it lifts, no stroke if it slides, not one of a gesture's fingers. A tap has to lift sooner.", 100, 3000, 50, "ms"),
                                sp("touch.clusterDistance", 10, "Cluster distance", "Touches landing closer together than this, within the cluster time, are parts of one hand: two fingertips can't land that close. The gesture daemon leaves them out of its finger counts.", 0, 50, 1, "mm"),
                                sp("touch.clusterTime", 150, "Cluster time", "How close in time those landings are. The shell's edge zones also take any two fingers on one zone, or a second landing on it this soon after the first, for a hand.", 0, 2000, 10, "ms"),
                                ck("touch.clusterApps", false, "Cluster rule for the apps", "Hold back from the apps a touch landing that close to another, too. Off by default: a pinch can start with the fingers together, and losing the second finger turns a zoom into a pan.")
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
                                sw("osk.enabled", false, "On-screen keyboard", "It floats over the windows and types through the Wayland input method. While on it holds the seat's input method, so leave it off to use fcitx5 or ibus."),
                                f("radio", "osk.show", "touch", "Opens", "When a text field takes focus: after a touch (if the screen was touched since the last hardware key), always, or only by hand (ipc call osk toggle).", {
                                    opts: [
                                        {
                                            v: "touch",
                                            l: "After a touch"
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
                                sl("osk.width", 0.5, "Width", "Its width, as a share of the screen's.", 0.2, 1, 0.05, true),
                                tx("osk.layout", "us", "Layout", "The XKB layout of the keys it sends: match the keyboard's."),
                                ck("osk.preview", true, "Key preview", "A magnified key over the finger while it's down (never in a password field)."),
                                ck("osk.swipe", true, "Swipe typing", "Draw a finger across a word's letters without lifting: the word goes in when the finger lifts, with the runners-up in the keyboard's header. Never in a password field."),
                                tx("osk.words", "", "Swipe word list", "A file of words for swipe typing, one a line as \"word frequency\" (the frequency optional), commonest first. Empty: the English list the package builds.", "assets/words/en.txt"),
                                tx("osk.inputFile", "", "Input file", "A file holding \"touch\" or \"keys\", whichever was used last, written by a touchscreen gesture daemon. Empty: $XDG_RUNTIME_DIR/criticality-input.", "$XDG_RUNTIME_DIR/criticality-input")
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
                                sw("logging.enabled", true, "Log file", "$XDG_STATE_HOME/criticality/shell.log, or $CRITICALITY_LOG. It outlives a crash or a hard reboot."),
                                f("radio", "logging.level", "info", "Level", "The least the shell's own lines are written at. Qt's and Quickshell's messages: warnings up, whatever this says.", {
                                    opts: ["debug", "info", "warn", "error"]
                                }),
                                ls("logging.debugCategories", [], "Debug categories", "Categories written down to debug whatever the level says: action, hypr, clipboard, ...", {
                                    ordered: false,
                                    hint: "category"
                                }),
                                sp("logging.maxSizeKb", 2048, "Rotate at", "The file rotates at this size.", 64, 65536, 64, "KB"),
                                sp("logging.keep", 3, "Old files kept", "Rotated files kept beside it.", 0, 20, 1, ""),
                                sp("logging.heartbeat", 60, "Heartbeat", "Seconds between heartbeat lines (load, free memory, the shell's size, how late it ran). 0: none.", 0, 3600, 10, "s"),
                                sp("logging.stallSeconds", 5, "Stall watchdog", "Seconds the shell's main thread may hang before the watchdog writes it down. 0: off.", 0, 120, 1, "s")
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

    // every field, in the order above, each knowing where it lives
    readonly property var fields: {
        const out = [];
        sections.forEach((sec, si) => sec.pages.forEach((page, pi) => page.groups.forEach(g => g.fields.forEach(fd => {
            fd.section = si;
            fd.page = pi;
            fd.group = g.title;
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
