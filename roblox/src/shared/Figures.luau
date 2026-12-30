--!strict
-- The people of the tower (Shared/Folk) and the merchant, built out of
-- parts, with the corner each of them works in. Used by the server for
-- their rooms and by each player's own client for the Hearth, where only
-- those stand whom that player has freed.
--
-- A figure faces along the CFrame it is given and stands on it. The parts
-- of its head carry the attribute Head, so that a client can turn it to
-- whoever comes near (client People).

local Figures = {}

local SKIN = Color3.fromHex("d9b08c")
local DARK = Color3.fromHex("2b2320")
local WOOD = Color3.fromHex("6b4a2e")
local IRON = Color3.fromHex("6d7274")
local BRASS = Color3.fromHex("c9a45a")
local PAPER = Color3.fromHex("ecdcb8")

local M = Enum.Material

type Make = {
	at: CFrame,
	model: Model,
	head: boolean,
}

local function part(make: Make, name: string, size: Vector3, offset: CFrame, color: Color3, material: Enum.Material?): Part
	local p = Instance.new("Part")
	p.Name = name
	p.Anchored = true
	p.CanCollide = false
	p.CanQuery = false
	p.Size = size
	p.CFrame = make.at * offset
	p.Color = color
	p.Material = material or M.SmoothPlastic
	if make.head then
		p:SetAttribute("Head", true)
	end
	p.Parent = make.model
	return p
end

local function box(
	make: Make,
	name: string,
	x: number,
	y: number,
	z: number,
	w: number,
	h: number,
	d: number,
	color: Color3,
	material: Enum.Material?
): Part
	return part(make, name, Vector3.new(w, h, d), CFrame.new(x, y, z), color, material)
end

local function ball(make: Make, name: string, x: number, y: number, z: number, wide: number, color: Color3, material: Enum.Material?): Part
	local p = part(make, name, Vector3.one * wide, CFrame.new(x, y, z), color, material)
	p.Shape = Enum.PartType.Ball
	return p
end

-- An upright cylinder.
local function drum(
	make: Make,
	name: string,
	x: number,
	y: number,
	z: number,
	wide: number,
	tall: number,
	color: Color3,
	material: Enum.Material?
): Part
	local p = part(make, name, Vector3.new(tall, wide, wide), CFrame.new(x, y, z) * CFrame.Angles(0, 0, math.rad(90)), color, material)
	p.Shape = Enum.PartType.Cylinder
	return p
end

local function glow(p: Part, color: Color3, range: number, brightness: number)
	local light = Instance.new("PointLight")
	light.Color = color
	light.Range = range
	light.Brightness = brightness
	light.Parent = p
end

-- What they all have: a robe, a chest, two arms, a head with eyes. `tall`
-- moves everything above the robe up or down.
type Build = { robe: Color3, coat: Color3, tall: number, wide: number, reach: number }
local function body(make: Make, b: Build): number
	local w = b.wide
	drum(make, "Hem", 0, 0.5, 0, 2.7 * w, 1, b.robe, M.Fabric)
	drum(make, "Robe", 0, 1.5 + b.tall / 2, 0, 2.2 * w, 1.6 + b.tall, b.robe, M.Fabric)
	local chest = 3 + b.tall
	box(make, "Chest", 0, chest, 0, 2 * w, 1.5, 1.3 * w, b.coat, M.Fabric)
	for _, side in { -1, 1 } do
		part(
			make,
			"Arm",
			Vector3.new(0.6, 1.7, 0.6),
			CFrame.new(side * (1.15 * w + 0.1), chest - 0.1, -0.35 * b.reach) * CFrame.Angles(0.75 * b.reach, 0, side * 0.12),
			b.coat,
			M.Fabric
		)
		ball(make, "Hand", side * (1.15 * w + 0.15), chest - 0.75, -0.95 * b.reach, 0.55, SKIN)
	end
	make.head = true
	local y = chest + 1.45
	ball(make, "Face", 0, y, 0, 1.55, SKIN)
	for _, side in { -1, 1 } do
		ball(make, "Eye", side * 0.3, y + 0.1, -0.7, 0.22, DARK)
	end
	make.head = false
	return y
end

local PEOPLE: { [string]: (Make) -> () } = {}

function PEOPLE.tinker(make)
	local y = body(make, { robe = Color3.fromHex("5a4436"), coat = Color3.fromHex("9a5a34"), tall = 0, wide = 1, reach = 1 })
	box(make, "Apron", 0, 2.4, -0.98, 1.6, 2.6, 0.2, Color3.fromHex("4a3526"), M.Fabric)
	make.head = true
	ball(make, "Hair", 0, y + 0.3, 0.25, 1.6, Color3.fromHex("a03c22"))
	ball(make, "Bun", 0, y + 1.1, 0.35, 0.8, Color3.fromHex("a03c22"))
	for _, side in { -1, 1 } do
		local goggle = part(
			make,
			"Goggle",
			Vector3.new(0.25, 0.6, 0.6),
			CFrame.new(side * 0.34, y + 0.5, -0.72) * CFrame.Angles(0, math.rad(90), 0),
			Color3.fromHex("9fe8ff"),
			M.Neon
		)
		goggle.Shape = Enum.PartType.Cylinder
	end
	make.head = false
	part(make, "Wrench", Vector3.new(0.25, 1.8, 0.3), CFrame.new(1.3, 2.6, -1.2) * CFrame.Angles(1.1, 0, 0.3), IRON, M.Metal)
end

function PEOPLE.mapmaker(make)
	local y = body(make, { robe = Color3.fromHex("33465a"), coat = Color3.fromHex("4a6d8c"), tall = 0.5, wide = 0.88, reach = 1 })
	make.head = true
	drum(make, "Beret", 0.15, y + 0.75, 0, 1.9, 0.4, Color3.fromHex("8c3a3a"), M.Fabric)
	box(make, "Moustache", 0, y - 0.25, -0.75, 0.9, 0.18, 0.2, Color3.fromHex("d8d2c4"))
	make.head = false
	for i, tilt in { -0.35, 0.05, 0.4 } do
		part(
			make,
			"Scroll",
			Vector3.new(2.6, 0.45, 0.45),
			CFrame.new((i - 2) * 0.5, 4.3, 0.95) * CFrame.Angles(0, 0, math.rad(90) + tilt),
			PAPER,
			M.Fabric
		).Shape =
			Enum.PartType.Cylinder
	end
	part(make, "Map", Vector3.new(2, 0.08, 1.3), CFrame.new(0, 2.95, -1.35) * CFrame.Angles(0.5, 0, 0), PAPER, M.Fabric)
end

function PEOPLE.nurse(make)
	local y = body(make, { robe = Color3.fromHex("d8d4cc"), coat = Color3.fromHex("c9727c"), tall = 0.1, wide = 0.95, reach = 0.8 })
	box(make, "Apron", 0, 2.5, -0.95, 1.5, 2.8, 0.18, Color3.fromHex("f3efe6"), M.Fabric)
	make.head = true
	ball(make, "Hair", 0, y + 0.15, 0.25, 1.65, Color3.fromHex("3a2c2a"))
	box(make, "Cap", 0, y + 0.85, 0, 1.3, 0.5, 0.9, Color3.fromHex("f3efe6"), M.Fabric)
	ball(make, "CapHeart", 0, y + 0.88, -0.48, 0.32, Color3.fromHex("ff6f7d"), M.Neon)
	make.head = false
	box(make, "Bag", 1.5, 1.7, -0.7, 0.7, 0.9, 1.3, Color3.fromHex("6b4434"), M.Leather)
end

function PEOPLE.toymaker(make)
	local y = body(make, { robe = Color3.fromHex("6a5a2c"), coat = Color3.fromHex("c99a3a"), tall = -0.6, wide = 1.2, reach = 0.9 })
	make.head = true
	for i, color in { "c94f4f", "f0e2c0", "c94f4f", "f0e2c0" } do
		drum(make, "Hat", 0, y + 0.55 + i * 0.36, 0, 1.55 - i * 0.24, 0.38, Color3.fromHex(color), M.Fabric)
	end
	for _, side in { -1, 1 } do
		part(
			make,
			"Moustache",
			Vector3.new(0.95, 0.32, 0.3),
			CFrame.new(side * 0.45, y - 0.28, -0.72) * CFrame.Angles(0, 0, side * -0.35),
			Color3.fromHex("f3efe6")
		)
	end
	make.head = false
	-- The bear is his.
	local bear = Color3.fromHex("8a5a34")
	ball(make, "Bear", 1.35, y - 0.35, 0, 0.8, bear, M.Fabric)
	ball(make, "BearHead", 1.35, y + 0.25, -0.1, 0.6, bear, M.Fabric)
	for _, side in { -1, 1 } do
		ball(make, "BearEar", 1.35 + side * 0.24, y + 0.55, -0.05, 0.25, bear, M.Fabric)
	end
end

function PEOPLE.teller(make)
	local y = body(make, { robe = Color3.fromHex("3e2c58"), coat = Color3.fromHex("6a4a94"), tall = 0.2, wide = 0.95, reach = 1.1 })
	make.head = true
	ball(make, "Hood", 0, y + 0.2, 0.28, 1.95, Color3.fromHex("4a3568"), M.Fabric)
	for i = -2, 2 do
		ball(make, "Coin", i * 0.28, y + 0.62 - math.abs(i) * 0.06, -0.72, 0.18, BRASS, M.Metal)
	end
	make.head = false
	local orb = ball(make, "Orb", 0, 3, -1.75, 0.95, Color3.fromHex("d8c4ff"), M.Neon)
	orb.Transparency = 0.15
	glow(orb, Color3.fromHex("cdb6ef"), 12, 1.4)
end

function PEOPLE.warden(make)
	local y = body(make, { robe = Color3.fromHex("2f4436"), coat = Color3.fromHex("4a6a52"), tall = 1, wide = 1.05, reach = 0.6 })
	make.head = true
	box(make, "Beard", 0, y - 0.75, -0.5, 1, 1.3, 0.5, Color3.fromHex("d8d8d0"), M.Fabric)
	drum(make, "Brim", 0, y + 0.55, 0, 2.3, 0.2, Color3.fromHex("26382c"), M.Fabric)
	drum(make, "Crown", 0, y + 1, 0, 1.4, 0.9, Color3.fromHex("26382c"), M.Fabric)
	drum(make, "Band", 0, y + 0.72, 0, 1.45, 0.2, BRASS, M.Metal)
	make.head = false
	drum(make, "Staff", 1.7, 3, -0.9, 0.3, 6, WOOD, M.Wood)
	local lamp = ball(make, "StaffLamp", 1.7, 6.3, -0.9, 0.9, Color3.fromHex("ffd890"), M.Neon)
	glow(lamp, Color3.fromHex("ffd890"), 14, 1.5)
	for i = -1, 1 do
		box(make, "Key", -0.9 + i * 0.22, 2.3, -1.15, 0.12, 0.7, 0.12, BRASS, M.Metal)
	end
end

function PEOPLE.merchant(make)
	local y = body(make, { robe = Color3.fromHex("4a4a34"), coat = Color3.fromHex("6d8050"), tall = 0, wide = 1.1, reach = 0.9 })
	make.head = true
	drum(make, "Brim", 0, y + 0.5, 0, 2.7, 0.2, Color3.fromHex("5a4028"), M.Fabric)
	ball(make, "Crown", 0, y + 0.75, 0, 1.4, Color3.fromHex("5a4028"), M.Fabric)
	box(make, "Scarf", 0, y - 0.7, -0.15, 1.5, 0.5, 1.5, Color3.fromHex("c94f4f"), M.Fabric)
	make.head = false
	box(make, "Pack", 0, 3.6, 1.35, 2.2, 2.8, 1.2, Color3.fromHex("7a5a38"), M.Fabric)
	for i, color in { "ffcf6e", "8ec5ff", "ffb7c8" } do
		ball(make, "Good", (i - 2) * 0.75, 5.15, 1.35, 0.6, Color3.fromHex(color), M.Neon)
	end
	part(make, "Bedroll", Vector3.new(2.6, 0.8, 0.8), CFrame.new(0, 2.05, 1.5), Color3.fromHex("a89468"), M.Fabric).Shape =
		Enum.PartType.Cylinder
end

-- Builds someone. The model's PrimaryPart is their chest; what they say
-- hangs over the attachment Mouth.
function Figures.build(who: string, at: CFrame, parent: Instance?): Model
	local model = Instance.new("Model")
	model.Name = "Figure"
	model:SetAttribute("Who", who)
	local make: Make = { at = at, model = model, head = false }
	PEOPLE[who](make)
	local chest = model:FindFirstChild("Chest") :: Part
	model.PrimaryPart = chest
	-- Something to bump into, so that nobody walks through a person.
	local solid = box(make, "Solid", 0, 2.6, 0, 2.2, 5.2, 1.8, DARK)
	solid.Transparency = 1
	solid.CanCollide = true
	local mouth = Instance.new("Attachment")
	mouth.Name = "Mouth"
	mouth.Position = Vector3.new(0, 4.2, 0)
	mouth.Parent = chest
	model:AddTag("Figure")
	model.Parent = parent
	return model
end

-- Where they work: a few things beside and behind them, all within five
-- studs, so that a small room holds it.
local CORNERS: { [string]: (Make) -> () } = {}

function CORNERS.tinker(make)
	box(make, "Bench", -4, 2.6, 0, 3, 0.5, 5, WOOD, M.Wood).CanCollide = true
	for _, z in { -2, 2 } do
		box(make, "Leg", -4, 1.2, z, 2.4, 2.4, 0.4, WOOD, M.Wood)
	end
	box(make, "Anvil", 3.6, 1.1, 0.5, 1.4, 2.2, 1.4, WOOD, M.Wood)
	box(make, "AnvilTop", 3.6, 2.6, 0.5, 1.3, 0.9, 2.6, IRON, M.Metal)
	for i, color in { "ffb36b", "9fe8ff", "ffd76b" } do
		local spark = ball(make, "Relic", -4 + (i % 2) * 0.7, 3.2, -2.6 + i * 1.2, 0.6, Color3.fromHex(color), M.Neon)
		if i == 1 then
			glow(spark, Color3.fromHex("ffb36b"), 14, 1.4)
		end
	end
end

function CORNERS.mapmaker(make)
	box(make, "Desk", 0, 2.4, -3, 6, 0.4, 3, WOOD, M.Wood).CanCollide = true
	for _, x in { -2.6, 2.6 } do
		box(make, "Leg", x, 1.1, -3, 0.4, 2.2, 2.4, WOOD, M.Wood)
	end
	part(make, "GreatMap", Vector3.new(4.6, 0.08, 2.3), CFrame.new(0, 2.66, -3) * CFrame.Angles(0, 0.08, 0), PAPER, M.Fabric)
	for i = 1, 5 do
		box(make, "Wall", -2.4 + i * 0.8, 2.74, -3 + ((i * 7) % 3 - 1) * 0.5, 0.6, 0.06, 0.6, Color3.fromHex("4a6d8c"))
	end
	local candle = drum(make, "Candle", 2.5, 3, -2.2, 0.4, 0.8, Color3.fromHex("fff1cf"))
	local flame = ball(make, "Flame", 2.5, 3.6, -2.2, 0.35, Color3.fromHex("ffc46b"), M.Neon)
	glow(flame, Color3.fromHex("ffc46b"), 14, 1.5)
	candle.CanCollide = false
end

function CORNERS.nurse(make)
	box(make, "Cot", 4.2, 1.2, 0, 2.6, 0.6, 5.6, WOOD, M.Wood).CanCollide = true
	box(make, "Sheet", 4.2, 1.65, 0.4, 2.5, 0.4, 4.6, Color3.fromHex("e8e2d6"), M.Fabric)
	box(make, "Pillow", 4.2, 1.9, 2.2, 1.9, 0.5, 1, Color3.fromHex("f6f1e6"), M.Fabric)
	box(make, "Cabinet", -4, 2.4, 1, 2, 4.8, 2.6, Color3.fromHex("8a7a68"), M.Wood).CanCollide = true
	for i = 1, 4 do
		local jar = ball(make, "Heart", -4 + (i % 2) * 0.8 - 0.4, 5.1, 0.1 + i * 0.4, 0.5, Color3.fromHex("ff6f7d"), M.Neon)
		if i == 2 then
			glow(jar, Color3.fromHex("ff8f9b"), 14, 1.4)
		end
	end
end

function CORNERS.toymaker(make)
	box(make, "Shelf", -4, 2.6, 1.2, 1.6, 5.2, 5, WOOD, M.Wood).CanCollide = true
	for i = 1, 6 do
		local color = Color3.fromHex(({ "c94f4f", "4f8fc9", "ffd76b", "6db36d", "cdb6ef", "ff9f5a" })[i])
		local y = if i <= 3 then 3.3 else 4.9
		local toy = box(make, "Toy", -3.1, y, -0.4 + ((i - 1) % 3) * 1.5, 0.8, 0.8, 0.8, color)
		if i % 2 == 0 then
			toy.Shape = Enum.PartType.Ball
		end
	end
	-- A top, and a horse on wheels.
	drum(make, "Top", 3, 0.6, -1.4, 1, 0.4, Color3.fromHex("c94f4f"))
	box(make, "Horse", 4, 1.5, 0.8, 0.9, 1, 2.2, Color3.fromHex("e8d8b8"), M.Wood)
	box(make, "HorseHead", 4, 2.6, -0.3, 0.7, 1.4, 0.7, Color3.fromHex("e8d8b8"), M.Wood)
	for _, z in { 0, 1.6 } do
		part(make, "Wheel", Vector3.new(1.3, 0.8, 0.8), CFrame.new(4, 0.45, z), WOOD, M.Wood).Shape = Enum.PartType.Cylinder
	end
	local lamp = ball(make, "ToyLamp", -3.4, 6, 1.2, 0.6, Color3.fromHex("ffd76b"), M.Neon)
	glow(lamp, Color3.fromHex("ffd76b"), 14, 1.4)
end

function CORNERS.teller(make)
	local round = drum(make, "RoundTable", 0, 1.5, -2.2, 3.2, 0.4, Color3.fromHex("4a3568"), M.Fabric)
	round.CanCollide = true
	drum(make, "Cloth", 0, 0.75, -2.2, 2.6, 1.5, Color3.fromHex("5e4482"), M.Fabric)
	for i = -1, 1 do
		part(make, "Card", Vector3.new(0.6, 0.05, 0.9), CFrame.new(i * 0.85, 1.74, -2.9) * CFrame.Angles(0, -i * 0.25, 0), PAPER)
	end
	for _, side in { -1, 1 } do
		box(make, "Drape", side * 3.6, 4, 1.6, 0.4, 8, 3.4, Color3.fromHex("4a3568"), M.Fabric)
		ball(make, "Star", side * 3.3, 6.2, 0.4, 0.4, Color3.fromHex("ffe9a8"), M.Neon)
	end
end

function CORNERS.warden(make)
	box(make, "Desk", 0, 2.2, -2.8, 5, 0.5, 2, WOOD, M.Wood).CanCollide = true
	box(make, "Front", 0, 1, -2.8, 4.6, 2, 1.6, WOOD:Lerp(DARK, 0.3), M.Wood)
	box(make, "Rulebook", -0.9, 2.65, -2.8, 1.5, 0.4, 1.1, Color3.fromHex("8c3a3a"), M.Leather)
	box(make, "Board", 0, 5.6, 2.6, 5, 3, 0.3, WOOD, M.Wood)
	for x = -2, 2 do
		box(make, "HungKey", x * 0.9, 5.4, 2.35, 0.2, 1, 0.2, BRASS, M.Metal)
	end
end

function Figures.corner(who: string, at: CFrame, parent: Instance?): Model?
	local build = CORNERS[who]
	if not build then
		return nil
	end
	local model = Instance.new("Model")
	model.Name = "Corner"
	build({ at = at, model = model, head = false })
	model.Parent = parent
	return model
end

-- A cage big enough for one, standing on `at`. Its door is the bars in
-- front; the ring on top takes a chain.
function Figures.cage(at: CFrame, parent: Instance?): Model
	local model = Instance.new("Model")
	model.Name = "Cage"
	local make: Make = { at = at, model = model, head = false }
	model.PrimaryPart = drum(make, "CageFloor", 0, -0.2, 0, 5.2, 0.4, IRON, M.Metal)
	drum(make, "CageRoof", 0, 7.6, 0, 5.2, 0.4, IRON, M.Metal)
	drum(make, "CageCap", 0, 8.1, 0, 2.4, 0.7, IRON, M.Metal)
	for i = 0, 11 do
		local turn = i / 12 * math.pi * 2
		local bar = drum(make, "Bar", math.sin(turn) * 2.4, 3.7, -math.cos(turn) * 2.4, 0.22, 7.4, IRON, M.Metal)
		bar:SetAttribute("Door", i <= 2 or i >= 10)
	end
	box(make, "CageLock", 0, 3.4, -2.6, 0.8, 1, 0.4, BRASS, M.Metal)
	model.Parent = parent
	return model
end

return Figures
