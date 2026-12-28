<!-- assets/ports/README.md -->
# Port layouts

One JSON file per laptop model: which ports it has and where they are. The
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
