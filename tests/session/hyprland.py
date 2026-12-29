#!/usr/bin/env python3
"""Offers our program, on top of another compositor, the protocols only Hyprland has. It stands between the two and
passes everything on untouched, except what goes to the invented objects.

    hyprland.py SOCKET CONTROL   the socket our program connects to, and the one that takes orders:
                                 `list` answers with the shortcuts registered, `press NAME` and `release NAME`. `opacity`
                                 answers with the ones the windows asked for that a commit made good.

Windows are copied with a color of its own on the top half and another one on the bottom half, delivered upside down,
as a card would.

It proves that we speak the protocol as it is written, not that Hyprland does what we expect."""
import array, mmap, os, select, socket, struct, sys, time

KEYS = "hyprland_global_shortcuts_manager_v1"
EXPORT = "hyprland_toplevel_export_manager_v1"
FADE, ALPHA = "hyprland_surface_manager_v1", "wp_alpha_modifier_v1"
FAKES = {60001: (KEYS, 1), 60002: (EXPORT, 2), 60003: (FADE, 2), 60004: (ALPHA, 1)}
if os.environ.get("NO_FADE"):
    del FAKES[60003]
SIZE = (320, 320)

real = os.path.join(os.environ["XDG_RUNTIME_DIR"], os.environ["WAYLAND_DISPLAY"])


def listen(path):
    s = socket.socket(socket.AF_UNIX)
    s.bind(path)
    s.listen(4)
    return s


def text(data, at):
    n = struct.unpack_from("I", data, at)[0]
    return data[at + 4 : at + 3 + n].decode(), at + 4 + (n + 3) // 4 * 4


def message(obj, op, *args):
    body = b"".join(struct.pack("I", a) if isinstance(a, int) else struct.pack("I", len(a) + 1) + a.encode() + b"\0" * (4 - len(a) % 4) for a in args)
    return struct.pack("III"[:2], obj, (len(body) + 8) << 16 | op) + body


class Link:
    """One program: its side, the real compositor's side, and the objects that are ours."""

    def __init__(self, client):
        self.client, self.server = client, socket.socket(socket.AF_UNIX)
        self.server.connect(real)
        self.rest = {self.client: b"", self.server: b""}
        # A graphics driver looks at the globals on its own, so there can be more than one registry.
        self.ours, self.names, self.hidden, self.registries = {}, {}, set(), set()
        self.shms, self.pools, self.buffers, self.fds, self.later, self.copies = set(), {}, {}, [], [], 0
        self.wanted, self.surfaces, self.faded = {}, {}, []

    def take(self, obj, kind):
        # The real compositor expects every number in order: a `sync` uses this one up over there.
        self.ours[obj] = kind
        self.hidden.add(obj)
        return message(1, 0, obj)

    def request(self, obj, op, body, whole):
        if obj == 1 and op == 1:
            new = struct.unpack_from("I", body)[0]
            self.registries.add(new)
            for name, (kind, version) in FAKES.items():
                self.client.sendall(message(new, 0, name, kind, version))
        elif obj in self.registries and op == 0 and struct.unpack_from("I", body)[0] in FAKES:
            return self.take(struct.unpack_from("I", body, len(body) - 4)[0], FAKES[struct.unpack_from("I", body)[0]][0])
        elif self.ours.get(obj) == KEYS and op == 0:
            new = struct.unpack_from("I", body)[0]
            name, at = text(body, 4)
            app, at = text(body, at)
            about, _ = text(body, at)
            assert name not in self.names, "already_taken: Hyprland would close the connection"
            self.names[name] = (new, app, about)
            return self.take(new, "key")
        elif self.ours.get(obj) == EXPORT and op == 2:
            new = struct.unpack_from("I", body)[0]
            self.client.sendall(message(new, 0, 0, *SIZE, SIZE[0] * 4) + message(new, 6))
            return self.take(new, "frame")
        elif (self.ours.get(obj), op) in ((FADE, 0), (ALPHA, 1)):
            new, surface = struct.unpack("II", body)
            assert surface not in self.surfaces.values(), "already constructed: it would close the connection"
            self.surfaces[new] = surface
            return self.take(new, self.ours[obj] + " surface")
        elif (self.ours.get(obj), op) in ((FADE + " surface", 0), (ALPHA + " surface", 1)):
            value = struct.unpack("I", body)[0] / (256 if op == 0 else 0xFFFFFFFF)
            assert 0 <= value <= 1, "out_of_range: it would close the connection"
            self.wanted[self.surfaces[obj]] = value
            return b""
        elif obj in self.wanted and op == 6:
            self.faded.append(self.wanted.pop(obj))
        elif self.ours.get(obj) == "frame" and op == 0:
            buffer, now = struct.unpack("II", body)
            self.later.append((time.monotonic() + (0 if now else 1), obj, buffer))
            return b""
        elif obj in self.ours:
            self.later = [x for x in self.later if x[1] != obj]
            self.surfaces.pop(obj, None)
            self.names = {n: v for n, v in self.names.items() if v[0] != obj}
            del self.ours[obj]
            self.client.sendall(message(1, 1, obj))
            return b""
        elif obj in self.registries and op == 0 and text(body, 4)[0] == "wl_shm":
            self.shms.add(struct.unpack_from("I", body, len(body) - 4)[0])
        elif obj in self.shms and op == 0:
            new, size = struct.unpack("II", body)
            self.pools[new] = mmap.mmap(self.fds.pop(0), size)
        elif obj in self.pools and op == 0:
            self.buffers[struct.unpack_from("I", body)[0]] = self.pools[obj]
        elif obj in self.pools and op == 1:
            del self.pools[obj]
        return whole

    def deliver(self):
        """The copies that are due."""
        for when, frame, buffer in [x for x in self.later if x[0] <= time.monotonic()]:
            self.later.remove((when, frame, buffer))
            top, bottom = (b"\x00\x80\xff\xff", b"\xff\x80\x00\xff") if self.copies < 4 else (b"\x00\xff\x80\xff", b"\xff\x80\x00\xff")
            half = SIZE[0] * SIZE[1] // 2
            self.buffers[buffer][: half * 8] = bottom * half + top * half
            self.copies += 1
            self.client.sendall(message(frame, 2, 1) + message(frame, 3, 0, 0, 0))

    def event(self, obj, op, body, whole):
        if obj in self.hidden and op == 0:
            return b""  # the answer to that `sync`
        if obj in self.registries and op == 0 and text(body, 4)[0] in [kind for kind, _ in FAKES.values()]:
            return b""  # newer versions of Sway have some of them, and the program would take the last one it hears of
        if obj == 1 and op == 1:
            self.registries.discard(struct.unpack_from("I", body)[0])
            self.shms.discard(struct.unpack_from("I", body)[0])
        if obj == 1 and op == 1 and struct.unpack_from("I", body)[0] in self.hidden:
            self.hidden.discard(struct.unpack_from("I", body)[0])
            return b""
        return whole

    def pump(self, source):
        other, handle = (self.server, self.request) if source is self.client else (self.client, self.event)
        data, extra, _, _ = source.recvmsg(65536, socket.CMSG_SPACE(28 * 4))
        if not data:
            return False
        if source is self.client:
            self.fds += [os.dup(fd) for _, _, raw in extra for fd in array.array("i", raw[: len(raw) // 4 * 4])]
        data, out = self.rest[source] + data, b""
        while len(data) >= 8:
            obj, head = struct.unpack_from("II", data)
            if len(data) < head >> 16:
                break
            size = head >> 16
            out += handle(obj, head & 0xFFFF, data[8:size], data[:size])
            data = data[size:]
        self.rest[source] = data
        while self.fds:
            os.close(self.fds.pop())  # they were for somebody else
        other.sendmsg([out or b""], [(c[0], c[1], c[2]) for c in extra]) if out or extra else None
        for level, kind, raw in extra:
            for fd in array.array("i", raw[: len(raw) // 4 * 4]):
                os.close(fd)
        return True


programs, orders, links = listen(sys.argv[1]), listen(sys.argv[2]), []
while True:
    for link in links:
        link.deliver()
    ends = {s: link for link in links for s in (link.client, link.server)}
    for s in select.select([programs, orders, *ends], [], [], 0.05 if any(link.later for link in links) else None)[0]:
        if s is programs:
            links.append(Link(programs.accept()[0]))
        elif s is orders:
            with orders.accept()[0] as c:
                what, _, name = c.recv(200).decode().strip().partition(" ")
                for link in links:
                    if what == "list":
                        c.sendall("".join(f"{v[1]}:{n} {v[2]}\n" for n, v in sorted(link.names.items())).encode())
                    elif what == "opacity":
                        c.sendall("".join(f"{v:.2f} " for v in link.faded).encode())
                    elif name in link.names:
                        link.client.sendall(message(link.names[name][0], 0 if what == "press" else 1, 0, 0, 0))
        elif ends[s] in links and not ends[s].pump(s):
            links.remove(ends[s])
            ends[s].client.close()
            ends[s].server.close()
