"""Пак моделей стартового города (Город Начал) для Roblox.

Запуск в открытом Blender (через MCP или Text Editor → Run Script):
    exec(open(r"<repo>/blender_scripts/town_pack.py", encoding="utf-8").read())
или из консоли:
    blender -b --python blender_scripts/town_pack.py -- --out assets/models/town_pack

Скрипт НЕ трогает существующие сцены: создаёт (пересоздаёт) сцену "TownPack" и
экспортирует её в town_pack.glb.

Соглашения:
  * 1 единица Blender = 1 стад Roblox (GLB импортируется в Studio как 1 м = 1 стад).
    Персонаж R15 ≈ 5.2 стада ростом, двери ≥ 7.
  * У каждой модели основание на z = 0, центр основания — точка привязки (pivot).
    Лицевая сторона (дверь/прилавок) смотрит в −Y Blender.
  * Модель = набор мешей, по одному на материал: "<Модель>__<MaterialKey>".
    MaterialKey — ключ из src/shared/Config/Materials.luau; в Studio по нему
    MaterialApplier выставляет материал и цвет.
  * Модели разнесены по X (OFFSETS), чтобы не перекрываться в одном файле.
"""

import math
import os
import sys

import bpy
import bmesh
from mathutils import Matrix, Vector

SCENE_NAME = "TownPack"

# Цвета для предпросмотра (sRGB из Materials.luau). В Studio цвет задаёт MaterialApplier.
PALETTE = {
    "CityStone": (198, 188, 168),
    "CityStoneDark": (138, 131, 119),
    "Plaster": (230, 219, 196),
    "Brick": (118, 88, 76),
    "WarmWood": (124, 88, 58),
    "WoodPlanks": (140, 108, 80),
    "DarkWood": (86, 60, 42),
    "RoofRed": (136, 74, 60),
    "RoofSlate": (84, 96, 118),
    "ForgedMetal": (62, 60, 62),
    "Brass": (150, 124, 86),
    "ClothGreen": (78, 114, 88),
    "ClothRust": (126, 78, 62),
    "WindowGlass": (255, 214, 152),
    "GlowWarm": (186, 116, 62),
    "GlowForge": (232, 104, 44),
}

OFFSETS = {
    "House1": (0, 0),
    "House2": (34, 0),
    "StreetLamp": (58, 0),
    "Brazier": (66, 0),
    "Crate": (74, 0),
    "Barrel": (80, 0),
    "Bench": (88, 0),
    "MarketStall": (100, 0),
}


def srgb_to_linear(c):
    c = c / 255
    return c / 12.92 if c <= 0.04045 else ((c + 0.055) / 1.055) ** 2.4


# ---------------------------------------------------------------------------
# Сбор геометрии: (модель, ключ материала) → bmesh
# ---------------------------------------------------------------------------

class Pack:
    def __init__(self):
        self.meshes = {}

    def bm(self, model, key):
        k = (model, key)
        if k not in self.meshes:
            self.meshes[k] = bmesh.new()
        return self.meshes[k]

    @staticmethod
    def matrix(model, center, rot=(0, 0, 0), scale=(1, 1, 1)):
        ox, oy = OFFSETS[model]
        t = Matrix.Translation(Vector((center[0] + ox, center[1] + oy, center[2])))
        r = (
            Matrix.Rotation(math.radians(rot[2]), 4, "Z")
            @ Matrix.Rotation(math.radians(rot[1]), 4, "Y")
            @ Matrix.Rotation(math.radians(rot[0]), 4, "X")
        )
        s = Matrix.Diagonal(Vector((scale[0], scale[1], scale[2], 1)))
        return t @ r @ s

    def box(self, model, key, size, center, rot=(0, 0, 0)):
        """Параллелепипед size=(x,y,z) с центром center."""
        bmesh.ops.create_cube(self.bm(model, key), size=1.0, matrix=self.matrix(model, center, rot, size))

    def box_base(self, model, key, size, base, rot=(0, 0, 0)):
        """Параллелепипед, стоящий нижней гранью в base=(x,y,z)."""
        self.box(model, key, size, (base[0], base[1], base[2] + size[2] / 2), rot)

    def cyl(self, model, key, radius, height, base, segments=12, radius_top=None, rot=(0, 0, 0)):
        """Цилиндр/усечённый конус вдоль локальной Z, основание в base (до поворота)."""
        rt = radius if radius_top is None else radius_top
        m = self.matrix(model, base, rot) @ Matrix.Translation(Vector((0, 0, height / 2)))
        bmesh.ops.create_cone(
            self.bm(model, key), cap_ends=True, cap_tris=False, segments=segments,
            radius1=radius, radius2=rt, depth=height, matrix=m,
        )

    def poly(self, model, key, verts, faces):
        """Произвольный многогранник в координатах модели."""
        bm = self.bm(model, key)
        ox, oy = OFFSETS[model]
        vs = [bm.verts.new((x + ox, y + oy, z)) for x, y, z in verts]
        for f in faces:
            bm.faces.new([vs[i] for i in f])

    def gable(self, model, key, width, depth, height, base, axis="X"):
        """Треугольная призма (фронтон). axis — вдоль какой оси идёт конёк."""
        x0, y0, z0 = base
        if axis == "X":
            hw, hd = width / 2, depth / 2
            v = [(-hw, -hd, 0), (-hw, hd, 0), (-hw, 0, height), (hw, -hd, 0), (hw, hd, 0), (hw, 0, height)]
        else:
            hw, hd = width / 2, depth / 2
            v = [(-hw, -hd, 0), (hw, -hd, 0), (0, -hd, height), (-hw, hd, 0), (hw, hd, 0), (0, hd, height)]
        v = [(x + x0, y + y0, z + z0) for x, y, z in v]
        self.poly(model, key, v, [(0, 2, 1), (3, 4, 5), (0, 1, 4, 3), (1, 2, 5, 4), (2, 0, 3, 5)])

    def pyramid(self, model, key, sx, sy, height, base):
        x0, y0, z0 = base
        hx, hy = sx / 2, sy / 2
        v = [(x0 - hx, y0 - hy, z0), (x0 + hx, y0 - hy, z0), (x0 + hx, y0 + hy, z0), (x0 - hx, y0 + hy, z0), (x0, y0, z0 + height)]
        self.poly(model, key, v, [(0, 3, 2, 1), (0, 1, 4), (1, 2, 4), (2, 3, 4), (3, 0, 4)])

    def gable_roof(self, model, key, length, span, rise, thickness, base, axis="X"):
        """Двускатная крыша из двух плит. span — ширина по свесам поперёк конька,
        rise — подъём конька над base (низ плит на свесе), base — центр по свесам."""
        half = span / 2
        slope = math.degrees(math.atan2(rise, half))
        slab_w = math.hypot(half, rise) + thickness * 0.5
        x0, y0, z0 = base
        for side in (-1, 1):
            # Плита ската side идёт от свеса (side*half, 0) к коньку (0, rise).
            # Центр — середина ската, сдвинут наружу на полтолщины по нормали (side*sin, cos).
            cx = side * half / 2
            cz = rise / 2
            nx = side * math.sin(math.radians(slope)) * thickness / 2
            nz = math.cos(math.radians(slope)) * thickness / 2
            if axis == "X":
                # Поворот вокруг X: локальная Y → (cos a, sin a); нужен вектор ∥ (−side*half, rise).
                self.box(model, key, (length, slab_w, thickness), (x0, y0 + cx + nx, z0 + cz + nz), (-side * slope, 0, 0))
            else:
                # Поворот вокруг Y: локальная X → (cos b, −sin b); нужен вектор ∥ (−side*half, rise).
                self.box(model, key, (slab_w, length, thickness), (x0 + cx + nx, y0, z0 + cz + nz), (0, side * slope, 0))


# ---------------------------------------------------------------------------
# Модели
# ---------------------------------------------------------------------------

def build_house1(p):
    """Жилой дом: фахверк, двускатная красная крыша (конёк вдоль фасада), труба."""
    m = "House1"
    W, D = 16.0, 14.0  # стены
    F = 1.2  # высота цоколя
    H = 9.0  # высота стен над цоколем
    top = F + H
    # цоколь и крыльцо
    p.box_base(m, "CityStoneDark", (W + 1.0, D + 1.0, F), (0, 0, 0))
    p.box_base(m, "CityStone", (6.0, 2.2, 0.6), (0, -D / 2 - 1.6, 0))
    p.box_base(m, "CityStone", (6.0, 1.2, 0.6), (0, -D / 2 - 1.1, 0.6))
    # стены
    p.box_base(m, "Plaster", (W, D, H), (0, 0, F))
    # фронтоны (по бокам, конёк вдоль X)
    roof_rise = 6.0
    p.gable(m, "Plaster", W, D, roof_rise, (0, 0, top), axis="X")
    # балки фахверка: угловые стойки
    t = 0.7
    for sx in (-1, 1):
        for sy in (-1, 1):
            p.box_base(m, "DarkWood", (t, t, H), (sx * (W / 2 - t / 2 + 0.15), sy * (D / 2 - t / 2 + 0.15), F))
    # пояса: низ, середина, верх
    for z in (F, F + 4.6, top - t):
        p.box_base(m, "DarkWood", (W + 0.3, t, t), (0, -D / 2 - 0.05, z))
        p.box_base(m, "DarkWood", (W + 0.3, t, t), (0, D / 2 + 0.05, z))
        p.box_base(m, "DarkWood", (t, D + 0.3, t), (-W / 2 - 0.05, 0, z))
        p.box_base(m, "DarkWood", (t, D + 0.3, t), (W / 2 + 0.05, 0, z))
    # фасад: стойки у двери и раскосы
    for sx in (-1, 1):
        p.box_base(m, "DarkWood", (t, 0.3, H), (sx * 3.2, -D / 2 - 0.1, F))
        # раскос во втором ярусе между стойкой двери и углом
        p.box(m, "DarkWood", (6.6, 0.3, 0.6), (sx * 5.4, -D / 2 - 0.12, F + 6.9), (0, -sx * 30, 0))
    # дверь
    p.box_base(m, "WarmWood", (4.2, 0.4, 7.2), (0, -D / 2 - 0.1, F))
    p.box_base(m, "DarkWood", (5.0, 0.45, 0.6), (0, -D / 2 - 0.12, F + 7.2))
    p.box(m, "Brass", (0.35, 0.3, 0.35), (1.4, -D / 2 - 0.4, F + 3.6))
    # окна: фасад (по бокам от двери, нижний ярус) и боковые стены
    def window(cx, cy, cz, along_x=True, w=2.6, h=2.6):
        if along_x:
            p.box(m, "WindowGlass", (w, 0.3, h), (cx, cy, cz))
            p.box(m, "DarkWood", (w + 0.6, 0.4, 0.4), (cx, cy, cz - h / 2 - 0.2))  # подоконник
            p.box(m, "DarkWood", (0.35, 0.35, h), (cx, cy, cz))  # переплёт
            for sx in (-1, 1):  # ставни
                p.box(m, "WarmWood", (1.2, 0.25, h + 0.2), (cx + sx * (w / 2 + 0.7), cy, cz))
        else:
            p.box(m, "WindowGlass", (0.3, w, h), (cx, cy, cz))
            p.box(m, "DarkWood", (0.4, w + 0.6, 0.4), (cx, cy, cz - h / 2 - 0.2))
            p.box(m, "DarkWood", (0.35, 0.35, h), (cx, cy, cz))
            for sy in (-1, 1):
                p.box(m, "WarmWood", (0.25, 1.2, h + 0.2), (cx, cy + sy * (w / 2 + 0.7), cz))
    for sx in (-1, 1):
        window(sx * 5.6, -D / 2 - 0.05, F + 2.8)
        window(sx * (W / 2 + 0.05), 0, F + 6.8, along_x=False)
    # верхний ярус фасада — маленькие окна
    for sx in (-1, 1):
        window(sx * 5.6, -D / 2 - 0.05, F + 7.2, w=2.0, h=1.8)
    # крыша (конёк вдоль X), свес 1.2 по бокам и 1.5 по скату
    over = 1.5
    span = D + over * 2
    rise = roof_rise + roof_rise * over / (D / 2)
    p.gable_roof(m, "RoofRed", W + 2.4, span, rise, 0.6, (0, 0, top - roof_rise * over / (D / 2)), axis="X")
    p.box(m, "DarkWood", (W + 2.6, 0.7, 0.7), (0, 0, top + roof_rise + 0.25))  # конёк
    # труба
    p.box_base(m, "CityStone", (2.0, 2.0, 8.5), (-W / 2 + 3.0, 2.5, top))
    p.box_base(m, "CityStoneDark", (2.5, 2.5, 0.6), (-W / 2 + 3.0, 2.5, top + 8.5))


def build_house2(p):
    """Лавка: каменный низ, оштукатуренный верх с выносом, навес над прилавком,
    фронтон к улице (конёк вдоль Y) и угловая башенка с шатровой крышей."""
    m = "House2"
    W, D = 14.0, 12.0
    G = 5.2  # каменный этаж
    U = 4.6  # верхний этаж
    jetty = 0.8  # вынос верхнего этажа вперёд
    p.box_base(m, "CityStoneDark", (W + 0.8, D + 0.8, 0.8), (0, 0, 0))
    p.box_base(m, "CityStone", (W, D, G), (0, 0, 0.8))
    z1 = 0.8 + G
    p.box_base(m, "DarkWood", (W + 0.4, D + jetty + 0.4, 0.6), (0, -jetty / 2, z1))  # балка перекрытия
    p.box_base(m, "Plaster", (W, D + jetty, U), (0, -jetty / 2, z1 + 0.6))
    z2 = z1 + 0.6 + U
    # стойки фахверка на верхнем этаже
    for sx in (-1, 1):
        for x in (W / 2 - 0.35, 2.4):
            p.box_base(m, "DarkWood", (0.6, 0.3, U), (sx * x, -D / 2 - jetty - 0.1, z1 + 0.6))
    p.box_base(m, "DarkWood", (W + 0.3, 0.6, 0.6), (0, -D / 2 - jetty - 0.05, z2 - 0.6))
    # фронтон и крыша: конёк вдоль Y (треугольник смотрит на улицу)
    rise = 5.0
    p.gable(m, "Plaster", W, D + jetty, rise, (0, -jetty / 2, z2), axis="Y")
    over = 1.2
    span = W + over * 2
    r2 = rise + rise * over / (W / 2)
    p.gable_roof(m, "RoofSlate", D + jetty + 2.0, span, r2, 0.6, (0, -jetty / 2, z2 - rise * over / (W / 2)), axis="Y")
    p.box(m, "DarkWood", (0.7, D + jetty + 2.2, 0.7), (0, -jetty / 2, z2 + rise + 0.25))
    # окно во фронтоне (круглое — восьмигранник)
    p.cyl(m, "WindowGlass", 1.1, 0.3, (0, -D / 2 - jetty - 0.1, z2 + 1.8), segments=8, rot=(90, 0, 0))
    # верхние окна
    for sx in (-1, 1):
        p.box(m, "WindowGlass", (2.2, 0.3, 2.0), (sx * 4.6, -D / 2 - jetty - 0.05, z1 + 0.6 + U / 2))
        p.box(m, "DarkWood", (2.8, 0.45, 0.35), (sx * 4.6, -D / 2 - jetty - 0.1, z1 + 0.6 + U / 2 - 1.15))
    # нижний этаж: дверь слева, витрина-прилавок справа
    fy = -D / 2
    p.box_base(m, "WarmWood", (4.0, 0.4, 7.0), (-3.8, fy - 0.1, 0.8))
    p.box_base(m, "DarkWood", (4.8, 0.45, 0.5), (-3.8, fy - 0.12, 7.8))
    p.box(m, "Brass", (0.3, 0.3, 0.3), (-2.5, fy - 0.4, 4.2))
    p.box(m, "DarkWood", (5.2, 0.35, 3.2), (3.4, fy - 0.08, 5.0))  # ставня витрины (поднята)
    p.box_base(m, "WarmWood", (6.2, 1.8, 3.0), (3.4, fy - 1.0, 0.8))  # прилавок
    p.box_base(m, "DarkWood", (6.6, 2.2, 0.35), (3.4, fy - 1.0, 3.8))  # столешница
    # навес на двух столбах
    aw_d = 5.0
    p.box_base(m, "WarmWood", (0.6, 0.6, 6.6), (-W / 2 + 0.6, fy - aw_d + 0.3, 0.8))
    p.box_base(m, "WarmWood", (0.6, 0.6, 6.6), (W / 2 - 0.6, fy - aw_d + 0.3, 0.8))
    p.box_base(m, "DarkWood", (W + 0.4, 0.6, 0.5), (0, fy - aw_d + 0.3, 7.3))
    slope = math.degrees(math.atan2(0.9, aw_d))
    p.box(m, "ClothGreen", (W + 0.8, aw_d + 0.6, 0.25), (0, fy - aw_d / 2 + 0.1, 8.2), (-slope, 0, 0))
    # бахрома навеса — полосы
    for i in range(8):
        x = -W / 2 + 0.9 + i * (W - 1.8) / 7
        p.box(m, "Plaster" if i % 2 == 0 else "ClothGreen", (1.6, 0.15, 0.7), (x, fy - aw_d - 0.15, 7.4))
    # вывеска на кронштейне
    p.box(m, "ForgedMetal", (0.25, 2.6, 0.25), (-W / 2 - 0.15, fy - 1.2, 10.2))
    p.box(m, "DarkWood", (0.25, 2.0, 1.4), (-W / 2 - 0.2, fy - 1.6, 9.2))
    p.box(m, "Brass", (0.3, 1.2, 0.6), (-W / 2 - 0.25, fy - 1.6, 9.2))
    # башенка (второй силуэт) у заднего правого угла
    tx, ty = W / 2 - 1.5, D / 2 - 1.5
    tw = 5.0
    th = z2 + 3.5
    p.box_base(m, "CityStone", (tw, tw, th), (tx, ty, 0.8))
    p.box_base(m, "DarkWood", (tw + 0.4, tw + 0.4, 0.5), (tx, ty, 0.8 + th))
    p.box(m, "WindowGlass", (1.4, 0.3, 2.0), (tx, ty - tw / 2 - 0.05, 0.8 + th - 2.0))
    p.box(m, "WindowGlass", (0.3, 1.4, 2.0), (tx + tw / 2 + 0.05, ty, 0.8 + th - 2.0))
    p.pyramid(m, "RoofSlate", tw + 1.4, tw + 1.4, 5.5, (tx, ty, 0.8 + th + 0.5))
    p.cyl(m, "Brass", 0.15, 1.6, (tx, ty, 0.8 + th + 5.8), segments=6)


def build_lamp(p):
    m = "StreetLamp"
    p.box_base(m, "CityStoneDark", (1.8, 1.8, 0.8), (0, 0, 0))
    p.cyl(m, "ForgedMetal", 0.32, 10.0, (0, 0, 0.8), segments=8, radius_top=0.24)
    p.box(m, "ForgedMetal", (0.25, 2.4, 0.25), (0, -1.0, 10.4))  # кронштейн вперёд (−Y)
    p.box(m, "ForgedMetal", (0.2, 1.3, 0.2), (0, -0.55, 9.75), (45, 0, 0))  # подкос
    # фонарь
    lx, ly, lz = 0, -2.0, 9.2
    p.box(m, "GlowWarm", (0.9, 0.9, 1.2), (lx, ly, lz))
    for sx in (-1, 1):
        for sy in (-1, 1):
            p.box(m, "ForgedMetal", (0.15, 0.15, 1.3), (lx + sx * 0.5, ly + sy * 0.5, lz))
    p.box(m, "ForgedMetal", (1.3, 1.3, 0.2), (lx, ly, lz - 0.7))
    p.pyramid(m, "ForgedMetal", 1.5, 1.5, 0.6, (lx, ly, lz + 0.6))
    p.box(m, "ForgedMetal", (0.12, 0.12, 0.6), (lx, ly, lz + 1.35))


def build_brazier(p):
    m = "Brazier"
    p.box_base(m, "CityStoneDark", (2.6, 2.6, 0.6), (0, 0, 0))
    p.cyl(m, "CityStone", 0.9, 2.4, (0, 0, 0.6), segments=8, radius_top=0.7)
    p.cyl(m, "ForgedMetal", 1.0, 0.8, (0, 0, 3.0), segments=10, radius_top=1.6)  # чаша
    p.cyl(m, "ForgedMetal", 1.65, 0.25, (0, 0, 3.8), segments=10)  # обод
    p.cyl(m, "GlowForge", 1.35, 0.2, (0, 0, 3.75), segments=10)  # угли


def build_crate(p):
    m = "Crate"
    s = 3.0
    p.box_base(m, "WoodPlanks", (s, s, s), (0, 0, 0))
    e = 0.3
    for z in (0, s - e):
        for sy in (-1, 1):
            p.box_base(m, "DarkWood", (s + 0.1, e, e), (0, sy * (s / 2 - e / 2 + 0.05), z))
        for sx in (-1, 1):
            p.box_base(m, "DarkWood", (e, s + 0.1, e), (sx * (s / 2 - e / 2 + 0.05), 0, z))
    for sx in (-1, 1):
        for sy in (-1, 1):
            p.box_base(m, "DarkWood", (e, e, s), (sx * (s / 2 - e / 2 + 0.05), sy * (s / 2 - e / 2 + 0.05), 0))
    # диагональ на лицевой и боковой стороне
    d = math.degrees(math.atan2(s - e * 2, s - e * 2))
    p.box(m, "DarkWood", ((s - e) * 1.35, 0.2, 0.3), (0, -s / 2 - 0.08, s / 2), (0, -d, 0))
    p.box(m, "DarkWood", (0.2, (s - e) * 1.35, 0.3), (s / 2 + 0.08, 0, s / 2), (d, 0, 0))


def build_barrel(p):
    m = "Barrel"
    h = 3.4
    p.cyl(m, "WarmWood", 1.15, h / 2, (0, 0, 0), segments=16, radius_top=1.35)
    p.cyl(m, "WarmWood", 1.35, h / 2, (0, 0, h / 2), segments=16, radius_top=1.15)
    for z, r in ((0.35, 1.22), (h / 2 - 0.15, 1.39), (h - 0.6, 1.22)):
        p.cyl(m, "ForgedMetal", r + 0.04, 0.25, (0, 0, z), segments=16, radius_top=r + 0.04)
    p.cyl(m, "DarkWood", 1.05, 0.1, (0, 0, h), segments=16)  # крышка


def build_bench(p):
    m = "Bench"
    L = 6.0
    for sx in (-1, 1):
        p.box_base(m, "CityStone", (0.9, 1.5, 1.8), (sx * (L / 2 - 0.9), 0, 0))
    p.box_base(m, "WarmWood", (L, 1.7, 0.35), (0, 0, 1.8))
    for sx in (-1, 1):
        p.box_base(m, "DarkWood", (0.3, 0.3, 2.2), (sx * (L / 2 - 0.9), 0.75, 2.15))
    p.box(m, "WarmWood", (L, 0.25, 0.9), (0, 0.8, 3.6))
    p.box(m, "WarmWood", (L, 0.25, 0.5), (0, 0.8, 2.7))


def build_stall(p):
    m = "MarketStall"
    W, D = 8.0, 4.0
    p.box_base(m, "WarmWood", (W - 0.6, 2.2, 3.0), (0, -D / 2 + 1.3, 0))  # прилавок
    p.box_base(m, "DarkWood", (W - 0.2, 2.6, 0.3), (0, -D / 2 + 1.3, 3.0))  # столешница
    for sx in (-1, 1):
        p.box_base(m, "DarkWood", (0.5, 0.5, 7.4), (sx * (W / 2 - 0.25), -D / 2, 0))
        p.box_base(m, "DarkWood", (0.5, 0.5, 8.2), (sx * (W / 2 - 0.25), D / 2, 0))
    slope = math.degrees(math.atan2(0.8, D))
    p.box(m, "ClothRust", (W + 0.8, D + 1.2, 0.2), (0, 0, 8.0), (slope, 0, 0))
    for i in range(6):
        x = -W / 2 + 0.6 + i * (W - 1.2) / 5
        p.box(m, "Plaster" if i % 2 == 0 else "ClothRust", (1.4, 0.12, 0.6), (x, -D / 2 - 0.6, 7.3))
    # товар на прилавке: два мешка-ящичка
    p.box_base(m, "WoodPlanks", (1.4, 1.2, 0.9), (-2.0, -D / 2 + 1.3, 3.3))
    p.box_base(m, "WoodPlanks", (1.0, 1.0, 0.7), (2.2, -D / 2 + 1.3, 3.3))
    p.cyl(m, "Brass", 0.45, 0.4, (0.3, -D / 2 + 1.3, 3.3), segments=8)


BUILDERS = [build_house1, build_house2, build_lamp, build_brazier, build_crate, build_barrel, build_bench, build_stall]


# ---------------------------------------------------------------------------
# Сцена и экспорт
# ---------------------------------------------------------------------------

def material(key):
    mat = bpy.data.materials.get("TP_" + key)
    if not mat:
        mat = bpy.data.materials.new("TP_" + key)
        mat.use_nodes = True
    r, g, b = (srgb_to_linear(c) for c in PALETTE[key])
    bsdf = next(n for n in mat.node_tree.nodes if n.type == "BSDF_PRINCIPLED")
    bsdf.inputs["Base Color"].default_value = (r, g, b, 1)
    bsdf.inputs["Roughness"].default_value = 0.85
    if key.startswith("Glow"):
        for name in ("Emission Color", "Emission"):
            if name in bsdf.inputs:
                bsdf.inputs[name].default_value = (r, g, b, 1)
        if "Emission Strength" in bsdf.inputs:
            bsdf.inputs["Emission Strength"].default_value = 2.0
    mat.diffuse_color = (r, g, b, 1)
    return mat


def build_scene():
    old = bpy.data.scenes.get(SCENE_NAME)
    if old:
        for ob in list(old.objects):
            bpy.data.objects.remove(ob, do_unlink=True)
        bpy.data.scenes.remove(old)
    scene = bpy.data.scenes.new(SCENE_NAME)
    scene.unit_settings.system = "NONE"

    pack = Pack()
    for b in BUILDERS:
        b(pack)

    stats = []
    for (model, key), bm in pack.meshes.items():
        bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
        name = f"{model}__{key}"
        old_mesh = bpy.data.meshes.get(name)
        if old_mesh:
            bpy.data.meshes.remove(old_mesh)
        mesh = bpy.data.meshes.new(name)
        bm.to_mesh(mesh)
        bm.free()
        mesh.materials.append(material(key))
        ob = bpy.data.objects.new(name, mesh)
        scene.collection.objects.link(ob)
        tris = sum(len(p.vertices) - 2 for p in mesh.polygons)
        stats.append((name, tris))
    return scene, stats


def export(scene, out_dir):
    """town_pack.fbx (основной: Open Cloud умеет обновлять версии только у FBX),
    town_pack.glb (запасной) и town_pack.blend (исходник)."""
    os.makedirs(out_dir, exist_ok=True)
    fbx_path = os.path.join(out_dir, "town_pack.fbx")
    glb_path = os.path.join(out_dir, "town_pack.glb")
    window = bpy.context.window
    if window:
        window.scene = scene
    override = {"scene": scene, "view_layer": scene.view_layers[0]}
    with bpy.context.temp_override(**override):
        bpy.ops.export_scene.fbx(
            filepath=fbx_path,
            use_selection=False,
            use_active_collection=False,
            object_types={"MESH"},
            apply_unit_scale=True,
            apply_scale_options="FBX_SCALE_UNITS",
            axis_forward="-Z",
            axis_up="Y",
            bake_space_transform=True,
            use_mesh_modifiers=True,
            mesh_smooth_type="FACE",
            add_leaf_bones=False,
            bake_anim=False,
            path_mode="AUTO",
        )
        bpy.ops.export_scene.gltf(
            filepath=glb_path,
            export_format="GLB",
            use_active_scene=True,
            export_apply=True,
            export_yup=True,
            export_materials="EXPORT",
            export_cameras=False,
            export_lights=False,
        )
    blend = os.path.join(out_dir, "town_pack.blend")
    bpy.ops.wm.save_as_mainfile(filepath=blend, copy=True)
    if os.path.exists(blend + "1"):
        os.remove(blend + "1")  # резервная копия Blender не нужна в репозитории
    return fbx_path, glb_path


def model_bounds(scene):
    """Габариты каждой модели в стадах в осях Roblox: X — ширина, Y — высота, Z — глубина."""
    bounds = {}
    for ob in scene.objects:
        if ob.type != "MESH" or "__" not in ob.name:
            continue
        model = ob.name.split("__")[0]
        ox, oy = OFFSETS[model]
        for v in ob.data.vertices:
            co = ob.matrix_world @ v.co
            p = (co.x - ox, co.y - oy, co.z)
            b = bounds.setdefault(model, [list(p), list(p)])
            for i in range(3):
                b[0][i] = min(b[0][i], p[i])
                b[1][i] = max(b[1][i], p[i])
    return bounds


def write_manifest(scene, stats, path):
    """Luau-манифест для TownBuilder: габариты и состав мешей каждой модели."""
    bounds = model_bounds(scene)
    meshes = {}
    for name, _ in stats:
        model, key = name.split("__")
        meshes.setdefault(model, []).append(key)
    lines = [
        "--!strict",
        "-- СГЕНЕРИРОВАНО blender_scripts/town_pack.py — не править вручную.",
        "-- Габариты моделей пака в стадах (оси Roblox): Size = (ширина X, высота Y, глубина Z).",
        "-- Center — центр габарита относительно точки опоры (центр основания, y = 0).",
        "-- Лицевая сторона каждой модели смотрит в −Z (вперёд в Roblox).",
        "",
        "return {",
    ]
    for model in OFFSETS:
        if model not in bounds:
            continue
        (x0, y0, z0), (x1, y1, z1) = bounds[model]
        # Нормализованная рамка шаблона в Roblox: лицо (−Y Blender) → −Z, верх (+Z Blender) → +Y.
        # Это поворот (без зеркала): (x, y, z)_Blender → (−x, z, y). TownBuilder доводит импорт до неё сам.
        size = (x1 - x0, z1 - z0, y1 - y0)
        center = (-(x0 + x1) / 2, (z0 + z1) / 2, (y0 + y1) / 2)
        keys = ", ".join(f'"{k}"' for k in sorted(meshes[model]))
        lines.append(
            f"\t{model} = {{ Size = Vector3.new({size[0]:.2f}, {size[1]:.2f}, {size[2]:.2f}), "
            f"Center = Vector3.new({center[0]:.2f}, {center[1]:.2f}, {center[2]:.2f}), Meshes = {{ {keys} }} }},"
        )
    lines.append("}")
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, "w", encoding="utf-8", newline="\n") as f:
        f.write("\n".join(lines) + "\n")
    return path


def main(out_dir, manifest_path=None):
    scene, stats = build_scene()
    fbx_path, glb_path = export(scene, out_dir)
    if manifest_path:
        write_manifest(scene, stats, manifest_path)
    total = sum(t for _, t in stats)
    print(f"TownPack: {len(stats)} мешей, {total} треугольников → {fbx_path}, {glb_path}")
    for name, tris in sorted(stats):
        print(f"  {name}: {tris}")
    if manifest_path:
        print(f"Манифест: {manifest_path}")
    return scene


if __name__ == "__main__" and "--" in sys.argv:
    args = sys.argv[sys.argv.index("--") + 1:]
    repo = args[args.index("--repo") + 1] if "--repo" in args else os.getcwd()
    out = args[args.index("--out") + 1] if "--out" in args else os.path.join(repo, "assets", "models", "town_pack")
    main(out, os.path.join(repo, "src", "shared", "Config", "TownPackModels.luau"))
