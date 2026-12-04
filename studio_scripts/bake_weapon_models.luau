--!nonstrict
-- Запекание 3D-моделей оружия в плейс: ReplicatedStorage.WeaponModels.<ModelAssetId>.
--
-- Зачем: раньше сервер в каждой сессии грузил модели через InsertService:LoadAsset. Это падает
-- с "User is not authorized to access Asset" (локальный сервер Studio с несколькими игроками,
-- сбои сети, троттлинг), и тогда у других игроков вместо модели — запасной меч из двух Part.
-- Запечённые шаблоны лежат в самом плейсе и реплицируются всем клиентам; SwordBuilder.getTemplate
-- берёт их первыми и грузит из сети только то, чего в папке нет.
--
-- Запуск: Studio, режим Edit, Command Bar (или execute_luau):
--   loadstring(<содержимое файла>)()   — либо вставить текст целиком в Command Bar.
-- После запуска СОХРАНИТЕ плейс (Ctrl+S) и опубликуйте (File → Publish to Roblox).
-- Новое оружие с ModelAssetId — просто запустить скрипт ещё раз: готовые шаблоны пропускаются,
-- force = true пересобирает все.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local force = false

local SwordBuilder = require(ReplicatedStorage.Shared.Util.SwordBuilder)
local Weapons = require(ReplicatedStorage.Shared.Config.Weapons)

local folder = ReplicatedStorage:FindFirstChild(SwordBuilder.ModelFolderName)
if not folder then
	folder = Instance.new("Folder")
	folder.Name = SwordBuilder.ModelFolderName
	folder.Parent = ReplicatedStorage
end

local report = {}
for id, weapon in Weapons.List do
	local assetId = weapon.Look and weapon.Look.ModelAssetId
	if type(assetId) == "number" and assetId > 0 then
		local existing = folder:FindFirstChild(tostring(assetId))
		if existing and not force then
			table.insert(report, ("%s (%d): уже запечён"):format(id, assetId))
		else
			local template = SwordBuilder.buildTemplate(assetId)
			if template then
				if existing then
					existing:Destroy()
				end
				template:SetAttribute("WeaponId", id)
				template.Parent = folder
				table.insert(report, ("%s (%d): запечён, деталей %d"):format(id, assetId, #template:GetChildren()))
			else
				table.insert(report, ("%s (%d): НЕ ЗАГРУЗИЛСЯ — см. Output"):format(id, assetId))
			end
			task.wait()
		end
	end
end
table.sort(report)
local text = table.concat(report, "\n")
print(text)
return text
