-- Opens the menu-bar screens outside Roblox, with Lune:
--
--     lune run tests/screens.luau     (from the roblox/ folder)
--
-- The real client modules run against Lune's Roblox instances, which refuse
-- a property that does not exist or has the wrong type. Every tab is built in
-- several states, so a misspelt name or a missing value shows up here rather
-- than on a player's screen. It cannot say whether a screen looks good.

local fs = require("@lune/fs")
local luau = require("@lune/luau")
local process = require("@lune/process")
local roblox = require("@lune/roblox")
local serde = require("@lune/serde")
local task = require("@lune/task")

local Instance = roblox.Instance
local MONDAY = 20808 * 86400 -- 21 December 2026, 00:00 UTC
local clock = MONDAY + 12 * 3600

-- What Lune's instances leave out --------------------------------------------------

local signals: { [any]: { [string]: any } } = {}
local function signalOf(instance: any, name: string)
	signals[instance] = signals[instance] or {}
	local mine = signals[instance]
	if not mine[name] then
		local listeners = {}
		mine[name] = {
			Connect = function(_, fn)
				table.insert(listeners, fn)
				return { Disconnect = function() end }
			end,
			fire = function(...)
				for _, fn in table.clone(listeners) do
					fn(...)
				end
			end,
		}
	end
	return mine[name]
end

for _, entry in
	{
		{ "GuiButton", "Activated" },
		{ "GuiObject", "MouseEnter" },
		{ "GuiObject", "MouseLeave" },
		{ "GuiObject", "InputBegan" },
		{ "GuiObject", "InputChanged" },
		{ "GuiObject", "InputEnded" },
		{ "TextBox", "FocusLost" },
		{ "BindableEvent", "Event" },
		{ "RemoteEvent", "OnClientEvent" },
	}
do
	roblox.implementProperty(entry[1], entry[2], function(instance)
		return signalOf(instance, entry[2])
	end)
end
roblox.implementMethod("Instance", "GetPropertyChangedSignal", function(instance, name)
	return signalOf(instance, `changed:{name}`)
end)
roblox.implementMethod("Instance", "GetAttributeChangedSignal", function(instance, name)
	return signalOf(instance, `attribute:{name}`)
end)
roblox.implementMethod("Instance", "WaitForChild", function(instance, name)
	return assert(instance:FindFirstChild(name), `{instance.Name} has no {name}`)
end)
roblox.implementMethod("BindableEvent", "Fire", function(event, ...)
	signalOf(event, "Event").fire(...)
end)
local sent: { { event: string, args: { any } } } = {}
roblox.implementMethod("RemoteEvent", "FireServer", function(event, ...)
	table.insert(sent, { event = event.Name, args = { ... } })
end)
roblox.implementMethod("Model", "PivotTo", function() end)
roblox.implementMethod("Model", "GetPivot", function()
	return roblox.CFrame.new()
end)

-- One player's client -----------------------------------------------------------------

local function newClient(attributes: { [string]: any })
	local root = Instance.new("Folder")
	local function folder(name: string, class: string?)
		local f = Instance.new(class or "Folder")
		f.Name = name
		f.Parent = root
		return f
	end
	local storage = folder("ReplicatedStorage")
	local remotes = Instance.new("Folder")
	remotes.Name = "Remotes"
	remotes.Parent = storage
	for name in string.gmatch(string.match(fs.readFile("src/shared/Net.luau"), "Net%.NAMES = (%b{})"), '"(%a+)"') do
		local event = Instance.new("RemoteEvent")
		event.Name = name
		event.Parent = remotes
	end
	local runState = Instance.new("Folder")
	runState.Name = "RunState"
	runState.Parent = storage
	local you = folder("Ash")
	local gui = Instance.new("Folder")
	gui.Name = "PlayerGui"
	gui.Parent = you
	for key, value in attributes do
		you:SetAttribute(key, value)
	end
	-- Folders do not have a player's fields, so the player is a thin cover.
	local player = setmetatable({ UserId = 1, DisplayName = "Ash", Name = "Ash" }, {
		__index = function(_, key)
			local value = (you :: any)[key]
			if type(value) == "function" then
				return function(_, ...)
					return value(you, ...)
				end
			end
			return value
		end,
	})
	local world = Instance.new("DataModel"):GetService("Workspace")
	local camera: any = world.CurrentCamera
	camera.ViewportSize = roblox.Vector2.new(1280, 720)

	local quiet = setmetatable({}, {
		__index = function()
			return function() end
		end,
	})
	local services
	services = {
		Players = {
			LocalPlayer = player,
			GetPlayers = function()
				return { player }
			end,
			PlayerAdded = signalOf(root, "added"),
			PlayerRemoving = signalOf(root, "removing"),
		},
		ReplicatedStorage = setmetatable({}, {
			__index = function(_, key)
				if key == "WaitForChild" then
					return function(_, name)
						return if name == "Shared" then services.shared else storage:WaitForChild(name)
					end
				end
				local value = (storage :: any)[key]
				return if type(value) == "function"
					then function(_, ...)
						return value(storage, ...)
					end
					else value
			end,
		}),
		Workspace = world,
		Lighting = folder("Lighting"),
		CollectionService = quiet,
		RunService = {
			IsServer = function()
				return false
			end,
			IsStudio = function()
				return false
			end,
			RenderStepped = signalOf(root, "rendered"),
			Heartbeat = signalOf(root, "beat"),
		},
		HttpService = {
			JSONDecode = function(_, text)
				return serde.decode("json", text)
			end,
		},
		ContextActionService = quiet,
		SoundService = quiet,
		UserInputService = { TouchEnabled = false },
		-- What the Roblox app offers around the game.
		ExperienceNotificationService = {
			CanPromptOptInAsync = function()
				return true
			end,
			PromptOptIn = function() end,
		},
		SocialService = {
			GetUpcomingExperienceEventsAsync = function()
				local day = { Year = 2026, Month = 12, Day = 24, Hour = 18, Minute = 0, Second = 0 }
				return { { Id = "1", Title = "Midwinter climb", StartTime = day, HasStarted = false } }
			end,
			PromptRsvpToEventAsync = function()
				return "Going"
			end,
		},
	}

	-- Modules, found on disk by where a script looks for them.
	local loaded = {}
	local function module(path: string, parent: any)
		return { path = path, Parent = parent }
	end
	local function scripts(at: string)
		local out = {}
		for _, entry in fs.readDir(at) do
			local name = string.match(entry, "^(%w+)%.luau$")
			if name then
				out[name] = module(`{at}/{entry}`, out)
			end
		end
		return out
	end
	local shared = scripts("src/shared")
	local client = scripts("src/client")
	client.Panels = scripts("src/client/Panels")
	client.Panels.Parent = client
	services.shared = shared
	local server = scripts("src/server")
	server.Run = scripts("src/server/Run")
	server.Run.Parent = server
	loaded[client.Sounds] = quiet
	local now = 0
	local function load(m)
		if loaded[m] == nil then
			local environment: any = table.clone(roblox :: any)
			for key, value in
				{
					script = m,
					require = load,
					task = task,
					game = {
						GetService = function(_, name)
							return assert(services[name], `no stand-in for {name}`)
						end,
					},
					os = setmetatable({
						time = function(t)
							return if t then os.time(t) else clock
						end,
						clock = function()
							now += 0.5 -- so that asks and caches move on
							return now
						end,
					}, { __index = os }),
				}
			do
				environment[key] = value
			end
			local chunk = luau.load(fs.readFile(m.path), { debugName = m.path, environment = environment })
			loaded[m] = chunk()
		end
		return loaded[m]
	end

	local self = { player = you, storage = storage, gui = gui, workspace = world }
	function self.shared(name: string)
		return load(assert(shared[name], name))
	end
	function self.module(name: string)
		return load(client[name] or client.Panels[name])
	end
	function self.server(name: string)
		return load(assert(server[name], name))
	end
	function self.receive(remote: string, message: any)
		signalOf(remotes:FindFirstChild(remote), "OnClientEvent").fire(message)
	end
	-- Every line of text on the open screen.
	function self.text(): string
		local lines = {}
		for _, item in gui:GetDescendants() do
			if item:IsA("TextLabel") or item:IsA("TextButton") then
				table.insert(lines, item.Text)
			end
		end
		return table.concat(lines, "\n")
	end
	function self.press(label: string)
		for _, item in gui:GetDescendants() do
			if item:IsA("TextButton") and string.lower(item.Text) == string.lower(label) then
				signalOf(item, "Activated").fire()
				return
			end
		end
		error(`no button "{label}" on:\n{self.text()}`)
	end
	return self
end

-- What the server would send a player.
local function stateOf(client, changes: { [string]: any }?)
	local s = {
		op = "state",
		today = clock // 86400,
		level = client.player:GetAttribute("Level"),
		streak = 3,
		candleReady = true,
		boxesOpened = 2,
		boxReady = false,
		firstLight = true,
		boostDays = 0,
		daily = {},
		weekly = {},
		freeReroll = true,
		embers = 500,
		glimmers = 0,
		heatUnlocked = 0,
		dailyBest = 0,
		dailyScored = false,
		gauntlet = { week = 0, floors = 0, best = 0, runs = 0 },
		season = client.shared("Season").clean(nil, 1),
		holiday = client.shared("Holidays").clean(nil, ""),
		community = { week = 0, amount = 0, paid = false },
		owned = {},
		journey = {},
	}
	for key, value in changes or {} do
		s[key] = value
	end
	return s
end

-- Tests -----------------------------------------------------------------------------------

local passed, failures = 0, {}
local function test(name: string, fn: () -> ())
	clock = MONDAY + 12 * 3600
	table.clear(sent)
	local ok, err = pcall(fn)
	if ok then
		passed += 1
	else
		table.insert(failures, { name = name, err = tostring(err) })
	end
end

local function has(client, text: string)
	if not string.find(client.text(), text, 1, true) then
		error(`"{text}" is not on:\n{client.text()}`, 2)
	end
end
local function lacks(client, text: string)
	if string.find(client.text(), text, 1, true) then
		error(`"{text}" should not be on:\n{client.text()}`, 2)
	end
end

local function open(attributes: { [string]: any }?)
	local client = newClient(attributes or { Level = 12, Embers = 500, Runs = 9 })
	client.module("Panel").start()
	client.module("MetaState").start()
	client.module("EventsPanel").start()
	return client
end

local function wasSent(event: string, op: string): boolean
	for _, s in sent do
		if s.event == event and (s.args[1] == op or (type(s.args[1]) == "table" and s.args[1].op == op)) then
			return true
		end
	end
	return false
end

test("Every tab opens before the server has sent anything", function()
	local client = open()
	local Events, Panel = client.module("EventsPanel"), client.module("Panel")
	for tab = 1, 5 do
		Events.open(tab)
		Panel.close()
	end
end)

test("Now: the holiday, the week's twist and Kindling's countdown", function()
	local client = open()
	client.receive("Meta", stateOf(client))
	client.module("EventsPanel").open()
	has(client, "Weekend Kindling")
	has(client, "It begins in")
	has(client, "The Weekly Twist: ")
	has(client, "MIDWINTER")
	lacks(client, "Next holiday")
	clock = MONDAY + 5 * 86400 -- Saturday
	client.module("Panel").refresh()
	has(client, "On now, for 2d")
	clock = MONDAY + 40 * 86400
	client.module("Panel").refresh()
	has(client, "Next holiday: Spring Thaw")
end)

test("Now follows the owner's record and the community goal", function()
	local client = open()
	client.receive("Meta", stateOf(client))
	client.module("EventsPanel").open()
	client.storage:SetAttribute(
		"LiveOps",
		serde.encode("json", { kindling = "on", twist = "none", news = "Hello <all>", newsUntil = clock + 60 })
	)
	signalOf(client.storage, "attribute:LiveOps").fire()
	client.module("Panel").refresh()
	has(client, "On now")
	has(client, "Hello <all>")
	lacks(client, "The Weekly Twist")
	lacks(client, "This week, together")
	local Daily = client.shared("Daily")
	client.storage:SetAttribute("GoalWeek", Daily.weekOf(Daily.dayOf(clock)))
	client.storage:SetAttribute("GoalNeed", 4000)
	client.storage:SetAttribute("GoalTotal", 1234)
	client.module("Panel").refresh()
	has(client, "This week, together")
	has(client, "1,234 of 4,000")
end)

test("A reminder is offered only where reminders go out", function()
	local client = open()
	client.module("EventsPanel").open(1)
	task.wait()
	lacks(client, "Remind me")
	has(client, "Midwinter climb")
	client = open()
	client.storage:SetAttribute("Reminders", true)
	client.module("EventsPanel").open(1)
	task.wait()
	has(client, "Remind me")
	client.press("Remind me")
	lacks(client, "Remind me")
end)

test("The Lantern Pass: a dot, the tiers to collect, and the button", function()
	local client = open()
	local s = stateOf(client)
	client.receive("Meta", s)
	local Meta = client.module("MetaState")
	assert(not Meta.waiting().events, "nothing waits")
	s.season.light = 1240
	s.season.claimed = 3
	s.season.quests.s_foes = 700
	client.receive("Meta", s)
	assert(Meta.waiting().events, "nine tiers wait")
	client.module("EventsPanel").open()
	has(client, "Season 1: The Long Night")
	has(client, "Tier 12")
	has(client, "700 / 1500")
	client.press("Collect 9 tiers")
	task.wait(1)
	assert(wasSent("Meta", "pass"), "asked the server")
	-- Past the last tier.
	s.season.light, s.season.claimed = 5600, 56
	client.receive("Meta", s)
	client.module("Panel").refresh()
	has(client, "Nothing to collect")
end)

test("The Gauntlet: closed below its level, then the chest and the pad", function()
	local client = open({ Level = 4 })
	client.receive("Meta", stateOf(client))
	client.module("EventsPanel").open(3)
	has(client, "opens at level 10")
	client = open()
	local week = client.shared("Calendar").gauntlet(clock).week
	client.receive("Meta", stateOf(client, { gauntlet = { week = week, floors = 2, best = 2140, runs = 3 } }))
	client.module("EventsPanel").open(3)
	has(client, "in 3 climbs")
	has(client, "Paid")
	client.press("Go to the Gauntlet pad")
	assert(wasSent("Lobby", "go"), "carried to the pad")
end)

test("Boards: your own league first, then any other", function()
	local client = open({ Level = 35 })
	client.receive("Meta", stateOf(client))
	client.module("EventsPanel").open(4)
	has(client, "This is yours")
	has(client, "Reading the board")
	task.wait(1)
	assert(wasSent("Meta", "board"), "asked for it")
	local rows = { { userId = 9, name = "Bryn", score = "Won in 9:12" }, { userId = 1, name = "Ash", score = "Floor 3" } }
	client.receive("Meta", { op = "board", which = "daily", league = "lantern", day = clock // 86400, rows = rows })
	client.module("Panel").refresh()
	has(client, "1.  Bryn")
	client.press("Wick League")
	lacks(client, "1.  Bryn")
	client.press("Highest heat")
	lacks(client, "League")
	client.press("Gauntlet") -- the board's button or the tab: both must work
end)

test("A holiday: its shop takes its own tokens, and only while it is on", function()
	local client = open({ Level = 12, Tokens = 150, Embers = 0 })
	local Holidays = client.shared("Holidays")
	local record = Holidays.clean({ run = "midwinter:2026", tokens = 150 }, "")
	client.receive("Meta", stateOf(client, { holiday = record }))
	client.module("EventsPanel").open(5)
	has(client, "150 Snowdrops")
	client.press("100 Snowdrops")
	assert(wasSent("Satchel", "buy"), "bought")
	client.module("Panel").close()
	clock = MONDAY + 30 * 86400
	client.module("EventsPanel").open(5)
	has(client, "Next holiday")
end)

test("The Climb screen: twists, the Gauntlet and fifteen heats", function()
	local client = open({ Level = 30, Runs = 9, HeatUnlocked = 15, HeatChoice = 15 })
	client.receive("Meta", stateOf(client, { heatUnlocked = 15 }))
	client.module("ClimbPanel").open()
	has(client, "Midwinter")
	has(client, "Go to the Gauntlet pad")
	has(client, "Heat 15")
	client = open({ Level = 1, Runs = 0 })
	client.receive("Meta", stateOf(client))
	client.module("ClimbPanel").open()
	has(client, "gentle")
	has(client, "opens at level 10")
end)

test("The other screens open", function()
	local client = open({ Level = 40, Embers = 900, Marks = 80, Runs = 9 })
	local Quests = client.shared("Quests")
	local ctx = { heatUnlocked = 0 }
	client.receive("Meta", stateOf(client, { daily = Quests.dailyFor(1, 1, ctx), weekly = Quests.weeklyFor(1, 1, ctx) }))
	local Panel = client.module("Panel")
	for name, tabs in { QuestsPanel = 4, ShopPanel = 2, FriendsPanel = 3 } do
		for tab = 1, tabs do
			client.module(name).open(tab)
			assert(Panel.isOpen(), name)
			Panel.close()
		end
	end
end)

-- The courtyard is built from parts in code too.
test("The Hearth stands, and each holiday dresses it", function()
	local client = open()
	local built = client.server("Hearth").build()
	assert(built, "built")
	local Calendar, Festival = client.shared("Calendar"), client.server("Festival")
	local function festival()
		return client.workspace:FindFirstChild("Festival")
	end
	for _, id in { "midwinter", "thaw" } do
		Calendar.live.holiday = id
		Festival.refresh()
		assert(festival(), id)
		local opens = false
		for _, item in festival():GetDescendants() do
			opens = opens or (item:IsA("ProximityPrompt") and item:GetAttribute("Opens") == "events")
		end
		assert(opens, "its tree opens the Events screen")
	end
	Calendar.live.holiday = "none"
	Festival.refresh()
	assert(not festival(), "taken down")
end)

for _, failure in failures do
	print(`FAIL {failure.name}\n     {failure.err}`)
end
print(`{passed} passed, {#failures} failed`)
process.exit(if #failures == 0 then 0 else 1)
