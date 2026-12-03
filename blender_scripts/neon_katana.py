"""
«Неоновая катана» (Tier 4, Legendary) — low-poly на палитре WeaponPalette.png. ТЗ: docs/оружие_3d_тз.md, предмет №15.

Запуск:  blender -b --factory-startup --python blender_scripts/neon_katana.py  [-- --out <папка> --no-render]
Только в фоне (начинает с read_factory_settings).

Геометрия — из katana.py (гранёный клинок, цуба с окнами, цука с самэгавой, касира со шнурками и бирками),
клинок длиннее; цвета перекрашены таблицей RECOLOR (тёмный металл, чёрная оплётка, фиолетовые ромбы).
  Glow  — розовая неоновая кромка-хамон по всей длине до острия + тонкая линия по синоги с обеих сторон
          (в Roblox — Material Neon, цвет Look.GlowColor);
  Glow2 — фиолетовые мини-молнии по всей длине клинка: ломаные разряды от кромки и от обуха наружу
          (в Roblox — Neon, цвет Look.Glow2Color, мерцание Vfx.Glow2Flicker).
"""

import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import katana as K  # noqa: E402
import weapon_kit as kit  # noqa: E402

K.BLADE_LEN = 3.4
K.SORI = 0.15

# Перекраска деталей katana.py: имя ячейки → новое имя.
RECOLOR = {
    "steel_edge": "dark_edge", "steel_light": "dark_1", "steel_mid": "dark_2", "steel_shadow": "dark_3",
    "steel_fuller": "dark_4", "steel_dark": "dark_3", "steel_black": "dark_black",
    "brass": "dark_violet", "gold": "dark_1", "gold_shadow": "dark_3",
    "cord": "cloth_black", "linen": "amethyst", "red_shadow": "amethyst_shadow",
    "wood_end": "dark_2", "wood_light": "dark_1", "red": "neon_pink",
}
NEON = "neon_pink"
BOLT = "neon_violet"

_paint = kit.paint


def recolored(make):
    def wrapped(mat):
        def paint(bm, faces, cell):
            _paint(bm, faces, RECOLOR.get(cell, cell) if isinstance(cell, str) else cell)
        kit.paint = paint
        try:
            return make(mat)
        finally:
            kit.paint = _paint
    return wrapped


def blade_rings(extra):
    """Те же сечения, что в K.make_blade: список (s, hw, t, shift) — для кромки и линии синоги."""
    body = K.BLADE_LEN - K.KISSAKI
    out = []
    for k in range(K.BLADE_RINGS + 1):
        s = body * k / K.BLADE_RINGS
        a = s / body
        out.append((s, K.HW[0] + (K.HW[1] - K.HW[0]) * a, K.T[0] + (K.T[1] - K.T[0]) * a, 0.0))
    if extra:
        for frac, wk, tk in ((0.5, 0.66, 0.72), (0.82, 0.36, 0.42)):
            s = body + K.KISSAKI * frac
            out.append((s, K.HW[1] * wk, K.T[1] * tk, -K.HW[1] * (1 - wk)))
    return out


def make_glow(mat):
    bm = kit.new_bm()
    z0 = K.BLADE_BASE - 0.02
    z_start = K.HABAKI_H + 0.03  # от верха хабаки
    # кромка-хамон: треугольник, накрывающий ребро и грани хамона (чуть выше поверхности)
    rings = []
    for s, hw, t, shift in blade_rings(True):
        if s < z_start:
            continue
        x = K.sori(s) + shift
        e = (hw + 0.006, 0.0)
        j = (hw * 0.5, t * 0.33 + 0.005)
        rings.append([(x + e[0], 0.0, z0 + s), (x + j[0], j[1], z0 + s), (x + j[0], -j[1], z0 + s)])
    tip = (K.sori(K.BLADE_LEN) - K.HW[1] * 0.97, 0, z0 + K.BLADE_LEN + 0.01)
    grid, c0, _ = kit.loft(bm, rings, top_point=tip)
    kit.paint(bm, [f for band in grid for f in band] + [c0], NEON)
    # линия синоги — тонкая трубка по ребру на обеих сторонах (до ёкотэ)
    for side in (1, -1):
        pts = []
        for s, hw, t, shift in blade_rings(False):
            if s < z_start:
                continue
            pts.append((K.sori(s) - hw * 0.32, side * (t + 0.004), z0 + s))
        g, a, b = kit.tube(bm, pts, 0.009, 4)
        kit.paint(bm, [f for band in g for f in band] + [a, b], NEON)
    return kit.finish(bm, "Glow", kit.GLOW_MAT, smooth_angle=6.0)


# Молнии: (s — доля длины клинка, сторона: 1 — от кромки, −1 — от обуха, ломаная (наружу, вверх) в долях)
BOLTS = [
    (0.10, 1, [(0, 0), (0.07, 0.05), (0.05, 0.08), (0.13, 0.14)]),
    (0.18, -1, [(0, 0), (0.06, 0.04), (0.04, 0.07), (0.11, 0.12)]),
    (0.30, 1, [(0, 0), (0.05, 0.06), (0.03, 0.09), (0.1, 0.13), (0.08, 0.15), (0.15, 0.2)]),
    (0.40, -1, [(0, 0), (0.07, 0.05), (0.05, 0.09), (0.12, 0.14)]),
    (0.50, 1, [(0, 0), (0.06, 0.04), (0.04, 0.08), (0.12, 0.12)]),
    (0.60, -1, [(0, 0), (0.05, 0.06), (0.03, 0.09), (0.11, 0.13), (0.09, 0.16), (0.15, 0.2)]),
    (0.70, 1, [(0, 0), (0.07, 0.05), (0.05, 0.08), (0.12, 0.13)]),
    (0.79, -1, [(0, 0), (0.06, 0.04), (0.04, 0.07), (0.1, 0.11)]),
    (0.86, 1, [(0, 0), (0.05, 0.05), (0.03, 0.08), (0.09, 0.12)]),
]


def make_glow2(mat):
    """Мини-молнии вдоль клинка (в плоскости клинка, наружу от кромки и обуха), сужаются к концу."""
    bm = kit.new_bm()
    z0 = K.BLADE_BASE - 0.02
    body = K.BLADE_LEN - K.KISSAKI
    for frac, side, path in BOLTS:
        s0 = body * frac
        a = s0 / body
        hw = K.HW[0] + (K.HW[1] - K.HW[0]) * a
        x0 = K.sori(s0) + side * (hw - 0.01)
        pts = []
        for dx, dz in path:
            s = s0 + dz * K.BLADE_LEN * 0.5
            pts.append((x0 + side * dx * 1.4 + (K.sori(s) - K.sori(s0)), z0 + s))
        n = len(pts)
        kit.ribbon(bm, pts, 0.012, 0.008, scales=[1.0 - 0.65 * k / (n - 1) for k in range(n)],
                   rim=BOLT, face=BOLT)
    return kit.finish(bm, "Glow2", kit.GLOW_MAT, smooth_angle=10.0)


if __name__ == "__main__":
    kit.run("neon_katana", "Neon_Katana", [recolored(K.make_blade), make_glow, make_glow2, recolored(K.make_guard),
                                           recolored(K.make_grip), recolored(K.make_pommel)])
