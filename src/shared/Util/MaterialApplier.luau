--!strict

-- Применяет стили из Config/Materials к деталям с атрибутом MaterialKey.
-- Работает и на сервере (при старте), и из Studio (require из плагина/MCP).
-- Не трогает коллизии, запросы и геометрию — только внешний вид.

local MaterialService = game:GetService("MaterialService")

local Materials = require(script.Parent.Parent.Config.Materials)

local MaterialApplier = {}

local function isAssetId(value: string?): boolean
	return type(value) == "string" and string.match(value, "^rbxassetid://%d+$") ~= nil
end

-- Имя готового MaterialVariant для стиля или nil (нет валидных ID → встроенный материал).
local enabledVariants: { [string]: boolean } = {}

function MaterialApplier.ensureVariants(): number
	local created = 0
	table.clear(enabledVariants)
	for _, style in Materials.Styles do
		local v = style.Variant
		if not v or enabledVariants[v.Name] ~= nil then
			continue
		end
		if not isAssetId(v.ColorMap) then
			enabledVariants[v.Name] = false
			continue
		end
		local ok, err = pcall(function()
			local variant = MaterialService:FindFirstChild(v.Name)
			if not (variant and variant:IsA("MaterialVariant")) then
				variant = Instance.new("MaterialVariant")
				variant.Name = v.Name
				created += 1
			end
			local mv = variant :: MaterialVariant
			mv.BaseMaterial = style.Material
			mv.ColorMap = v.ColorMap :: string
			if isAssetId(v.NormalMap) then
				mv.NormalMap = v.NormalMap :: string
			end
			if isAssetId(v.RoughnessMap) then
				mv.RoughnessMap = v.RoughnessMap :: string
			end
			if isAssetId(v.MetalnessMap) then
				mv.MetalnessMap = v.MetalnessMap :: string
			end
			mv.StudsPerTile = v.StudsPerTile or 8
			mv.Parent = MaterialService
		end)
		enabledVariants[v.Name] = ok
		if not ok then
			warn(
				"[Материалы] не удалось создать MaterialVariant "
					.. v.Name
					.. ": "
					.. tostring(err)
			)
		end
	end
	return created
end

function MaterialApplier.applyPart(part: BasePart, key: string): boolean
	local style = Materials.get(key)
	if not style then
		return false
	end
	part.Material = style.Material
	if style.Color then
		part.Color = style.Color
	end
	part.Reflectance = style.Reflectance or 0
	if style.Transparency ~= nil then
		part.Transparency = style.Transparency
	end
	if style.CastShadow ~= nil then
		part.CastShadow = style.CastShadow
	end
	local v = style.Variant
	part.MaterialVariant = if v and enabledVariants[v.Name] then v.Name else ""
	return true
end

-- Красит все детали под root, у которых есть MaterialKey. Возвращает (покрашено, неизвестных ключей).
function MaterialApplier.applyTree(root: Instance): (number, number)
	local applied, unknown = 0, 0
	for _, d in root:GetDescendants() do
		if d:IsA("BasePart") then
			local key = d:GetAttribute(Materials.Attribute)
			if type(key) == "string" then
				if MaterialApplier.applyPart(d, key) then
					applied += 1
				else
					unknown += 1
				end
			end
		end
	end
	return applied, unknown
end

-- Точка входа для сервера: варианты + покраска мира.
function MaterialApplier.init()
	MaterialApplier.ensureVariants()
	local world = workspace:FindFirstChild("World")
	if world then
		local _, unknown = MaterialApplier.applyTree(world)
		if unknown > 0 then
			warn(
				("[Материалы] деталей с неизвестным MaterialKey: %d"):format(
					unknown
				)
			)
		end
	end
end

return MaterialApplier
