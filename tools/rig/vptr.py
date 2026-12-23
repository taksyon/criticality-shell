# tools/rig/vptr.py
"""A raw zwlr_virtual_pointer_v1 client: the rig's mouse.

It speaks the Wayland wire protocol over the socket it is given, with the
standard library only. It never reads WAYLAND_DISPLAY, so it cannot reach
the real session by accident: the caller passes the rig's own socket.

One VirtualPointer is one device. A held button dies with the connection,
so a press, the moves and the release of a drag go through the same object.
Positions are in the output's logical pixels (what the shell lays out in).

By hand:  python3 vptr.py SOCKET WIDTH HEIGHT "move 100 200" "click" "sleep 1"
"""

import socket
import struct
import sys
import time

BUTTONS = {"left": 0x110, "right": 0x111, "middle": 0x112}


class VirtualPointer:
    def __init__(self, socket_path, width, height):
        self.width = int(width)
        self.height = int(height)
        self.sock = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
        self.sock.settimeout(10)
        self.sock.connect(socket_path)
        self.buf = b""
        self.next_id = 2
        self.t0 = time.monotonic()
        self.pos = None
        # wl_display.get_registry, then wl_display.sync: the globals have
        # all been announced when the sync's callback fires. Sent without
        # _send's drain: the globals can come back before the sync goes,
        # and the drain threw them away (about one start in forty)
        registry = self._new()
        callback = self._new()
        self.sock.sendall(self._message(1, 1, struct.pack("<I", registry)) + self._message(1, 0, struct.pack("<I", callback)))
        name = None
        done = False
        while not done:
            for obj, op, payload in self._events():
                if obj == registry and op == 0:
                    length = struct.unpack("<I", payload[4:8])[0]
                    if payload[8 : 8 + length - 1] == b"zwlr_virtual_pointer_manager_v1":
                        name = struct.unpack("<I", payload[:4])[0]
                elif obj == callback:
                    done = True
        if name is None:
            raise RuntimeError("the compositor has no zwlr_virtual_pointer_manager_v1")
        manager = self._new()
        self._send(
            registry,
            0,
            struct.pack("<I", name) + self._string("zwlr_virtual_pointer_manager_v1") + struct.pack("<II", 1, manager),
        )
        self.dev = self._new()
        # create_virtual_pointer(seat = none, id)
        self._send(manager, 0, struct.pack("<II", 0, self.dev))

    def _new(self):
        self.next_id += 1
        return self.next_id - 1

    @staticmethod
    def _string(text):
        raw = text.encode() + b"\0"
        return struct.pack("<I", len(raw)) + raw + b"\0" * ((4 - len(raw) % 4) % 4)

    @staticmethod
    def _message(obj, op, payload=b""):
        return struct.pack("<II", obj, ((8 + len(payload)) << 16) | op) + payload

    def _send(self, obj, op, payload=b""):
        self._drain()
        self.sock.sendall(self._message(obj, op, payload))

    def _drain(self):
        # throw away what the compositor has sent in the meantime, so its
        # side of the socket never fills up
        self.sock.setblocking(False)
        try:
            while self.sock.recv(65536):
                pass
        except (BlockingIOError, InterruptedError):
            pass
        except OSError:
            pass
        finally:
            self.sock.settimeout(10)

    def _events(self):
        data = self.sock.recv(65536)
        if not data:
            raise RuntimeError("the compositor closed the connection")
        self.buf += data
        out = []
        while len(self.buf) >= 8:
            obj, word = struct.unpack("<II", self.buf[:8])
            size, op = word >> 16, word & 0xFFFF
            if len(self.buf) < size:
                break
            out.append((obj, op, self.buf[8:size]))
            self.buf = self.buf[size:]
        return out

    def _ms(self):
        return int((time.monotonic() - self.t0) * 1000) & 0xFFFFFFFF

    def _frame(self):
        self._send(self.dev, 4)

    def _to(self, x, y):
        x = min(max(int(round(x)), 0), self.width - 1)
        y = min(max(int(round(y)), 0), self.height - 1)
        self._send(self.dev, 1, struct.pack("<IIIII", self._ms(), x, y, self.width, self.height))
        self._frame()
        self.pos = (x, y)

    def move(self, x, y, settle=0.05):
        """Put the pointer at x, y. It arrives from one pixel away, so a
        motion event is sent even when it was there already."""
        self._to(x - 1 if x >= 1 else x + 1, y)
        time.sleep(settle)
        self._to(x, y)
        time.sleep(settle)

    def glide(self, x, y, steps=12, pause=0.015):
        """Move to x, y in small steps from where the pointer is."""
        x0, y0 = self.pos if self.pos else (x, y)
        for i in range(1, steps + 1):
            self._to(x0 + (x - x0) * i / steps, y0 + (y - y0) * i / steps)
            time.sleep(pause)

    def press(self, button="left"):
        self._send(self.dev, 2, struct.pack("<III", self._ms(), BUTTONS.get(button, button), 1))
        self._frame()

    def release(self, button="left"):
        self._send(self.dev, 2, struct.pack("<III", self._ms(), BUTTONS.get(button, button), 0))
        self._frame()

    def click(self, x=None, y=None, button="left", hold=0.08):
        """Click, after moving to x, y when they are given."""
        if x is not None and y is not None:
            self.move(x, y)
        self.press(button)
        time.sleep(hold)
        self.release(button)
        time.sleep(0.05)

    def drag(self, start, end, button="left", steps=12):
        """Press at start, glide to end, release there."""
        self.move(*start)
        self.press(button)
        time.sleep(0.08)
        self.glide(end[0], end[1], steps=steps)
        time.sleep(0.08)
        self.release(button)
        time.sleep(0.05)

    def wheel(self, notches=1, horizontal=False):
        """Mouse wheel notches: positive scrolls down (or right)."""
        axis = 1 if horizontal else 0
        step = 1 if notches > 0 else -1
        for _ in range(abs(int(notches))):
            self._send(self.dev, 5, struct.pack("<I", 0))
            self._send(self.dev, 7, struct.pack("<IIii", self._ms(), axis, step * 15 * 256, step))
            self._frame()
            time.sleep(0.03)

    def scroll(self, pixels, horizontal=False, steps=8):
        """A touchpad (finger) scroll of that many pixels, in a few frames."""
        axis = 1 if horizontal else 0
        for _ in range(steps):
            self._send(self.dev, 5, struct.pack("<I", 1))
            self._send(self.dev, 3, struct.pack("<IIi", self._ms(), axis, int(pixels / steps * 256)))
            self._frame()
            time.sleep(0.02)
        self._send(self.dev, 5, struct.pack("<I", 1))
        self._send(self.dev, 6, struct.pack("<II", self._ms(), axis))
        self._frame()
        time.sleep(0.03)

    def close(self):
        try:
            self._send(self.dev, 8)
            time.sleep(0.05)
        except OSError:
            pass
        try:
            self.sock.close()
        except OSError:
            pass


def main(argv):
    if len(argv) < 4:
        print(__doc__)
        return 2
    pointer = VirtualPointer(argv[1], argv[2], argv[3])
    for step in argv[4:]:
        words = step.split()
        if words[0] == "move":
            pointer.move(float(words[1]), float(words[2]))
        elif words[0] == "click":
            pointer.click(button=words[1] if len(words) > 1 else "left")
        elif words[0] == "press":
            pointer.press(words[1] if len(words) > 1 else "left")
        elif words[0] == "release":
            pointer.release(words[1] if len(words) > 1 else "left")
        elif words[0] == "wheel":
            pointer.wheel(int(words[1]))
        elif words[0] == "sleep":
            time.sleep(float(words[1]))
    time.sleep(0.2)
    pointer.close()
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
