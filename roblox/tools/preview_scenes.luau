-- What tools/preview.luau can draw. Each scene opens the real screens in
-- some state and hands back the client.

local roblox = require("@lune/roblox")
local task = require("@lune/task")

local Scenes = {}

-- Lanterns, by where they show on a 1280 x 720 screen: x, y, how far away
-- (which sets how wide they reach) and how bright.
local function lamps(client, w: number, h: number, list: { { number } })
	for _, l in list do
		local part = roblox.Instance.new("Part")
		part.Anchored = true
		part.CFrame = roblox.CFrame.new(l[1] / 1280 * w, l[2] / 720 * h, l[3])
		local light = roblox.Instance.new("PointLight")
		light.Range = 24
		light.Brightness = l[4]
		light.Color = roblox.Color3.fromRGB(255, 197, 139)
		light.Parent = part
		part.Parent = client.workspace
	end
end

local ROOM = { { 1085, 350, 36, 1.5 }, { 300, 120, 44, 1.2 } }
local HALL = { { 715, 380, 30, 2 }, { 640, 330, 40, 1 } }

local function start(rig, w: number, h: number, attributes, lights)
	local client = rig.newClient(attributes)
	client.workspace.CurrentCamera.ViewportSize = roblox.Vector2.new(w, h)
	lamps(client, w, h, lights)
	client.module("Lamplight").start()
	client.module("Motion").start()
	for _, name in { "Menus", "Panel", "Hud", "MapView" } do
		client.module(name).start()
	end
	client.module("MetaState").start()
	client.module("EventsPanel").start()
	local MenuBar = client.module("MenuBar")
	for i, label in { "Climb", "Tree", "Satchel", "Quests", "Events", "Shop", "Guild", "More" } do
		MenuBar.add({
			key = string.lower(label),
			label = label,
			order = i,
			open = function() end,
			dot = function()
				return label == "Quests"
			end,
		})
	end
	MenuBar.start(function() end)
	if not attributes.InRun then -- the party's strip stays in the Hearth
		client.module("PartyHud").setBlockedCheck(client.module("Panel").isOpen)
		client.module("PartyHud").start(function() end, function() end)
	end
	return client
end

local RUN = {
	Level = 14,
	InRun = true,
	HP = 5,
	MaxHP = 8,
	Coins = 42,
	Kindle = 2,
	Sparks = 1,
	Keys = 1,
	Bombs = 2,
	Wards = 1,
	Shield = 3,
	BookName = "Scorching Moth",
	BookColor = roblox.Color3.fromHex("ff8a5c"),
	Relics = "warm_wax,twin_flame",
	Active = "ember_flask",
	Pins = "lamplit_choir:4,comet_stride:0,bombardier:13",
}
local HOME = {
	Level = 34,
	Embers = 1240,
	Glimmers = 180,
	Marks = 60,
	Runs = 9,
	Wins = 4,
	LevelXP = 420,
	LevelNeed = 900,
	Title = "Lantern Bearer",
	HeatUnlocked = 6,
	HeatChoice = 2,
}

local function run(rig, w, h, changes)
	local attributes = table.clone(RUN) :: any
	for k, v in changes or {} do
		attributes[k] = v
	end
	return start(rig, w, h, attributes, ROOM)
end

local function home(rig, w, h)
	local client = start(rig, w, h, table.clone(HOME), HALL)
	local Quests = client.shared("Quests")
	local ctx = { heatUnlocked = 6 }
	local daily, weekly = Quests.dailyFor(1, 1, ctx), Quests.weeklyFor(1, 1, ctx)
	for i, quest in daily do
		quest.progress = math.floor(quest.need * i / 3)
		quest.done = i == 3
	end
	local s = rig.stateOf(client, {
		wins = 1,
		mastery = { b = { cellar = 3, cistern = 1, stores = 1 } },
		waking = {
			woken = { "tethered", "grand_mimic", "haunted", "mimic", "angler", "stores", "theatre", "observatory" },
			fresh = { "stores", "theatre" },
			offer = { "mirrored", "duelist", "doorkeeper" },
			grudge = {
				name = "Old Tamsin Who Waited",
				kind = "charger",
				boss = false,
				floor = 2,
				book = "",
				relics = { "warm_wax", "twin_flame" },
				wins = 2,
			},
		},
		deeds = {
			counts = { lamplighter = 41, bombardier = 13, lamplit_choir = 6 },
			done = { wax_twin = true, observatory = true, theatre = true, dancer = true, waxwright = true, warden = true },
			pins = { "lamplighter", "lamplit_choir" },
		},
		calling = "dancer",
		daily = daily,
		weekly = weekly,
		heatUnlocked = 6,
		boxReady = true,
		boxesOpened = 9,
		embers = 1240,
	})
	s.season.light, s.season.claimed = 1240, 3
	client.receive("Meta", s)
	return client
end

function Scenes.hud(rig, w, h)
	local client = run(rig, w, h)
	client.set(client.storage.RunState, "BossName", "The Hoarfrost Archivist")
	client.set(client.storage.RunState, "BossMaxHP", 100)
	client.set(client.storage.RunState, "BossHP", 62)
	return client
end

-- A relic's card, with what it does to a book, if one is held.
local function relicCard(client, id, book)
	local relic = client.shared("Relics").byId[id]
	local says, good = client.shared("Gauge").line(book, id, { relics = {}, coins = 60, hp = 4 })
	return {
		name = relic.name,
		description = relic.description,
		rarity = relic.rarity,
		tag = relic.tag,
		color = client.shared("Relics").RARITY_COLOR[relic.rarity],
		says = says,
		good = good,
	}
end

function Scenes.greats(rig, w, h)
	local book = nil
	local client = run(rig, w, h)
	book = client.shared("Forge").starters(21)[2]
	client.receive("Offer", {
		kind = "relic",
		key = "great:1",
		title = "Choose a Great Relic",
		line = "You can carry only one. It changes how you play from here on.",
		options = { relicCard(client, "moth_queen", book), relicCard(client, "comet_stride", book), relicCard(client, "orbit_heart", book) },
	})
	return client
end

-- The most a choice can hold: a boss's three, one for Treasure Sense and a
-- Gambler's, face down.
function Scenes.gamble(rig, w, h)
	local client = run(rig, w, h)
	local book = client.shared("Forge").starters(21)[2]
	local options = {}
	for _, id in { "short_fuse", "warm_wax", "backwards_ink", "shattered_star" } do
		table.insert(options, relicCard(client, id, book))
	end
	table.insert(options, {
		name = "Face down",
		description = "It could be anything. Rare ones like to hide.",
		rarity = "unknown",
		tag = "THE GAMBLE",
		color = client.shared("Callings").byId.gambler.color,
		take = "Turn it over",
	})
	client.receive("Offer", { kind = "relic", key = "boss:1", title = "Choose a relic", options = options })
	return client
end

-- Holding a Charged Wick, with two books' worth of name and two relics
-- cracked by a Glass Sun.
-- A fight that asks for something, with a foretold feat under it.
function Scenes.fight(rig, w, h)
	local client = run(rig, w, h)
	client.set(client.storage.RunState, "Task", "Lanterns lit 2 of 4  ·  5 in the dark")
	client.set(client.player, "Feat", "Win 3 fights without a scratch|1|3")
	local first = string.split(client.player:GetAttribute("Relics") or "", ",")[1]
	client.set(client.player, "Tuned", first)
	return client
end

-- What someone you freed has for you: here the Tinker, with three relics.
function Scenes.folk(rig, w, h)
	local client = run(rig, w, h)
	local Folk, Relics = client.shared("Folk"), client.shared("Relics")
	local options = {}
	for _, relic in Relics.list do
		local better = Folk.tuning(relic.id)
		if better and #options < 3 then
			table.insert(options, {
				name = relic.name,
				description = better,
				take = "Tune this one",
				says = "HALF AS STRONG AGAIN",
				good = 1,
				color = Relics.RARITY_COLOR[relic.rarity],
			})
		end
	end
	client.receive("Offer", {
		kind = "folk",
		key = "folk:tinker:1",
		title = "The Tinker",
		line = "Which one shall she work on? She does one a climb.",
		options = options,
	})
	return client
end

function Scenes.charge(rig, w, h)
	return run(rig, w, h, {
		Charge = 3,
		SecondBook = "Drowned Almanac",
		Relics = "warm_wax,twin_flame,glass_sun,moth_wings,charged_wick",
		Cracked = "twin_flame,moth_wings",
		DashCharges = 2,
	})
end

function Scenes.relics(rig, w, h)
	local client = run(rig, w, h)
	local book = client.shared("Forge").starters(21)[2]
	local function option(id)
		return relicCard(client, id, book)
	end
	client.receive("Offer", {
		kind = "relic",
		key = "1",
		title = "Choose a relic",
		options = { option("burning_glass"), option("heavy_ember"), option("lucky_penny") },
	})
	return client
end

function Scenes.draft(rig, w, h)
	local client = run(rig, w, h)
	local Relics = client.shared("Relics")
	local options = {}
	for i, relic in Relics.list do
		if i % 9 == 1 and #options < 5 then
			table.insert(options, {
				name = relic.name,
				description = relic.description,
				rarity = relic.rarity,
				tag = relic.tag,
				color = Relics.RARITY_COLOR[relic.rarity],
			})
		end
	end
	client.receive("Offer", { kind = "relic", key = "draft:1", title = "Relic draft · 1 of 3", options = options })
	return client
end

-- Living books cast on their cards: lets them, for a while.
local function cast(rig, client, seconds: number)
	for _ = 1, math.floor(seconds * 30) do
		rig.signalOf(client.root, "rendered").fire(1 / 30)
	end
end

local function bookCard(book, note: string?)
	return {
		id = book.id,
		name = book.name,
		element = book.element,
		color = book.color,
		pattern = book.pattern,
		kind = book.kind,
		description = book.description,
		damage = book.damage,
		cooldown = book.cooldown,
		suits = book.suits,
		note = note,
	}
end

function Scenes.books(rig, w, h)
	local client = run(rig, w, h, { BookName = "" })
	local options = {}
	for i, book in client.shared("Forge").starters(21) do
		options[i] = bookCard(book, if i == 2 then "From your shelf · path" else nil)
	end
	client.receive("Offer", { kind = "book", key = "1", title = "Choose your spellbook", options = options })
	cast(rig, client, 2.2)
	return client
end

function Scenes.page(rig, w, h)
	local client = run(rig, w, h)
	local Pages, Woven = client.shared("Pages"), client.shared("Woven")
	local book = client.shared("Forge").starters(24)[2]
	local page, after = Pages.find("preview:4", book)
	local function side(b)
		return { id = b.id, name = b.name, color = b.color, say = Woven.say(page.line, b.lines[page.line]) }
	end
	client.receive("Offer", {
		kind = "page",
		key = "page:1",
		title = "A torn page",
		line = page.line,
		lineName = Woven.LINE_NAMES[page.line],
		says = Pages.say(page),
		before = side(book),
		after = side(after),
		boost = 4,
		coins = 10,
		friends = { { userId = 5, name = "WispyMarrow" }, { userId = 6, name = "Bo" } },
		options = {},
	})
	cast(rig, client, 2.6)
	return client
end

function Scenes.bargain(rig, w, h)
	local client = run(rig, w, h)
	local options = {}
	for i, name in { "Hollow Crown", "Widow's Wick", "Grave Moth" } do
		table.insert(options, {
			name = name,
			tag = "Dark · Power",
			description = "Every kill makes your spells 8% stronger until you leave the room, up to 80%.",
			curse = "Thin Wax: you hold one heart fewer.",
			trial = "Trial of Silence: clear the next room without being struck.",
			color = roblox.Color3.fromHex(({ "b98ae0", "da9b80", "cdb6ef" })[i]),
		})
	end
	local dark = client.shared("Forge").write(5, 3, 1)
	options[2].name, options[2].description, options[2].book = dark.name, dark.description, dark.id
	client.receive("Offer", { kind = "bargain", key = "1", title = "Death's bargain", options = options })
	cast(rig, client, 2)
	return client
end

function Scenes.results(rig, w, h, extra)
	local client = run(rig, w, h)
	local Pages, Woven = client.shared("Pages"), client.shared("Woven")
	local book, lines = client.shared("Forge").starters(24)[2], {}
	for i, line in Woven.PAGES do
		local page = Pages.of(book, line)
		lines[i] = { line = line, name = Woven.LINE_NAMES[line], says = Pages.say(page), page = Pages.write(page) }
	end
	local message = {
		shelf = { lines = lines, kept = lines[3].page, keptSays = lines[3].says },
		won = false,
		mode = "climb",
		floor = "The Ashen Kiln",
		floorNumber = 3,
		lastFloor = 5,
		seconds = 854,
		cause = "a Clinker",
		lines = {
			{ label = "Rooms cleared", xp = 140 },
			{ label = "Foes defeated", xp = 96 },
			{ label = "First Light", xp = 236 },
			{ label = "Bosses", embers = 60 },
		},
		xp = 472,
		embers = 118,
		levelBefore = 13,
		levelAfter = 14,
		unlocks = { "Twin Flame joins the relic pool" },
		discoveries = { "Warm Wax" },
		recap = { bestHit = 84, bestChain = 4, kills = 48, rooms = 14, downs = 1 },
		build = {
			book = "Scorching Moth",
			color = roblox.Color3.fromHex("ff8a5c"),
			roots = { "Ember" },
			relics = { "warm_wax", "twin_flame" },
		},
		party = {},
		goal = { kind = "quest", title = "Two foes from a finished quest", line = "Defeat 2 more foes to finish today's quest." },
		autoReturn = 60,
	}
	for k, v in extra or {} do
		message[k] = v
	end
	client.receive("Results", message)
	return client
end

-- The first page after a climb: a grudge, a deed and three cards.
local CHANGED = {
	wake = { "mirrored", "grand_mimic", "pilferer" },
	grudge = {
		name = "Grizzock of the Third Step",
		kind = "a clinker",
		boss = false,
		floor = 3,
		wins = 2,
		took = { "Warm Wax", "Twin Flame" },
		book = "Scorching Moth",
	},
	deeds = { "lamplit_choir", "theatre" },
}
function Scenes.wake(rig, w, h)
	return Scenes.results(rig, w, h, CHANGED)
end

function Scenes.woken(rig, w, h)
	local client = Scenes.results(rig, w, h, { wake = { "haunted", "duelist", "bellringer" } })
	for _, item in client.gui:GetDescendants() do
		if item.Name == "Wake_duelist" then
			rig.signalOf(item, "Activated").fire()
		end
	end
	return client
end

function Scenes.wake2(rig, w, h)
	return Scenes.results(rig, w, h, { wake = { "tethered", "kegmaster", "swarm_mother" } })
end

function Scenes.floors(rig, w, h)
	return Scenes.results(rig, w, h, { wake = { "tidal", "burnt", "blind" } })
end

function Scenes.wake3(rig, w, h)
	return Scenes.results(rig, w, h, { wake = { "leeching", "blinking", "stormbound" } })
end

-- Felled on the first floor: nothing wakes, but someone remembers.
function Scenes.grudge(rig, w, h)
	return Scenes.results(rig, w, h, { grudge = CHANGED.grudge })
end

-- The whole map, with what waits where.
function Scenes.map(rig, w, h)
	local client = run(rig, w, h)
	local FloorGen = client.shared("FloorGen")
	local plan = FloorGen.generate(83, 3)
	local rooms, portals = {}, {}
	local marks = { "champion", "grudge", "woken" }
	for i, id in plan.order do
		local cells = {}
		for _, c in plan.rooms[id].cells do
			table.insert(cells, { c.x, c.z })
		end
		local mark = nil
		if plan.rooms[id].type == "combat" and i > 1 then
			mark = table.remove(marks, 1)
		end
		table.insert(rooms, { id = id, t = plan.rooms[id].type, cells = cells, m = mark })
	end
	for id, portal in plan.portals do
		table.insert(
			portals,
			{ id = id, x = portal.cell.x, z = portal.cell.z, dx = portal.dir.x, dz = portal.dir.z, a = portal.a, b = portal.b }
		)
	end
	client.receive("Map", { op = "floor", floor = 2, origin = roblox.Vector3.zero, cell = 40, rooms = rooms, portals = portals })
	for i, room in rooms do
		if i <= 5 and room.t ~= "secret" then
			client.stand(roblox.Vector3.new((room.cells[1][1] + 0.5) * 40, 0, (room.cells[1][2] + 0.5) * 40))
		end
	end
	client.module("MapView").toggle()
	return client
end

-- The results, scrolled down to the shelf.
function Scenes.shelf(rig, w, h)
	local client = Scenes.results(rig, w, h)
	for _, item in client.gui:GetDescendants() do
		if item.ClassName == "ScrollingFrame" and item:IsDescendantOf(client.gui.EmberkeepMenus) then
			item.CanvasPosition = roblox.Vector2.new(0, 300)
		end
	end
	return client
end

-- Beside the reliquary, on a phone or with a keyboard.
function Scenes.interact(rig, w, h)
	local client = run(rig, w, h)
	client.module("Prompts").start()
	local prompt = roblox.Instance.new("ProximityPrompt")
	prompt.ObjectText, prompt.ActionText, prompt.HoldDuration = "Reliquary", "Choose a relic", 0
	prompt.Style = roblox.Enum.ProximityPromptStyle.Custom
	prompt.Parent = client.workspace
	rig.signalOf(client.root, "promptShown").fire(prompt, roblox.Enum.ProximityPromptInputType.Keyboard)
	client.module("Hud").notify({ title = "The Ashen Kiln", line = "Everything here has been burning a long time.", kind = "floor" })
	return client
end

function Scenes.title(rig, w, h)
	local client = home(rig, w, h)
	local lines = {}
	for i, text in { "Enter the Hearth", "Climb the tower", "Climb together", "Journal", "Settings" } do
		lines[i] = { text = text }
	end
	client.module("Title").show(lines)
	return client
end

local function panel(name: string, tab: number?)
	return function(rig, w, h)
		local client = home(rig, w, h)
		client.module(name).open(tab)
		return client
	end
end

function Scenes.lobby(rig, w, h)
	return home(rig, w, h)
end

Scenes.climb = panel("ClimbPanel")
Scenes.tower = panel("ClimbPanel", 2)
Scenes.deeds = panel("ClimbPanel", 3)
Scenes.callings = panel("ClimbPanel", 4)
Scenes.quests = panel("QuestsPanel", 1)
Scenes.calendar = panel("QuestsPanel", 3)
Scenes.events = panel("EventsPanel", 1)
Scenes.pass = panel("EventsPanel", 2)
Scenes.shop = panel("ShopPanel", 1)
Scenes.satchel = panel("SatchelPanel", 2)
Scenes.settings = panel("MorePanel", 2)
Scenes.guild = panel("GuildPanel")
Scenes.friends = panel("FriendsPanel", 1)
Scenes.tree = panel("TreePanel")

return Scenes
