"""
Общий набор для генераторов оружия на палитре WeaponPalette.png (docs/оружие_3d_тз.md).

Соглашения (как у sword_rusty.py и SwordBuilder):
  * 1 единица Blender = 1 стад, клинок по +Z, плоскость клинка XZ, толщина по Y;
  * точка хвата = центр детали Grip = (0, 0, 0); Grip симметричен относительно неё;
  * детали Blade / Guard / Grip / Pommel; у одной детали может быть несколько цветов (ячейки палитры);
  * каждая грань стянута в UV-точку центра ячейки (paint) — плоские чистые цвета;
  * плоский low-poly: острые рёбра там, где угол между гранями > smooth_angle.

Генератор модели:
    import weapon_kit as kit
    C = kit.C
    def make_blade(mat): bm = kit.new_bm(); ...; return kit.finish(bm, "Blade", mat)
    kit.run("dagger", "Dagger", [make_blade, make_guard, make_grip, make_pommel])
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

C = pal.CELLS
HERE = os.path.dirname(os.path.abspath(__file__))


# ---------------------------------------------------------------------------
# Сцена и материал
# ---------------------------------------------------------------------------


def parse_args(name):
    argv = sys.argv[sys.argv.index("--") + 1 :] if "--" in sys.argv else []
    p = argparse.ArgumentParser()
    p.add_argument("--out", default=os.path.normpath(os.path.join(HERE, "..", "assets", "models", name)))
    p.add_argument("--no-render", action="store_true")
    return p.parse_args(argv)


def clear_scene():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    scene = bpy.context.scene
    scene.unit_settings.system = "METRIC"
    scene.unit_settings.scale_length = 1.0


def palette_material(png):
    """M_WeaponPalette: Principled BSDF, Base Color ← палитра (Closest)."""
    mat = bpy.data.materials.new("M_WeaponPalette")
    if bpy.app.version < (5, 0, 0):
        mat.use_nodes = True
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
    nt.nodes.active = tex
    return mat


GLOW_MAT = None  # материал детали Glow; создаётся в run() до вызова генераторов деталей


def glow_material(png, strength=4.0):
    """M_WeaponGlow: цвет и свечение (Emission) из палитры — превью неона в Blender.
    В Roblox деталь Glow получает Material = Neon и Color = Look.GlowColor (SwordBuilder), текстура не нужна."""
    mat = palette_material(png)
    mat.name = "M_WeaponGlow"
    nt = mat.node_tree
    bsdf = next(n for n in nt.nodes if n.type == "BSDF_PRINCIPLED")
    tex = next(n for n in nt.nodes if n.type == "TEX_IMAGE")
    nt.links.new(tex.outputs["Color"], bsdf.inputs["Emission Color"])
    bsdf.inputs["Emission Strength"].default_value = strength
    return mat


# ---------------------------------------------------------------------------
# Геометрия (всё строится прямо в одном bmesh детали, оболочки не сливаются)
# ---------------------------------------------------------------------------


def new_bm():
    bm = bmesh.new()
    bm.loops.layers.uv.new("UVMap")
    return bm


def paint(bm, faces, cell):
    """Сжимает UV граней в центр ячейки палитры. cell — (столбец, строка) или имя из CELLS."""
    if isinstance(cell, str):
        cell = C[cell]
    uvl = bm.loops.layers.uv["UVMap"]
    uv = pal.cell_uv(*cell)
    for f in faces:
        for loop in f.loops:
            loop[uvl].uv = uv


def loft(bm, rings, top_point=None, bottom_point=None):
    """Кольца одинаковой длины → квады. grid[k][i] — полоса k, грань между вершинами i и i+1.
    Торцы: n-угольник или веер к точке (веер — отдельные полосы в начале/конце grid).
    Возвращает (grid, bottom_cap | None, top_cap | None)."""
    vr = [[bm.verts.new(co) for co in ring] for ring in rings]
    n = len(rings[0])
    grid = []
    bottom = top = None
    if bottom_point is not None:
        c = bm.verts.new(bottom_point)
        r = vr[0]
        grid.append([bm.faces.new((r[(i + 1) % n], r[i], c)) for i in range(n)])
    else:
        bottom = bm.faces.new(list(reversed(vr[0])))
    for a, b in zip(vr, vr[1:]):
        grid.append([bm.faces.new((a[i], a[(i + 1) % n], b[(i + 1) % n], b[i])) for i in range(n)])
    if top_point is not None:
        c = bm.verts.new(top_point)
        r = vr[-1]
        grid.append([bm.faces.new((r[i], r[(i + 1) % n], c)) for i in range(n)])
    else:
        top = bm.faces.new(vr[-1])
    return grid, bottom, top


def ring(radius, z, sides, phase=0.0, sx=1.0, sy=1.0):
    """Кольцо вокруг оси Z (sx/sy — овал)."""
    step = 2 * math.pi / sides
    return [(radius * sx * math.cos(phase + i * step), radius * sy * math.sin(phase + i * step), z) for i in range(sides)]


def lathe(bm, profile, sides, phase=None, sx=1.0, sy=1.0, top_point=None, bottom_point=None):
    """Тело вращения вокруг Z по профилю [(r, z), …] снизу вверх. Возвращает как loft."""
    if phase is None:
        phase = math.pi / sides
    rings = [ring(r, z, sides, phase, sx, sy) for r, z in profile]
    return loft(bm, rings, top_point=top_point, bottom_point=bottom_point)


def revolve(bm, profile, sides, phase=0.0, sx=1.0, sy=1.0):
    """Замкнутый профиль [(r, z), …] вокруг Z → замкнутая оболочка без торцов (диск с ободком, кольцо, тор).
    Возвращает segs[p][i]: грани сегмента профиля p (между точками p и p+1, последний — замыкающий), сторона i."""
    rings = [[bm.verts.new(co) for co in ring(r, z, sides, phase, sx, sy)] for r, z in profile]
    segs = []
    m = len(rings)
    for p in range(m):
        a, b = rings[p], rings[(p + 1) % m]
        segs.append([bm.faces.new((a[i], a[(i + 1) % sides], b[(i + 1) % sides], b[i])) for i in range(sides)])
    return segs


def tube(bm, pts, radius, sides=4):
    """Трубка (шнур) вдоль ломаной pts [(x, y, z)], сечение — правильный n-угольник, торцы закрыты."""
    pts = [Vector(p) for p in pts]
    rings = []
    for k, p in enumerate(pts):
        t = (pts[min(k + 1, len(pts) - 1)] - pts[max(k - 1, 0)]).normalized()
        u = t.cross(Vector((0, 1, 0)))
        if u.length < 1e-4:
            u = t.cross(Vector((1, 0, 0)))
        u.normalize()
        v = t.cross(u)
        rings.append([tuple(p + (u * math.cos(a) + v * math.sin(a)) * radius)
                      for a in (2 * math.pi * i / sides + math.pi / sides for i in range(sides))])
    return loft(bm, rings)


def spiral(cx, cz, r0, r1, a0_deg, a1_deg, n):
    """Спираль в плоскости XZ: угол от a0 до a1 (x = cos, z = sin), радиус r0 → r1."""
    pts = []
    for i in range(n + 1):
        k = i / n
        a = math.radians(a0_deg + (a1_deg - a0_deg) * k)
        r = r0 + (r1 - r0) * k
        pts.append((cx + r * math.cos(a), cz + r * math.sin(a)))
    return pts


def ribbon(bm, pts, w, h, scales=None, rim="gold", face="steel_light", ys=None, rect=False):
    """Лента вдоль ломаной в плоскости XZ: ширина 2w в плоскости, толщина 2h по Y.
    Сечение — шестиугольник: плоские стороны (±Y) — face, кромки — rim (кайма); rect=True — прямоугольник
    (дешевле: 4 грани, для рун и мелких вставок; стороны ±Y — face). ys — сдвиг точек по Y."""
    P = [Vector((x, (ys[k] if ys else 0.0), z)) for k, (x, z) in enumerate(pts)]
    rings = []
    for k, p in enumerate(P):
        t = (P[min(k + 1, len(P) - 1)] - P[max(k - 1, 0)]).normalized()
        u = t.cross(Vector((0, 1, 0)))
        if u.length < 1e-4:
            u = t.cross(Vector((1, 0, 0)))
        u.normalize()
        v = t.cross(u)
        s = scales[k] if scales else 1.0
        if rect:
            sec = [(w, h), (-w, h), (-w, -h), (w, -h)]
        else:
            sec = [(w, 0), (w * 0.7, h), (-w * 0.7, h), (-w, 0), (-w * 0.7, -h), (w * 0.7, -h)]
        rings.append([tuple(p + (u * a + v * b) * s) for a, b in sec])
    grid, c0, c1 = loft(bm, rings)
    for band in grid:
        for i, f in enumerate(band):
            paint(bm, [f], face if (i in (0, 2) if rect else i in (1, 4)) else rim)
    paint(bm, [c0, c1], rim)
    return grid


def move(faces, vec):
    """Сдвиг вершин набора граней."""
    for v in {v for f in faces for v in f.verts}:
        v.co += Vector(vec)


def cyl(bm, radius, depth, segments, center, axis="Z", bevel=0.0, sx=1.0, sy=1.0):
    """Цилиндр-оболочка (ось Z или Y), фаска 1 сегмент по рёбрам торцов. Возвращает (торцы, бока)."""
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
    if sx != 1.0 or sy != 1.0:
        bmesh.ops.scale(bm, verts=verts, vec=(sx, sy, 1.0))
    if axis == "Y":
        bmesh.ops.rotate(bm, verts=verts, cent=(0, 0, 0), matrix=Matrix.Rotation(math.radians(90), 3, "X"))
    bmesh.ops.translate(bm, verts=verts, vec=Vector(center))
    ax = Vector((0, 1, 0)) if axis == "Y" else Vector((0, 0, 1))
    caps, sides = [], []
    for f in faces:
        f.normal_update()
        (caps if abs(f.normal.dot(ax)) > 0.95 and len(f.verts) > 4 else sides).append(f)
    return caps, sides


def sweep_x(section_yz, path, scales):
    """Кольца сечения (y, z) вдоль кривой в плоскости XZ. path — [(x, z)], сечение перпендикулярно касательной."""
    rings = []
    for k, (x, z) in enumerate(path):
        a = path[max(k - 1, 0)]
        b = path[min(k + 1, len(path) - 1)]
        t = Vector((b[0] - a[0], 0, b[1] - a[1])).normalized()
        nrm = Vector((-t.z, 0, t.x))  # «вверх» сечения
        s = scales[k]
        rings.append([tuple(Vector((x, 0, z)) + Vector((0, y * s, 0)) + nrm * (zz * s)) for y, zz in section_yz])
    return rings


def finish(bm, name, mat, smooth_angle=30.0):
    """bmesh → объект: нормали наружу, острые рёбра по углу."""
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
# Проверки, отчёт, экспорт, превью
# ---------------------------------------------------------------------------


def check(objs):
    ok = True
    for o in objs:
        bm = bmesh.new()
        bm.from_mesh(o.data)
        nm = sum(1 for e in bm.edges if len(e.link_faces) != 2)
        vol = bm.calc_volume(signed=True)
        uvl = bm.loops.layers.uv.get("UVMap")
        uv_ok = uvl is not None and all(
            len({(round(l[uvl].uv.x, 5), round(l[uvl].uv.y, 5)) for l in f.loops}) == 1 for f in bm.faces
        )
        degenerate = sum(1 for f in bm.faces if f.calc_area() < 1e-9)
        # неокрашенная грань: UV (0, 0) — угол палитры (неон), а не центр ячейки
        unpainted = sum(1 for f in bm.faces if uvl is not None and f.loops[0][uvl].uv.length < 1e-6)
        bm.free()
        tr_ok = tuple(o.scale) == (1.0, 1.0, 1.0) and tuple(o.rotation_euler) == (0.0, 0.0, 0.0)
        print(f"[check] {o.name:7s} non-manifold {nm}, degenerate {degenerate}, unpainted {unpainted}, "
              f"volume {vol:.4f}, transforms {tr_ok}, uv-in-cell {uv_ok}")
        ok &= nm == 0 and degenerate == 0 and unpainted == 0 and vol > 0 and tr_ok and uv_ok
    grip = next((o for o in objs if o.name == "Grip"), None)
    if grip:
        lo = [min(v.co[i] for v in grip.data.vertices) for i in range(3)]
        hi = [max(v.co[i] for v in grip.data.vertices) for i in range(3)]
        c = [(a + b) / 2 for a, b in zip(lo, hi)]
        centered = all(abs(x) < 1e-4 for x in c)
        print(f"[check] центр Grip ({c[0]:.4f}, {c[1]:.4f}, {c[2]:.4f}) — точка хвата {'OK' if centered else 'СМЕЩЕНА'}")
        ok &= centered
    print("[check] OK" if ok else "[check] ЕСТЬ ПРОБЛЕМЫ")
    return ok


def report(objs, tag):
    lo = Vector((1e9, 1e9, 1e9))
    hi = Vector((-1e9, -1e9, -1e9))
    total = 0
    print(f"[{tag}] детали (стады, Z — вдоль клинка):")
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
    print(f"[{tag}] всё оружие: {size.x:.3f} x {size.y:.3f} x {size.z:.3f}; центр bbox z {center.z:.3f}; tris {total}")
    return hi.z - lo.z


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


def render_preview(path, objs, length):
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
    cam_data.ortho_scale = length * 1.12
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


# ---------------------------------------------------------------------------


def mirrored_copies(parts):
    """Зеркальные по X копии деталей (вторая модель пары): x → −x, порядок вершин граней развёрнут (нормали наружу)."""
    out = []
    for o in parts:
        me = o.data.copy()
        bm = bmesh.new()
        bm.from_mesh(me)
        for v in bm.verts:
            v.co.x = -v.co.x
        bmesh.ops.reverse_faces(bm, faces=bm.faces)
        bm.to_mesh(me)
        bm.free()
        c = bpy.data.objects.new(o.name + "_M", me)
        bpy.context.scene.collection.objects.link(c)
        out.append(c)
    return out


def run(name, single_name, makers, mirror=False):
    """Полный цикл: палитра → детали → отчёт/проверки → превью → FBX (детали и один меш) → .blend.
    mirror=True — ещё <name>_mirror.fbx: зеркальная копия (детали с теми же именами Blade/Guard/Grip/Pommel)."""
    args = parse_args(name)
    os.makedirs(args.out, exist_ok=True)
    png = pal.default_path()
    if not os.path.exists(png):
        pal.write_png(png)
    clear_scene()

    global GLOW_MAT
    mat = palette_material(png)
    GLOW_MAT = glow_material(png)
    parts = [make(mat) for make in makers]
    length = report(parts, name)
    check(parts)

    if not args.no_render:
        render_preview(os.path.join(args.out, f"{name}_preview.png"), parts, length)

    export_fbx(os.path.join(args.out, f"{name}.fbx"), parts)

    copies = []
    for o in parts:
        c = o.copy()
        c.data = o.data.copy()
        bpy.context.scene.collection.objects.link(c)
        copies.append(c)
    select_only(copies)
    bpy.ops.object.join()
    single = bpy.context.view_layer.objects.active
    single.name = single.data.name = single_name
    export_fbx(os.path.join(args.out, f"{name}_single.fbx"), [single])
    single.hide_set(True)
    single.hide_render = True

    if mirror:
        mparts = mirrored_copies(parts)
        for o in parts:
            o.name = o.name + "_L"  # имена освобождаются под зеркальную копию на время экспорта
        for m, o in zip(mparts, parts):
            m.name = o.name[:-2]
        print("[check] зеркальная копия:")
        check(mparts)
        export_fbx(os.path.join(args.out, f"{name}_mirror.fbx"), mparts)
        for m in mparts:
            m.name = m.name + "_Mirror"
            m.location.x = 1.0  # в .blend стоит рядом
        for o in parts:
            o.name = o.name[:-2]

    bpy.context.preferences.filepaths.save_version = 0
    bpy.ops.wm.save_as_mainfile(filepath=os.path.join(args.out, f"{name}.blend"))
    print(f"[{name}] готово:", args.out)
    return parts
