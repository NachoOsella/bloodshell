#!/usr/bin/env python3
"""Offers our program, on top of another compositor, the protocols only Hyprland has. It stands between the two and
passes everything on untouched, except what goes to the invented objects.

    hyprland.py SOCKET CONTROL   the socket our program connects to, and the one that takes orders:
                                 `list` answers with the shortcuts registered, `press NAME` and `release NAME`.

It proves that we speak the protocol as it is written, not that Hyprland does what we expect."""
import array, os, select, socket, struct, sys

KEYS = "hyprland_global_shortcuts_manager_v1"
FAKES = {60001: KEYS}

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
        self.ours, self.names, self.hidden, self.registry = {}, {}, set(), 0

    def take(self, obj, kind):
        # The real compositor expects every number in order: a `sync` uses this one up over there.
        self.ours[obj] = kind
        self.hidden.add(obj)
        return message(1, 0, obj)

    def request(self, obj, op, body, whole):
        if obj == 1 and op == 1:
            self.registry = struct.unpack_from("I", body)[0]
            for name, kind in FAKES.items():
                self.client.sendall(message(self.registry, 0, name, kind, 1))
        elif obj == self.registry and op == 0 and struct.unpack_from("I", body)[0] in FAKES:
            return self.take(struct.unpack_from("I", body, len(body) - 4)[0], FAKES[struct.unpack_from("I", body)[0]])
        elif self.ours.get(obj) == KEYS and op == 0:
            new = struct.unpack_from("I", body)[0]
            name, at = text(body, 4)
            app, at = text(body, at)
            about, _ = text(body, at)
            assert name not in self.names, "already_taken: Hyprland would close the connection"
            self.names[name] = (new, app, about)
            return self.take(new, "key")
        elif obj in self.ours:
            self.names = {n: v for n, v in self.names.items() if v[0] != obj}
            del self.ours[obj]
            self.client.sendall(message(1, 1, obj))
            return b""
        return whole

    def event(self, obj, op, body, whole):
        if obj in self.hidden and op == 0:
            return b""  # the answer to that `sync`
        if obj == 1 and op == 1 and struct.unpack_from("I", body)[0] in self.hidden:
            self.hidden.discard(struct.unpack_from("I", body)[0])
            return b""
        return whole

    def pump(self, source):
        other, handle = (self.server, self.request) if source is self.client else (self.client, self.event)
        data, extra, _, _ = source.recvmsg(65536, socket.CMSG_SPACE(28 * 4))
        if not data:
            return False
        data, out = self.rest[source] + data, b""
        while len(data) >= 8:
            obj, head = struct.unpack_from("II", data)
            if len(data) < head >> 16:
                break
            size = head >> 16
            out += handle(obj, head & 0xFFFF, data[8:size], data[:size])
            data = data[size:]
        self.rest[source] = data
        other.sendmsg([out or b""], [(c[0], c[1], c[2]) for c in extra]) if out or extra else None
        for level, kind, raw in extra:
            for fd in array.array("i", raw[: len(raw) // 4 * 4]):
                os.close(fd)
        return True


programs, orders, links = listen(sys.argv[1]), listen(sys.argv[2]), []
while True:
    ends = {s: link for link in links for s in (link.client, link.server)}
    for s in select.select([programs, orders, *ends], [], [])[0]:
        if s is programs:
            links.append(Link(programs.accept()[0]))
        elif s is orders:
            with orders.accept()[0] as c:
                what, _, name = c.recv(200).decode().strip().partition(" ")
                for link in links:
                    if what == "list":
                        c.sendall("".join(f"{v[1]}:{n} {v[2]}\n" for n, v in sorted(link.names.items())).encode())
                    elif name in link.names:
                        link.client.sendall(message(link.names[name][0], 0 if what == "press" else 1, 0, 0, 0))
        elif ends[s] in links and not ends[s].pump(s):
            links.remove(ends[s])
            ends[s].client.close()
            ends[s].server.close()
