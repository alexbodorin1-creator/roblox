"""
«Стальной клинок» (SteelBlade, тир 2, магазин) для Roblox — генерация в Blender.

Запуск (без интерфейса):
    blender --background --factory-startup --python blender_scripts/sword_steel.py
    blender -b --factory-startup --python blender_scripts/sword_steel.py -- --out assets/models/sword_steel --no-render

Что делает:
  * строит 4 детали: Blade, Guard, Grip, Pommel (чистый bmesh, без модификаторов);
      Blade  — клинок с рикассо, широким долом и ребром жёсткости к острию, острый кончик;
      Guard  — центральный блок (экюссон) + упоры-лангеты на клинок + изогнутые к клинку
               дужки с шариками на концах + верхнее кольцо-обойма рукояти;
      Grip   — бочкообразная рукоять со спиральной кожаной обмоткой (нахлёст ремня);
      Pommel — граненое навершие-диск с выпуклым центром, шейка и нижняя обойма;
  * 1 единица Blender = 1 стад Roblox; клинок смотрит по +Z (вверх);
  * точка хвата (центр рукояти) — в начале координат, у всех деталей origin = (0, 0, 0),
    scale 1 / rotation 0 (трансформации «применены» по построению);
  * материалы: Steel_Blade (сталь), Metal_Fittings (тёмный металл гарды/навершия),
    Leather_Dark (тёмная кожа обмотки); цвета — от Weapons.SteelBlade.Look;
  * экспортирует:
      sword_steel.fbx          — 4 отдельных меша (Model из 4 MeshPart в Studio)
      sword_steel_single.fbx   — один объединённый меш "Sword_Steel" (один MeshPart)
      sword_steel.blend        — исходник для ручной доработки
      sword_steel_preview.png  — превью
  * экспорт по рекомендациям Roblox: Apply Scalings = FBX Unit Scale, Forward = Z, Up = Y.
"""

import argparse
import math
import os
import sys

import bmesh
import bpy
from mathutils import Euler, Matrix, Vector

# ---------------------------------------------------------------------------
# Размеры (стады)
# ---------------------------------------------------------------------------

GRIP_LEN = 0.78  # рукоять (под одну руку + запас)
GRIP_R = 0.066  # радиус рукояти без обмотки
GRIP_SWELL = 0.08  # «бочка»: рукоять толще в середине на 8 %
WRAP_H = 0.010  # высота ступеньки кожаного ремня
WRAP_TURNS = 8.0

FERRULE_R = 0.088  # металлические обоймы на концах рукояти
FERRULE_H = 0.045

ECU_W = 0.30  # центральный блок гарды (X)
ECU_D = 0.20  # толщина блока (Y)
ECU_H = 0.19  # высота блока (Z, вдоль клинка)
QUILLON_X = 0.60  # конец дужки от оси
QUILLON_R0 = (0.062, 0.058)  # полуоси сечения дужки у блока (Y, Z)
QUILLON_R1 = (0.040, 0.036)  # полуоси на конце
QUILLON_RISE = 0.07  # изгиб дужек к клинку
KNOB_R = 0.062
LANGET_LEN = 0.17  # упоры на плоскостях клинка
LANGET_W = 0.15
LANGET_T = 0.022

BLADE_LEN = 3.20
BLADE_HW = 0.170  # половина ширины у гарды
BLADE_NARROW = 0.80  # к началу острия клинок сужается до 80 %
BLADE_T = 0.100  # толщина у гарды
BLADE_T_TIP = 0.050  # толщина у острия
BLADE_EDGE_T = 0.55  # толщина у начала скоса кромки относительно полной
BLADE_CHAMFER = 0.050  # ширина режущей кромки (скоса)
TIP_LEN = 0.85
TIP_POWER = 1.35  # >1 — выпуклое (листовидное) остриё, кончик острый

RICASSO = 0.13  # без дола у гарды
FULLER_HW = 0.042  # полуширина дола
FULLER_DEPTH = 0.020
FULLER_END = 2.05
RIDGE_H = 0.010  # высота ребра жёсткости после дола и до острия

POMMEL_R = 0.150  # навершие-диск
POMMEL_T = 0.115
POMMEL_SIDES = 10
POMMEL_BOSS_R = 0.060
NECK_LEN = 0.05

Z_GRIP_TOP = GRIP_LEN / 2
Z_GUARD_TOP = Z_GRIP_TOP + ECU_H
Z_GUARD_MID = Z_GRIP_TOP + ECU_H / 2
Z_BLADE_BASE = Z_GUARD_TOP - 0.02  # клинок заходит в гарду (без щели)
Z_POMMEL = -GRIP_LEN / 2 - NECK_LEN - POMMEL_R * 0.92


def srgb(r, g, b):
    """sRGB 0..255 → линейный цвет Blender."""

    def ch(c):
        c /= 255.0
        return c / 12.92 if c <= 0.04045 else ((c + 0.055) / 1.055) ** 2.4

    return (ch(r), ch(g), ch(b), 1.0)


# name: (color, roughness, metallic)
COLORS = {
    "Steel_Blade": (srgb(222, 228, 236), 0.28, 1.0),  # Weapons.SteelBlade.Look.BladeColor
    "Metal_Fittings": (srgb(96, 98, 110), 0.42, 1.0),  # Weapons.SteelBlade.Look.GuardColor
    "Leather_Dark": (srgb(46, 34, 28), 0.85, 0.0),
}


# ---------------------------------------------------------------------------
# Утилиты
# ---------------------------------------------------------------------------


def parse_args():
    argv = sys.argv[sys.argv.index("--") + 1 :] if "--" in sys.argv else []
    here = os.path.dirname(os.path.abspath(__file__))
    default_out = os.path.normpath(os.path.join(here, "..", "assets", "models", "sword_steel"))
    p = argparse.ArgumentParser()
    p.add_argument("--out", default=default_out)
    p.add_argument("--no-render", action="store_true")
    return p.parse_args(argv)


def clear_scene():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    scene = bpy.context.scene
    scene.unit_settings.system = "METRIC"
    scene.unit_settings.scale_length = 1.0


def material(name):
    color, rough, metal = COLORS[name]
    mat = bpy.data.materials.new(name)
    if bpy.app.version < (5, 0, 0):
        mat.use_nodes = True
    bsdf = None
    if mat.node_tree:
        bsdf = next((n for n in mat.node_tree.nodes if n.type == "BSDF_PRINCIPLED"), None)
    if bsdf:
        bsdf.inputs["Base Color"].default_value = color
        bsdf.inputs["Roughness"].default_value = rough
        bsdf.inputs["Metallic"].default_value = metal
    mat.diffuse_color = color
    mat.roughness = rough
    mat.metallic = metal
    return mat


def add_piece(bm, piece):
    """Чистит отдельную деталь (дубли вершин, нормали) и добавляет её в общий bmesh."""
    bmesh.ops.remove_doubles(piece, verts=piece.verts, dist=1e-6)
    bmesh.ops.recalc_face_normals(piece, faces=piece.faces)
    tmp = bpy.data.meshes.new("_tmp")
    piece.to_mesh(tmp)
    piece.free()
    bm.from_mesh(tmp)
    bpy.data.meshes.remove(tmp)


def finish(bm, name, mat, smooth_angle=35.0):
    """bmesh → объект: нормали наружу, сглаживание по углу, материал."""
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    mesh = bpy.data.meshes.new(name)
    bm.to_mesh(mesh)
    bm.free()
    mesh.materials.append(mat)
    obj = bpy.data.objects.new(name, mesh)
    bpy.context.scene.collection.objects.link(obj)

    for poly in mesh.polygons:
        poly.use_smooth = True
    limit = math.radians(smooth_angle)
    mesh.update()
    bm2 = bmesh.new()
    bm2.from_mesh(mesh)
    for e in bm2.edges:
        if len(e.link_faces) == 2 and e.calc_face_angle(0.0) > limit:
            e.smooth = False
    bm2.to_mesh(mesh)
    bm2.free()
    mesh.update()
    return obj


def loft(bm, rings, top_point=None, bottom_point=None):
    """Соединяет кольца вершин (одинаковой длины) квадами, закрывает торцы."""
    vrings = [[bm.verts.new(co) for co in ring] for ring in rings]
    n = len(rings[0])
    for a, b in zip(vrings, vrings[1:]):
        for i in range(n):
            j = (i + 1) % n
            bm.faces.new((a[i], a[j], b[j], b[i]))
    if bottom_point is not None:
        c = bm.verts.new(bottom_point)
        r = vrings[0]
        for i in range(n):
            bm.faces.new((r[(i + 1) % n], r[i], c))
    else:
        bm.faces.new(list(reversed(vrings[0])))
    if top_point is not None:
        c = bm.verts.new(top_point)
        r = vrings[-1]
        for i in range(n):
            bm.faces.new((r[i], r[(i + 1) % n], c))
    else:
        bm.faces.new(vrings[-1])
    return vrings


def cylinder(radius, depth, segments, center, axis="Z", radius2=None, bevel=0.0):
    """Отдельная деталь-цилиндр (или усечённый конус) вдоль оси, с фаской по рёбрам торцов."""
    piece = bmesh.new()
    bmesh.ops.create_cone(
        piece,
        cap_ends=True,
        cap_tris=False,
        segments=segments,
        radius1=radius,
        radius2=radius if radius2 is None else radius2,
        depth=depth,
    )
    if bevel > 0:
        # рёбра между торцом (n-угольник) и боковой стенкой
        cap_edges = [e for e in piece.edges if any(len(f.verts) > 4 for f in e.link_faces)]
        bmesh.ops.bevel(
            piece, geom=cap_edges, offset=bevel, offset_type="OFFSET", segments=2,
            profile=0.5, affect="EDGES", clamp_overlap=True,
        )
    if axis == "Y":
        bmesh.ops.rotate(piece, verts=piece.verts, cent=(0, 0, 0), matrix=Matrix.Rotation(math.radians(90), 3, "X"))
    bmesh.ops.translate(piece, verts=piece.verts, vec=Vector(center))
    return piece


# ---------------------------------------------------------------------------
# Клинок
# ---------------------------------------------------------------------------


def blade_profile(s):
    """Полуширина и полутолщина клинка на расстоянии s от основания."""
    taper_start = BLADE_LEN - TIP_LEN
    narrow = 1.0 - (1.0 - BLADE_NARROW) * min(s / taper_start, 1.0)
    if s <= taper_start:
        hw = BLADE_HW * narrow
    else:
        u = min((s - taper_start) / TIP_LEN, 1.0)
        hw = BLADE_HW * BLADE_NARROW * max(1.0 - u**TIP_POWER, 0.0)
    t = BLADE_T + (BLADE_T_TIP - BLADE_T) * (s / BLADE_LEN)
    return hw, t / 2


def smooth_ramp(x):
    x = max(0.0, min(1.0, x))
    return 0.5 - 0.5 * math.cos(math.pi * x)


def center_offset(s):
    """>0 — дол (углубление по центру), <0 — ребро жёсткости (выпуклость)."""
    ramp = 0.12
    if s < FULLER_END:
        return FULLER_DEPTH * smooth_ramp(min((s - RICASSO) / ramp, (FULLER_END - s) / ramp))
    return -RIDGE_H * smooth_ramp((s - FULLER_END - 0.05) / 0.25)


def make_blade(mat):
    bm = bmesh.new()
    rings = []
    straight = BLADE_LEN - TIP_LEN
    samples = [i / 32 * straight for i in range(33)]
    samples += [straight + TIP_LEN * (1 - math.cos(math.pi / 2 * i / 18)) for i in range(1, 18)]
    for s in samples:
        hw, ht = blade_profile(s)
        c = min(BLADE_CHAMFER, hw * 0.45)
        g = min(FULLER_HW, hw * 0.25)
        d = center_offset(s)
        if d < 0:  # ребро жёсткости уже на узком острие — пропорционально уже
            d *= min(hw / (BLADE_HW * BLADE_NARROW), 1.0)
        he = ht * BLADE_EDGE_T
        z = Z_BLADE_BASE + s
        # 12 вершин: кромка, скос, край дола, центр — сверху (+Y) и снизу (−Y).
        ring = [
            (hw, 0.0, z),
            (hw - c, he, z),
            (g, ht, z),
            (0.0, ht - d, z),
            (-g, ht, z),
            (-hw + c, he, z),
            (-hw, 0.0, z),
            (-hw + c, -he, z),
            (-g, -ht, z),
            (0.0, -ht + d, z),
            (g, -ht, z),
            (hw - c, -he, z),
        ]
        rings.append([Vector(v) for v in ring])
    loft(bm, rings, top_point=Vector((0.0, 0.0, Z_BLADE_BASE + BLADE_LEN)))
    bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=1e-6)
    return finish(bm, "Blade", mat, smooth_angle=8.0)  # дол, ребро и скосы — чёткими гранями


# ---------------------------------------------------------------------------
# Гарда
# ---------------------------------------------------------------------------


def ecusson():
    piece = bmesh.new()
    bmesh.ops.create_cube(piece, size=1.0)
    for v in piece.verts:
        # низ блока чуть уже — «трапеция» читается лучше
        k = 0.82 if v.co.z < 0 else 1.0
        v.co.x *= ECU_W * k
        v.co.y *= ECU_D
        v.co.z = v.co.z * ECU_H + Z_GUARD_MID
    bmesh.ops.bevel(
        piece, geom=list(piece.edges), offset=0.022, offset_type="OFFSET", segments=2,
        profile=0.5, affect="EDGES", clamp_overlap=True,
    )
    return piece


def langet(side):
    """Упор-лангета: заострённая пластина на плоскости клинка (side = +1 / −1 по Y)."""
    piece = bmesh.new()
    z0 = Z_GUARD_TOP - 0.03
    z1 = Z_GUARD_TOP + LANGET_LEN
    hw = LANGET_W / 2
    outline = [(-hw, z0), (hw, z0), (hw * 0.55, z1 - 0.06), (0.0, z1), (-hw * 0.55, z1 - 0.06)]
    y0 = BLADE_T / 2 - 0.012  # чуть утоплена в клинок — без щели
    y1 = BLADE_T / 2 + LANGET_T
    # Сторона, обращённая к клинку, и внешняя — внешняя со скосом к краям.
    inner = [piece.verts.new((x, side * y0, z)) for x, z in outline]
    outer = [piece.verts.new((x * 0.85, side * y1, z if z <= z0 else z - 0.015)) for x, z in outline]
    n = len(outline)
    piece.faces.new(inner)
    piece.faces.new(list(reversed(outer)))
    for i in range(n):
        j = (i + 1) % n
        piece.faces.new((inner[i], inner[j], outer[j], outer[i]))
    return piece


def quillon(side):
    """Дужка гарды: эллиптическое сечение, сужается и изгибается к клинку, шарик на конце."""
    piece = bmesh.new()
    seg, steps = 12, 14
    x0 = ECU_W / 2 - 0.04  # начинается внутри блока
    rings = []
    for i in range(steps + 1):
        t = i / steps
        x = x0 + (QUILLON_X - x0) * t
        ry = QUILLON_R0[0] + (QUILLON_R1[0] - QUILLON_R0[0]) * t
        rz = QUILLON_R0[1] + (QUILLON_R1[1] - QUILLON_R0[1]) * t
        zc = Z_GUARD_MID - 0.015 + QUILLON_RISE * t * t
        ring = []
        for k in range(seg):
            a = k / seg * math.tau
            ring.append(Vector((side * x, math.cos(a) * ry, zc + math.sin(a) * rz)))
        rings.append(ring)
    loft(piece, rings)
    end_z = Z_GUARD_MID - 0.015 + QUILLON_RISE
    knob = bmesh.ops.create_uvsphere(piece, u_segments=16, v_segments=10, radius=KNOB_R)
    for v in knob["verts"]:
        v.co += Vector((side * (QUILLON_X + KNOB_R * 0.45), 0.0, end_z))
    return piece


def make_guard(mat):
    bm = bmesh.new()
    add_piece(bm, ecusson())
    for side in (1, -1):
        add_piece(bm, quillon(side))
        add_piece(bm, langet(side))
    # верхняя обойма рукояти (металл)
    add_piece(bm, cylinder(FERRULE_R, FERRULE_H, 20, (0, 0, Z_GRIP_TOP - FERRULE_H / 2 + 0.01), bevel=0.008))
    return finish(bm, "Guard", mat, smooth_angle=50.0)


# ---------------------------------------------------------------------------
# Рукоять
# ---------------------------------------------------------------------------


def make_grip(mat):
    """Спиральная обмотка кожаным ремнём: каждый виток ложится внахлёст на предыдущий."""
    bm = bmesh.new()
    seg, rows = 24, 72
    rings = []
    for r_i in range(rows + 1):
        t = r_i / rows
        z = -GRIP_LEN / 2 + t * GRIP_LEN
        swell = 1.0 + GRIP_SWELL * math.sin(math.pi * t)
        edge = min(t, 1 - t)
        fade = min(edge / 0.05, 1.0)
        ring = []
        for s_i in range(seg):
            a = s_i / seg * math.tau
            f = ((a / math.tau) + t * WRAP_TURNS) % 1.0  # фаза ремня 0..1
            strap = f**0.5  # ремень плавно поднимается и резко обрывается ступенькой
            r = GRIP_R * swell + WRAP_H * strap * fade
            ring.append(Vector((math.cos(a) * r, math.sin(a) * r * 0.92, z)))  # слегка овальная
        rings.append(ring)
    loft(bm, rings)
    bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=1e-6)
    return finish(bm, "Grip", mat, smooth_angle=60.0)


# ---------------------------------------------------------------------------
# Навершие
# ---------------------------------------------------------------------------


def make_pommel(mat):
    bm = bmesh.new()
    # граненый диск (ось — Y, плоскость диска совпадает с плоскостью клинка)
    add_piece(bm, cylinder(POMMEL_R, POMMEL_T, POMMEL_SIDES, (0, 0, Z_POMMEL), axis="Y", bevel=0.022))
    # выпуклый центр с обеих сторон
    add_piece(bm, cylinder(POMMEL_BOSS_R, POMMEL_T + 0.04, 16, (0, 0, Z_POMMEL), axis="Y",
                           radius2=POMMEL_BOSS_R, bevel=0.012))
    # шейка от рукояти к диску
    neck_top = -GRIP_LEN / 2 + 0.01
    neck_bot = Z_POMMEL + POMMEL_R * 0.8
    add_piece(bm, cylinder(0.050, neck_top - neck_bot, 16, (0, 0, (neck_top + neck_bot) / 2), radius2=0.062))
    # нижняя обойма рукояти
    add_piece(bm, cylinder(FERRULE_R, FERRULE_H, 20, (0, 0, -GRIP_LEN / 2 + FERRULE_H / 2 - 0.01), bevel=0.008))
    return finish(bm, "Pommel", mat, smooth_angle=40.0)


# ---------------------------------------------------------------------------
# Проверки, экспорт, превью
# ---------------------------------------------------------------------------


def check(objs):
    """Нормали наружу, замкнутость, трансформации."""
    ok = True
    for o in objs:
        bm = bmesh.new()
        bm.from_mesh(o.data)
        nm = sum(1 for e in bm.edges if len(e.link_faces) != 2)
        vol = bm.calc_volume(signed=True)
        bm.free()
        tr_ok = tuple(o.scale) == (1.0, 1.0, 1.0) and tuple(o.rotation_euler) == (0.0, 0.0, 0.0)
        print(f"[check] {o.name:7s} non-manifold edges {nm}, signed volume {vol:.4f}, transforms applied {tr_ok}")
        ok &= nm == 0 and vol > 0 and tr_ok
    print("[check] OK" if ok else "[check] ЕСТЬ ПРОБЛЕМЫ")
    return ok


def select_only(objs):
    bpy.ops.object.select_all(action="DESELECT")
    for o in objs:
        o.select_set(True)
    bpy.context.view_layer.objects.active = objs[0]


def export_fbx(path, objs):
    select_only(objs)
    bpy.ops.export_scene.fbx(
        filepath=path,
        use_selection=True,
        object_types={"MESH"},
        apply_unit_scale=True,
        apply_scale_options="FBX_SCALE_UNITS",  # рекомендация Roblox
        global_scale=1.0,
        axis_forward="Z",
        axis_up="Y",
        bake_space_transform=False,
        use_mesh_modifiers=True,
        mesh_smooth_type="FACE",
        use_tspace=False,
        add_leaf_bones=False,
        bake_anim=False,
        path_mode="COPY",
        embed_textures=True,
    )


def render_preview(path, objs):
    scene = bpy.context.scene
    scene.render.engine = "BLENDER_WORKBENCH"
    shading = scene.display.shading
    shading.light = "STUDIO"
    shading.color_type = "MATERIAL"
    shading.show_cavity = True
    shading.cavity_type = "WORLD"
    shading.show_specular_highlight = True
    shading.show_shadows = False
    scene.render.resolution_x = 1400
    scene.render.resolution_y = 900
    world = bpy.data.worlds.new("Preview")
    world.color = (0.30, 0.32, 0.36)  # тёмный фон — светлая сталь читается лучше
    scene.world = world
    scene.view_settings.view_transform = "Standard"

    lo = min(min(v.co.z for v in o.data.vertices) for o in objs)
    hi = max(max(v.co.z for v in o.data.vertices) for o in objs)
    center = Vector((0.0, 0.0, (lo + hi) / 2))
    pivot = bpy.data.objects.new("PreviewPivot", None)
    scene.collection.objects.link(pivot)
    for o in objs:
        o.parent = pivot
    rot = Euler((0.0, math.radians(-122), math.radians(14)))
    pivot.rotation_euler = rot
    pivot.location = -(rot.to_matrix() @ center)

    cam_data = bpy.data.cameras.new("PreviewCam")
    cam_data.type = "ORTHO"
    cam_data.ortho_scale = 4.9
    cam = bpy.data.objects.new("PreviewCam", cam_data)
    scene.collection.objects.link(cam)
    cam.location = (0.0, -10.0, 0.0)
    cam.rotation_euler = (math.radians(90), 0.0, 0.0)
    scene.camera = cam
    scene.render.filepath = path
    bpy.ops.render.render(write_still=True)

    for o in objs:
        o.parent = None
        o.matrix_world.identity()
    bpy.data.objects.remove(pivot)
    bpy.data.objects.remove(cam)


def report(objs):
    lo = Vector((1e9, 1e9, 1e9))
    hi = Vector((-1e9, -1e9, -1e9))
    total = 0
    print("[sword] детали (стады, оси Blender: Z — вдоль клинка):")
    for o in objs:
        olo = Vector([min(v.co[i] for v in o.data.vertices) for i in range(3)])
        ohi = Vector([max(v.co[i] for v in o.data.vertices) for i in range(3)])
        lo = Vector(map(min, lo, olo))
        hi = Vector(map(max, hi, ohi))
        size = ohi - olo
        center = (ohi + olo) / 2
        tris = sum(len(p.vertices) - 2 for p in o.data.polygons)
        total += tris
        print(
            f"  {o.name:7s} size {size.x:.3f} x {size.y:.3f} x {size.z:.3f}  "
            f"center ({center.x:.3f}, {center.y:.3f}, {center.z:.3f})  tris {tris}"
        )
    size = hi - lo
    center = (hi + lo) / 2
    print(f"[sword] весь меч: {size.x:.3f} x {size.y:.3f} x {size.z:.3f}; центр bbox ({center.x:.3f}, {center.y:.3f}, {center.z:.3f}); tris {total}")
    print(f"[sword] точка хвата (0,0,0) смещена от центра bbox на {-center.z:.3f} по оси клинка")


# ---------------------------------------------------------------------------


def main():
    args = parse_args()
    os.makedirs(args.out, exist_ok=True)
    clear_scene()

    mats = {name: material(name) for name in COLORS}
    blade = make_blade(mats["Steel_Blade"])
    guard = make_guard(mats["Metal_Fittings"])
    grip = make_grip(mats["Leather_Dark"])
    pommel = make_pommel(mats["Metal_Fittings"])
    parts = [blade, guard, grip, pommel]
    report(parts)
    check(parts)

    if not args.no_render:
        render_preview(os.path.join(args.out, "sword_steel_preview.png"), parts)

    export_fbx(os.path.join(args.out, "sword_steel.fbx"), parts)

    copies = []
    for o in parts:
        c = o.copy()
        c.data = o.data.copy()
        bpy.context.scene.collection.objects.link(c)
        copies.append(c)
    select_only(copies)
    bpy.ops.object.join()
    single = bpy.context.view_layer.objects.active
    single.name = "Sword_Steel"
    single.data.name = "Sword_Steel"
    export_fbx(os.path.join(args.out, "sword_steel_single.fbx"), [single])
    single.hide_set(True)
    single.hide_render = True

    bpy.context.preferences.filepaths.save_version = 0
    bpy.ops.wm.save_as_mainfile(filepath=os.path.join(args.out, "sword_steel.blend"))
    print("[sword] готово:", args.out)


if __name__ == "__main__":
    main()
