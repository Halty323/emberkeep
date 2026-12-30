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

local Layout = require("./layout")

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
		{ "GuiObject", "SelectionGained" },
		{ "GuiObject", "SelectionLost" },
		{ "TextBox", "FocusLost" },
		{ "BindableEvent", "Event" },
		{ "RemoteEvent", "OnClientEvent" },
		{ "Instance", "DescendantAdded" },
		{ "Instance", "DescendantRemoving" },
		{ "ProximityPrompt", "Triggered" },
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
-- A sound "plays" by being written down.
local heard: { any } = {}
roblox.implementMethod("Sound", "Play", function(sound)
	table.insert(heard, sound)
end)
roblox.implementMethod("Sound", "Stop", function() end)
roblox.implementProperty("Sound", "IsPlaying", function()
	return false
end)
for _, name in { "InputHoldBegin", "InputHoldEnd" } do
	roblox.implementMethod("ProximityPrompt", name, function(prompt)
		table.insert(sent, { event = name, args = { prompt.ActionText } })
	end)
end
roblox.implementMethod("Model", "PivotTo", function() end)
roblox.implementMethod("Model", "GetPivot", function()
	return roblox.CFrame.new()
end)

-- The ground is flat, at nought.
roblox.implementMethod("Workspace", "BulkMoveTo", function(_, parts, places)
	for i, part in parts do
		part.CFrame = places[i]
	end
end)
roblox.implementMethod("Workspace", "Raycast", function(_, from, delta)
	if from.Y >= 0 and from.Y + delta.Y <= 0 then
		return { Position = roblox.Vector3.new(from.X, 0, from.Z), Normal = roblox.Vector3.new(0, 1, 0) }
	end
	return nil
end)

-- Where each piece of the interface lands: tests/layout.luau works it out.
-- Lune knows the names AbsolutePosition and AbsoluteSize but refuses to fill
-- them in, so the modules are loaded reading these names instead.
local rects: { [any]: { x: number, y: number, w: number, h: number } } = {}
roblox.implementProperty("GuiBase2d", "LaidPosition", function(item)
	local r = rects[item]
	return if r then roblox.Vector2.new(r.x, r.y) else roblox.Vector2.zero
end)
roblox.implementProperty("GuiBase2d", "LaidSize", function(item)
	local r = rects[item]
	return if r then roblox.Vector2.new(r.w, r.h) else roblox.Vector2.zero
end)
-- A light shows on the screen at its x and y, z deep.
roblox.implementMethod("Camera", "WorldToViewportPoint", function(_, at)
	return at, at.Z > 0
end)
local function layOut(gui: any, w: number, h: number)
	rects = Layout.compute(gui, w, h)
	return rects
end

-- One player's client -----------------------------------------------------------------

local PRICES = { [101] = 219, [102] = 351, [201] = 599 }
local prompted: { string } = {}
local others: { any } = {} -- the other players here
local studioClient, videoReady = false, false
local arrivedWith: any = nil -- what a teleport brought this player with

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
	local character: any = nil -- not in the world yet
	-- Folders do not have a player's fields, so the player is a thin cover.
	local player = setmetatable({ UserId = 1, DisplayName = "Ash", Name = "Ash" }, {
		__index = function(_, key)
			if key == "Character" then
				return character
			end
			local value = (you :: any)[key]
			if type(value) == "function" then
				return function(_, ...)
					return value(you, ...)
				end
			end
			return value
		end,
	})
	local place: any = Instance.new("DataModel")
	local world, lighting = place:GetService("Workspace"), place:GetService("Lighting")
	Instance.new("Atmosphere").Parent = lighting
	local camera: any = world.CurrentCamera
	camera.ViewportSize = roblox.Vector2.new(1280, 720)

	local quiet = setmetatable({}, {
		__index = function()
			return function() end
		end,
	})
	local steps: { [string]: (number) -> () } = {}
	local services
	services = {
		ProximityPromptService = {
			PromptShown = signalOf(root, "promptShown"),
			PromptHidden = signalOf(root, "promptHidden"),
			PromptButtonHoldBegan = signalOf(root, "holdBegan"),
			PromptButtonHoldEnded = signalOf(root, "holdEnded"),
		},
		TeleportService = {
			GetLocalPlayerTeleportData = function()
				return arrivedWith
			end,
		},
		Players = {
			LocalPlayer = player,
			GetPlayers = function()
				return { player, table.unpack(others) }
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
		Lighting = lighting,
		CollectionService = {
			GetTagged = function(_, tag)
				local out = {}
				for _, item in world:GetDescendants() do
					if item:HasTag(tag) then
						table.insert(out, item)
					end
				end
				return out
			end,
			GetInstanceAddedSignal = function(_, tag)
				return signalOf(root, `tagged:{tag}`)
			end,
			GetInstanceRemovedSignal = function(_, tag)
				return signalOf(root, `untagged:{tag}`)
			end,
		},
		RunService = {
			IsServer = function()
				return false
			end,
			IsStudio = function()
				return studioClient
			end,
			RenderStepped = signalOf(root, "rendered"),
			BindToRenderStep = function(_, name, _, fn)
				steps[name] = fn
			end,
			UnbindFromRenderStep = function(_, name)
				steps[name] = nil
			end,
			Heartbeat = signalOf(root, "beat"),
		},
		HttpService = {
			JSONDecode = function(_, text)
				return serde.decode("json", text)
			end,
		},
		ContextActionService = quiet,
		SoundService = folder("SoundService"),
		Debris = quiet,
		-- A tween is where it is going at once.
		TweenService = {
			Create = function(_, item, _, goal)
				local done = signalOf(root, "tweened")
				return {
					Completed = done,
					Cancel = function() end,
					Play = function()
						for key, value in goal do
							item[key] = value
						end
					end,
				}
			end,
		},
		StarterGui = quiet,
		GuiService = {
			GetGuiInset = function()
				return roblox.Vector2.new(0, 36)
			end,
			GetPropertyChangedSignal = function(_, name)
				return signalOf(root, `guiService:{name}`)
			end,
		},
		TextChatService = {
			FindFirstChildOfClass = function() end,
			WaitForChild = function() end,
		},
		UserInputService = {
			TouchEnabled = false,
			MouseEnabled = true,
			GetMouseLocation = function()
				return roblox.Vector2.new(-1000, -1000)
			end,
			GetFocusedTextBox = function() end,
			InputBegan = signalOf(root, "inputBegan"),
			InputChanged = signalOf(root, "inputChanged"),
			InputEnded = signalOf(root, "inputEnded"),
			TouchEnded = signalOf(root, "touchEnded"),
			TouchPinch = signalOf(root, "touchPinch"),
		},
		-- Roblox's shop, with the prices it gives this player.
		MarketplaceService = {
			GetProductInfoAsync = function(_, id)
				return { PriceInRobux = assert(PRICES[id], "no such product") }
			end,
			GetSubscriptionProductInfoAsync = function()
				return { DisplayPrice = "\u{E002}399", DisplaySubscriptionPeriod = "month" }
			end,
			PromptProductPurchase = function(_, _, id)
				table.insert(prompted, `product {id}`)
			end,
			PromptGamePassPurchase = function(_, _, id)
				table.insert(prompted, `pass {id}`)
			end,
			PromptSubscriptionPurchase = function(_, _, id)
				table.insert(prompted, `subscription {id}`)
			end,
			PromptVIPServerPurchase = function()
				table.insert(prompted, "private server")
			end,
			PromptRobloxSubscriptionPurchase = function()
				table.insert(prompted, "plus")
			end,
		},
		AdService = {
			GetAdAvailabilityNowAsync = function()
				local result = roblox.Enum.AdAvailabilityResult
				return { AdAvailabilityResult = if videoReady then result.IsAvailable else result.NoFill }
			end,
		},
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
	-- What the screens play is written down by name, and has to exist.
	local cues: { string } = {}
	local sounds
	loaded[client.Sounds] = {
		play = function(name)
			assert(sounds.has(name), `no sound called {name}`)
			table.insert(cues, name)
		end,
		at = function(name)
			assert(sounds.has(name), `no sound called {name}`)
			table.insert(cues, name)
		end,
	}
	loaded[client.SpellFx] = quiet
	loaded[client.CameraController] = quiet
	loaded[client.Controls] = quiet
	local now = 0
	local function load(m)
		if loaded[m] == nil then
			local environment: any = table.clone(roblox :: any)
			for key, value in
				{
					script = m,
					require = load,
					task = task,
					RaycastParams = {
						new = function()
							return {}
						end,
					},
					TweenInfo = {
						new = function()
							return {}
						end,
					},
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
			local text = string.gsub(string.gsub(fs.readFile(m.path), "%.AbsolutePosition", ".LaidPosition"), "%.AbsoluteSize", ".LaidSize")
			local chunk = luau.load(text, { debugName = m.path, environment = environment })
			loaded[m] = chunk()
		end
		return loaded[m]
	end

	sounds = load(module("src/client/Sounds.luau", client))
	local self = {
		root = root,
		steps = steps,
		player = you,
		storage = storage,
		gui = gui,
		workspace = world,
		cues = cues,
		sounds = sounds,
		lighting = lighting,
	}
	function self.shared(name: string)
		return load(assert(shared[name], name))
	end
	function self.module(name: string)
		return load(client[name] or client.Panels[name])
	end
	function self.server(name: string)
		return load(assert(server[name] or server.Run[name], name))
	end
	-- Puts the player's character somewhere, and lets a moment pass.
	function self.stand(at: any)
		if not character then
			local root_ = { Position = at }
			character = {
				HumanoidRootPart = root_,
				FindFirstChild = function(_, name)
					return if name == "HumanoidRootPart" then root_ else nil
				end,
			}
		end
		character.HumanoidRootPart.Position = at
		signalOf(root, "rendered").fire(0.2)
	end
	-- The server changes something about the climb or the player.
	function self.set(thing: any, name: string, value: any)
		thing:SetAttribute(name, value)
		signalOf(thing, `attribute:{name}`).fire()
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
	table.clear(prompted)
	table.clear(others)
	studioClient, videoReady, arrivedWith = false, false, nil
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
	has(client, "Midwinter")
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
	for name, tabs in { QuestsPanel = 4, ShopPanel = 5, FriendsPanel = 3, SatchelPanel = 4 } do
		for tab = 1, tabs do
			client.module(name).open(tab)
			assert(Panel.isOpen(), name)
			Panel.close()
		end
	end
end)

-- The Robux side of the shop -----------------------------------------------------------------

-- A shop whose products exist on Roblox, on one of its tabs.
local function openShop(tab: number, attributes: { [string]: any }?, state: { [string]: any }?, before: ((any) -> ())?)
	local mine = { Level = 12, Embers = 500, Glimmers = 300, Runs = 9, MayGift = true, MaySubscribe = true }
	for key, value in attributes or {} do
		mine[key] = value
	end
	local client = open(mine)
	local ids = client.shared("AssetIds")
	ids.products = { glimmers_240 = 101, premium_pass = 102, quest_reroll = 103 }
	ids.passes = { founder = 201 }
	client.shared("Config").KEEPER_SUBSCRIPTION = "EXP-1"
	if before then
		before(client)
	end
	client.module("ShopPanel").start()
	client.receive("Meta", stateOf(client, state))
	client.module("ShopPanel").open(tab)
	task.wait() -- the prices arrive
	client.module("Panel").refresh()
	return client
end

local function lastSent(event: string): any
	for i = #sent, 1, -1 do
		if sent[i].event == event then
			return sent[i].args[1]
		end
	end
	return nil
end

test("The Glimmer shop: four for the day, the week's set, and a second tap to buy", function()
	local client = openShop(3, { Glimmers = 5000 })
	local Wardrobe, Cosmetics, Daily = client.shared("Wardrobe"), client.shared("Cosmetics"), client.shared("Daily")
	local offers = Wardrobe.glimmerFor(clock // 86400)
	for _, offer in offers do
		has(client, Cosmetics.byId[offer.id].name)
	end
	local bundle = Wardrobe.bundleFor(Daily.weekOf(clock // 86400))
	has(client, bundle.name)
	local odd = offers[4] -- the only one at its price today
	client.press(`{odd.price} Glimmers`)
	assert(not lastSent("Satchel"), "one tap is not enough")
	client.press("Sure?")
	assert(lastSent("Satchel").where == "glimmer" and lastSent("Satchel").id == odd.id, "two are")
	client.press(`{Wardrobe.bundlePrice(bundle, {})} Glimmers`)
	client.press("Sure?")
	assert(lastSent("Store").op == "bundle" and lastSent("Store").id == bundle.id, "the set")
end)

test("Short of Glimmers: the shop shows the pack that covers it", function()
	local client = openShop(3, { Glimmers = 0 })
	local offers = client.shared("Wardrobe").glimmerFor(clock // 86400)
	client.press(`{offers[1].price} Glimmers`)
	assert(not lastSent("Satchel"), "nothing is asked for")
	has(client, "covers it")
end)

test("Glimmer packs: Roblox's price for this player, or nothing to press", function()
	local client = openShop(4)
	has(client, "\u{E002}219")
	lacks(client, "\u{E002}79")
	client.press("\u{E002}219")
	assert(prompted[1] == "product 101", "Roblox asks")
	lacks(client, "80 Glimmers") -- not made on Roblox yet
end)

test("Support: a subscription with its price and length, and the Founder's Pack in its time", function()
	local client = openShop(5)
	has(client, "\u{E002}399")
	has(client, "every month until you cancel")
	client.press("Subscribe")
	client.press("\u{E002}599")
	assert(prompted[1] == "subscription EXP-1" and prompted[2] == "pass 201", "both ask Roblox")
	lacks(client, "Private Hearth")
	clock = client.shared("Config").FOUNDER_ENDS + 1
	client.module("Panel").refresh()
	lacks(client, "Founder's Pack")
	client = openShop(5, { Keeper = true }, { founder = true, keeper = { last = 1, months = 3 } })
	has(client, "3 months")
	lacks(client, "\u{E002}599")
	client = openShop(5, { MaySubscribe = false })
	lacks(client, "Hearth Keeper")
end)

test("Support: a Private Hearth once private servers are on", function()
	local client = openShop(5, nil, nil, function(client)
		client.shared("Config").PRIVATE_HEARTHS = true
	end)
	client.press("Get a Private Hearth")
	assert(prompted[1] == "private server")
end)

test("Before the products exist, the shop says so and sells nothing", function()
	local client = open({ Level = 12, Embers = 500, Glimmers = 0 })
	client.module("ShopPanel").start()
	client.receive("Meta", stateOf(client))
	for _, tab in { 4, 5 } do
		client.module("ShopPanel").open(tab)
		task.wait()
		client.module("Panel").refresh()
		lacks(client, "\u{E002}")
		lacks(client, "Subscribe")
		has(client, "opens soon")
		client.module("Panel").close()
	end
end)

test("In Studio, what has no id yet is free to try", function()
	studioClient = true
	local client = open({ Level = 12, Embers = 500, Glimmers = 0 })
	client.module("ShopPanel").start()
	client.receive("Meta", stateOf(client))
	client.module("ShopPanel").open(4)
	has(client, "2,800 Glimmers")
	client.press("Free in Studio")
	assert(lastSent("Store").op == "free" and string.find(lastSent("Store").key, "^glimmers_"), "the server gives it")
end)

test("A gift: choose who, then send", function()
	table.insert(others, { UserId = 7, DisplayName = "Bryn", Name = "Bryn", Parent = true })
	local client = openShop(3, { Glimmers = 5000 })
	local offers, Cosmetics = client.shared("Wardrobe").glimmerFor(clock // 86400), client.shared("Cosmetics")
	client.press("Gift")
	has(client, "Bryn")
	local given
	for _, offer in offers do
		if string.find(client.text(), `A gift: {Cosmetics.byId[offer.id].name}`, 1, true) then
			given = offer
		end
	end
	client.press(`Send for {given.price}`)
	client.press("Sure?")
	local ask = lastSent("Store")
	assert(ask.op == "gift" and ask.to == 7 and ask.what == "item" and ask.id == given.id, "sent")
	lacks(client, "Send for")
	client = openShop(3, { Glimmers = 5000, MayGift = false })
	for _, item in client.gui:GetDescendants() do
		assert(not (item:IsA("TextButton") and item.Text == "Gift"), "no gifts where Roblox forbids them")
	end
end)

test("The premium track: what it holds, both ways to pay, and what is owed", function()
	local client = openShop(3, { Glimmers = 500 })
	client.module("Panel").close()
	local Season = client.shared("Season")
	local record = Season.clean({ number = 1, light = 1000, claimed = 10 }, 1)
	client.receive("Meta", stateOf(client, { season = record, glimmers = 500 }))
	client.module("EventsPanel").open(2)
	task.wait()
	client.module("Panel").refresh()
	has(client, client.shared("Cosmetics").byId[Season.defOf(1).premium[2]].name)
	has(client, "\u{E002}351")
	client.press("480 Glimmers")
	client.press("Sure?")
	assert(lastSent("Store").op == "premium", "for Glimmers")
	client.press("\u{E002}351")
	assert(prompted[1] == "product 102", "or for Robux")
	record.premium = true
	client.receive("Meta", stateOf(client, { season = record }))
	client.module("Panel").refresh()
	lacks(client, "\u{E002}351")
	client.press(`Collect {Season.waiting(record)} tiers`)
end)

test("A quest reroll: free, then bought ones, then Embers, or a video", function()
	local client = openShop(3)
	client.module("Panel").close()
	local quests = client.shared("Quests").dailyFor(1, 1, { heatUnlocked = 0 })
	local function show(changes: { [string]: any })
		changes.daily = quests
		client.receive("Meta", stateOf(client, changes))
		client.module("QuestsPanel").open(1)
		task.wait()
		client.module("Panel").refresh()
	end
	show({})
	has(client, "Reroll (free)")
	client.module("Panel").close()
	show({ freeReroll = false, rerollTokens = 2 })
	has(client, "Reroll (2 left)")
	client.module("Panel").close()
	show({ freeReroll = false })
	has(client, "Reroll (60 Embers)")
	lacks(client, "Watch a video")
	client.module("Panel").close()
	client.shared("Config").REWARDED_ADS = true
	videoReady = true
	show({ freeReroll = false })
	client.press("Watch a video for one quest reroll")
	assert(lastSent("Store").op == "ad", "the server shows it")
end)

-- Sound -------------------------------------------------------------------------------------

test("Every sound the code asks for exists, and every file it is in", function()
	local client = open()
	local asked = 0
	local function scan(folder: string)
		for _, entry in fs.readDir(folder) do
			local path = `{folder}/{entry}`
			if fs.isDir(path) then
				scan(path)
			elseif string.find(entry, "%.luau$") then
				local source = fs.readFile(path)
				for _, pattern in { 'Sounds%.play%("([%w_]+)"', 'Sounds%.at%("([%w_]+)"', '[%s,{]s = "([%a_]+)"', 'sound = "([%a_]+)"' } do
					for name in string.gmatch(source, pattern) do
						asked += 1
						assert(client.sounds.has(name), `{path} asks for {name}`)
					end
				end
			end
		end
	end
	scan("src/client")
	scan("src/server")
	assert(asked > 40, `only {asked} found`)
	for _, element in client.shared("Forge").ELEMENT_ORDER do
		assert(client.sounds.has(`cast_{element}`) and client.sounds.has(`rise_{element}`), element)
	end
	local sheet = client.shared("SoundSheet")
	assert(fs.isFile("assets/audio/effects.ogg"), "the sheet")
	for name in sheet.MUSIC do
		assert(fs.isFile(`assets/audio/{name}.ogg`), name)
	end
	-- No region runs into the next.
	local list = {}
	for _, region in sheet.REGIONS do
		table.insert(list, region)
	end
	table.sort(list, function(a, b)
		return a[1] < b[1]
	end)
	for i = 2, #list do
		assert(list[i][1] > list[i - 1][1] + list[i - 1][2] + 0.05, `region {i}`)
	end
end)

test("Effects: a built-in sound stands in until the sheet is uploaded", function()
	table.clear(heard)
	local client = open()
	client.sounds.play("cast_ember")
	assert(string.find(heard[1].SoundId, "rbxasset://"), "built in")
	client.sounds.play("stair") -- nothing of Roblox's is like it
	assert(#heard == 1, "nothing")
	client.shared("AssetIds").audio = { effects = 77 }
	client.sounds.play("stair")
	local region = client.shared("SoundSheet").REGIONS.stair
	assert(heard[2].SoundId == "rbxassetid://77" and heard[2].PlaybackRegionsEnabled, "from the sheet")
	assert(math.abs(heard[2].PlaybackRegion.Min - region[1]) < 1e-3, "at its place")
	client.player:SetAttribute("Set_volume", 0)
	client.sounds.play("stair")
	assert(#heard == 2, "silent when sound is off")
end)

test("Music: a loop for each place", function()
	local client = open()
	local pick = client.module("Music").pick
	local function at(changes: { [string]: any }): string?
		local place = { inRun = true, mode = "climb", raid = false, boss = false, floor = 1, over = false }
		for key, value in changes do
			place[key] = value
		end
		return pick(place)
	end
	assert(at({ inRun = false }) == "hearth" and at({ mode = "yard" }) == "hearth")
	assert(at({}) == "climb" and at({ floor = 4 }) == "climb" and at({ floor = 5 }) == "summit")
	assert(at({ boss = true, floor = 6 }) == "boss" and at({ raid = true }) == "raid")
	assert(at({ over = true }) == nil, "quiet for the results")
	for _, name in { "hearth", "climb", "summit", "boss", "raid" } do
		assert(client.shared("SoundSheet").MUSIC[name], name)
	end
	-- Uploaded: it plays, and changes with the climb.
	table.clear(heard)
	client.shared("AssetIds").audio = { hearth = 1, boss = 2 }
	client.module("Music").start()
	assert(heard[1].SoundId == "rbxassetid://1" and heard[1].Looped, "the Hearth's")
	local runState = client.storage.RunState
	client.set(client.player, "InRun", true)
	client.set(runState, "BossName", "The Warden")
	assert(heard[2].SoundId == "rbxassetid://2", "the boss's")
end)

test("The climb is heard: doors, wardens, floors, and lights going out", function()
	local client = open({ Level = 4 })
	client.module("Cues").start()
	local runState = client.storage.RunState
	client.set(runState, "Remaining", 5)
	assert(#client.cues == 0, "not in the Hearth")
	client.set(runState, "Remaining", nil)
	client.player:SetAttribute("InRun", true)
	client.set(runState, "FloorNumber", 1)
	client.set(runState, "Remaining", 5)
	client.set(runState, "Remaining", 4)
	client.set(runState, "BossName", "The Warden")
	client.set(runState, "BossName", nil)
	client.set(runState, "Remaining", nil)
	client.set(runState, "FloorNumber", 2)
	client.set(client.player, "Downed", true)
	client.set(client.player, "Downed", false)
	local got = table.concat(client.cues, " ")
	assert(got == "door_slam door_lock boss gate stair down relight", got)
	client.player:SetAttribute("InRun", false)
	client.set(client.player, "Level", 5)
	assert(client.cues[#client.cues] == "levelup")
end)

-- Raids -------------------------------------------------------------------------------------

local function openRaid(attributes: { [string]: any }, state: { [string]: any }?, tab: number?)
	local client = open(attributes)
	client.module("SocialState").start()
	client.module("GuildState").start()
	client.module("RaidPanel").start()
	client.module("FriendsPanel").start()
	client.receive("Meta", stateOf(client, state))
	client.module("RaidPanel").open(tab)
	return client
end

local function lastAsk(event: string): any
	for i = #sent, 1, -1 do
		if sent[i].event == event then
			return sent[i].args[1]
		end
	end
	return {}
end

local function raidRecord(client: any, changes: { [string]: any }?): any
	local r = client.shared("Raids").clean(nil, client.shared("Calendar").raid(clock).week)
	for k, v in changes or {} do
		r[k] = v
	end
	return r
end

local function partyOf(size: number, mode: string, leader: number?): any
	local members = {}
	for i = 1, size do
		table.insert(members, { id = i, name = `P{i}`, level = 45, ready = false })
	end
	return {
		op = "party",
		party = {
			code = "ABCDEF",
			leader = leader or 1,
			members = members,
			mode = mode,
			open = false,
			checking = false,
			heat = 0,
			heatMax = 0,
			friends = 0,
		},
	}
end

test("The Raid Portal below its level: what it is, and nothing to press", function()
	local client = openRaid({ Level = 12 })
	has(client, "opens at level 20")
	lacks(client, "Find a group")
	lacks(client, "Raid with your party")
	client.module("Panel").showTab(2)
	has(client, "Dawn and Dusk")
	client.module("Panel").showTab(3)
	has(client, "Crownbreaker")
end)

test("The Raid Portal: this week's wings, and a group for them", function()
	local client = openRaid({ Level = 25 })
	client.receive("Meta", stateOf(client, { raid = raidRecord(client, { done = { ["normal:1"] = 272 }, paid = { ["1"] = 30 } }) }))
	client.module("Panel").refresh()
	has(client, "4:32")
	has(client, "60 Marks left")
	has(client, "Mythic opens at level 60")
	client.press("Find a group")
	assert(lastAsk("Social").op == "seek" and lastAsk("Social").difficulty == "normal", "looks for a Normal group")
	client.receive("Social", partyOf(1, "climb"))
	client.receive("Social", { op = "finder", difficulty = "normal", since = clock, waiting = 3 })
	has(client, "3 waiting")
	client.press("Stop looking")
	assert(wasSent("Social", "unseek"), "and stops")
	client.receive("Social", { op = "finder" })
	lacks(client, "3 waiting")
	client.press("Raid with your party")
	assert(wasSent("Social", "mode"), "the party's raid is chosen")
	has(client, "Your party")
end)

test("The party's screen: raids to choose, and the finder for a small party", function()
	local client = openRaid({ Level = 45 })
	client.module("Panel").close()
	client.receive("Social", partyOf(2, "raid_heroic"))
	client.module("FriendsPanel").open(1)
	has(client, "Raid · Normal")
	has(client, "The Hollow Crown · Heroic")
	client.press("Find more raiders")
	assert(lastAsk("Social").difficulty == "heroic", "at the party's difficulty")
	client.receive("Social", partyOf(4, "raid_heroic"))
	lacks(client, "Find more raiders")
	client.receive("Social", partyOf(2, "raid_heroic", 2))
	lacks(client, "Find more raiders")
end)

test("The other screens know raids: Climb, Boards, Valor and the tree", function()
	local client = openRaid({ Level = 45, Marks = 5000 })
	client.receive("Meta", stateOf(client, { raid = raidRecord(client), masteryPoints = 4, raidPoints = 3 }))
	client.module("Panel").close()
	client.module("ClimbPanel").open()
	client.press("Open the Raid Portal")
	has(client, "This week's books")
	client.module("Panel").close()
	client.module("EventsPanel").open(4)
	client.press("Mythic raid")
	has(client, "three Mythic wings")
	client.module("Panel").close()
	client.module("GuildPanel").open("Valor shop")
	has(client, "Clear Normal")
	client.receive("Meta", stateOf(client, { raid = raidRecord(client, { firsts = { normal = true } }) }))
	client.module("GuildPanel").open()
	client.module("GuildPanel").open("Valor shop")
	lacks(client, "Clear Normal")
	has(client, "Clear Heroic")
	client.module("Panel").close()
	client.receive("Meta", stateOf(client, { raid = raidRecord(client), masteryPoints = 4, raidPoints = 3 }))
	client.module("TreePanel").open(1)
	has(client, "3 from raids")
end)

local function guildOf(rank: string, raidAt: number?): any
	return {
		op = "state",
		guild = {
			id = "g1",
			name = "Night Lamps",
			tag = "LAMP",
			motd = "",
			level = 3,
			xp = 900,
			weekXp = 10,
			slots = 20,
			join = "open",
			emblem = { shape = "ember", cloth = "moss", metal = "brass" },
			rank = rank,
			raidAt = raidAt,
			members = {},
			requests = {},
		},
	}
end

test("A guild's raid night: set, shown, gathered", function()
	local client = openRaid({ Level = 45 })
	client.module("Panel").close()
	client.module("GuildPanel").start()
	client.receive("Guild", guildOf("leader"))
	client.module("GuildPanel").open("Manage")
	has(client, "Raid night")
	client.press("Tomorrow")
	client.press("+")
	client.press("Set the raid night")
	local ask = lastAsk("Guild")
	assert(ask.op == "raid", "asked")
	assert(ask.at > clock and ask.at < clock + 2 * 86400 and ask.at % 1800 == 0, `on the half hour: {ask.at}`)
	client.receive("Guild", guildOf("leader", clock + 3 * 86400))
	client.press("Call it off")
	assert(lastAsk("Guild").op == "raid" and lastAsk("Guild").at == nil, "called off")
	client.module("Panel").close()
	client.module("GuildPanel").open("Hall")
	has(client, "Raid night")
	lacks(client, "Gather the guild")
	client.receive("Guild", guildOf("leader", clock + 300))
	client.press("Gather the guild")
	assert(wasSent("Guild", "gather"), "called together")
	client.receive("Guild", guildOf("member", clock + 300))
	client.module("Panel").close()
	client.module("GuildPanel").open("Hall")
	has(client, "Raid night")
	lacks(client, "Gather the guild")
	client.module("Panel").close()
	client.module("RaidPanel").open()
	has(client, "Your guild raids")
end)

test("In a raid: chances, the gate, and the boss's rule", function()
	local client = open({ Level = 45, InRun = true })
	local runState = client.storage.RunState
	client.module("RaidHud").start()
	local function set(name: string, value: any)
		runState:SetAttribute(name, value)
		signalOf(runState, `attribute:{name}`).fire()
	end
	local screen = client.gui:FindFirstChild("EmberkeepRaid")
	local holder = screen:FindFirstChild("Raid")
	assert(not holder.Visible, "a climb has none of it")
	set("Raid", "normal")
	set("Chances", 2)
	assert(holder.Visible, "a raid does")
	has(client, "2 second chances")
	set("Chances", 0)
	has(client, "No second chances")
	set("Gate", "Waiting for 2 more to arrive.")
	has(client, "Waiting for 2 more")
	set("Gate", nil)
	set("BossNote", "Light the lanterns together: 1 of 4")
	has(client, "1 of 4")
	lacks(client, "Waiting for 2 more")
end)

local function results(changes: { [string]: any }): any
	local m: any = {
		won = true,
		mode = "raid",
		floor = "The Hollow Throne · Wing 3 of 3",
		floorNumber = 3,
		lastFloor = 3,
		seconds = 1500,
		lines = { { label = "Wing cleared", xp = 200 } },
		xp = 200,
		embers = 90,
		levelBefore = 45,
		levelAfter = 45,
		unlocks = { "+30 Marks" },
		discoveries = {},
		party = {},
		wings = { "The Barred Gate", "The Drowned Nave" },
	}
	for k, v in changes do
		m[k] = v
	end
	return m
end

test("Two wardens have two plates, and one boss has the middle", function()
	local client = open({ Level = 45, InRun = true })
	local runState = client.storage.RunState
	runState:SetAttribute("BossName", "The Warden of Dawn")
	client.module("Hud").start()
	has(client, "The Warden of Dawn")
	local places: { [number]: boolean } = {}
	local function plates(): number
		local n = 0
		table.clear(places)
		for _, item in client.gui:GetDescendants() do
			if item:IsA("TextLabel") and string.find(item.Text, "The Warden of", 1, true) and item.Parent.Visible then
				n += 1
				assert(not places[item.Parent.AnchorPoint.X], "side by side, not one over the other")
				places[item.Parent.AnchorPoint.X] = true
			end
		end
		return n
	end
	assert(plates() == 1, "one plate")
	runState:SetAttribute("Boss2Name", "The Warden of Dusk")
	signalOf(runState, "attribute:Boss2Name").fire()
	assert(plates() == 2, "two plates")
end)

test("A torn page is laid, burnt, given away or left", function()
	local client = open({ Level = 12, InRun = true })
	client.module("Menus").start()
	local books = client.shared("Forge").starters(9)
	local function side(b)
		return { id = b.id, name = b.name, color = b.color, say = "Bursts" }
	end
	local function offer(changes: { [string]: any }?)
		local message: any = {
			kind = "page",
			key = "page:2",
			title = "A torn page",
			line = "ending",
			lineName = "Ending",
			says = "Bursts",
			before = side(books[1]),
			after = side(books[2]),
			boost = 4,
			coins = 10,
			friends = { { userId = 5, name = "Bo" } },
			options = {},
		}
		for key, value in changes or {} do
			message[key] = value or nil
		end
		client.receive("Offer", message)
	end
	offer({ fault = "weak in a crowd" })
	has(client, books[1].name)
	has(client, books[2].name)
	has(client, "Hits 4% harder · but weak in a crowd")
	-- Both books cast in their windows, and stop when the screen closes.
	local seen = {}
	for _ = 1, 90 do
		signalOf(client.root, "rendered").fire(1 / 30)
		for _, item in client.gui:GetDescendants() do
			if item.Name == "Arena" then
				local count = 0
				for _, frame in item:GetChildren() do
					count += if frame.Visible then 1 else 0
				end
				seen[item] = math.max(seen[item] or 0, count)
			end
		end
	end
	local windows = 0
	for _, most in seen do
		windows += 1
		assert(most > 12 and most < 170, `something flies in every window: {most}`)
	end
	assert(windows == 2, "two windows")
	client.press("Lay it in your book")
	assert(lastAsk("Choose").what == "lay", "laid")
	assert(not client.module("Menus").isOpen(), "and closed")
	signalOf(client.root, "rendered").fire(1 / 30)
	offer()
	client.press("Give it to Bo")
	assert(lastAsk("Choose").to == 5, "given to Bo")
	offer({ after = false, friends = {} })
	assert(not string.find(client.text(), "Lay it in your book", 1, true), "nothing to lay")
	client.press("Burn it for 10 coins")
	assert(lastAsk("Choose").what == "burn", "burnt")
end)

test("One line of the book is kept on the shelf", function()
	local client = open({ Level = 12, InRun = true })
	client.module("Menus").start()
	local Pages, Woven = client.shared("Pages"), client.shared("Woven")
	local book, lines = client.shared("Forge").starters(9)[1], {}
	for i, line in Woven.PAGES do
		local page = Pages.of(book, line)
		lines[i] = { line = line, name = Woven.LINE_NAMES[line], says = Pages.say(page), page = Pages.write(page) }
	end
	client.receive("Results", results({ mode = "climb", shelf = { lines = lines, kept = "path:5", keptSays = "Loops the loop" } }))
	has(client, "Kept from before: Loops the loop")
	for _, line in lines do
		has(client, line.says)
	end
	local tile
	for _, item in client.gui:GetDescendants() do
		if item.Name == "KeepRhythm" then
			tile = item
		end
	end
	signalOf(tile, "Activated").fire()
	local sent = lastAsk("Choose")
	assert(sent.kind == "shelf" and sent.key == "rhythm", "the rhythm is kept")
	has(client, "Kept. One of your next four books")
end)

test("A raid's results: the wings, and a way home that waits for you", function()
	local client = open({ Level = 45, InRun = true })
	client.module("Menus").start()
	client.receive("Results", results({}))
	has(client, "The crown is broken")
	has(client, "The Barred Gate")
	has(client, "Raid again")
	client.receive("Results", results({ won = true, left = true }))
	has(client, "2 wings cleared")
	lacks(client, "Raid again")
	client.player:SetAttribute("InRun", false)
	signalOf(client.player, "attribute:InRun").fire()
	has(client, "2 wings cleared")
	client.press("Back to the Hearth")
	lacks(client, "2 wings cleared")
	client.player:SetAttribute("InRun", true)
	client.receive("Results", results({}))
	client.player:SetAttribute("InRun", false)
	signalOf(client.player, "attribute:InRun").fire()
	lacks(client, "The crown is broken")
end)

test("A raid's books and drafts: who carries what, and no putting off", function()
	local client = open({ Level = 45, InRun = true })
	client.module("Menus").start()
	local book = {
		name = "Moss Folio",
		description = "Slow and heavy.",
		kind = "projectile",
		pattern = "lob",
		element = "venom",
		damage = 9,
		cooldown = 1,
	}
	local held = table.clone(book) :: any
	held.held, held.full = "Bo", true
	client.receive(
		"Offer",
		{ kind = "book", key = "book", title = "Choose your spellbook", line = "Different elements react.", options = { held, book, book } }
	)
	has(client, "Bo carries it")
	has(client, "Different elements react.")
	lacks(client, "writes four books")
	local relic = { name = "Warm Wax", description = "A heart more.", rarity = "common", tag = "body" }
	client.receive(
		"Offer",
		{ kind = "relic", key = "draft:1", title = "Relic draft · 1 of 3", options = { relic, relic, relic, relic, relic } }
	)
	lacks(client, "Decide later")
	client.receive("Offer", { kind = "relic", key = "3", title = "Choose", options = { relic, relic, relic } })
	has(client, "Decide later")
end)

test("A painting opens to be looked at, picture and all", function()
	local client = open()
	client.shared("AssetIds").images = { starry_night = 77 }
	client.module("PaintingPanel").start()
	client.receive("Painting", { id = "starry_night", embers = 15, found = 3 })
	has(client, "The Starry Night")
	has(client, "Vincent van Gogh, 1889")
	has(client, "A swirling night sky")
	has(client, "The Museum of Modern Art")
	has(client, "+15 Embers")
	has(client, "3 of 10")
	local picture
	for _, item in client.gui:GetDescendants() do
		if item:IsA("ImageLabel") and item.Image == "rbxassetid://77" then
			picture = item
		end
	end
	assert(picture, "the picture")
	local size = picture.Size
	assert(math.abs(size.X.Offset / size.Y.Offset - 1.263) < 0.01, "not stretched")
	-- Another one, straight after: it takes the first one's place.
	client.receive("Painting", { id = "mona_lisa", embers = 0, found = 3 })
	has(client, "Mona Lisa")
	lacks(client, "+15 Embers")
	has(client, "under its dust cloth")
end)

test("Keepsakes lists the paintings found, and opens them again", function()
	local client = open()
	client.receive("Meta", stateOf(client, { paintings = { mona_lisa = true } }))
	client.module("SatchelPanel").open(4)
	has(client, "Paintings · 1 of 10")
	has(client, "Mona Lisa")
	lacks(client, "The Night Watch")
	client.press("Look")
	has(client, "Leonardo da Vinci, c. 1503")
	client.press("Back")
	has(client, "Paintings · 1 of 10")
end)

-- Roblox draws a Ball as a true sphere, as wide as its shortest side. Anything
-- longer has to be drawn another way, or its legs and tail come loose.
test("No part of a look shrinks to a smaller ball", function()
	local client = open()
	local LookKit = client.shared("LookKit")
	for _, c in client.shared("Cosmetics").list do
		if c.slot == "lantern" or c.slot == "familiar" then
			local model = if c.slot == "lantern" then LookKit.lantern(c.look, false) else (LookKit.familiar(c.look))
			for _, p in model:GetDescendants() do
				if p:IsA("Part") and p.Shape.Name == "Ball" then
					local s = p.Size
					assert(s.X == s.Y and s.Y == s.Z, `{c.id}: {p.Name} is {s}`)
				end
			end
		end
	end
end)

-- The courtyard is built from parts in code too.
test("The Hearth stands, and each holiday dresses it", function()
	local client = open()
	local built = client.server("Hearth").build()
	assert(built, "built")
	local portal = false
	for _, item in client.workspace:GetDescendants() do
		portal = portal or (item:IsA("ProximityPrompt") and item:GetAttribute("Opens") == "raid")
	end
	assert(portal, "the Raid Portal opens")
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

-- The signs a player reads in the courtyard, each a board standing in it.
local function signs(root: any): { any }
	local list = {}
	for _, item in root:GetDescendants() do
		if item:IsA("SurfaceGui") and item.Name == "StationSign" and item.Face.Name == "Front" then
			table.insert(list, item.Parent)
		end
	end
	return list
end

-- Where a point lands on a phone's screen, seen from `eye`.
local function onScreen(eye: any, at: any): (number, number, number)
	local p = eye:PointToObjectSpace(at)
	local focal = 360 / math.tan(math.rad(35))
	return p.X / -p.Z * focal, p.Y / -p.Z * focal, -p.Z
end

local function fullHearth(client: any): any
	local Hearth = client.server("Hearth")
	local built = Hearth.build()
	for _, pad in built.pads do
		local _, label = Hearth.pad(built.model, pad.at, client.shared("Climbs").mode(pad.mode).color)
		label.Text = `{pad.mode}\n0/4`
	end
	Hearth.cart(built.model, built.cartAt)
	client.shared("Calendar").live.holiday = "midwinter"
	client.server("Festival").refresh()
	return built
end

test("The Hearth's names are boards in the world, never labels floating over everything", function()
	local client = open()
	fullHearth(client)
	for _, item in client.workspace:GetDescendants() do
		assert(not item:IsA("BillboardGui"), `{item:GetFullName()} floats`)
	end
	local boards = signs(client.workspace)
	-- Every station has one close by that says what it is.
	for _, item in client.workspace:GetDescendants() do
		if item:IsA("ProximityPrompt") then
			local near = math.huge
			for _, board in boards do
				local d = board.CFrame.Position - item.Parent.CFrame.Position
				near = math.min(near, math.sqrt(d.X * d.X + d.Z * d.Z))
			end
			-- The gate's lectern and the shrine share their neighbour's.
			assert(near < 16, `{item.ObjectText}: nearest sign {near} studs away`)
		end
	end
end)

test("From where players arrive, no sign covers another", function()
	local client = open()
	fullHearth(client)
	local CFrame, Vector3 = roblox.CFrame, roblox.Vector3
	for _, from in { Vector3.new(0, 8, 40), Vector3.new(0, 8, 14), Vector3.new(0, 8, -14) } do
		local eye = CFrame.lookAt(from, from + Vector3.new(0, -0.1, -1))
		local seen = {}
		for _, board in signs(client.workspace) do
			local x0, y0, x1, y1, ahead = math.huge, math.huge, -math.huge, -math.huge, true
			for _, sx in { -0.5, 0.5 } do
				for _, sy in { -0.5, 0.5 } do
					local corner = (board.CFrame * CFrame.new(board.Size.X * sx, board.Size.Y * sy, 0)).Position
					local x, y, depth = onScreen(eye, corner)
					ahead = ahead and depth > 1
					x0, y0, x1, y1 = math.min(x0, x), math.min(y0, y), math.max(x1, x), math.max(y1, y)
				end
			end
			if ahead and x1 > -800 and x0 < 800 then
				for _, other in seen do
					local w = math.min(x1, other[3]) - math.max(x0, other[1])
					local h = math.min(y1, other[4]) - math.max(y0, other[2])
					if w > 0 and h > 0 then
						local small = math.min((x1 - x0) * (y1 - y0), (other[3] - other[1]) * (other[4] - other[2]))
						assert(w * h < small * 0.15, `from {from}: {board:GetFullName()} at {board.CFrame.Position} covers {other[5]}`)
					end
				end
				table.insert(seen, { x0, y0, x1, y1, tostring(board.CFrame.Position) })
			end
		end
		assert(#seen >= 3, `{#seen} signs in view from {from}`)
	end
end)

test("Everything in the Hearth fits under its roof, a holiday's snow and tree too", function()
	local client = open()
	fullHearth(client)
	local roof = client.workspace.Hearth:FindFirstChild("Roof", true)
	assert(roof, "a roof")
	local ceiling = roof.CFrame.Position.Y - 1
	for _, item in client.workspace:GetDescendants() do
		if item:IsA("BasePart") and item.Name ~= "Roof" and item.Name ~= "Wall" then
			local cf, s = item.CFrame, item.Size
			local half = (math.abs(cf.RightVector.Y) * s.X + math.abs(cf.UpVector.Y) * s.Y + math.abs(cf.LookVector.Y) * s.Z) / 2
			assert(cf.Position.Y + half <= ceiling + 0.01, `{item.Name} reaches {cf.Position.Y + half}, the ceiling is {ceiling}`)
		end
	end
end)

test("The Hearth is a warm lit hall, and a climb keeps its own dark", function()
	local client = open()
	local Hearth = client.server("Hearth")
	fullHearth(client)
	for _, item in client.workspace:GetDescendants() do
		if item:IsA("BasePart") and table.find({ "Floor", "Rug", "QueuePad" }, item.Name) then
			local glossy = { "Slate", "Cobblestone", "Marble", "Metal", "SmoothPlastic", "Glass" }
			assert(not table.find(glossy, item.Material.Name), `{item.Name} is {item.Material.Name}`)
		end
	end
	local Lighting = client.lighting
	Hearth.lighting()
	for _, name in { "Ambient", "OutdoorAmbient" } do
		local c = Lighting[name]
		assert(c.G > 0.4 and c.R > c.B, `{name}: bright enough to see your own character, and warm`)
	end
	assert(Lighting.EnvironmentSpecularScale <= 0.1, "nothing shines like wet metal")
	client.server("Decor").applyLighting(client.shared("Floors").byId.cellar.look)
	-- Studio runs climbs in the same server: the project's own values.
	local project = serde.decode("json", fs.readFile("default.project.json")).tree.Lighting["$properties"]
	for _, name in { "Brightness", "EnvironmentSpecularScale", "EnvironmentDiffuseScale", "ExposureCompensation" } do
		assert(math.abs(Lighting[name] - project[name]) < 1e-4, `{name} is {Lighting[name]}`)
	end
end)

-- The look of the interface -----------------------------------------------------------------

-- Every line of text a player can read, wherever it stands.
local function eachText(root, fn: (any) -> ())
	for _, item in root:GetDescendants() do
		if (item:IsA("TextLabel") or item:IsA("TextButton") or item:IsA("TextBox")) and (item.Text ~= "" or item:IsA("TextBox")) then
			fn(item)
		end
	end
end

local function outlined(root)
	local seen = 0
	eachText(root, function(item)
		if item:IsA("TextButton") and item:FindFirstChild("Words") then
			-- A button's words stand on a label over the lit stone.
			assert(item.TextTransparency == 1, `"{item.Text}" is written twice`)
			return
		end
		seen += 1
		assert(item.TextStrokeTransparency == 0, `"{item.Text}" has no outline`)
		local c = item.TextStrokeColor3
		assert(c.R + c.G + c.B < 0.4, `"{item.Text}" has a pale outline`)
		-- Dark ink in a dark outline is a blot.
		local ink = item.TextColor3
		assert(ink.R + ink.G + ink.B > 0.9, `"{item.Text}" is written in the dark`)
	end)
	assert(seen > 0, "no text at all")
end

local RUN = { Level = 45, InRun = true, HP = 6, MaxHP = 6, Coins = 14, Kindle = 2, Keys = 2, Bombs = 1, BookName = "Moss Folio" }
local function climbing(w: number, h: number, changes: { [string]: any }?)
	local attributes = table.clone(RUN) :: any
	for key, value in changes or {} do
		attributes[key] = value
	end
	local client = newClient(attributes)
	client.workspace.CurrentCamera.ViewportSize = roblox.Vector2.new(w, h)
	for _, name in { "Menus", "Panel", "Hud", "MapView" } do
		client.module(name).start()
	end
	local MenuBar = client.module("MenuBar")
	for i, label in { "Climb", "Tree", "Satchel", "Quests", "Events", "Shop", "Guild", "More" } do
		MenuBar.add({ key = label, label = label, order = i, open = function() end })
	end
	MenuBar.start(function() end)
	return client
end

test("Every line of text has a dark outline", function()
	local client = climbing(1280, 720)
	client.receive("Offer", {
		kind = "relic",
		key = "1",
		title = "Choose a relic",
		options = { { name = "Warm Wax", description = "Warm.", rarity = "common", tag = "fire" } },
	})
	outlined(client.gui)
	client = open()
	for _, name in { "ClimbPanel", "QuestsPanel", "EventsPanel", "MorePanel", "SatchelPanel", "ShopPanel", "TreePanel", "GuildPanel" } do
		client.module("Panel").close()
		client.module(name).open()
		outlined(client.gui)
	end
end)

test("Names and boards in the world are outlined too", function()
	local client = open()
	fullHearth(client)
	outlined(client.workspace)
	local LookKit = client.shared("LookKit")
	local plate = LookKit.nameplate(nil, "Ash", "Captive Spark")
	outlined(plate)
	assert(plate:FindFirstChild("Name", true).TextSize == 22 and plate:FindFirstChild("Title", true).TextSize == 18)
	for _, file in { "server/Lobby", "server/GuildBanners", "server/Run/Loot", "server/Run/Kinds/Yard", "client/SpellFx" } do
		local source = fs.readFile(`src/{file}.luau`)
		local _, labels = string.gsub(source, '"TextLabel"', "")
		local _, inked = string.gsub(source, "TextStrokeTransparency = 0\n", "")
		assert(labels == inked, `{file}: {labels} labels, {inked} outlined`)
	end
end)

test("Text is four points above the size it is written with", function()
	local client = newClient({ Level = 1 })
	local Ui = client.module("Ui")
	local holder = Ui.frame(client.gui)
	assert(Ui.text(holder, "Hello", 18).TextSize == 22)
	assert(Ui.button(holder, "Go").TextSize == 26)
end)

test("Slabs and buttons wear the original's frame", function()
	local client = newClient({ Level = 1 })
	local Ui = client.module("Ui")
	local function strokes(item)
		local n = 0
		for _, child in item:GetChildren() do
			if child:IsA("UIStroke") then
				assert(child.ApplyStrokeMode == roblox.Enum.ApplyStrokeMode.Border, "a frame, not a text outline")
				n += 1
			end
		end
		return n
	end
	local slab = Ui.frame(client.gui, { Size = roblox.UDim2.fromOffset(300, 120) })
	Ui.slab(slab)
	assert(strokes(slab) >= 3, "a thick frame, its lit rim and the dark line inside it")
	assert(slab:FindFirstChildOfClass("UIShadow"), "it casts a soft shadow")
	assert(slab.BackgroundTransparency > 0 and slab.BackgroundTransparency < 0.3, "frosted: you can just see through it")
	assert(strokes(Ui.button(client.gui, "Go")) >= 2, "buttons are little slabs")
	assert(Ui.tile(client.gui):FindFirstChildOfClass("UIGradient"), "light falls on the face of a card")
end)

test("The world blurs behind an open screen, and clears when it closes", function()
	local client = climbing(1280, 720)
	local function blurred(): boolean
		local blur = client.lighting:FindFirstChildOfClass("BlurEffect")
		return blur ~= nil and blur.Enabled
	end
	assert(not blurred(), "clear while you play")
	client.receive("Offer", { kind = "relic", key = "1", title = "Choose", options = {} })
	assert(blurred(), "a choice")
	client.receive("Offer", { kind = "close" })
	assert(not blurred(), "the choice is made")
	client.receive("Map", { op = "floor", cell = 40, origin = roblox.Vector3.zero, rooms = {}, portals = {} })
	client.module("Panel").open({ key = "a", title = "A", tabs = { { name = "A", build = function() end } } })
	client.module("MapView").toggle()
	client.module("Panel").close()
	assert(blurred(), "the map is still open")
	client.module("MapView").toggle()
	assert(not blurred(), "everything is closed")
end)

-- Light, motion and fit ------------------------------------------------------------------------

local function lamp(client, x: number, y: number, depth: number)
	local part = Instance.new("Part")
	part.CFrame = roblox.CFrame.new(x, y, depth)
	local bulb = Instance.new("PointLight")
	bulb.Range, bulb.Brightness = 24, 2
	bulb.Parent = part
	part.Parent = client.workspace
	return bulb
end

local function brightness(c): number
	return c.R + c.G + c.B
end

test("Stone is lit by the lanterns in the room, and by the cursor", function()
	local client = newClient({ Level = 1 })
	local Ui = client.module("Ui")
	local near, far = nil, nil
	local gui = Ui.screen("Test")
	near = Ui.frame(gui, { Position = roblox.UDim2.fromOffset(300, 300), Size = roblox.UDim2.fromOffset(200, 100) })
	far = Ui.frame(gui, { Position = roblox.UDim2.fromOffset(1100, 20), Size = roblox.UDim2.fromOffset(100, 60) })
	Ui.slab(near)
	Ui.slab(far)
	local button = Ui.button(gui, "Go", nil, { Position = roblox.UDim2.fromOffset(1000, 600) })
	local bulb = lamp(client, 320, 340, 60)
	client.module("Lamplight").start()
	layOut(client.gui, 1280, 720)
	local function pass()
		for _ = 1, 30 do
			signalOf(client.root, "rendered").fire(1 / 20)
		end
	end
	pass()
	local pool = near:FindFirstChildOfClass("UIGradient")
	assert(pool.Type.Name == "Radial", "a pool of light on the stone beside the lantern")
	assert(math.abs(pool.Offset.X - (320 - 400) / 200) < 0.01, "and it is where the lantern is")
	assert(far:FindFirstChildOfClass("UIGradient").Type.Name == "Linear", "none on the stone far from it")
	assert(brightness(near.BackgroundColor3) > brightness(far.BackgroundColor3) * 1.2, "lit stone is brighter")
	local rest = brightness(button.BackgroundColor3)
	signalOf(button, "MouseEnter").fire()
	pass()
	local over = brightness(button.BackgroundColor3)
	assert(over > rest * 1.1, "a button warms under the cursor")
	signalOf(button, "InputBegan").fire({ UserInputType = roblox.Enum.UserInputType.MouseButton1 })
	pass()
	assert(brightness(button.BackgroundColor3) < over * 0.85, "and sinks when pressed")
	signalOf(button, "MouseLeave").fire()
	pass()
	assert(math.abs(brightness(button.BackgroundColor3) - rest) < 0.05, "and is itself again")
	bulb.Enabled = false
	pass()
	assert(pool.Type.Name == "Linear", "the lantern went out")
end)

test("A button's words follow its text, and a stone that is gone is forgotten", function()
	local client = newClient({ Level = 1 })
	local Ui, Lamplight = client.module("Ui"), client.module("Lamplight")
	local gui = Ui.screen("Test")
	local b = Ui.button(gui, "Reroll", Ui.colors.button, { TextSize = 15 })
	b.Text = "Sure?"
	signalOf(b, "changed:Text").fire()
	local words = b:FindFirstChild("Words")
	assert(words.Text == "Sure?" and words.TextSize == 19)
	Lamplight.start()
	local before = Lamplight.count()
	b:Destroy()
	signalOf(client.root, "rendered").fire(1)
	assert(Lamplight.count() < before, "let go")
end)

-- Everything a finger has to reach is on the screen, and big enough for it.
local function reachable(client, w: number, h: number, what: string)
	local rects = layOut(client.gui, w, h)
	local seen = 0
	for item, r in rects do
		local open = item:IsA("GuiObject")
		local at = item
		while open and at and at:IsA("GuiObject") do
			open = at.Visible and not (at ~= item and at:IsA("ScrollingFrame"))
			at = at.Parent
		end
		open = open and at ~= nil and at:IsA("ScreenGui") and at.Enabled
		if open and item:IsA("TextButton") and r.w < w * 0.9 then
			seen += 1
			assert(
				r.x >= -1 and r.y >= -1 and r.x + r.w <= w + 1 and r.y + r.h <= h + 1,
				`{what} at {w}x{h}: {item.Name} "{item.Text}" is at {r.x} {r.y} {r.w} {r.h}`
			)
		end
	end
	assert(seen > 0, `{what}: nothing to press`)
end

-- What a finished climb brings home, for its first page.
local WAKES = { "mirrored", "grand_mimic", "lamp_thief" }
local GRUDGE = {
	name = "Grizzock of the Third Step",
	kind = "The Hearth Warden",
	boss = true,
	floor = 1,
	wins = 2,
	took = { "Warm Wax", "Twin Flame", "Backward Glance" },
	book = "Unquiet Stormglass Mortar",
}

test("Every choice, menu and the title fit a small phone", function()
	local card = { name = "Backward Glance", description = string.rep("Spells go further. ", 6), rarity = "common", tag = "Power" }
	local book = {
		name = "Moss Folio",
		description = "Drops.",
		element = "tide",
		kind = "projectile",
		pattern = "spiral",
		damage = 9,
		cooldown = 0.4,
	}
	local gauged = {
		name = "Comet Stride",
		description = "Your dash goes three times as far and strikes everything in its way with your spell. You cast a third slower.",
		rarity = "great",
		says = "−100% on a boss, +112% in a crowd",
		good = 0,
	}
	-- The longest thing any of the tower's people offers.
	local ware = {
		id = "hearts",
		name = "Beat a boss while hurt no more than twice",
		description = "She takes two hearts out of you, very politely, and opens her cabinet: one of three relics is yours.",
		take = "Give two hearts",
		says = "THREE FINE RELICS, PICK ONE",
		good = 1,
	}
	local dark = { name = "Hollow Crown", description = "Power.", tag = "Dark", curse = "Thin Wax.", trial = "Silence." }
	-- Living books, which their cards cast.
	local forge = newClient({}).shared("Forge")
	local living = {}
	for i, b in forge.starters(21) do
		living[i] = {
			id = b.id,
			name = b.name,
			description = b.description,
			element = b.element,
			color = b.color,
			kind = b.kind,
			pattern = b.pattern,
			damage = b.damage,
			cooldown = b.cooldown,
			suits = b.suits,
		}
	end
	local darkBook = table.clone(dark)
	darkBook.book = living[1].id
	darkBook.description = living[1].description
	for _, view in { { 800, 360 }, { 845, 376 }, { 1024, 768 }, { 1280, 720 }, { 1920, 1080 } } do
		local w, h = view[1], view[2]
		for _, offer in
			{
				{ kind = "relic", key = "1", title = "Choose a relic", options = { card, gauged, card } },
				{ kind = "relic", key = "1", title = "Four relics", options = { gauged, gauged, gauged, gauged } },
				{ kind = "relic", key = "draft:1", title = "Draft", options = { card, card, card, card, card } },
				{
					kind = "folk",
					key = "folk:nurse:1",
					title = "The Nurse",
					line = "The books must balance.",
					options = { ware, ware, ware },
				},
				{ kind = "book", key = "book", title = "Choose your spellbook", options = { book, book, book, book } },
				{ kind = "book", key = "book", title = "Four living spellbooks", options = living },
				{ kind = "bargain", key = "1", title = "Death's bargain", options = { dark, dark, dark } },
				{ kind = "bargain", key = "1", title = "Death's book", options = { dark, darkBook, dark } },
				{
					kind = "page",
					key = "page:1",
					title = "A torn page",
					line = "path",
					lineName = "Path",
					says = "Loops the loop",
					before = { id = living[1].id, name = living[1].name, color = living[1].color, say = "Straight ahead" },
					after = { id = living[2].id, name = living[2].name, color = living[2].color, say = "Loops the loop" },
					boost = 4,
					coins = 10,
					friends = { { userId = 2, name = "Bo" }, { userId = 3, name = "Cy" }, { userId = 4, name = "ALongPlayerNameHere" } },
					options = {},
				},
			}
		do
			local client = climbing(w, h)
			client.receive("Offer", offer)
			client.gui.EmberkeepHud.Enabled = false
			reachable(client, w, h, offer.title)
		end
		for _, told in
			{
				{ wake = WAKES, grudge = GRUDGE, deeds = { "storm_kite", "gambler", "theatre" } },
				{ wake = WAKES },
				{ grudge = GRUDGE },
			}
		do
			told.mode, told.won = "climb", false
			local client = climbing(w, h)
			client.receive("Results", results(told))
			client.gui.EmberkeepHud.Enabled = false
			reachable(client, w, h, "What wakes")
		end
		local client = climbing(w, h, { InRun = false })
		client.module("ClimbPanel").open()
		client.module("Panel").close()
		client.module("EventsPanel").open(1)
		reachable(client, w, h, "Events")
		client.module("Panel").close()
		client
			.module("Title")
			.show({ { text = "Enter" }, { text = "Climb" }, { text = "Together" }, { text = "Journal" }, { text = "Settings" } })
		reachable(client, w, h, "The title")
	end
end)

local function named(client, name: string): any
	for _, item in client.gui:GetDescendants() do
		if item.Name == name then
			return item
		end
	end
	return nil
end

test("After a climb the tower changes first: a grudge, a deed and one of three wakes", function()
	local client = open({ Level = 12, InRun = true })
	client.module("Menus").start()
	client.receive("Results", results({ mode = "climb", won = false, wake = WAKES, grudge = GRUDGE, deeds = { "observatory" } }))
	has(client, "Grizzock of the Third Step")
	has(client, "the Hearth Warden, has felled you twice")
	has(client, "Warm Wax, Twin Flame and Backward Glance")
	has(client, "Win a climb")
	lacks(client, "Climb again")
	signalOf(named(client, "Wake_grand_mimic"), "Activated").fire()
	local sent = lastAsk("Choose")
	assert(sent.kind == "wake" and sent.key == "grand_mimic", "the Mimic wakes")
	has(client, "The Grand Mimic wakes")
	signalOf(named(client, "Wake_mirrored"), "Activated").fire()
	assert(lastAsk("Choose").key == "grand_mimic", "only one of them")
	client.press("See what this climb paid")
	has(client, "Climb again")
	lacks(client, "Something in the tower stirs")
end)

test("Every sleeping thing has a card, a picture and a gift that exist", function()
	local client = open({ Level = 12, InRun = true })
	client.module("Menus").start()
	local Waking, Icons = client.shared("Waking"), client.module("Icons")
	for _, thing in Waking.list do
		client.receive("Results", results({ mode = "climb", won = false, wake = { thing.id } }))
		has(client, thing.name)
		has(client, (client.module("WakeCards").gift(thing)))
		assert(Icons.has(thing.id), `a picture of {thing.id}`)
	end
end)

test("Every foe has an outline of its own, of at most six parts", function()
	local client = open({ Level = 12, InRun = true })
	local Looks, FoeKinds = client.shared("FoeLooks"), client.shared("Foes")
	local seen = {}
	for kind, def in FoeKinds do
		if type(def) ~= "table" or not def.health or (def.boss and not Looks.byKind[kind]) or def.champion then
			continue
		end
		local raid = kind == "dawnling" or kind == "duskling" or kind == "chorister" or kind == "courtier"
		if
			raid
			or string.find(kind, "^dummy")
			or kind == "brood"
			or kind == "effigy"
			or kind == "bulb"
			or (def.inert and not Looks.byKind[kind])
		then
			continue -- a raid's, the yard's and a boss's own things
		end
		assert(Looks.byKind[kind], `{kind} has a look`)
		local parts = Looks.parts(kind, 2, 4)
		-- A boss may have more, and so may her reflection: it has to pass for her.
		assert(
			#parts >= 1 and #parts <= (if def.boss or kind == "reflection" then Looks.MOST_BOSS else Looks.MOST),
			`{kind}: {#parts} parts`
		)
		local shape = {}
		for _, p in parts do
			table.insert(shape, `{p.shape} {p.size} {p.at.Position}`)
			local cf = Looks.joint(p, 1.2, 3, 1, 1)
			assert(cf.Position == cf.Position, `{kind}: a limb goes nowhere`)
		end
		local key = table.concat(shape, "|")
		assert(not seen[key], `{kind} looks like {seen[key]}`)
		seen[key] = kind
		for _, striking in { true, false } do
			local up, lean = Looks.posture(kind, 1.7, 1, 2, striking)
			assert(up and up >= 0 and up < 4 and lean, `{kind} keeps to the floor`)
		end
	end
end)

test("Foes wear their outlines on this screen, and take them off with the body", function()
	local client = open({ Level = 12, InRun = true })
	local Bodies = client.module("FoeBodies")
	local Instance, CFrame, Vector3 = roblox.Instance, roblox.CFrame, roblox.Vector3
	local run = Instance.new("Folder")
	run.Name = "Run"
	local folder = Instance.new("Folder")
	folder.Name = "Foes"
	folder.Parent = run
	run.Parent = client.workspace
	local Looks, Kinds = client.shared("FoeLooks"), client.shared("Foes")
	local models = {}
	for kind in Looks.byKind do
		local model = Instance.new("Model")
		model.Name = kind
		model:SetAttribute("R", 2)
		model:SetAttribute("H", 4)
		local body = Instance.new("Part")
		body.Name = "Body"
		body.Size = Vector3.new(4, 4, 4)
		body.Color = Kinds[kind].color
		body.Transparency = 0.35
		body.CFrame = CFrame.new(#models * 6, 3, 0)
		body.Parent = model
		model.PrimaryPart = body
		model.Parent = folder
		table.insert(models, model)
	end
	Bodies.step(0.02)
	for _, model in models do
		local want = #Looks.parts(model.Name, 2, 4)
		assert(#model:GetChildren() == want + 1, model.Name)
	end
	-- One under water fades with its body.
	local first = models[1]
	first.PrimaryPart.Transparency = 1
	Bodies.step(0.02)
	for _, p in first:GetChildren() do
		assert(p.Transparency > 0.95, `{p.Name} can still be seen`)
	end
	first:Destroy()
	Bodies.step(0.02)
	assert(Bodies.worn[first] == nil, "forgotten")
end)

test("Felled on the first floor nothing wakes, and with nothing to tell the receipt comes at once", function()
	local client = open({ Level = 12, InRun = true })
	client.module("Menus").start()
	client.receive("Results", results({ mode = "climb", won = false, grudge = GRUDGE }))
	has(client, "Clear a floor, and you choose what wakes")
	client.press("See what this climb paid")
	has(client, "Climb again")
	client.receive("Results", results({ mode = "climb", won = false }))
	has(client, "Climb again")
	lacks(client, "Clear a floor")
end)

local function remembering(client, waking, deeds)
	local record = client.shared("Waking").newRecord()
	for k, v in waking or {} do
		record[k] = v
	end
	local wall = client.shared("Deeds").newRecord()
	for k, v in deeds or {} do
		wall[k] = v
	end
	return stateOf(client, { waking = record, deeds = wall, wins = 0, mastery = { b = { cellar = 2 } } })
end

test("A choice left on the table waits in the Hearth, behind the Climb stone", function()
	local client = open({ Level = 12 })
	local Tabs, Panels = client.module("TowerTabs"), client.module("ClimbPanel")
	assert(not Tabs.waiting(), "nothing yet")
	client.receive("Meta", remembering(client, { offer = WAKES }))
	assert(Tabs.waiting(), "a flame on the stone")
	Panels.open(2)
	has(client, "Choose what wakes")
	has(client, "Awake in your tower: 0 of 30")
	has(client, client.shared("Waking").LESSONS.cellar)
	signalOf(named(client, "Wake_lamp_thief"), "Activated").fire()
	local sent = lastAsk("Meta")
	assert(sent.op == "wake" and sent.id == "lamp_thief", "asked for the King")
	client.receive("Meta", remembering(client, { woken = { "lamp_thief" }, fresh = { "lamp_thief" } }))
	client.module("Panel").refresh()
	assert(not Tabs.waiting())
	has(client, "Awake in your tower: 1 of 30")
	has(client, "Next climb: Pocket Dark")
end)

test("A floor that wakes has a card, a line in your tower, a boss that learns and a place in the journal", function()
	local client = open({ Level = 12 })
	local Waking, Floors, WakeCards = client.shared("Waking"), client.shared("Floors"), client.module("WakeCards")
	for _, floor in Floors.versions do
		local thing = Waking.byId[floor.id]
		assert(client.module("Icons").has(floor.id), `{floor.id} has a picture`)
		local says = WakeCards.woken(thing)
		assert(string.find(says, floor.name, 1, true) and string.find(says, WakeCards.gift(thing), 1, true), says)
	end
	local state = remembering(client, { woken = { "tidal" }, fresh = { "tidal" }, offer = { "leeching", "duelist", "stores" } })
	client.receive("Meta", state)
	client.module("ClimbPanel").open(2)
	has(client, "ANOTHER FLOOR")
	has(client, "Next climb: Bottle Rocket")
	-- One boss more to teach, and only that one.
	has(client, "Bosses that learned from you: 1 of 9")
	state.mastery.b.tidal = 1
	state.mastery.b.blind = 1
	client.receive("Meta", state)
	client.module("Panel").refresh()
	has(client, "Bosses that learned from you: 2 of 9")
	has(client, Waking.LESSONS.tidal)
	lacks(client, Waking.LESSONS.blind)
end)

test("A floor that opened by a deed has its own place in the tower, and only then", function()
	local client = open({ Level = 12 })
	local Waking, Icons = client.shared("Waking"), client.module("Icons")
	client.receive("Meta", remembering(client))
	client.module("ClimbPanel").open(2)
	lacks(client, "opened for you")
	for _, place in Waking.places do
		assert(Icons.has(place.id), `{place.id} has a picture`)
		lacks(client, Waking.LESSONS[place.id])
	end
	client.receive("Meta", remembering(client, { woken = { "theatre" }, fresh = { "theatre" } }))
	client.module("Panel").refresh()
	has(client, "A floor opened for you")
	has(client, "The Keepers' Theatre")
	has(client, "Your next climb goes through it")
	has(client, "Awake in your tower: 0 of 30")
	client.receive("Meta", remembering(client, { woken = { "theatre", "observatory" } }))
	client.module("Panel").refresh()
	has(client, "Floors that opened for you")
	has(client, "Three relics came with it")
end)

test("The wall of deeds: how far along, what is done, and three pins", function()
	local client = open({ Level = 12 })
	client.server("Hearth").build()
	client.module("TowerTabs").start()
	client.receive("Meta", remembering(client, nil, { counts = { lamplighter = 41 }, done = { dancer = true }, pins = { "bombardier" } }))
	client.module("ClimbPanel").open(3)
	has(client, "1 of 17 deeds done")
	has(client, "41 / 100")
	has(client, "Open to you")
	assert(named(client, "Pin_dancer") == nil, "a deed done needs no pin")
	assert(named(client, "Pin_bombardier").Text == "Pinned")
	signalOf(named(client, "Pin_lamplighter"), "Activated").fire()
	local sent = lastAsk("Meta")
	assert(sent.op == "pin" and sent.id == "lamplighter")
	local stones, lit = 0, 0
	for _, item in client.workspace:GetDescendants() do
		if item.Name == "DeedStone" then
			stones += 1
			lit += if item.Material == roblox.Enum.Material.Neon then 1 else 0
		end
	end
	assert(stones == 17 and lit == 1, `{stones} stones, {lit} lit`)
end)

test("The Calling tab: what is open can be chosen, the rest says how to open it", function()
	local client = open({ Level = 12 })
	local state = remembering(client, nil, { counts = { bombardier = 13 }, done = { dancer = true } })
	state.calling = "dancer"
	client.receive("Meta", state)
	client.module("ClimbPanel").open(1)
	has(client, "You climb as: <b>Dancer</b>")
	client.module("Panel").close()
	client.module("ClimbPanel").open(4)
	for _, calling in client.shared("Callings").list do
		has(client, calling.name)
		has(client, calling.gives)
		assert(client.module("Icons").has("calling_" .. calling.id), `{calling.id} has a picture`)
	end
	has(client, "Fell 20 foes with bombs (13 of 20)")
	has(client, "CHOSEN")
	assert(not named(client, "Calling_bombardier"):IsA("TextButton"), "a closed one is no button")
	signalOf(named(client, "Calling_spark"), "Activated").fire()
	local sent = lastAsk("Meta")
	assert(sent.op == "calling" and sent.id == "spark")
end)

test("Pinned deeds are on the screen during a climb", function()
	local client = climbing(800, 360, { Pins = "lamplit_choir:4,dancer:0" })
	has(client, "Relight 10 lanterns in one climb")
	has(client, "4/10")
	has(client, "Clear a floor without being hurt")
	client.set(client.player, "Pins", "dancer:0")
	lacks(client, "4/10")
end)

test("The map marks what waits, and lets the mark go when it is beaten", function()
	local client = climbing(845, 376)
	local function count(): number
		local n = 0
		for _, item in client.gui.EmberkeepMap:GetDescendants() do
			n += if item.Name == "Mark" then 1 else 0
		end
		return n
	end
	local V = roblox.Vector3.new
	client.receive("Map", {
		op = "floor",
		floor = 2,
		origin = V(0, 0, 0),
		cell = 40,
		rooms = {
			{ id = "a", t = "start", cells = { { 0, 0 } } },
			{ id = "b", t = "combat", cells = { { 1, 0 } }, m = "champion" },
			{ id = "c", t = "combat", cells = { { 2, 0 } }, m = "grudge" },
		},
		portals = {},
	})
	client.stand(V(20, 0, 20))
	assert(count() == 2, `{count()} marks`)
	client.module("MapView").toggle()
	has(client, "champion")
	has(client, "grudge")
	client.receive("Map", { op = "unmark", id = "b" })
	client.stand(V(21, 0, 20))
	client.module("MapView").toggle()
	client.stand(V(22, 0, 20))
	assert(count() == 2, "one small, one on the big map")
end)

test("A fight's own line, a feat, and a tuned relic are on the screen", function()
	local client = climbing(1280, 720)
	local runState = client.storage.RunState
	client.set(runState, "Remaining", 4)
	has(client, "4 little troubles remain")
	client.set(runState, "Task", "Wave 2 of 3  ·  4 left")
	has(client, "Wave 2 of 3")
	client.set(runState, "Task", nil)
	has(client, "4 little troubles remain")
	client.set(client.player, "Pins", "gambler:0")
	client.set(client.player, "Feat", "Relight 6 lanterns|2|6")
	has(client, "Relight 6 lanterns")
	has(client, "2/6")
	client.set(client.player, "Feat", nil)
	lacks(client, "Relight 6 lanterns")
	client.set(client.player, "Relics", "warm_wax,quick_wick")
	assert(not named(client, "Tuned"), "nothing is tuned")
	client.set(client.player, "Tuned", "warm_wax")
	assert(named(client, "Tuned"), "the Tinker's mark")
end)

test("People speak over their heads, look at you, and hang signs over two stairs", function()
	local client = open({ Level = 12, InRun = true })
	client.module("People").start()
	local V = roblox.Vector3.new
	local Figures = client.shared("Figures")
	local everyone = { "merchant" }
	for _, person in client.shared("Folk").list do
		table.insert(everyone, person.id)
	end
	local figure
	for i, who in everyone do
		figure = Figures.build(who, roblox.CFrame.new(i * 10, 0, 0), client.workspace)
		assert(figure.PrimaryPart and figure:FindFirstChild("Eye"), `{who} has a face`)
		for _, piece in figure:GetDescendants() do
			if piece:IsA("BasePart") then
				local at = piece.CFrame.Position
				assert(at.Y > -0.1 and at.Y < 9, `{who}'s {piece.Name} is {at.Y} up`)
			end
		end
		if who ~= "merchant" then
			assert(Figures.corner(who, roblox.CFrame.new(i * 10, 0, 0), client.workspace), `{who} has somewhere to work`)
		end
	end
	local eye = figure:FindFirstChild("Eye")
	local before = eye.CFrame.Position
	for _ = 1, 8 do
		client.stand(V(76, 3, -4))
	end
	assert((eye.CFrame.Position - before).Magnitude > 0.2, "they turn to look")
	client.receive(
		"Notify",
		{ kind = "say", title = "The Old Warden", line = "A rule kept.", color = roblox.Color3.new(1, 1, 1), figure = figure }
	)
	has(client, "A rule kept.")
	for _ = 1, 40 do
		client.stand(V(76, 3, -4))
	end
	lacks(client, "A rule kept.")
	local stair = Instance.new("Part")
	stair.Name = "Stair"
	stair:SetAttribute("Way", "The Kiln|Swarming|30 coins")
	stair:AddTag("Way")
	local foot = Instance.new("Attachment")
	foot.Name = "PromptPoint"
	foot.Parent = stair
	stair.Parent = client.workspace
	client.stand(V(0, 3, 0))
	client.stand(V(0, 3, 0))
	client.stand(V(0, 3, 0))
	has(client, "The Kiln")
	has(client, "30 coins")
	stair.Parent = nil
	client.stand(V(0, 3, 0))
	client.stand(V(0, 3, 0))
	client.stand(V(0, 3, 0))
	lacks(client, "The Kiln")
end)

test("The Hearth has only the people this player has freed", function()
	local client = open({ Level = 12 })
	client.module("People").start()
	local V = roblox.Vector3.new
	local spots = client.server("Hearth").FOLK
	for who, at in spots do
		local spot = Instance.new("Part")
		spot.Size = V(1, 0.2, 1)
		spot.CFrame = roblox.CFrame.new(at)
		spot:SetAttribute("Who", who)
		spot:AddTag("FolkSpot")
		spot.Parent = client.workspace
	end
	client.receive("Meta", stateOf(client, { folk = { freed = { "nurse" } } }))
	for _ = 1, 4 do
		client.stand(spots.nurse + V(0, 3, -6))
	end
	local home = client.workspace:FindFirstChild("FreedFolk")
	local count = 0
	for _, child in home:GetChildren() do
		count += if child.Name == "Figure" then 1 else 0
	end
	assert(count == 1, `{count} people`)
	has(client, client.shared("Folk").byId.nurse.home)
end)

test("Mice run from you, and the cat follows whom it likes", function()
	local client = open({ Level = 12, InRun = true })
	local critters = client.module("Critters")
	critters.start()
	local V = roblox.Vector3.new
	local run, geometry = Instance.new("Folder"), Instance.new("Folder")
	run.Name, geometry.Name = "Run", "Geometry"
	geometry.Parent, run.Parent = run, client.workspace
	local rooms = {}
	for i = 0, 7 do
		table.insert(rooms, { id = `{i},0`, t = "combat", cells = { { i, 0 } } })
	end
	client.receive("Map", { op = "floor", floor = 1, origin = V(0, 0, 0), cell = 48, rooms = rooms, portals = {} })
	task.wait(1.1)
	assert(#critters.mice > 0, "somebody lives here")
	local mouse = critters.mice[1]
	client.stand(mouse.home + V(60, 3, 0))
	assert(mouse.state ~= "gone")
	for _ = 1, 12 do
		client.stand(mouse.at + V(4, 3, 0))
	end
	assert(mouse.state == "gone", `it hid: {mouse.state}`)
	client.set(client.storage.RunState, "Cat", 1)
	for _ = 1, 4 do
		client.stand(V(200, 3, 24))
	end
	local cat = critters.cat()
	assert(cat, "a cat")
	table.clear(critters.mice)
	for i = 1, 60 do
		client.stand(V(200 + math.min(i, 30), 3, 24))
	end
	local gap = (cat.at - V(230, 0, 24)).Magnitude
	assert(gap < 14, `it follows: {gap}`)
	client.set(client.player, "InRun", false)
	assert(#critters.mice == 0 and critters.cat() == nil, "they stay behind")
end)

test("The title meets someone who has just opened the game, and lets go of everything", function()
	arrivedWith = { kind = "home" }
	local client = climbing(1280, 720, { InRun = false })
	local Title = client.module("Title")
	assert(not Title.justArrived(), "back from a climb: straight in")
	arrivedWith = nil
	assert(Title.justArrived())
	local camera = client.workspace.CurrentCamera
	local own = roblox.CFrame.new(1, 2, 3)
	camera.CFrame = own
	local opened = 0
	Title.show({
		{ text = "Enter the Hearth" },
		{
			text = "Climb",
			open = function()
				opened += 1
			end,
		},
	})
	outlined(client.gui.EmberkeepTitle)
	assert(Title.isOpen() and not client.gui.EmberkeepHud.Enabled and not client.gui.EmberkeepMenuBar.Enabled)
	-- News that comes meanwhile waits for the HUD.
	client.receive("Notify", { title = "Level up", line = "", kind = "small" })
	local function frame(dt: number)
		for _, name in { "EmberkeepTitleBefore", "EmberkeepTitleAfter" } do
			if client.steps[name] then
				client.steps[name](dt)
			end
		end
	end
	frame(0.1)
	assert((camera.CFrame.Position - Title.EYE.Position).Magnitude < 3, "by the fire")
	for _, item in client.gui.EmberkeepTitle:GetDescendants() do
		if item:IsA("TextButton") and item.Text == "Climb" then
			signalOf(item, "Activated").fire()
			signalOf(item, "Activated").fire() -- a double tap
		end
	end
	assert(not Title.isOpen())
	for _ = 1, 30 do
		frame(0.1)
	end
	assert(opened == 1, "opened what was chosen, once")
	assert((camera.CFrame.Position - own.Position).Magnitude < 0.01, "the player's own camera again")
	assert(next(client.steps) == nil, "nothing left running")
	assert(client.gui.EmberkeepHud.Enabled and client.gui.EmberkeepMenuBar.Enabled)
	assert(not client.gui:FindFirstChild("EmberkeepTitle"))
	has(client, "Level up")
end)

test("What you can do where you stand is on a plate, and a tap does it", function()
	local client = climbing(845, 376)
	local Prompts = client.module("Prompts")
	local busy = false
	Prompts.setBlockedCheck(function()
		return busy
	end)
	local early = Instance.new("ProximityPrompt")
	early.Parent = client.workspace
	Prompts.start()
	assert(early.Style.Name == "Custom", "Roblox's own bubble stays away")
	local late = Instance.new("ProximityPrompt")
	late.ObjectText, late.ActionText, late.HoldDuration = "Chest", "Open", 0.3
	late.Parent = client.workspace
	signalOf(client.workspace, "DescendantAdded").fire(late)
	assert(late.Style.Name == "Custom")
	local plate = client.gui.EmberkeepInteract.Interact
	assert(not plate.Visible)
	signalOf(client.root, "promptShown").fire(late, roblox.Enum.ProximityPromptInputType.Touch)
	assert(plate.Visible)
	has(client, "Chest")
	has(client, "Hold  ·  Open")
	outlined(client.gui.EmberkeepInteract)
	reachable(client, 845, 376, "The plate")
	signalOf(plate, "InputBegan").fire({ UserInputType = roblox.Enum.UserInputType.Touch })
	assert(sent[#sent].event == "InputHoldBegin" and sent[#sent].args[1] == "Open")
	signalOf(client.root, "inputEnded").fire({ UserInputType = roblox.Enum.UserInputType.Touch })
	assert(sent[#sent].event == "InputHoldEnd")
	busy = true
	signalOf(client.root, "rendered").fire(1)
	assert(not plate.Visible, "not over an open screen")
	busy = false
	signalOf(client.root, "rendered").fire(1)
	assert(plate.Visible)
	signalOf(client.root, "promptHidden").fire(late)
	assert(not plate.Visible)
	local Input = roblox.Enum.ProximityPromptInputType
	assert(Prompts.how(Input.Keyboard, "E", 0) == "Press E" and Prompts.how(Input.Gamepad, "ButtonX", 1) == "Hold X")
end)

-- Where a hand-placed piece of the HUD lands on the screen: left, top, right, bottom.
local function landing(item, w: number, h: number): (number, number, number, number, number)
	local x, y, pw, ph, scale = 0, 0, w, h, 1
	if item.Parent:IsA("GuiObject") then
		local r, b
		x, y, r, b, scale = landing(item.Parent, w, h)
		pw, ph = r - x, b - y
	end
	local own = item:FindFirstChildOfClass("UIScale")
	local mine = scale * if own then own.Scale else 1
	local at, size, anchor = item.Position, item.Size, item.AnchorPoint
	local wide = size.X.Scale * pw + size.X.Offset * mine
	local high = size.Y.Scale * ph + size.Y.Offset * mine
	local left = x + at.X.Scale * pw + at.X.Offset * scale - anchor.X * wide
	local top = y + at.Y.Scale * ph + at.Y.Offset * scale - anchor.Y * high
	return left, top, left + wide, top + high, mine
end

test("The HUD shows a gathering wick, a second book and cracked relics", function()
	local client = climbing(800, 360, { Relics = "warm_wax,twin_flame,storm_kite" })
	local function lights()
		local shown, lit = 0, 0
		for _, item in client.gui:GetDescendants() do
			if item.Name == "Charge" and item.Visible then
				shown += 1
				lit += if item.BackgroundTransparency == 0 then 1 else 0
			end
		end
		return shown, lit
	end
	local function faded()
		local n = 0
		for _, item in client.gui:GetDescendants() do
			if item.Name == "Relic" and item.BackgroundTransparency > 0.5 then
				n += 1
			end
		end
		return n
	end
	assert(lights() == 0 and faded() == 0)
	client.set(client.player, "Charge", 3)
	local shown, lit = lights()
	assert(shown == 5 and lit == 3, `{shown} lights, {lit} lit`)
	client.set(client.player, "Charge", nil)
	assert(lights() == 0)
	client.set(client.player, "SecondBook", "Drowned Almanac")
	has(client, `{client.player:GetAttribute("BookName")} & Drowned Almanac`)
	client.set(client.player, "Cracked", "twin_flame")
	assert(faded() == 1, `{faded()} relics faded`)
end)

test("The HUD's pieces stay on the screen and off each other, on phones too", function()
	for _, view in { { 1280, 720 }, { 1920, 1080 }, { 1024, 768 }, { 845, 376 }, { 800, 360 }, { 740, 360 } } do
		local w, h = view[1], view[2]
		local client = climbing(w, h)
		local pieces = {}
		for _, item in client.gui:GetDescendants() do
			if
				item:IsA("GuiObject")
				and table.find(
					{ "HudSlab", "MiniMap", "RunMenu", "fire", "jump", "dash", "item", "bomb", "view", "ping", "chat" },
					item.Name
				)
			then
				table.insert(pieces, item)
			end
		end
		assert(#pieces == 11, `{#pieces} pieces`)
		for i, a in pieces do
			local l, t, r, b = landing(a, w, h)
			assert(l >= 0 and t >= 0 and r <= w and b <= h, `{a.Name} leaves a {w}x{h} screen: {l} {t} {r} {b}`)
			for j = i + 1, #pieces do
				local other = pieces[j]
				local l2, t2, r2, b2 = landing(other, w, h)
				local apart
				if a:GetAttribute("Round") and other:GetAttribute("Round") then
					local dx, dy = (l + r - l2 - r2) / 2, (t + b - t2 - b2) / 2
					apart = math.sqrt(dx * dx + dy * dy) >= (r - l + r2 - l2) / 2
				else
					apart = r <= l2 or r2 <= l or b <= t2 or b2 <= t
				end
				assert(apart, `{a.Name} and {other.Name} overlap at {w}x{h}`)
			end
		end
	end
end)

test("The HUD and its buttons are 15% larger than the original's canvas", function()
	local client = climbing(1280, 720)
	local checked = 0
	for _, item in client.gui:GetDescendants() do
		if table.find({ "HudSlab", "MiniMap", "MenuBar" }, item.Name) then
			checked += 1
			local scale = item:FindFirstChildOfClass("UIScale").Scale
			assert(math.abs(scale - 1.15) < 1e-3, `{item.Name} is drawn at {scale}`)
		end
	end
	assert(checked == 3, `{checked} pieces`)
end)

for _, failure in failures do
	print(`FAIL {failure.name}\n     {failure.err}`)
end
print(`{passed} passed, {#failures} failed`)
process.exit(if #failures == 0 then 0 else 1)
