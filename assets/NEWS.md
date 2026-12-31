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
