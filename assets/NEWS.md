<!-- assets/NEWS.md -->
# What is new

What changed in the shell that you can see or go and try, newest first.
The shell reads this file (services/News.qml): after a rebuild its
handover plate lists the entries above the newest one it has shown, and a
key puts an entry's lines on the checklist as things to try.

Every change adds an entry at the top, in the same commit. The form is
checked (`tools/rig/run check_news`), so keep to it:

    ## 2026-12-31 an-id-of-its-own: What changed, in a few words

    One or two sentences on what is different now.

    - A thing to go and try, said so that it can be ticked off.
    - Another. A line that runs on is carried over
      by two spaces.

The date is the day of the change; the id is lower case letters, digits
and hyphens, never used before and never changed after (the shell
remembers the newest it has shown by it); the heading's words are at most
80 characters and are the heading the lines stand under on the checklist.
At least one line to try. Plain English, no code names where a plain word
will do.

## 2027-01-02 deck-keys-applesauce: The deck's favourite, library and autoplay keys work with applesauce

With applesauce on the tape deck the second row of keys has autoplay, the
heart and the library key, as it has for Cider, with no token to make.
SOURCE offers applesauce when it is not running.

- With applesauce playing, open the tape deck and press the heart: it
  should light, and the song should be in your favourites in applesauce.
- Press the playlists key beside SOURCE: your playlists should be
  listed, and a click should play one.

## 2027-01-02 deck-lyrics: The tape deck shows the track's lyrics under the cover art

A glass under the cover art has the lyrics the source gives: a player's
own (plain text or LRC), and applesauce's with a time for each word. Timed
lines follow the singing; it can be scrolled by hand and goes back after a
few seconds. Settings, Dashboard, Tape deck, Lyrics turns it off.

- Play a song in applesauce and open the tape deck: the line being sung
  should be lit under the cover and move up as the song goes on.
- Scroll the lyrics with two fingers, then leave them: after a few
  seconds they should go back to the line being sung.
- Drag the deck's seek bar to another part of the song: the lit line
  should follow.
- Play something with no lyrics: the glass should say so, and the deck
  should stay the same height.

## 2027-01-01 radiography-picture-viewer: Radiography, a picture viewer of the shell's own

IMAGE VIEWER on the apparatus rack (`:image` in the launcher, Open with
in the file manager) opens a picture fitted to its window. The wheel or a
pinch zooms it about the pointer and a plain drag moves it; the arrows go
through the pictures of its folder. It can be what pictures open in from
anywhere: Settings, Files, Open pictures in the shell's viewer (off).

- Open a large photograph from the file manager with Open with,
  Radiography: turn the wheel over a detail, then drag the picture about.
- Press Right and Left to go through the folder, 1 for pixel for pixel
  and 0 to fit it again.
- Pinch on the touchpad over the picture: it should zoom the picture at
  the pointer, not the whole window.
- Turn on Open pictures in the shell's viewer, then open a picture from
  another file manager or with xdg-open: it should come up in
  Radiography. Turned off, what opened it before should be back.

## 2027-01-01 station-drag-order: The station's places are dragged into order in the side bar

A place of the station can be pressed and carried up or down to another
row, in the file manager and in the file picker; the order is kept and the
two share it. A plain click still opens the place.

- In FUEL HANDLING press a place under STATION and drag it down two rows:
  the others step aside, it stays where you let go, and the file picker
  shows the same order.
- With a finger: rest on a place until it lifts, then move it.

## 2027-01-01 place-hints: A place shown as an icon says its name under the pointer

With the file manager or the file picker narrow (tiled beside another
window, say) the places are icons alone: the pointer resting on one now
brings up its name and where it is.

- Tile FUEL HANDLING beside another window so the places are icons, and
  rest the pointer on one: its name comes up, with its path beside it.

## 2027-01-01 places-take-keys: The places light up and take the keys under the pointer

In the file manager the column of places glows cyan while the pointer is in
it, as the panes do, and the keys go there: the arrows walk the places and
Enter opens one.

- Open FUEL HANDLING and move the pointer over the places: their edge
  glows and no pane's does. Press Down a few times, then Enter: that
  place opens in the pane that was lit before.

## 2027-01-01 bluetooth-battery: A Bluetooth device's battery on its row

The Bluetooth panel shows a connected device's charge at the right of its
row, with a battery mark: amber at 20% and under, red at 10% and under. A
device BlueZ has no level for is looked up in UPower too.

- Connect headphones or a mouse that reports its battery and open the
  Bluetooth panel: its row ends in the charge, and a device that reports
  none ends bare.

## 2027-01-01 pick-order-in-view: The pick mode's ORDER leaves the shift log on the new card

ORDER on the pick mode's card opens the shift log scrolled to the new
order's card, the one open to be written on, in a narrow tiled window
too. Before, such a window stayed at the top of its page and the card had
to be scrolled to.

- With several work orders hung and the shift log shut, and another window on the workspace so that the log will be tiled narrow, hold something in the pick mode and press ORDER: the log opens on the new card, its title ready to type in.

## 2027-01-01 editor-tree-wider: The editor's file tree drags as wide as you like

The tree's edge no longer stops at two fifths of the window. It goes on
until the text would be left too narrow to read, so in a tiled window the
tree can be the wider side. A narrow window keeps the width you drag there
as its own, and the width from a wide window comes back when it grows.

- Tile the editor into half the screen and drag the tree's edge to the right, past the middle: it follows the pointer and stops only with a narrow column of text left.
- Make the window wide again (fullscreen): the tree is as wide as you dragged it, not wider.
- Fullscreen, drag the tree wide; tile the window: the tree gives way and the text stays wide. Drag the tree narrower there, then go fullscreen and back: each size has its own width again.

## 2027-01-01 focus-edge-no-flash: No flash of cyan as the editor leaves fullscreen

The lit line round the part that has the keys no longer sits on the very
last pixel of a window. Hyprland stretched that pixel across the shrinking
window for a moment, which was the flash; now it stretches the dark glass.

- Put the editor in a window of its own fullscreen with the pointer in the text, then back to tiled, a few times: no bright cyan fills the space beside the text on the way.
- The text's lit edge is still there on all four sides, the right one a hair in from the window's edge.
- Split the text in two side by side (Ctrl+\), the pointer in the right one, and do the same: no cyan stripe at the top either (the bar on that pane and the tabs end a hair short of the edge too).

## 2027-01-01 bar-per-screen: A bar on its own edge, at its own size, on one screen

A screen can have its bar on another edge and at another size than the
rest: THIS SCREEN ONLY on EDIT BAR's BAR leaf. The frame, the panels, the
drawers and the room left for windows follow that screen's bar. With the
switch off everywhere nothing is different.

- With an external monitor plugged in, right-click its bar, EDIT BAR, turn THIS SCREEN ONLY on and pick another SIDE: only that screen's bar moves.
- On that screen open a bar panel, the launcher, the calculator and a window: each comes out of the right edge and no window lies under the bar.
- Change WIDTH or HEIGHT there: the other screen's bar keeps its size. Press UNDO.
- Drag that screen's bar to another edge and let go: the other screen's bar stays where it is.
- Turn THIS SCREEN ONLY off again: the bar goes back to everyone's edge and size.
- Save a profile with the switch on, turn it off, put the profile back on: the screen has its own bar again.

## 2027-01-01 pick-sounds: The pick mode's card names a thing's sounds

The card has a SOUNDS line: the sounds the thing held is written to
make, by the names of their files, and it is in the text COPY and ORDER
give. A thing with none of its own shows those of the thing it is part of.

- Turn the pick mode on (Super+F12) and press on a key of a plate: SOUNDS
  reads key-down, key-up.

## 2027-01-01 slim-headers: The editor's and file manager's header is one slim row

The menu key, the window's name in small letters and the folder it is
working in are at the left; the right end is empty until there is
something to say (unsaved files, a job), which comes with a lamp. The
reactor core is gone from these headers.

- Open the editor: PROCEDURES · the folder beside the menu key, nothing
  at the right. Type in a file: 1 UNSAVED and a peach lamp at the right.
- Copy a file in FUEL HANDLING: the job and an amber lamp while it runs,
  then a dim line on how it went.

## 2027-01-01 handover-shorter: A shorter shift handover, with a lock key

The shift handover says of each change only what is different, not the
things to try (TRY still puts those on the checklist), and its list is a
few entries tall and scrolls. A lock key in its header keeps it out.

- After this rebuild the handover plate is much shorter than it was, and
  the list of changes scrolls.
- Press the lock key at the right of SHIFT HANDOVER, then click elsewhere:
  the plate stays. DISMISS puts it away.

## 2026-12-31 update-terminal-narrower: The updates terminal is narrower

The terminal that slides out of the UPDATES popout for a rebuild is 80
letters wide, not 110, so it no longer lies across most of the screen.

- Press REBUILD on the UPDATES popout: the terminal that slides out is
  about three quarters as wide as it was, and long lines wrap.

## 2026-12-31 assistant-suggests: Claude's suggested next message, Tab to take it

After a reply, the assistant's empty box shows dimly what Claude Code
thinks you may say next, as its own terminal does. Tab puts it in the box.

- Have two exchanges with Claude on a tab, then look at the empty box:
  a dim suggestion stands in it, marked TAB. Press Tab: it is in the box,
  to send or change. Settings, Assistant, Suggestions turns it off.

## 2026-12-31 long-file-colours: A long file gets its colours in seconds

A long file in the editor took a minute or more to get its syntax colours,
most of all with the view far down it: every small step of the colouring
made the editor draw and lay out the whole text again. The steps now say
so only for what is in view, and for the rest when it comes into view or
all is done.

- Open a file of several thousand lines in the editor and go to its end:
  the colours are there within seconds, and typing stays smooth meanwhile.

## 2026-12-31 controls-smaller: The control panel is drawn smaller

The control panel's levers, keys and rows are drawn at seven tenths of
their size, so the panel is about as tall as the apparatus rack and no
longer most of the screen.

- Open the control panel and the apparatus rack: they are about as tall.
  Its levers, keys and sliders still work, by pointer and by touch.
  Settings, Control panel, Size sets how big (1 is as before).

## 2026-12-31 order-unhung: CANCEL takes back an order hung from the pick mode

A work order hung with the pick mode's ORDER key opens its card to be
finished. CANCEL there now takes the whole order back, with nothing left in
the archive; before, the unfinished tag stayed.

- In the pick mode, press ORDER on something, then CANCEL on the card: no
  tag is left, and the archive has no page for it.

## 2026-12-31 tag-corner: A tag's colour band keeps to the cut corner

The coloured band down a work order's tag showed past the tag's cut corner
at the top left. It is cut there too now.

- Look at the top left corner of a tag in the shift log's WORK ORDERS.

## 2026-12-31 scroll-accel: Fast fingers scroll a list further

Two fingers going fast on the touchpad now move a list in the shell
further than they travel, and each flick that follows another the same way
goes further still. Slow fingers move it exactly as far as before.

- Flick down a long list or file several times in a row: each flick
  carries further than the last. Then scroll slowly: it follows the
  fingers line by line. Settings, Touchpad scrolling, Acceleration sets
  how much (0 is off).

## 2026-12-31 colours-drawn: A file in the editor is coloured all the way down

A file's colours past the first screenfuls were worked out but not drawn,
so on a slow moment (on battery, a build running) only the top of a file
was in colour, and turning the colours off left them on screen.

- Open a long source file in the editor (a few hundred lines or more) and
  scroll to its end: every part is in colour.

## 2026-12-31 ipc-reference: The shell's IPC calls on the cheatsheet's second page

The cheatsheet card has a second page that lists every `crit-shell ipc
call` line the running shell takes, a panel for each target, with the same
filter and zoom as the keys.

- Open the cheatsheet (Super+/) and press Tab: the card turns to REMOTE
  OPERATIONS, the IPC calls. Tab again is the keys.
- Type a word there (shiftlog, toggle, wallpaper) and see only the calls
  that have it.
- Run `crit-shell ipc call ipcref toggle` and see the card come up on the
  calls at once.

## 2026-12-31 pick-mode: A pick mode that names what is under the pointer in the code

Point at anything the shell draws and a card says what it is called in the
code: its type, the file and line it is written at, its id, and the named
things it lies in. For work orders that call a thing by its name.

- Run `crit-shell ipc call pick toggle` (or bind `criticality:pick`, as
  the manual's "The pick mode" shows): the pointer becomes a cross and a
  cyan outline follows it over the bar, a plate and a shell window.
- Press on a key of a plate: the key is not pushed, and a card names it.
  Press a line under INSIDE to step out to the plate.
- Press COPY and paste somewhere: the type, file and line are there.
- Press ORDER: the shift log opens on a new order with it written in,
  its title waiting to be finished.
- Leave with a right press on nothing held, or the card's LEAVE key, and
  see that keys and hover work as before.

## 2026-12-31 notes-tab-spaces: Tab in the shift log's notes puts in spaces

In the NOTES page being edited, Tab puts in spaces to the next stop of the
editor's indent (4 unless you changed it) where it put in a tab character,
and Shift+Tab takes an indent off. With several lines picked, both do
every one of them.

- Shift log, NOTES, EDIT: press Tab in a line, then Shift+Tab: spaces in, and out again.
- Pick three lines there and press Tab, then Shift+Tab twice: all three move in and back, and stay picked.

## 2026-12-31 reply-flag-stripe: The stripe on the new-message flag is cyan

The short stripe on the outer edge of the flag the service bay puts out
for a reply not yet read is cyan now; the flag's symbol and its lamp in
the frame stay orange.

- Let the assistant finish a reply with its plate put away: the flag that comes out of the frame has a short cyan stripe on the end that points into the screen.

## 2026-12-31 month-swipe: Two fingers across a calendar's month go to the next or the one before

Over the month on the bar clock's panel and in the shift calendar's
window, a two-finger swipe across the touchpad changes the month: to the
left for the next, to the right for the one before, one month a swipe.

- Open the bar clock's panel and swipe two fingers left, then right, over the month: one month each, with the tick.
- Do the same over the month in the shift calendar's window, and scroll up and down there: that still steps the month as before.
## 2026-12-31 editor-python-libraries: Hover cards for the libraries in a Python project's virtualenv

Python's language server only knew the standard library: it is now told
which Python is the project's (the virtual environment in the project
folder, else the python3 you run), so names from installed libraries have
hover cards, definitions and completions. The manual lists, per language,
what a library needs for its names to be known.

- Open a Python file in a project with a .venv and rest the pointer on a name imported from a library installed in it.
- In a Rust project, rest the pointer on a type from a crate once rust-analyzer has finished reading the project.
- Read "Imported libraries" in the manual's editor section for the other languages.

## 2026-12-31 editor-tree-pick: The file tree's folder icon picks the project folder

The folder icon at the head of the editor's file tree is a key now: a click
brings the file picker up for a folder, and the one picked is the tree's.
The name beside it is typed over as before.

- Click the folder icon at the top of the editor's file tree, pick another folder, and see the tree show it.
- Rest the pointer on that icon and read the hint; click the name beside it and type a path as before.
- In a workspace, click the icon at the tree's head and pick a folder: it is added to the workspace.

## 2026-12-31 editor-long-files: Long files no longer hold the editor; folder names read in light schemes

A long file is coloured in view first and the rest in short slices, so a
scheme change with a big file open no longer freezes the shell. The file
tree's names are readable in light schemes. Rust's hover links lead to
pages that exist. The assistant's attach list is a small file picker with
icons.

- Open a long file (docs/manual.md) and change the editor's scheme with it open: no freeze. Type straight after opening.
- In a light scheme, read the folder names in the editor's file tree.
- Hover `derive` in `#[derive(Debug)]` in a Rust file and click the link.
- Press the paperclip in the assistant: go into a folder and back out, pick a file.

## 2026-12-31 plates-solid: Plates take every press, audio device plates, a wider rebuild

A press or the wheel on a plate's bare parts no longer reaches the plate
under it. The audio panel's lists of outputs and inputs are plates of
their own height that leave by the side with room. The rebuild's terminal
is 110 letters wide. Every cross glows red under the pointer.

- With the checklist out and the audio panel over it, click the panel's margins and between its rows: no line of the checklist ticks.
- Open OUTPUT DEVICES and INPUT DEVICES on the audio panel and pick a device.
- Press REBUILD: are nix's long lines still wrapped?
- Rest the pointer on the cross of an editor tab, a checklist line and a notification.

## 2026-12-31 touch-test: A test page for the touchscreen, and the keyboard on a tap

A Touch test window shows each finger, the gestures the daemon reports and
the frame's touch zones. The on-screen keyboard now comes only when a tap
lands in a text field, not at any tap while a field has focus.

- Open Settings, Screens, Tablet, "Open the touch test" (or `:touch` in the launcher): put one to three fingers on the pad and tap a lit zone.
- Focus a text field with the mouse and tap elsewhere on the screen: no keyboard. Tap in the field: the keyboard.

## 2026-12-31 launcher-slot: The launcher comes up only over its slot

The hover stretch that brings the launcher up is as wide as the slot
drawn, and a launcher brought up by hover stays while the pointer rests on
one of its size grips.

- With the bar at the bottom, rest the pointer in the pocket beside the slot: nothing. On the slot: the launcher.
- Hover the launcher out and rest on a side edge until the resize cursor shows: it stays, and can be dragged.

## 2026-12-31 order-timer: A timer and an assistant key on a work order

A hanging work order's card has a timer whose minutes go into its time
spent, and a key that opens a new assistant tab with the order written
out and its pictures attached.

- Start a timer on one card, then on another: the first stops and shows SO FAR.
- Press the assistant key on a card with a picture: the order is on the tab's line, and nothing is sent until Enter.
- Run `crit-shell ipc call shiftlog toTry <order id> "a thing to try"`: it stands on the checklist under the order's title.

## 2026-12-31 checklist-discrepancy: A discrepancy written on a checklist item

A key under an item's cross slides a box out below it for what went wrong
when it was tried. The text shows in amber on the item.

- Press the key under an item's cross, type a sentence with spaces in it, Enter: the amber text is under the item.
- Run `crit-shell ipc call checklist discrepancies`: every item written up, in full.

## 2026-12-31 edit-rail: The bay rail's tools chosen and put in order

A right click on the bay rail slides EDIT RAIL out: which tools stand on
the rail, and in what order.

- Right-click the rail, move TIMER up and hide CALC.

## 2026-12-31 bar-undo-profiles: Undo, reset and named profiles on EDIT BAR

EDIT BAR has UNDO (Ctrl+Z too), RESET and DEFAULTS under every leaf, and a
PROFILES leaf of named bars; a profile tied to the screens connected is put
on when they come.

- Change a few things on EDIT BAR, press Ctrl+Z twice, then RESET, then UNDO.
- Save the bar as a profile, change the bar, and click the profile's row: the saved bar is back.
- Tie a profile to the screens connected, plug a monitor out and in: the bar follows.

## 2026-12-31 settings-go-back: Settings to try, copies to go back to, this machine only

The settings window has a To try tab of what was merged switched off, a Go
back page of earlier copies of shell.json, and HOST beside a setting is a
key that keeps its value for this machine only.

- Open the To try tab and flip a switch; find the same setting on its own page with its TRIAL tag.
- Change two settings, then Panels, Go back, GO BACK on the top row: read the sheet before agreeing.
- Point at a setting and click the dim HOST by its name; click it again with the value changed and read the sheet.

## 2026-12-31 files-path-drop: The file manager's path takes drags, and asks before deleting for good

A file or folder dragged onto a folder of the path along the top is moved
there (Ctrl copies). Shift+Delete asks, naming what would go, before it
deletes for good; Delete is still the trash. A drop sounds as a short
click.

- In a folder under home, drag a file onto `~` in the path bar, then Ctrl+Z.
- Pick a few files and press Shift+Delete: CANCEL is lit, Enter leaves them; Tab and Enter delete.

## 2026-12-31 whats-new: A list of what is new after a rebuild

After a rebuild, the handover plate comes up out of the bottom frame with
the changes since the build before, each with a TRY key that puts its
lines on the checklist.

- Rebuild after a change to the shell: the plate lists what is new, and does not take the keyboard until the pointer is on it.
- Press TRY on an entry, then open the checklist: its lines stand under the entry's heading.
- Run `crit-shell ipc call handover news` in a terminal: the same list as text.
- Run `crit-shell ipc call handover open`: the plate again, with the latest changes when nothing is new.

## 2026-12-31 shift-handover: A handover plate at login

One plate at login of what was left: the work orders open, what is left
on the checklist, the alarms since the login before. Off until you turn
it on.

- In Settings, search for "Shift handover" and turn "At login" on, then log out and in: the plate comes up once.
- Press 1, 2 or 3 on it: the shift log, the checklist, the annunciator.
- Restart the shell: the plate does not come again inside the same login.
- Run `crit-shell ipc call handover open`: it comes whenever asked.

## 2026-12-31 reply-from-its-flag: An unread reply is read from its orange flag

The orange flag on the service bay showed only "A reply not yet read".
Resting the pointer on it now shows the reply itself.

- Ask the assistant something and put its plate away before the reply comes; rest the pointer on the orange flag: the reply is beside it.
- Move the pointer away: the flag is still out and the reply still counts as new.
- Do it with a long reply: it stops after sixteen lines and says MORE ON THE TAB.

## 2026-12-31 editor-window-first: The editor's window comes before its old texts

The editor's window is up before the texts of the last session are read
back in.

- Open the editor with several files left open last time: the window is there at once and the tabs fill in after.

## 2026-12-30 checklist: A checklist on a plate

Things to do or to try, ticked off one by one, on a plate out of the tool
edge; you fill it, or a script or the assistant does over IPC.

- Open it from the CHECKLIST key of the service bay and tick a line.
- Type `group: an item` on the line at its foot and press Enter.
- Lock it with the key in its header and open the calculator: it stays out.

## 2026-12-30 edit-bar: EDIT BAR in the bar's menu

The bar is set up from a menu of its own: its size and side, its
switches, its entries and their order, the clock; a screen can have its
own list.

- Right-click the bar and choose EDIT BAR; drag an entry along the bar to move it.
- Turn an entry off and on in its leaf, and give one screen a list of its own.

## 2026-12-30 new-sounds: Sounds for the rack and the settings panels

The apparatus rack sounds each way it turns between grid and list, and
the settings window's side panels have their own quiet pair.

- Open the apparatus rack and switch between grid and list.
- Open the settings and fold a side panel in and out.

## 2026-12-30 crit-remote: Another machine's assistant in a terminal

`crit-remote` reads and writes the assistant of another machine over ssh,
and gives it leave.

- Run `crit-remote --host <machine>` on the other laptop and send a message to a tab.
- Press Ctrl+C twice on an empty line to leave.

## 2026-12-30 files-drag: The file manager's rows take a drop

A drag onto a folder's row moves into it, in the same pane too, and there
is a margin round the entries to draw a box from.

- Drag a file onto a folder's row in the same pane.
- Start a box in the margin beside the entries, and right-click there for the folder's menu.

## 2026-12-30 small-things-12-30: Hex colours, audio devices, the link window's colours

A colour can be typed in the darkroom, each audio channel's devices are
on a plate out of its own chevron, and the link window follows the
shell's scheme.

- In the darkroom, type a colour as hex or RGB under the wheel.
- Open the audio panel and press a channel's chevron.
- Open a web link in the link window: its frame and menus are in the scheme's colours.

## 2026-12-29 editor-pictures: Pictures and laid-out Markdown in the editor

The editor opens a picture in a tab of its own, lays a Markdown file out
in place of its text or beside it, and a key folds the file tree away.

- Open a PNG from the editor's tree.
- Open a Markdown file and switch it to its laid-out page.
- Fold the file tree away with its key, and bring it back.

## 2026-12-29 trim-video: TRIM VIDEO edits

The video trimmer cuts in the middle, joins clips, crops, changes speed,
sound and size.

- Record the screen, open TRIM VIDEO on it, cut a stretch out of the middle and save.

## 2026-12-29 link-window: Web links in a small window of their own

A link opens in a small portrait Firefox of the shell's own, apart from
your browser.

- Click a web link in a reply of the assistant's.

## 2026-12-29 monitor-brightness: A desktop's monitors on the brightness gauge

Where there is no backlight, the level gauges turn the monitors'
brightness over DDC/CI.

- On the desktop, turn the brightness gauge.

## 2026-12-29 app-colours: Other programs follow the scheme

With `colours.apps` on, other programs take the shell's colours.

- Turn "Colours of other programs" on in the settings (Appearance, Look) and change the scheme: the other programs follow.

## 2026-12-28 port-map: A desktop's port map

The hardware window draws a desktop's ports by its parts, and its
calibration unplugs nothing the machine needs.

- On the desktop, open the hardware window and look at the port map.
