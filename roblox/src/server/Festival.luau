--!strict
-- Dresses the Hearth for the holiday that is on (Shared/Holidays): strings
-- of lights between the torches, snow or petals drifting from the beams,
-- and a great tree by the spawn, which opens the holiday's quests
-- and shop. Taken down when the holiday ends.

local Workspace = game:GetService("Workspace")

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Calendar = require(Shared.Calendar)
local Holidays = require(Shared.Holidays)
local Rng = require(Shared.Rng)

local Hearth = require(script.Parent.Hearth)

local Festival = {}

local TREE_AT = Vector3.new(-27, 0, 29)
local LIGHTS = 8 -- bulbs between two torches

type Style = {
	bulbs: { string },
	fall: { color: string, size: number, rate: number, speed: number },
	tree: (Model, Holidays.Def) -> BasePart,
}

local part, cylinder = Hearth.part, Hearth.cylinder

local function hex(value: string): Color3
	return Color3.fromHex(value)
end

local function bulb(model: Instance, at: Vector3, size: number, color: Color3)
	local p = part(model, "Bulb", Vector3.one * size, CFrame.new(at), color, Enum.Material.Neon)
	p.Shape = Enum.PartType.Ball
	p.CanCollide = false
	p.CanQuery = false
	p.CastShadow = false
end

-- A tall fir hung with lights, a star at the top.
local function fir(model: Model, def: Holidays.Def): BasePart
	local trunk = cylinder(model, "FirTrunk", 2.4, 5, TREE_AT + Vector3.new(0, 2.5, 0), hex("4a3424"), Enum.Material.Wood)
	local rng = Rng.derive("fir", def.id)
	for i = 0, 5 do
		local width = 13 - i * 2.1
		local y = 5 + i * 2.6
		local layer = cylinder(model, "FirLayer", width, 1.8, TREE_AT + Vector3.new(0, y, 0), hex("2f5a3a"), Enum.Material.Grass)
		layer.CanCollide = false
		local snow = cylinder(model, "FirSnow", width * 0.9, 0.4, TREE_AT + Vector3.new(0, y + 1, 0), hex("f4faff"), Enum.Material.Snow)
		snow.CanCollide = false
		for n = 1, 6 - i // 2 do
			local angle = (n / (6 - i // 2)) * math.pi * 2 + rng:float(0, 0.8)
			local reach = width / 2
			local color = ({ "ffcf6e", "e0563a", "8ec5ff", "ffe9c8" })[rng:int(1, 4)]
			bulb(model, TREE_AT + Vector3.new(math.cos(angle) * reach, y - 0.4, math.sin(angle) * reach), 0.8, hex(color))
		end
	end
	bulb(model, TREE_AT + Vector3.new(0, 21.4, 0), 2, hex("fff4d6"))
	return trunk
end

-- A cherry tree in full flower.
local function cherry(model: Model, def: Holidays.Def): BasePart
	local trunk = cylinder(model, "CherryTrunk", 2.6, 10, TREE_AT + Vector3.new(0, 5, 0), hex("5a3a34"), Enum.Material.Wood)
	local rng = Rng.derive("cherry", def.id)
	for i = 0, 8 do
		local angle = i / 9 * math.pi * 2
		local reach = if i % 3 == 0 then 1.5 else 5
		local at = TREE_AT + Vector3.new(math.cos(angle) * reach, 12 + rng:float(-1, 3), math.sin(angle) * reach)
		local crown = part(
			model,
			"CherryCrown",
			Vector3.one * rng:float(5.5, 8),
			CFrame.new(at),
			hex(({ "ffc8dc", "ffb0cc", "ffe0ec" })[rng:int(1, 3)]),
			Enum.Material.Grass
		)
		crown.Shape = Enum.PartType.Ball
		crown.CanCollide = false
	end
	return trunk
end

local STYLES: { [string]: Style } = {
	snow = {
		bulbs = { "ffcf6e", "e0563a", "8ec5ff", "9be06a" },
		fall = { color = "ffffff", size = 0.35, rate = 45, speed = 3 },
		tree = fir,
	},
	flowers = {
		bulbs = { "ffc8dc", "fff0c8", "b7ddc0" },
		fall = { color = "ffc8dc", size = 0.4, rate = 35, speed = 3 },
		tree = cherry,
	},
}

local up: Model? = nil
local upFor = ""

local function takeDown()
	if up then
		up:Destroy()
		up = nil
	end
	upFor = ""
end

local function dress(def: Holidays.Def)
	local style = STYLES[def.decor] or STYLES.snow
	local model = Instance.new("Model")
	model.Name = "Festival"
	-- Strings of lights, sagging from torch to torch.
	for i, torch in Hearth.torches do
		local from = torch + Vector3.new(0, 10, 0)
		local to = Hearth.torches[i % #Hearth.torches + 1] + Vector3.new(0, 10, 0)
		for n = 1, LIGHTS do
			local t = n / (LIGHTS + 1)
			local sag = Vector3.new(0, -math.sin(t * math.pi) * 1.6, 0)
			bulb(model, from:Lerp(to, t) + sag, 0.6, hex(style.bulbs[(n + i) % #style.bulbs + 1]))
		end
	end
	-- What drifts down from the beams. It is gone before it reaches the rug.
	local sky = part(model, "Sky", Vector3.new(130, 1, 130), CFrame.new(0, 27, 0), Color3.new(1, 1, 1), Enum.Material.SmoothPlastic)
	sky.Transparency = 1
	sky.CanCollide = false
	sky.CanQuery = false
	sky.CastShadow = false
	local fall = Instance.new("ParticleEmitter")
	fall.EmissionDirection = Enum.NormalId.Bottom
	fall.Color = ColorSequence.new(hex(style.fall.color))
	fall.Size = NumberSequence.new(style.fall.size)
	fall.LightEmission = 0.4
	fall.Rate = style.fall.rate
	fall.Speed = NumberRange.new(style.fall.speed * 0.8, style.fall.speed * 1.2)
	fall.Lifetime = NumberRange.new(20 / style.fall.speed)
	fall.SpreadAngle = Vector2.new(12, 12)
	fall.Transparency = NumberSequence.new(0.15, 1)
	fall.RotSpeed = NumberRange.new(-60, 60)
	fall.Parent = sky
	-- The tree, and the way into the holiday's screen.
	local trunk = style.tree(model, def)
	local lamp = Instance.new("PointLight")
	lamp.Color = def.color
	lamp.Range = 30
	lamp.Brightness = 1.4
	lamp.Parent = trunk
	local before = CFrame.lookAt(TREE_AT, Vector3.new(0, 0, 22)) * CFrame.new(0, 4.6, -8)
	Hearth.sign(model, before, string.upper(def.name), `Quests, and a shop that takes {def.tokens}`, def.color, 9, true)
	Hearth.station(trunk, "Celebrate", def.name, "events", 5)
	model.Parent = Workspace
	up = model
	upFor = def.id
end

-- Puts up or takes down what today asks for.
function Festival.refresh()
	local holiday = Calendar.holiday(os.time())
	local want = if holiday then holiday.def.id else ""
	if want == upFor then
		return
	end
	takeDown()
	if holiday then
		dress(holiday.def)
	end
end

return Festival
