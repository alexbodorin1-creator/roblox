"""
«Простая катана» (Tier 1, Common) — low-poly на палитре WeaponPalette.png. ТЗ: docs/оружие_3d_тз.md, предмет №5.

Запуск:  blender -b --factory-startup --python blender_scripts/katana.py  [-- --out <папка> --no-render]
Только в фоне (начинает с read_factory_settings).

Детали (оси и хват — как у всех мечей, weapon_kit.py; кромка по +X, обух по −X):
  Blade  — гранёный клинок: сечение 8 вершин (хамон, ji, высокое ребро синоги, двускатный обух ори-мунэ),
           изгиб SORI, острое киссаки с отдельной линией ёкотэ; все грани — острые рёбра (угол сглаживания 6°);
           + латунная хабаки;
  Guard  — фути, две сэппа, цуба: диск с выпуклым ободком и 4 утопленными окнами-прорезями (по диагоналям);
  Grip   — цука: овальное сечение, лёгкая «талия» и изгиб по линии клинка; сетка ромбов (смещённые кольца),
           на плоских сторонах (±Y) — утопленные светлые ромбы самэгавы, вокруг — тёмная оплётка ито;
  Pommel — касира с ушком-кольцом и два шнурка с бирками (висят от касиры, чтобы не проходить сквозь кисть).
"""

import math
import os
import sys

import bmesh

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import weapon_kit as kit  # noqa: E402

# --- рукоять ---------------------------------------------------------------
GRIP_LEN = 0.95
GRIP_RX = 0.070  # полуширина (по ширине клинка)
GRIP_RY = 0.057  # полутолщина
GRIP_WAIST = 0.06  # в середине тоньше на 6 %
GRIP_BOW = 0.03  # изгиб: нижний конец уходит к обуху (−X), продолжая линию клинка
GRIP_COLS = 6  # вершин в кольце (ромб = 60° по окружности ≈ половина ширины плоской стороны)
GRIP_RINGS = 22  # колец сетки ромбов (ромб = 2 кольца)
ITO_RECESS = 0.008  # глубина ромбов самэгавы
ITO_RIM = 0.006  # ширина бортика оплётки вокруг ромба

# --- гарда -----------------------------------------------------------------
Z_FUCHI = GRIP_LEN / 2
FUCHI_H = 0.055
SEPPA_H = 0.015
TSUBA_H = 0.06
TSUBA_R = 0.30
TSUBA_OVAL = 0.86
TSUBA_SIDES = 16
Z_TSUBA = Z_FUCHI + FUCHI_H + SEPPA_H + TSUBA_H / 2
BLADE_BASE = Z_TSUBA + TSUBA_H / 2 + SEPPA_H

# --- клинок ----------------------------------------------------------------
BLADE_LEN = 3.0
HW = (0.100, 0.082)  # полуширина у основания и у ёкотэ
T = (0.040, 0.030)  # полутолщина по линии синоги
SORI = 0.13
KISSAKI = 0.34
HABAKI_H = 0.15
BLADE_RINGS = 14

# --- касира, шнурки ------------------------------------------------------------
KASHIRA_H = 0.09
LOOP_R, LOOP_T = 0.030, 0.009
CORDS = [(-1, 0.33), (1, 0.27)]  # (сторона по X, длина)
CORD_R = 0.007
TAG = (0.07, 0.014, 0.12)  # бирка X × Y × Z

C = kit.C


# ---------------------------------------------------------------------------
# Клинок
# ---------------------------------------------------------------------------


def sori(s):
    return -SORI * (s / BLADE_LEN) ** 2


def section(hw, t):
    """8 вершин. Грани: 0/7 хамон, 1/6 ji, 2/5 синоги-дзи, 3/4 скаты обуха."""
    return [(hw, 0), (hw * 0.42, t * 0.36), (-hw * 0.32, t), (-hw * 0.86, t * 0.5),
            (-hw, 0), (-hw * 0.86, -t * 0.5), (-hw * 0.32, -t), (hw * 0.42, -t * 0.36)]


BLADE_FACET = {0: "steel_edge", 7: "steel_edge", 1: "steel_light", 6: "steel_mid",
               2: "steel_shadow", 5: "steel_shadow", 3: "steel_fuller", 4: "steel_dark"}


def make_blade(mat):
    bm = kit.new_bm()
    z0 = BLADE_BASE - 0.02
    body = BLADE_LEN - KISSAKI
    rings = []
    for k in range(BLADE_RINGS + 1):
        s = body * k / BLADE_RINGS
        a = s / body
        hw = HW[0] + (HW[1] - HW[0]) * a
        t = T[0] + (T[1] - T[0]) * a
        rings.append([(x + sori(s), y, z0 + s) for x, y in section(hw, t)])
    # киссаки: кромка круто поднимается к обуху, синоги сходится; кончик на линии обуха
    for frac, wk, tk in ((0.5, 0.66, 0.72), (0.82, 0.36, 0.42)):
        s = body + KISSAKI * frac
        hw, t = HW[1] * wk, T[1] * tk
        shift = -HW[1] * (1 - wk)  # обух остаётся прямым, кромка уходит к нему
        rings.append([(x + shift + sori(s), y, z0 + s) for x, y in section(hw, t)])
    tip = (sori(BLADE_LEN) - HW[1] * 0.97, 0, z0 + BLADE_LEN)
    grid, bottom, _ = kit.loft(bm, rings, top_point=tip)
    for band in grid:
        for i, f in enumerate(band):
            kit.paint(bm, [f], BLADE_FACET[i])
    kit.paint(bm, [bottom], "steel_dark")

    # хабаки — латунная муфта (отдельная оболочка)
    hw, t = HW[0] + 0.022, T[0] + 0.02
    hab = [(hw, -t * 0.35), (hw, t * 0.35), (-hw * 0.1, t), (-hw - 0.004, t * 0.8),
           (-hw - 0.004, -t * 0.8), (-hw * 0.1, -t)]
    za, zb = BLADE_BASE - 0.005, BLADE_BASE + HABAKI_H
    grid, c0, c1 = kit.loft(bm, [[(x, y, za) for x, y in hab], [(x * 0.97, y * 0.9, zb) for x, y in hab]])
    for i, f in enumerate(grid[0]):
        kit.paint(bm, [f], "brass" if i in (0, 1, 5) else "gold")
    kit.paint(bm, [c0, c1], "gold_shadow")
    # 6°: рёбра сечения (хамон/ji/синоги/обух) — острые, изгиб вдоль клинка — гладкий
    return kit.finish(bm, "Blade", mat, smooth_angle=6.0)


# ---------------------------------------------------------------------------
# Гарда
# ---------------------------------------------------------------------------


def make_guard(mat):
    bm = kit.new_bm()
    # фути — обойма верха рукояти (по смещению рукояти, см. grip_shift)
    caps, sides = kit.cyl(bm, GRIP_RX + 0.008, FUCHI_H + 0.01, 8,
                          (grip_shift(), 0, Z_FUCHI - 0.01 + (FUCHI_H + 0.01) / 2), sy=GRIP_RY / GRIP_RX)
    kit.paint(bm, sides, "steel_dark")
    kit.paint(bm, caps, "steel_black")
    for zc in (Z_FUCHI + FUCHI_H + SEPPA_H / 2, Z_TSUBA + TSUBA_H / 2 + SEPPA_H / 2):
        caps, sides = kit.cyl(bm, 0.105, SEPPA_H, 10, (0, 0, zc), sy=0.75)
        kit.paint(bm, sides, "brass")
        kit.paint(bm, caps, "gold_shadow")

    # цуба: замкнутый профиль (r, z) — пластина, выпуклый ободок, отверстие под хвостовик
    h, R, rim = TSUBA_H / 2, TSUBA_R, 0.03
    prof = [(0.07, -h), (0.17, -h), (R - rim, -h), (R - rim, -h - 0.01), (R, -h - 0.005),
            (R, h + 0.005), (R - rim, h + 0.01), (R - rim, h), (0.17, h), (0.07, h)]
    step = 360 / TSUBA_SIDES
    segs = kit.revolve(bm, [(r, Z_TSUBA + z) for r, z in prof], TSUBA_SIDES,
                       phase=math.radians(45 - step / 2), sy=TSUBA_OVAL)
    seg_cell = {0: "steel_fuller", 1: "steel_fuller", 2: "steel_dark", 3: "steel_mid", 4: "steel_light",
                5: "steel_mid", 6: "steel_dark", 7: "steel_fuller", 8: "steel_fuller", 9: "steel_black"}
    for p, faces in enumerate(segs):
        kit.paint(bm, faces, seg_cell[p])
    # окна-прорези по диагоналям (грани 0/4/8/12 центрированы на 45°, 135°, …) на обеих сторонах
    windows = [segs[p][i] for p in (1, 7) for i in range(0, TSUBA_SIDES, TSUBA_SIDES // 4)]
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)  # inset утапливает вдоль нормали — она должна смотреть наружу
    ret = bmesh.ops.inset_individual(bm, faces=windows, thickness=0.012, depth=-0.012, use_even_offset=True)
    kit.paint(bm, windows, "steel_black")
    kit.paint(bm, ret["faces"], "steel_dark")
    return kit.finish(bm, "Guard", mat)


# ---------------------------------------------------------------------------
# Рукоять
# ---------------------------------------------------------------------------


def grip_offset(t):
    """Изгиб: t = 0 — низ (касира), 1 — верх (фути)."""
    return -GRIP_BOW * (1 - t) ** 2


def grip_shift():
    """Сдвиг по X, чтобы центр bbox рукояти был ровно в (0, 0, 0) (точка хвата для SwordBuilder)."""
    xs = []
    for k in range(GRIP_RINGS + 1):
        t = k / GRIP_RINGS
        s = 1 - GRIP_WAIST * math.sin(math.pi * t)
        for j in range(2 * GRIP_COLS):
            if j % 2 == k % 2:
                xs.append(grip_offset(t) + GRIP_RX * s * math.cos(j * math.pi / GRIP_COLS))
    return -(min(xs) + max(xs)) / 2


def make_grip(mat):
    bm = kit.new_bm()
    n2 = 2 * GRIP_COLS  # позиций в полушагах
    dx = grip_shift()
    V = []
    for k in range(GRIP_RINGS + 1):
        t = k / GRIP_RINGS
        z = -GRIP_LEN / 2 + GRIP_LEN * t
        s = 1 - GRIP_WAIST * math.sin(math.pi * t)
        row = {}
        for j in range(n2):
            if j % 2 == k % 2:  # кольца чередуют фазу на полшага → решётка ромбов
                a = j * math.pi / GRIP_COLS
                row[j] = bm.verts.new((grip_offset(t) + dx + GRIP_RX * s * math.cos(a), GRIP_RY * s * math.sin(a), z))
        V.append(row)

    R = GRIP_RINGS
    ito, same = [], []
    sides_y = (GRIP_COLS // 2, 3 * GRIP_COLS // 2)  # столбцы по центру плоских сторон (±Y)
    for k in range(1, R):
        for j in range(n2):
            if (j + k) % 2 == 1:
                f = bm.faces.new((V[k - 1][j], V[k][(j + 1) % n2], V[k + 1][j], V[k][(j - 1) % n2]))
                (same if j in sides_y and 2 <= k <= R - 2 else ito).append(f)
    for k, kn in ((0, 1), (R, R - 1)):  # полуромбы у торцов
        for j in range(n2):
            if j % 2 != k % 2:
                ito.append(bm.faces.new((V[k][(j - 1) % n2], V[k][(j + 1) % n2], V[kn][j])))
    c0 = bm.faces.new([V[0][j] for j in sorted(V[0])])
    c1 = bm.faces.new([V[R][j] for j in sorted(V[R])])

    kit.paint(bm, ito, "cord")
    kit.paint(bm, [c0, c1], "steel_black")
    # ромбы самэгавы утоплены: бортик оплётки вокруг + светлое дно
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    ret = bmesh.ops.inset_individual(bm, faces=same, thickness=ITO_RIM, depth=-ITO_RECESS, use_even_offset=True)
    kit.paint(bm, ret["faces"], "cloth_black")
    kit.paint(bm, same, "linen")
    return kit.finish(bm, "Grip", mat)


# ---------------------------------------------------------------------------
# Касира, ушко, шнурки с бирками
# ---------------------------------------------------------------------------


def make_pommel(mat):
    bm = kit.new_bm()
    x0 = grip_offset(0) + grip_shift()
    zt = -GRIP_LEN / 2 + 0.012
    zb = zt - KASHIRA_H
    oval = GRIP_RY / GRIP_RX
    prof = [(0.05, zb), (0.068, zb + 0.014), (0.077, zb + 0.05), (GRIP_RX + 0.006, zt)]
    grid, bottom, top = kit.lathe(bm, prof, 8, sy=oval)
    kit.move([f for band in grid for f in band] + [bottom, top], (x0, 0, 0))
    for k, band in enumerate(grid):
        kit.paint(bm, band, "steel_mid" if k == 0 else "steel_dark")
    kit.paint(bm, [bottom], "steel_fuller")
    kit.paint(bm, [top], "steel_black")

    # ушко: тор в плоскости XZ (отверстие видно сбоку), верх утоплен в касиру
    zl = zb - LOOP_R + 0.004
    minor = [(LOOP_R + LOOP_T * math.cos(a), LOOP_T * math.sin(a)) for a in (i * math.pi / 2 for i in range(4))]
    before = set(bm.faces)
    kit.revolve(bm, minor, 8, phase=math.pi / 8)
    loop = [f for f in bm.faces if f not in before]
    verts = list({v for f in loop for v in f.verts})
    bmesh.ops.rotate(bm, verts=verts, cent=(0, 0, 0), matrix=kit.Matrix.Rotation(math.radians(90), 3, "X"))
    kit.move(loop, (x0, 0, zl))
    kit.paint(bm, loop, "steel_shadow")

    # шнурки от низа ушка и бирки-офуда
    zc = zl - LOOP_R
    for side, length in CORDS:
        end = (x0 + side * 0.055, 0.004, zc - length)
        pts = [(x0, 0, zc + 0.006), (x0 + side * 0.02, 0.002, zc - length * 0.3),
               (x0 + side * 0.045, 0.004, zc - length * 0.65), (end[0], end[1], end[2] - 0.012)]
        g, b0, b1 = kit.tube(bm, pts, CORD_R, 4)
        kit.paint(bm, [f for band in g for f in band] + [b0, b1], "red_shadow")

        before = set(bm.faces)
        ret = bmesh.ops.create_cube(bm, size=1.0)
        bmesh.ops.scale(bm, verts=ret["verts"], vec=TAG)
        bmesh.ops.translate(bm, verts=ret["verts"], vec=(end[0], end[1], end[2] - TAG[2] / 2))
        edges = list({e for v in ret["verts"] for e in v.link_edges})
        bmesh.ops.bevel(bm, geom=edges, offset=0.004, offset_type="OFFSET", segments=1,
                        profile=0.5, affect="EDGES", clamp_overlap=True)
        tag = [f for f in bm.faces if f not in before]
        fronts = []
        for f in tag:
            f.normal_update()
            if abs(f.normal.y) > 0.99:
                fronts.append(f)
        kit.paint(bm, tag, "wood_end")
        ins = bmesh.ops.inset_individual(bm, faces=fronts, thickness=0.014, depth=-0.002, use_even_offset=True)
        kit.paint(bm, ins["faces"], "wood_light")
        kit.paint(bm, fronts, "red")  # знак-печать на бирке
    return kit.finish(bm, "Pommel", mat)


if __name__ == "__main__":
    kit.run("katana", "Katana", [make_blade, make_guard, make_grip, make_pommel])
