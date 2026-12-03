"""
«Рапира с витой гардой» (Tier 2, Rare) — low-poly на палитре WeaponPalette.png. ТЗ: docs/оружие_3d_тз.md, предмет №9.
Референс: концепт рапиры (золото + серебро, красная рукоять, золотые завитки у основания клинка).

Запуск:  blender -b --factory-startup --python blender_scripts/rapier_swept.py  [-- --out <папка> --no-render]
Только в фоне (начинает с read_factory_settings).

Детали (оси и хват — как у всех мечей, weapon_kit.py; плоскость клинка XZ, крестовина вдоль X):
  Blade  — длинный прямой клинок ромбического сечения, длинное острие;
  Guard  — крестовина-лента (серебро с золотой каймой) с гранёными золотыми наконечниками, золотой «язык»
           на основании клинка, два золотых завитка у основания, обойма. Длинная ось — X (так требует SwordBuilder);
  Grip   — красная рукоять-«бочонок» с двойной золотой спиралью проволоки;
  Pommel — гранёное золотое навершие с обоймой и шишечкой + дужка-защита кисти (широкая серебряная лента
           с золотой каймой, на конце завиток) и боковые кольца-ленты гарды. Дужка и кольца вынесены сюда,
           потому что сильно вытянуты по Z и сбили бы длинную ось Guard;
  Glow   — маленькие жёлтые молнии-зигзаги у основания клинка (в Roblox — Neon, цвет Look.GlowColor, мерцание на клиенте).
"""

import math
import os
import sys

from mathutils import Matrix, Vector

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import weapon_kit as kit  # noqa: E402

GRIP_LEN = 0.66
GRIP_R = (0.058, 0.068)  # у концов, в середине («бочонок»)
GRIP_RINGS = 9

Z_GUARD = GRIP_LEN / 2 + 0.05  # ось крестовины
BLADE_BASE = Z_GUARD - 0.02
BLADE_LEN = 4.2
HW = (0.062, 0.052, 0.030)  # полуширина клинка: основание, середина, перед острием
T = (0.026, 0.018)

QUILLON = 0.50  # полудлина ленты крестовины (без наконечника)
FINIAL = 0.17  # длина гранёного наконечника


# ---------------------------------------------------------------------------
# Общие построители
# ---------------------------------------------------------------------------


spiral = kit.spiral
ribbon = kit.ribbon


def finial(bm, x_dir):
    """Гранёный наконечник крестовины (4 грани, «ромб»), остриём наружу вдоль ±X."""
    before = set(bm.faces)
    prof = [(0.020, 0.0), (0.052, 0.06), (0.036, 0.11)]
    grid, bottom, _ = kit.lathe(bm, prof, 4, phase=0.0, top_point=(0, 0, FINIAL))
    faces = [f for f in bm.faces if f not in before]
    verts = list({v for f in faces for v in f.verts})
    kit.bmesh.ops.rotate(bm, verts=verts, cent=(0, 0, 0), matrix=Matrix.Rotation(math.radians(90 * x_dir), 3, "Y"))
    kit.move(faces, (x_dir * (QUILLON - 0.02), 0, Z_GUARD))
    for k, band in enumerate(grid):
        for i, f in enumerate(band):
            kit.paint(bm, [f], "gold_light" if i % 2 == 0 else "gold_shadow")
    kit.paint(bm, [bottom], "gold_shadow")


# ---------------------------------------------------------------------------
# Детали
# ---------------------------------------------------------------------------


def make_blade(mat):
    bm = kit.new_bm()
    rings = []
    for z, hw, t in ((0.0, HW[0], T[0]), (0.5, HW[0], T[0]), (1.8, HW[1], T[0] * 0.9),
                     (BLADE_LEN - 0.45, HW[2], T[1]), (BLADE_LEN - 0.18, HW[2] * 0.55, T[1] * 0.8)):
        sec = [(-hw, 0), (-hw * 0.45, t * 0.55), (0, t), (hw * 0.45, t * 0.55),
               (hw, 0), (hw * 0.45, -t * 0.55), (0, -t), (-hw * 0.45, -t * 0.55)]
        rings.append([(x, y, BLADE_BASE + z) for x, y in sec])
    grid, bottom, _ = kit.loft(bm, rings, top_point=(0, 0, BLADE_BASE + BLADE_LEN))
    # свет сверху (+X): верхние скаты светлые, нижние — средние; узкие кромки — блик
    cells = {0: "steel_edge", 1: "steel_light", 2: "steel_edge", 3: "steel_mid",
             4: "steel_shadow", 5: "steel_mid", 6: "steel_edge", 7: "steel_light"}
    for band in grid:
        for i, f in enumerate(band):
            kit.paint(bm, [f], cells[i])
    kit.paint(bm, [bottom], "steel_dark")
    return kit.finish(bm, "Blade", mat, smooth_angle=6.0)


def make_guard(mat):
    bm = kit.new_bm()
    zg = Z_GUARD
    # крестовина: лента вдоль X, концы чуть отогнуты к рукояти
    xs = [-QUILLON, -0.3, -0.1, 0.0, 0.1, 0.3, QUILLON]
    path = [(x, zg - 0.05 * (abs(x) / QUILLON) ** 2) for x in xs]
    ribbon(bm, path, 0.042, 0.03, scales=[0.85, 0.95, 1.05, 1.1, 1.05, 0.95, 0.85])
    for d in (1, -1):
        finial(bm, d)
    # золотой «язык» на основании клинка: ромб, остриём к клинку
    rings = []
    for dz, hw, t in ((0.0, 0.07, 0.04), (0.08, 0.095, 0.042), (0.2, 0.06, 0.036)):
        rings.append([(x, y, zg + dz) for x, y in ((hw, 0), (0, t), (-hw, 0), (0, -t))])
    grid, bottom, _ = kit.loft(bm, rings, top_point=(0, 0, zg + 0.36))
    for band in grid:
        for i, f in enumerate(band):
            kit.paint(bm, [f], "gold_light" if i in (0, 3) else "gold")
    kit.paint(bm, [bottom], "gold_shadow")
    # два завитка у основания клинка (сверху и снизу), золото
    for d in (1, -1):
        lead = [(0.05, zg + 0.06), (0.09, zg + 0.08)]
        curl = spiral(0.2, zg + 0.2, 0.125, 0.035, -133, -470, 12)
        pts = [(d * x, z) for x, z in lead + curl]
        n = len(pts)
        ribbon(bm, pts, 0.022, 0.024, scales=[1.0 - 0.45 * k / (n - 1) for k in range(n)],
               rim="gold", face="gold_light")
    # обойма верха рукояти
    caps, sides = kit.cyl(bm, 0.078, 0.06, 8, (0, 0, GRIP_LEN / 2 + 0.03))
    kit.paint(bm, sides, "gold")
    kit.paint(bm, caps, "gold_shadow")
    return kit.finish(bm, "Guard", mat, smooth_angle=20.0)


def make_grip(mat):
    bm = kit.new_bm()
    rings = []
    for k in range(GRIP_RINGS + 1):
        z = -GRIP_LEN / 2 + GRIP_LEN * k / GRIP_RINGS
        s = math.sin(math.pi * k / GRIP_RINGS)
        rings.append(kit.ring(GRIP_R[0] + (GRIP_R[1] - GRIP_R[0]) * s, z, 8, phase=math.pi / 8))
    grid, c0, c1 = kit.loft(bm, rings)
    for k, band in enumerate(grid):
        for i, f in enumerate(band):
            kit.paint(bm, [f], "red" if i in (0, 1, 2, 7) else "red_shadow")
    kit.paint(bm, [c0, c1], "red_shadow")
    # двойная золотая спираль проволоки (две нитки через 180° — рукоять остаётся симметричной)
    turns, n = 3.0, 24
    for ph in (0.0, math.pi):
        pts = []
        for i in range(n + 1):
            k = i / n
            z = -GRIP_LEN / 2 + 0.02 + (GRIP_LEN - 0.04) * k
            r = GRIP_R[0] + (GRIP_R[1] - GRIP_R[0]) * math.sin(math.pi * k) + 0.008
            a = ph + 2 * math.pi * turns * k
            pts.append((r * math.cos(a), r * math.sin(a), z))
        g, e0, e1 = kit.tube(bm, pts, 0.012, 4)
        kit.paint(bm, [f for band in g for f in band] + [e0, e1], "gold")
    return kit.finish(bm, "Grip", mat, smooth_angle=35.0)


def make_pommel(mat):
    bm = kit.new_bm()
    zt = -GRIP_LEN / 2
    # обойма, шейка, гранёный «кристалл», шишечка
    caps, sides = kit.cyl(bm, 0.08, 0.05, 8, (0, 0, zt - 0.02))
    kit.paint(bm, sides, "gold")
    kit.paint(bm, caps, "gold_shadow")
    prof = [(0.03, zt - 0.36), (0.07, zt - 0.32), (0.12, zt - 0.22), (0.105, zt - 0.12), (0.05, zt - 0.06), (0.055, zt - 0.04)]
    grid, bottom, top = kit.lathe(bm, prof, 6, phase=0.0)
    for k, band in enumerate(grid):
        for i, f in enumerate(band):
            kit.paint(bm, [f], "gold_light" if (i % 2 == 0 and k in (1, 2)) else ("gold_shadow" if k == 0 else "gold"))
    kit.paint(bm, [top], "gold_shadow")
    kg, _, kt = kit.lathe(bm, [(0.022, zt - 0.40), (0.03, zt - 0.36)], 6, bottom_point=(0, 0, zt - 0.44))
    kit.paint(bm, [f for band in kg for f in band], "gold_light")
    kit.paint(bm, [bottom, kt], "gold")

    zg = Z_GUARD
    # дужка-защита кисти: от нижнего плеча крестовины широкой дугой к навершию, на конце завиток
    bow = [(-0.30, zg - 0.02), (-0.42, zg - 0.12), (-0.50, zg - 0.32), (-0.50, zg - 0.58),
           (-0.44, zg - 0.84), (-0.33, zg - 1.03)]
    tail = spiral(-0.22, zg - 1.06, 0.11, 0.035, 165, 400, 9)[1:]
    pts = bow + tail
    n = len(pts)
    ribbon(bm, pts, 0.05, 0.022, scales=[1.0 if k < len(bow) else 1.0 - 0.5 * (k - len(bow)) / (n - len(bow)) for k in range(n)])
    # тонкая внутренняя лента дужки (двойная линия на концепте)
    inner = [(-0.22, zg - 0.04), (-0.33, zg - 0.16), (-0.38, zg - 0.38), (-0.36, zg - 0.6), (-0.26, zg - 0.84), (-0.12, zg - 0.98)]
    ribbon(bm, inner, 0.022, 0.016, rim="steel_mid", face="steel_light")
    # боковые кольца-ленты гарды: дуга от верхнего плеча к нижнему, выгнута к рукояти, обходит рукоять по ±Y
    m = 9
    for side in (1, -1):
        pts, ys = [], []
        for i in range(m + 1):
            k = i / m
            x = 0.42 - 0.80 * k
            pts.append((x, zg - 0.03 - 0.24 * math.sin(math.pi * k)))
            ys.append(side * 0.10 * math.sin(math.pi * k))
        ribbon(bm, pts, 0.03, 0.018, ys=ys, scales=[0.8 + 0.2 * math.sin(math.pi * i / m) for i in range(m + 1)])
    return kit.finish(bm, "Pommel", mat, smooth_angle=20.0)


# Молнии: ломаные (x, z от оси крестовины) верхней стороны; нижние — зеркально по X с другим рисунком.
BOLTS_UP = [
    [(0.07, 0.34), (0.15, 0.40), (0.11, 0.43), (0.22, 0.52), (0.19, 0.54), (0.29, 0.61)],
    [(0.065, 0.50), (0.11, 0.56), (0.085, 0.585), (0.15, 0.66)],
    [(0.10, 0.36), (0.20, 0.37), (0.18, 0.40), (0.30, 0.41)],
    [(0.24, 0.30), (0.29, 0.34), (0.27, 0.36), (0.32, 0.38)],  # отлетевшая искра
]
BOLTS_DOWN = [
    [(0.07, 0.36), (0.16, 0.39), (0.13, 0.44), (0.25, 0.47), (0.22, 0.51), (0.31, 0.55)],
    [(0.065, 0.52), (0.12, 0.55), (0.10, 0.59), (0.17, 0.63)],
    [(0.11, 0.34), (0.19, 0.32), (0.18, 0.35), (0.28, 0.34)],
    [(0.23, 0.58), (0.27, 0.62), (0.25, 0.64), (0.30, 0.67)],
]


def make_glow(mat):
    """Маленькие молнии у основания клинка — плоские зигзаги в плоскости клинка, сужаются к концу."""
    bm = kit.new_bm()
    for sign, bolts in ((1, BOLTS_UP), (-1, BOLTS_DOWN)):
        for bolt in bolts:
            pts = [(sign * x, Z_GUARD + z) for x, z in bolt]
            n = len(pts)
            ribbon(bm, pts, 0.016, 0.01, scales=[1.0 - 0.7 * k / (n - 1) for k in range(n)],
                   rim="neon_gold", face="neon_gold")
    return kit.finish(bm, "Glow", kit.GLOW_MAT, smooth_angle=10.0)


if __name__ == "__main__":
    kit.run("rapier_swept", "Rapier_Swept", [make_blade, make_glow, make_guard, make_grip, make_pommel])
