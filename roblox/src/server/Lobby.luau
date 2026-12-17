--!strict
-- The Hearth: the lobby where climbers gather. The animated hearth room of
-- the Godot title screen becomes a warm hub with queue pads. Step on a pad
-- with friends (or alone): it fills for 15 seconds, or launches at once when
-- someone on it presses Climb now.

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Config = require(Shared.Config)
local Net = require(Shared.Net)

local Decor = require(script.Parent.Run.Decor)
local Floors = require(Shared.Floors)
local Rng = require(Shared.Rng)
local Teleport = require(script.Parent.Teleport)

local Lobby = {}

type Pad = {
	index: number,
	part: BasePart,
	label: TextLabel,
	members: { Player },
	countdown: number?,
	launching: boolean,
}

local pads: { Pad } = {}
local notify = Net.event("Notify")
local onLaunch: ((players: { Player }, seed: number) -> boolean)? = nil
local hub: Model? = nil

local PAD_RADIUS = 8
local WARM = Color3.fromHex("ffbf73")
local ROOF = 26 -- the hall's ceiling height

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

local function lamp(parent: Instance, at: Vector3)
	Decor.lantern(parent, at, Floors.byId.cellar.look)
	local flame = part(parent, "LampFlame", Vector3.new(1.1, 1.5, 1.1), CFrame.new(at + Vector3.new(0, 8.4, 0)), WARM, Enum.Material.Neon)
	flame.Shape = Enum.PartType.Ball
	flame.CanCollide = false
	flame.CastShadow = false
	local light = Instance.new("PointLight")
	light.Color = Color3.fromHex("ffc68a")
	light.Range = 28
	light.Brightness = 1.5
	light.Shadows = true
	light.Parent = flame
end

-- A plank roof on radial beams over the round hall, with candle rings.
local function roof(model: Model)
	local planks = cylinder(model, "Roof", 152, 2, Vector3.new(0, ROOF + 1, 0), Color3.fromHex("3a2e24"), Enum.Material.WoodPlanks)
	planks.CastShadow = false
	for i = 0, 11 do
		local angle = i / 12 * math.pi * 2
		local mid = Vector3.new(math.cos(angle) * 37, ROOF - 0.9, math.sin(angle) * 37)
		local beam = part(
			model,
			"RoofBeam",
			Vector3.new(1.6, 1.8, 72),
			CFrame.lookAt(mid, Vector3.new(0, ROOF - 0.9, 0)),
			Color3.fromHex("4f3f2e"),
			Enum.Material.Wood
		)
		beam.CanCollide = false
	end
	local ring = cylinder(model, "RoofBoss", 10, 2.4, Vector3.new(0, ROOF - 1, 0), Color3.fromHex("2f251c"), Enum.Material.Wood)
	ring.CanCollide = false
	local rng = Rng.new("hearth-chandeliers")
	for _, at in
		{ Vector3.new(0, 0, 0), Vector3.new(-36, 0, -12), Vector3.new(36, 0, -12), Vector3.new(-30, 0, 34), Vector3.new(30, 0, 34) }
	do
		Decor.chandelier(model, at, rng, ROOF)
	end
end

local function buildHub(): Model
	local model = Instance.new("Model")
	model.Name = "Hearth"
	local floorWood = Color3.fromHex("5a3f2a")
	cylinder(model, "Floor", 150, 2, Vector3.new(0, -1, 0), floorWood, Enum.Material.WoodPlanks)
	cylinder(model, "Rug", 38, 0.2, Vector3.new(0, 0.1, 6), Color3.fromHex("7a2e24"), Enum.Material.Fabric)
	-- A ring of stone wall up to the roof.
	for i = 0, 23 do
		local angle = i / 24 * math.pi * 2
		local at = Vector3.new(math.cos(angle) * 73, ROOF / 2, math.sin(angle) * 73)
		part(
			model,
			"Wall",
			Vector3.new(19.5, ROOF, 3),
			CFrame.lookAt(at, Vector3.new(0, ROOF / 2, 0)),
			Color3.fromHex("5c5852"),
			Enum.Material.Cobblestone
		)
		local base = Vector3.new(math.cos(angle) * 71.6, 1, math.sin(angle) * 71.6)
		part(
			model,
			"WallBase",
			Vector3.new(19.5, 2, 1),
			CFrame.lookAt(base, Vector3.new(0, 1, 0)),
			Color3.fromHex("2f3539"),
			Enum.Material.Slate
		)
	end
	roof(model)
	-- The hearth itself.
	local hearthAt = Vector3.new(0, 0, 52)
	part(
		model,
		"Hearth",
		Vector3.new(26, 20, 8),
		CFrame.new(hearthAt + Vector3.new(0, 10, 4)),
		Color3.fromHex("5b5348"),
		Enum.Material.Cobblestone
	)
	part(
		model,
		"Mantel",
		Vector3.new(30, 1.6, 10),
		CFrame.new(hearthAt + Vector3.new(0, 14, 2)),
		Color3.fromHex("3f2c1e"),
		Enum.Material.Wood
	)
	local opening = part(
		model,
		"Fireplace",
		Vector3.new(14, 9, 4),
		CFrame.new(hearthAt + Vector3.new(0, 4.5, 0.5)),
		Color3.fromHex("140c08"),
		Enum.Material.Slate
	)
	opening.CanCollide = true
	local embers = part(
		model,
		"Embers",
		Vector3.new(9, 1.2, 3),
		CFrame.new(hearthAt + Vector3.new(0, 1, -0.5)),
		Color3.fromHex("ff7a2a"),
		Enum.Material.Neon
	)
	local fire = Instance.new("Fire")
	fire.Size = 9
	fire.Heat = 12
	fire.Color = Color3.fromHex("ff9a4a")
	fire.SecondaryColor = Color3.fromHex("ffd27a")
	fire.Parent = embers
	local glow = Instance.new("PointLight")
	glow.Color = Color3.fromHex("ff9a4a")
	glow.Range = 55
	glow.Brightness = 3
	glow.Shadows = true
	glow.Parent = embers
	local sparks = Instance.new("ParticleEmitter")
	sparks.Color = ColorSequence.new(Color3.fromHex("ffcf7a"))
	sparks.LightEmission = 1
	sparks.Size = NumberSequence.new(0.2)
	sparks.Lifetime = NumberRange.new(1.5, 3)
	sparks.Rate = 12
	sparks.Speed = NumberRange.new(4, 9)
	sparks.SpreadAngle = Vector2.new(25, 25)
	sparks.Acceleration = Vector3.new(0, 2, 0)
	sparks.EmissionDirection = Enum.NormalId.Top
	sparks.Parent = embers
	-- The name over the mantel.
	local sign = part(
		model,
		"Sign",
		Vector3.new(24, 5, 0.5),
		CFrame.new(hearthAt + Vector3.new(0, 17.5, -0.2)) * CFrame.Angles(0, math.pi, 0),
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
	gui.Parent = sign
	for _, at in
		{ Vector3.new(-40, 0, 30), Vector3.new(40, 0, 30), Vector3.new(-50, 0, -20), Vector3.new(50, 0, -20), Vector3.new(0, 0, -55) }
	do
		lamp(model, at)
	end
	-- Benches by the fire.
	for _, x in { -16, 16 } do
		part(model, "Bench", Vector3.new(12, 1.4, 3.5), CFrame.new(Vector3.new(x, 1.6, 34)), Color3.fromHex("6b4a2e"), Enum.Material.Wood)
	end
	local spawn = Instance.new("SpawnLocation")
	spawn.Name = "HearthSpawn"
	spawn.Anchored = true
	spawn.Neutral = true
	spawn.Duration = 0
	spawn.Size = Vector3.new(10, 0.4, 10)
	spawn.CFrame = CFrame.new(0, 0.2, 10)
	spawn.Transparency = 1
	spawn.CanCollide = false
	spawn.Parent = model
	model.Parent = Workspace
	return model
end

local function buildPad(model: Model, index: number, at: Vector3): Pad
	local base =
		cylinder(model, "QueuePad", PAD_RADIUS * 2, 0.6, at + Vector3.new(0, 0.3, 0), Color3.fromHex("3a2a1e"), Enum.Material.Slate)
	local ring = cylinder(model, "PadRing", PAD_RADIUS * 2 + 1, 0.3, at + Vector3.new(0, 0.2, 0), WARM, Enum.Material.Neon)
	ring.CanCollide = false
	local light = Instance.new("PointLight")
	light.Color = WARM
	light.Range = 16
	light.Brightness = 1.2
	light.Parent = ring
	local arch = part(
		model,
		"PadArch",
		Vector3.new(PAD_RADIUS * 2 + 2, 1.5, 1.5),
		CFrame.new(at + Vector3.new(0, 13, PAD_RADIUS + 1)),
		Color3.fromHex("4a4540"),
		Enum.Material.Cobblestone
	)
	for _, side in { -1, 1 } do
		part(
			model,
			"PadColumn",
			Vector3.new(1.5, 13, 1.5),
			CFrame.new(at + Vector3.new(side * (PAD_RADIUS + 0.5), 6.5, PAD_RADIUS + 1)),
			Color3.fromHex("4a4540"),
			Enum.Material.Cobblestone
		)
	end
	local board = Instance.new("BillboardGui")
	board.Size = UDim2.fromOffset(260, 90)
	board.StudsOffset = Vector3.new(0, 3, 0)
	board.LightInfluence = 0
	board.MaxDistance = 120
	local label = Instance.new("TextLabel")
	label.Size = UDim2.fromScale(1, 1)
	label.BackgroundTransparency = 1
	label.Font = Enum.Font.FredokaOne
	label.TextScaled = true
	label.TextColor3 = Color3.fromHex("ffe1b0")
	label.TextStrokeTransparency = 0.3
	label.Text = "CLIMB\n0/4"
	label.Parent = board
	board.Parent = arch
	return { index = index, part = base, label = label, members = {}, countdown = nil, launching = false }
end

local function onPad(pad: Pad, player: Player): boolean
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
	if not root then
		return false
	end
	local d = root.Position - pad.part.Position
	return Vector3.new(d.X, 0, d.Z).Magnitude < PAD_RADIUS and math.abs(d.Y) < 8
end

local function refresh(pad: Pad)
	local count = #pad.members
	if pad.launching then
		pad.label.Text = "CLIMBING..."
	elseif pad.countdown then
		pad.label.Text = `CLIMB {count}/{Config.MAX_PARTY}\nstarts in {math.ceil(pad.countdown)}`
	else
		pad.label.Text = `CLIMB\n{count}/{Config.MAX_PARTY}`
	end
	for _, member in pad.members do
		member:SetAttribute("Pad", pad.index)
		member:SetAttribute("PadCount", count)
		member:SetAttribute("PadTime", if pad.countdown then math.ceil(pad.countdown) else nil)
	end
end

local function launch(pad: Pad)
	if pad.launching or #pad.members == 0 then
		return
	end
	pad.launching = true
	refresh(pad)
	local party = table.clone(pad.members)
	local seed = Random.new():NextInteger(1, 2147483646)
	for _, player in party do
		player:SetAttribute("Pad", nil)
		player:SetAttribute("PadCount", nil)
		player:SetAttribute("PadTime", nil)
	end
	local ok = if onLaunch then onLaunch(party, seed) else false
	if not ok then
		for _, player in party do
			notify:FireClient(player, {
				title = "The climb could not start",
				line = "Step off the pad and try again.",
				color = Color3.fromHex("e0a18b"),
				kind = "banner",
			})
		end
	end
	pad.members = {}
	pad.countdown = nil
	task.delay(3, function()
		pad.launching = false
		refresh(pad)
	end)
end

local function tick(dt: number)
	for _, pad in pads do
		if pad.launching then
			continue
		end
		-- Who is standing on it now.
		local still = {}
		for _, member in pad.members do
			if member.Parent and onPad(pad, member) then
				table.insert(still, member)
			else
				member:SetAttribute("Pad", nil)
				member:SetAttribute("PadCount", nil)
				member:SetAttribute("PadTime", nil)
			end
		end
		pad.members = still
		for _, player in Players:GetPlayers() do
			if not table.find(pad.members, player) and not player:GetAttribute("InRun") and onPad(pad, player) then
				local elsewhere = player:GetAttribute("Pad")
				if elsewhere == nil or elsewhere == pad.index then
					if #pad.members < Config.MAX_PARTY then
						table.insert(pad.members, player)
					elseif not player:GetAttribute("PadFullWarned") then
						player:SetAttribute("PadFullWarned", true)
						notify:FireClient(player, {
							title = "This pad is full",
							line = "Four climb together at most. Try the other pad.",
							color = Color3.fromHex("e0a18b"),
							kind = "small",
						})
						task.delay(5, function()
							player:SetAttribute("PadFullWarned", nil)
						end)
					end
				end
			end
		end
		if #pad.members == 0 then
			pad.countdown = nil
		elseif not pad.countdown then
			pad.countdown = Config.QUEUE_SECONDS
		else
			pad.countdown -= dt
			if pad.countdown <= 0 then
				launch(pad)
				continue
			end
		end
		refresh(pad)
	end
end

-- Puts a climber back in the Hearth (Studio test runs only).
function Lobby.returnPlayer(player: Player)
	if not player.Parent then
		return
	end
	task.spawn(function()
		-- LoadCharacterAsync is the current API; older Studio builds only
		-- have LoadCharacter.
		local ok = pcall(function()
			player:LoadCharacterAsync()
		end)
		if not ok and player.Parent then
			(player :: any):LoadCharacter()
		end
	end)
end

function Lobby.start(launcher: (players: { Player }, seed: number) -> boolean)
	onLaunch = launcher
	hub = buildHub()
	local model = hub :: Model
	table.insert(pads, buildPad(model, 1, Vector3.new(-28, 0, -26)))
	table.insert(pads, buildPad(model, 2, Vector3.new(28, 0, -26)))
	Net.event("Lobby").OnServerEvent:Connect(function(player, action)
		if action ~= "start" then
			return
		end
		for _, pad in pads do
			if table.find(pad.members, player) then
				launch(pad)
			end
		end
	end)
	local acc = 0
	RunService.Heartbeat:Connect(function(dt)
		acc += dt
		if acc >= 0.25 then
			tick(acc)
			acc = 0
		end
	end)
end

-- The launcher a published Hearth uses: teleport the party to a reserved climb.
function Lobby.teleportLauncher(players: { Player }, seed: number): boolean
	return Teleport.toNewRun(players, seed)
end

return Lobby
