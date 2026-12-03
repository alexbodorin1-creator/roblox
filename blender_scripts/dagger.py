"""
«Кинжал» (Tier 1, Common) — low-poly на палитре WeaponPalette.png. ТЗ: docs/оружие_3d_тз.md, предмет №2.

Запуск:  blender -b --factory-startup --python blender_scripts/dagger.py  [-- --out <папка> --no-render]
Только в фоне (начинает с read_factory_settings).

Детали:
  Blade  — листовидный клинок, ромбическое сечение с фасками кромки, ребро по центру, острый кончик;
  Guard  — гарда-дуга (концы загнуты к клинку), шестигранное сечение, концы сужены;
  Grip   — 8 граней, обмотка ремнём (спираль двух оттенков кожи);
  Pommel — навершие-капля на шейке.
Оси и точка хвата — как у всех мечей (weapon_kit.py).
"""

import math
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import weapon_kit as kit  # noqa: E402

GRIP_LEN = 0.50
GRIP_R = (0.062, 0.055)
GRIP_BANDS = 8

GUARD_HALF = 0.34  # половина длины дуги по X
GUARD_RISE = 0.07  # концы поднимаются к клинку
GUARD_HY = 0.055  # полутолщина (Y)
GUARD_HZ = 0.045  # полувысота (Z)
Z_GUARD = GRIP_LEN / 2 + GUARD_HZ

BLADE_BASE = Z_GUARD + GUARD_HZ * 0.4
BLADE_LEN = 1.55
BLADE_T = 0.045  # полутолщина по ребру
EDGE_CH = 0.035
# листовидный силуэт: (доля длины, полуширина)
PROFILE = [(0.0, 0.105), (0.18, 0.125), (0.40, 0.128), (0.62, 0.110), (0.80, 0.078), (0.92, 0.042)]

POMMEL = [(0.040, 0.0), (0.050, -0.04), (0.082, -0.08), (0.086, -0.12), (0.060, -0.17), (0.026, -0.20)]
POMMEL_TIP = -0.215

C = kit.C


def make_blade(mat):
    bm = kit.new_bm()
    rings = []
    for s, hw in PROFILE:
        t = BLADE_T * (1 - 0.45 * s)
        ch = min(EDGE_CH, hw * 0.4)
        h = t * 0.45  # толщина у фаски
        sec = [(-hw, 0), (-hw + ch, h), (0, t), (hw - ch, h), (hw, 0), (hw - ch, -h), (0, -t), (-hw + ch, -h)]
        rings.append([(x, y, BLADE_BASE + s * BLADE_LEN) for x, y in sec])
    grid, bottom, _ = kit.loft(bm, rings, top_point=(0, 0, BLADE_BASE + BLADE_LEN))
    # грань i: 0,3,4,7 — фаски кромки; 1,6 — левая плоскость; 2,5 — правая
    for band in grid:
        for i, f in enumerate(band):
            cell = "steel_edge" if i in (0, 3, 4, 7) else ("steel_light" if i in (1, 6) else "steel_mid")
            kit.paint(bm, [f], cell)
    kit.paint(bm, [bottom], "steel_shadow")
    return kit.finish(bm, "Blade", mat)


def make_guard(mat):
    bm = kit.new_bm()
    dy, dz = GUARD_HY, GUARD_HZ
    # шестигранное сечение (y, z); грань i между вершинами i и i+1:
    # 0 — бок +Y, 1/2 — скаты верха (к клинку), 3 — бок −Y, 4/5 — скаты низа
    yz = [(dy, -dz * 0.4), (dy, dz * 0.4), (0.0, dz), (-dy, dz * 0.4), (-dy, -dz * 0.4), (0.0, -dz)]
    xs = [-1, -0.8, -0.45, 0, 0.45, 0.8, 1]
    path = [(x * GUARD_HALF, Z_GUARD + GUARD_RISE * x * x) for x in xs]
    scales = [0.55, 0.85, 1, 1.12, 1, 0.85, 0.55]
    rings = kit.sweep_x(yz, path, scales)
    grid, cap0, cap1 = kit.loft(bm, rings)
    last = len(grid) - 1
    for k, band in enumerate(grid):
        for i, f in enumerate(band):
            if i in (1, 2):  # верх — светлее
                cell = "iron"
            elif i in (0, 3):  # бока
                cell = "iron_old" if k not in (0, last) else "rivet"
            else:  # низ — в тени
                cell = "rivet"
            kit.paint(bm, [f], cell)
    kit.paint(bm, [cap0, cap1], "rivet")
    return kit.finish(bm, "Guard", mat)


def make_grip(mat):
    bm = kit.new_bm()
    rings = []
    for k in range(GRIP_BANDS + 1):
        z = -GRIP_LEN / 2 + GRIP_LEN * k / GRIP_BANDS
        r = GRIP_R[1] if k in (0, GRIP_BANDS) else GRIP_R[k % 2]
        rings.append(kit.ring(r, z, 8, phase=k * math.pi / 8))
    grid, cap0, cap1 = kit.loft(bm, rings)
    for k, band in enumerate(grid):
        kit.paint(bm, band, "leather" if k % 2 == 0 else "leather_dark")
    kit.paint(bm, [cap0, cap1], "leather_dark")
    return kit.finish(bm, "Grip", mat)


def make_pommel(mat):
    bm = kit.new_bm()
    z0 = -GRIP_LEN / 2 + 0.02  # шейка заходит в рукоять
    prof = [(r, z0 + z) for r, z in reversed(POMMEL)]  # снизу вверх
    grid, _, top = kit.lathe(bm, prof, 8, bottom_point=(0, 0, z0 + POMMEL_TIP))
    for k, band in enumerate(grid):
        for i, f in enumerate(band):
            kit.paint(bm, [f], "iron" if i % 2 == 0 else "iron_old")
    kit.paint(bm, [top], "iron_old")
    return kit.finish(bm, "Pommel", mat)


if __name__ == "__main__":
    kit.run("dagger", "Dagger", [make_blade, make_guard, make_grip, make_pommel])
