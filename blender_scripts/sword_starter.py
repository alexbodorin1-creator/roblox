"""
Стартовый (тренировочный) деревянный меч для Roblox — генерация в Blender.

Запуск (без интерфейса):
    blender --background --factory-startup --python blender_scripts/sword_starter.py
    blender -b --factory-startup --python blender_scripts/sword_starter.py -- --out assets/models/sword_starter --no-render

Что делает:
  * строит 4 детали: Blade, Guard, Grip, Pommel (чистый bmesh, без модификаторов);
  * 1 единица Blender = 1 стад Roblox; клинок смотрит по +Z (вверх);
  * точка хвата (центр рукояти) — в начале координат, у всех деталей origin = (0, 0, 0);
  * назначает материалы (светлое дерево, дерево гарды, тёмно-зелёная обмотка);
  * экспортирует:
      sword_starter.fbx         — 4 отдельных меша (Model из 4 MeshPart в Studio)
      sword_starter_single.fbx  — один объединённый меш "StarterSword" (один MeshPart)
      sword_starter.blend       — исходник для ручной доработки
      sword_starter_preview.png — превью
  * экспорт по рекомендациям Roblox: Apply Scalings = FBX Unit Scale, Forward = Z, Up = Y.
"""

import argparse
import math
import os
import sys

import bmesh
import bpy
from mathutils import Euler, Vector

# ---------------------------------------------------------------------------
# Размеры (стады). Пропорции сняты с референса деревянного меча.
# ---------------------------------------------------------------------------

GRIP_LEN = 0.72  # рукоять
GRIP_R = 0.072  # радиус рукояти без обмотки
WRAP_H = 0.012  # высота витков обмотки

GUARD_W = 0.84  # ширина гарды (поперёк клинка, X)
GUARD_H = 0.17  # высота гарды (вдоль клинка, Z)
GUARD_D = 0.19  # толщина гарды (Y)

BLADE_LEN = 2.95
BLADE_HW = 0.19  # половина ширины клинка
BLADE_T = 0.085  # толщина клинка у гарды
BLADE_T_TIP = 0.06  # толщина у острия
BLADE_CHAMFER = 0.025  # скос кромки
TIP_LEN = 0.75  # длина скругления острия
TIP_POWER = 1.8  # форма острия (суперэллипс): больше — тупее

FULLER_HW = 0.016  # полуширина дола (тонкая гравировка по центру)
FULLER_DEPTH = 0.01
FULLER_START = 0.14  # от основания клинка
FULLER_END = 2.15

POMMEL_R = 0.125
NECK_R = 0.06

Z_GRIP_TOP = GRIP_LEN / 2
Z_GUARD_TOP = Z_GRIP_TOP + GUARD_H
Z_BLADE_BASE = Z_GUARD_TOP - 0.01  # клинок чуть заходит в гарду (без щели)
Z_POMMEL = -GRIP_LEN / 2 - POMMEL_R * 0.72

COLORS = {
    "Wood_Blade": ((0.86, 0.71, 0.48, 1.0), 0.72),
    "Wood_Guard": ((0.80, 0.64, 0.42, 1.0), 0.70),
    "Wood_Pommel": ((0.86, 0.71, 0.48, 1.0), 0.65),
    "Cord_DarkGreen": ((0.16, 0.20, 0.14, 1.0), 0.92),
}


# ---------------------------------------------------------------------------
# Утилиты
# ---------------------------------------------------------------------------


def parse_args():
    argv = sys.argv[sys.argv.index("--") + 1 :] if "--" in sys.argv else []
    here = os.path.dirname(os.path.abspath(__file__))
    default_out = os.path.normpath(os.path.join(here, "..", "assets", "models", "sword_starter"))
    p = argparse.ArgumentParser()
    p.add_argument("--out", default=default_out)
    p.add_argument("--no-render", action="store_true")
    return p.parse_args(argv)


def clear_scene():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    scene = bpy.context.scene
    scene.unit_settings.system = "METRIC"
    scene.unit_settings.scale_length = 1.0  # 1 BU = 1 стад (масштаб даёт FBX Unit Scale)


def material(name):
    color, rough = COLORS[name]
    mat = bpy.data.materials.new(name)
    if bpy.app.version < (5, 0, 0):
        mat.use_nodes = True  # в 5.x узлы включены всегда
    bsdf = mat.node_tree.nodes.get("Principled BSDF") if mat.node_tree else None
    if bsdf:
        bsdf.inputs["Base Color"].default_value = color
        bsdf.inputs["Roughness"].default_value = rough
        if "Metallic" in bsdf.inputs:
            bsdf.inputs["Metallic"].default_value = 0.0
    mat.diffuse_color = color  # цвет во вьюпорте/Workbench
    mat.roughness = rough
    return mat


def finish(bm, name, mat, smooth_angle=35.0):
    """bmesh → объект: нормали наружу, сглаживание по углу, материал."""
    bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=1e-5)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    mesh = bpy.data.meshes.new(name)
    bm.to_mesh(mesh)
    bm.free()
    mesh.materials.append(mat)
    obj = bpy.data.objects.new(name, mesh)
    bpy.context.scene.collection.objects.link(obj)

    # Плавные поверхности, острые кромки — по углу.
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


def loft(bm, rings, cap_bottom=True, top_point=None, bottom_point=None):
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
    elif cap_bottom:
        bm.faces.new(list(reversed(vrings[0])))
    if top_point is not None:
        c = bm.verts.new(top_point)
        r = vrings[-1]
        for i in range(n):
            bm.faces.new((r[i], r[(i + 1) % n], c))
    else:
        bm.faces.new(vrings[-1])
    return vrings


# ---------------------------------------------------------------------------
# Детали
# ---------------------------------------------------------------------------


def blade_profile(s):
    """Полуширина и полутолщина клинка на расстоянии s от основания."""
    taper_start = BLADE_LEN - TIP_LEN
    if s <= taper_start:
        hw = BLADE_HW * (1.0 - 0.06 * s / taper_start)  # лёгкое сужение к острию
    else:
        u = min((s - taper_start) / TIP_LEN, 1.0)
        base = BLADE_HW * 0.94
        hw = base * max(1.0 - u**TIP_POWER, 0.0) ** (1.0 / TIP_POWER)
    t = BLADE_T + (BLADE_T_TIP - BLADE_T) * (s / BLADE_LEN)
    return hw, t / 2


def fuller_depth(s):
    if s < FULLER_START or s > FULLER_END:
        return 0.0
    ramp = 0.08
    k = min((s - FULLER_START) / ramp, (FULLER_END - s) / ramp, 1.0)
    return FULLER_DEPTH * (0.5 - 0.5 * math.cos(math.pi * k))


def make_blade(mat):
    bm = bmesh.new()
    rings = []
    # Сэмплы: равномерно по прямой части, гуще на острие.
    samples = [i / 24 * (BLADE_LEN - TIP_LEN) for i in range(25)]
    samples += [(BLADE_LEN - TIP_LEN) + TIP_LEN * (1 - math.cos(math.pi / 2 * i / 16)) for i in range(1, 16)]
    for s in samples:
        hw, ht = blade_profile(s)
        c = min(BLADE_CHAMFER, hw * 0.45)
        g = min(FULLER_HW, hw * 0.2)
        d = fuller_depth(s)
        z = Z_BLADE_BASE + s
        # 12 вершин по кругу: кромка, скос, край дола, дно дола — сверху и снизу.
        ring = [
            (hw, 0.0, z),
            (hw - c, ht, z),
            (g, ht, z),
            (0.0, ht - d, z),
            (-g, ht, z),
            (-hw + c, ht, z),
            (-hw, 0.0, z),
            (-hw + c, -ht, z),
            (-g, -ht, z),
            (0.0, -ht + d, z),
            (g, -ht, z),
            (hw - c, -ht, z),
        ]
        rings.append([Vector(v) for v in ring])
    loft(bm, rings, cap_bottom=True, top_point=Vector((0.0, 0.0, Z_BLADE_BASE + BLADE_LEN)))
    return finish(bm, "Blade", mat, smooth_angle=20.0)  # дол и скосы — чёткими гранями


def make_guard(mat):
    bm = bmesh.new()
    bmesh.ops.create_cube(bm, size=1.0)
    for v in bm.verts:
        v.co.x *= GUARD_W
        v.co.y *= GUARD_D
        v.co.z = v.co.z * GUARD_H + (Z_GRIP_TOP + GUARD_H / 2)
    bmesh.ops.bevel(
        bm,
        geom=list(bm.edges) + list(bm.verts),
        offset=0.03,
        offset_type="OFFSET",
        segments=3,
        profile=0.5,
        affect="EDGES",
        clamp_overlap=True,
    )
    return finish(bm, "Guard", mat, smooth_angle=50.0)


def make_grip(mat):
    """Рукоять с обмоткой: два встречных витка шнура (рельеф по радиусу)."""
    bm = bmesh.new()
    seg, rows = 24, 56  # ~2.7k треугольников: рельеф обмотки читается, меш лёгкий
    turns = 7.0
    rings = []
    for r_i in range(rows + 1):
        t = r_i / rows
        z = -GRIP_LEN / 2 + t * GRIP_LEN
        # к краям рукояти обмотка утоньшается
        edge = min(t, 1 - t)
        fade = min(edge / 0.06, 1.0)
        ring = []
        for s_i in range(seg):
            a = s_i / seg * math.tau
            phase = a + t * turns * math.tau
            wrap = abs(math.sin(phase * 1.0)) ** 0.6
            r = GRIP_R + WRAP_H * wrap * fade
            ring.append(Vector((math.cos(a) * r, math.sin(a) * r, z)))
        rings.append(ring)
    loft(bm, rings)
    return finish(bm, "Grip", mat, smooth_angle=80.0)


def make_pommel(mat):
    bm = bmesh.new()
    sphere = bmesh.ops.create_uvsphere(bm, u_segments=24, v_segments=16, radius=POMMEL_R)
    for v in sphere["verts"]:
        v.co.z += Z_POMMEL
    # Шейка, соединяющая навершие с рукоятью.
    neck = bmesh.ops.create_cone(
        bm,
        cap_ends=True,
        cap_tris=False,
        segments=24,
        radius1=NECK_R,
        radius2=GRIP_R * 0.95,
        depth=abs(Z_POMMEL) - GRIP_LEN / 2 + 0.02,
    )
    neck_center = (Z_POMMEL + (-GRIP_LEN / 2 + 0.01)) / 2
    for v in neck["verts"]:
        v.co.z += neck_center
    return finish(bm, "Pommel", mat, smooth_angle=60.0)


# ---------------------------------------------------------------------------
# Экспорт и превью
# ---------------------------------------------------------------------------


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
    shading.show_shadows = False
    scene.render.resolution_x = 1400
    scene.render.resolution_y = 900
    scene.render.film_transparent = False
    world = bpy.data.worlds.new("Preview")
    world.color = (0.96, 0.96, 0.96)
    scene.world = world

    scene.view_settings.view_transform = "Standard"  # без «тусклого» AgX

    # Наклон как на референсе: меч по диагонали кадра, остриём вниз-влево.
    # Поворот вокруг Y (в плоскости XZ, на которую смотрит камера) и центрирование bbox.
    lo = min(min(v.co.z for v in o.data.vertices) for o in objs)
    hi = max(max(v.co.z for v in o.data.vertices) for o in objs)
    center = Vector((0.0, 0.0, (lo + hi) / 2))
    pivot = bpy.data.objects.new("PreviewPivot", None)
    scene.collection.objects.link(pivot)
    for o in objs:
        o.parent = pivot
    rot = Euler((0.0, math.radians(-122), math.radians(12)))
    pivot.rotation_euler = rot
    pivot.location = -(rot.to_matrix() @ center)

    cam_data = bpy.data.cameras.new("PreviewCam")
    cam_data.type = "ORTHO"
    cam_data.ortho_scale = 4.3
    cam = bpy.data.objects.new("PreviewCam", cam_data)
    scene.collection.objects.link(cam)
    cam.location = (0.0, -10.0, 0.0)
    cam.rotation_euler = (math.radians(90), 0.0, 0.0)
    scene.camera = cam
    scene.render.filepath = path
    bpy.ops.render.render(write_still=True)

    # Вернуть как было (превью-объекты в .blend не нужны).
    for o in objs:
        o.parent = None
        o.matrix_world.identity()
    bpy.data.objects.remove(pivot)
    bpy.data.objects.remove(cam)


def report(objs):
    lo = Vector((1e9, 1e9, 1e9))
    hi = Vector((-1e9, -1e9, -1e9))
    lines = []
    for o in objs:
        olo = Vector((min(v.co[i] for v in o.data.vertices) for i in range(3)))
        ohi = Vector((max(v.co[i] for v in o.data.vertices) for i in range(3)))
        lo = Vector(map(min, lo, olo))
        hi = Vector(map(max, hi, ohi))
        size = ohi - olo
        center = (ohi + olo) / 2
        lines.append(
            f"  {o.name:7s} size {size.x:.3f} x {size.y:.3f} x {size.z:.3f}  "
            f"center ({center.x:.3f}, {center.y:.3f}, {center.z:.3f})  "
            f"verts {len(o.data.vertices)} tris {sum(len(p.vertices) - 2 for p in o.data.polygons)}"
        )
    size = hi - lo
    center = (hi + lo) / 2
    print("[sword] детали (стады, оси Blender: Z — вдоль клинка):")
    print("\n".join(lines))
    print(f"[sword] весь меч: {size.x:.3f} x {size.y:.3f} x {size.z:.3f}; центр bbox ({center.x:.3f}, {center.y:.3f}, {center.z:.3f})")
    print(f"[sword] точка хвата (0,0,0) смещена от центра bbox на {-center.z:.3f} по оси клинка")


# ---------------------------------------------------------------------------


def main():
    args = parse_args()
    os.makedirs(args.out, exist_ok=True)
    clear_scene()

    mats = {name: material(name) for name in COLORS}
    blade = make_blade(mats["Wood_Blade"])
    guard = make_guard(mats["Wood_Guard"])
    grip = make_grip(mats["Cord_DarkGreen"])
    pommel = make_pommel(mats["Wood_Pommel"])
    parts = [blade, guard, grip, pommel]
    report(parts)

    if not args.no_render:
        render_preview(os.path.join(args.out, "sword_starter_preview.png"), parts)

    export_fbx(os.path.join(args.out, "sword_starter.fbx"), parts)

    # Объединённый вариант: один меш, origin в точке хвата.
    copies = []
    for o in parts:
        c = o.copy()
        c.data = o.data.copy()
        bpy.context.scene.collection.objects.link(c)
        copies.append(c)
    select_only(copies)
    bpy.ops.object.join()
    single = bpy.context.view_layer.objects.active
    single.name = "StarterSword"
    single.data.name = "StarterSword"
    export_fbx(os.path.join(args.out, "sword_starter_single.fbx"), [single])
    single.hide_set(True)
    single.hide_render = True

    bpy.context.preferences.filepaths.save_version = 0  # без резервного .blend1
    bpy.ops.wm.save_as_mainfile(filepath=os.path.join(args.out, "sword_starter.blend"))
    print("[sword] готово:", args.out)


if __name__ == "__main__":
    main()
