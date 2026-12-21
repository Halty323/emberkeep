--!strict
-- The Hearth: the lobby where climbers gather (Hearth builds the
-- courtyard and its stations). Step on a pad with friends (or alone): it
-- fills for 15 seconds, or launches at once when someone on it presses
-- Climb now. The Training Yard's pad waits only 5 seconds.

local Lighting = game:GetService("Lighting")
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Calendar = require(Shared.Calendar)
local Climbs = require(Shared.Climbs)
local Config = require(Shared.Config)
local Net = require(Shared.Net)

local Daily = require(Shared.Daily)
local Heat = require(Shared.Heat)
local Leagues = require(Shared.Leagues)
local GuildBanners = require(script.Parent.GuildBanners)
local Happenings = require(script.Parent.Happenings)
local Hearth = require(script.Parent.Hearth)
local Links = require(script.Parent.Links)
local Profiles = require(script.Parent.Profiles)
local RaidFinder = require(script.Parent.RaidFinder)
local Retention = require(script.Parent.Retention)
local Teleport = require(script.Parent.Teleport)

local Lobby = {}

export type LaunchOptions = Teleport.Options

type Pad = {
	index: number,
	mode: string, -- Shared/Climbs.MODES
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

local PAD_RADIUS = 8
local part = Hearth.part
local cylinder = Hearth.cylinder

-- The courtyard's night: what a climb's floor changed, put back (Studio
-- runs climbs in this same server).
local HEARTH_AMBIENT = Color3.new(0.31, 0.33, 0.38)
local function hearthLighting()
	Lighting.Ambient = HEARTH_AMBIENT
	Lighting.OutdoorAmbient = Color3.new(0.23, 0.25, 0.29)
	local atmosphere = Lighting:FindFirstChildOfClass("Atmosphere")
	if atmosphere then
		atmosphere.Color = Color3.new(0.106, 0.133, 0.169)
	end
end

local function buildPad(model: Model, index: number, at: Vector3, mode: string): Pad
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
	return { index = index, mode = mode, part = base, label = label, members = {}, countdown = nil, launching = false }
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

-- Takes a player off whatever pad they stand on.
local function leavePads(player: Player)
	for _, pad in pads do
		local at = table.find(pad.members, player)
		if at then
			table.remove(pad.members, at)
		end
	end
	player:SetAttribute("Pad", nil)
	player:SetAttribute("PadCount", nil)
	player:SetAttribute("PadTime", nil)
end

-- Starts a climb for these players: a pad's, or a party's from anywhere in
-- the Hearth. A raid starts from the wing its party still needs; `found`
-- is the Raid Finder's group, whose other members come from other Hearths.
-- Returns false if it could not start.
function Lobby.launch(players: { Player }, mode: string, heat: number, found: RaidFinder.Found?): boolean
	local runs = {}
	for _, player in players do
		leavePads(player)
		-- Not onto another pad while the teleport is on its way.
		player:SetAttribute("Launching", true)
		task.delay(6, function()
			player:SetAttribute("Launching", nil)
		end)
		table.insert(runs, (player:GetAttribute("Runs") :: number?) or 0)
	end
	local gentle = Climbs.gentle(runs, mode, heat)
	local start = Calendar.launch(mode, os.time(), gentle)
	local raid = Climbs.mode(mode).raid
	local wing = if found then found.wing elseif raid then Profiles.raidWing(players, raid) else nil
	local seed = start.seed or Random.new():NextInteger(1, 2147483646)
	local ok = if onLaunch
		then onLaunch(players, seed, {
			heat = heat,
			daily = mode == "daily",
			mode = mode,
			gentle = gentle,
			twists = start.twists,
			floor = wing,
			server = if found then found.id else nil,
			party = if found then found.members else nil,
		})
		else false
	if not ok then
		for _, player in players do
			player:SetAttribute("Launching", nil)
			notify:FireClient(player, {
				title = "The climb could not start",
				line = "Try again in a moment.",
				color = Color3.fromHex("e0a18b"),
				kind = "banner",
			})
		end
	end
	return ok
end

local function launch(pad: Pad)
	if pad.launching or #pad.members == 0 then
		return
	end
	pad.launching = true
	refresh(pad)
	Lobby.launch(table.clone(pad.members), pad.mode, padHeat(pad))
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
			if
				not table.find(pad.members, player)
				and not player:GetAttribute("InRun")
				and not player:GetAttribute("Launching")
				and onPad(pad, player)
			then
				local elsewhere = player:GetAttribute("Pad")
				local level = (player:GetAttribute("Level") :: number?) or 1
				local need = Climbs.requiredLevel(pad.mode)
				if level < need then
					if not player:GetAttribute("PadFullWarned") then
						player:SetAttribute("PadFullWarned", true)
						notify:FireClient(player, {
							title = `The {Climbs.mode(pad.mode).name} opens at level {need}`,
							line = "Climb from the other pads first. Every climb pays XP, win or lose.",
							color = Climbs.mode(pad.mode).color,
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
							line = "Four climb together at most. Try another pad.",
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
			pad.countdown = Climbs.mode(pad.mode).queue or Config.QUEUE_SECONDS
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
			twists = saved.twists,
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
	hearthLighting()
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

-- The obelisk in the Hall of Records turns between three boards: the daily
-- climb's and the Gauntlet's, league by league, and the season's heat.
local BOARD_SECONDS = 12
local function buildBoard(board: BasePart)
	local gui = Instance.new("SurfaceGui")
	gui.Face = Enum.NormalId.Front
	gui.CanvasSize = Vector2.new(330, 420)
	gui.LightInfluence = 0
	gui.Parent = board
	local text = Instance.new("TextLabel")
	text.Size = UDim2.fromScale(1, 1)
	text.BackgroundTransparency = 1
	text.Font = Enum.Font.FredokaOne
	text.TextColor3 = Color3.fromHex("ffe1b0")
	text.TextSize = 18
	text.TextWrapped = true
	text.TextYAlignment = Enum.TextYAlignment.Top
	text.Text = "HALL OF RECORDS"
	text.Parent = gui
	local pages: { { which: string, league: Leagues.League? } } = {}
	for _, which in { "daily", "gauntlet" } do
		for _, league in Leagues.list do
			table.insert(pages, { which = which, league = league })
		end
	end
	table.insert(pages, { which = "heat" })
	local function draw(page): boolean
		local now = os.time()
		local rows = Retention.board(page.which, if page.league then page.league.id else "", now)
		if #rows == 0 and page.league and page.league.from > 1 then
			return false -- an empty upper league: turn past it
		end
		local lines = {}
		if page.which == "daily" then
			lines = { "TODAY'S CLIMB", string.upper(Daily.label(Daily.dayOf(now))) }
		elseif page.which == "gauntlet" then
			lines = { "THE WEEKLY GAUNTLET", `ends in {Daily.countdown(Daily.untilNextWeek(now))}` }
		else
			lines = { "HIGHEST HEAT", string.upper(Calendar.season(now).def.name) }
		end
		table.insert(lines, if page.league then `{page.league.name}, {page.league.line}` else "Every league together")
		table.insert(lines, "")
		for i, row in rows do
			table.insert(lines, `{i}. {row.name}  ·  {row.score}`)
		end
		if #rows == 0 then
			table.insert(lines, "Nobody yet. Be the first.")
		end
		text.Text = table.concat(lines, "\n")
		return true
	end
	task.spawn(function()
		while board.Parent do
			for _, page in pages do
				if draw(page) then
					task.wait(BOARD_SECONDS)
				end
			end
		end
	end)
end

-- The Quick Join board by the gate: parties anyone may join, everywhere.
local function buildQuickJoin(face: BasePart)
	local gui = Instance.new("SurfaceGui")
	gui.Face = Enum.NormalId.Front
	gui.CanvasSize = Vector2.new(420, 260)
	gui.LightInfluence = 0
	gui.Parent = face
	local text = Instance.new("TextLabel")
	text.Size = UDim2.fromScale(1, 1)
	text.BackgroundTransparency = 1
	text.Font = Enum.Font.FredokaOne
	text.TextColor3 = Color3.fromHex("ffe1b0")
	text.TextSize = 24
	text.TextWrapped = true
	text.Text = "QUICK JOIN"
	text.Parent = gui
	task.spawn(function()
		while face.Parent do
			local rows = Links.openParties()
			local lines = { "QUICK JOIN", "" }
			for i = 1, math.min(4, #rows) do
				local row = rows[i]
				local heat = if row.heat > 0 then ` · heat {row.heat}` else ""
				table.insert(lines, `{row.leader} · {Climbs.mode(row.mode).name}{heat} · {row.count}/{Config.MAX_PARTY}`)
			end
			if #rows == 0 then
				table.insert(lines, "No open parties right now.")
				table.insert(lines, "Open yours and others will find it.")
			elseif #rows > 4 then
				table.insert(lines, `and {#rows - 4} more`)
			end
			text.Text = table.concat(lines, "\n")
			task.wait(20)
		end
	end)
end

function Lobby.start(launcher: (players: { Player }, seed: number, opts: LaunchOptions) -> boolean)
	onLaunch = launcher
	local built = Hearth.build()
	for i, spot in built.pads do
		table.insert(pads, buildPad(built.model, i, spot.at, spot.mode))
	end
	buildBoard(built.board)
	hearthLighting()
	Happenings.start(built)
	GuildBanners.start(built.model, built.halls)
	buildQuickJoin(built.quickJoin)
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
			goToPad(player, if type(kind) == "string" and Climbs.MODES[kind] then kind else "climb")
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
