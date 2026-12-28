<!-- assets/ports/README.md -->
# Port layouts

Two kinds: a laptop's, one JSON file per model, here; and a part of a
desktop, one file per part, in `modules/` (below).

A laptop's file says which ports it has and where they are. The
port map (HARDWARE, PORT MAP) shows a port at the place given here until the
user confirms it. A layout is optional: a model with none is calibrated in
the window, and the result can be sent here with its EXPORT LAYOUT key.

Only add a layout that was calibrated on the real machine. A datasheet names
the ports but rarely their order or distance.

```json
{
    "schemaVersion": 1,
    "machine": { "vendor": "…", "product": "…", "version": "…" },
    "internal": [],
    "ports": [
        {
            "label": "Left USB-C",
            "type": "usb-c",
            "side": "left",
            "position": 0.2,
            "usb2": "pci-0000:00:00.0/usb2/1",
            "usb3": "pci-0000:00:00.0/usb3/1"
        }
    ]
}
```

- `machine`: `sys_vendor`, `product_name` and `product_version` from
  `/sys/class/dmi/id`, exactly as they read there. All three must match. The
  file's name does not matter.
- `type`: `usb-a`, `usb-c`, `audio`, `hdmi`, `displayport`, `ethernet`, `sd`,
  `power` or `other`.
- `side`: `left`, `right`, `back` or `front`.
- `position`: 0 to 1. On the left and right from the hinge to the front edge,
  on the back and front from the left to the right of somebody sitting at it.
- `usb2`, `usb3`, `typec`, `jack`, `video`, `net`, `sd`, `power`: the kernel's
  end of the port, as `crit-shell ipc call ports dump` names it. With none of
  them the port is shown with no live state.
- `internal`: ports that hold something soldered in, such as a hub.

## Parts of a desktop: `modules/`

A desktop is put together from parts, so a file here is of one: a
motherboard's own sockets, a card, or one face of a mini PC. It is used in
any case the part is in. EXPORT LAYOUT by a part in the window (or
`crit-shell ipc call ports exportPart <part> <path>`) writes one.

```json
{
    "schemaVersion": 2,
    "module": {
        "kind": "board",
        "is": ["…", "…"],
        "size": [159, 44],
        "ports": [
            { "label": "USB-A", "type": "usb-a", "x": 0.2, "y": 0.5, "turn": 0, "usb2": "pci-0000:00:00.0/usb2/1" }
        ]
    }
}
```

- `kind` and `is`, what it is known by: `board`, with DMI's `board_vendor`
  and `board_name`; `card`, with its PCI ids (`"10de:2786 1043:88b4"`: vendor
  and device, subsystem vendor and device); `chassis`, with DMI's vendor,
  product and version, and a `face` (`back` or `front`). All must match.
  Words of an empty form ("Default string") are no name.
- `size`: how wide and high it is in millimetres, before it is turned.
- `x`, `y`: 0 to 1 from the part's top left corner, before it is turned. A
  motherboard lies on its long side here, and is stood on end in a tower.
- `type`: a laptop's, and `dvi`, `vga`, `ps2`, `serial` and `optical`.
- `turn`: 0, 90, 180 or 270 degrees, clockwise, of the socket on its part.
- The ids: `card.0` is function 0 of the card itself, wherever it is put;
  `pci-0000:00:01.0/00.0` is a device behind the bridge `0000:00:01.0`; and
  `HDMI-A#1` is a card's first HDMI connector.

The user's own layout, in `$XDG_CONFIG_HOME/criticality/ports/desktop`, is a
list of such modules, each with its `id`, `name`, `face`, `turn` and `rect`
(left, top, width and height on the face, 0 to 1), with the `view` that was
picked and the `hidden` and `internal` ports.
