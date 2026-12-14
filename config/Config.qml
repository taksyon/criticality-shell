pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io

// User settings, read from $XDG_CONFIG_HOME/criticality/shell.json (or the
// path in $CRITICALITY_CONFIG). Every key is optional: anything missing keeps
// the default below. The file is watched, so edits apply live.
Singleton {
    id: root

    readonly property string path: Quickshell.env("CRITICALITY_CONFIG") || ((Quickshell.env("XDG_CONFIG_HOME") || Quickshell.env("HOME") + "/.config") + "/criticality/shell.json")

    readonly property alias appearance: adapter.appearance
    readonly property alias border: adapter.border
    readonly property alias bar: adapter.bar
    readonly property alias plant: adapter.plant
    readonly property alias session: adapter.session
    readonly property alias lock: adapter.lock
    readonly property alias dashboard: adapter.dashboard

    FileView {
        path: root.path
        watchChanges: true
        blockLoading: true
        printErrors: false
        onFileChanged: reload()

        JsonAdapter {
            id: adapter

            property JsonObject appearance: JsonObject {
                // a Caelestia scheme: its scheme.json, or a "name hex" list
                // like assets/scheme/criticality-dark.txt. Empty: the bundled one
                property string scheme: ""
                property string font: "JetBrains Mono"
                property string iconFont: "Material Symbols Rounded"
                // multiplies every animation duration; 0 turns them off
                property real animationSpeed: 1
                // spin the core and rings (costs a little GPU)
                property bool animateCore: true
            }

            property JsonObject border: JsonObject {
                property int thickness: 8
                property int rounding: 14
                // corner brackets with a red pip, as on the boot screens
                property bool brackets: true
            }

            property JsonObject bar: JsonObject {
                // false: the bar hides to a thin strip and slides out on hover
                property bool persistent: true
                property int width: 52
                property list<string> entries: ["logo", "workspaces", "activeWindow", "spacer", "tray", "status", "clock", "power"]
                property list<string> excludedScreens: []

                property JsonObject workspaces: JsonObject {
                    property int shown: 6
                    // show empty cells, in groups of `shown` (1-6, 7-12, ...)
                    property bool showEmpty: true
                    // only workspaces on this bar's monitor
                    property bool perMonitor: false
                    // one pip per window under the number (max 3)
                    property bool windowPips: true
                }

                property JsonObject activeWindow: JsonObject {
                    // longest the app name may run down the bar, in px
                    property int maxLength: 180
                }

                property JsonObject status: JsonObject {
                    property bool lockKeys: true
                    property bool audio: true
                    property bool microphone: true
                    property bool kbLayout: false
                    property bool network: true
                    property bool bluetooth: true
                    property bool battery: true
                }

                property JsonObject clock: JsonObject {
                    property bool twentyFourHour: true
                    property bool showSeconds: true
                    property bool showDate: true
                }

                property JsonObject scroll: JsonObject {
                    property bool workspaces: true
                    property bool volume: true
                }
            }

            property JsonObject plant: JsonObject {
                property int interval: 2000
                // hwmon sensor, e.g. "coretemp/Package id 0" or a temp*_input path
                property string sensor: ""
                property real tempWarn: 85
                property real tempMax: 105
                property real loadWarn: 0.85
                property string unitName: "UNIT 01"
            }

            property JsonObject session: JsonObject {
                property list<string> lock: ["loginctl", "lock-session"]
                property list<string> logout: ["sh", "-c", "loginctl terminate-session \"$XDG_SESSION_ID\""]
                property list<string> suspend: ["systemctl", "suspend"]
                property list<string> hibernate: ["systemctl", "hibernate"]
                property list<string> reboot: ["systemctl", "reboot"]
                property list<string> shutdown: ["systemctl", "poweroff"]
                property int holdMs: 900
            }

            property JsonObject dashboard: JsonObject {
                property bool enabled: true
                // open when the pointer touches the top edge above it
                property bool showOnHover: true

                property JsonObject weather: JsonObject {
                    // "" locates you by IP (ip-api.com); "lat,lon"; or a
                    // place name, looked up with Open-Meteo's geocoder
                    property string location: ""
                    property bool fahrenheit: false
                    property int refreshMinutes: 20
                }
            }

            property JsonObject lock: JsonObject {
                // false: no lock screen (leave locking to hyprlock, swaylock, ...)
                property bool enabled: true
                // lock when logind says the machine is about to sleep. The
                // shell takes no sleep delay, so pair it with hypridle's
                // before_sleep_cmd for a lock that's up before the screen goes
                property bool beforeSleep: true
                // PAM service: "" uses the bundled assets/pam.d/criticality,
                // a name ("login", "swaylock", ...) one from /etc/pam.d
                property string pamService: ""
                // operator photo; "" tries ~/.face, then AccountsService's icon
                property string avatar: ""
                // output that gets the operator console, e.g. "DP-3"; ""
                // uses the focused monitor. Other screens get the core.
                property string consoleScreen: ""
            }
        }
    }
}
