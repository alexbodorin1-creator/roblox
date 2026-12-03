# -*- coding: utf-8 -*-
"""
Экспорт косы (assets/models/scyth/): .blend, FBX по частям, FBX одним мешем, FBX эффектов, превью.
Геометрию и материалы строит blender_scripts/scyth.py (его можно запускать и в открытом Blender).

Запуск (без интерфейса):
  "C:\Program Files\Blender Foundation\Blender 5.2\blender.exe" -b --factory-startup --python blender_scripts/scyth_export.py
Аргументы после `--`: `--out <папка>` и `--no-render`.
"""
import math
import os
import sys
import runpy

import bpy
from mathutils import Vector

HERE = os.path.dirname(os.path.abspath(__file__))
REPO = os.path.dirname(HERE)
ARGS = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
OUT = os.path.join(REPO, "assets", "models", "scyth")
if "--out" in ARGS:
    OUT = os.path.abspath(ARGS[ARGS.index("--out") + 1])
RENDER = "--no-render" not in ARGS

PARTS = ["Shaft_Body", "Shaft_Rings", "Pommel_Tip", "Collar_Base", "Blade_Main", "Blade_Edge"]
FX = ["FX_Ribbons", "FX_Sparks"]


def select(names):
    vl = bpy.context.view_layer
    for o in bpy.data.objects:
        o.select_set(False)
    objs = [bpy.data.objects[n] for n in names if n in bpy.data.objects]
    for o in objs:
        o.select_set(True)
    vl.objects.active = objs[0]
    return objs


def export(path, names):
    select(names)
    bpy.ops.export_scene.fbx(filepath=path, use_selection=True, object_types={'MESH'},
                             mesh_smooth_type='FACE', add_leaf_bones=False, bake_anim=False)
    print("[export]", path)


def joined_copy(names, name):
    dups = []
    for n in names:
        o = bpy.data.objects[n]
        d = o.copy()
        d.data = o.data.copy()
        bpy.context.scene.collection.objects.link(d)
        dups.append(d)
    select([d.name for d in dups])
    with bpy.context.temp_override(active_object=dups[0], selected_objects=dups,
                                   selected_editable_objects=dups):
        bpy.ops.object.join()
    obj = bpy.context.view_layer.objects.active
    obj.name = obj.data.name = name
    return obj


def render_preview(path, hide):
    sc = bpy.context.scene
    for eng in ('BLENDER_EEVEE_NEXT', 'BLENDER_EEVEE'):
        try:
            sc.render.engine = eng
            break
        except Exception:
            pass
    world = sc.world or bpy.data.worlds.new("World")
    sc.world = world
    try:
        world.use_nodes = True
        world.node_tree.nodes["Background"].inputs[0].default_value = (0.03, 0.03, 0.04, 1)
    except Exception:
        pass
    hide.hide_render = True
    sun = bpy.data.lights.new("PreviewSun", 'SUN')
    sun.energy = 3.0
    sun_obj = bpy.data.objects.new("PreviewSun", sun)
    sun_obj.rotation_euler = (math.radians(50), math.radians(-20), math.radians(-30))
    sc.collection.objects.link(sun_obj)
    cam_data = bpy.data.cameras.new("PreviewCam")
    cam_data.type = 'ORTHO'
    cam_data.ortho_scale = 6.4
    cam = bpy.data.objects.new("PreviewCam", cam_data)
    cam.location = (-2.2, -8.0, 1.2)
    cam.rotation_euler = (Vector((-1.0, 0.0, 0.05)) - cam.location).to_track_quat('-Z', 'Y').to_euler()
    sc.collection.objects.link(cam)
    sc.camera = cam
    sc.render.resolution_x = sc.render.resolution_y = 1024
    sc.render.filepath = path
    bpy.ops.render.render(write_still=True)


def main():
    os.makedirs(OUT, exist_ok=True)
    bpy.ops.wm.read_factory_settings(use_empty=True)
    runpy.run_path(os.path.join(HERE, "scyth.py"), run_name="__main__")
    for scr in bpy.data.screens:
        for area in scr.areas:
            for sp in area.spaces:
                if sp.type == 'VIEW_3D':
                    sp.shading.type = 'MATERIAL'
    bpy.ops.wm.save_as_mainfile(filepath=os.path.join(OUT, "scyth.blend"))
    export(os.path.join(OUT, "scyth.fbx"), PARTS)
    export(os.path.join(OUT, "scyth_fx.fbx"), FX)
    single = joined_copy(PARTS, "Scythe")
    export(os.path.join(OUT, "scyth_single.fbx"), ["Scythe"])
    if RENDER:
        render_preview(os.path.join(OUT, "scyth_preview.png"), single)


main()
