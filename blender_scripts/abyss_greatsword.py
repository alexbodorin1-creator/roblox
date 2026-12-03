"""
«Мифический двуручник Бездны» (Tier 4, Mythic) — low-poly на палитре WeaponPalette.png. ТЗ: docs/оружие_3d_тз.md, предмет №16.

Запуск:  blender -b --factory-startup --python blender_scripts/abyss_greatsword.py  [-- --out <папка> --no-render]
Только в фоне (начинает с read_factory_settings).

Детали (оси и хват — как у всех мечей, weapon_kit.py; плоскость клинка XZ):
  Blade  — огромный клинок тёмного металла с фиолетовым отливом: сечение 10 вершин с долом посередине,
           шипы-«когти» Бездны по кромкам у основания (смотрят к гарде), гранёное остриё;
  Glow   — неоновые кромки по всей длине, «ядро» — линия по дну дола, руны в доле, ядро-камни в гарде,
           кристалл в навершии (в Roblox — Material Neon, цвет Look.GlowColor, фиолетовый);
  Guard  — центральный блок + по три загнутых к клинку когтя-крыла с каждой стороны; длинная ось X;
  Grip   — длинная рукоять, фиолетово-чёрная обмотка, тёмные кольца;
  Pommel — обойма и гроздь тёмных кристаллов вокруг светящегося.
"""

import math
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import weapon_kit as kit  # noqa: E402

GRIP_LEN = 1.05
GRIP_R = (0.085, 0.077)
GRIP_BANDS = 14

Z_GUARD = GRIP_LEN / 2 + 0.05
BLADE_BASE = Z_GUARD + 0.2

BLADE_LEN = 4.4
TIP_LEN = 0.85
HW = (0.34, 0.27)
T = 0.06  # полутолщина плоскости
CH = 0.08  # фаска кромки
FULLER = 0.13  # полуширина дола
FULLER_DEPTH = 0.55  # дно дола: доля толщины
TIP_RINGS = ((0.4, 0.66), (0.75, 0.3))

BODY = BLADE_LEN - TIP_LEN
NEON = "neon_violet"


def half_width(z):
    if z <= BODY:
        return HW[0] + (HW[1] - HW[0]) * z / BODY
    pts = [(BODY, HW[1])] + [(BODY + TIP_LEN * f, HW[1] * k) for f, k in TIP_RINGS] + [(BLADE_LEN, 0.0)]
    for (z0, w0), (z1, w1) in zip(pts, pts[1:]):
        if z <= z1:
            return w0 + (w1 - w0) * (z - z0) / (z1 - z0)
    return 0.0


def section(hw, t, ch, f):
    """10 вершин: кромки ±hw, фаски, плоскости, дол (дно на t*FULLER_DEPTH). f — полуширина дола (0 — без дола)."""
    td = t * FULLER_DEPTH if f > 0 else t
    up = [(-hw, 0), (-hw + ch, t), (-f, t), (-f * 0.6, td), (f * 0.6, td), (f, t), (hw - ch, t), (hw, 0)]
    down = [(x, -y) for x, y in reversed(up[1:-1])]
    return up + down


# грани: 0 кромка-фаска, 1 плоскость, 2 скат дола, 3 дно, 4 скат, 5 плоскость, 6 фаска, 7..13 — низ
def blade_cell(i):
    top = {0: "dark_edge", 1: "dark_2", 2: "dark_violet", 3: "dark_black", 4: "dark_violet", 5: "dark_2", 6: "dark_1"}
    bot = {7: "dark_3", 8: "dark_2", 9: "dark_violet", 10: "dark_black", 11: "dark_violet", 12: "dark_2", 13: "dark_3"}
    return top.get(i) or bot[i]


def make_blade(mat):
    bm = kit.new_bm()
    rings = []
    for a in (0.0, 0.2, 0.45, 0.7, 0.9, 1.0):
        z = BODY * a
        f = FULLER * (1 - 0.4 * a) if a < 1 else FULLER * 0.35
        rings.append([(x, y, BLADE_BASE + z) for x, y in section(half_width(z), T, CH, f)])
    for fr, k in TIP_RINGS:
        z = BODY + TIP_LEN * fr
        rings.append([(x, y, BLADE_BASE + z) for x, y in section(half_width(z), T * (0.5 + 0.5 * k), CH * (0.4 + 0.6 * k), FULLER * 0.3 * k)])
    grid, bottom, _ = kit.loft(bm, rings, top_point=(0, 0, BLADE_BASE + BLADE_LEN))
    for band in grid:
        for i, f in enumerate(band):
            kit.paint(bm, [f], blade_cell(i))
    kit.paint(bm, [bottom], "dark_black")
    # шипы-«когти» по кромкам у основания: остриём наружу и к гарде
    for side in (1, -1):
        for z, size in ((0.1, 0.26), (0.46, 0.2), (0.8, 0.15), (1.9, 0.13)):
            hw = half_width(z)
            base = [(side * (hw - 0.02), 0.03, z), (side * (hw - 0.02), -0.03, z),
                    (side * (hw - 0.02), -0.03, z + size), (side * (hw - 0.02), 0.03, z + size)]
            ring = [(x, y, BLADE_BASE + zz) for x, y, zz in base]
            g, c0, _ = kit.loft(bm, [ring], top_point=(side * (hw + size * 1.1), 0, BLADE_BASE + z - size * 0.25))
            for band in g:
                for i, f in enumerate(band):
                    kit.paint(bm, [f], "dark_violet" if i % 2 == 0 else "dark_edge")
            kit.paint(bm, [c0], "dark_3")
    return kit.finish(bm, "Blade", mat, smooth_angle=10.0)


GLYPHS = [
    [[(0, -1), (0, 1)], [(-0.7, 1), (0, 0.3), (0.7, 1)], [(-0.7, -1), (0, -0.3), (0.7, -1)]],
    [[(0, 1), (0.7, 0), (0, -1), (-0.7, 0), (0, 1)]],
    [[(-0.7, -1), (-0.7, 1), (0.7, 0.2)], [(-0.7, 0.2), (0.7, -1)]],
    [[(0, -1), (0, 1)], [(-0.7, 0.5), (0.7, 0.5)], [(-0.7, -0.2), (0.7, -0.2)]],
    [[(-0.7, 1), (0.7, -1)], [(0.7, 1), (0, 0)]],
    [[(0, -1), (0, 0.4)], [(-0.7, 1), (0, 0.4), (0.7, 1)], [(-0.5, -0.4), (0.5, -0.4)]],
]


def gem(bm, center, r, along_y, cell):
    before = set(bm.faces)
    grid, _, _ = kit.lathe(bm, [(r, 0.0)], 6, bottom_point=(0, 0, -r * 0.9), top_point=(0, 0, r * 0.9))
    new = [f for f in bm.faces if f not in before]
    if along_y:
        verts = list({v for f in new for v in f.verts})
        kit.bmesh.ops.rotate(bm, verts=verts, cent=(0, 0, 0), matrix=kit.Matrix.Rotation(math.radians(90), 3, "X"))
    kit.move(new, center)
    kit.paint(bm, new, cell)
    return new


def make_glow(mat):
    bm = kit.new_bm()
    # неоновые кромки: тонкий треугольник по ребру, огибает шипы (идёт вплотную к кромке)
    zs = [z * BODY / 10 for z in range(11)] + [BODY + TIP_LEN * f for f, _ in TIP_RINGS] + [BLADE_LEN - 0.05]
    for side in (1, -1):
        rings = []
        for z in zs:
            hw = half_width(z)
            ti = 0.018 if z <= BODY else 0.012
            rings.append([(side * (hw - 0.015), ti, BLADE_BASE + z), (side * (hw + 0.022), 0.0, BLADE_BASE + z),
                          (side * (hw - 0.015), -ti, BLADE_BASE + z)])
        g, c0, _ = kit.loft(bm, rings, top_point=(0, 0, BLADE_BASE + BLADE_LEN + 0.05))
        kit.paint(bm, [f for band in g for f in band] + [c0], NEON)
    # ядро: линия по дну дола (выше рун) и руны в доле — обе стороны
    td = T * FULLER_DEPTH
    for face in (1, -1):
        y = face * (td + 0.006)
        z_line0 = 0.25 + 0.42 * len(GLYPHS)
        line = [(0.0, BLADE_BASE + z) for z in (z_line0, BODY * 0.8, BODY + 0.05)]
        kit.ribbon(bm, line, 0.014, 0.006, ys=[y] * 3, rect=True, rim=NEON, face=NEON)
        for n, glyph in enumerate(GLYPHS):
            zc = BLADE_BASE + 0.3 + 0.42 * n
            sx, sz = 0.08 * (1 - 0.3 * (0.3 + 0.42 * n) / BODY), 0.13
            for stroke in glyph:
                pts = [(face * x * sx, zc + z * sz) for x, z in stroke]
                kit.ribbon(bm, pts, 0.011, 0.006, ys=[y] * len(pts), rect=True, rim=NEON, face=NEON)
    # прожилки Бездны: ломаные трещины от дола к кромкам, ветвятся к острию
    veins = [  # (сторона по X, z начала, ломаная (dx от края дола, dz))
        (1, 0.55, [(0, 0), (0.06, 0.1), (0.04, 0.16), (0.12, 0.3), (0.1, 0.36), (0.17, 0.5)]),
        (-1, 1.0, [(0, 0), (0.05, 0.12), (0.03, 0.18), (0.11, 0.32), (0.16, 0.46)]),
        (1, 1.65, [(0, 0), (0.07, 0.12), (0.05, 0.2), (0.13, 0.34)]),
        (-1, 2.25, [(0, 0), (0.06, 0.1), (0.04, 0.17), (0.11, 0.3)]),
        (1, 2.8, [(0, 0), (0.05, 0.1), (0.09, 0.2)]),
    ]
    for face in (1, -1):
        y = face * (T + 0.005)
        for sx, z0, path in veins:
            f = FULLER * (1 - 0.4 * z0 / BODY)
            pts = [(sx * (f + dx), BLADE_BASE + z0 + dz) for dx, dz in path]
            n = len(pts)
            kit.ribbon(bm, pts, 0.012, 0.005, ys=[y] * n, scales=[1.0 - 0.6 * k / (n - 1) for k in range(n)],
                       rect=True, rim=NEON, face=NEON)
    # ядро-камни гарды и кристалл навершия
    for s in (1, -1):
        gem(bm, (0, s * 0.17, Z_GUARD + 0.17), 0.085, True, NEON)
    gem(bm, (0, 0, -GRIP_LEN / 2 - 0.36), 0.075, False, NEON)
    return kit.finish(bm, "Glow", kit.GLOW_MAT, smooth_angle=10.0)


def chamfer_rect(hx, hy, c):
    return [(hx, -hy + c), (hx, hy - c), (hx - c, hy), (-hx + c, hy), (-hx, hy - c), (-hx, -hy + c), (-hx + c, -hy), (hx - c, -hy)]


def make_guard(mat):
    bm = kit.new_bm()
    z0 = Z_GUARD
    levels = [(0.0, 0.22, 0.15), (0.14, 0.3, 0.17), (0.3, 0.22, 0.14), (0.4, 0.12, 0.1)]
    rings = [[(x, y, z0 + dz) for x, y in chamfer_rect(hx, hy, min(hx, hy) * 0.4)] for dz, hx, hy in levels]
    grid, bottom, _ = kit.loft(bm, rings, top_point=(0, 0, z0 + 0.52))
    for band in grid:
        for i, f in enumerate(band):
            kit.paint(bm, [f], "dark_1" if i in (1, 2, 3) else ("dark_black" if i in (5, 6, 7) else "dark_violet"))
    kit.paint(bm, [bottom], "dark_3")
    # оправы ядер-камней (кольца вокруг светящихся камней)
    for s in (1, -1):
        caps, sides = kit.cyl(bm, 0.11, 0.05, 8, (0, s * 0.16, z0 + 0.17), axis="Y")
        kit.paint(bm, sides, "dark_violet")
        kit.paint(bm, caps, "dark_black")
    # три когтя-крыла с каждой стороны: от блока наружу, концы загнуты к клинку, сужаются в острие
    claws = [  # (точки (x, dz), полуширина, полутолщина)
        ([(0.2, 0.12), (0.5, 0.1), (0.75, 0.2), (0.9, 0.42), (0.93, 0.62)], 0.06, 0.05),
        ([(0.22, 0.26), (0.42, 0.33), (0.58, 0.5), (0.64, 0.7)], 0.045, 0.04),
        ([(0.2, 0.36), (0.32, 0.5), (0.38, 0.72), (0.37, 0.88)], 0.035, 0.035),
    ]
    for side in (1, -1):
        for pts, w, h in claws:
            path = [(side * x, z0 + dz) for x, dz in pts]
            n = len(path)
            kit.ribbon(bm, path, w, h, scales=[1.0 - 0.85 * k / (n - 1) for k in range(n)], rim="dark_violet", face="dark_1")
    caps, sides = kit.cyl(bm, 0.1, 0.07, 8, (0, 0, GRIP_LEN / 2 + 0.025))
    kit.paint(bm, sides, "dark_violet")
    kit.paint(bm, caps, "dark_3")
    return kit.finish(bm, "Guard", mat, smooth_angle=20.0)


def make_grip(mat):
    bm = kit.new_bm()
    rings = []
    for k in range(GRIP_BANDS + 1):
        z = -GRIP_LEN / 2 + GRIP_LEN * k / GRIP_BANDS
        r = GRIP_R[1] if k in (0, GRIP_BANDS) else GRIP_R[k % 2]
        rings.append(kit.ring(r, z, 8, phase=k * math.pi / 8))
    grid, c0, c1 = kit.loft(bm, rings)
    for k, band in enumerate(grid):
        kit.paint(bm, band, "dark_violet" if k % 2 == 0 else "cloth_black")
    kit.paint(bm, [c0, c1], "cloth_black")
    for zc in (-GRIP_LEN / 4, 0.0, GRIP_LEN / 4):
        caps, sides = kit.cyl(bm, GRIP_R[0] + 0.014, 0.04, 8, (0, 0, zc))
        kit.paint(bm, sides, "dark_1")
        kit.paint(bm, caps, "dark_3")
    return kit.finish(bm, "Grip", mat, smooth_angle=35.0)


def crystal(bm, base, tip, r, sides=5):
    """Призма-кристалл от base к tip (гранёный, с острым концом)."""
    from mathutils import Vector
    b, t = Vector(base), Vector(tip)
    d = (t - b).normalized()
    u = d.cross(Vector((0, 1, 0)))
    if u.length < 1e-4:
        u = d.cross(Vector((1, 0, 0)))
    u.normalize()
    v = d.cross(u)
    L = (t - b).length
    rings = []
    for frac, rr in ((0.0, r * 0.8), (0.55, r)):
        c = b + d * L * frac
        rings.append([tuple(c + (u * math.cos(a) + v * math.sin(a)) * rr) for a in (2 * math.pi * i / sides for i in range(sides))])
    g, c0, _ = kit.loft(bm, rings, top_point=tuple(t))
    for band in g:
        for i, f in enumerate(band):
            kit.paint(bm, [f], "dark_violet" if i % 2 == 0 else "dark_1")
    kit.paint(bm, [c0], "dark_3")


def make_pommel(mat):
    bm = kit.new_bm()
    zt = -GRIP_LEN / 2
    caps, sides = kit.cyl(bm, 0.105, 0.07, 8, (0, 0, zt - 0.03))
    kit.paint(bm, sides, "dark_violet")
    kit.paint(bm, caps, "dark_3")
    # чаша под кристалл
    grid, bottom, top = kit.lathe(bm, [(0.06, zt - 0.2), (0.12, zt - 0.14), (0.1, zt - 0.065)], 8)
    for k, band in enumerate(grid):
        kit.paint(bm, band, "dark_1" if k == 0 else "dark_2")
    kit.paint(bm, [bottom, top], "dark_3")
    # гроздь кристаллов вокруг светящегося (он — в Glow)
    zc = zt - 0.36
    for a, tilt, ln in ((0, 0.11, 0.24), (120, 0.1, 0.2), (240, 0.12, 0.22)):
        x, y = math.cos(math.radians(a)), math.sin(math.radians(a))
        crystal(bm, (x * 0.05, y * 0.05, zt - 0.17), (x * (0.05 + tilt), y * (0.05 + tilt), zt - 0.17 - ln), 0.04)
    crystal(bm, (0, 0, zc - 0.03), (0, 0, zc - 0.2), 0.035)
    return kit.finish(bm, "Pommel", mat, smooth_angle=20.0)


if __name__ == "__main__":
    kit.run("abyss_greatsword", "Abyss_Greatsword", [make_blade, make_glow, make_guard, make_grip, make_pommel])
