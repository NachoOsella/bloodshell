#!/usr/bin/env python3
"""Compara docs/api/ con el motor: todo lo que figura existe y todo lo que existe figura.

Los nombres salen de la primera columna de las tablas de cada página, y del otro lado de prelude.lua,
convert.blood y los servicios. Los ejemplos se corren con `bloodshell check`, si está compilado."""
import os, pathlib, re, subprocess, sys, tempfile

root = pathlib.Path(__file__).resolve().parent.parent
read = lambda p: (root / p).read_text()
lua, convert = read("engine/lua/prelude.lua"), read("engine/lua/convert.blood")
problems = []


def compare(where, documented, real, optional=frozenset()):
    problems.extend(f"{where}: `{n}` no existe" for n in sorted(documented - real - optional))
    problems.extend(f"{where}: falta `{n}`" for n in sorted(real - documented))


def sections(page):
    """{título: texto} de una página; los títulos con varios nombres se reparten."""
    out = {}
    for part in re.split(r"^## ", read(f"docs/api/{page}.md"), flags=re.M)[1:]:
        title, _, body = part.partition("\n")
        for name in re.findall(r"`(\w+)`", title) or [title]:
            out[name] = body
    return out


def listed(text):
    """Los nombres de la primera columna: `gap`, `set_volume(v)`, `on("error", f)` da on.error."""
    out = set()
    for cell in re.findall(r"^\| (`.*?) \|", re.sub(r"```.*?```", "", text, flags=re.S), re.M):
        for code in re.findall(r"`([^`]+)`", cell):
            event = re.match(r'on\("(\w+)"', code)
            out.add("on." + event[1] if event else re.match(r"[\w.]+", code)[0])
    return out


# ---------------------------------------------------------------- nodos y widgets
body = convert[convert.index("priv fn set("):convert.index("pub fn num_at")]
props = {n for names in re.findall(r'^        ((?:"\w+"(?: \| )?)+) =>', body, re.M) for n in re.findall(r"\w+", names)} - {"t", "id"}
widgets = sections("widgets")
common = listed(read("docs/api/nodos.md"))
compare("nodos.md", common, set(), props)
compare("nodos.md y widgets.md", common.union(*map(listed, widgets.values())) & props, props)
kinds = set(re.findall(r'^        "(\w+)" => \.Some', convert, re.M)) - {"bar"}
own = {}
for name, code in re.findall(r"^(?:function (?=\w+\(n\))|(?=list = ))(\w+)(.*?)^end", lua, re.M | re.S):
    own[name] = set(re.findall(r'pick\(n, "(\w+)"', code)) | (set(re.findall(r"\b[np]\.(\w+)", code)) - {"t"})
compare("widgets.md", set(widgets), kinds | set(own) | {"spacer"})
for name, text in widgets.items():
    names = own.get(name, set())
    # `list` es un componente: no acepta más propiedades que las suyas.
    compare(f"widgets.md, {name}", listed(text), names - (set() if name == "list" else props), names | (set() if name == "list" else props))

# ---------------------------------------------------------------- ventanas
app = "".join(read(f"engine/app/{f}.blood") for f in ("window", "windows", "input"))
specs = set(re.findall(r'\b(?:field\w*|size)\([\w.\[\]]*spec, "(\w+)"', app)) - {"window", "kind"}
stack = lua[lua.index("function toast_stack"):lua.index("local PLAIN")]
declared = lua[lua.index("local function sync_windows"):lua.index("-- vueltas")]
specs |= set(re.findall(r"\bspec\.(\w+)", stack + declared)) - {"index", "kind"} | {"anchor"}
compare("ventanas.md", listed(read("docs/api/ventanas.md")), specs)
compare("ventanas.md", set(sections("ventanas")) - {"Propiedades de todas"}, {"window", "popup", "overlay", "toast_stack"})

# ---------------------------------------------------------------- servicios
def table(text):
    """{campo: valor} del primer nivel de una tabla de Lua que empieza en `text`."""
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
for name, rest in re.findall(r'^\s*(?:local )?\w+ = service\("(\w+)", (.*?\}\)|nil, .*?\}\))$', lua, re.M | re.S):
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
# Los que no tienen valor inicial porque pueden faltar.
real["audio"] |= {"sink", "source"}
real["hypr"] |= {"submap"}
real["polkit"] |= {"request"}
found = {}
for page in ("sistema", "sonido", "red", "programas", "compositor", "permisos", "bloqueo"):
    for name, text in sections(page).items():
        # Las páginas de un solo servicio tienen además secciones de texto.
        if page not in ("permisos", "bloqueo") or name in real:
            found[name] = text
compare("servicios", set(found), set(real))
for name in set(found) & set(real):
    names = listed(found[name]) - {"on"}
    compare(name, names, real[name])
    # Los campos de adentro, como los de cada elemento de una lista, alcanza con que se nombren.
    words = set(re.findall(r"\w+", re.sub(r"```.*?```", "", found[name], flags=re.S)))
    problems.extend(f"{name}: falta el campo `{n}`" for n in sorted(inner.get(name, set()) - words))

# ---------------------------------------------------------------- funciones sueltas
functions = set(re.findall(r"^function ([a-z]\w*(?:\.\w+)?)\(", lua, re.M)) | {"json.decode"}
functions -= {n for n in functions if n.split(".")[0] in {"methods_of"}} | {"same"} | set(widgets) | set(sections("ventanas"))
documented = listed(read("docs/api/estado.md")) | listed(read("docs/api/base.md"))
compare("estado.md y base.md", documented, functions | {"component", "env.HOME"})

# ---------------------------------------------------------------- ejemplos
binary = root / "build/bloodshell"
pages = sorted((root / "docs").rglob("*.md"))
blocks = [(p, b) for p in pages for b in re.findall(r"```lua\n(.*?)```", p.read_text(), re.S)]
code = blocks + [(p, p.read_text()) for p in sorted((root / "examples").rglob("*.lua"))]
for path, text in code:
    clean = re.sub(r'--.*|"(?:\\.|[^"\\])*"', '""', text)
    for name, member in re.findall(rf"(?<![\w.])({'|'.join(real)})\.(\w+)", clean):
        if member not in real[name] | {"on", "keep"} and not re.search(rf"\blocal (?:\w+, )*{name}\b", clean):
            problems.append(f"{path.relative_to(root)}: `{name}.{member}` no existe")
if binary.exists():
    for path, text in blocks:
        # Un nodo suelto va adentro de una ventana.
        if re.match(r"\w+", text)[0] in widgets:
            text = f'window {{ name = "x", view = function(monitor) return {text}\nend }}'
        with tempfile.TemporaryDirectory() as folder:
            (pathlib.Path(folder) / "init.lua").write_text(text)
            run = subprocess.run([binary, "check", folder], capture_output=True, text=True, env={**os.environ, "XDG_RUNTIME_DIR": folder})
        if run.returncode:
            problems.append(f"{path.relative_to(root)}: un ejemplo falla: {run.stderr.strip()}\n{text}")

print("\n".join(problems) or f"ok: docs/api y {len(blocks)} ejemplos")
sys.exit(1 if problems else 0)
