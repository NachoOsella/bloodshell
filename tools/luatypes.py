"""What an editor needs to complete and explain a config: everything in docs/api, as annotations of LuaLS.

tools/embed.py puts it in the program, and `bloodshell types` writes it. What it says is what the tables of
the documentation say, so tools/docs.py already checks that nothing is missing."""
import pathlib, re

root = pathlib.Path(__file__).resolve().parent.parent
# What the first column does not say. Everything else is `any`: a property usually also takes the name of something.
GENERIC = {
    "state": ("---@generic T: table\n---@param values T\n---@return T", "values"),
    "keep": ("---@generic T: table\n---@param name string\n---@param defaults T\n---@return T", "name, defaults"),
    "persist": ("---@generic T: table\n---@param name string\n---@param defaults T\n---@return T", "name, defaults"),
    "remember": ("---@generic T\n---@param make fun(): T\n---@return T", "make"),
    "component": ("---@generic P\n---@param view fun(props: P): any\n---@return fun(props: P): bloodshell.Node", "view"),
    "service": ("---@param definition bloodshell.of.service\n---@return any", "definition"),
}
# Of these, the ones that are not the first can be left out.
OPTIONAL = {"f", "options", "seconds", "id", "action", "k", "path", "interface", "day", "hour", "minute", "password", "fps"}


def read(page):
    return re.sub(r"```.*?```", "", (root / "docs/api" / f"{page}.md").read_text(), flags=re.S)


def sections(page):
    out = {}
    for part in re.split(r"^## ", read(page), flags=re.M)[1:]:
        title, _, body = part.partition("\n")
        for name in re.findall(r"`(\w+)`", title) or [title]:
            out[name] = body
    return out


def rows(text):
    """Each code of the first column of the tables, with what the others say."""
    for line in text.splitlines():
        cells = [c.strip() for c in re.split(r"(?<!\\)\|", line.strip().strip("|"))]
        if line.startswith("| `") and len(cells) > 1:
            # The links go to files that are not next to this one.
            says = re.sub(r"\]\([^)]*\)", "]", " · ".join(c for c in cells[1:] if c)).replace("\\|", "|")
            for code in re.findall(r"`([^`]+)`", cells[0]):
                yield code, re.sub(r"\[([^\]]*)\]", r"\1", says) if "](" in cells[1] else says


def note(says, indent=""):
    return f"{indent}---{says}\n" if says else ""


def names(text):
    """`{ from, to, ms }` to its names, or nothing if it is something else."""
    inner = re.fullmatch(r"\{ ([a-z]\w*(?:, [a-z]\w*)*) \}", text)
    return inner[1].split(", ") if inner else []


def params(text):
    return [re.sub(r"\W", "", p) or "..." for p in text.split(", ") if p] if text and "{" not in text else (["values"] if text else [])


def function(args):
    """The type of a function, for a field."""
    return "fun(" + ", ".join("..." if a == "..." else f"{a}{'?' if i and a in OPTIONAL else ''}: {'fun(...)' if a == 'f' else 'any'}" for i, a in enumerate(args)) + "): any"


class Types:
    def __init__(self):
        self.classes, self.functions, self.globals = [], [], []

    def define(self, name, fields, parent="", head=""):
        """`fields`: (name, type, what it says)."""
        seen, out = set(), f"{head}---@class bloodshell.{name}{': bloodshell.' + parent if parent else ''}\n"
        for field, kind, says in fields:
            if field not in seen:
                # A property can be left out; a function of a service is always there.
                left = "" if field[0] == "[" or kind.startswith("fun") and not field.startswith("on_") else "?"
                out += f"---@field {field}{left} {kind} {says}".rstrip() + "\n"
                seen.add(field)
        self.classes.append(out)

    def properties(self, text):
        for code, says in rows(text):
            if re.fullmatch(r"\w+", code):
                yield code, "fun(...): any" if re.match(r"on_", code) else "any", says

    def members(self, owner, text):
        """The fields, functions and events of a service."""
        out, events = [], []
        for code, says in rows(text):
            if event := re.match(r'on\("(\w+)"', code):
                events.append(f"`{event[1]}` {says}".strip())
            elif call := re.fullmatch(r"(\w+)\((.*)\)", code):
                out.append((call[1], function(params(call[2])), says))
            elif re.fullmatch(r"\w+", code):
                kind, item = "any", re.search(r"`(\{ [a-z]\w*(?:, [a-z]\w*)* \})`", says[:120])
                if item:
                    # It is one, or a list of them: what each one has is offered in both.
                    kind = f"bloodshell.{owner}.{code}"
                    self.define(f"{owner}.{code}", [(n, "any", "") for n in names(item[1])] + [("[integer]", kind, "")])
                out.append((code, kind, says))
        out.append(("on", "fun(event: string, f: fun(...)): any", " · ".join(events)))
        out.append(("keep", "fun(): any", "It stays on even if nothing reads it."))
        return out

    def call(self, name, args, says, returns="any"):
        """A function with a name of its own."""
        out = note(says)
        for i, a in enumerate(args):
            out += f"---@param {a}{'?' if i and a in OPTIONAL else ''} {'fun(...)' if a == 'f' else 'any'}\n"
        self.functions.append(f"{out}---@return {returns}\nfunction {name}({', '.join(args)}) end\n")

    def taking(self, name, says, returns="any", parent="", fields=()):
        """A function that is given a table."""
        self.define(f"of.{name}", fields, parent)
        self.functions.append(f"{note(says)}---@param props bloodshell.of.{name}\n---@return {returns}\nfunction {name}(props) end\n")


def intro(body):
    """The first sentence of a section."""
    text = re.sub(r"\]\([^)]*\)", "]", body.strip().split("\n\n")[0].replace("\n", " "))
    return "" if text.startswith("|") else re.sub(r"\[([^\]]*)\]", r"\1", text)


def build(version):
    t = Types()
    t.define("Node", [(n, k, s) for n, k, s in t.properties(read("nodes"))] + [("[integer]", "any", "")])
    kit = sections("kit")
    windows = sections("windows")
    for name, body in {**sections("widgets"), **{n: b for n, b in kit.items() if n not in ("menu", "dialog")}}.items():
        if name == "spacer":
            t.call("spacer", [], intro(body), "bloodshell.Node")
        elif re.fullmatch(r"\w+", name):
            t.taking(name, intro(body), "bloodshell.Node", "Node", t.properties(body))

    t.define("Window", t.properties(windows["Properties of all of them"]))
    given, own = windows["app_window"].split("What it returns")[1], windows["app_window"].split("What it returns")[0]
    layer = list(t.properties(windows["window"]))
    t.define("AppWindow", [(c.split("(")[0], function(params(c.split("(")[1][:-1])).replace("fun(", "fun(self" + ("" if c.endswith("()") else ", "), 1) if "(" in c else "any", s) for c, s in rows(given)])
    for name, fields in (("window", layer), ("overlay", layer), ("popup", list(t.properties(windows["popup"]))), ("app_window", list(t.properties(own))),
                         ("toast_stack", layer + list(t.properties(windows["toast_stack"])))):
        t.taking(name, intro(windows[name]), "bloodshell.AppWindow" if name == "app_window" else "any", "Window", fields)
    t.taking("menu", intro(kit["menu"]), "any", "of.popup", t.properties(kit["menu"]))
    t.taking("dialog", intro(kit["dialog"]), "any", "of.overlay", t.properties(kit["dialog"]))
    t.taking("lock_screen", "What is shown while the session is locked.", fields=[
        ("view", "fun(monitor: bloodshell.monitor): any", "Returns the full-screen view for each monitor."),
        ("pam", "string", 'PAM service name (defaults to `"login"`).'),
        ("pam_dir", "string", "Directory with PAM service files (uses `pam` as the file name)."),
    ])
    t.call("session_lock", [], "Locks the session using `ext-session-lock-v1`.")

    services = {"monitors": "bloodshell.monitors"}
    t.define("monitor", t.properties(windows["monitors"]))
    t.define("monitors", [("list", "bloodshell.monitor[]", "The ones that are plugged in.")])
    for page in ("system", "sound", "network", "programs", "compositor", "permissions", "lock", "greeter"):
        for name, body in sections(page).items():
            if re.fullmatch(r"\w+", name) and any(rows(body)) and name.islower():
                t.define(name, t.members(name, body), head=note(intro(body)))
                services[name] = f"bloodshell.{name}"

    groups = {}
    for page in ("state", "basics", "integrations"):
        for code, says in rows(read(page)):
            word = re.match(r"([a-z]\w*)(?:\.(\w+))?", code)
            if not word or code.startswith("require"):
                continue
            name, member, rest = word[1], word[2], code[word.end():].strip()
            if page == "state" and re.fullmatch(r"\w+", code):
                continue  # the names of a theme, that are not functions
            args = params(rest[1:-1]) if rest.startswith("(") else ["values"] if rest else None
            if member:
                groups.setdefault(name, []).append((member, "any" if args is None else function(args), says))
            elif name in GENERIC:
                head, args = GENERIC[name]
                if name == "service":
                    t.define("of.service", [(n, "any", "") for n in names(rest)])
                t.functions.append(f"{note(says)}{head}\nfunction {name}({args}) end\n")
            elif fields := names(rest):
                fields = [(n, "fun(...): any" if n.startswith("on_") or n in ("run", "step", "done") else "any", "") for n in fields]
                if name == "palette":
                    t.define("of.palette", fields)
                    groups.setdefault(name, []).append(("", "", says))
                else:
                    t.taking(name, says, fields=fields)
            else:
                t.call(name, args or [], says)
    for name, members in groups.items():
        if name == "env":
            t.globals.append("---The variables of the environment.\n---@type table<string, string?>\nenv = {}\n")
            continue
        head = "".join(f"{note(s)}---@overload fun(props: bloodshell.of.{name}): any\n" for m, _, s in members if not m)
        t.define(name, [m for m in members if m[0]], head=head)
        services[name] = f"bloodshell.{name}"
    for name, kind in sorted(services.items()):
        t.globals.append(f"---@type {kind}\n{name} = {{}}\n")
    head = f"---@meta\n---@diagnostic disable: missing-fields\n-- What bloodshell {version} has, for the editor: lua-language-server completes the config with it. It is not run.\n-- Written by `bloodshell types`, that also brings it up to date after an update.\n\n"
    return head + "\n".join(t.classes + t.functions + t.globals)


if __name__ == "__main__":
    print(build("dev"), end="")
