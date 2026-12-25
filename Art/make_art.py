# Gera a arte do Encantador a partir da arte do Mercador (mesmo autor).
#   python Art/make_art.py "<pasta Mercador/Art>" "<pasta Encantador/Art>" [pasta das previas]
# Saida (.tga sem compressao, lados em potencia de 2):
#   Frame.tga     moldura de madeira e ouro, sem a pagina (buraco transparente)
#   Page.tga      pagina de pergaminho com a beira rasgada (tema livro)
#   PageDark.tga  a mesma pagina, escura (tema noite)
#   Buttons.tga   placa escura (linha 0) e placa vinho (linha 1)
#   Icons.tga     32 icones do Mercador + 16 novos, brancos (o jogo tinge)
# As coordenadas dos recortes ficam em UI/Kit.lua (SLICE, ICONS).
import math, os, sys
from PIL import Image, ImageChops, ImageDraw, ImageFilter

SRC, OUT = sys.argv[1], sys.argv[2]
PREV = sys.argv[3] if len(sys.argv) > 3 else None


def save(im, name):
    im.save(os.path.join(OUT, name + ".tga"), compression=None)
    if PREV:
        im.save(os.path.join(PREV, name + ".png"))
    print(name, im.size, im.mode)


def lerp(a, b, t):
    return a + (b - a) * t


sq = Image.open(os.path.join(SRC, "FrameSquare.tga")).convert("RGB")

# --- pagina: o canto do medalhao e refeito com o canto direito espelhado
page = sq.copy()
flip = sq.transpose(Image.FLIP_LEFT_RIGHT)
m = Image.new("L", sq.size, 0)
ImageDraw.Draw(m).rectangle([0, 0, 96, 96], fill=255)
soft = m.filter(ImageFilter.GaussianBlur(9))
m = Image.composite(soft, m, Image.new("L", sq.size, 255))
ImageDraw.Draw(m).rectangle([0, 0, 76, 76], fill=255)
page.paste(flip, (0, 0), m)
save(page, "Page")

# --- pagina escura: mesma textura, tom de couro velho
lum = page.convert("L")
LO, HI = (12, 9, 7), (50, 40, 31)
lut = []
for ch in range(3):
    lut += [int(lerp(LO[ch], HI[ch], (i / 255.0) ** 1.25)) for i in range(256)]
save(Image.merge("RGB", (lum, lum, lum)).point(lut), "PageDark")

# --- moldura: some a pagina; o medalhao fica
hole = Image.new("L", sq.size, 255)
ImageDraw.Draw(hole).rectangle([20, 40, 491, 492], fill=0)
S = 4
disc = Image.new("L", (128 * S, 128 * S), 0)
ImageDraw.Draw(disc).ellipse([-0.5 * S, -0.5 * S, 66.5 * S, 66.5 * S], fill=255)
disc = disc.resize((128, 128), Image.LANCZOS)
hole.paste(ImageChops.lighter(hole.crop((0, 0, 128, 128)), disc), (0, 0))
frame = sq.convert("RGBA")
frame.putalpha(hole)
save(frame, "Frame")

# --- botoes: a placa com as sobras de fora do contorno apagadas
pl = Image.open(os.path.join(SRC, "BtnPlaque.tga")).convert("RGBA")
k = 4
mask = Image.new("L", (512 * k, 64 * k), 0)
pts = [(17, 0.5), (483, 0.5), (511.5, 28), (511.5, 42), (487, 63.5), (14, 63.5), (0, 44), (0, 24)]
ImageDraw.Draw(mask).polygon([(x * k, y * k) for x, y in pts], fill=255)
mask = mask.resize((512, 64), Image.LANCZOS)
plaque = pl.copy()
plaque.putalpha(ImageChops.multiply(pl.getchannel("A"), mask))
wine = plaque.copy()
px = wine.load()
for y in range(64):
    for x in range(512):
        r, g, b, a = px[x, y]
        mx, mn = max(r, g, b), min(r, g, b)
        gold = min(1.0, max(0.0, (mx - 72) / 40.0)) if mx else 0
        v = (0.3 * r + 0.59 * g + 0.11 * b) / 255.0
        t = min(1.0, v * 3.4)
        w = (lerp(52, 132, t), lerp(9, 24, t), lerp(10, 26, t))
        px[x, y] = (int(lerp(w[0], r, gold)), int(lerp(w[1], g, gold)), int(lerp(w[2], b, gold)), a)
btn = Image.new("RGBA", (512, 128), (0, 0, 0, 0))
btn.paste(plaque, (0, 0))
btn.paste(wine, (0, 64))
save(btn, "Buttons")

# --- icones: os do Mercador (2 linhas de 16) e mais uma linha nova
sheet = Image.open(os.path.join(SRC, "Sheet.tga")).convert("RGBA")
icons = Image.new("RGBA", (1024, 256), (255, 255, 255, 0))
icons.paste(sheet.crop((0, 384, 1024, 512)), (0, 0))
Q = 8


def icon(slot, draw):
    im = Image.new("L", (64 * Q, 64 * Q), 0)
    d = ImageDraw.Draw(im)

    class P:
        def line(self, pts, w=6, close=False):
            p = [(x * Q, y * Q) for x, y in pts]
            if close:
                p.append(p[0])
            d.line(p, fill=255, width=w * Q, joint="curve")
            for x, y in p:
                r = w * Q / 2.0
                d.ellipse([x - r, y - r, x + r, y + r], fill=255)

        def arc(self, cx, cy, r, a, b, w=6):
            n = max(8, int(abs(b - a) / 6))
            self.line([(cx + r * math.cos(math.radians(lerp(a, b, i / n))),
                        cy + r * math.sin(math.radians(lerp(a, b, i / n)))) for i in range(n + 1)], w)

        def dot(self, cx, cy, r, v=255):
            d.ellipse([(cx - r) * Q, (cy - r) * Q, (cx + r) * Q, (cy + r) * Q], fill=v)

        def poly(self, pts, v=255):
            d.polygon([(x * Q, y * Q) for x, y in pts], fill=v)
    draw(P())
    a = im.resize((64, 64), Image.LANCZOS)
    g = Image.new("RGBA", (64, 64), (255, 255, 255, 0))
    g.putalpha(a)
    icons.paste(g, (slot % 16 * 64, slot // 16 * 64))


def star(p, cx, cy, r, q=0.26):
    pts = []
    for i in range(8):
        rr = r if i % 2 == 0 else r * q
        t = math.radians(i * 45 - 90)
        pts.append((cx + rr * math.cos(t), cy + rr * math.sin(t)))
    p.poly(pts)


def refresh(p):
    p.arc(32, 32, 18, -60, 190)
    p.poly([(33, 5), (52, 15), (34, 27)])


def trash(p):
    p.line([(14, 18), (50, 18)]); p.line([(26, 18), (27, 11), (37, 11), (38, 18)], 5)
    p.line([(19, 20), (22, 52), (42, 52), (45, 20)]); p.line([(32, 28), (32, 43)], 5)


def user(p):
    p.arc(32, 22, 10, 0, 360); p.line([(13, 53), (15, 44), (22, 39), (42, 39), (49, 44), (51, 53)])


def group(p):
    p.arc(24, 23, 8, 0, 360, 5); p.line([(9, 50), (11, 42), (17, 38), (31, 38), (37, 42), (39, 50)], 5)
    p.arc(43, 21, 7, -110, 110, 5); p.line([(44, 36), (50, 38), (54, 43), (55, 49)], 5)


def wand(p):
    p.line([(13, 52), (36, 28)], 7); star(p, 43, 20, 15); star(p, 20, 20, 8); star(p, 50, 44, 8)


def sparkle(p):
    star(p, 27, 35, 23); star(p, 49, 15, 11)


def trade(p):
    p.line([(12, 22), (50, 22)]); p.line([(41, 13), (51, 22), (41, 31)])
    p.line([(52, 43), (14, 43)]); p.line([(23, 34), (13, 43), (23, 52)])


def pin(p):
    p.line([(22, 11), (42, 11)]); p.line([(26, 13), (25, 28), (17, 36), (47, 36), (39, 28), (38, 13)]); p.line([(32, 38), (32, 54)], 5)


def sound(p):
    p.poly([(9, 25), (19, 25), (32, 13), (32, 51), (19, 39), (9, 39)])
    p.arc(32, 32, 11, -50, 50, 5); p.arc(32, 32, 21, -50, 50, 5)


def helpi(p):
    p.arc(32, 23, 11, -180, 50); p.line([(39, 31.5), (32, 38), (32, 42)]); p.dot(32, 52, 4)


NEW = [
    ("check", lambda p: p.line([(13, 34), (26, 47), (51, 18)], 8)),
    ("plus", lambda p: (p.line([(32, 14), (32, 50)], 7), p.line([(14, 32), (50, 32)], 7))),
    ("minus", lambda p: p.line([(14, 32), (50, 32)], 7)),
    ("refresh", refresh), ("trash", trash), ("user", user), ("group", group),
    ("send", lambda p: (p.line([(10, 30), (54, 11), (37, 53), (28, 37)], 5, True), p.line([(28, 37), (52, 13)], 5))),
    ("wand", wand), ("sparkle", sparkle), ("trade", trade), ("pin", pin),
    ("pause", lambda p: (p.line([(23, 16), (23, 48)], 9), p.line([(41, 16), (41, 48)], 9))),
    ("stop", lambda p: p.line([(18, 18), (46, 18), (46, 46), (18, 46)], 7, True)),
    ("sound", sound), ("help", helpi),
]
for i, (_, fn) in enumerate(NEW):
    icon(32 + i, fn)
save(icons, "Icons")


# Neon.tga: brilho em volta de um quadrado (branco; a cor vem do addon). O quadrado
# ocupa o meio: 64 de 128. Linha viva na borda e halo que some para fora e para dentro.
def neon():
    import math
    n, half, r = 128, 32.0, 6.0
    im = Image.new("RGBA", (n, n), (255, 255, 255, 0))
    px = im.load()
    for y in range(n):
        for x in range(n):
            dx, dy = abs(x + 0.5 - n / 2) - (half - r), abs(y + 0.5 - n / 2) - (half - r)
            d = math.hypot(max(dx, 0), max(dy, 0)) + min(max(dx, dy), 0) - r      # < 0 = dentro
            line = math.exp(-(d / 2.2) ** 2)
            halo = 0.75 * math.exp(-d / 8.5) if d > 0 else 0.45 * math.exp(d / 5.0)
            edge = min(1.0, (min(x, y, n - 1 - x, n - 1 - y)) / 10.0)
            px[x, y] = (255, 255, 255, int(255 * min(1, max(line, halo)) * edge))
    save(im, "Neon")


neon()
