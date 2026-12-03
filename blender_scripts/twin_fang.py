"""
«Парные клыки» (Tier 2, Rare) — low-poly на палитре WeaponPalette.png. ТЗ: docs/оружие_3d_тз.md, предмет №8.

Запуск:  blender -b --factory-startup --python blender_scripts/twin_fang.py  [-- --out <папка> --no-render]
Только в фоне (начинает с read_factory_settings).

Пишет две модели: twin_fang.fbx (правый клык) и twin_fang_mirror.fbx (левый — зеркальная копия по X).
Детали (оси и хват — как у всех мечей, weapon_kit.py):
  Blade  — клинок-коготь: изгиб к кромке (вогнутая режущая кромка по +X), обух по −X с пилой зубьев,
           сечение 7 вершин;
  Glow   — инкрустация «языками пламени» на обеих плоскостях (в Roblox — Neon, цвет Look.GlowColor);
  Guard  — полумесяц с рогами, загнутыми вниз к рукояти; верх золотой;
  Grip   — красная обмотка спиралью;
  Pommel — золотая обойма и кольцо (отверстие видно сбоку).
"""

import math
import os
import sys

from mathutils import Vector

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import weapon_kit as kit  # noqa: E402

GRIP_LEN = 0.55
GRIP_R = (0.064, 0.057)
GRIP_BANDS = 10

Z_GUARD = GRIP_LEN / 2 + 0.05
BLADE_BASE = Z_GUARD + 0.02
BLADE_LEN = 1.6
BEND = 0.34  # смещение кончика к кромке (+X)
# (доля длины, ширина к обуху, ширина к кромке)
PROFILE = [(0.0, 0.060, 0.060), (0.2, 0.070, 0.090), (0.45, 0.075, 0.125), (0.65, 0.068, 0.115),
           (0.82, 0.050, 0.075), (0.93, 0.030, 0.036)]
T = (0.034, 0.020)  # полутолщина у основания и у кончика
EDGE_CH, BACK_CH = 0.040, 0.022
TEETH = (0.26, 0.74, 6, 0.034)  # зона пилы (от, до), число зубьев, высота
INLAY_R = 0.014

C = kit.C


def lerp_profile(s):
    for (s0, b0, e0), (s1, b1, e1) in zip(PROFILE, PROFILE[1:]):
        if s <= s1:
            k = (s - s0) / (s1 - s0)
            return b0 + (b1 - b0) * k, e0 + (e1 - e0) * k
    return PROFILE[-1][1], PROFILE[-1][2]


def center(s):
    return Vector((BEND * s ** 2.5, 0, BLADE_BASE + BLADE_LEN * s))


def frame(s):
    """Нормаль в плоскости клинка (перпендикуляр к средней линии, в сторону кромки +X)."""
    a, b = center(max(s - 0.01, 0)), center(min(s + 0.01, 1))
    t = (b - a).normalized()
    return Vector((t.z, 0, -t.x))


def thickness(s):
    return T[0] + (T[1] - T[0]) * s


def tooth(s):
    """Пилообразный зуб на обухе: растёт к своей вершине и резко обрывается (зубья смотрят к кончику)."""
    a, b, n, hgt = TEETH
    if not a <= s <= b:
        return 0.0
    d = (b - a) / n
    k = ((s - a) % d) / d
    return hgt * k / 0.75 if k <= 0.75 else hgt * max(0.0, 1 - (k - 0.75) / 0.07)


def make_blade(mat):
    bm = kit.new_bm()
    ss = {0.0, 0.1, 0.2, 0.33, 0.45, 0.55, 0.65, 0.74, 0.82, 0.88, 0.93}
    a, b, n, _ = TEETH
    d = (b - a) / n
    for j in range(n):
        s0 = a + j * d
        ss |= {s0, s0 + 0.75 * d, s0 + 0.82 * d}
    rings, s_list = [], sorted(ss)
    for s in s_list:
        wb, we = lerp_profile(s)
        wb += tooth(s)
        h = thickness(s)
        sec = [(we, 0), (we - EDGE_CH, h * 0.55), (-wb + BACK_CH, h), (-wb, h * 0.5),
               (-wb, -h * 0.5), (-wb + BACK_CH, -h), (we - EDGE_CH, -h * 0.55)]
        c, nrm = center(s), frame(s)
        rings.append([tuple(c + nrm * x + Vector((0, y, 0))) for x, y in sec])
    tip = center(1.0) + frame(1.0) * 0.01
    grid, bottom, _ = kit.loft(bm, rings, top_point=tuple(tip))
    cells = {0: "steel_edge", 6: "steel_edge", 1: "steel_shadow", 5: "steel_fuller",
             2: "steel_light", 4: "steel_mid", 3: "steel_dark"}
    for band in grid:
        for i, f in enumerate(band):
            kit.paint(bm, [f], cells[i])
    kit.paint(bm, [bottom], "steel_dark")

    return kit.finish(bm, "Blade", mat, smooth_angle=8.0)


def make_glow(mat):
    """Инкрустация — отдельная деталь Glow (в Roblox — Neon, светится)."""
    bm = kit.new_bm()
    # золотая инкрустация: жила вдоль клинка + «языки» к кромке и к обуху (по центру плоскости)
    def flat_mid(s):
        wb, we = lerp_profile(s)
        return ((we - EDGE_CH) + (-wb + BACK_CH)) / 2

    paths = [
        [(s, 0.0) for s in (0.06, 0.16, 0.28, 0.40, 0.52, 0.60)],
        [(0.20, 0.0), (0.30, 0.03), (0.38, 0.055), (0.44, 0.05)],
        [(0.34, 0.0), (0.42, -0.02), (0.50, -0.025)],
        [(0.10, 0.0), (0.16, 0.025), (0.22, 0.032)],
    ]
    for side in (1, -1):
        for path in paths:
            pts = []
            for s, off in path:
                c, nrm = center(s), frame(s)
                p = c + nrm * (flat_mid(s) + off)
                p.y = side * (thickness(s) + INLAY_R * 0.5)
                pts.append(tuple(p))
            g, c0, c1 = kit.tube(bm, pts, INLAY_R, 4)
            kit.paint(bm, [f for band in g for f in band] + [c0, c1], "neon_gold")
    return kit.finish(bm, "Glow", kit.GLOW_MAT, smooth_angle=8.0)


def make_guard(mat):
    bm = kit.new_bm()
    dy, dz = 0.06, 0.045
    yz = [(dy, -dz * 0.4), (dy, dz * 0.4), (0.0, dz), (-dy, dz * 0.4), (-dy, -dz * 0.4), (0.0, -dz)]
    half = 0.26
    xs = [-1, -0.75, -0.4, 0, 0.4, 0.75, 1]
    path = [(x * half, Z_GUARD - 0.15 * abs(x) ** 2.2) for x in xs]
    rings = kit.sweep_x(yz, path, [0.18, 0.6, 0.95, 1.15, 0.95, 0.6, 0.18])
    grid, c0, c1 = kit.loft(bm, rings)
    for band in grid:
        for i, f in enumerate(band):
            kit.paint(bm, [f], "gold" if i in (1, 2) else ("steel_mid" if i in (0, 3) else "steel_dark"))
    kit.paint(bm, [c0, c1], "steel_dark")
    # обойма верха рукояти
    caps, sides = kit.cyl(bm, 0.075, 0.06, 8, (0, 0, GRIP_LEN / 2 + 0.02))
    kit.paint(bm, sides, "gold")
    kit.paint(bm, caps, "gold_shadow")
    return kit.finish(bm, "Guard", mat)


def make_grip(mat):
    bm = kit.new_bm()
    rings = []
    for k in range(GRIP_BANDS + 1):
        z = -GRIP_LEN / 2 + GRIP_LEN * k / GRIP_BANDS
        r = GRIP_R[1] if k in (0, GRIP_BANDS) else GRIP_R[k % 2]
        rings.append(kit.ring(r, z, 8, phase=k * math.pi / 8))
    grid, c0, c1 = kit.loft(bm, rings)
    for k, band in enumerate(grid):
        kit.paint(bm, band, "red" if k % 2 == 0 else "red_shadow")
    kit.paint(bm, [c0, c1], "red_shadow")
    return kit.finish(bm, "Grip", mat)


def make_pommel(mat):
    bm = kit.new_bm()
    zt = -GRIP_LEN / 2 + 0.02
    caps, sides = kit.cyl(bm, 0.072, 0.07, 8, (0, 0, zt - 0.035))
    kit.paint(bm, sides, "gold")
    kit.paint(bm, caps, "gold_shadow")
    # кольцо: тор в плоскости XZ
    R, r = 0.075, 0.022
    zl = zt - 0.07 - R + 0.012
    minor = [(R + r * math.cos(a), r * math.sin(a)) for a in (i * math.pi / 2 + math.pi / 4 for i in range(4))]
    before = set(bm.faces)
    kit.revolve(bm, minor, 10, phase=math.pi / 10)
    loop = [f for f in bm.faces if f not in before]
    verts = list({v for f in loop for v in f.verts})
    kit.bmesh.ops.rotate(bm, verts=verts, cent=(0, 0, 0), matrix=kit.Matrix.Rotation(math.radians(90), 3, "X"))
    kit.move(loop, (0, 0, zl))
    for f in loop:
        f.normal_update()
    kit.paint(bm, loop, "gold")
    kit.paint(bm, [f for f in loop if f.normal.z < -0.3], "gold_shadow")
    return kit.finish(bm, "Pommel", mat)


if __name__ == "__main__":
    kit.run("twin_fang", "Twin_Fang", [make_blade, make_glow, make_guard, make_grip, make_pommel], mirror=True)
