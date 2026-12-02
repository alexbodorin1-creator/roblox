# Пайплайн пака моделей города одной командой:
#   1) Blender (без интерфейса) собирает пак → assets/models/town_pack/town_pack.{fbx,glb,blend}
#      и манифест src/shared/Config/TownPackModels.luau;
#   2) если задан $env:ROBLOX_OPEN_CLOUD_KEY — загружает FBX в Roblox (новый ассет или новая версия)
#      и пишет ID в src/shared/Config/TownPackAsset.luau;
#   3) Rojo (rojo serve) синхронизирует конфиги в Studio; расстановку делает TownBuilder.
#
# Запуск из корня репозитория:
#   powershell -ExecutionPolicy Bypass -File tools/town_pipeline.ps1 -UserId 861917278
# Параметры: -Blender <путь к blender.exe>, -SkipUpload, -GroupId <id>.

param(
	[string]$Blender = "",
	[string]$UserId = $env:ROBLOX_CREATOR_USER_ID,
	[string]$GroupId = $env:ROBLOX_CREATOR_GROUP_ID,
	[switch]$SkipUpload
)

$ErrorActionPreference = "Stop"
$Repo = Split-Path -Parent $PSScriptRoot

if (-not $Blender) {
	$candidates = @(
		"D:\SteamLibrary\steamapps\common\Blender\blender.exe",
		"C:\Program Files\Blender Foundation\Blender 5.3\blender.exe",
		"C:\Program Files\Blender Foundation\Blender 5.2\blender.exe"
	)
	$Blender = $candidates | Where-Object { Test-Path $_ } | Select-Object -First 1
	if (-not $Blender) {
		$cmd = Get-Command blender -ErrorAction SilentlyContinue
		if ($cmd) { $Blender = $cmd.Source }
	}
}
if (-not $Blender -or -not (Test-Path $Blender)) { throw "Не найден blender.exe — укажите -Blender <путь>" }

Write-Host "[1/3] Blender: сборка и экспорт пака..." -ForegroundColor Cyan
& $Blender -b --factory-startup --python (Join-Path $Repo "blender_scripts\town_pack.py") -- --repo $Repo |
	Where-Object { $_ -match "TownPack:|Манифест|Error|Traceback" }
if ($LASTEXITCODE -ne 0) { throw "Blender завершился с кодом $LASTEXITCODE" }

if ($SkipUpload) {
	Write-Host "[2/3] Загрузка пропущена (-SkipUpload)." -ForegroundColor Yellow
} elseif (-not $env:ROBLOX_OPEN_CLOUD_KEY) {
	Write-Host "[2/3] Нет `$env:ROBLOX_OPEN_CLOUD_KEY — загрузку сделайте через Claude (MCP) или задайте ключ и повторите." -ForegroundColor Yellow
} else {
	Write-Host "[2/3] Open Cloud: загрузка town_pack.fbx..." -ForegroundColor Cyan
	$uploadArgs = @((Join-Path $Repo "tools\upload_town_pack.py"))
	if ($GroupId) { $uploadArgs += @("--group-id", $GroupId) } else { $uploadArgs += @("--user-id", $UserId) }
	python @uploadArgs
	if ($LASTEXITCODE -ne 0) { throw "Загрузка не удалась" }
}

Write-Host "[3/3] Расстановка в Studio (rojo serve должен быть запущен):" -ForegroundColor Cyan
Write-Host "  Command Bar (режим Edit):"
Write-Host "    require(game.ServerScriptService.Server.Tools.TownBuilder:Clone()).build({ terrain = true })"
Write-Host "  или просто Play: сервер сам пересоберёт город, если ассет/раскладка поменялись (без сохранения в плейс)."
