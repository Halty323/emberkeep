--!strict
-- Builds the Hearth: a round hall of stone and timber, about 160 studs
-- across, with a great fireplace, a rug in the middle and candle rings under
-- the beams, and a station for every system a short walk away. Stations are
-- where friends meet and show off; the menu bar opens the same screens from
-- anywhere, so a phone player never has to
-- walk. North is -Z.
--
--   North        the Climb Gate: five pads, the gate's lectern, and the
--                Quick Join board: open parties on every server
--   North-east   the Raid Portal and the Ember Tree, with the mastery
--                shrine at its roots
--   East         the Training Yard: dummies, and the pad into the yard
--   South-east   the Market: the Ember shop's stall, and where the
--                Wandering Pedlar's cart stops, and the Lantern Pass board
--   South        the great fireplace and its benches, the calendar chest, the
--                notice board; players arrive in front of it
--   South-west   the Hall of Records: the daily board and the trophy case
--   West         the Guild Halls: the banners of guilds with someone here
--                (GuildBanners hangs them)
--   North-west   the Mirror: the wardrobe
--   Centre       the rug: the hourly happenings land here
--
-- A station's ProximityPrompt carries "Opens" (and "Tab"): the client opens
-- that screen when the prompt is used.

local Lighting = game:GetService("Lighting")
local Workspace = game:GetService("Workspace")

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Deeds = require(Shared.Deeds)
local Floors = require(Shared.Floors)
local Raids = require(Shared.Raids)
local Rng = require(Shared.Rng)

local Decor = require(script.Parent.Run.Decor)

local Hearth = {}

export type Built = {
	model: Model,
	pads: { { at: Vector3, mode: string } },
	board: BasePart, -- the daily board's face
	cartAt: CFrame, -- where the Pedlar's cart stops
	middle: Vector3, -- the rug
	showerRadius: number,
	quickJoin: BasePart, -- the Quick Join board's face
	halls: { CFrame }, -- the guild banners' poles, facing the middle
}

local RADIUS = 80
local ROOF = 30 -- the ceiling
local WARM = Color3.fromHex("ffbf73")
local STONE = Color3.fromHex("5c5852")
local DARK_STONE = Color3.fromHex("3f3d39")
local WOOD = Color3.fromHex("74533a")
local DARK_WOOD = Color3.fromHex("523b29")
local CREAM = Color3.fromHex("ffe1b0")

local function part(parent: Instance, name: string, size: Vector3, cframe: CFrame, color: Color3, material: Enum.Material): Part
	local p = Instance.new("Part")
	p.Name = name
	p.Anchored = true
	p.Size = size
	p.CFrame = cframe
	p.Color = color
	p.Material = material
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	p.Parent = parent
	return p
end
Hearth.part = part

local function cylinder(
	parent: Instance,
	name: string,
	diameter: number,
	height: number,
	at: Vector3,
	color: Color3,
	material: Enum.Material
): Part
	local p =
		part(parent, name, Vector3.new(height, diameter, diameter), CFrame.new(at) * CFrame.Angles(0, 0, math.rad(90)), color, material)
	p.Shape = Enum.PartType.Cylinder
	return p
end
Hearth.cylinder = cylinder

local function ball(parent: Instance, name: string, diameter: number, at: Vector3, color: Color3, material: Enum.Material): Part
	local p = part(parent, name, Vector3.one * diameter, CFrame.new(at), color, material)
	p.Shape = Enum.PartType.Ball
	return p
end

local function light(parent: Instance, color: Color3, range: number, brightness: number, shadows: boolean?)
	local l = Instance.new("PointLight")
	l.Color = color
	l.Range = range
	l.Brightness = brightness
	l.Shadows = shadows == true
	l.Parent = parent
	return l
end

local function facing(at: Vector3, to: Vector3): CFrame
	return CFrame.lookAt(at, Vector3.new(to.X, at.Y, to.Z))
end

-- A line of text painted on a board's front or back.
local function paint(board: BasePart, face: Enum.NormalId): SurfaceGui
	local gui = Instance.new("SurfaceGui")
	gui.Name = "StationSign"
	gui.Face = face
	gui.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
	gui.PixelsPerStud = 40
	gui.LightInfluence = 0 -- readable by night
	gui.Parent = board
	return gui
end

local function line(gui: SurfaceGui, text: string, font: Enum.Font, color: Color3, top: number, height: number): TextLabel
	local label = Instance.new("TextLabel")
	label.BackgroundTransparency = 1
	label.Position = UDim2.fromScale(0.04, top)
	label.Size = UDim2.fromScale(0.92, height)
	label.Font = font
	label.TextScaled = true
	label.TextColor3 = color
	label.TextStrokeColor3 = Color3.fromHex("0c0f0d")
	label.TextStrokeTransparency = 0
	label.Text = text
	label.Parent = gui
	return label
end

-- A wooden board with brass edges, `at` its middle, its front along the
-- look vector. It stands in the world, so it shrinks with distance and
-- what is nearer hides it: names that float (a BillboardGui sized in
-- pixels) all showed at once and covered each other on a phone.
local function plank(parent: Instance, at: CFrame, size: Vector3): BasePart
	local board = part(parent, "SignBoard", size, at, Color3.fromHex("33251a"), Enum.Material.Wood)
	board.CanCollide = false
	for _, y in { -1, 1 } do
		local edge = part(
			parent,
			"SignEdge",
			Vector3.new(size.X + 0.3, 0.25, size.Z + 0.15),
			at * CFrame.new(0, y * size.Y / 2, 0),
			Color3.fromHex("a18c62"),
			Enum.Material.Wood
		)
		edge.CanCollide = false
	end
	return board
end

-- A station's name on a board of its own. `legs` stands it on two posts;
-- without them it rests on something the caller built.
local function sign(parent: Instance, at: CFrame, text: string, sub: string?, color: Color3?, width: number?, legs: boolean?)
	local wide = width or 10
	local size = Vector3.new(wide, if sub then math.max(2.8, wide * 0.21) else 1.9, 0.4)
	local board = plank(parent, at, size)
	for _, face in { Enum.NormalId.Front, Enum.NormalId.Back } do
		local gui = paint(board, face)
		line(gui, text, Enum.Font.Merriweather, color or CREAM, if sub then 0.08 else 0.12, if sub then 0.52 else 0.76)
		if sub then
			line(gui, sub, Enum.Font.SourceSansSemibold, Color3.fromHex("e3d6b4"), 0.62, 0.3)
		end
	end
	if legs then
		local tall = at.Position.Y + size.Y / 2 + 0.4
		for _, side in { -1, 1 } do
			local x = side * (size.X / 2 - 0.4)
			local foot = at * CFrame.new(x, tall / 2 - at.Position.Y, 0.35)
			part(parent, "SignPost", Vector3.new(0.5, tall, 0.5), foot, DARK_WOOD, Enum.Material.Wood)
		end
	end
	return board
end
Hearth.sign = sign

-- A climbing pad with an arch behind it, its name and who is on it written
-- across the arch, toward the middle. Returns the pad and that writing.
Hearth.PAD_RADIUS = 8
function Hearth.pad(parent: Instance, at: Vector3, glow: Color3): (BasePart, TextLabel)
	local radius = Hearth.PAD_RADIUS
	local base =
		cylinder(parent, "QueuePad", radius * 2, 0.6, at + Vector3.new(0, 0.3, 0), Color3.fromHex("5a4636"), Enum.Material.Concrete)
	local ring = cylinder(parent, "PadRing", radius * 2 + 1, 0.3, at + Vector3.new(0, 0.2, 0), glow, Enum.Material.Neon)
	ring.CanCollide = false
	light(ring, glow, 16, 1.2)
	local look = facing(at, Vector3.zero) * CFrame.new(0, 0, radius + 1)
	part(parent, "PadArch", Vector3.new(radius * 2 + 2, 1.5, 1.5), look * CFrame.new(0, 13, 0), STONE, Enum.Material.Cobblestone)
	for _, side in { -1, 1 } do
		part(
			parent,
			"PadColumn",
			Vector3.new(1.5, 13, 1.5),
			look * CFrame.new(side * (radius + 0.5), 6.5, 0),
			STONE,
			Enum.Material.Cobblestone
		)
	end
	local board = plank(parent, look * CFrame.new(0, 12.8, -1), Vector3.new(13, 3.8, 0.4))
	local label = line(paint(board, Enum.NormalId.Front), "", Enum.Font.Merriweather, CREAM, 0.06, 0.88)
	return base, label
end

-- The hall's light: warm, and bright enough to see your own character in,
-- with nothing that shines like wet metal. The project file's darker values
-- are the climb's, which Decor.applyLighting puts back.
function Hearth.lighting()
	Lighting.Ambient = Color3.new(0.62, 0.53, 0.45)
	Lighting.OutdoorAmbient = Color3.new(0.62, 0.53, 0.45)
	Lighting.Brightness = 0
	Lighting.EnvironmentSpecularScale = 0
	Lighting.EnvironmentDiffuseScale = 0.3
	Lighting.ExposureCompensation = 0.4
	local atmosphere = Lighting:FindFirstChildOfClass("Atmosphere")
	if atmosphere then
		atmosphere.Color = Color3.new(0.24, 0.17, 0.11)
	end
end

-- A prompt that opens one of the menu bar's screens.
local function station(parent: BasePart, action: string, object: string, opens: string, tab: number?): ProximityPrompt
	local prompt = Instance.new("ProximityPrompt")
	prompt.ActionText = action
	prompt.ObjectText = object
	prompt.MaxActivationDistance = 12
	prompt.RequiresLineOfSight = false
	prompt.HoldDuration = 0
	prompt.KeyboardKeyCode = Enum.KeyCode.E
	prompt:SetAttribute("Opens", opens)
	if tab then
		prompt:SetAttribute("Tab", tab)
	end
	prompt.Parent = parent
	return prompt
end
Hearth.station = station

local function lamp(parent: Instance, at: Vector3)
	Decor.lantern(parent, at, Floors.byId.cellar.look)
	local flame = ball(parent, "LampFlame", 1.2, at + Vector3.new(0, 8.4, 0), WARM, Enum.Material.Neon)
	flame.CanCollide = false
	flame.CastShadow = false
	light(flame, Color3.fromHex("ffc68a"), 30, 1.5, true)
end

-- Where the torches stand, in order round the hall. One makes way for
-- a climbing pad's arch.
Hearth.torches = {}
for i = 0, 7 do
	local angle = (i + 0.5) / 8 * math.pi * 2 + (if i == 5 then math.rad(6) else 0)
	table.insert(Hearth.torches, Vector3.new(math.cos(angle) * 64, 0, math.sin(angle) * 64))
end

-- The floor, the ring wall and the roof ----------------------------------------

local function hall(model: Model): Vector3
	cylinder(model, "Floor", RADIUS * 2 + 4, 2, Vector3.new(0, -1, 0), Color3.fromHex("8d6646"), Enum.Material.WoodPlanks)
	-- The great rug, and a smaller one before the fire.
	local function rug(width: number, thick: number, at: Vector3, color: string)
		local cloth = cylinder(model, "Rug", width, thick, at + Vector3.new(0, thick / 2, 0), Color3.fromHex(color), Enum.Material.Fabric)
		cloth.CanCollide = false
	end
	rug(46, 0.1, Vector3.zero, "a87b3a")
	rug(43, 0.2, Vector3.zero, "9c3f31")
	rug(26, 0.26, Vector3.zero, "b2523c")
	rug(24, 0.1, Vector3.new(0, 0, 54), "a87b3a")
	rug(22, 0.2, Vector3.new(0, 0, 54), "7a5a3c")
	for i = 0, 31 do
		local angle = i / 32 * math.pi * 2
		local function at(reach: number, y: number): CFrame
			local spot = Vector3.new(math.cos(angle) * reach, y, math.sin(angle) * reach)
			return facing(spot, Vector3.zero)
		end
		part(model, "Wall", Vector3.new(16.5, ROOF, 4), at(RADIUS, ROOF / 2), Color3.fromHex("93877a"), Enum.Material.Cobblestone)
		-- Wooden panels as high as a door, and a rail along the top of them.
		part(model, "Panel", Vector3.new(16.2, 6, 0.6), at(RADIUS - 2.2, 3), WOOD, Enum.Material.WoodPlanks)
		part(model, "Rail", Vector3.new(16.4, 0.6, 1), at(RADIUS - 2.3, 6.2), DARK_WOOD, Enum.Material.Wood)
		if i % 2 == 1 then
			part(model, "WallPost", Vector3.new(1.4, ROOF, 1.4), at(RADIUS - 2.6, ROOF / 2), DARK_WOOD, Enum.Material.Wood)
		end
	end
	-- Planks on beams that meet over the rug, with rings of candles.
	local planks =
		cylinder(model, "Roof", RADIUS * 2 + 4, 2, Vector3.new(0, ROOF + 1, 0), Color3.fromHex("6e573f"), Enum.Material.WoodPlanks)
	planks.CastShadow = false
	for i = 0, 15 do
		local angle = (i + 0.5) / 16 * math.pi * 2
		local mid = Vector3.new(math.cos(angle) * 40, ROOF - 0.9, math.sin(angle) * 40)
		local beam = part(
			model,
			"RoofBeam",
			Vector3.new(1.6, 1.8, 76),
			CFrame.lookAt(mid, Vector3.new(0, ROOF - 0.9, 0)),
			Color3.fromHex("7a5f44"),
			Enum.Material.Wood
		)
		beam.CanCollide = false
	end
	local boss = cylinder(model, "RoofBoss", 10, 2.4, Vector3.new(0, ROOF - 1.2, 0), DARK_WOOD, Enum.Material.Wood)
	boss.CanCollide = false
	local rng = Rng.new("hearth-chandeliers")
	local rings = { Vector3.zero }
	for i = 0, 7 do
		local angle = (i + 0.25) / 8 * math.pi * 2
		table.insert(rings, Vector3.new(math.cos(angle) * 42, 0, math.sin(angle) * 42))
	end
	for _, at in rings do
		Decor.chandelier(model, at, rng, ROOF)
		-- A hall is wider than a room in the tower: each ring reaches the floor.
		local glow = part(model, "RingGlow", Vector3.one * 0.2, CFrame.new(at + Vector3.new(0, 19, 0)), WARM, Enum.Material.Neon)
		glow.Transparency = 1
		glow.CanCollide = false
		glow.CanQuery = false
		light(glow, Color3.fromHex("ffcf94"), 44, 1.3)
	end
	for _, at in Hearth.torches do
		lamp(model, at)
	end
	return Vector3.zero
end

-- A bench to sit on, its front along the look vector.
local function bench(model: Model, at: CFrame)
	part(model, "Bench", Vector3.new(9, 0.7, 2.8), at * CFrame.new(0, 1.7, 0), WOOD, Enum.Material.Wood)
	part(model, "BenchBack", Vector3.new(9, 2.2, 0.5), at * CFrame.new(0, 3.1, 1.3), WOOD, Enum.Material.Wood)
	for _, x in { -3.9, 3.9 } do
		part(model, "BenchLeg", Vector3.new(0.7, 1.4, 2.4), at * CFrame.new(x, 0.7, 0), DARK_WOOD, Enum.Material.Wood)
	end
	for _, x in { -2.2, 2.2 } do
		local seat = Instance.new("Seat")
		seat.Anchored = true
		seat.Transparency = 1
		seat.Size = Vector3.new(2, 0.4, 2)
		seat.CFrame = at * CFrame.new(x, 2.2, 0)
		seat.CanCollide = false
		seat.Parent = model
	end
end

-- North: the Climb Gate ---------------------------------------------------------

local function gate(model: Model): { { at: Vector3, mode: string } }
	local arch = Vector3.new(0, 0, -74)
	for _, side in { -1, 1 } do
		part(
			model,
			"GateTower",
			Vector3.new(8, 26, 8),
			CFrame.new(arch + Vector3.new(side * 14, 13, 0)),
			DARK_STONE,
			Enum.Material.Cobblestone
		)
	end
	part(model, "GateArch", Vector3.new(36, 6, 8), CFrame.new(arch + Vector3.new(0, 23, 0)), DARK_STONE, Enum.Material.Cobblestone)
	part(model, "GateDoor", Vector3.new(20, 20, 1), CFrame.new(arch + Vector3.new(0, 10, 2)), Color3.fromHex("1a120c"), Enum.Material.Wood)
	local glow = part(model, "GateGlow", Vector3.new(18, 18, 0.2), CFrame.new(arch + Vector3.new(0, 10, 2.7)), WARM, Enum.Material.Neon)
	glow.Transparency = 0.85
	glow.CanCollide = false
	light(glow, WARM, 30, 1)
	sign(
		model,
		CFrame.new(arch + Vector3.new(0, 23, 4.3)) * CFrame.Angles(0, math.pi, 0),
		"THE CLIMB GATE",
		"Step on a pad, alone or with friends",
		WARM,
		22
	)
	-- The gate's lectern: the Climb screen, with heat and the saved climb.
	local lectern = part(model, "GateLectern", Vector3.new(3, 4, 2), CFrame.new(0, 2, -36), DARK_WOOD, Enum.Material.Wood)
	part(
		model,
		"GateBook",
		Vector3.new(2.6, 0.3, 1.8),
		CFrame.new(0, 4.2, -36) * CFrame.Angles(math.rad(-20), 0, 0),
		Color3.fromHex("7a2e24"),
		Enum.Material.Fabric
	)
	station(lectern, "Climb options", "Climb Gate", "climb")
	-- The pads stand in an arc round the hall, so that from anywhere in
	-- the middle each arch has its own piece of the view.
	local pads = {}
	for i, mode in { "gauntlet", "climb", "climb", "quick", "daily" } do
		local angle = math.rad(-65.25 + i * 19.5) -- from north
		table.insert(pads, { at = Vector3.new(math.sin(angle) * 56, 0, -math.cos(angle) * 56), mode = mode })
	end
	return pads
end

-- North-east: the Raid Portal and the Ember Tree ----------------------------------

local function portal(model: Model)
	local at = Vector3.new(54, 0, -52)
	local look = facing(at + Vector3.new(0, 10, 0), Vector3.new(0, 10, 0))
	for i = 0, 15 do
		local a = i / 16 * math.pi * 2
		local stone = part(
			model,
			"PortalStone",
			Vector3.new(3.4, 2.2, 2.4),
			look * CFrame.new(math.cos(a) * 8, math.sin(a) * 8, 0) * CFrame.Angles(0, 0, a + math.pi / 2),
			Color3.fromHex("2a2630"),
			Enum.Material.Slate
		)
		stone.Name = "PortalStone"
	end
	local veil = part(model, "PortalVeil", Vector3.new(14, 14, 0.4), look, Raids.COLOR, Enum.Material.Neon)
	veil.Shape = Enum.PartType.Cylinder
	veil.Size = Vector3.new(0.4, 14, 14)
	veil.CFrame = look * CFrame.Angles(0, math.rad(90), 0)
	veil.Transparency = 0.45
	veil.CanCollide = false
	light(veil, Raids.COLOR, 30, 1.6)
	sign(
		model,
		look * CFrame.new(0, 10.6, 0),
		"THE RAID PORTAL",
		`{Raids.NAME} · two to four climbers, from level {Raids.LEVEL}`,
		Raids.COLOR,
		13
	)
	-- Its lectern, out in front, opens the screen.
	local front = facing(at + (Vector3.new(0, 0, 0) - at).Unit * 11 + Vector3.new(0, 2, 0), Vector3.new(0, 2, 0))
	local lectern = part(model, "PortalLectern", Vector3.new(3, 4, 2), front, STONE, Enum.Material.Slate)
	part(
		model,
		"PortalBook",
		Vector3.new(2.6, 0.3, 1.8),
		front * CFrame.new(0, 2.2, 0) * CFrame.Angles(math.rad(-20), 0, 0),
		Color3.fromHex("3a2f4e"),
		Enum.Material.Fabric
	)
	station(lectern, "Enter", "Raid Portal", "raid")
end

local function emberTree(model: Model)
	local at = Vector3.new(48, 0, -28)
	cylinder(model, "TreeMound", 20, 0.8, at, Color3.fromHex("3a2e24"), Enum.Material.Ground)
	local trunk = part(
		model,
		"TreeTrunk",
		Vector3.new(16, 4.5, 4.5),
		CFrame.new(at + Vector3.new(0, 8, 0)) * CFrame.Angles(0, 0, math.rad(90)),
		Color3.fromHex("3b2a1f"),
		Enum.Material.Wood
	)
	trunk.Shape = Enum.PartType.Cylinder
	for i = 0, 4 do
		local a = i / 5 * math.pi * 2
		local branch = part(
			model,
			"TreeBranch",
			Vector3.new(1.6, 1.6, 10),
			CFrame.new(at + Vector3.new(math.cos(a) * 3, 15, math.sin(a) * 3))
				* CFrame.Angles(0, -a + math.pi / 2, 0)
				* CFrame.Angles(math.rad(40), 0, 0),
			Color3.fromHex("3b2a1f"),
			Enum.Material.Wood
		)
		branch.CanCollide = false
		local root = part(
			model,
			"TreeRoot",
			Vector3.new(1.4, 1.2, 7),
			CFrame.new(at + Vector3.new(math.cos(a + 0.6) * 3.5, 1, math.sin(a + 0.6) * 3.5))
				* CFrame.Angles(0, -(a + 0.6) + math.pi / 2, 0)
				* CFrame.Angles(math.rad(-12), 0, 0),
			Color3.fromHex("3b2a1f"),
			Enum.Material.Wood
		)
		root.CanCollide = false
	end
	local crown = {
		{ Vector3.new(0, 21, 0), 12 },
		{ Vector3.new(5, 18, 3), 8 },
		{ Vector3.new(-5, 18, -2), 8 },
		{ Vector3.new(2, 19, -6), 7 },
		{ Vector3.new(-3, 19, 6), 7 },
	}
	for i, c in crown do
		local leaf = ball(
			model,
			"TreeLeaves",
			c[2],
			at + c[1],
			if i % 2 == 1 then Color3.fromHex("e8963c") else Color3.fromHex("d9702c"),
			Enum.Material.LeafyGrass
		)
		leaf.CanCollide = false
		leaf.CastShadow = false
	end
	-- Embers among the leaves.
	for i = 1, 14 do
		local a, up = i * 2.4, (i % 5) / 5 * 1.2 - 0.2
		local out = Vector3.new(math.cos(a) * math.cos(up), math.sin(up), math.sin(a) * math.cos(up))
		local spark = ball(model, "TreeEmber", 0.9, at + Vector3.new(0, 19.5, 0) + out * 7.6, Color3.fromHex("ffd27a"), Enum.Material.Neon)
		spark.CanCollide = false
		spark.CastShadow = false
	end
	local heart = ball(model, "TreeHeart", 2, at + Vector3.new(0, 21, 0), Color3.fromHex("fff0c8"), Enum.Material.Neon)
	heart.CanCollide = false
	light(heart, Color3.fromHex("ffb14e"), 40, 2)
	local drift = Instance.new("ParticleEmitter")
	drift.Color = ColorSequence.new(Color3.fromHex("ffd27a"), Color3.fromHex("ff8a3a"))
	drift.LightEmission = 1
	drift.Size = NumberSequence.new(0.35, 0)
	drift.Lifetime = NumberRange.new(3, 5)
	drift.Rate = 10
	drift.Speed = NumberRange.new(0.5, 1.5)
	drift.SpreadAngle = Vector2.new(180, 180)
	drift.Acceleration = Vector3.new(0, -0.6, 0)
	drift.Parent = heart
	local out = facing(at, Vector3.zero) * CFrame.new(0, 6, -11)
	sign(model, out, "THE EMBER TREE", "Spend your points", Color3.fromHex("ffb14e"), 10, true)
	station(trunk, "Open the tree", "Ember Tree", "tree", 1)
	-- The mastery shrine at its roots.
	local shrine =
		part(model, "MasteryShrine", Vector3.new(3, 3.5, 3), CFrame.new(at + Vector3.new(-9, 1.75, 6)), STONE, Enum.Material.Slate)
	local rune = part(
		model,
		"ShrineRune",
		Vector3.new(1.6, 1.6, 0.2),
		facing(at + Vector3.new(-9, 2.2, 7.6), Vector3.new(0, 2.2, 0)),
		Color3.fromHex("ffd27a"),
		Enum.Material.Neon
	)
	rune.CanCollide = false
	station(shrine, "Masteries", "Mastery Shrine", "tree", 3)
end

-- East: the Training Yard -------------------------------------------------------------

local function yard(model: Model): Vector3
	local centre = Vector3.new(56, 0, 12)
	-- A low fence with a gap toward the middle.
	for _, side in { { 0, -13, 26, 1 }, { 0, 13, 26, 1 }, { 13, 0, 1, 26 } } do
		local post = part(
			model,
			"YardFence",
			Vector3.new(side[3], 2.6, side[4]),
			CFrame.new(centre + Vector3.new(side[1], 1.3, side[2])),
			WOOD,
			Enum.Material.Wood
		)
		post.CanCollide = true
	end
	for _, z in { -13, -8, 8, 13 } do
		part(model, "YardFence", Vector3.new(1, 2.6, 1), CFrame.new(centre + Vector3.new(-13, 1.3, z)), WOOD, Enum.Material.Wood)
	end
	cylinder(model, "YardSand", 25, 0.2, centre + Vector3.new(0, 0.12, 0), Color3.fromHex("8a7a5a"), Enum.Material.Sand)
	-- Straw dummies on posts.
	for _, spot in { Vector3.new(9, 0, -8), Vector3.new(10, 0, 0), Vector3.new(9, 0, 8) } do
		local at = centre + spot
		part(model, "DummyPost", Vector3.new(0.8, 6, 0.8), CFrame.new(at + Vector3.new(0, 3, 0)), DARK_WOOD, Enum.Material.Wood)
		part(
			model,
			"Dummy",
			Vector3.new(2.4, 3, 1.6),
			CFrame.new(at + Vector3.new(0, 4.2, 0)),
			Color3.fromHex("c9a96a"),
			Enum.Material.Fabric
		)
		ball(model, "DummyHead", 1.6, at + Vector3.new(0, 6.4, 0), Color3.fromHex("c9a96a"), Enum.Material.Fabric)
		part(model, "DummyArms", Vector3.new(4.6, 0.6, 0.6), CFrame.new(at + Vector3.new(0, 5, 0)), DARK_WOOD, Enum.Material.Wood)
	end
	return centre + Vector3.new(-5, 0, 0)
end

-- South-east: the Market ----------------------------------------------------------------

local function market(model: Model): CFrame
	local stallAt = Vector3.new(30, 0, 52)
	local look = facing(stallAt, Vector3.zero)
	part(model, "ShopCounter", Vector3.new(12, 3.4, 3), look * CFrame.new(0, 1.7, 0), WOOD, Enum.Material.Wood)
	for _, x in { -5.5, 5.5 } do
		part(model, "ShopPost", Vector3.new(0.8, 9, 0.8), look * CFrame.new(x, 4.5, 1), DARK_WOOD, Enum.Material.Wood)
	end
	local awning = part(
		model,
		"ShopAwning",
		Vector3.new(13, 0.5, 6),
		look * CFrame.new(0, 9, -0.5) * CFrame.Angles(math.rad(-14), 0, 0),
		Color3.fromHex("7a2e24"),
		Enum.Material.Fabric
	)
	awning.CanCollide = false
	-- Lanterns and trinkets on the counter.
	for i, color in { "ffb14e", "8ec5ff", "cdb6ef", "b7ddc0" } do
		local trinket =
			ball(model, "ShopTrinket", 1, (look * CFrame.new(-4.5 + i * 1.8, 3.9, 0)).Position, Color3.fromHex(color), Enum.Material.Neon)
		trinket.CanCollide = false
	end
	part(model, "Shopkeeper", Vector3.new(2, 4, 1.4), look * CFrame.new(0, 3.5, 2.6), Color3.fromHex("6a4a3a"), Enum.Material.Fabric)
	ball(model, "ShopkeeperHead", 1.6, (look * CFrame.new(0, 6.3, 2.6)).Position, Color3.fromHex("e8c8a0"), Enum.Material.SmoothPlastic)
	local counter = model:FindFirstChild("ShopCounter") :: BasePart
	sign(model, look * CFrame.new(0, 11.2, -1.5), "THE EMBER SHOP", "New stock every day", Color3.fromHex("ffb14e"), 12)
	station(counter, "Browse", "Ember Shop", "shop", 1)
	light(awning, WARM, 18, 1)
	-- The Lantern Pass board, between the stall and the Pedlar.
	local passLook = facing(Vector3.new(38.8, 0, 43.1), Vector3.zero)
	local pass = part(model, "PassBoard", Vector3.new(6, 6, 0.6), passLook * CFrame.new(0, 4.5, 0), DARK_WOOD, Enum.Material.Wood)
	for _, x in { -2.8, 2.8 } do
		part(model, "PassPost", Vector3.new(0.6, 8, 0.6), passLook * CFrame.new(x, 4, 0.4), DARK_WOOD, Enum.Material.Wood)
	end
	for i = 1, 5 do
		local lit = ball(
			model,
			"PassLantern",
			0.8,
			(pass.CFrame * CFrame.new(-3.2 + i * 1.05, -1.6 + i * 0.6, -0.5)).Position,
			if i <= 3 then WARM else Color3.fromHex("5a5048"),
			if i <= 3 then Enum.Material.Neon else Enum.Material.Glass
		)
		lit.CanCollide = false
	end
	sign(model, passLook * CFrame.new(0, 9.1, 0), "THE LANTERN PASS", "Fifty free rewards a season", Color3.fromHex("9fc8ff"), 9)
	station(pass, "Look", "Lantern Pass", "events", 2)
	-- The Pedlar parks a little nearer the middle.
	return facing(Vector3.new(48, 0, 36), Vector3.zero)
end

-- South: spawn, the old hearth, the calendar chest and the notice board -----------------

local function south(model: Model)
	local hearthAt = Vector3.new(0, 0, 72)
	local stone = Color3.fromHex("857a6a")
	-- The chimney breast, built round the opening so the fire burns inside.
	for _, x in { -10, 10 } do
		part(model, "Hearth", Vector3.new(6, 11, 9), CFrame.new(hearthAt + Vector3.new(x, 5.5, 1)), stone, Enum.Material.Cobblestone)
	end
	part(
		model,
		"Hearth",
		Vector3.new(26, ROOF - 11, 9),
		CFrame.new(hearthAt + Vector3.new(0, 11 + (ROOF - 11) / 2, 1)),
		stone,
		Enum.Material.Cobblestone
	)
	part(
		model,
		"Fireback",
		Vector3.new(14, 11, 1),
		CFrame.new(hearthAt + Vector3.new(0, 5.5, 4)),
		Color3.fromHex("2a1a12"),
		Enum.Material.Brick
	)
	part(model, "Hearthstone", Vector3.new(20, 0.5, 5), CFrame.new(hearthAt + Vector3.new(0, 0.25, -5.5)), stone, Enum.Material.Concrete)
	part(model, "Mantel", Vector3.new(30, 1.6, 11), CFrame.new(hearthAt + Vector3.new(0, 11.8, 0)), DARK_WOOD, Enum.Material.Wood)
	for i, turn in { 12, -9, 4 } do
		local log = part(
			model,
			"Log",
			Vector3.new(9, 1.5, 1.5),
			CFrame.new(hearthAt + Vector3.new(0, if i == 3 then 2 else 0.8, if i == 3 then 0.6 else i * 1.8 - 2.1))
				* CFrame.Angles(0, math.rad(turn), 0),
			DARK_WOOD,
			Enum.Material.Wood
		)
		log.CanCollide = false
	end
	local embers = part(
		model,
		"HearthEmbers",
		Vector3.new(9, 0.7, 4),
		CFrame.new(hearthAt + Vector3.new(0, 0.4, 0.6)),
		Color3.fromHex("ff7a2a"),
		Enum.Material.Neon
	)
	embers.CanCollide = false
	local fire = Instance.new("Fire")
	fire.Size = 11
	fire.Heat = 14
	fire.Color = Color3.fromHex("ff9a4a")
	fire.SecondaryColor = Color3.fromHex("ffd27a")
	fire.Parent = embers
	-- The glow comes from in front of the logs, out into the hall.
	local glow = part(model, "FireGlow", Vector3.one, CFrame.new(hearthAt + Vector3.new(0, 5, -6)), WARM, Enum.Material.Neon)
	glow.Transparency = 1
	glow.CanCollide = false
	glow.CanQuery = false
	light(glow, Color3.fromHex("ff9a4a"), 60, 2.6, true)
	local sparks = Instance.new("ParticleEmitter")
	sparks.Color = ColorSequence.new(Color3.fromHex("ffcf7a"))
	sparks.LightEmission = 1
	sparks.Size = NumberSequence.new(0.2, 0)
	sparks.Lifetime = NumberRange.new(1, 2)
	sparks.Rate = 10
	sparks.Speed = NumberRange.new(3, 6)
	sparks.SpreadAngle = Vector2.new(25, 25)
	sparks.EmissionDirection = Enum.NormalId.Top
	sparks.Parent = embers
	-- Candles on the mantel, and benches turned to the fire.
	for _, x in { -13, -11.5, 11, 12.6 } do
		Decor.candle(model, hearthAt + Vector3.new(x, 12.6, -4), 1 + math.abs(x) % 1)
	end
	for _, x in { -9, 9 } do
		bench(model, facing(Vector3.new(x, 0, 52), Vector3.new(x * 0.4, 0, 70)))
	end
	for i = 0, 3 do
		local angle = (i + 0.5) / 4 * math.pi * 2
		bench(model, facing(Vector3.new(math.cos(angle) * 25, 0, math.sin(angle) * 25), Vector3.zero))
	end
	local plate = part(
		model,
		"NameBoard",
		Vector3.new(24, 5, 0.5),
		CFrame.new(hearthAt + Vector3.new(0, 17.5, -3.8)),
		Color3.fromHex("2a1d14"),
		Enum.Material.Wood
	)
	local gui = Instance.new("SurfaceGui")
	gui.Face = Enum.NormalId.Front
	gui.LightInfluence = 0
	gui.PixelsPerStud = 40
	local title = Instance.new("TextLabel")
	title.Size = UDim2.fromScale(1, 1)
	title.BackgroundTransparency = 1
	title.Font = Enum.Font.Fantasy
	title.TextScaled = true
	title.TextColor3 = Color3.fromHex("ffd27a")
	title.TextStrokeColor3 = Color3.fromHex("0c0f0d")
	title.TextStrokeTransparency = 0
	title.Text = "EMBERKEEP"
	title.Parent = gui
	gui.Parent = plate
	-- The calendar chest.
	local chestAt = Vector3.new(-19, 0, 60)
	local chest = part(
		model,
		"CalendarChest",
		Vector3.new(4, 2.6, 2.8),
		facing(chestAt + Vector3.new(0, 1.3, 0), Vector3.zero),
		Color3.fromHex("6b4a2e"),
		Enum.Material.Wood
	)
	part(model, "ChestLid", Vector3.new(4.2, 0.8, 3), chest.CFrame * CFrame.new(0, 1.7, 0), Color3.fromHex("8a5a2e"), Enum.Material.Wood)
	part(
		model,
		"ChestBand",
		Vector3.new(4.3, 0.4, 3.1),
		chest.CFrame * CFrame.new(0, 0.4, 0),
		Color3.fromHex("b8863b"),
		Enum.Material.Metal
	)
	local behind = facing(chestAt, Vector3.zero) * CFrame.new(0, 5.4, 3)
	sign(model, behind, "THE EMBER CALENDAR", "A box every day", Color3.fromHex("ffcf6e"), 9, true)
	station(chest, "Open today's box", "Ember Calendar", "quests", 3)
	-- The notice board.
	local boardAt = Vector3.new(17, 0, 61)
	local board = part(
		model,
		"NoticeBoard",
		Vector3.new(8, 5, 0.6),
		facing(boardAt + Vector3.new(0, 4.5, 0), Vector3.zero),
		DARK_WOOD,
		Enum.Material.Wood
	)
	for _, x in { -3.6, 3.6 } do
		part(model, "NoticePost", Vector3.new(0.6, 7, 0.6), board.CFrame * CFrame.new(x, -1, 0), DARK_WOOD, Enum.Material.Wood)
	end
	for i, color in { "f4e2b8", "e8dcc0", "f1cc8a", "efe6cf" } do
		part(
			model,
			"Notice",
			Vector3.new(1.6, 2, 0.1),
			board.CFrame * CFrame.new(-3 + i * 1.3, (i % 2) * 0.6 - 0.2, -0.35),
			Color3.fromHex(color),
			Enum.Material.SmoothPlastic
		)
	end
	sign(model, board.CFrame * CFrame.new(0, 4.1, 0), "NOTICE BOARD", "Quests and what's on", nil, 9)
	station(board, "Read", "Notice Board", "events")
	-- Spawn, the fire behind and the hall ahead.
	local spawn = Instance.new("SpawnLocation")
	spawn.Name = "HearthSpawn"
	spawn.Anchored = true
	spawn.Neutral = true
	spawn.Duration = 0
	spawn.Size = Vector3.new(10, 0.4, 10)
	spawn.CFrame = CFrame.new(0, 0.2, 28)
	spawn.Transparency = 1
	spawn.CanCollide = false
	spawn.Parent = model
end

-- South-west: the Hall of Records ----------------------------------------------------------

local function records(model: Model): BasePart
	local at = Vector3.new(-40, 0, 48)
	local look = facing(at, Vector3.zero)
	part(model, "RecordsDais", Vector3.new(26, 0.6, 12), look * CFrame.new(0, 0.3, 0), Color3.fromHex("4a4540"), Enum.Material.Slate)
	local obelisk = part(model, "DailyObelisk", Vector3.new(12, 16, 2), look * CFrame.new(-5, 9, 2), DARK_STONE, Enum.Material.Slate)
	part(model, "ObeliskCap", Vector3.new(13, 1, 3), obelisk.CFrame * CFrame.new(0, 8.5, 0), Color3.fromHex("b8863b"), Enum.Material.Metal)
	local face = part(
		model,
		"DailyBoard",
		Vector3.new(11, 14, 0.2),
		obelisk.CFrame * CFrame.new(0, 0, -1.1),
		Color3.fromHex("2a1d14"),
		Enum.Material.Wood
	)
	face.CanCollide = false
	-- The trophy case.
	local case = part(model, "TrophyCase", Vector3.new(6, 6, 3), look * CFrame.new(7, 4, 1), Color3.fromHex("6b4a2e"), Enum.Material.Wood)
	local glass = part(
		model,
		"TrophyGlass",
		Vector3.new(5.4, 4.6, 0.2),
		case.CFrame * CFrame.new(0, 0.2, -1.55),
		Color3.fromHex("cfeeff"),
		Enum.Material.Glass
	)
	glass.Transparency = 0.6
	for i, color in { "ffcf6e", "c4bda7", "da9b80" } do
		ball(
			model,
			"Trophy",
			1.1,
			(case.CFrame * CFrame.new(-1.9 + i * 0.95 + 0.0, 0.6, 0)).Position,
			Color3.fromHex(color),
			Enum.Material.Metal
		)
	end
	sign(model, look * CFrame.new(6.8, 8.5, 1), "HALL OF RECORDS", "Badges, boss trophies and paintings", Color3.fromHex("da9b80"), 9)
	station(case, "Look", "Trophy Case", "satchel", 4)
	light(case, Color3.fromHex("ffe1b0"), 14, 0.8)
	return face
end

-- West: the wall of deeds. A stone for each deed; every player's own client
-- lights the ones they have done (client Panels/TowerTabs).
local function deedWall(model: Model)
	local at = Vector3.new(-54, 0, 24)
	local look = facing(at, Vector3.zero)
	part(model, "DeedStep", Vector3.new(19, 0.6, 7), look * CFrame.new(0, 0.3, -1), Color3.fromHex("4a4540"), Enum.Material.Slate)
	local wall = part(model, "DeedWall", Vector3.new(17, 10, 1.6), look * CFrame.new(0, 5.4, 1), STONE, Enum.Material.Cobblestone)
	part(model, "DeedCap", Vector3.new(18, 0.9, 2.4), look * CFrame.new(0, 10.8, 1), Color3.fromHex("b8863b"), Enum.Material.Metal)
	local rows = { {}, {}, {} } :: { { string } }
	for _, deed in Deeds.list do
		table.insert(rows[if deed.opens == "great" then 1 elseif deed.opens == "calling" then 2 else 3], deed.id)
	end
	for r, row in rows do
		for i, id in row do
			local x = (i - (#row + 1) / 2) * 1.9
			local stone = part(
				model,
				"DeedStone",
				Vector3.new(1.3, 1.3, 0.3),
				wall.CFrame * CFrame.new(x, 4.8 - r * 2.4, -0.9) * CFrame.Angles(0, 0, math.rad(45)),
				DARK_STONE,
				Enum.Material.Slate
			)
			stone.CanCollide = false
			stone:SetAttribute("Deed", id)
		end
	end
	sign(model, look * CFrame.new(0, 13, 0.6), "WALL OF DEEDS", "What you have done, and what it opens", Color3.fromHex("ffcf6a"), 10)
	station(wall, "Read", "Wall of Deeds", "climb", 3)
	light(wall, Color3.fromHex("ffe1b0"), 14, 0.7)
end

-- West: the Guild Halls ---------------------------------------------------------------------

local HALLS = 6

local function guilds(model: Model): { CFrame }
	local at = Vector3.new(-62, 0, 0)
	local look = facing(at, Vector3.zero)
	local halls = {}
	for i = 1, HALLS do
		local pole = look * CFrame.new((i - (HALLS + 1) / 2) * 6.4, 0, 0)
		part(model, "BannerPole", Vector3.new(0.6, 14, 0.6), pole * CFrame.new(0, 7, 0), DARK_WOOD, Enum.Material.Wood)
		part(model, "BannerBar", Vector3.new(5, 0.4, 0.4), pole * CFrame.new(0, 13.5, -0.3), DARK_WOOD, Enum.Material.Wood)
		table.insert(halls, pole)
	end
	local plinth = part(model, "GuildBoard", Vector3.new(6, 4, 1), look * CFrame.new(0, 2, -5), DARK_WOOD, Enum.Material.Wood)
	sign(model, look * CFrame.new(0, 5.5, -5), "THE GUILD HALLS", "Find a guild, or found one", Color3.fromHex("e0c8a0"), 10)
	station(plinth, "Enter", "Guild Halls", "guild")
	return halls
end

-- North-west: the Mirror -------------------------------------------------------------------

local function mirror(model: Model)
	local at = Vector3.new(-54, 0, -28)
	local look = facing(at, Vector3.zero)
	part(model, "MirrorDais", Vector3.new(12, 0.6, 8), look * CFrame.new(0, 0.3, -2), Color3.fromHex("6a645a"), Enum.Material.Marble)
	local frame =
		part(model, "MirrorFrame", Vector3.new(9, 14, 1), look * CFrame.new(0, 7.6, 1.6), Color3.fromHex("b8863b"), Enum.Material.Metal)
	local glass = part(
		model,
		"MirrorGlass",
		Vector3.new(7.6, 12.6, 0.2),
		frame.CFrame * CFrame.new(0, 0, -0.55),
		Color3.fromHex("cfd8e0"),
		Enum.Material.Glass
	)
	glass.Reflectance = 0.6
	glass.CanCollide = false
	local crest =
		ball(model, "MirrorCrest", 1.6, (frame.CFrame * CFrame.new(0, 7.4, -0.2)).Position, Color3.fromHex("cdb6ef"), Enum.Material.Neon)
	crest.CanCollide = false
	light(crest, Color3.fromHex("e8d0ff"), 18, 1)
	sign(model, look * CFrame.new(9, 5, -2), "THE MIRROR", "Your wardrobe", Color3.fromHex("e0c8a0"), 7, true)
	station(frame, "Dress up", "Mirror", "satchel", 1)
end

-- North, before the pads: the Quick Join board ---------------------------------------------

local function quickJoin(model: Model): BasePart
	local at = Vector3.new(-11, 0, -32) -- between the ways to two pads
	local look = facing(at, Vector3.zero)
	local board = part(model, "QuickJoin", Vector3.new(11, 5.4, 0.6), look * CFrame.new(0, 3.4, 0), DARK_WOOD, Enum.Material.Wood)
	for _, x in { -5, 5 } do
		part(model, "QuickJoinPost", Vector3.new(0.7, 8.6, 0.7), look * CFrame.new(x, 4.3, 0.4), DARK_WOOD, Enum.Material.Wood)
	end
	local face = part(
		model,
		"QuickJoinFace",
		Vector3.new(10.4, 4.9, 0.1),
		look * CFrame.new(0, 3.4, -0.36),
		Color3.fromHex("2a1d14"),
		Enum.Material.SmoothPlastic
	)
	face.CanCollide = false
	sign(model, look * CFrame.new(0, 7.4, 0), "QUICK JOIN", "Open parties, everywhere", Color3.fromHex("b7ddc0"), 10)
	station(board, "Look for a party", "Quick Join", "friends", 3)
	return face
end

-- Where the freed people of the tower stand (Shared/Folk). Only the places:
-- each player's own client puts up those that player has freed.
Hearth.FOLK = {
	tinker = Vector3.new(-34, 0, 23),
	mapmaker = Vector3.new(-33, 0, -46),
	nurse = Vector3.new(-21, 0, 35),
	toymaker = Vector3.new(23, 0, 33),
	teller = Vector3.new(19, 0, -42),
	warden = Vector3.new(-38, 0, -1),
} :: { [string]: Vector3 }

local function folkSpots(model: Model)
	for who, at in Hearth.FOLK do
		local spot = part(model, "FolkSpot", Vector3.new(1, 0.2, 1), facing(at, Vector3.zero), WOOD, Enum.Material.Wood)
		spot.Transparency = 1
		spot.CanCollide = false
		spot.CanQuery = false
		spot:SetAttribute("Who", who)
		spot:AddTag("FolkSpot")
	end
end

function Hearth.build(): Built
	local model = Instance.new("Model")
	model.Name = "Hearth"
	local middle = hall(model)
	local pads = gate(model)
	portal(model)
	emberTree(model)
	local yardPad = yard(model)
	table.insert(pads, { at = yardPad, mode = "yard" })
	local cartAt = market(model)
	south(model)
	local board = records(model)
	local halls = guilds(model)
	mirror(model)
	deedWall(model)
	local quick = quickJoin(model)
	folkSpots(model)
	model.Parent = Workspace
	return {
		model = model,
		pads = pads,
		board = board,
		cartAt = cartAt,
		middle = middle,
		showerRadius = 34,
		quickJoin = quick,
		halls = halls,
	}
end

-- The Wandering Pedlar's cart, built when the Pedlar comes and taken away
-- when the Pedlar goes.
function Hearth.cart(parent: Instance, at: CFrame): Model
	local model = Instance.new("Model")
	model.Name = "PedlarCart"
	local bed = part(model, "CartBed", Vector3.new(8, 1, 5), at * CFrame.new(0, 2.4, 0), WOOD, Enum.Material.WoodPlanks)
	part(model, "CartSide", Vector3.new(8, 2, 0.4), at * CFrame.new(0, 3.8, 2.3), DARK_WOOD, Enum.Material.Wood)
	part(model, "CartSide", Vector3.new(8, 2, 0.4), at * CFrame.new(0, 3.8, -2.3), DARK_WOOD, Enum.Material.Wood)
	for _, x in { -2.8, 2.8 } do
		for _, z in { -2.8, 2.8 } do
			local wheel = part(
				model,
				"Wheel",
				Vector3.new(0.6, 3.6, 3.6),
				at * CFrame.new(x, 1.8, z) * CFrame.Angles(0, math.rad(90), 0),
				DARK_WOOD,
				Enum.Material.Wood
			)
			wheel.Shape = Enum.PartType.Cylinder
		end
	end
	for _, x in { -3.6, 3.6 } do
		part(model, "CanopyPole", Vector3.new(0.4, 6, 0.4), at * CFrame.new(x, 5.6, 0), DARK_WOOD, Enum.Material.Wood)
	end
	local canopy =
		part(model, "Canopy", Vector3.new(8.6, 0.4, 6), at * CFrame.new(0, 8.6, 0), Color3.fromHex("6a4a8a"), Enum.Material.Fabric)
	canopy.CanCollide = false
	-- Goods in the cart.
	for i, color in { "cdb6ef", "ffcf6e", "8ec5ff", "ffb7c8", "b7ddc0" } do
		local good = ball(
			model,
			"Good",
			1.2,
			(at * CFrame.new(-3.4 + i * 1.15, 3.5, (i % 2) - 0.5)).Position,
			Color3.fromHex(color),
			Enum.Material.Neon
		)
		good.CanCollide = false
	end
	-- The Pedlar: a hooded figure with a lantern.
	local body =
		part(model, "Pedlar", Vector3.new(2.2, 4.4, 1.6), at * CFrame.new(0, 2.2, -4.2), Color3.fromHex("4a3a5a"), Enum.Material.Fabric)
	ball(model, "PedlarHood", 2, (at * CFrame.new(0, 5.2, -4.2)).Position, Color3.fromHex("3a2a4a"), Enum.Material.Fabric)
	local glow = ball(model, "PedlarLantern", 0.8, (at * CFrame.new(1.6, 3, -4.6)).Position, Color3.fromHex("e8d0ff"), Enum.Material.Neon)
	glow.CanCollide = false
	light(glow, Color3.fromHex("e8d0ff"), 20, 1.4)
	sign(model, at * CFrame.new(0, 10.3, 0), "THE WANDERING PEDLAR", "Three rare things, ten minutes only", Color3.fromHex("cdb6ef"), 11)
	station(body, "Browse", "Wandering Pedlar", "shop", 2)
	station(bed, "Browse", "Wandering Pedlar", "shop", 2)
	model.Parent = parent
	return model
end

return Hearth
