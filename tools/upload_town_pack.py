"""Загрузка пака town_pack в Roblox через Open Cloud (без Studio и без MCP).

Создаёт Model-ассет при первом запуске, дальше выкладывает НОВУЮ ВЕРСИЮ того же ассета
(Open Cloud обновляет содержимое только у .fbx — поэтому основной формат пака FBX).
ID ассета записывается в src/shared/Config/TownPackAsset.luau → Rojo синхронизирует его
в Studio, а TownBuilder ставит модели.

Нужен Open Cloud API-ключ (create.roblox.com → Open Cloud → API Keys):
  * Access Permissions → Assets API → Read + Write (asset:read, asset:write);
  * владелец ключа — тот же пользователь/группа, что владеет игрой.
Ключ передаётся ТОЛЬКО через переменную окружения, в репозиторий не попадает:
  PowerShell:  $env:ROBLOX_OPEN_CLOUD_KEY = "<ключ>"

Запуск:
  python tools/upload_town_pack.py --user-id 861917278
  python tools/upload_town_pack.py --group-id <id>          # если игра групповая
  python tools/upload_town_pack.py --file assets/models/town_pack/town_pack.glb --new   # GLB, всегда новый ассет
"""

import argparse
import json
import mimetypes
import os
import re
import sys
import time
import urllib.error
import urllib.request
import uuid
from datetime import datetime, timezone

API = "https://apis.roblox.com/assets/v1"
REPO = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
ASSET_LUAU = os.path.join(REPO, "src", "shared", "Config", "TownPackAsset.luau")
DEFAULT_FILE = os.path.join(REPO, "assets", "models", "town_pack", "town_pack.fbx")
CONTENT_TYPES = {".fbx": "model/fbx", ".glb": "model/gltf-binary", ".gltf": "model/gltf+json"}


def read_current_asset_id() -> int:
    try:
        with open(ASSET_LUAU, encoding="utf-8") as f:
            m = re.search(r"AssetId\s*=\s*(\d+)", f.read())
            return int(m.group(1)) if m else 0
    except FileNotFoundError:
        return 0


def write_asset_luau(asset_id: int, source: str) -> None:
    rel = os.path.relpath(source, REPO).replace("\\", "/")
    stamp = datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")
    text = (
        "--!strict\n"
        "-- СГЕНЕРИРОВАНО tools/upload_town_pack.py (или вписывается после загрузки через MCP).\n"
        "-- Model-ассет пака town_pack (assets/models/town_pack/town_pack.fbx).\n"
        "-- AssetId = 0 → ассета ещё нет: TownBuilder ставит макеты-коробки нужного размера.\n"
        "return {\n"
        f"\tAssetId = {asset_id},\n"
        f'\tSource = "{rel}",\n'
        f'\tUploaded = "{stamp}",\n'
        "}\n"
    )
    with open(ASSET_LUAU, "w", encoding="utf-8", newline="\n") as f:
        f.write(text)


def multipart(fields: dict, file_path: str):
    boundary = uuid.uuid4().hex
    body = bytearray()
    for name, value in fields.items():
        body += f"--{boundary}\r\nContent-Disposition: form-data; name=\"{name}\"\r\n\r\n".encode()
        body += (value if isinstance(value, str) else json.dumps(value)).encode() + b"\r\n"
    ext = os.path.splitext(file_path)[1].lower()
    ctype = CONTENT_TYPES.get(ext) or mimetypes.guess_type(file_path)[0] or "application/octet-stream"
    with open(file_path, "rb") as f:
        data = f.read()
    body += (
        f"--{boundary}\r\nContent-Disposition: form-data; name=\"fileContent\"; "
        f"filename=\"{os.path.basename(file_path)}\"\r\nContent-Type: {ctype}\r\n\r\n"
    ).encode()
    body += data + b"\r\n" + f"--{boundary}--\r\n".encode()
    return bytes(body), f"multipart/form-data; boundary={boundary}"


def call(method: str, url: str, key: str, body: bytes | None = None, ctype: str | None = None) -> dict:
    req = urllib.request.Request(url, data=body, method=method)
    req.add_header("x-api-key", key)
    if ctype:
        req.add_header("Content-Type", ctype)
    try:
        with urllib.request.urlopen(req, timeout=120) as resp:
            return json.loads(resp.read() or b"{}")
    except urllib.error.HTTPError as e:
        detail = e.read().decode(errors="replace")
        sys.exit(f"Open Cloud {method} {url} → {e.code}: {detail}")


def wait_operation(op_path: str, key: str) -> dict:
    op_id = op_path.split("/")[-1]
    for _ in range(60):
        op = call("GET", f"{API}/operations/{op_id}", key)
        if op.get("done"):
            return op
        time.sleep(2)
    sys.exit(f"операция {op_id} не завершилась за 2 минуты — проверьте позже: GET {API}/operations/{op_id}")


def main() -> None:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--file", default=DEFAULT_FILE)
    ap.add_argument("--user-id", default=os.environ.get("ROBLOX_CREATOR_USER_ID"))
    ap.add_argument("--group-id", default=os.environ.get("ROBLOX_CREATOR_GROUP_ID"))
    ap.add_argument("--new", action="store_true", help="всегда создавать новый ассет")
    args = ap.parse_args()

    key = os.environ.get("ROBLOX_OPEN_CLOUD_KEY")
    if not key:
        sys.exit("нет переменной окружения ROBLOX_OPEN_CLOUD_KEY (Open Cloud API-ключ с asset:read/asset:write)")
    if not (args.user_id or args.group_id):
        sys.exit("укажите --user-id (или --group-id) владельца игры")
    path = os.path.abspath(args.file)
    if not os.path.isfile(path):
        sys.exit(f"нет файла {path} — сначала экспорт из Blender (tools/town_pipeline.ps1)")

    creator = {"groupId": str(args.group_id)} if args.group_id else {"userId": str(args.user_id)}
    current = 0 if args.new else read_current_asset_id()
    is_fbx = path.lower().endswith(".fbx")

    if current and is_fbx:
        request = {"assetType": "Model", "assetId": str(current), "creationContext": {"creator": creator}}
        body, ctype = multipart({"request": request}, path)
        op = call("PATCH", f"{API}/assets/{current}", key, body, ctype)
        action = f"новая версия ассета {current}"
    else:
        request = {
            "assetType": "Model",
            "displayName": "TownPack",
            "description": "Starter town model pack (houses, shop, lamp, brazier, crate, barrel, bench, market stall)",
            "creationContext": {"creator": creator},
        }
        body, ctype = multipart({"request": request}, path)
        op = call("POST", f"{API}/assets", key, body, ctype)
        action = "новый ассет"

    result = wait_operation(op["path"], key)
    if "error" in result:
        sys.exit(f"загрузка не удалась: {result['error']}")
    response = result.get("response", {})
    asset_id = int(response.get("assetId") or current)
    state = (response.get("moderationResult") or {}).get("moderationState", "?")
    write_asset_luau(asset_id, path)
    print(f"{action}: assetId={asset_id}, модерация: {state}")
    print(f"записано в {os.path.relpath(ASSET_LUAU, REPO)}")
    if state not in ("Approved", "?"):
        print("ассет ещё на модерации — TownBuilder поставит макеты, пока он не станет доступен")


if __name__ == "__main__":
    main()
