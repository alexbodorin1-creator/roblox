"""
«Золочёный двуручник» (Tier 2, Rare) — low-poly на палитре WeaponPalette.png. ТЗ: docs/оружие_3d_тз.md, предмет №6.

Запуск:  blender -b --factory-startup --python blender_scripts/greatsword_gilded.py  [-- --out <папка> --no-render]
Только в фоне (начинает с read_factory_settings).

Детали (оси и хват — как у всех мечей, weapon_kit.py):
  Blade  — широкий клинок: плоская грань + широкие фаски кромки, гранёное «готическое» остриё;
  Glow   — филигрань: выпуклые светящиеся полосы (kit.tube) на обеих плоскостях — жила, стрельчатые арки, завитки;
           в Roblox — Material Neon, цвет Look.GlowColor;
  Guard  — бронзовая гарда-«корона»: центральный гранёный блок с пиком на клинок, массивные плечи с поднятыми концами;
           золотая обойма верха рукояти;
  Grip   — длинная (двуручная) рукоять, красная обмотка спиралью;
  Pommel — золотая обойма, гранёное золотое навершие, стальной шар, золотой шип.
"""

import math
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import weapon_kit as kit  # noqa: E402

GRIP_LEN = 1.00
GRIP_R = (0.082, 0.073)
GRIP_BANDS = 14

Z_GUARD = GRIP_LEN / 2 + 0.05  # низ гарды (над обоймой)
GUARD_H = 0.26
BLADE_BASE = Z_GUARD + 0.12

BLADE_LEN = 3.6
HW = (0.36, 0.32)  # полуширина у основания и перед остриём
TIP_LEN = 0.62
EDGE_CH = 0.075  # ширина фаски кромки
T_FLAT = 0.055  # полутолщина плоскости
FIL_R = 0.024  # «радиус» полосы филиграни
FIL_SIDES = 4

C = kit.C


# ---------------------------------------------------------------------------
# Клинок + филигрань
# ---------------------------------------------------------------------------


def blade_section(hw, t, ch):
    """6 вершин: 0/2/3/5 — фаски кромки, 1/4 — плоскости."""
    return [(-hw, 0), (-hw + ch, t), (hw - ch, t), (hw, 0), (hw - ch, -t), (-hw + ch, -t)]


def filigree_paths():
    """Полилинии (x, z от основания клинка) одной стороны; зеркальные по X добавляются ниже."""
    L = BLADE_LEN - TIP_LEN
    center = [[(0.0, 0.18), (0.0, L - 0.25)]]
    half = [
        # нижняя стрельчатая арка
        [(0.0, 0.18), (0.10, 0.30), (0.15, 0.52), (0.13, 0.80), (0.0, 1.05)],
        # завиток над аркой
        [(0.0, 1.15), (0.10, 1.28), (0.14, 1.45), (0.09, 1.55), (0.05, 1.47), (0.08, 1.40)],
        # «листья» у середины
        [(0.0, 1.75), (0.09, 1.86), (0.11, 2.02), (0.0, 2.12)],
        # верхняя малая арка
        [(0.0, L - 0.70), (0.07, L - 0.55), (0.07, L - 0.38), (0.0, L - 0.25)],
    ]
    out = list(center)
    for path in half:
        out.append(path)
        out.append([(-x, z) for x, z in path])
    return out


def make_blade(mat):
    bm = kit.new_bm()
    body = BLADE_LEN - TIP_LEN
    rings = []
    for a in (0.0, 0.25, 0.5, 0.75, 1.0):
        hw = HW[0] + (HW[1] - HW[0]) * a
        rings.append([(x, y, BLADE_BASE + body * a) for x, y in blade_section(hw, T_FLAT, EDGE_CH)])
    # «готическое» остриё: два кольца сужения, затем кончик
    for frac, k in ((0.45, 0.62), (0.8, 0.26)):
        hw = HW[1] * k
        rings.append([(x, y, BLADE_BASE + body + TIP_LEN * frac)
                      for x, y in blade_section(hw, T_FLAT * (0.55 + 0.45 * k), EDGE_CH * (0.4 + 0.6 * k))])
    grid, bottom, _ = kit.loft(bm, rings, top_point=(0, 0, BLADE_BASE + BLADE_LEN))
    for band in grid:
        for i, f in enumerate(band):
            kit.paint(bm, [f], "steel_mid" if i in (1, 4) else ("steel_light" if i in (0, 2) else "steel_edge"))
    kit.paint(bm, [bottom], "steel_dark")

    return kit.finish(bm, "Blade", mat, smooth_angle=10.0)


def make_glow(mat):
    """Филигрань — отдельная деталь Glow (в Roblox — Neon, светится): квадратные трубки поверх обеих плоскостей."""
    bm = kit.new_bm()
    for side in (1, -1):
        y = side * (T_FLAT + FIL_R * 0.55)
        for path in filigree_paths():
            pts = [(x, y, BLADE_BASE + z) for x, z in path]
            g, c0, c1 = kit.tube(bm, pts, FIL_R, FIL_SIDES)
            kit.paint(bm, [f for band in g for f in band] + [c0, c1], "neon_gold")
    return kit.finish(bm, "Glow", kit.GLOW_MAT, smooth_angle=10.0)


# ---------------------------------------------------------------------------
# Гарда
# ---------------------------------------------------------------------------


def chamfer_rect(hx, hy, c):
    return [(hx, -hy + c), (hx, hy - c), (hx - c, hy), (-hx + c, hy), (-hx, hy - c), (-hx, -hy + c), (-hx + c, -hy), (hx - c, -hy)]


def make_guard(mat):
    bm = kit.new_bm()
    # центральный блок с пиком, заходящим на клинок
    z0 = Z_GUARD
    levels = [(0.0, 0.21, 0.15), (0.16, 0.24, 0.17), (0.30, 0.16, 0.13), (0.44, 0.07, 0.09)]
    rings = [[(x, y, z0 + dz) for x, y in chamfer_rect(hx, hy, min(hx, hy) * 0.35)] for dz, hx, hy in levels]
    grid, bottom, _ = kit.loft(bm, rings, top_point=(0, 0, z0 + 0.56))
    for k, band in enumerate(grid):
        for i, f in enumerate(band):
            kit.paint(bm, [f], "bronze" if i in (0, 4) else ("bronze_shadow" if i % 2 else "brass"))
    kit.paint(bm, [bottom], "bronze_shadow")

    # плечи гарды: брус вдоль X, концы расширяются и поднимаются к клинку
    yz = [(0.11, -0.07), (0.11, 0.05), (0.06, 0.10), (-0.06, 0.10), (-0.11, 0.05), (-0.11, -0.07), (-0.06, -0.10), (0.06, -0.10)]
    for side in (1, -1):
        path = [(side * x, z0 + 0.10 + dz) for x, dz in ((0.12, 0.0), (0.45, 0.0), (0.66, 0.05), (0.76, 0.13))]
        rings = kit.sweep_x(yz, path, [0.95, 1.0, 1.15, 1.05])
        grid, c0, c1 = kit.loft(bm, rings)
        for k, band in enumerate(grid):
            for i, f in enumerate(band):
                kit.paint(bm, [f], "brass" if i in (1, 2, 3) else ("bronze_shadow" if i in (5, 6, 7) else "bronze"))
        kit.paint(bm, [c0, c1], "bronze_shadow")

    # золотая обойма верха рукояти
    caps, sides = kit.cyl(bm, 0.098, 0.08, 10, (0, 0, GRIP_LEN / 2 + 0.03), bevel=0.01)
    kit.paint(bm, sides, "gold")
    kit.paint(bm, caps, "gold_shadow")
    return kit.finish(bm, "Guard", mat)


# ---------------------------------------------------------------------------
# Рукоять, навершие
# ---------------------------------------------------------------------------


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
    caps, sides = kit.cyl(bm, 0.095, 0.07, 10, (0, 0, zt - 0.035), bevel=0.01)
    kit.paint(bm, sides, "gold")
    kit.paint(bm, caps, "gold_shadow")
    # гранёное навершие (8 граней, кромки острые)
    z = zt - 0.07
    prof = [(0.09, z - 0.21), (0.165, z - 0.13), (0.17, z - 0.05), (0.10, z)]
    grid, bottom, top = kit.lathe(bm, prof, 8)
    for k, band in enumerate(grid):
        for i, f in enumerate(band):
            kit.paint(bm, [f], "gold_light" if (k == 1 and i % 2 == 0) else ("gold" if k != 0 else "gold_shadow"))
    kit.paint(bm, [bottom, top], "gold_shadow")
    # стальной шар и шип
    zc = z - 0.21 - 0.09
    prof = [(0.11 * math.sin(a), zc - 0.11 * math.cos(a)) for a in (math.pi * i / 6 for i in range(1, 6))]
    grid, _, _ = kit.lathe(bm, prof, 8, bottom_point=(0, 0, zc - 0.11), top_point=(0, 0, zc + 0.11))
    for band in grid:
        kit.paint(bm, band, "steel_light")
    grid, c0, c1 = kit.lathe(bm, [(0.02, zc - 0.17), (0.04, zc - 0.09)], 6)
    kit.paint(bm, [f for band in grid for f in band] + [c0, c1], "gold")
    return kit.finish(bm, "Pommel", mat)


if __name__ == "__main__":
    kit.run("greatsword_gilded", "Greatsword_Gilded", [make_blade, make_glow, make_guard, make_grip, make_pommel])
