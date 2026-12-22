--!strict
-- Builds the Hearth: a round courtyard under the night sky, about 160 studs
-- across, around a great bonfire, with a station for every system a short
-- walk away. Stations are where friends meet and show off; the menu bar
-- opens the same screens from anywhere, so a phone player never has to
-- walk. North is -Z.
--
--   North        the Climb Gate: five pads, the gate's lectern, and the
--                Quick Join board: open parties on every server
--   North-east   the Raid Portal and the Ember Tree, with the mastery
--                shrine at its roots
--   East         the Training Yard: dummies, and the pad into the yard
--   South-east   the Market: the Ember shop's stall, and where the
--                Wandering Pedlar's cart stops, and the Lantern Pass board
--   South        spawn, the old hearth, the calendar chest, the notice board
--   South-west   the Hall of Records: the daily board and the trophy case
--   West         the Guild Halls: the banners of guilds with someone here
--                (GuildBanners hangs them)
--   North-west   the Mirror: the wardrobe
--   Centre       the bonfire and its benches: the hourly happenings land here
--
-- A station's ProximityPrompt carries "Opens" (and "Tab"): the client opens
-- that screen when the prompt is used.

local Workspace = game:GetService("Workspace")

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Floors = require(Shared.Floors)
local Raids = require(Shared.Raids)

local Decor = require(script.Parent.Run.Decor)

local Hearth = {}

export type Built = {
	model: Model,
	pads: { { at: Vector3, mode: string } },
	board: BasePart, -- the daily board's face
	cartAt: CFrame, -- where the Pedlar's cart stops
	bonfire: Vector3,
	showerRadius: number,
	quickJoin: BasePart, -- the Quick Join board's face
	halls: { CFrame }, -- the guild banners' poles, facing the bonfire
}

local RADIUS = 80
local WALL = 16
local WARM = Color3.fromHex("ffbf73")
local STONE = Color3.fromHex("5c5852")
local DARK_STONE = Color3.fromHex("3f3d39")
local WOOD = Color3.fromHex("5a3f2a")
local DARK_WOOD = Color3.fromHex("3f2c1e")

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

-- A station's name floating over it.
local function sign(parent: BasePart, text: string, sub: string?, color: Color3?, height: number?)
	local board = Instance.new("BillboardGui")
	board.Name = "StationSign"
	board.Size = UDim2.fromOffset(240, if sub then 58 else 34)
	board.StudsOffsetWorldSpace = Vector3.new(0, height or 6, 0)
	board.LightInfluence = 0
	board.MaxDistance = 90
	local title = Instance.new("TextLabel")
	title.BackgroundTransparency = 1
	title.Size = UDim2.new(1, 0, 0, 32)
	title.Font = Enum.Font.FredokaOne
	title.TextScaled = true
	title.TextColor3 = color or Color3.fromHex("ffe1b0")
	title.TextStrokeTransparency = 0.3
	title.Text = text
	title.Parent = board
	if sub then
		local line = Instance.new("TextLabel")
		line.BackgroundTransparency = 1
		line.Position = UDim2.fromOffset(0, 32)
		line.Size = UDim2.new(1, 0, 0, 22)
		line.Font = Enum.Font.SourceSansSemibold
		line.TextScaled = true
		line.TextColor3 = Color3.fromHex("d9c9a0")
		line.TextStrokeTransparency = 0.4
		line.Text = sub
		line.Parent = board
	end
	board.Parent = parent
	return board
end
Hearth.sign = sign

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
	light(flame, Color3.fromHex("ffc68a"), 26, 1.4, true)
end

local function facing(at: Vector3, to: Vector3): CFrame
	return CFrame.lookAt(at, Vector3.new(to.X, at.Y, to.Z))
end

-- The ground and the ring wall ------------------------------------------------

local function ground(model: Model)
	cylinder(model, "Floor", RADIUS * 2 + 4, 2, Vector3.new(0, -1, 0), Color3.fromHex("4d4a44"), Enum.Material.Cobblestone)
	cylinder(model, "Flagstones", 44, 0.2, Vector3.new(0, 0.1, 0), Color3.fromHex("6a645a"), Enum.Material.Slate)
	-- Paths out to the stations.
	for i = 0, 7 do
		local angle = i / 8 * math.pi * 2
		local mid = Vector3.new(math.cos(angle) * 44, 0.12, math.sin(angle) * 44)
		local path = part(model, "Path", Vector3.new(7, 0.2, 48), facing(mid, Vector3.zero), Color3.fromHex("625d54"), Enum.Material.Slate)
		path.CanCollide = false
	end
	for i = 0, 31 do
		local angle = i / 32 * math.pi * 2
		local at = Vector3.new(math.cos(angle) * RADIUS, WALL / 2, math.sin(angle) * RADIUS)
		part(model, "Wall", Vector3.new(16.5, WALL, 4), facing(at, Vector3.new(0, WALL / 2, 0)), STONE, Enum.Material.Cobblestone)
		-- Battlements against the night sky.
		local top = Vector3.new(math.cos(angle) * RADIUS, WALL + 1.5, math.sin(angle) * RADIUS)
		local cf = facing(top, Vector3.new(0, WALL + 1.5, 0))
		for _, x in { -5, 0, 5 } do
			part(model, "Merlon", Vector3.new(3, 3, 4.2), cf * CFrame.new(x, 0, 0), DARK_STONE, Enum.Material.Cobblestone)
		end
		local base = Vector3.new(math.cos(angle) * (RADIUS - 2.4), 1, math.sin(angle) * (RADIUS - 2.4))
		part(model, "WallBase", Vector3.new(16.5, 2, 1), facing(base, Vector3.new(0, 1, 0)), Color3.fromHex("2f3539"), Enum.Material.Slate)
	end
	-- Torches between the stations.
	for i = 0, 7 do
		local angle = (i + 0.5) / 8 * math.pi * 2
		lamp(model, Vector3.new(math.cos(angle) * 64, 0, math.sin(angle) * 64))
	end
end

-- The bonfire -------------------------------------------------------------------

local function bonfire(model: Model): Vector3
	local at = Vector3.zero
	cylinder(model, "FireRing", 14, 1.6, at + Vector3.new(0, 0.8, 0), DARK_STONE, Enum.Material.Cobblestone)
	cylinder(model, "FirePit", 11, 1.7, at + Vector3.new(0, 0.85, 0), Color3.fromHex("1c120c"), Enum.Material.Slate)
	for i = 0, 5 do
		local a = i / 6 * math.pi * 2
		local log = part(
			model,
			"Log",
			Vector3.new(1.4, 1.4, 8),
			CFrame.new(at + Vector3.new(0, 2.6, 0)) * CFrame.Angles(0, a, 0) * CFrame.Angles(math.rad(55), 0, 0),
			DARK_WOOD,
			Enum.Material.Wood
		)
		log.CanCollide = false
	end
	local core = ball(model, "Embers", 4, at + Vector3.new(0, 2, 0), Color3.fromHex("ff7a2a"), Enum.Material.Neon)
	core.CanCollide = false
	local fire = Instance.new("Fire")
	fire.Size = 14
	fire.Heat = 18
	fire.Color = Color3.fromHex("ff9a4a")
	fire.SecondaryColor = Color3.fromHex("ffd27a")
	fire.Parent = core
	light(core, Color3.fromHex("ff9a4a"), 60, 3, true)
	local sparks = Instance.new("ParticleEmitter")
	sparks.Color = ColorSequence.new(Color3.fromHex("ffcf7a"))
	sparks.LightEmission = 1
	sparks.Size = NumberSequence.new(0.3, 0)
	sparks.Lifetime = NumberRange.new(2, 4)
	sparks.Rate = 18
	sparks.Speed = NumberRange.new(6, 12)
	sparks.SpreadAngle = Vector2.new(20, 20)
	sparks.Acceleration = Vector3.new(0, 2, 0)
	sparks.EmissionDirection = Enum.NormalId.Top
	sparks.Parent = core
	-- Log benches all the way round.
	for i = 0, 5 do
		local a = (i + 0.5) / 6 * math.pi * 2
		local spot = Vector3.new(math.cos(a) * 15, 1.1, math.sin(a) * 15)
		local bench = part(model, "Bench", Vector3.new(9, 1.4, 2.6), facing(spot, Vector3.new(0, 1.1, 0)), WOOD, Enum.Material.Wood)
		bench.CFrame *= CFrame.Angles(0, math.rad(90), 0)
		local seat = Instance.new("Seat")
		seat.Anchored = true
		seat.Transparency = 1
		seat.Size = Vector3.new(2, 0.4, 2)
		seat.CFrame = facing(spot + Vector3.new(0, 0.8, 0), Vector3.zero)
		seat.CanCollide = false
		seat.Parent = model
	end
	return at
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
	local door = part(
		model,
		"GateDoor",
		Vector3.new(20, 20, 1),
		CFrame.new(arch + Vector3.new(0, 10, 2)),
		Color3.fromHex("1a120c"),
		Enum.Material.Wood
	)
	local glow = part(model, "GateGlow", Vector3.new(18, 18, 0.2), CFrame.new(arch + Vector3.new(0, 10, 2.7)), WARM, Enum.Material.Neon)
	glow.Transparency = 0.85
	glow.CanCollide = false
	light(glow, WARM, 30, 1)
	sign(door, "THE CLIMB GATE", "Step on a pad, alone or with friends", WARM, 14)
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
	return {
		{ at = Vector3.new(-47, 0, -44), mode = "gauntlet" },
		{ at = Vector3.new(-27, 0, -46), mode = "climb" },
		{ at = Vector3.new(-7, 0, -55), mode = "climb" },
		{ at = Vector3.new(13, 0, -55), mode = "quick" },
		{ at = Vector3.new(33, 0, -48), mode = "daily" },
	}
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
	sign(veil, "THE RAID PORTAL", `{Raids.NAME} · two to four climbers, from level {Raids.LEVEL}`, Raids.COLOR, 10)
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
			if i == 1 then Color3.fromHex("ffb14e") else Color3.fromHex("ff8a3a"),
			Enum.Material.Neon
		)
		leaf.Transparency = 0.35
		leaf.CanCollide = false
		leaf.CastShadow = false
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
	sign(trunk, "THE EMBER TREE", "Spend your points", Color3.fromHex("ffb14e"), 20)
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
	-- A low fence with a gap toward the bonfire.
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
	for _, spot in { Vector3.new(7, 0, -8), Vector3.new(9, 0, 0), Vector3.new(7, 0, 8) } do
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
	local board =
		part(model, "YardSign", Vector3.new(0.6, 5, 8), CFrame.new(centre + Vector3.new(-12, 4, -18)), DARK_WOOD, Enum.Material.Wood)
	sign(board, "THE TRAINING YARD", "Stand on the pad to try your build", Color3.fromHex("e0c8a0"), 5)
	return centre + Vector3.new(-3, 0, 0)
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
	sign(counter, "THE EMBER SHOP", "New stock every day", Color3.fromHex("ffb14e"), 9)
	station(counter, "Browse", "Ember Shop", "shop", 1)
	light(awning, WARM, 18, 1)
	-- The Lantern Pass board, between the stall and the bonfire.
	local passLook = facing(Vector3.new(24, 0, 38), Vector3.zero)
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
	sign(pass, "THE LANTERN PASS", "Fifty free rewards a season", Color3.fromHex("9fc8ff"), 5)
	station(pass, "Look", "Lantern Pass", "events", 2)
	-- The Pedlar parks a little nearer the bonfire.
	return facing(Vector3.new(48, 0, 36), Vector3.zero)
end

-- South: spawn, the old hearth, the calendar chest and the notice board -----------------

local function south(model: Model)
	local hearthAt = Vector3.new(0, 0, 74)
	part(
		model,
		"Hearth",
		Vector3.new(26, 20, 6),
		CFrame.new(hearthAt + Vector3.new(0, 10, 2)),
		Color3.fromHex("5b5348"),
		Enum.Material.Cobblestone
	)
	part(model, "Mantel", Vector3.new(30, 1.6, 8), CFrame.new(hearthAt + Vector3.new(0, 14, 0)), DARK_WOOD, Enum.Material.Wood)
	part(
		model,
		"Fireplace",
		Vector3.new(14, 9, 3),
		CFrame.new(hearthAt + Vector3.new(0, 4.5, -0.6)),
		Color3.fromHex("140c08"),
		Enum.Material.Slate
	)
	local embers = part(
		model,
		"HearthEmbers",
		Vector3.new(9, 1.2, 2),
		CFrame.new(hearthAt + Vector3.new(0, 1, -1.6)),
		Color3.fromHex("ff7a2a"),
		Enum.Material.Neon
	)
	local fire = Instance.new("Fire")
	fire.Size = 8
	fire.Heat = 10
	fire.Color = Color3.fromHex("ff9a4a")
	fire.SecondaryColor = Color3.fromHex("ffd27a")
	fire.Parent = embers
	light(embers, Color3.fromHex("ff9a4a"), 30, 2)
	local plate = part(
		model,
		"Sign",
		Vector3.new(24, 5, 0.5),
		CFrame.new(hearthAt + Vector3.new(0, 17.5, -2.3)),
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
	title.Text = "EMBERKEEP"
	title.Parent = gui
	gui.Parent = plate
	-- The calendar chest.
	local chestAt = Vector3.new(-12, 0, 54)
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
	sign(chest, "THE EMBER CALENDAR", "A box every day", Color3.fromHex("ffcf6e"), 4)
	station(chest, "Open today's box", "Ember Calendar", "quests", 3)
	-- The notice board.
	local boardAt = Vector3.new(12, 0, 56)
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
	sign(board, "NOTICE BOARD", "Quests and what's on", nil, 5)
	station(board, "Read", "Notice Board", "events")
	-- Spawn, facing the bonfire.
	local spawn = Instance.new("SpawnLocation")
	spawn.Name = "HearthSpawn"
	spawn.Anchored = true
	spawn.Neutral = true
	spawn.Duration = 0
	spawn.Size = Vector3.new(10, 0.4, 10)
	spawn.CFrame = CFrame.new(0, 0.2, 44) * CFrame.Angles(0, 0, 0)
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
	sign(case, "HALL OF RECORDS", "Badges, boss trophies and paintings", Color3.fromHex("da9b80"), 6)
	station(case, "Look", "Trophy Case", "satchel", 4)
	light(case, Color3.fromHex("ffe1b0"), 14, 0.8)
	return face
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
	sign(plinth, "THE GUILD HALLS", "Find a guild, or found one", Color3.fromHex("e0c8a0"), 6)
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
	sign(frame, "THE MIRROR", "Your wardrobe", Color3.fromHex("e0c8a0"), 9)
	station(frame, "Dress up", "Mirror", "satchel", 1)
end

-- North, before the pads: the Quick Join board ---------------------------------------------

local function quickJoin(model: Model): BasePart
	local at = Vector3.new(-26, 0, -30)
	local look = facing(at, Vector3.zero)
	local board = part(model, "QuickJoin", Vector3.new(11, 7, 0.6), look * CFrame.new(0, 5.5, 0), DARK_WOOD, Enum.Material.Wood)
	for _, x in { -5, 5 } do
		part(model, "QuickJoinPost", Vector3.new(0.7, 9, 0.7), look * CFrame.new(x, 4.5, 0.4), DARK_WOOD, Enum.Material.Wood)
	end
	local face = part(
		model,
		"QuickJoinFace",
		Vector3.new(10.4, 6.4, 0.1),
		look * CFrame.new(0, 5.5, -0.36),
		Color3.fromHex("2a1d14"),
		Enum.Material.SmoothPlastic
	)
	face.CanCollide = false
	sign(board, "QUICK JOIN", "Open parties, everywhere", Color3.fromHex("b7ddc0"), 6)
	station(board, "Look for a party", "Quick Join", "friends", 3)
	return face
end

function Hearth.build(): Built
	local model = Instance.new("Model")
	model.Name = "Hearth"
	ground(model)
	local fireAt = bonfire(model)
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
	local quick = quickJoin(model)
	model.Parent = Workspace
	return {
		model = model,
		pads = pads,
		board = board,
		cartAt = cartAt,
		bonfire = fireAt,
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
	sign(body, "THE WANDERING PEDLAR", "Three rare things, ten minutes only", Color3.fromHex("cdb6ef"), 6)
	station(body, "Browse", "Wandering Pedlar", "shop", 2)
	station(bed, "Browse", "Wandering Pedlar", "shop", 2)
	model.Parent = parent
	return model
end

return Hearth
