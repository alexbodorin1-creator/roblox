# -*- coding: utf-8 -*-
"""
Scythe UGC Blockout v3 — Blender 3.6 / 4.x / 5.x
Блок-аут косы под Roblox UGC (спинной аксессуар) + стилизованные FX и
материалы предпросмотра в фиолетово-бирюзовом «космическом» стиле.

Единицы: 1 Blender unit = 1 stud. Древко вдоль +Z, лезвие в плоскости XZ,
толщина по Y. Origin всех частей = (0,0,0) = центр древка (точка крепления).

Каждая деталь собрана из замкнутых оболочек, без дыр и плоскостей нулевой толщины.
Нормали пересчитываются наружу, трансформы запекаются в вершины (Scale = 1,1,1).
Повторный запуск безопасен. Аддоны не нужны (только bpy, bmesh, mathutils).

Материалы — процедурные шейдеры для предпросмотра (Material Preview / Rendered).
В Roblox они не переносятся: перед экспортом их нужно запечь в текстуру по UV.
"""

import math
import random
from bisect import bisect_left

import bpy
import bmesh
from mathutils import Vector, Matrix

# ---------------------------------------------------------------------------
# НАСТРОЙКИ
# ---------------------------------------------------------------------------
COLLECTION_NAME    = "Scythe_UGC_Blockout"
FX_COLLECTION_NAME = "Scythe_FX"           # подколлекция для эффектов

ADD_RIBBONS        = True    # энергетические ленты FX_Ribbons
ADD_SPARKS         = True    # искры/осколки FX_Sparks
REGENERATE_FX_ONLY = False   # True = пересобрать только FX, не трогая косу
SPARK_COUNT        = 14      # количество осколков
SPARK_SEED         = 7       # другое число = другая раскладка искр

GLOBAL_SCALE = 0.85          # итоговая высота ~5 studs
TILT_DEG     = 0.0           # запечь наклон вокруг Y (напр. 35 для диагонали на спине)

SHAFT_SEGS  = 10             # сегменты древка/колец
COLLAR_SEGS = 8              # гранёный узел крепления

# Лезвие: осевая кривая обуха (кубический Безье в плоскости XZ)
BLADE_P0 = Vector(( 0.00, 0.0, 2.50))    # корень внутри узла
BLADE_P1 = Vector((-0.90, 0.0, 3.05))
BLADE_P2 = Vector((-2.30, 0.0, 2.80))
BLADE_P3 = Vector((-3.10, 0.0, 0.25))    # остриё
BLADE_W      = 0.80     # максимальная ширина
BLADE_HALF_T = 0.065    # половина толщины у обуха
EDGE_MIN_T   = 0.006    # половина толщины режущей кромки (не «бумага»)
TWIST_DEG    = 12.0     # разворот лезвия к острию
BEND_Y       = 0.12     # изгиб острия по Y

# Ленты: (сторона, s0, s1, отступ0, отступ1, волна, число полуволн, сдвиг по Y,
#         ширина, закрутка°). s = доля длины лезвия (0 корень, 1 остриё).
RIBBONS = [
    ("edge", 0.10, 0.97, 0.10, 0.42, 0.08, 2.5,  0.13, 0.075,  50.0),
    ("edge", 0.22, 0.92, 0.32, 0.85, 0.12, 2.0, -0.14, 0.060, -40.0),
    ("back", 0.30, 0.86, 0.12, 0.30, 0.05, 2.0,  0.10, 0.045,  30.0),
]
RIBBON_SAMPLES = 26

PART_NAMES = ["Shaft_Body", "Shaft_Rings", "Pommel_Tip",
              "Collar_Base", "Blade_Main", "Blade_Edge"]
FX_NAMES = ["FX_Ribbons", "FX_Sparks"]
LEGACY_PREFIXES = ("FX_Arc_",)                 # мусор от первой версии скрипта
LEGACY_COLLECTIONS = ("Scythe_FX_Optional",)

GLOBAL_MATRIX = (Matrix.Rotation(math.radians(TILT_DEG), 4, 'Y')
                 @ Matrix.Scale(GLOBAL_SCALE, 4))
AXIS_X, AXIS_Y, AXIS_Z = Vector((1, 0, 0)), Vector((0, 1, 0)), Vector((0, 0, 1))


# ---------------------------------------------------------------------------
# ОЧИСТКА
# ---------------------------------------------------------------------------
def _base(name):
    return name.split(".")[0]


def _remove_object(obj):
    data = obj.data
    bpy.data.objects.remove(obj, do_unlink=True)
    if data is not None and data.users == 0:
        if isinstance(data, bpy.types.Mesh):
            bpy.data.meshes.remove(data)
        elif isinstance(data, bpy.types.Curve):
            bpy.data.curves.remove(data)


def _remove_collection_tree(col):
    for child in list(col.children):
        _remove_collection_tree(child)
    for obj in list(col.objects):
        _remove_object(obj)
    bpy.data.collections.remove(col)


def _purge(names, prefixes=()):
    for obj in list(bpy.data.objects):
        b = _base(obj.name)
        if b in names or (prefixes and b.startswith(prefixes)):
            _remove_object(obj)
    for me in list(bpy.data.meshes):
        b = _base(me.name)
        if me.users == 0 and (b in names or (prefixes and b.startswith(prefixes))):
            bpy.data.meshes.remove(me)
    for cu in list(bpy.data.curves):
        if cu.users == 0 and prefixes and _base(cu.name).startswith(prefixes):
            bpy.data.curves.remove(cu)


def cleanup_fx():
    col = bpy.data.collections.get(FX_COLLECTION_NAME)
    if col:
        _remove_collection_tree(col)
    _purge(FX_NAMES)


def cleanup_all():
    cleanup_fx()
    for cname in (COLLECTION_NAME,) + LEGACY_COLLECTIONS:
        col = bpy.data.collections.get(cname)
        if col:
            _remove_collection_tree(col)
    _purge(PART_NAMES, LEGACY_PREFIXES)
    old = bpy.data.materials.get("MAT_Scythe_FX")
    if old and old.users == 0:
        bpy.data.materials.remove(old)


# ---------------------------------------------------------------------------
# МАТЕРИАЛЫ (процедурные, для предпросмотра)
# ---------------------------------------------------------------------------
def _in(node, *names):
    for n in names:
        if n in node.inputs:
            return node.inputs[n]
    return None


def _out(node, *names):
    for n in names:
        if n in node.outputs:
            return node.outputs[n]
    return node.outputs[0]


def _link(nt, a, b):
    if a is not None and b is not None:
        nt.links.new(a, b)


def _set(sock, value):
    if sock is not None:
        try:
            sock.default_value = value
        except Exception:
            pass


def _new_material(name, solid_rgba, metallic, roughness):
    mat = bpy.data.materials.get(name) or bpy.data.materials.new(name)
    mat.diffuse_color = solid_rgba          # цвет в режиме Solid
    mat.metallic = metallic
    mat.roughness = roughness
    try:
        mat.use_nodes = True
    except Exception:
        pass
    nt = mat.node_tree
    nt.nodes.clear()
    out = nt.nodes.new('ShaderNodeOutputMaterial')
    out.location = (600, 0)
    bsdf = nt.nodes.new('ShaderNodeBsdfPrincipled')
    bsdf.location = (300, 0)
    _link(nt, bsdf.outputs[0], _in(out, "Surface"))
    _set(_in(bsdf, "Metallic"), metallic)
    _set(_in(bsdf, "Roughness"), roughness)
    return mat, nt, bsdf


def _ramp(nt, stops, interp='LINEAR', loc=(0, 0)):
    node = nt.nodes.new('ShaderNodeValToRGB')
    node.location = loc
    cr = node.color_ramp
    cr.interpolation = interp
    while len(cr.elements) < len(stops):
        cr.elements.new(0.5)
    for el, (pos, col) in zip(cr.elements, stops):
        el.position = pos
        el.color = col
    return node


def _math(nt, op, a=None, b=None, c=None):
    node = nt.nodes.new('ShaderNodeMath')
    node.operation = op
    for i, v in enumerate((a, b, c)):
        if v is None:
            continue
        if isinstance(v, (int, float)):
            node.inputs[i].default_value = v
        else:
            nt.links.new(v, node.inputs[i])
    return node.outputs[0]


def _emission(nt, bsdf, color_sock, strength):
    _link(nt, color_sock, _in(bsdf, "Emission Color", "Emission"))
    _set(_in(bsdf, "Emission Strength"), strength)


def mat_dark_metal(name, solid, dark, rim, metallic, r_lo, r_hi, noise_scale, bump):
    """Тёмный металл: оттенок по краю (Layer Weight), шум шероховатости, лёгкий bump."""
    mat, nt, bsdf = _new_material(name, solid, metallic, (r_lo + r_hi) / 2)
    tc = nt.nodes.new('ShaderNodeTexCoord')
    noise = nt.nodes.new('ShaderNodeTexNoise')
    _set(_in(noise, "Scale"), noise_scale)
    _set(_in(noise, "Detail"), 6.0)
    _link(nt, _out(tc, "Object"), _in(noise, "Vector"))
    rough = _ramp(nt, [(0.35, (r_lo,) * 3 + (1,)), (0.70, (r_hi,) * 3 + (1,))])
    _link(nt, _out(noise, "Fac"), rough.inputs[0])
    _link(nt, rough.outputs[0], _in(bsdf, "Roughness"))
    lw = nt.nodes.new('ShaderNodeLayerWeight')
    _set(_in(lw, "Blend"), 0.35)
    tint = _ramp(nt, [(0.0, dark), (1.0, rim)])
    _link(nt, _out(lw, "Facing"), tint.inputs[0])
    _link(nt, tint.outputs[0], _in(bsdf, "Base Color"))
    bmp = nt.nodes.new('ShaderNodeBump')
    _set(_in(bmp, "Strength"), bump)
    _set(_in(bmp, "Distance"), 0.01)
    _link(nt, _out(noise, "Fac"), _in(bmp, "Height"))
    _link(nt, _out(bmp, "Normal"), _in(bsdf, "Normal"))
    return mat


COSMIC_STOPS = [(0.00, (0.10, 0.02, 0.35, 1)), (0.35, (0.45, 0.10, 0.95, 1)),
                (0.62, (0.75, 0.35, 1.00, 1)), (0.85, (0.10, 0.85, 0.90, 1)),
                (1.00, (0.55, 1.00, 0.95, 1))]


def mat_cosmic_edge():
    """Градиент фиолетовый -> бирюзовый вдоль UV.U + туманность (Noise) + звёзды (Voronoi)."""
    mat, nt, bsdf = _new_material("MAT_Scythe_CosmicEdge", (0.45, 0.20, 0.95, 1), 0.3, 0.15)
    uv = nt.nodes.new('ShaderNodeUVMap')
    uv.uv_map = "UVMap"
    sep = nt.nodes.new('ShaderNodeSeparateXYZ')
    _link(nt, uv.outputs[0], sep.inputs[0])
    noise = nt.nodes.new('ShaderNodeTexNoise')
    _set(_in(noise, "Scale"), 4.0)
    _set(_in(noise, "Detail"), 4.0)
    _link(nt, uv.outputs[0], _in(noise, "Vector"))
    f = _math(nt, 'MULTIPLY', _out(sep, "X"), 0.75)
    f = _math(nt, 'MULTIPLY_ADD', _out(sep, "Y"), 0.25, f)
    f = _math(nt, 'MULTIPLY_ADD', _out(noise, "Fac"), 0.35, f)
    f = _math(nt, 'ADD', f, -0.17)
    neb = _ramp(nt, COSMIC_STOPS)
    _link(nt, f, neb.inputs[0])
    # звёздная крошка
    mp = nt.nodes.new('ShaderNodeMapping')
    _set(_in(mp, "Scale"), (70.0, 7.0, 1.0))
    _link(nt, uv.outputs[0], _in(mp, "Vector"))
    vor = nt.nodes.new('ShaderNodeTexVoronoi')
    _link(nt, mp.outputs[0], _in(vor, "Vector"))
    stars = _ramp(nt, [(0.0, (3, 3, 3, 1)), (0.12, (0, 0, 0, 1))])
    _link(nt, _out(vor, "Distance"), stars.inputs[0])
    add = nt.nodes.new('ShaderNodeVectorMath')
    add.operation = 'ADD'
    _link(nt, neb.outputs[0], add.inputs[0])
    _link(nt, stars.outputs[0], add.inputs[1])
    _link(nt, neb.outputs[0], _in(bsdf, "Base Color"))
    _emission(nt, bsdf, add.outputs[0], 0.9)
    return mat


def mat_fx_ribbon():
    mat, nt, bsdf = _new_material("MAT_Scythe_FX_Ribbon", (0.30, 0.90, 0.95, 1), 0.0, 0.30)
    uv = nt.nodes.new('ShaderNodeUVMap')
    uv.uv_map = "UVMap"
    sep = nt.nodes.new('ShaderNodeSeparateXYZ')
    _link(nt, uv.outputs[0], sep.inputs[0])
    ramp = _ramp(nt, [(0.0, (0.10, 0.90, 0.90, 1)), (0.45, (0.50, 0.20, 1.00, 1)),
                      (0.80, (0.80, 0.40, 1.00, 1)), (1.0, (0.20, 0.95, 0.95, 1))])
    _link(nt, _out(sep, "X"), ramp.inputs[0])
    _link(nt, ramp.outputs[0], _in(bsdf, "Base Color"))
    _emission(nt, bsdf, ramp.outputs[0], 1.1)
    return mat


def mat_fx_spark():
    """Цвет осколка по атрибуту fx_rand: бирюза / фиолет / тёплая искра."""
    mat, nt, bsdf = _new_material("MAT_Scythe_FX_Spark", (0.75, 0.50, 1.00, 1), 0.0, 0.25)
    attr = nt.nodes.new('ShaderNodeAttribute')
    attr.attribute_name = "fx_rand"
    ramp = _ramp(nt, [(0.0, (0.15, 0.95, 0.90, 1)), (0.45, (0.60, 0.25, 1.00, 1)),
                      (0.80, (1.00, 0.45, 0.30, 1))], interp='CONSTANT')
    _link(nt, _out(attr, "Fac"), ramp.inputs[0])
    _link(nt, ramp.outputs[0], _in(bsdf, "Base Color"))
    _emission(nt, bsdf, ramp.outputs[0], 2.0)
    return mat


def build_materials():
    return {
        "shaft":  mat_dark_metal("MAT_Scythe_Shaft", (0.05, 0.05, 0.07, 1),
                                 (0.020, 0.020, 0.030, 1), (0.10, 0.09, 0.16, 1),
                                 0.9, 0.25, 0.45, 40.0, 0.05),
        "steel":  mat_dark_metal("MAT_Scythe_Steel", (0.55, 0.57, 0.62, 1),
                                 (0.30, 0.31, 0.36, 1), (0.70, 0.72, 0.82, 1),
                                 1.0, 0.18, 0.32, 60.0, 0.03),
        "collar": mat_dark_metal("MAT_Scythe_Collar", (0.25, 0.25, 0.30, 1),
                                 (0.045, 0.045, 0.060, 1), (0.22, 0.20, 0.32, 1),
                                 1.0, 0.20, 0.40, 30.0, 0.10),
        "blade":  mat_dark_metal("MAT_Scythe_Blade", (0.10, 0.08, 0.18, 1),
                                 (0.030, 0.025, 0.055, 1), (0.28, 0.16, 0.55, 1),
                                 1.0, 0.12, 0.30, 8.0, 0.012),
        "edge":   mat_cosmic_edge(),
        "ribbon": mat_fx_ribbon(),
        "spark":  mat_fx_spark(),
    }


# ---------------------------------------------------------------------------
# ПРИМИТИВЫ-ПОСТРОИТЕЛИ (замкнутые оболочки)
# ---------------------------------------------------------------------------
def add_lathe(bm, profile, segs, phase_deg=0.0, scale_y=1.0):
    """Тело вращения вокруг Z. profile: [(z, r), ...] снизу вверх.
    r == 0 на конце -> полюс (острие); иначе торец закрывается n-гоном."""
    ph = math.radians(phase_deg)
    rings = []
    for z, r in profile:
        if r <= 1e-6:
            rings.append([bm.verts.new((0.0, 0.0, z))])
        else:
            rings.append([bm.verts.new((r * math.cos(ph + 2 * math.pi * i / segs),
                                        r * math.sin(ph + 2 * math.pi * i / segs) * scale_y,
                                        z)) for i in range(segs)])
    for a, b in zip(rings[:-1], rings[1:]):
        if len(a) == 1 and len(b) == 1:
            continue
        for i in range(segs):
            j = (i + 1) % segs
            if len(a) == 1:
                bm.faces.new((b[j], b[i], a[0]))
            elif len(b) == 1:
                bm.faces.new((a[i], a[j], b[0]))
            else:
                bm.faces.new((a[i], a[j], b[j], b[i]))
    if len(rings[0]) > 1:
        bm.faces.new(list(reversed(rings[0])))
    if len(rings[-1]) > 1:
        bm.faces.new(rings[-1])


def _bez(p, t):
    mt = 1.0 - t
    return p[0] * mt ** 3 + p[1] * (3 * mt * mt * t) + p[2] * (3 * mt * t * t) + p[3] * t ** 3


def _bez_tan(p, t):
    mt = 1.0 - t
    return ((p[1] - p[0]) * (3 * mt * mt) + (p[2] - p[1]) * (6 * mt * t)
            + (p[3] - p[2]) * (3 * t * t))


def add_horn(bm, ctrl, r0, flat=0.55, up=AXIS_Y, segs=4, samples=7, power=1.0):
    """Изогнутый клык/шип: сечение-ромб (segs=4) или многогранник, сужается в точку."""
    ctrl = [Vector(c) for c in ctrl]
    up = Vector(up).normalized()
    rings = []
    for i in range(samples):
        t = i / samples
        p = _bez(ctrl, t)
        tan = _bez_tan(ctrl, t).normalized()
        side = tan.cross(up)
        if side.length < 1e-5:
            side = tan.cross(AXIS_X)
        side.normalize()
        up2 = side.cross(tan).normalized()
        r = r0 * (1.0 - t) ** power
        rings.append([bm.verts.new(p + side * (math.cos(2 * math.pi * k / segs) * r)
                                   + up2 * (math.sin(2 * math.pi * k / segs) * r * flat))
                      for k in range(segs)])
    tip = bm.verts.new(_bez(ctrl, 1.0))
    _skin_rings(bm, rings, tip_end=tip)


def _skin_rings(bm, rings, tip_start=None, tip_end=None):
    """Соединяет кольца квадами; концы — острие (вершина) или торец (n-гон)."""
    n = len(rings[0])
    for a, b in zip(rings[:-1], rings[1:]):
        for k in range(n):
            k2 = (k + 1) % n
            bm.faces.new((a[k], a[k2], b[k2], b[k]))
    if tip_end is not None:
        for k in range(n):
            bm.faces.new((rings[-1][k], rings[-1][(k + 1) % n], tip_end))
    else:
        bm.faces.new(rings[-1])
    if tip_start is not None:
        for k in range(n):
            bm.faces.new((rings[0][(k + 1) % n], rings[0][k], tip_start))
    else:
        bm.faces.new(list(reversed(rings[0])))


def _apply_uv(bm, uv_of_vert):
    """Записывает UV-карту UVMap по словарю вершина -> (u, v)."""
    layer = bm.loops.layers.uv.get("UVMap") or bm.loops.layers.uv.new("UVMap")
    for f in bm.faces:
        for loop in f.loops:
            loop[layer].uv = uv_of_vert.get(loop.vert, (0.0, 0.0))


# ---------------------------------------------------------------------------
# ЛЕЗВИЕ: параметризация по длине дуги + силуэт
# ---------------------------------------------------------------------------
_BLADE_CTRL = [BLADE_P0, BLADE_P1, BLADE_P2, BLADE_P3]
_T_TAB, _S_TAB = [0.0], [0.0]
for _i in range(1, 601):
    _t = _i / 600
    _S_TAB.append(_S_TAB[-1] + (_bez(_BLADE_CTRL, _t) - _bez(_BLADE_CTRL, _T_TAB[-1])).length)
    _T_TAB.append(_t)
_BLADE_LEN = _S_TAB[-1]


def _t_of_s(s):
    target = s * _BLADE_LEN
    i = min(max(bisect_left(_S_TAB, target), 1), len(_S_TAB) - 1)
    s0, s1 = _S_TAB[i - 1], _S_TAB[i]
    k = 0.0 if s1 == s0 else (target - s0) / (s1 - s0)
    return _T_TAB[i - 1] + (_T_TAB[i] - _T_TAB[i - 1]) * k


def _smooth(e0, e1, x):
    x = min(max((x - e0) / (e1 - e0), 0.0), 1.0)
    return x * x * (3 - 2 * x)


def _semicircle(s, c, r, depth):
    d = (s - c) / r
    return depth * math.sqrt(1.0 - d * d) if abs(d) < 1.0 else 0.0


BACK_NOTCH = (0.200, 0.045, 0.15)    # полукруглая выемка на обухе (центр, радиус, глубина)
BACK_SPUR  = (0.250, 0.340, 0.14)    # зубец-барб за выемкой (начало, конец, высота)
EDGE_STEP  = (0.160, 0.035, 0.12)    # ступень на внутренней кромке
ROOT_HOOK_S = 0.08                   # где растёт крюк у основания


def back_offset(s):
    off = -_semicircle(s, *BACK_NOTCH)
    a, b, h = BACK_SPUR
    if a + 1e-4 < s <= b:
        off += h * (1.0 - (s - a) / (b - a))
    return off


def spine(s):
    """Гладкая основа лезвия без выемок: точка обуха, нормаль к кромке, ось толщины,
    касательная, базовая ширина."""
    t = _t_of_s(s)
    p = _bez(_BLADE_CTRL, t)
    tan = _bez_tan(_BLADE_CTRL, t).normalized()
    n = Vector((-tan.z, 0.0, tan.x))
    ang = math.radians(TWIST_DEG) * s ** 1.5
    nn = n * math.cos(ang) + AXIS_Y * math.sin(ang)
    yy = AXIS_Y * math.cos(ang) - n * math.sin(ang)
    w = BLADE_W * (1.0 - s) ** 0.75 * (0.55 + 0.45 * _smooth(0.0, 0.12, s))
    return p + AXIS_Y * (BEND_Y * s * s), nn, yy, tan, w


def blade_frame(s):
    p, nn, yy, tan, w = spine(s)
    boff = back_offset(s)
    width = max(w + boff - _semicircle(s, *EDGE_STEP), 0.0)
    back = p - nn * boff
    half_t = BLADE_HALF_T * (1.0 - 0.7 * s)
    split = 0.60 + 0.12 * s
    return back, nn, yy, width, half_t, split


def _blade_samples():
    ss = {round(i * 0.04, 4) for i in range(26) if i * 0.04 < 1.0}
    ss |= {round(0.12 + i * 0.012, 4) for i in range(21)}
    ss |= {0.165, 0.2, 0.245, 0.2499, 0.25, 0.93, 0.97, 0.99}
    return sorted(x for x in ss if x < 1.0)


MAIN_PROFILE = [(0.00, 0.40), (0.12, 1.00), (0.50, 0.72), (1.00, 0.90)]  # фаска обуха, дол, кант
EDGE_PROFILE = [(0.00, 0.97), (0.45, 0.55), (1.00, 0.00)]                # скос к кромке


def build_blade_strip(bm, part):
    rings, uv = [], {}
    for s in _blade_samples():
        back, nn, yy, width, ht, split = blade_frame(s)
        if part == "main":
            u0, u1, prof = 0.0, split, MAIN_PROFILE
        else:
            u0, u1, prof = split - 0.01, 1.0, EDGE_PROFILE
        top, bot = [], []
        for a, f in prof:
            u = u0 + (u1 - u0) * a
            y = max(f * ht, EDGE_MIN_T)
            base = back + nn * (width * u)
            vt, vb = bm.verts.new(base + yy * y), bm.verts.new(base - yy * y)
            uv[vt] = uv[vb] = (s, a)          # U вдоль лезвия, V поперёк (зеркально)
            top.append(vt)
            bot.append(vb)
        rings.append(top + bot[::-1])
    tip = bm.verts.new(blade_frame(1.0)[0])
    uv[tip] = (1.0, 0.5)
    _skin_rings(bm, rings, tip_end=tip)
    return uv


def build_blade_main():
    bm = bmesh.new()
    uv = build_blade_strip(bm, "main")
    back, nn, yy, width, ht, split = blade_frame(ROOT_HOOK_S)
    e = back + nn * (width * 0.80)
    add_horn(bm, [e - nn * 0.06,
                  e + nn * 0.18,
                  e + nn * 0.30 + AXIS_X * 0.18,
                  e + nn * 0.24 + AXIS_X * 0.38 + AXIS_Z * 0.02],
             r0=0.085, flat=0.5, up=AXIS_Y, segs=6, samples=8)
    _apply_uv(bm, uv)
    return bm


def build_blade_edge():
    bm = bmesh.new()
    _apply_uv(bm, build_blade_strip(bm, "edge"))
    return bm


# ---------------------------------------------------------------------------
# ДРЕВКО, КОЛЬЦА, НАКОНЕЧНИК, УЗЕЛ
# ---------------------------------------------------------------------------
SHAFT_R = 0.066
WRAP_ZONES = [(-1.20, -0.62, 6), (0.55, 1.35, 8)]


def build_shaft():
    prof = [(-2.45, SHAFT_R)]
    for z0, z1, n in WRAP_ZONES:
        step = (z1 - z0) / n
        prof.append((z0 - 0.01, SHAFT_R))
        for k in range(n):
            prof.append((z0 + k * step, SHAFT_R + 0.002))
            prof.append((z0 + (k + 0.5) * step, SHAFT_R + 0.011))
        prof.append((z1, SHAFT_R + 0.002))
        prof.append((z1 + 0.01, SHAFT_R))
    prof.append((1.80, SHAFT_R))
    bm = bmesh.new()
    add_lathe(bm, prof, SHAFT_SEGS)
    return bm


def build_rings():
    bm = bmesh.new()
    ri = SHAFT_R + 0.001
    for z, r, h, double in [(-2.30, 0.092, 0.11, True), (-1.27, 0.086, 0.06, False),
                            (-0.55, 0.088, 0.06, False), (0.48, 0.088, 0.06, False),
                            (1.42, 0.090, 0.10, True), (1.62, 0.084, 0.05, False)]:
        z0, z1, c = z - h / 2, z + h / 2, 0.022
        if double:
            prof = [(z0 - c, ri), (z0, r), (z - 0.012, r), (z - 0.004, r - 0.012),
                    (z + 0.004, r - 0.012), (z + 0.012, r), (z1, r), (z1 + c, ri)]
        else:
            prof = [(z0 - c, ri), (z0, r), (z1, r), (z1 + c, ri)]
        add_lathe(bm, prof, SHAFT_SEGS)
    return bm


def build_pommel():
    bm = bmesh.new()
    add_lathe(bm, [(-2.40, SHAFT_R + 0.002), (-2.46, 0.085), (-2.52, 0.105),
                   (-2.58, 0.105), (-2.61, 0.085), (-2.63, 0.085), (-2.645, 0.105),
                   (-2.695, 0.105), (-2.71, 0.085), (-2.74, 0.055)], SHAFT_SEGS)
    add_lathe(bm, [(-2.72, 0.05), (-2.77, 0.13), (-2.81, 0.15), (-2.87, 0.115),
                   (-3.28, 0.0)], 4, phase_deg=0.0, scale_y=0.55)
    return bm


def build_collar():
    bm = bmesh.new()
    add_lathe(bm, [(1.68, SHAFT_R), (1.74, 0.075), (1.90, 0.115), (1.95, 0.118),
                   (1.96, 0.135), (2.00, 0.135), (2.01, 0.125), (2.24, 0.160),
                   (2.40, 0.165), (2.44, 0.178), (2.58, 0.168), (2.62, 0.150),
                   (2.70, 0.130), (2.80, 0.070), (2.84, 0.050), (2.93, 0.0)],
              COLLAR_SEGS, phase_deg=22.5)
    add_lathe(bm, [(2.26, 0.15), (2.29, 0.225), (2.36, 0.225), (2.40, 0.15)], 16)
    add_lathe(bm, [(2.57, 0.14), (2.595, 0.185), (2.645, 0.185), (2.67, 0.14)], 16)
    for i in range(4):
        a = math.radians(45 + 90 * i)
        d = Vector((math.cos(a), math.sin(a), 0.0))
        tang = Vector((-math.sin(a), math.cos(a), 0.0))
        b = d * 0.19 + AXIS_Z * 2.31
        add_horn(bm, [b, b + d * 0.12 + AXIS_Z * 0.03, b + d * 0.19 - AXIS_Z * 0.12,
                      b + d * 0.12 - AXIS_Z * 0.34],
                 r0=0.045, flat=0.55, up=tang, segs=4, samples=6)
    for i in range(4):
        a = math.radians(45 + 90 * i)
        d = Vector((math.cos(a), math.sin(a), 0.0))
        tang = Vector((-math.sin(a), math.cos(a), 0.0))
        b = d * 0.16 + AXIS_Z * 2.62
        add_horn(bm, [b, b + d * 0.08 + AXIS_Z * 0.03, b + d * 0.12 + AXIS_Z * 0.10,
                      b + d * 0.09 + AXIS_Z * 0.20],
                 r0=0.03, flat=0.6, up=tang, segs=4, samples=4)
    for sy in (1.0, -1.0):
        add_horn(bm, [(-0.08, 0.11 * sy, 2.55), (-0.28, 0.13 * sy, 2.68),
                      (-0.45, 0.11 * sy, 2.66), (-0.64, 0.085 * sy, 2.60)],
                 r0=0.05, flat=0.5, up=AXIS_Y, segs=4, samples=7)
    add_horn(bm, [(0.10, 0, 2.55), (0.30, 0, 2.62), (0.48, 0, 2.78), (0.55, 0, 3.00)],
             r0=0.065, flat=0.55, up=AXIS_Y, segs=6, samples=8)
    return bm


# ---------------------------------------------------------------------------
# FX: ЛЕНТЫ И ИСКРЫ
# ---------------------------------------------------------------------------
def build_ribbons():
    """Объёмные ленты с сечением-линзой: сужаются к концам в острия, закручиваются."""
    bm = bmesh.new()
    uv = {}
    for side, s0, s1, d0, d1, amp, waves, yoff, width, twist in RIBBONS:
        n = RIBBON_SAMPLES
        path = []
        for i in range(n + 1):
            t = i / n
            p, nn, yy, tan, w = spine(s0 + (s1 - s0) * t)
            d = d0 + (d1 - d0) * t + amp * math.sin(waves * math.pi * t)
            c = p + nn * (w + d) if side == "edge" else p - nn * d
            path.append((c + yy * yoff, yy))
        rings = []
        for i in range(1, n):
            t = i / n
            c, yy = path[i]
            tan = (path[i + 1][0] - path[i - 1][0]).normalized()
            lat = tan.cross(yy).normalized()          # ширина в плоскости лезвия
            up = lat.cross(tan).normalized()          # толщина
            ang = math.radians(twist) * t
            sd = lat * math.cos(ang) + up * math.sin(ang)
            ud = up * math.cos(ang) - lat * math.sin(ang)
            hw = width * math.sin(math.pi * t) ** 0.6 + 0.004
            ht = max(0.22 * hw, 0.008)
            ring = [bm.verts.new(c + sd * hw), bm.verts.new(c + ud * ht),
                    bm.verts.new(c - sd * hw), bm.verts.new(c - ud * ht)]
            for v, vv in zip(ring, (0.0, 0.5, 1.0, 0.5)):
                uv[v] = (t, vv)
            rings.append(ring)
        tip0 = bm.verts.new(path[0][0])
        tip1 = bm.verts.new(path[-1][0])
        uv[tip0], uv[tip1] = (0.0, 0.5), (1.0, 0.5)
        _skin_rings(bm, rings, tip_start=tip0, tip_end=tip1)
    _apply_uv(bm, uv)
    return bm


def _add_shard(bm, layer, c, direction, length, width, value):
    """Осколок-бипирамида: 6 вершин, 8 треугольников."""
    d = direction.normalized()
    a = d.orthogonal().normalized()
    b = d.cross(a).normalized()
    front = bm.verts.new(c + d * (length * 0.6))
    rear = bm.verts.new(c - d * (length * 0.4))
    ring = [bm.verts.new(c + a * width), bm.verts.new(c + b * width * 0.6),
            bm.verts.new(c - a * width), bm.verts.new(c - b * width * 0.6)]
    for k in range(4):
        k2 = (k + 1) % 4
        bm.faces.new((ring[k], ring[k2], front))
        bm.faces.new((ring[k2], ring[k], rear))
    for v in ring + [front, rear]:
        v[layer] = value


def build_sparks():
    """Ограниченное число осколков, разнесённых вокруг лезвия (детерминированно)."""
    rng = random.Random(SPARK_SEED)
    bm = bmesh.new()
    layer = bm.verts.layers.float.new("fx_rand")
    placed, tries = [], 0
    while len(placed) < SPARK_COUNT and tries < 2000:
        tries += 1
        s = rng.uniform(0.05, 0.97)
        p, nn, yy, tan, w = spine(s)
        side = "edge" if rng.random() < 0.7 else "back"
        d = rng.uniform(0.18, 0.80) * (1.0 - 0.35 * s)
        c = p + nn * (w + d) if side == "edge" else p - nn * d
        c = c + yy * rng.uniform(-0.25, 0.25)
        if any((c - q).length < 0.24 for q in placed):
            continue
        placed.append(c)
        length = rng.uniform(0.08, 0.17)
        jitter = Vector((rng.uniform(-0.7, 0.7), rng.uniform(-0.4, 0.4), rng.uniform(-0.7, 0.7)))
        _add_shard(bm, layer, c, tan + jitter, length, length * rng.uniform(0.28, 0.40),
                   rng.random())
    return bm


# ---------------------------------------------------------------------------
# СБОРКА
# ---------------------------------------------------------------------------
def smooth_by_angle(me, deg=32.0):
    for p in me.polygons:
        p.use_smooth = True
    if hasattr(me, "set_sharp_from_angle"):          # Blender 4.1+
        me.set_sharp_from_angle(angle=math.radians(deg))
    elif hasattr(me, "use_auto_smooth"):             # Blender <= 4.0
        me.use_auto_smooth = True
        me.auto_smooth_angle = math.radians(deg)
    else:
        for p in me.polygons:
            p.use_smooth = False


def make_object(name, bm, mat, col, smooth=True):
    bmesh.ops.dissolve_degenerate(bm, dist=1e-6, edges=bm.edges[:])
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])   # нормали наружу
    bmesh.ops.transform(bm, matrix=GLOBAL_MATRIX, verts=bm.verts[:])
    me = bpy.data.meshes.new(name)
    bm.to_mesh(me)
    bm.free()
    me.validate(clean_customdata=False)
    me.update()
    me.materials.append(mat)
    if smooth:
        smooth_by_angle(me)
    obj = bpy.data.objects.new(name, me)
    col.objects.link(obj)
    obj.location = (0.0, 0.0, 0.0)
    obj.rotation_euler = (0.0, 0.0, 0.0)
    obj.scale = (1.0, 1.0, 1.0)
    return obj


def build_fx(col, mats):
    if not (ADD_RIBBONS or ADD_SPARKS):
        return
    fx = bpy.data.collections.new(FX_COLLECTION_NAME)
    col.children.link(fx)
    if ADD_RIBBONS:
        make_object("FX_Ribbons", build_ribbons(), mats["ribbon"], fx)
    if ADD_SPARKS:
        make_object("FX_Sparks", build_sparks(), mats["spark"], fx, smooth=False)


def report(col):
    objs = [o for o in col.all_objects if o.type == 'MESH']
    pts = [v.co for o in objs for v in o.data.vertices]
    size = Vector((max(p.x for p in pts) - min(p.x for p in pts),
                   max(p.y for p in pts) - min(p.y for p in pts),
                   max(p.z for p in pts) - min(p.z for p in pts)))
    tris = {o.name: sum(len(p.vertices) - 2 for p in o.data.polygons) for o in objs}
    print("[Scythe] OK: %d objects in '%s'" % (len(objs), COLLECTION_NAME))
    print("[Scythe] Bounds (studs): X=%.2f  Y=%.2f  Z=%.2f" % tuple(size))
    for name, n in tris.items():
        print("[Scythe]   %-12s tris=%d" % (name, n))
    base = sum(n for name, n in tris.items() if name in PART_NAMES)
    print("[Scythe] Tris: weapon=%d, with FX=%d" % (base, sum(tris.values())))


def main():
    mats = build_materials()
    col = bpy.data.collections.get(COLLECTION_NAME)
    if REGENERATE_FX_ONLY and col:
        cleanup_fx()
    else:
        cleanup_all()
        col = bpy.data.collections.new(COLLECTION_NAME)
        bpy.context.scene.collection.children.link(col)
        make_object("Shaft_Body",  build_shaft(),      mats["shaft"],  col)
        make_object("Shaft_Rings", build_rings(),      mats["steel"],  col)
        make_object("Pommel_Tip",  build_pommel(),     mats["steel"],  col)
        make_object("Collar_Base", build_collar(),     mats["collar"], col)
        make_object("Blade_Main",  build_blade_main(), mats["blade"],  col)
        make_object("Blade_Edge",  build_blade_edge(), mats["edge"],   col)
    build_fx(col, mats)

    screen = getattr(bpy.context, "screen", None)
    if screen:
        for area in screen.areas:
            if area.type == 'VIEW_3D':
                for space in area.spaces:
                    if space.type == 'VIEW_3D' and space.shading.type == 'SOLID':
                        space.shading.color_type = 'MATERIAL'
    report(col)


if __name__ == "__main__":
    main()
