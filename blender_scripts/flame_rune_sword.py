"""
«Пылающий рунный меч» (Tier 3, Epic) — low-poly на палитре WeaponPalette.png. ТЗ: docs/оружие_3d_тз.md, предмет №10.

Запуск:  blender -b --factory-startup --python blender_scripts/flame_rune_sword.py  [-- --out <папка> --no-render]
Только в фоне (начинает с read_factory_settings).

Детали (оси и хват — как у всех мечей, weapon_kit.py; плоскость клинка XZ):
  Blade  — широкий клинок тёмного металла (строка 5 палитры): плоскость + фаски, «готическое» остриё;
  Glow   — огненные кромки (зубцы-«языки пламени», направленные к острию) и руны по центру обеих плоскостей.
           В Roblox — Material Neon, цвет Look.GlowColor (красный); пламя — частицы (Look.Vfx = Weapons.Vfx.Flame);
  Guard  — рогатая гарда: гранёный центр, плечи загнуты к клинку, красные камни с обеих сторон;
  Grip   — длинная (двуручная) рукоять, тёмная кожа спиралью, тёмные кольца;
  Pommel — тёмный шип с красным поясом.
"""

import math
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import weapon_kit as kit  # noqa: E402

GRIP_LEN = 0.95
GRIP_R = (0.078, 0.07)
GRIP_BANDS = 12

Z_GUARD = GRIP_LEN / 2 + 0.05  # низ гарды
BLADE_BASE = Z_GUARD + 0.14

BLADE_LEN = 3.8
TIP_LEN = 0.7
HW = (0.27, 0.22)  # полуширина у основания и перед остриём
T_FLAT = 0.05  # полутолщина плоскости
EDGE_CH = 0.07  # ширина фаски кромки

FLAME_STEP = 0.3  # шаг «языков» кромки
FLAME = (0.025, 0.085)  # вылет кромки: у основания языка, у его вершины


# ---------------------------------------------------------------------------
# Клинок
# ---------------------------------------------------------------------------

BODY = BLADE_LEN - TIP_LEN
TIP_RINGS = ((0.45, 0.62), (0.8, 0.26))  # (доля острия, доля ширины)


def half_width(z):
    """Полуширина клинка на высоте z от основания (кусочно-линейно, как кольца лофта)."""
    if z <= BODY:
        return HW[0] + (HW[1] - HW[0]) * z / BODY
    pts = [(BODY, HW[1])] + [(BODY + TIP_LEN * f, HW[1] * k) for f, k in TIP_RINGS] + [(BLADE_LEN, 0.0)]
    for (z0, w0), (z1, w1) in zip(pts, pts[1:]):
        if z <= z1:
            return w0 + (w1 - w0) * (z - z0) / (z1 - z0)
    return 0.0


def section(hw, t, ch):
    return [(-hw, 0), (-hw + ch, t), (hw - ch, t), (hw, 0), (hw - ch, -t), (-hw + ch, -t)]


def make_blade(mat):
    bm = kit.new_bm()
    rings = []
    for a in (0.0, 0.25, 0.5, 0.75, 1.0):
        z = BODY * a
        rings.append([(x, y, BLADE_BASE + z) for x, y in section(half_width(z), T_FLAT, EDGE_CH)])
    for f, k in TIP_RINGS:
        z = BODY + TIP_LEN * f
        rings.append([(x, y, BLADE_BASE + z) for x, y in section(half_width(z), T_FLAT * (0.55 + 0.45 * k), EDGE_CH * (0.4 + 0.6 * k))])
    grid, bottom, _ = kit.loft(bm, rings, top_point=(0, 0, BLADE_BASE + BLADE_LEN))
    for band in grid:
        for i, f in enumerate(band):
            # плоскости — тёмный металл, верхняя фаска светлее (свет сверху), нижняя темнее
            kit.paint(bm, [f], "dark_2" if i in (1, 4) else ("dark_edge" if i in (0, 2) else "dark_1"))
    kit.paint(bm, [bottom], "dark_3")
    return kit.finish(bm, "Blade", mat, smooth_angle=10.0)


# ---------------------------------------------------------------------------
# Свечение: огненные кромки + руны
# ---------------------------------------------------------------------------

# Руны: полилинии в квадрате [-1, 1]² (x — поперёк клинка, z — вдоль). Свой алфавит, не копия реальных.
GLYPHS = [
    [[(0, -1), (0, 1)], [(0, 0.45), (0.75, 1)], [(0, -0.1), (0.75, 0.45)]],
    [[(0, 1), (0.7, 0), (0, -1), (-0.7, 0), (0, 1)], [(0, 0.35), (0, -0.35)]],
    [[(0, -1), (0, 1)], [(-0.75, 0.35), (0, 1), (0.75, 0.35)], [(-0.5, -0.5), (0.5, -0.5)]],
    [[(-0.7, -1), (0.7, 1)], [(0.7, -1), (-0.7, 1)], [(-0.7, 0), (0.7, 0)]],
    [[(-0.6, -1), (-0.6, 1)], [(0.6, -1), (0.6, 1)], [(-0.6, 0.45), (0.6, -0.25)]],
    [[(0, -1), (0, 0.2)], [(-0.75, 1), (0, 0.2), (0.75, 1)]],
]
GLYPH_SIZE = (0.085, 0.13)
GLYPH_Z0, GLYPH_STEP = 0.42, 0.44


def flame_edge(bm, side):
    """Кромка-пламя одной стороны: треугольное сечение (у клинка толще, наружу — в ноль), зубцы к острию."""
    zs = []
    z = 0.0
    while z + FLAME_STEP <= BODY + 1e-6:
        zs += [(z, FLAME[0]), (z + FLAME_STEP * 0.82, FLAME[1]), (z + FLAME_STEP * 0.9, FLAME[0])]
        z += FLAME_STEP
    zs.append((BODY, FLAME[0]))
    for f, _ in TIP_RINGS:
        zs.append((BODY + TIP_LEN * f, FLAME[0] * 0.8))
    zs.append((BLADE_LEN - 0.04, 0.012))
    rings = []
    for z, ext in zs:
        hw = half_width(z)
        ti = 0.016 if z < BODY else 0.012
        rings.append([(side * (hw - 0.012), ti, BLADE_BASE + z), (side * (hw + ext), 0.0, BLADE_BASE + z),
                      (side * (hw - 0.012), -ti, BLADE_BASE + z)])
    grid, c0, c1 = kit.loft(bm, rings, top_point=(0, 0, BLADE_BASE + BLADE_LEN + 0.06))
    kit.paint(bm, [f for band in grid for f in band] + [c0], "neon_red")


def make_glow(mat):
    bm = kit.new_bm()
    for side in (1, -1):
        flame_edge(bm, side)
    sx, sz = GLYPH_SIZE
    for face in (1, -1):
        y = face * (T_FLAT + 0.008)
        for n, glyph in enumerate(GLYPHS):
            zc = BLADE_BASE + GLYPH_Z0 + GLYPH_STEP * n
            for stroke in glyph:
                pts = [(face * x * sx, zc + z * sz) for x, z in stroke]  # с обратной стороны — зеркально
                kit.ribbon(bm, pts, 0.013, 0.008, ys=[y] * len(pts), rect=True, rim="neon_red", face="neon_red")
    return kit.finish(bm, "Glow", kit.GLOW_MAT, smooth_angle=10.0)


# ---------------------------------------------------------------------------
# Гарда, рукоять, навершие
# ---------------------------------------------------------------------------


def chamfer_rect(hx, hy, c):
    return [(hx, -hy + c), (hx, hy - c), (hx - c, hy), (-hx + c, hy), (-hx, hy - c), (-hx, -hy + c), (-hx + c, -hy), (hx - c, -hy)]


def gem(bm, center, r, axis_y):
    """Гранёный камень-«ромб» (6 граней), остриями по ±Y (если axis_y) — вставка в гарду/навершие."""
    before = set(bm.faces)
    grid, _, _ = kit.lathe(bm, [(r, 0.0)], 6, bottom_point=(0, 0, -r * 0.8), top_point=(0, 0, r * 0.8))
    new = [f for f in bm.faces if f not in before]
    verts = list({v for f in new for v in f.verts})
    if axis_y:
        kit.bmesh.ops.rotate(bm, verts=verts, cent=(0, 0, 0), matrix=kit.Matrix.Rotation(math.radians(90), 3, "X"))
    kit.move(new, center)
    for k, band in enumerate(grid):
        for i, f in enumerate(band):
            kit.paint(bm, [f], "red" if (i + k) % 2 == 0 else "red_shadow")


def make_guard(mat):
    bm = kit.new_bm()
    z0 = Z_GUARD
    # гранёный центр с пиком на клинок
    levels = [(0.0, 0.2, 0.13), (0.12, 0.24, 0.15), (0.24, 0.17, 0.12)]
    rings = [[(x, y, z0 + dz) for x, y in chamfer_rect(hx, hy, min(hx, hy) * 0.4)] for dz, hx, hy in levels]
    grid, bottom, _ = kit.loft(bm, rings, top_point=(0, 0, z0 + 0.4))
    for band in grid:
        for i, f in enumerate(band):
            kit.paint(bm, [f], "dark_1" if i in (1, 2, 3) else ("dark_3" if i in (5, 6, 7) else "dark_2"))
    kit.paint(bm, [bottom], "dark_3")
    # рогатые плечи: брус по X, концы загнуты к клинку и сужаются в острие
    yz = [(0.08, -0.06), (0.08, 0.05), (0.0, 0.09), (-0.08, 0.05), (-0.08, -0.06), (0.0, -0.09)]
    for side in (1, -1):
        path = [(side * x, z0 + 0.08 + dz) for x, dz in ((0.14, 0.0), (0.38, 0.02), (0.55, 0.09), (0.66, 0.22), (0.70, 0.36))]
        rings = kit.sweep_x(yz, path, [1.0, 1.0, 0.85, 0.6, 0.35])
        grid, c0, c1 = kit.loft(bm, rings, top_point=(side * 0.71, 0, z0 + 0.08 + 0.46))
        for band in grid:
            for i, f in enumerate(band):
                kit.paint(bm, [f], "dark_edge" if i in (1, 2) else ("dark_1" if i in (0, 3) else "dark_3"))
        kit.paint(bm, [c0], "dark_3")
    # красные камни в центре гарды — с обеих сторон
    for s in (1, -1):
        gem(bm, (0, s * 0.15, z0 + 0.13), 0.07, True)
    # обойма верха рукояти
    caps, sides = kit.cyl(bm, 0.095, 0.07, 8, (0, 0, GRIP_LEN / 2 + 0.025))
    kit.paint(bm, sides, "dark_1")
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
        kit.paint(bm, band, "leather_dark" if k % 2 == 0 else "cloth_black")
    kit.paint(bm, [c0, c1], "cloth_black")
    # тёмные кольца-скрепы на трети и двух третях
    for zc in (-GRIP_LEN / 6, GRIP_LEN / 6):
        caps, sides = kit.cyl(bm, GRIP_R[0] + 0.014, 0.05, 8, (0, 0, zc))
        kit.paint(bm, sides, "dark_1")
        kit.paint(bm, caps, "dark_3")
    return kit.finish(bm, "Grip", mat, smooth_angle=35.0)


def make_pommel(mat):
    bm = kit.new_bm()
    zt = -GRIP_LEN / 2
    caps, sides = kit.cyl(bm, 0.095, 0.06, 8, (0, 0, zt - 0.025))
    kit.paint(bm, sides, "dark_1")
    kit.paint(bm, caps, "dark_3")
    prof = [(0.07, zt - 0.36), (0.12, zt - 0.22), (0.11, zt - 0.12), (0.07, zt - 0.055)]
    grid, bottom, top = kit.lathe(bm, prof, 6, bottom_point=(0, 0, zt - 0.56))
    for k, band in enumerate(grid):
        for i, f in enumerate(band):
            kit.paint(bm, [f], "dark_edge" if i % 2 == 0 else "dark_2")
    kit.paint(bm, [top], "dark_3")
    # янтарный пояс на навершии
    caps, sides = kit.cyl(bm, 0.125, 0.045, 6, (0, 0, zt - 0.17))
    kit.paint(bm, sides, "red")
    kit.paint(bm, caps, "red_shadow")
    return kit.finish(bm, "Pommel", mat, smooth_angle=20.0)


if __name__ == "__main__":
    kit.run("flame_rune_sword", "Flame_Rune_Sword", [make_blade, make_glow, make_guard, make_grip, make_pommel])
