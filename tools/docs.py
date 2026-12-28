#!/usr/bin/env python3
"""Compares docs/api/ with the engine: everything listed exists, and everything that exists is listed.

The names come from the first column of each page's tables, and from the other side: prelude.lua,
convert.blood and the services. The examples run with `bloodshell check`, if it is built."""
import os, pathlib, re, subprocess, sys, tempfile

root = pathlib.Path(__file__).resolve().parent.parent
read = lambda p: (root / p).read_text()
lua, convert = read("engine/lua/prelude.lua") + read("engine/lua/extras.lua"), read("engine/lua/convert.blood")
problems = []


def compare(where, documented, real, optional=frozenset()):
    problems.extend(f"{where}: `{n}` does not exist" for n in sorted(documented - real - optional))
    problems.extend(f"{where}: `{n}` is missing" for n in sorted(real - documented))


def sections(page):
    """{title: text} for a page; titles with several names are split between them."""
    out = {}
    for part in re.split(r"^## ", read(f"docs/api/{page}.md"), flags=re.M)[1:]:
        title, _, body = part.partition("\n")
        for name in re.findall(r"`(\w+)`", title) or [title]:
            out[name] = body
    return out


def listed(text):
    """The names in the first column: `gap`, `set_volume(v)`, `on("error", f)` gives on.error."""
    out = set()
    for cell in re.findall(r"^\| (`.*?) \|", re.sub(r"```.*?```", "", text, flags=re.S), re.M):
        for code in re.findall(r"`([^`]+)`", cell):
            event = re.match(r'on\("(\w+)"', code)
            shape = code[0] in "{\""  # the shapes of a canvas are not properties, nor are the values of one
            if not shape:
                out.add("on." + event[1] if event else re.match(r"[\w.]+", code)[0])
    return out


# ---------------------------------------------------------------- nodes and widgets
body = convert[convert.index("priv fn set("):convert.index("pub fn hex(")]
props = {n for names in re.findall(r'^        ((?:"\w+"(?: \| )?)+) =>', body, re.M) for n in re.findall(r"\w+", names)} - {"t", "id"}
widgets = sections("widgets")
kit = {n: body for n, body in sections("kit").items() if n not in ("menu", "dialog")}
widgets |= kit
# What is suggested when a name is badly written. It also has the ones that only a widget understands.
suggested = set(re.findall(r'"(\w+)"', re.search(r"const PROPERTIES.*?= \[(.*?)\]", convert, re.S)[1]))
problems.extend(f"PROPERTIES, in convert.blood: `{n}` is missing" for n in sorted(props - suggested))
common = listed(read("docs/api/nodes.md"))
compare("nodes.md", common, set(), props)
compare("nodes.md and widgets.md", common.union(*map(listed, widgets.values())) & props, props)
kinds = set(re.findall(r'^        "(\w+)" => \.Some', convert, re.M)) - {"bar"}
own = {}
for name, code in re.findall(r"^(?:function (?=\w+\(n\))|(?=list = ))(\w+)(.*?)^end", lua, re.M | re.S):
    own[name] = set(re.findall(r'pick\(n, "(\w+)"', code)) | (set(re.findall(r"\b[np]\.(\w+)", code)) - {"t"})
for name in ("field", "textarea"):
    own[name] = own.get(name, set()) | set(re.findall(r'pick\(n, "(\w+)"', lua[lua.index("local function entry("):lua.index("-- field {")]))
compare("widgets.md and kit.md", set(widgets), kinds | set(own) | {"spacer"})
for name, text in widgets.items():
    names = own.get(name, set())
    # `list` is a component: it accepts no properties other than its own.
    compare(f"widgets.md, {name}", listed(text), names - (set() if name == "list" else props), names | (set() if name == "list" else props))

# ---------------------------------------------------------------- windows
app = "".join(read(f"engine/app/{f}.blood") for f in ("window", "windows", "input"))
specs = set(re.findall(r'\b(?:field\w*|size)\([\w.\[\]]*spec, "(\w+)"', app)) - {"window", "kind"}
stack = lua[lua.index("function toast_stack"):lua.index("local PLAIN")]
declared = lua[lua.index("local function sync_windows"):lua.index("-- turns")]
specs |= set(re.findall(r"\bspec\.(\w+)", stack + declared)) - {"index", "kind"} | {"anchor"}
accepted = set(re.findall(r'"(\w+)"', re.search(r"const WINDOW: .*?= \[(.*?)\]", read("engine/app/stage.blood"), re.S)[1])) - {"index"}
problems.extend(f"WINDOW, in stage.blood: `{n}` does not match windows.md" for n in sorted(accepted ^ specs))
screen = read("engine/app/app.blood")
screen = set(re.findall(r'\("(\w+)", ', screen[screen.index("pub fn monitors("):screen.index("pub fn App.output_id")]))
compare("windows.md, monitors", listed(sections("windows")["monitors"]), screen)
given = sections("windows")["app_window"].split("What it returns")[1]
now = re.search(r"local now = state \{(.*?)\}", lua)[1]
compare("windows.md, app_window", listed(given), set(re.findall(r"(\w+) =", now)) | set(re.findall(r"^function app_methods:(\w+)", lua, re.M)))
compare("windows.md", listed(read("docs/api/windows.md").replace(sections("windows")["monitors"], "").replace(given, "")), specs)
compare("windows.md", set(sections("windows")) - {"Properties of all of them"}, {"window", "popup", "overlay", "app_window", "toast_stack", "monitors"})

# ---------------------------------------------------------------- services
def table(text):
    """{field: value} of the first level of a Lua table that starts at `text`."""
    out, depth, start = {}, 0, 1
    for i, c in enumerate(text):
        depth += (c == "{") - (c == "}")
        if depth == 1 and c == "," or depth == 0:
            name, _, value = text[start:i].partition("=")
            out[name.strip().strip('"')] = value.strip()
            start = i + 1
        if depth == 0:
            return {k: v for k, v in out.items() if k}, text[i + 1 :].lstrip(", \n")


real, inner = {}, {}
for name, rest in re.findall(r'^\s*(?:local )?\w+ = native\("(\w+)", (.*?\}\)|nil, .*?\}\))$', lua, re.M | re.S):
    methods, rest = ({}, rest[5:]) if rest.startswith("nil") else table(rest)
    real[name] = set(methods) | set(table(rest)[0])
for name, rest in re.findall(r'^(\w+) = group\("\w+", (.*?\}?\))$', lua, re.M | re.S):
    parts, rest = table(rest)
    methods, rest = table(rest)
    real[name] = set(methods) | set(table(rest)[0] if rest.startswith("{") else {})
    real[name] |= {field for part in parts.values() for field in table(part)[0]}
for name, method in re.findall(r"^\s*function (?:methods_of\.)?(\w+)\.(\w+)\(", lua, re.M):
    name = "apps" if name == "extra" else name
    if name in real:
        real[name].add(method)
for path in (root / "engine/svc").glob("*.blood"):
    code = path.read_text()
    code = code[: code.index('\ntest "')] if '\ntest "' in code else code
    names = {n.split(".")[0] for n in re.findall(r'news\.set\("([\w.]+)"', code)}
    if path.stem == "system":
        names = {"system"}
    for name in names & set(real):
        inner[name] = inner.get(name, set()) | set(re.findall(r'\("(\w+)", (?:\.Num|\.Bool|bs\.value|get\(|if |ws\b|workspace)', code))
    for name, event in re.findall(r'news\.emit\("(\w+)", "(\w+)"', code):
        real[name].add("on." + event)
# Those without an initial value, because they can be missing.
real["audio"] |= {"sink", "source"}
real["hypr"] |= {"submap"}
real["polkit"] |= {"request"}
real["session"] |= {"inhibit"}
real["gpu"] |= {"busy", "temp", "watts", "mhz", "memory"}
real["greetd"] = {"available"} | set(re.findall(r"(\w+) =", re.search(r"local now = state \{ (stage = .*?) \}", lua)[1])) | set(re.findall(r"^  function greetd\.(\w+)", lua, re.M))
# Those made with `service`, in extras.lua.
for name, rest in re.findall(r'^  (\w+) = service \{\n(.*?)^  \}$', lua, re.M | re.S):
    real[name] = set(table(rest[rest.index("defaults = ") + 11 :])[0]) | set(re.findall(r"^      (\w+) = function", rest, re.M)) | {"on." + e for e in re.findall(r'self\.emit\("(\w+)"', rest)}
found = {}
for page in ("system", "sound", "network", "programs", "compositor", "permissions", "lock", "greeter"):
    for name, text in sections(page).items():
        # The single-service pages also have text sections.
        if page not in ("permissions", "lock", "greeter") or name in real:
            found[name] = text
compare("services", set(found), set(real))
for name in set(found) & set(real):
    names = listed(found[name]) - {"on"}
    compare(name, names, real[name])
    # The inner fields, such as those of each item in a list, only need to be named.
    words = set(re.findall(r"\w+", re.sub(r"```.*?```", "", found[name], flags=re.S)))
    problems.extend(f"{name}: the field `{n}` is missing" for n in sorted(inner.get(name, set()) - words))

# ---------------------------------------------------------------- standalone functions
functions = set(re.findall(r"^function ([a-z]\w*(?:\.\w+)?)\(", lua, re.M)) | {"json.decode", "json.encode"}
functions -= {n for n in functions if n.split(".")[0] in {"methods_of"}} | {"same"} | set(sections("kit")) | set(widgets) | set(sections("windows"))
tokens = lua[lua.index("\ntheme {\n  bg"):]
functions |= set(re.findall(r"(\w+) = ", tokens[: tokens.index("\n}")]))
functions = {n for n in functions} | {"palette", "palette.colors", "palette.dark", "palette.image", "palette.seed"}
documented = set().union(*(listed(read(f"docs/api/{page}.md")) for page in ("state", "basics", "integrations")))
compare("state.md, basics.md and integrations.md", documented, functions | {"component", "env.HOME"})

# ---------------------------------------------------------------- examples
binary = root / "build/bloodshell"
pages = sorted((root / "docs").rglob("*.md"))
blocks = [(p, b) for p in pages for b in re.findall(r"```lua\n(.*?)```", p.read_text(), re.S)]
code = blocks + [(p, p.read_text()) for p in sorted((root / "examples").rglob("*.lua"))]
for path, text in code:
    clean = re.sub(r'--.*|"(?:\\.|[^"\\])*"', '""', text)
    for name, member in re.findall(rf"(?<![\w.])({'|'.join(real)})\.(\w+)", clean):
        if member not in real[name] | {"on", "keep"} and not re.search(rf"\blocal (?:\w+, )*{name}\b", clean):
            problems.append(f"{path.relative_to(root)}: `{name}.{member}` does not exist")
if binary.exists():
    for path, text in blocks:
        # A bare node goes inside a window.
        if re.match(r"\w+", text)[0] in widgets:
            text = f'window {{ name = "x", width = 400, view = function(monitor) return {text}\nend }}'
        with tempfile.TemporaryDirectory() as folder:
            (pathlib.Path(folder) / "init.lua").write_text(text)
            run = subprocess.run([binary, "check", folder], capture_output=True, text=True, env={**os.environ, "XDG_RUNTIME_DIR": folder})
        if run.returncode:
            problems.append(f"{path.relative_to(root)}: an example fails: {run.stderr.strip()}\n{text}")

print("\n".join(problems) or f"ok: docs/api and {len(blocks)} examples")
sys.exit(1 if problems else 0)
