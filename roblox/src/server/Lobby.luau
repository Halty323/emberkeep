--!strict
-- The Hearth: the lobby where climbers gather. The animated hearth room of
-- the Godot title screen becomes a warm hub with queue pads. Step on a pad
-- with friends (or alone): it fills for 15 seconds, or launches at once when
-- someone on it presses Climb now.

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Climbs = require(Shared.Climbs)
local Config = require(Shared.Config)
local Net = require(Shared.Net)

local Decor = require(script.Parent.Run.Decor)
local Floors = require(Shared.Floors)
local Daily = require(Shared.Daily)
local Heat = require(Shared.Heat)
local Quests = require(Shared.Quests)
local Rng = require(Shared.Rng)
local Profiles = require(script.Parent.Profiles)
local Retention = require(script.Parent.Retention)
local Teleport = require(script.Parent.Teleport)

local Lobby = {}

export type LaunchOptions = Teleport.Options

type Pad = {
	index: number,
	mode: string, -- climb, quick or daily
	daily: boolean,
	part: BasePart,
	label: TextLabel,
	members: { Player },
	countdown: number?,
	launching: boolean,
}

local pads: { Pad } = {}
local resume: (Player) -> ()
local notify = Net.event("Notify")
local onLaunch: ((players: { Player }, seed: number, opts: LaunchOptions) -> boolean)? = nil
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

local function buildPad(model: Model, index: number, at: Vector3, mode: string): Pad
	local daily = mode == "daily"
	local base =
		cylinder(model, "QueuePad", PAD_RADIUS * 2, 0.6, at + Vector3.new(0, 0.3, 0), Color3.fromHex("3a2a1e"), Enum.Material.Slate)
	local glow = Climbs.mode(mode).color
	local ring = cylinder(model, "PadRing", PAD_RADIUS * 2 + 1, 0.3, at + Vector3.new(0, 0.2, 0), glow, Enum.Material.Neon)
	ring.CanCollide = false
	local light = Instance.new("PointLight")
	light.Color = glow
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
	return { index = index, mode = mode, daily = daily, part = base, label = label, members = {}, countdown = nil, launching = false }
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

-- The heat a pad's party would climb at.
local function padHeat(pad: Pad): number
	if not Climbs.mode(pad.mode).heat then
		return 0
	end
	local choices = {}
	for _, member in pad.members do
		local level = (member:GetAttribute("Level") :: number?) or 1
		table.insert(choices, if level >= Heat.LEVEL then (member:GetAttribute("HeatChoice") :: number?) or 0 else 0)
	end
	return Heat.forParty(choices)
end

local function refresh(pad: Pad)
	local count = #pad.members
	local name = string.upper(Climbs.mode(pad.mode).name)
	local heat = padHeat(pad)
	local suffix = if heat > 0 then ` · HEAT {heat}` else ""
	if pad.launching then
		pad.label.Text = "CLIMBING..."
	elseif pad.countdown then
		pad.label.Text = `{name} {count}/{Config.MAX_PARTY}{suffix}\nstarts in {math.ceil(pad.countdown)}`
	else
		pad.label.Text = `{name}{suffix}\n{count}/{Config.MAX_PARTY}`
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
	local heat = padHeat(pad)
	local seed = if pad.daily then Daily.seedOf(Daily.dayOf(os.time())) else Random.new():NextInteger(1, 2147483646)
	for _, player in party do
		player:SetAttribute("Pad", nil)
		player:SetAttribute("PadCount", nil)
		player:SetAttribute("PadTime", nil)
	end
	local runs = {}
	for _, player in party do
		table.insert(runs, (player:GetAttribute("Runs") :: number?) or 0)
	end
	local gentle = Climbs.gentle(runs, pad.mode, heat)
	local ok = if onLaunch then onLaunch(party, seed, { heat = heat, daily = pad.daily, mode = pad.mode, gentle = gentle }) else false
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
				local level = (player:GetAttribute("Level") :: number?) or 1
				if pad.daily and level < Quests.DAILY_LEVEL then
					if not player:GetAttribute("PadFullWarned") then
						player:SetAttribute("PadFullWarned", true)
						notify:FireClient(player, {
							title = "The daily climb opens at level 3",
							line = "Climb from the other pads first. Every climb pays XP, win or lose.",
							color = Color3.fromHex("9fd3ff"),
							kind = "small",
						})
						task.delay(5, function()
							player:SetAttribute("PadFullWarned", nil)
						end)
					end
				elseif elsewhere == nil or elsewhere == pad.index then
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

-- The menu bar's Climb button: carries a player onto the pad with the most
-- room, so nobody has to walk to start a climb.
local function goToPad(player: Player, mode: string)
	if player:GetAttribute("InRun") or player:GetAttribute("Pad") ~= nil then
		return
	end
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
	if not root then
		return
	end
	local best: Pad? = nil
	for _, pad in pads do
		if pad.mode == mode and not pad.launching and #pad.members < Config.MAX_PARTY then
			if not best or #pad.members < #best.members then
				best = pad
			end
		end
	end
	if not best then
		notify:FireClient(player, {
			title = "Every pad is full",
			line = "A pad frees up as soon as its party leaves.",
			color = Color3.fromHex("e0a18b"),
			kind = "small",
		})
		return
	end
	local spot = best.part.Position + Vector3.new(math.random(-3, 3), 4, math.random(-3, 3))
	root.CFrame = CFrame.new(spot) * root.CFrame.Rotation
end

-- Picks a saved solo climb back up (Shared/Climbs): a party of one, on the
-- floor it was saved at. The climb server checks the save again.
local resuming: { [Player]: boolean } = {}
function resume(player: Player)
	if resuming[player] or player:GetAttribute("InRun") or player:GetAttribute("Pad") ~= nil then
		return
	end
	local data = Profiles.get(player, 5)
	local saved = data and data.resume
	local ok, why = Climbs.canResume(saved, os.time())
	if not ok or not saved then
		notify:FireClient(player, {
			title = "That climb can't be picked up",
			line = why or "",
			color = Color3.fromHex("e0a18b"),
			kind = "small",
		})
		return
	end
	resuming[player] = true
	local started = if onLaunch
		then onLaunch({ player }, saved.seed, {
			heat = saved.heat,
			daily = false,
			mode = saved.mode,
			gentle = saved.gentle,
			resume = true,
			floor = saved.floor,
		})
		else false
	if not started then
		notify:FireClient(player, {
			title = "The climb could not start",
			line = "Try again in a moment.",
			color = Color3.fromHex("e0a18b"),
			kind = "small",
		})
	end
	task.delay(3, function()
		resuming[player] = nil
	end)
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

-- Today's daily climb board, on the wall behind the daily pad.
local function buildBoard(model: Model)
	local board = part(
		model,
		"DailyBoard",
		Vector3.new(26, 16, 1),
		CFrame.lookAt(Vector3.new(0, 11, -69), Vector3.new(0, 11, 0)),
		Color3.fromHex("3f2c1e"),
		Enum.Material.Wood
	)
	local gui = Instance.new("SurfaceGui")
	gui.Face = Enum.NormalId.Front
	gui.CanvasSize = Vector2.new(520, 320)
	gui.LightInfluence = 0
	gui.Parent = board
	local text = Instance.new("TextLabel")
	text.Size = UDim2.fromScale(1, 1)
	text.BackgroundTransparency = 1
	text.Font = Enum.Font.FredokaOne
	text.TextColor3 = Color3.fromHex("ffe1b0")
	text.TextSize = 20
	text.TextYAlignment = Enum.TextYAlignment.Top
	text.Text = "TODAY'S CLIMB"
	text.Parent = gui
	task.spawn(function()
		while board.Parent do
			local day = Daily.dayOf(os.time())
			local rows = Retention.board(Daily.seedOf(day))
			local lines = { `TODAY'S CLIMB · {string.upper(Daily.label(day))}`, "Everyone climbs the same tower today.", "" }
			for i, row in rows do
				table.insert(lines, `{i}. {row.name}  ·  {row.score}`)
			end
			if #rows == 0 then
				table.insert(lines, "Nobody has climbed it yet. Be the first.")
			end
			text.Text = table.concat(lines, "\n")
			task.wait(60)
		end
	end)
end

function Lobby.start(launcher: (players: { Player }, seed: number, opts: LaunchOptions) -> boolean)
	onLaunch = launcher
	hub = buildHub()
	local model = hub :: Model
	table.insert(pads, buildPad(model, 1, Vector3.new(-28, 0, -26), "climb"))
	table.insert(pads, buildPad(model, 2, Vector3.new(28, 0, -26), "climb"))
	table.insert(pads, buildPad(model, 3, Vector3.new(0, 0, -42), "daily"))
	table.insert(pads, buildPad(model, 4, Vector3.new(-52, 0, 4), "quick"))
	buildBoard(model)
	Net.event("Heat").OnServerEvent:Connect(function(player, level)
		if type(level) ~= "number" or level ~= level then
			return
		end
		local unlocked = (player:GetAttribute("HeatUnlocked") :: number?) or 0
		if ((player:GetAttribute("Level") :: number?) or 1) < Heat.LEVEL then
			unlocked = 0
		end
		player:SetAttribute("HeatChoice", math.clamp(math.floor(level), 0, unlocked))
	end)
	Net.event("Lobby").OnServerEvent:Connect(function(player, action, kind)
		if action == "go" then
			goToPad(player, if kind == "daily" or kind == "quick" then kind else "climb")
			return
		elseif action == "resume" then
			resume(player)
			return
		end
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
function Lobby.teleportLauncher(players: { Player }, seed: number, opts: LaunchOptions): boolean
	return Teleport.toNewRun(players, seed, opts)
end

return Lobby
