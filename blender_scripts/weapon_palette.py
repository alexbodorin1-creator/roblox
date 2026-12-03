"""
Общая палитра оружия WeaponPalette.png (docs/оружие_3d_тз.md, раздел 3).

256 × 256 px, сетка 8 × 8, ячейка 32 px. Строка = семейство материала, столбец — оттенок.
Модуль без зависимостей: работает и в обычном Python, и внутри Blender (import weapon_palette).

Запуск:
    python blender_scripts/weapon_palette.py                 -> assets/textures/WeaponPalette.png
    python blender_scripts/weapon_palette.py --out <файл.png>

Использование в генераторах моделей:
    from weapon_palette import cell_uv, CELLS
    u, v = cell_uv(*CELLS["steel_mid"])      # центр ячейки, v снизу вверх (как в UV Blender)
"""

import os
import struct
import sys
import zlib

GRID = 8
CELL_PX = 32
SIZE = GRID * CELL_PX

# PALETTE[строка][столбец] — HEX sRGB. Строка 0 — верх картинки.
PALETTE = [
    # 0 Сталь
    ["F2F5FA", "D2D8E0", "A9B1BD", "7E8794", "5C6470", "3E444E", "2A2E36", "1A1C22"],
    # 1 Железо и ржавчина
    ["8E8A86", "6F6A66", "B9784A", "94532F", "6A3A22", "4A3A32", "3A3634", "57483C"],
    # 2 Дерево
    ["B98A5C", "93653E", "6E4A2C", "C9A06E", "5A3E2A", "7A6450", "7B3F22", "33261E"],
    # 3 Кожа и ткань
    ["8A5A3A", "6B4128", "4A2C1C", "CDBB98", "A8957A", "9C8F78", "3F3A36", "24222A"],
    # 4 Красная ткань, золото, бронза
    ["B3262E", "7E1820", "FFE08A", "D9A93E", "9C7425", "A8723E", "6E4826", "C9A45A"],
    # 5 Тёмный матовый металл (T3–T4)
    ["6A6F80", "4C5060", "363946", "262833", "1B1C25", "3A2E52", "24344F", "121218"],
    # 6 Кристаллы и камни
    ["DFF6FF", "9ADBEF", "5AA6C4", "C9A2FF", "8E5AE0", "5A2EA0", "FF9A3C", "8A2E12"],
    # 7 Неон (только превью; в Roblox — Material Neon + Color)
    ["3CF2FF", "FF3CC8", "B25CFF", "FFC83C", "FF7A1E", "4C8CFF", "FFFFFF", "FF2A1E"],
]

# Имена ячеек: (столбец, строка)
CELLS = {
    "steel_edge": (0, 0), "steel_light": (1, 0), "steel_mid": (2, 0), "steel_shadow": (3, 0),
    "steel_fuller": (4, 0), "steel_blued": (5, 0), "steel_dark": (6, 0), "steel_black": (7, 0),
    "iron": (0, 1), "iron_old": (1, 1), "rust_light": (2, 1), "rust": (3, 1),
    "rust_dark": (4, 1), "scale": (5, 1), "rivet": (6, 1), "grime": (7, 1),
    "wood_light": (0, 2), "wood": (1, 2), "wood_dark": (2, 2), "wood_end": (3, 2),
    "bark": (4, 2), "wood_old": (5, 2), "wood_lacquer": (6, 2), "wood_charred": (7, 2),
    "leather_light": (0, 3), "leather": (1, 3), "leather_dark": (2, 3), "linen": (3, 3),
    "linen_shadow": (4, 3), "bandage": (5, 3), "cord": (6, 3), "cloth_black": (7, 3),
    "red": (0, 4), "red_shadow": (1, 4), "gold_light": (2, 4), "gold": (3, 4),
    "gold_shadow": (4, 4), "bronze": (5, 4), "bronze_shadow": (6, 4), "brass": (7, 4),
    "dark_edge": (0, 5), "dark_1": (1, 5), "dark_2": (2, 5), "dark_3": (3, 5),
    "dark_4": (4, 5), "dark_violet": (5, 5), "dark_blue": (6, 5), "dark_black": (7, 5),
    "ice_light": (0, 6), "ice": (1, 6), "ice_shadow": (2, 6), "amethyst_light": (3, 6),
    "amethyst": (4, 6), "amethyst_shadow": (5, 6), "amber": (6, 6), "lava_shadow": (7, 6),
    "neon_cyan": (0, 7), "neon_pink": (1, 7), "neon_violet": (2, 7), "neon_gold": (3, 7),
    "neon_orange": (4, 7), "neon_blue": (5, 7), "neon_white": (6, 7), "neon_red": (7, 7),
}


def cell_uv(col, row):
    """UV центра ячейки. V считается снизу (UV Blender/Roblox), строка 0 — верх картинки."""
    return (col + 0.5) / GRID, 1.0 - (row + 0.5) / GRID


def rgb(col, row):
    h = PALETTE[row][col]
    return tuple(int(h[i : i + 2], 16) for i in (0, 2, 4))


def write_png(path):
    """Пишет RGB PNG без сторонних библиотек."""
    rows = []
    for py in range(SIZE):
        r = py // CELL_PX
        line = bytearray([0])  # фильтр None
        for px in range(SIZE):
            line += bytes(rgb(px // CELL_PX, r))
        rows.append(bytes(line))
    raw = b"".join(rows)

    def chunk(tag, data):
        c = struct.pack(">I", len(data)) + tag + data
        return c + struct.pack(">I", zlib.crc32(tag + data) & 0xFFFFFFFF)

    png = b"\x89PNG\r\n\x1a\n"
    png += chunk(b"IHDR", struct.pack(">IIBBBBB", SIZE, SIZE, 8, 2, 0, 0, 0))
    png += chunk(b"IDAT", zlib.compress(raw, 9))
    png += chunk(b"IEND", b"")
    os.makedirs(os.path.dirname(os.path.abspath(path)), exist_ok=True)
    with open(path, "wb") as f:
        f.write(png)
    return path


def default_path():
    here = os.path.dirname(os.path.abspath(__file__))
    return os.path.normpath(os.path.join(here, "..", "assets", "textures", "WeaponPalette.png"))


if __name__ == "__main__":
    out = default_path()
    if "--out" in sys.argv:
        out = sys.argv[sys.argv.index("--out") + 1]
    print("[palette]", write_png(out))
