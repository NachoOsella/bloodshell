"""The charts for the README and docs/benchmarks: standalone SVGs, with the letters inside.

The style is the one from the Blood page: almost black background, one printed red, and the savings in stripes.
GitHub does not let an SVG load anything, so each one carries the letters it uses (OpenMono and Anton, OFL).
"""
import base64, functools, html, io, os

HERE = os.path.dirname(os.path.abspath(__file__))
GROUND, RED, WHITE, SOFT, DIM = "#0a0a0a", "#dc1f3a", "#f0f0f0", "#909090", "#6e6e6e"
CELL = 0.5986  # advance width of an OpenMono letter, in em
FACES = {"text": "openmono-kinky-400", "bold": "openmono-brand-700", "mark": "anton"}


@functools.lru_cache(None)
def advance(face):
    from fontTools.ttLib import TTFont
    f = TTFont(f"{HERE}/fonts/{FACES[face]}.woff2")
    return f.getBestCmap(), f["hmtx"], f["head"].unitsPerEm


def width(s, size, face="text"):
    cmap, table, em = advance(face)
    return sum(table[cmap[ord(c)]][0] for c in s) * size / em


def subset(face, chars):
    from fontTools import subset as sub
    o = sub.Options(flavor="woff2", layout_features=[], notdef_outline=True)
    f = sub.load_font(f"{HERE}/fonts/{FACES[face]}.woff2", o)
    s = sub.Subsetter(o)
    s.populate(text="".join(sorted(chars)))
    s.subset(f)
    out = io.BytesIO()
    sub.save_font(f, out, o)
    return base64.b64encode(out.getvalue()).decode()


class Sheet:
    def __init__(self, w, h, title):
        self.w, self.h, self.title, self.body = w, h, title, []
        self.used = {k: set() for k in FACES}

    def add(self, s):
        self.body.append(s)

    def text(self, x, y, s, size=14, fill=WHITE, face="text", end=False, extra=""):
        self.used[face] |= set(s)
        anchor = ' text-anchor="end"' if end else ""
        self.add(f'<text x="{x:.1f}" y="{y:.1f}" font-size="{size}" fill="{fill}" class="{face}"{anchor} {extra}>{html.escape(s)}</text>')
        return width(s, size, face)

    def tag(self, x, y, s, size=14):
        """One word on a red stamp with a worn edge. Returns the space it takes."""
        w = width(s, size, "bold") + 12
        self.add(f'<rect x="{x:.1f}" y="{y - size * 1.02:.1f}" width="{w:.1f}" height="{size * 1.42:.1f}" fill="{RED}" filter="url(#worn)"/>')
        self.text(x + 6, y, s, size, GROUND, "bold")
        return w

    def line(self, x, y, parts, size=14):
        """Running text. A part is a text, or (text, color), or [text] for the stamp."""
        for p in parts:
            if isinstance(p, list):
                x += self.tag(x, y, p[0], size)
            else:
                s, fill = p if isinstance(p, tuple) else (p, WHITE)
                self.text(x, y, s, size, fill, extra='xml:space="preserve"')
                x += width(s, size)

    def heading(self, x, y, s):
        self.text(x, y, s.upper(), 17, WHITE, "text", extra='letter-spacing="0.6"')

    def tab(self, x, y, s):
        w = self.text(x, y, s.upper(), 13)
        self.add(f'<rect x="{x:.1f}" y="{y + 9}" width="{w:.1f}" height="2.6" fill="{RED}" filter="url(#worn)"/>')

    def bar(self, x, y, w, share, h=14):
        """Solid, the part in use; striped, what is saved."""
        full = max(3, w * min(share, 1))
        self.add(f'<rect x="{x}" y="{y}" width="{w}" height="{h}" fill="url(#void)"/>')
        self.add(f'<g filter="url(#worn)"><rect x="{x}" y="{y}" width="{full:.1f}" height="{h}" fill="{RED}"/><rect x="{x}" y="{y}" width="{full:.1f}" height="{h}" fill="url(#ink)"/></g>')

    def svg(self):
        faces = "".join(f'@font-face{{font-family:"{k}";src:url(data:font/woff2;base64,{subset(k, v)}) format("woff2")}}.{k}{{font-family:"{k}",ui-monospace,monospace}}' for k, v in self.used.items() if v)
        defs = f"""<style>{faces}</style>
<filter id="worn" x="-4%" y="-12%" width="108%" height="124%"><feTurbulence type="fractalNoise" baseFrequency="0.07 0.35" numOctaves="2" seed="7"/><feDisplacementMap in="SourceGraphic" scale="3.2" xChannelSelector="R" yChannelSelector="G"/></filter>
<filter id="grain" x="0" y="0" width="100%" height="100%"><feTurbulence type="fractalNoise" baseFrequency="0.85" numOctaves="2" seed="4"/><feColorMatrix values="0 0 0 0 1  0 0 0 0 1  0 0 0 0 1  0 0 0 .9 -.42"/></filter>
<pattern id="void" width="6" height="6" patternUnits="userSpaceOnUse" patternTransform="rotate(45)"><rect width="1.2" height="6" fill="#333"/></pattern>
<pattern id="ink" width="3" height="3" patternUnits="userSpaceOnUse" patternTransform="rotate(-45)"><rect width="0.8" height="3" fill="{GROUND}" fill-opacity=".34"/></pattern>"""
        return (f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 {self.w} {self.h}" width="{self.w}" height="{self.h}" role="img" aria-label="{html.escape(self.title)}">'
                f'<title>{html.escape(self.title)}</title><defs>{defs}</defs><rect width="100%" height="100%" fill="{GROUND}"/>{"".join(self.body)}'
                f'<rect width="100%" height="100%" filter="url(#grain)" opacity=".09"/></svg>\n')


def header():
    s = Sheet(920, 250, "bloodshell: desktop shells for Wayland")
    # The mark: a screen with its bar.
    s.add(f'<g filter="url(#worn)"><path d="M32 44h54v60h-54z" fill="none" stroke="{RED}" stroke-width="7"/><rect x="29" y="41" width="60" height="21" fill="{RED}"/></g>')
    s.add('<g filter="url(#worn)">')
    s.text(104, 107, "BLOODSHELL", 76, RED, "mark")
    s.add("</g>")
    s.line(32, 154, ["bars, menus, notifications and overlays for ", ["WAYLAND"], "."], 15)
    s.line(32, 181, ["engine in ", ["BLOOD"], ", configuration in ", ["LUA"], ". save and it ", ["RELOADS ITSELF"], "."], 15)
    s.line(32, 219, [("one process, one loop, no GPU needed. ", RED), ("idle, it costs almost nothing.", SOFT)], 15)
    return s.svg()


if __name__ == "__main__":
    with open(f"{HERE}/../docs/cover/header.svg", "w") as f:
        f.write(header())
