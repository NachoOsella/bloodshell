#!/usr/bin/env python3
"""Mete engine/lua/prelude.lua dentro de engine/lua/prelude.blood. Blood no tiene cómo incluir un archivo.

Con --check no escribe nada y falla si quedaron distintos."""
import pathlib, sys

root = pathlib.Path(__file__).resolve().parent.parent
src = (root / "engine/lua/prelude.lua").read_text()
assert '"##' not in src
out = (
    "/// Generado por tools/embed.py a partir de prelude.lua. No editar a mano.\n"
    "namespace bs.lua\n\n"
    f'pub const PRELUDE: str = r##"{src}"##\n'
)
dst = root / "engine/lua/prelude.blood"
if "--check" in sys.argv:
    sys.exit(0 if dst.exists() and dst.read_text() == out else "prelude.blood no coincide: correr tools/embed.py")
dst.write_text(out)
