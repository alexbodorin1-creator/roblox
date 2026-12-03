"""
«Грозовая коса» (Tier 4, Legendary) — low-poly на палитре WeaponPalette.png. ТЗ: docs/оружие_3d_тз.md, предмет №14.
Новая модель вместо UGC-заготовки scyth.py (та — на процедурных шейдерах, в Roblox не переносится).

Запуск:  blender -b --factory-startup --python blender_scripts/storm_scythe.py  [-- --out <папка> --no-render]
Только в фоне (начинает с read_factory_settings).

Раскладка деталей под SwordBuilder (ось оружия Grip → Blade, поперечная ось — длинная ось Guard):
  Grip   — обмотка под рукой (центр = точка хвата, (0, 0, 0));
  Blade  — верх древка: плавная дуга к серпу (вместе с низом — S), муфта-переход у обмотки;
  Guard  — тёмный металл головы: бронепластина с треугольным просветом (лезвия крепятся по её краям),
           массивные обухи с когтями (thorn), литая броня верха древка (cast_armor: сегменты-воронки внахлёст
           с когтями по спирали). Длинная ось X (от острия серпа до противовеса);
  Pommel — низ древка (дуга в обратную сторону), муфта у обмотки, массивный упор с шипом, обух неонового крюка;
  Glow   — голубой неон: широкое лезвие серпа с зубчатым вырезом у основания, клинок-противовес сзади головы,
           изогнутое лезвие-крюк на упоре, ядро-камень в просвете пластины (в Roblox — Neon, Look.GlowColor).
  Grip   — обмотка (полосы со сдвигом фаз) + выпуклый шнур спиралью.
След удара — от верха древка к острию серпа (Look.Vfx.TrailFromGuard).
"""

import math
import os
import sys

from mathutils import Vector

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import weapon_kit as kit  # noqa: E402

GRIP_LEN = 0.7
GRIP_R = (0.074, 0.069)
SHAFT_R = 0.058
TOP = 3.3  # низ головы
BOTTOM = -1.45  # низ древка (верх упора)
UP_BOW = 0.14  # прогиб верха древка (одна дуга к серпу, −X)
LOW_BOW = 0.1  # прогиб низа древка (дуга в другую сторону, +X) — вместе плавная S
TC = TOP + 0.1  # центр бронепластины головы (по Z)
# Бронепластина головы с треугольным просветом: внешний контур и контур выреза (x, z от TC),
# одинаковое число точек против часовой; пары точек соединяются гранями.
PLATE_OUT = [(0.36, 0.3), (0.0, 0.44), (-0.44, 0.32), (-0.36, -0.08), (0.0, -0.44), (0.3, -0.1)]
PLATE_IN = [(0.15, 0.13), (0.0, 0.13), (-0.15, 0.13), (-0.075, -0.015), (0.0, -0.16), (0.075, -0.015)]
PLATE_H = 0.08  # полутолщина по Y
NEON = "neon_cyan"

# Главный серп: кубическая Безье обуха (x, z) от узла в −X, остриём вниз; side = +1 — кромка снизу.
MAIN = dict(P=[(-0.32, TOP + 0.3), (-1.0, TOP + 0.7), (-2.45, TOP + 0.5), (-3.05, TOP - 1.15)],
            side=1, wmax=0.8, spine=0.24, t=0.085, tn=0.03, rings=22)
# Клинок-противовес: от узла в +X, загибается вниз; изгиб в другую сторону (side = −1).
BACK = dict(P=[(0.3, TOP + 0.26), (0.5, TOP + 0.4), (0.92, TOP + 0.2), (1.08, TOP - 0.42)],
            side=-1, wmax=0.36, spine=0.14, t=0.06, tn=0.022, rings=12)
TEETH = (0.05, 0.3, 4, 0.24)  # вырез у основания главного серпа: от, до (доли длины), зубьев, глубина


def bez(P, s):
    P = [Vector((x, 0, z)) for x, z in P]
    u = 1 - s
    return P[0] * u ** 3 + P[1] * 3 * u * u * s + P[2] * 3 * u * s * s + P[3] * s ** 3


def inner(cfg, s):
    """Нормаль к режущей кромке (внутрь изгиба) в плоскости XZ."""
    a, b = bez(cfg["P"], max(s - 0.01, 0)), bez(cfg["P"], min(s + 0.01, 1))
    t = (b - a).normalized()
    return Vector((-t.z, 0, t.x)) * cfg["side"]


def taper(s):
    """Сужение обуха к острию (последние 30 % длины)."""
    return min(1.0, (1 - s) / 0.3)


def width(cfg, s, teeth=False):
    wmax = cfg["wmax"]
    w = wmax * (0.35 + 0.65 * math.sin(math.pi / 2 * s / 0.35)) if s < 0.35 else wmax * (1 - s) / 0.65
    if teeth:
        a, b, n, depth = TEETH
        if a <= s <= b:
            k = ((s - a) / (b - a) * n) % 1.0  # пила: зуб растёт к острию и обрывается
            w -= depth * (1 - k)
    return max(w, cfg["spine"] * taper(s) + 0.03)


def pt(cfg, s, a, y):
    return tuple(bez(cfg["P"], s) + inner(cfg, s) * a + Vector((0, y, 0)))


def ring_params(cfg, teeth):
    n = cfg["rings"]
    ss = {k / n for k in range(n)}
    if teeth:
        a, b, m, _ = TEETH
        d = (b - a) / m
        for j in range(m + 1):
            ss |= {a + j * d - 0.004, a + j * d + 0.004}  # резкий обрыв зуба
    return sorted(x for x in ss if 0 <= x < 1)


# ---------------------------------------------------------------------------
# Древко
# ---------------------------------------------------------------------------


def shaft_x(z):
    """Ось древка: верх — одна дуга к серпу, низ — дуга в обратную сторону, у рукояти прямо (плавная S)."""
    top0, low0 = GRIP_LEN / 2, -GRIP_LEN / 2
    if z >= top0:
        u = min((z - top0) / (TOP - top0), 1.0)
        return -UP_BOW * math.sin(math.pi * u)
    if z <= low0:
        v = max((z - BOTTOM) / (low0 - BOTTOM), 0.0)
        return LOW_BOW * math.sin(math.pi * v)
    return 0.0


def shaft_frame(z):
    c = Vector((shaft_x(z), 0, z))
    t = (Vector((shaft_x(z + 0.01), 0, z + 0.01)) - Vector((shaft_x(z - 0.01), 0, z - 0.01))).normalized()
    u = t.cross(Vector((0, 1, 0))).normalized()
    return c, u, t.cross(u)


def on_shaft(bm, profile, sides=8, top_point=None, bottom_point=None, phase=None):
    """Тело вращения вокруг изогнутой оси древка: profile [(r, z)] снизу вверх; кольца перпендикулярны оси."""
    ph = math.pi / sides if phase is None else phase
    rings = []
    for r, z in profile:
        c, u, v = shaft_frame(z)
        rings.append([tuple(c + (u * math.cos(a) + v * math.sin(a)) * r)
                      for a in (2 * math.pi * i / sides + ph for i in range(sides))])
    return kit.loft(bm, rings, top_point=top_point, bottom_point=bottom_point)


def paint_faceted(bm, grid, light, mid, dark):
    for band in grid:
        for i, f in enumerate(band):
            kit.paint(bm, [f], light if i in (0, 1) else (mid if i in (2, 7) else dark))


def muff(bm, z, h=0.1, r=SHAFT_R + 0.022):
    """Металлическая муфта-переход: бочонок с фасками, по оси древка."""
    grid, c0, c1 = on_shaft(bm, [(r - 0.012, z - h / 2), (r, z - h / 2 + 0.02), (r, z + h / 2 - 0.02), (r - 0.012, z + h / 2)])
    paint_faceted(bm, grid, "dark_edge", "dark_1", "dark_2")
    kit.paint(bm, [c0, c1], "dark_3")


def shaft_tube(bm, z0, z1, n):
    pts = [(shaft_x(z0 + (z1 - z0) * k / n), 0, z0 + (z1 - z0) * k / n) for k in range(n + 1)]
    grid, c0, c1 = kit.tube(bm, pts, SHAFT_R, 8)
    for band in grid:
        for i, f in enumerate(band):
            # одна краска по длине, тон — по грани (свет сверху-сбоку), без полос
            kit.paint(bm, [f], "dark_1" if i in (0, 1) else ("dark_2" if i in (2, 7) else "dark_3"))
    kit.paint(bm, [c0, c1], "dark_3")


def make_blade(mat):
    bm = kit.new_bm()
    shaft_tube(bm, GRIP_LEN / 2 - 0.02, TOP - 0.2, 14)
    muff(bm, GRIP_LEN / 2 + 0.06, h=0.12)  # переход от обмотки к древку
    return kit.finish(bm, "Blade", mat, smooth_angle=40.0)


HOOK = dict(P=[(-0.06, BOTTOM - 0.2), (-0.32, BOTTOM - 0.16), (-0.52, BOTTOM - 0.34), (-0.46, BOTTOM - 0.66)],
            side=1, wmax=0.15, spine=0.05, t=0.035, tn=0.016, rings=10)


def make_pommel(mat):
    bm = kit.new_bm()
    shaft_tube(bm, BOTTOM + 0.1, -GRIP_LEN / 2 + 0.02, 10)
    muff(bm, -GRIP_LEN / 2 - 0.06, h=0.12)  # переход от обмотки
    # массивный тёмный упор: гранёный бочонок + шип вниз
    zb = BOTTOM
    prof = [(SHAFT_R + 0.01, zb + 0.16), (0.12, zb + 0.08), (0.135, zb - 0.06), (0.1, zb - 0.2)]
    grid, cb, ct = on_shaft(bm, list(reversed(prof)), sides=6)
    paint_faceted(bm, grid, "dark_edge", "dark_1", "dark_2")
    kit.paint(bm, [cb, ct], "dark_3")
    grid, _, st = kit.lathe(bm, [(0.07, zb - 0.27), (0.1, zb - 0.2)], 6, phase=0.0, bottom_point=(0, 0, zb - 0.62))
    for band in grid:
        for i, f in enumerate(band):
            kit.paint(bm, [f], "dark_edge" if i % 2 == 0 else "dark_3")
    kit.paint(bm, [st], "dark_3")
    # обух неонового крюка (сам крюк — в Glow)
    spine(bm, HOOK)
    return kit.finish(bm, "Pommel", mat, smooth_angle=20.0)


def make_grip(mat):
    bm = kit.new_bm()
    rings = []
    bands = 10
    for k in range(bands + 1):
        z = -GRIP_LEN / 2 + GRIP_LEN * k / bands
        r = GRIP_R[1] if k in (0, bands) else GRIP_R[k % 2]
        rings.append(kit.ring(r, z, 8, phase=k * math.pi / 8))
    grid, c0, c1 = kit.loft(bm, rings)
    for k, band in enumerate(grid):
        kit.paint(bm, band, "leather_dark" if k % 2 == 0 else "cloth_black")
    kit.paint(bm, [c0, c1], "dark_3")
    # выпуклый шнур обмотки — спираль поверх
    turns, n = 4.0, 32
    pts = []
    for i in range(n + 1):
        k = i / n
        a = 2 * math.pi * turns * k
        z = -GRIP_LEN / 2 + 0.03 + (GRIP_LEN - 0.06) * k
        r = GRIP_R[0] + 0.006
        pts.append((r * math.cos(a), r * math.sin(a), z))
    g, e0, e1 = kit.tube(bm, pts, 0.011, 4)
    kit.paint(bm, [f for band in g for f in band] + [e0, e1], "leather")
    # спираль чуть смещает bbox — выравниваем центр рукояти точно в точку хвата
    xs, ys = [v.co.x for v in bm.verts], [v.co.y for v in bm.verts]
    shift = Vector((-(min(xs) + max(xs)) / 2, -(min(ys) + max(ys)) / 2, 0))
    for v in bm.verts:
        v.co += shift
    return kit.finish(bm, "Grip", mat, smooth_angle=35.0)


# ---------------------------------------------------------------------------
# Голова: металл (Guard) и неон (Glow)
# ---------------------------------------------------------------------------


def spine(bm, cfg):
    """Массивный обух клинка (сверху, тёмный металл): толстое сечение, сужается к острию."""
    rings = []
    for s in ring_params(cfg, False):
        t, k = cfg["t"] * (1 - 0.45 * s), taper(s)
        a1 = cfg["spine"] * k
        sec = [(-0.06, 0), (-0.02, t), (a1 * 0.8, t * 0.7), (a1, 0), (a1 * 0.8, -t * 0.7), (-0.02, -t)]
        rings.append([pt(cfg, s, a, y) for a, y in sec])
    tip = tuple(bez(cfg["P"], 1.0) + inner(cfg, 1.0) * 0.02)
    grid, bottom, _ = kit.loft(bm, rings, top_point=tip)
    cells = {0: "dark_edge", 1: "dark_1", 2: "dark_2", 3: "dark_3", 4: "dark_black", 5: "dark_3"}
    for band in grid:
        for i, f in enumerate(band):
            kit.paint(bm, [f], cells[i])
    kit.paint(bm, [bottom], "dark_3")


def neon_blade(bm, cfg, teeth):
    """Широкое неоновое лезвие под обухом (внутренний край спрятан в обухе)."""
    rings = []
    for s in ring_params(cfg, teeth):
        w, tn = width(cfg, s, teeth), cfg["tn"] * (1 - 0.4 * s)
        a0 = cfg["spine"] * 0.55 * taper(s)
        mid = a0 + (w - a0) * 0.6
        sec = [(a0, tn), (mid, tn * 0.55), (w, 0), (mid, -tn * 0.55), (a0, -tn)]
        rings.append([pt(cfg, s, a, y) for a, y in sec])
    tip = tuple(bez(cfg["P"], 1.0) + inner(cfg, 1.0) * 0.06)
    grid, bottom, _ = kit.loft(bm, rings, top_point=tip)
    kit.paint(bm, [f for band in grid for f in band] + [bottom], NEON)


def prism(bm, poly, h, face_cell, side_cell):
    """Выпуклый многоугольник (x, z) в плоскости XZ, выдавленный по Y на ±h."""
    f_ = [bm.verts.new((x, h, z)) for x, z in poly]
    b_ = [bm.verts.new((x, -h, z)) for x, z in poly]
    n = len(poly)
    faces = [bm.faces.new(f_), bm.faces.new(list(reversed(b_)))]
    kit.paint(bm, faces, face_cell)
    sides = [bm.faces.new((f_[i], b_[i], b_[(i + 1) % n], f_[(i + 1) % n])) for i in range(n)]
    kit.paint(bm, sides, side_cell)


def plate(bm):
    """Бронепластина головы с треугольным просветом: кольцо граней между контуром и вырезом, толщина ±PLATE_H."""
    n = len(PLATE_OUT)
    of = [bm.verts.new((x, PLATE_H, TC + z)) for x, z in PLATE_OUT]
    ob = [bm.verts.new((x, -PLATE_H, TC + z)) for x, z in PLATE_OUT]
    inf = [bm.verts.new((x, PLATE_H * 0.8, TC + z)) for x, z in PLATE_IN]
    inb = [bm.verts.new((x, -PLATE_H * 0.8, TC + z)) for x, z in PLATE_IN]
    for i in range(n):
        j = (i + 1) % n
        front = bm.faces.new((of[i], of[j], inf[j], inf[i]))
        back = bm.faces.new((ob[j], ob[i], inb[i], inb[j]))
        kit.paint(bm, [front, back], "dark_1" if i % 2 == 0 else "dark_2")
        kit.paint(bm, [bm.faces.new((of[j], of[i], ob[i], ob[j]))], "dark_edge")  # внешний торец
        kit.paint(bm, [bm.faces.new((inf[i], inf[j], inb[j], inb[i]))], "dark_black")  # стенки просвета


def thorn(bm, base, d_out, d_curl, L, r0, n=4, sides=4):
    """Литой шип-коготь: растёт из поверхности по d_out и загибается к d_curl; ромбическое сечение сужается к острию.
    Основание утоплено в деталь (шип «вырастает» из металла, без шва)."""
    d_out, d_curl = d_out.normalized(), d_curl.normalized()
    base = base - d_out * 0.03
    pts = [base + d_out * L * (k / n) + d_curl * L * 0.55 * (k / n) ** 2 for k in range(n + 1)]
    rings = []
    for k in range(n):
        p = pts[k]
        t = (pts[k + 1] - pts[max(k - 1, 0)]).normalized()
        ref = Vector((0, 1, 0)) if abs(t.y) < 0.9 else Vector((1, 0, 0))
        a = t.cross(ref).normalized()
        b = t.cross(a)
        r = r0 * (1 - k / n) ** 0.85
        # ромб, вытянутый по изгибу (кромка шипа острее, бока толще)
        rings.append([tuple(p + (a * math.cos(x) * 1.25 + b * math.sin(x) * 0.8) * r)
                      for x in (2 * math.pi * i / sides for i in range(sides))])
    grid, bottom, _ = kit.loft(bm, rings, top_point=tuple(pts[n]))
    for band in grid:
        for i, f in enumerate(band):
            kit.paint(bm, [f], ("dark_edge", "dark_1", "dark_2", "dark_3")[i % 4])
    kit.paint(bm, [bottom], "dark_3")


# Литая броня верха древка: сегменты-«воронки» (узко снизу, раскрываются кверху) внахлёст,
# из раструба каждого растут когти вниз-наружу; поворот сегментов по спирали.
ARMOR = [  # (низ, верх, радиус раструба, поворот °, когти: [(угол °, длина, толщина)])
    (TOP - 1.42, TOP - 1.12, 0.1, 0, [(0, 0.22, 0.035), (150, 0.16, 0.03), (230, 0.16, 0.03)]),
    (TOP - 1.18, TOP - 0.86, 0.112, 30, [(15, 0.28, 0.04), (120, 0.18, 0.032), (250, 0.2, 0.032)]),
    (TOP - 0.92, TOP - 0.6, 0.124, 60, [(-10, 0.34, 0.045), (95, 0.2, 0.034), (200, 0.24, 0.036), (275, 0.2, 0.034)]),
    (TOP - 0.66, TOP - 0.3, 0.136, 90, [(10, 0.4, 0.05), (110, 0.22, 0.036), (245, 0.22, 0.036)]),
]


def cast_armor(bm):
    for z0, z1, rt, rot, claws in ARMOR:
        prof = [(SHAFT_R + 0.008, z0), (SHAFT_R + 0.03, z0 + (z1 - z0) * 0.35),
                (rt, z1 - 0.06), (rt * 0.92, z1 - 0.02), (SHAFT_R + 0.035, z1)]
        grid, c0, c1 = on_shaft(bm, prof, sides=6, phase=math.radians(rot))
        for k, band in enumerate(grid):
            for i, f in enumerate(band):
                kit.paint(bm, [f], "dark_edge" if k == 2 else ("dark_1", "dark_2", "dark_3")[(i + k) % 3])
        kit.paint(bm, [c0, c1], "dark_3")
        zc = z1 - 0.06
        c, u, v = shaft_frame(zc)
        t = (shaft_frame(zc + 0.01)[0] - shaft_frame(zc - 0.01)[0]).normalized()
        for ang, L, r0 in claws:
            a = math.radians(ang)
            d = u * math.cos(a) + v * math.sin(a)
            # +X — «спина» косы (от серпа): u смотрит в −X у этой дуги, поэтому разворачиваем
            if u.x < 0:
                d = Vector((-d.x, d.y, -d.z))
            thorn(bm, c + d * rt * 0.85, d + (-t) * 0.25, -t, L, r0)


def make_guard(mat):
    bm = kit.new_bm()
    spine(bm, MAIN)
    spine(bm, BACK)
    plate(bm)
    # шипы-когти на обухе серпа: растут из обуха наружу и загибаются к острию (как у литой брони)
    for s0, L, r0 in ((0.08, 0.42, 0.06), (0.24, 0.3, 0.045), (0.4, 0.24, 0.038), (0.56, 0.17, 0.03)):
        c = bez(MAIN["P"], s0)
        t = (bez(MAIN["P"], s0 + 0.01) - bez(MAIN["P"], s0 - 0.01)).normalized()
        thorn(bm, c, -inner(MAIN, s0), t, L, r0)
    # и на противовесе
    for s0, L, r0 in ((0.2, 0.22, 0.04), (0.5, 0.15, 0.03)):
        c = bez(BACK["P"], s0)
        t = (bez(BACK["P"], s0 + 0.01) - bez(BACK["P"], s0 - 0.01)).normalized()
        thorn(bm, c, -inner(BACK, s0), t, L, r0)
    # шипы на верхнем ребре бронепластины — назад-вверх
    thorn(bm, Vector((0.22, 0, TC + 0.34)), Vector((0.45, 0, 1)).normalized(), Vector((1, 0, 0)), 0.3, 0.05)
    thorn(bm, Vector((0.33, 0, TC + 0.05)), Vector((1, 0, 0.2)).normalized(), Vector((0, 0, -1)), 0.26, 0.045)
    cast_armor(bm)
    return kit.finish(bm, "Guard", mat, smooth_angle=12.0)


def gem(bm, center, r):
    before = set(bm.faces)
    kit.lathe(bm, [(r, 0.0)], 6, bottom_point=(0, 0, -r * 0.9), top_point=(0, 0, r * 0.9))
    new = [f for f in bm.faces if f not in before]
    verts = list({v for f in new for v in f.verts})
    kit.bmesh.ops.rotate(bm, verts=verts, cent=(0, 0, 0), matrix=kit.Matrix.Rotation(math.radians(90), 3, "X"))
    kit.move(new, center)
    kit.paint(bm, new, NEON)


def make_glow(mat):
    bm = kit.new_bm()
    neon_blade(bm, MAIN, True)
    neon_blade(bm, BACK, False)
    # изогнутое неоновое лезвие-крюк на упоре (обух крюка — в Pommel)
    neon_blade(bm, HOOK, False)
    # ядро — камень в треугольном просвете бронепластины
    gem(bm, (0, 0, TC + 0.02), 0.075)
    return kit.finish(bm, "Glow", kit.GLOW_MAT, smooth_angle=10.0)


if __name__ == "__main__":
    kit.run("storm_scythe", "Storm_Scythe", [make_blade, make_guard, make_glow, make_grip, make_pommel])
