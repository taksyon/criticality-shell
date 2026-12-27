<!-- docs/dev/components.md -->
# Shared parts and house style

Scaling, which component to reach for, motion, scrolling, colours, sounds, logging, naming, and the QML traps the code records. Notes for whoever works on the code, people and
Claude sessions alike: what is stable and not obvious from one file. No
line numbers, on purpose. If the code and a line here disagree, the code is
right: fix the line in the same change.

## Scaling: three helpers, and which to use (config/Tokens.qml)

- Text: `Tokens.font.tiny|small|body|large|huge` (11, 12, 14, 17, 26 px times `appearance.fontScale`), or `Tokens.font.px(n)` for an odd size. Never a literal `font.pixelSize`.
- Furniture: every px length goes through `Tokens.s(n)` (rounded; `Tokens.sf(n)` unrounded for path and centre maths). `Tokens.ui` is 1 while fontScale is within 0.85 to 1.1, so in that band only text grows and plates keep their size; past it plates follow. Lay out from implicit sizes, never a fixed height round text.
- Form windows: `Tokens.t(n)` scales with the text at every scale. It is the rule in modules/settings, files, editor, radios, shiftlog, grapher, displays, annunciator, plantroom, storage and units. The assistant, planner, processes and tool rack windows use `s()` (netmon mixes both), as do bar, drawers and popouts: follow the file you are in.
- `Icon.size` and `Key.iconSize` are design px: Icon scales itself, never wrap them. For an icon that should follow the text, pass `Tokens.ti(n)`.
- Left literal in practice: 1px edges, values of 2 or less, ratios, counts, durations.
- `Tokens.spacing.*` exists but is all but unused (one use); code writes `Tokens.s(8)` directly.
- Fonts: `Tokens.font.mono` (panel face, may be a sans), `.fixed` (use for columns and code), `.sans`, `.icon`.

## Which part to reach for (components/)

- Two looks: a shared part takes its measures and words from `Look.of(root)`, which is the reactor's set everywhere but under a root that says `dressed: true` (docs/dev/looks.md). Write a legend as a sentence (`"Keep awake"`): `label: true` makes the capitals.
- Text: `Txt` always. It forces `Text.PlainText` because titles, SSIDs, track names are foreign text and Text would render them as HTML. `label: true` gives the small wide-tracked capitals. `FitTxt` is not shared: there is one in modules/bar and one in modules/dashboard.
- Shapes: `CutBox` (45 degree cut corners; `Geom` singleton makes the polygons, "nothing in the control room is rounded"), `Plate`, `Panel` (titled popout panel), `Display` (dark glass), `MachinedPlate` (a drawer plate out of the frame; `edge`, `along`, `out`).
- Markdown to be read: `Markdown` (`text`, `face`, `px`; what the assistant's replies and Document control lay out with). It spells out `<` and turns pictures into links, puts fenced code on a `Display` in `Highlight.js` colours, and colours the rest by element (`assistant.markdown`) through the C++ `MarkdownInk`, since Qt's MarkdownText takes no style sheet.
- On a `Display` use `Colours.display*` colours, or `Colours.lit(c)` for a computed one: plate colours are printed ink on a light scheme.
- On a panel: `Tile` (the ground of a control or a group), `TileMark` (the icon at its left end), `FoldTile` (a row that opens on what sets it), `LevelRow` (an icon, a rod and its reading). The control panel is made of them.
- Controls: `Key` (push key, plays its own key-down/key-up), `KeySwitch`, `LeverSwitch` (both play lever-on/off), `HoldButton` (hold to confirm), `ListRow`, `RodBar`. `Key { strong: true }` is a key to be found at a glance on a panel worked at length (the assistant's): legend in the text colour, a stronger rim, dimmed less when disabled. Do not add sounds on top of these. Only a cap that travels on a skirt (`Key`, the apparatus rack's keys, the service bay's) plays `key-up` as it comes back; a flat button that only lights (`SetButton`, `SetToolButton`) plays `key-down` alone.
- Form controls are not in components/: `modules/settings/Set*.qml` (SetButton, SetField, SetSwitch, SetCombo, SetScrollBar, SetMenu, SetTip ...) are imported by the other modules via `import qs.modules.settings`.
- Tooltips: `modules/settings/SetTip.qml`. Drive it with `want` (and `source`, anything with `hovered`), not `visible`; SetButton and SetToolButton take a `tip:` string.
- A path the user is to give: `FilePicker.ask({caller, owner, mode, ...}, answer => ...)` (services/FilePicker.qml), never a dialog or a list of your own. It answers once, with `ok` false for a cancel; an `owner` destroyed takes the request with it, uncalled, so what must outlive the asker (a plate that shuts) is owned by what the answer is for. `modules/settings/BrowseKey.qml` is the key beside a `SetField`; a setting that is a path gives `tx()` in Schema.qml its fifth argument. Keep the field: a path can always be typed. Tests answer with `FilePicker.requests[0].take([path], false, [])`.
- Windows: `AppWindow` (takes `app`, a key in services/ShellApps.qml; no window closes on Escape).
- A heavy part of an app window (long wrapped text, a Canvas) that is slow to lay out at each resize step: `ReflowHold` over it, with `host` the AppWindow, `liveWidth` (and `liveHeight`) the size it would have and `target` what shows it; lay the part out at its `laidWidth`. It holds the size till the window rests (`AppWindow.resizing`, `settledSize`, windows.holdTextOnResize) and fades a picture of the old into the new. A window opts in by passing itself on (`host: win`).
- Window zoom: what an `AppWindow` holds goes (its default property) onto `zoomStage`, laid out at the window's size over `appZoom` and scaled by it (services/Zoom.qml keeps the factor, by app key or title); that is Ctrl+plus's. A touchpad pinch only magnifies: `lens` (components/PinchLens.qml) moves the stage and scales it `power` times more, and nothing is laid out again. So inside a window, `width` and `mapToItem(null, ...)` of the window are the zoom (and the pinch) times the content's own px: a drag measured across moving items maps to an ancestor in the content (`mapToItem(pane, ...)`), not to `null`, and content sized by the window reads `stageWidth` and `stageHeight`, never the window's `width` and `height`. A Popup (Qt Quick Controls' overlay) is outside the stage and not zoomed; a `PinchHandler` or a Ctrl+plus Keys handler in the content takes those first and the window never sees them. Text drawn for the screen's pixels goes soft when magnified: every text item an app window can hold (`Txt`, `Icon`, a `TextEdit` or `TextInput` of its own) says `renderType: Zoom.renderType(id)`, never `Text.NativeRendering`, and switches to CurveRendering while its window is zoomed or magnified (gated on `Zoom.any`, so no `QsWindow` lookup otherwise). Trap: a `TextEdit` keeps the letters it has drawn when only its `renderType` changes, so a pinch would blow them up as a picture: one that takes its `renderType` from there takes its colour from there too, `color: Zoom.ink(id, ...)` (a `Text` and a `TextInput` need not). Trap: what C++ paints (`CodeGutter`, `Terminal`) is a picture of its own size: `textureSize: Zoom.texture(id)` where it has text and an app window can hold it. `renderType` read back says nothing of either: check_window_zoom.py compares the pixels. Trap: `renderType` set once and different from the text under it makes a selection drawn over that text drift. A plate of the frame can have the pinch too (the assistant's: a `PinchLens` with `framed`, over a stage that names it as `framedLens`): the frame is one window for the bar and every plate, so its text goes by the lens it is under (`Zoom.framedLens`), not by the window. The property is `appZoom`, not `zoom`, as other windows (the lens, the fuel map, the cheat sheet) have a `zoom` of their own.

## Motion

- `Anim` for numbers (servo curve), `CAnim` for colours (no overshoot, it would flash), `Glide` for things under a hand, `PowerOn` for content appearing (a strike and a drop-out), `Tear` for the same with no fade (a band or two of the target drawn a few px aside for a few frames; the launcher), `Recoil` for a knock (animate a Translate, not x/y, so layout is not disturbed).
- Drawers: `Drive { target; open; stroke }` runs `target.reveal` 0 to 1 on one of `Tokens.anim.strokes` (slide, servo, stage, rail, drop, lift, ram), plays the stroke's sound and emits `landed()` / `released()`. Popouts and Dashboard do the same inline. `GlitchHit` and `RailLock` go last inside the plate. Both take `fade` (what dims); GlitchHit also takes `kick` (a Translate on the plate), RailLock `plate` (the MachinedPlate it lights: the light is that plate's outline, cut corners and all).
- `Actuate.qml` is unused.
- animationSpeed 0: every duration is `Tokens.anim.<name>` or `N * Tokens.anim.speed`, so 0 collapses them. Anything that loops, flashes or is an effect must also test `Tokens.anim.speed > 0` (GlitchHit, RailLock, services/Pulse.qml, `Sounds.move`). A few literal durations remain; do not copy them.
- Changing a stroke's duration in Tokens wants the same change in `STROKES` in tools/gen-sounds.py.

## One window: the redraw rule

- Frame, bar and drawers are one screen-sized window and Qt redraws all of it on any change. So: `Behavior` blocks are gated `enabled: <item>.visible` (Txt, Icon, Lamp, RodBar, Dial); anything that flashes on the bar goes in `Lift`; anything that never stops goes in `AmbientWindow`; ambient motion steps on `Pulse.time` (services/Pulse.qml), not per frame.
- The tick's rate follows the CPU load up to `appearance.ambientFps`, and every part on it is drawn as often: motion at a speed of its own that fills a window takes a Timer of its own at `Pulse.cap` instead (the live wallpaper, modules/background/Core.qml). Add up distance a tick at a time (`x += dt * speed`), never `time * speed`: a speed that changes rescales the whole way come. Never put a `Behavior` on a value that changes every tick: it is retargeted each time, never ends, and redraws at the display's rate; ease on the tick instead.
- What steps on `Pulse.time` has a `PulseReader { on: ... }` beside it, and what shows `Time.seconds` a `SecondsReader`: with no reader the tick stops, and the clock goes by the minute (`Time.now` always does). What reads or moves only to be looked at is gated on `Idle.watched` (the screens on, the session open): a panel left open is still `visible` behind the lock and on dark screens. In the apps' own processes there is no `Idle` or `Time`: a component they load uses neither.
- The lock is one window a screen, drawn again whole for anything on it: all that goes on moving there steps on Pulse (`Pulse.glow` for a lamp), which rests at one step a second, with the clock's, until somebody is at the lock (`ShellState.lockAttended`). No `loops: Animation.Infinite` there: such an animation also goes on waking the shell with the screens off.
- `Txt` fades a change of colour: `fades: false` where the colour goes with a reading that is always changing (`animate: false` on a `RodBar` or a `Dial`). It is not only that window: as an animation starts and none was running, Qt draws every window of the process again, the wallpaper with them. And a dashboard page slid out of view is still `visible`: ease there on `live`.

## Scrolling

- Every Flickable, ListView, GridView or TableView gets `Coast { target: view }` as a child (the toasts, the notification popups and the assistant's entry box are the only ones without). Plain Qt wheel handling is slow under Hyprland, whose touchpad factor services/Scroll.qml reads and Coast divides out (`scroll.speed`, `scroll.coast`).
- Views also set `boundsBehavior: Flickable.StopAtBounds`; scroll bars are `SetScrollBar`.
- A control that steps (volume, tabs, months): `Scroll.notches(holder, wheelEvent, inWindow)`, where `holder` has a `property real owed`.
- Single-line fields: put a `TextScroll` inside the TextInput.

## Text fields

- Use `SetField` (modules/settings). A TextInput or TextEdit of a file's own takes a `VimField { id: xVim }` inside it and `Keys.forwardTo: [xVim]` (windows.vimFields), or a line in `NO_VIM` in tools/rig/checks/check_vim_fields.py that says why not: its static check fails otherwise. `readOnly: true` needs neither.
- The first Escape is then Vim's. Where the field's own is wanted at once (it answers a question), `passEscape`; on a plate, `out: root.isOpen`, so that one brought out again at once starts in insert mode.
- A T.ComboBox that is typed in fills in the rest of a word it knows at each change of its text, from any hand: SetCombo's `quiet`.
- A view's own mouse-wheel behaviour goes in Coast's `mouseWheel` function; a handler behind the view never hears the wheel.
- A ListView with `reuseItems` (the assistant's conversation, `TalkView`): a pooled row stays `visible` with its old index (only culled), so hide it yourself (`ListView.onPooled`) or every walk of the rows sees it; a row reused from the pool after the model changed keeps the required properties of the row it was made for (drain the pool: `reuseItems` false while the model is set); a row's own `visible` is false while the view is still making it, so a height that reads it gives a row of no height and the view makes every row; the view sets its rows' `x` (offset the inside); its `contentY` is from `originY`, a guess that moves as rows are made, so an end is `originY + contentHeight - height` and a place is a row and an offset, not a `contentY`; it says its new count before its new model. A Column, Row or Flow in a row is laid out only as the frame is drawn, so a reused row is put in its place at the height of the row it was before, and as that is put right every row under it moves (scrolled up, the conversation slid back down): `forceLayout()` them, every one and the inner ones first, on `ListView.onReused`, and on `Component.onCompleted` where one is in another (`TalkRow.laidOut`, the shift log's `Card.layOut`, the event log's `Card.reset`). A list that does not reuse its rows, or whose rows' heights come from Tokens or from a Text's own height, does not need it. A new list with rows of many heights goes into check_lists_hold_still.py, which scrolls each from end to end and says which row moved. Rows of different kinds each get a pool of their own from a `DelegateChooser`. Text not shown, or cut by `maximumLineCount` under a selectable copy (Pick), is still laid out whole: give it only what it can show. `contentHeight` changes at every step, so a scroll mark drawn from `visibleArea` grows and shrinks; `TalkView.reckoned` reckons each row from its words instead. `positionViewAtIndex` stops at an end that is a guess until the rows there are made: go, `forceLayout()`, and go again (`TalkView.bring`, `keepPlace`).
- A long page of fixed parts over a growing list (the shift log's): one `ListView`, the fixed parts an item with `parent: view.contentItem` and `y: view.headerItem.y`, and an empty `header` that keeps their room. Traps: an item written inside a ListView is not put in its content (it does not scroll) without that `parent`; with a header the top is `originY`, not 0, for `contentY`; a ListView is a focus scope, so `view.forceActiveFocus()` gives the keys back to the field inside that had them (keep a plain item to take them); with `reuseItems` a pooled delegate is only culled, still `visible` to the rig's `root.find` and to clicks, so hide it on `ListView.onPooled` and show it on `onReused` (modules/shiftlog/ShiftLogPane.qml).
- In an inline `component`, a name that is also an id in the file means the id, not the component's own property of that name: name such properties apart from every id.

## Colours (services/Colours.qml)

- Use the control-room aliases: `frame`, `plate`, `plateRaised`, `edge`, `edgeStrong`, `engraving`, `label`, `text`, `bright`, `accent` (alarm red), `hazard` (amber, warning), `coolant` (teal, nominal), `uranium` (green, good), `ion` (violet). Helpers: `alpha`, `mix`, `lampFill`, `lampLit`, `lampInk`, `inkOn`, `contrast`.
- No hex literals for UI; a scheme file overrides any name. `Colours.isLight` exists; light schemes are real, check both.
- A new bundled scheme touches: tools/gen-schemes.py (`THEMES`), assets/scheme/<name>.txt, `Colours.builtins` (tools/rig/checks/check_schemes.py holds these three together), and by hand with no check: config/Config.qml's comment, `schemeNotes` in modules/launcher/CommandDeck.qml, and the docs.
- User state: picked scheme in `$XDG_STATE_HOME/criticality/scheme.json`, editor-saved ones in `$XDG_CONFIG_HOME/criticality/schemes`.

## Sounds (services/Sounds.qml, plugin/src/soundboard.h)

- A name is `<name>.wav`, looked up first in the user's `sounds.directory`, else assets/sounds. Nothing else maps names.
- `play(name, gain, delayMs)` for anything; `move(name, gain)` for a stroke (silent with animations off); `over(name)` for a sound that replaces a toast's own note; `pick(name, fallback)` to prefer an optional file; `stop(name)`; `loop`; `prime()` wakes the output.
- One action, one sound: `lead(name)` (and `leadMove`, for a stroke) plays the one that speaks for an action that sets several things moving and hushes the strokes (`move()`) and the workspace detent for 200 ms (`hush(name)` alone, where it already plays). `carry(name, gain)` / `putDown(name)` for a thing in the hand (a loop of the user's, or a bundled knock at each end); stop it on every way the hold can end, the window going included. `charge()` / `letGo(progress)` for a held key.
- A bundled sound's name goes in `Sounds.played`: the settings' SOUNDS pages list `Sounds.names`, both together. A name only the user's folder can hold goes in `Sounds.optional` (the settings page lists it) and the manual's table: `check_static.check_sounds_only_a_user_has` holds the list to the `pick()` and `carry()` calls and the Drives' `sound`.
- `Sounds.asked(what, name)` says each name as it reaches a board: the only thing a rig can hear by (`checks/check_sounds.py`).
- Silent for the first 2.5 s after start (`armed`), and for names starting with an entry of `sounds.muted`.
- Names starting with a prefix in `unremarkable` are left out of `ipc call sounds recent`; add a new click-like prefix there.
- A name with no file never plays and no error says so: tools/rig/checks/check_static.py `check_sounds_named_exist` catches literal names only.
- Trap: most bundled sounds are recordings now. Running tools/gen-sounds.py without `--list` overwrites every sound it knows, recordings included (`git restore assets/sounds` undoes it). A few files have no generator at all (charger-in, charger-out, peaking-boost, power-balanced, power-saver, red-alert): the script never writes those and cannot remake one.

## Logging

- `Logger` is a C++ singleton (`import Criticality`, plugin/src/logger.h): `Logger.info|warn|debug|error("category", "message")`. Guard costly debug lines with `Logger.wants("category")`. Qt messages (console.*, binding loops) land in the same file anyway; `console.*` is rare in the tree.
- services/Logging.qml only binds `Config.logging` to it, logs shell events and owns the `log` IPC target (`tail`, `mark`, `level`, `path`).

## House style

- Line 1 of every file is `// path/File.qml` (checked by tools/rig/checks/check_settings.py). The `//` comment directly over the root object is the file's description and its first sentence becomes its line in docs/map.md (tools/check-map.py fails a services, components or modules file without one).
- British spelling in names and prose (`Colours`, `colour`, `trailingColour`); Qt's own `color` property keeps its name.
- Root id is `root`; functions carry parameter and return types (`function f(x: real): void`); imports are `qs.config`, `qs.services`, `qs.components`.
- Comments say why, in plain sentences, lower-case asides in parentheses for Qt quirks. No em dashes.
- Vocabulary is a reactor control room: frame, plate, drawer, slot, lamp, annunciator, horn, key, lever, rod, dial, detent, knock, stroke. Panels carry plant names in capitals in their header comment (FUEL HANDLING is the file manager, CASK HANDLING removable drives, SPENT FUEL POOL storage, EFFLUENT MONITOR network monitor, SEAL CONTAINMENT lock, FUEL CHANNELS processes); `grep -i` docs/map.md for the plant name, or for the file or directory name (`netmon`) when the plain name finds nothing.
- Suffixes: `XPanel` is a bar popout, `XPane` the content, `XWindow` the AppWindow round a pane.

## QML traps the comments record

- A property named `on<Capital>` is read as a signal handler: hence `Colours.m3onSurface`, `m3onPrimary` (services/Colours.qml).
- A function call in a binding does not rebind: read the property (`Logger.level`, not `Logger.wants()`, in services/Logging.qml; the font read before `advanceWidth()` in config/Tokens.qml).
- A templates control's own toggle unbinds `checked` (modules/settings/FieldRow.qml, SettingsWindow.qml); QML's JS has no `flatMap` (SettingsWindow.qml).
- Coast must sit at z 1 over the content; a scroll at a list's end is swallowed on purpose (passed on, the view threw the list back to the top); wheel markers arrive twice (components/Coast.qml).
- An interrupted flash leaves its values: clear before restarting (components/RailLock.qml `clear()`).
- A long-lived child process is started under `setpriv --pdeathsig TERM` so it dies with the shell (Sounds.qml notes the shell wrapper must take its child with it).
- A window's content item has a resize step's size before the window's `width` and every binding on it are told: a part that follows the size learns that a step is under way by calling `AppWindow.stirred()` where it needs it, not from `resizing` or a binding of its own, which are still the step before (components/ReflowHold.qml).
- `Lift`'s face must hold nothing that takes input: its small window passes the pointer through.
- In an inline delegate component, an id of the file (the launcher's header `title`) is found before the delegate's own role of that name: write `row.title`, not `title` (modules/launcher/Launcher.qml `Row_`; the warning is "Unable to assign Txt to QString").
