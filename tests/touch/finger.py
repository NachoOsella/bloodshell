#!/usr/bin/env python3
"""Sway without a screen has no touch screen. This stands between it and our program, and turns the pointer into a finger:
the seat says it has a touch screen and no pointer, and what the left button does arrives as a finger. The right button is
a second finger, and the middle one is the compositor taking the first one away.

    finger.py SOCKET     the socket our program connects to"""
import array, os, select, socket, struct, sys

real = os.path.join(os.environ["XDG_RUNTIME_DIR"], os.environ["WAYLAND_DISPLAY"])
POINTER, TOUCH = 1, 4
LEFT, RIGHT, MIDDLE = 0x110, 0x111, 0x112


def message(obj, op, *args):
    return struct.pack("II", obj, (8 + 4 * len(args)) << 16 | op) + struct.pack("I" * len(args), *args)


class Link:
    def __init__(self, client):
        self.client, self.server = client, socket.socket(socket.AF_UNIX)
        self.server.connect(real)
        self.rest = {self.client: b"", self.server: b""}
        self.registries, self.seats, self.touches = set(), set(), set()
        self.surface, self.at, self.down = 0, (0, 0), False

    def request(self, obj, op, body, whole):
        if obj == 1 and op == 1:
            self.registries.add(struct.unpack("I", body)[0])
        elif obj in self.registries and op == 0:
            size = struct.unpack_from("I", body, 4)[0]
            if body[8 : 7 + size] == b"wl_seat":
                self.seats.add(struct.unpack_from("I", body, len(body) - 4)[0])
        elif obj in self.seats and op == 2:  # get_touch: over there it is get_pointer
            self.touches.add(struct.unpack("I", body)[0])
            return message(obj, 0, struct.unpack("I", body)[0])
        elif obj in self.touches and op == 0:  # release
            return message(obj, 1)
        return whole

    def event(self, obj, op, body, whole):
        if obj in self.seats and op == 0:
            return message(obj, 0, struct.unpack("I", body)[0] & ~POINTER | TOUCH)
        if obj not in self.touches:
            return whole
        args = struct.unpack("I" * (len(body) // 4), body)
        if op == 0:
            self.surface, self.at = args[1], args[2:]
        elif op == 2:
            self.at = args[1:]
            if self.down:
                return message(obj, 2, args[0], 0, *self.at) + message(obj, 3)
        elif op == 3:
            serial, when, button, on = args
            if button == MIDDLE:
                self.down = False
                return message(obj, 4) if on else b""
            who = 0 if button == LEFT else 1
            # A finger that was taken away does not go up.
            if who == 0 and not on and not self.down:
                return b""
            if who == 0:
                self.down = bool(on)
            return (message(obj, 0, serial, when, self.surface, who, *self.at) if on else message(obj, 1, serial, when, who)) + message(obj, 3)
        return b""

    def pump(self, source):
        other, handle = (self.server, self.request) if source is self.client else (self.client, self.event)
        data, extra, _, _ = source.recvmsg(65536, socket.CMSG_SPACE(28 * 4))
        if not data:
            return False
        data, out = self.rest[source] + data, b""
        while len(data) >= 8:
            obj, head = struct.unpack_from("II", data)
            size = head >> 16
            if len(data) < size:
                break
            out += handle(obj, head & 0xFFFF, data[8:size], data[:size])
            data = data[size:]
        self.rest[source] = data
        if out or extra:
            other.sendmsg([out], [(c[0], c[1], c[2]) for c in extra])
        for _, _, raw in extra:
            for fd in array.array("i", raw[: len(raw) // 4 * 4]):
                os.close(fd)
        return True


programs, links = socket.socket(socket.AF_UNIX), []
programs.bind(sys.argv[1])
programs.listen(4)
while True:
    ends = {s: link for link in links for s in (link.client, link.server)}
    for s in select.select([programs, *ends], [], [])[0]:
        if s is programs:
            links.append(Link(programs.accept()[0]))
        elif ends[s] in links and not ends[s].pump(s):
            links.remove(ends[s])
            ends[s].client.close()
            ends[s].server.close()
