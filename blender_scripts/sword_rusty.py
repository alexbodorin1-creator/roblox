"""
«Ржавый короткий меч» (Tier 1, Common) — low-poly модель на общей палитре WeaponPalette.png.
ТЗ: docs/оружие_3d_тз.md, разделы 2–4 (предмет №1).

Запуск (без интерфейса):
    blender -b --factory-startup --python blender_scripts/sword_rusty.py
    blender -b --factory-startup --python blender_scripts/sword_rusty.py -- --out assets/models/sword_rusty --no-render
Скрипт начинает с read_factory_settings — в открытом Blender его НЕ запускать (очистит сцену).

Что делает:
  * пишет палитру assets/textures/WeaponPalette.png (weapon_palette.py), если её нет;
  * строит 4 детали: Blade, Guard, Grip, Pommel — чистый bmesh, плоские грани, без модификаторов;
      Blade  — широкий клинок с ребром по центру, фасками кромки и сколами по обеим кромкам, гранёное остриё;
      Guard  — брусок-перекладина с фасками, ржавые концы;
      Grip   — 8-гранная рукоять, кожаная обмотка спиралью (кольца с поворотом и чередованием радиуса);
      Pommel — диск с выпуклым центром (колесо) на шейке;
  * палитровая раскраска: UV каждой грани сжаты в центр ячейки палитры (cell_uv), цвет — только из текстуры;
  * 1 единица = 1 стад, клинок по +Z, точка хвата = центр Grip = (0, 0, 0), scale 1 / rotation 0;
  * экспорт: sword_rusty.fbx (4 меша), sword_rusty_single.fbx (один меш Sword_Rusty), .blend, превью.
"""

import argparse
import math
import os
import sys

import bmesh
import bpy
from mathutils import Euler, Matrix, Vector

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import weapon_palette as pal  # noqa: E402

# ---------------------------------------------------------------------------
# Размеры (стады)
# ---------------------------------------------------------------------------

GRIP_LEN = 0.70
GRIP_R = (0.078, 0.069)  # чередование радиусов витков обмотки
GRIP_SIDES = 8
GRIP_BANDS = 12
GRIP_TWIST = 0.5  # поворот кольца на долю грани за виток — даёт спираль

GUARD_LEN = 1.04  # X
GUARD_HY = 0.10  # половина толщины (Y)
GUARD_HZ = 0.08  # половина высоты (Z)
GUARD_CH = 0.025  # фаска углов
Z_GUARD = GRIP_LEN / 2 + GUARD_HZ  # центр гарды

BLADE_LEN = 2.55
BLADE_BASE = Z_GUARD + GUARD_HZ - 0.03  # клинок заходит в гарду
BLADE_HW = 0.25  # половина ширины у гарды
BLADE_HW_TIP = 0.215  # у начала острия
TIP_LEN = 0.55
EDGE_CH = 0.055  # ширина фаски кромки (по X)
T_SHOULDER = 0.045  # полутолщина у фаски
T_MID = 0.060  # полутолщина середины плоскости
T_RIDGE = 0.072  # полутолщина ребра
T_TIP_SCALE = 0.7  # к острию клинок тоньше
BODY_STEP = 0.4
# сколы: (s от основания, сторона -1 = левая/+1 = правая, глубина, полуширина)
CHIPS = [(0.55, -1, 0.035, 0.07), (1.30, -1, 0.030, 0.05), (0.95, 1, 0.042, 0.08), (1.72, 1, 0.030, 0.05)]

POMMEL_R = 0.19
POMMEL_T = 0.12  # толщина диска (Y)
BOSS_R = 0.085
BOSS_T = 0.16
NECK_R = 0.062
Z_POMMEL = -GRIP_LEN / 2 - 0.08 - POMMEL_R

C = pal.CELLS


# ---------------------------------------------------------------------------
# Утилиты
# ---------------------------------------------------------------------------


def parse_args():
    argv = sys.argv[sys.argv.index("--") + 1 :] if "--" in sys.argv else []
    here = os.path.dirname(os.path.abspath(__file__))
    p = argparse.ArgumentParser()
    p.add_argument("--out", default=os.path.normpath(os.path.join(here, "..", "assets", "models", "sword_rusty")))
    p.add_argument("--no-render", action="store_true")
    return p.parse_args(argv)


def clear_scene():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    scene = bpy.context.scene
    scene.unit_settings.system = "METRIC"
    scene.unit_settings.scale_length = 1.0


def palette_material(png):
    """M_WeaponPalette: Principled BSDF, Base Color ← палитра (Closest, без размытия ячеек)."""
    mat = bpy.data.materials.new("M_WeaponPalette")
    try:
        mat.use_nodes = True  # в Blender 5 устарело (ноды всегда есть), но безвредно
    except Exception:
        pass
    nt = mat.node_tree
    bsdf = next(n for n in nt.nodes if n.type == "BSDF_PRINCIPLED")
    bsdf.inputs["Roughness"].default_value = 0.8
    bsdf.inputs["Metallic"].default_value = 0.0
    img = bpy.data.images.load(png)
    img.pack()
    tex = nt.nodes.new("ShaderNodeTexImage")
    tex.image = img
    tex.interpolation = "Closest"
    tex.location = (-350, 250)
    nt.links.new(tex.outputs["Color"], bsdf.inputs["Base Color"])
    nt.nodes.active = tex  # Workbench (Texture) берёт активную картинку
    return mat


def new_bm():
    bm = bmesh.new()
    bm.loops.layers.uv.new("UVMap")
    return bm


def paint(bm, faces, cell):
    """Сжимает UV граней в центр ячейки палитры."""
    uvl = bm.loops.layers.uv["UVMap"]
    uv = pal.cell_uv(*cell)
    for f in faces:
        for loop in f.loops:
            loop[uvl].uv = uv


def loft(bm, rings, top_point=None):
    """Кольца вершин одинаковой длины → сетка квадов. faces[k][i] — полоса k, грань i (между вершинами i и i+1).
    Нижний торец — n-угольник, верх — n-угольник или веер к top_point (последняя «полоса» из треугольников)."""
    vr = [[bm.verts.new(co) for co in ring] for ring in rings]
    n = len(rings[0])
    grid = []
    for a, b in zip(vr, vr[1:]):
        grid.append([bm.faces.new((a[i], a[(i + 1) % n], b[(i + 1) % n], b[i])) for i in range(n)])
    bottom = bm.faces.new(list(reversed(vr[0])))
    if top_point is not None:
        c = bm.verts.new(top_point)
        r = vr[-1]
        grid.append([bm.faces.new((r[i], r[(i + 1) % n], c)) for i in range(n)])
        top = None
    else:
        top = bm.faces.new(vr[-1])
    return grid, bottom, top


def cyl(bm, radius, depth, segments, center, axis="Z", bevel=0.0):
    """Цилиндр-оболочка прямо в bm (ось Z или Y), фаска 1 сегмент по рёбрам торцов. Возвращает (торцы, бока)."""
    before = set(bm.faces)
    ret = bmesh.ops.create_cone(bm, cap_ends=True, cap_tris=False, segments=segments,
                                radius1=radius, radius2=radius, depth=depth)
    if bevel > 0:
        vs = set(ret["verts"])
        edges = [e for e in bm.edges if e.verts[0] in vs and any(len(f.verts) > 4 for f in e.link_faces)]
        bmesh.ops.bevel(bm, geom=edges, offset=bevel, offset_type="OFFSET", segments=1,
                        profile=0.5, affect="EDGES", clamp_overlap=True)
    faces = [f for f in bm.faces if f not in before]
    verts = list({v for f in faces for v in f.verts})
    if axis == "Y":
        bmesh.ops.rotate(bm, verts=verts, cent=(0, 0, 0), matrix=Matrix.Rotation(math.radians(90), 3, "X"))
    bmesh.ops.translate(bm, verts=verts, vec=Vector(center))
    ax = Vector((0, 1, 0)) if axis == "Y" else Vector((0, 0, 1))
    caps, sides = [], []
    for f in faces:
        f.normal_update()
        (caps if abs(f.normal.dot(ax)) > 0.95 and len(f.verts) > 4 else sides).append(f)
    return caps, sides


def finish(bm, name, mat, smooth_angle=30.0):
    """bmesh → объект: нормали наружу, острые рёбра по углу (low-poly: почти все грани плоские)."""
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    limit = math.radians(smooth_angle)
    for f in bm.faces:
        f.smooth = True
    for e in bm.edges:
        if len(e.link_faces) == 2 and e.calc_face_angle(0.0) > limit:
            e.smooth = False
    mesh = bpy.data.meshes.new(name)
    bm.to_mesh(mesh)
    bm.free()
    mesh.materials.append(mat)
    obj = bpy.data.objects.new(name, mesh)
    bpy.context.scene.collection.objects.link(obj)
    return obj


# ---------------------------------------------------------------------------
# Детали
# ---------------------------------------------------------------------------

# Сечение клинка — 12 вершин, грань i между вершинами i и i+1:
#   0/5/6/11 — фаски кромки, 1–2 и 9–10 — левая плоскость, 3–4 и 7–8 — правая.
EDGE_FACETS = {0, 5, 6, 11}
LEFT_FACETS = {1, 2, 9, 10}
OUTER_FACETS = {1, 4, 7, 10}  # плоскости у кромки
LEFT_SIDE = {0, 1, 2, 9, 10, 11}  # грани левой половины сечения (−X)


def blade_section(hw_l, hw_r, t):
    h, hm, hr = T_SHOULDER * t, T_MID * t, T_RIDGE * t
    ch_l, ch_r = min(EDGE_CH, hw_l * 0.45), min(EDGE_CH, hw_r * 0.45)
    top = [(-hw_l, 0), (-hw_l + ch_l, h), (-hw_l / 2, hm), (0, hr), (hw_r / 2, hm), (hw_r - ch_r, h)]
    bot = [(hw_r, 0), (hw_r - ch_r, -h), (hw_r / 2, -hm), (0, -hr), (-hw_l / 2, -hm), (-hw_l + ch_l, -h)]
    return top + bot


def chip_depth(s, side):
    d = 0.0
    for cs, cside, depth, half in CHIPS:
        if cside == side and abs(s - cs) < half:
            d = max(d, depth * (1 - abs(s - cs) / half))
    return d


def make_blade(mat):
    bm = new_bm()
    body = BLADE_LEN - TIP_LEN
    ss = {round(i * BODY_STEP, 4) for i in range(int(body / BODY_STEP) + 1)} | {body}
    for cs, _, _, half in CHIPS:
        ss |= {cs - half, cs, cs + half}
    ss = sorted(ss)

    rings, band_s = [], []
    for s in ss:
        k = s / body
        hw = BLADE_HW + (BLADE_HW_TIP - BLADE_HW) * k
        t = 1 + (T_TIP_SCALE - 1) * k
        sec = blade_section(hw - chip_depth(s, -1), hw - chip_depth(s, 1), t)
        rings.append([(x, y, BLADE_BASE + s) for x, y in sec])
        band_s.append(s)
    # средняя линия острия: сужение, грани острия сходятся в кончик
    s_mid = body + TIP_LEN * 0.5
    sec = blade_section(BLADE_HW_TIP * 0.52, BLADE_HW_TIP * 0.52, T_TIP_SCALE * 0.75)
    rings.append([(x, y, BLADE_BASE + s_mid) for x, y in sec])
    band_s.append(s_mid)

    grid, bottom, _ = loft(bm, rings, top_point=(0, 0, BLADE_BASE + BLADE_LEN))
    # Чистые зоны: фаски — блик, левая плоскость — светлая сталь, правая — средняя (у острия — тень).
    # Ржавчина только там, где её объясняет геометрия: на сколах (фаска — ржавчина, плоскость рядом — светлая ржавчина).
    # Граница пятна = рёбра сетки, поэтому нет ступенек и «заплаток».
    for k, band in enumerate(grid):
        s0 = band_s[min(k, len(band_s) - 1)]
        s1 = band_s[k + 1] if k + 1 < len(band_s) else BLADE_LEN
        mid = (s0 + s1) / 2
        tip = s0 >= body
        for i, f in enumerate(band):
            side = -1 if i in LEFT_SIDE else 1
            chipped = not tip and any(cside == side and abs(mid - cs) < half for cs, cside, _, half in CHIPS)
            if i in EDGE_FACETS:
                cell = C["rust"] if chipped else C["steel_edge"]
            elif chipped and i in OUTER_FACETS:
                cell = C["rust_light"]
            elif i in LEFT_FACETS:
                cell = C["steel_light"]
            else:
                cell = C["steel_shadow"] if tip else C["steel_mid"]
            paint(bm, [f], cell)
    paint(bm, [bottom], C["steel_shadow"])
    return finish(bm, "Blade", mat)


def make_guard(mat):
    bm = new_bm()
    dy, dz, c = GUARD_HY, GUARD_HZ, GUARD_CH
    # обход сечения: 0 — грань +Y, 2 — верх, 4 — грань −Y, 6 — низ, нечётные — фаски
    yz = [(dy, -dz + c), (dy, dz - c), (dy - c, dz), (-dy + c, dz), (-dy, dz - c), (-dy, -dz + c), (-dy + c, -dz), (dy - c, -dz)]
    half = GUARD_LEN / 2
    xs = [(-half, 0.88), (-half + 0.09, 1.0), (-0.18, 1.0), (0.18, 1.0), (half - 0.09, 1.0), (half, 0.88)]
    rings = [[(x, y * sc, Z_GUARD + z * sc) for y, z in yz] for x, sc in xs]
    grid, cap0, cap1 = loft(bm, rings)
    # Симметрично по X: середина — железо (верх/низ светлее, фаски — блик), оба конца одинаково ржавые.
    last = len(grid) - 1
    for k, band in enumerate(grid):
        for i, f in enumerate(band):
            if k in (0, last):
                cell = C["rust"] if i % 2 == 0 else C["rust_dark"]
            elif i % 2 == 1:
                cell = C["iron"]
            else:
                cell = C["iron"] if i in (2, 6) else C["iron_old"]
            paint(bm, [f], cell)
    paint(bm, [cap0, cap1], C["rust_dark"])
    return finish(bm, "Guard", mat)


def make_grip(mat):
    bm = new_bm()
    rings = []
    step = 2 * math.pi / GRIP_SIDES
    for k in range(GRIP_BANDS + 1):
        z = -GRIP_LEN / 2 + GRIP_LEN * k / GRIP_BANDS
        r = GRIP_R[1] if k in (0, GRIP_BANDS) else GRIP_R[k % 2]
        a0 = k * step * GRIP_TWIST
        rings.append([(r * math.cos(a0 + i * step), r * math.sin(a0 + i * step), z) for i in range(GRIP_SIDES)])
    grid, cap0, cap1 = loft(bm, rings)
    for k, band in enumerate(grid):
        paint(bm, band, C["leather"] if k % 2 == 0 else C["leather_dark"])
    paint(bm, [cap0, cap1], C["leather_dark"])
    return finish(bm, "Grip", mat)


def make_pommel(mat):
    bm = new_bm()
    caps, sides = cyl(bm, POMMEL_R, POMMEL_T, 12, (0, 0, Z_POMMEL), axis="Y", bevel=0.018)
    paint(bm, caps, C["iron_old"])
    paint(bm, sides, C["rust"])
    caps, sides = cyl(bm, BOSS_R, BOSS_T, 8, (0, 0, Z_POMMEL), axis="Y")
    paint(bm, caps, C["iron"])
    paint(bm, sides, C["rivet"])
    neck_top = -GRIP_LEN / 2 + 0.02
    neck_bot = Z_POMMEL + POMMEL_R - 0.03
    caps, sides = cyl(bm, NECK_R, neck_top - neck_bot, 8, (0, 0, (neck_top + neck_bot) / 2))
    paint(bm, caps + sides, C["iron_old"])
    return finish(bm, "Pommel", mat)


# ---------------------------------------------------------------------------
# Проверки, экспорт, превью
# ---------------------------------------------------------------------------


def check(objs):
    ok = True
    for o in objs:
        bm = bmesh.new()
        bm.from_mesh(o.data)
        nm = sum(1 for e in bm.edges if len(e.link_faces) != 2)
        vol = bm.calc_volume(signed=True)
        uvl = bm.loops.layers.uv.get("UVMap")
        # каждая грань целиком в одной точке палитры
        uv_ok = uvl is not None and all(
            len({(round(l[uvl].uv.x, 5), round(l[uvl].uv.y, 5)) for l in f.loops}) == 1 for f in bm.faces
        )
        bm.free()
        tr_ok = tuple(o.scale) == (1.0, 1.0, 1.0) and tuple(o.rotation_euler) == (0.0, 0.0, 0.0)
        print(f"[check] {o.name:7s} non-manifold {nm}, volume {vol:.4f}, transforms {tr_ok}, uv-in-cell {uv_ok}")
        ok &= nm == 0 and vol > 0 and tr_ok and uv_ok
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
        filepath=path, use_selection=True, object_types={"MESH"},
        apply_unit_scale=True, apply_scale_options="FBX_SCALE_UNITS", global_scale=1.0,
        axis_forward="Z", axis_up="Y", bake_space_transform=False,
        use_mesh_modifiers=True, mesh_smooth_type="FACE", use_tspace=False,
        add_leaf_bones=False, bake_anim=False, path_mode="COPY", embed_textures=True,
    )


def render_preview(path, objs):
    scene = bpy.context.scene
    scene.render.engine = "BLENDER_WORKBENCH"
    sh = scene.display.shading
    sh.light = "STUDIO"
    sh.color_type = "TEXTURE"
    sh.show_cavity = True
    sh.cavity_type = "WORLD"
    sh.show_specular_highlight = False
    scene.render.resolution_x = 1400
    scene.render.resolution_y = 900
    world = bpy.data.worlds.new("Preview")
    world.color = (0.62, 0.63, 0.66)
    scene.world = world
    scene.view_settings.view_transform = "Standard"

    lo = min(min(v.co.z for v in o.data.vertices) for o in objs)
    hi = max(max(v.co.z for v in o.data.vertices) for o in objs)
    center = Vector((0.0, 0.0, (lo + hi) / 2))
    pivot = bpy.data.objects.new("PreviewPivot", None)
    scene.collection.objects.link(pivot)
    for o in objs:
        o.parent = pivot
    rot = Euler((math.radians(-12), math.radians(-90), math.radians(18)))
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

    for o in objs:
        o.parent = None
        o.matrix_world.identity()
    bpy.data.objects.remove(pivot)
    bpy.data.objects.remove(cam)


def report(objs):
    lo = Vector((1e9, 1e9, 1e9))
    hi = Vector((-1e9, -1e9, -1e9))
    total = 0
    print("[sword] детали (стады, Z — вдоль клинка):")
    for o in objs:
        olo = Vector([min(v.co[i] for v in o.data.vertices) for i in range(3)])
        ohi = Vector([max(v.co[i] for v in o.data.vertices) for i in range(3)])
        lo, hi = Vector(map(min, lo, olo)), Vector(map(max, hi, ohi))
        size, center = ohi - olo, (ohi + olo) / 2
        tris = sum(len(p.vertices) - 2 for p in o.data.polygons)
        total += tris
        print(f"  {o.name:7s} size {size.x:.3f} x {size.y:.3f} x {size.z:.3f}  "
              f"center ({center.x:.3f}, {center.y:.3f}, {center.z:.3f})  tris {tris}")
    size, center = hi - lo, (hi + lo) / 2
    print(f"[sword] весь меч: {size.x:.3f} x {size.y:.3f} x {size.z:.3f}; центр bbox z {center.z:.3f}; tris {total}")


# ---------------------------------------------------------------------------


def main():
    args = parse_args()
    os.makedirs(args.out, exist_ok=True)
    png = pal.default_path()
    if not os.path.exists(png):
        pal.write_png(png)
    clear_scene()

    mat = palette_material(png)
    parts = [make_blade(mat), make_guard(mat), make_grip(mat), make_pommel(mat)]
    report(parts)
    check(parts)

    if not args.no_render:
        render_preview(os.path.join(args.out, "sword_rusty_preview.png"), parts)

    export_fbx(os.path.join(args.out, "sword_rusty.fbx"), parts)

    copies = []
    for o in parts:
        c = o.copy()
        c.data = o.data.copy()
        bpy.context.scene.collection.objects.link(c)
        copies.append(c)
    select_only(copies)
    bpy.ops.object.join()
    single = bpy.context.view_layer.objects.active
    single.name = single.data.name = "Sword_Rusty"
    export_fbx(os.path.join(args.out, "sword_rusty_single.fbx"), [single])
    single.hide_set(True)
    single.hide_render = True

    bpy.context.preferences.filepaths.save_version = 0
    bpy.ops.wm.save_as_mainfile(filepath=os.path.join(args.out, "sword_rusty.blend"))
    print("[sword] готово:", args.out)


if __name__ == "__main__":
    main()
