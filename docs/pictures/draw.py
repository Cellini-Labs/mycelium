"""Draws the moving picture at the top of the README, for light and dark. Change the words below and run it again:
    uv run --with fonttools --with brotli docs/pictures/draw.py <Inter variable font file>
GitHub allows no scripts, web fonts or styles in a README, so the letters are drawn as shapes and the movement is CSS in the SVG.
Inter is under the SIL Open Font License: https://github.com/rsms/inter"""
import math, pathlib, sys
from fontTools.pens.svgPathPen import SVGPathPen
from fontTools.pens.transformPen import TransformPen
from fontTools.ttLib import TTFont
from fontTools.varLib.instancer import instantiateVariableFont

TITLE = "You saw it somewhere."
QUESTION, ANSWER = "when is the cellar deposit due", "On 5 January."
SENDER, MESSAGE = "Sam, Sunday at 11:40", "the deposit is due 5 january"
WIDTH, HEIGHT = 1000, 700
DARK = dict(back="#000000", ink="#f5f5f7", soft="#a1a1a6", window="#101011", bar="#1c1c1e", edge="#3a3a3c", thread=(229, 213, 190), link="#e5d5be", note="#f3e6d8", said="#1b120b", who="#6d5544")
LIGHT = dict(back="#faf7f2", ink="#1d1d1f", soft="#6e6e73", window="#ffffff", bar="#f1eee9", edge="#d9d3ca", thread=(120, 98, 74), link="#8a6f52", note="#f0dcc6", said="#1b120b", who="#6d5544")
fonts = {}


def text(words, x, y, size, weight, colour, spacing=0.0, middle=False):
    """The words as one shape, and how wide they are."""
    if weight not in fonts:
        font = TTFont(sys.argv[1])
        axes = {axis.axisTag: axis.defaultValue for axis in font["fvar"].axes}
        axes["wght"] = weight
        if "opsz" in axes:
            axes["opsz"] = max(axis.maxValue for axis in font["fvar"].axes if axis.axisTag == "opsz")
        fonts[weight] = instantiateVariableFont(font, axes)
    font = fonts[weight]
    glyphs, names, scale = font.getGlyphSet(), font.getBestCmap(), size / font["head"].unitsPerEm
    assert all(ord(letter) in names for letter in words), f"The font lacks a letter of: {words}"
    advance = [glyphs[names[ord(letter)]].width * scale + spacing * size for letter in words]
    width = sum(advance) - spacing * size
    x -= width / 2 if middle else 0
    pen = SVGPathPen(glyphs, lambda number: f"{number:.1f}".rstrip("0").rstrip("."))
    for letter, step in zip(words, advance):
        glyphs[names[ord(letter)]].draw(TransformPen(pen, (scale, 0, 0, -scale, x, y)))
        x += step
    return f'<path fill="{colour}" d="{pen.getCommands()}"/>', width


def threads(look, starts, keep, seed, wide=2.1):
    """Threads as on the website: they come in from an edge, fork, get thinner, and stay out of the way of the words."""
    state, drawn = seed, []
    back = [int(look["back"][i:i + 2], 16) for i in (1, 3, 5)]

    def chance():
        nonlocal state
        state = state * 16807 % 2147483647
        return (state - 1) / 2147483646

    def grow(x, y, angle, length, width, at, deep):
        if length < 16 or deep > 5:
            return
        points, gone, turn, end = [(x, y)], 0, 0, min(length, 34 + chance() * 62)
        while gone < end:
            step = 5 + chance() * 9
            turn = turn * .55 + (chance() - .5) * .5
            angle += turn
            way = next((v for v in (0, .5, -.5, 1, -1, 1.6, -1.6) if keep(x + math.cos(angle + v) * step, y + math.sin(angle + v) * step)), None)
            if way is None:
                length = 0
                break
            angle += way
            x, y, gone = x + math.cos(angle) * step, y + math.sin(angle) * step, gone + step
            points.append((x, y))
        if gone:
            shade = max(.3, .85 - deep * .15)
            colour = "#" + "".join(f"{round(b + (t - b) * shade):02x}" for b, t in zip(back, look["thread"]))
            line = "L".join(f"{px:.1f} {py:.1f}" for px, py in points)
            drawn.append(f'<path class="d" pathLength="1" style="animation-delay:{at:.0f}ms;animation-duration:{gone * 4.2:.0f}ms" stroke="{colour}" stroke-width="{width:.2f}" d="M{line}"/>')
        if not length:
            return
        rest, then = length - gone, at + gone * 4.2
        grow(x, y, angle + (chance() - .5) * .3, rest, max(.6, width * .9), then, deep)
        if chance() < .86:
            grow(x, y, angle + (-1 if chance() < .5 else 1) * (.45 + chance() * .65), rest * (.35 + chance() * .4), max(.6, width * .66), then, deep + 1)

    for x, y, angle, length, delay in starts:
        grow(x, y, angle, length, wide, delay, 0)
    return '<g fill="none" stroke-linecap="round" stroke-linejoin="round">' + "".join(drawn) + "</g>"


def page(look, body, says, height=HEIGHT):
    """Everything is there from the start. Only a viewer that can move it hides it first, so a still copy is complete too."""
    return f'''<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 {WIDTH} {height}" role="img" aria-label="{says}">
<style>@media(prefers-reduced-motion:no-preference){{.d{{stroke-dasharray:1 2;animation:d .7s cubic-bezier(.4,0,.2,1) backwards}}.u{{animation:u .9s cubic-bezier(.16,1,.3,1) backwards}}}}@keyframes d{{from{{stroke-dashoffset:1.05}}to{{stroke-dashoffset:0}}}}@keyframes u{{from{{opacity:0;transform:translateY(26px)}}to{{opacity:1;transform:none}}}}</style>
<rect width="{WIDTH}" height="{height}" rx="18" fill="{look["back"]}"/>
{body}
</svg>
'''


def header(look):
    left, top, wide, high = 170, 214, 660, 226
    note = (412, 530, 360, 98)
    title = text(TITLE, WIDTH / 2, 138, 88, 650, look["ink"], -.042, True)[0]
    answer, answer_width = text(ANSWER, left + 40, top + 176, 78, 650, look["ink"], -.045)

    def free(x, y):
        hit = lambda a, b, w, h, gap: a - gap < x < a + w + gap and b - gap < y < b + h + gap
        return 168 < y < HEIGHT + 30 and not hit(left, top, wide, high, 22) and not hit(*note, 20)

    x1, y1, x2, y2 = left + 40 + answer_width * .34, top + 192, note[0] + note[2] * .42, note[1] - 2
    bend = (y2 - y1) * .5
    lights = "".join(f'<circle cx="{left + 24 + i * 20}" cy="{top + 22}" r="6" fill="{c}"/>' for i, c in enumerate(("#ff5f57", "#febc2e", "#28c840")))
    body = "\n".join([
        threads(look, [(0, 330, .15, 250, 200), (0, 590, -.35, 400, 300), (WIDTH, 300, 3, 250, 250), (WIDTH, 560, 3.5, 330, 350), (150, HEIGHT, -1.2, 230, 500)], free, 23),
        title,
        f'<rect x="{left}" y="{top}" width="{wide}" height="{high}" rx="14" fill="{look["window"]}"/>',
        f'<path fill="{look["bar"]}" d="M{left} {top + 44}v-30a14 14 0 0 1 14-14h{wide - 28}a14 14 0 0 1 14 14v30z"/>', lights,
        text("Ask", WIDTH / 2, top + 28, 17, 600, look["ink"], 0, True)[0],
        f'<rect x="{left}" y="{top}" width="{wide}" height="{high}" rx="14" fill="none" stroke="{look["edge"]}"/>',
        text(QUESTION, left + 42, top + 92, 27, 480, look["soft"], -.012)[0],
        f'<g class="u" style="animation-delay:.75s">{answer}</g>',
        f'<g class="u" style="animation-delay:2.05s"><path fill="{look["note"]}" d="M{note[0]} {note[1] + 22}a22 22 0 0 1 22-22h{note[2] - 44}a22 22 0 0 1 22 22v{note[3] - 44}a22 22 0 0 1-22 22h-{note[2] - 28}a6 6 0 0 1-6-6z"/>'
        + text(SENDER, note[0] + 24, note[1] + 36, 18, 500, look["who"])[0] + text(MESSAGE, note[0] + 24, note[1] + 71, 26, 550, look["said"], -.012)[0] + "</g>",
        f'<path class="d" pathLength="1" style="animation-delay:1.5s" fill="none" stroke="{look["link"]}" stroke-width="2.4" stroke-linecap="round" d="M{x1:.0f} {y1}C{x1 - 4:.0f} {y1 + bend:.0f} {x2 + 14:.0f} {y2 - bend:.0f} {x2:.0f} {y2}"/>',
    ])
    return page(look, body, f"{TITLE} The app's window. Question: {QUESTION}. Answer: {ANSWER} A thread leads to the message from {SENDER}: {MESSAGE}.")


if __name__ == "__main__":
    for name, look in (("dark", DARK), ("light", LIGHT)):
        (pathlib.Path(__file__).parent / f"header-{name}.svg").write_text(header(look))
