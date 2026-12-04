"""Компактный дамп KeyframeSequence (см. studio_scripts/README в коды_документация.md, раздел 31) → .rbxmx.

Формат дампа (строки):
  S <имя> <loop 0/1> <Priority.Value>
  K <время> <имя ключа>
  P <глубина> <имя части> <rx> <ry> <rz> s<EasingStyle.Value>d<EasingDirection.Value>w<Weight> [p <x> <y> <z>]
  M <имя маркера> [значение]
Поворот — CFrame.fromEulerAnglesXYZ(rx, ry, rz) (= ToEulerAnglesXYZ в Studio).

Запуск: python kfs_to_rbxmx.py <дамп.txt> <папка_вывода>  → <папка>/<имя>.rbxmx на каждую S-секцию.
Файл .rbxmx — это то, что Open Cloud принимает как assetType "Animation".
"""
import math
import os
import re
import sys
from xml.sax.saxutils import escape


def euler_xyz(rx, ry, rz):
    cx, sx = math.cos(rx), math.sin(rx)
    cy, sy = math.cos(ry), math.sin(ry)
    cz, sz = math.cos(rz), math.sin(rz)
    # R = Rx * Ry * Rz
    return [
        [cy * cz, -cy * sz, sy],
        [cx * sz + sx * sy * cz, cx * cz - sx * sy * sz, -sx * cy],
        [sx * sz - cx * sy * cz, sx * cz + cx * sy * sz, cx * cy],
    ]


class Writer:
    def __init__(self):
        self.out = []
        self.ref = 0

    def open(self, cls):
        self.out.append(f'<Item class="{cls}" referent="RBX{self.ref}"><Properties>')
        self.ref += 1

    def props_end(self):
        self.out.append("</Properties>")

    def close(self):
        self.out.append("</Item>")

    def string(self, name, value):
        self.out.append(f'<string name="{name}">{escape(value)}</string>')


def convert(lines):
    """Возвращает список (имя, xml)."""
    results = []
    w = None
    name = None
    stack = []  # открытые Pose (глубины)
    in_keyframe = False

    def close_poses(depth):
        while len(stack) > depth:
            stack.pop()
            w.close()

    def finish_keyframe():
        nonlocal in_keyframe
        if in_keyframe:
            close_poses(0)
            w.close()
            in_keyframe = False

    def finish_sequence():
        if w is not None:
            finish_keyframe()
            w.close()
            w.out.append("</roblox>")
            results.append((name, "".join(w.out)))

    for raw in lines:
        line = raw.rstrip("\r\n")
        if not line.strip():
            continue
        tag = line[0]
        if tag == "S":
            finish_sequence()
            _, name, loop, prio = line.split()
            w = Writer()
            w.out.append('<roblox xmlns:xmime="http://www.w3.org/2005/05/xmlmime" version="4">')
            w.open("KeyframeSequence")
            w.string("Name", name)
            w.out.append(f'<bool name="Loop">{"true" if loop == "1" else "false"}</bool>')
            w.out.append(f'<token name="Priority">{int(prio)}</token>')
            w.props_end()
        elif tag == "K":
            finish_keyframe()
            parts = line.split(" ", 2)
            w.open("Keyframe")
            w.string("Name", parts[2] if len(parts) > 2 else "Keyframe")
            w.out.append(f'<float name="Time">{float(parts[1])}</float>')
            w.props_end()
            in_keyframe = True
        elif tag == "P":
            t = line.split()
            depth, pname = int(t[1]), t[2]
            rx, ry, rz = float(t[3]), float(t[4]), float(t[5])
            m = re.fullmatch(r"s(\d+)d(\d+)w([-\d.]+)", t[6])
            style, direction, weight = int(m.group(1)), int(m.group(2)), float(m.group(3))
            px = py = pz = 0.0
            if len(t) > 7 and t[7] == "p":
                px, py, pz = float(t[8]), float(t[9]), float(t[10])
            close_poses(depth)
            r = euler_xyz(rx, ry, rz)
            w.open("Pose")
            w.string("Name", pname)
            w.out.append(
                '<CoordinateFrame name="CFrame">'
                f"<X>{px}</X><Y>{py}</Y><Z>{pz}</Z>"
                f"<R00>{r[0][0]}</R00><R01>{r[0][1]}</R01><R02>{r[0][2]}</R02>"
                f"<R10>{r[1][0]}</R10><R11>{r[1][1]}</R11><R12>{r[1][2]}</R12>"
                f"<R20>{r[2][0]}</R20><R21>{r[2][1]}</R21><R22>{r[2][2]}</R22>"
                "</CoordinateFrame>"
            )
            w.out.append(f'<token name="EasingStyle">{style}</token>')
            w.out.append(f'<token name="EasingDirection">{direction}</token>')
            w.out.append(f'<float name="Weight">{weight}</float>')
            w.props_end()
            stack.append(depth)
        elif tag == "M":
            close_poses(0)
            parts = line.split(" ", 2)
            w.open("KeyframeMarker")
            w.string("Name", parts[1])
            w.string("Value", parts[2] if len(parts) > 2 else "")
            w.props_end()
            w.close()
    finish_sequence()
    return results


def main():
    src, outdir = sys.argv[1], sys.argv[2]
    os.makedirs(outdir, exist_ok=True)
    with open(src, encoding="utf-8") as fh:
        for name, xml in convert(fh):
            path = os.path.join(outdir, name + ".rbxmx")
            with open(path, "w", encoding="utf-8") as out:
                out.write(xml)
            print(path)


if __name__ == "__main__":
    main()
