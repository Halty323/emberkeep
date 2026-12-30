--!nonstrict
-- One climb: builds the seeded floor, follows the party from room to room,
-- slams the doors when a fight starts and opens them when it ends, runs the
-- boss, handles falling and rekindling, and pays out at the end.
--
-- A climb runs in a reserved server of its own when published. In Studio
-- there is no teleporting, so the Hearth starts the climb in the same server
-- (built far from the lobby) and sends players back when it ends.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Calendar = require(Shared.Calendar)
local Callouts = require(Shared.Callouts)
local Climbs = require(Shared.Climbs)
local Config = require(Shared.Config)
local Dashes = require(Shared.Dashes)
local FightKinds = require(Shared.Fights)
local FloorGen = require(Shared.FloorGen)
local FolkRules = require(Shared.Folk)
local Floors = require(Shared.Floors)
local Forge = require(Shared.Forge)
local Layouts = require(Shared.Layouts)
local Net = require(Shared.Net)
local Pages = require(Shared.Pages)
local Parties = require(Shared.Parties)
local Progression = require(Shared.Progression)
local RaidWings = require(Shared.RaidWings)
local Raids = require(Shared.Raids)
local Relics = require(Shared.Relics)
local Heat = require(Shared.Heat)
local Rng = require(Shared.Rng)
local Tree = require(Shared.Tree)
local Twists = require(Shared.Twists)
local Waking = require(Shared.Waking)
local Woven = require(Shared.Woven)

local Friends = require(script.Parent.Parent.Friends)
local GuildHall = require(script.Parent.Parent.GuildHall)
local Profiles = require(script.Parent.Parent.Profiles)
local Growth = require(script.Parent.Parent.Growth)
local Retention = require(script.Parent.Parent.Retention)
local Teleport = require(script.Parent.Parent.Teleport)
local Actives = require(script.Parent.Actives)
local Traits = require(script.Parent.Traits)
local TreePowers = require(script.Parent.TreePowers)
local Altar = require(script.Parent.Altar)
local Called = require(script.Parent.Called)
local Foes = require(script.Parent.Foes)
local Fights = require(script.Parent.Fights)
local Folk = require(script.Parent.Folk)
local Footing = require(script.Parent.Footing)
local Gallery = require(script.Parent.Gallery)
local Gifts = require(script.Parent.Gifts)
local Tricks = require(script.Parent.Tricks)
local Versions = require(script.Parent.Versions)
local Greats = require(script.Parent.Greats)
local Guests = require(script.Parent.Guests)
local Hazards = require(script.Parent.Hazards)
local Keepsakes = require(script.Parent.Keepsakes)
local Life = require(script.Parent.Life)
local Loot = require(script.Parent.Loot)
local Memory = require(script.Parent.Memory)
local PageStand = require(script.Parent.PageStand)
local Party = require(script.Parent.Party)
local Powers = require(script.Parent.Powers)
local Raid = require(script.Parent.Raid)
local Residue = require(script.Parent.Residue)
local Rules = require(script.Parent.Rules)
local Spells = require(script.Parent.Spells)
local Weaving = require(script.Parent.Weaving)
local WorldBuilder = require(script.Parent.WorldBuilder)
local Yard = require(script.Parent.Yard)

local RunDirector = {}

local runState = ReplicatedStorage:WaitForChild("RunState") :: Folder
local notify = Net.event("Notify")
local offerEvent = Net.event("Offer")
local resultsEvent = Net.event("Results")
local spellEvent = Net.event("Spell")
local shotEndEvent = Net.event("ShotEnd")
local hitsEvent = Net.event("Hits")
local fxEvent = Net.event("Fx")
local calloutEvent = Net.event("Callout")

local active = nil -- the climb on this server, if any
local returnToLobby: ((Player) -> ())? = nil

local function eachPlayer(run, fn: (Player) -> ())
	for _, climber in run.climbersList do
		if climber.player.Parent then
			fn(climber.player)
		end
	end
end

function RunDirector.announce(run, title: string, line: string, color: Color3?)
	eachPlayer(run, function(player)
		notify:FireClient(player, { title = title, line = line, color = color or Color3.fromHex("ffd9a0"), kind = "banner" })
	end)
end

function RunDirector.current()
	return active
end

-- Lanterns --------------------------------------------------------------

function RunDirector.relight(run, _room, lantern, climber)
	if lantern.burning then
		return
	end
	WorldBuilder.setLantern(lantern, true)
	lantern.litAt = os.clock()
	Spells.makeNoise(run, lantern.position, 1.5)
	if run.boss and run.boss.alive and run.boss.spec.onRelight then
		run.boss.spec.onRelight(run, run.boss, lantern)
	end
	for _, foe in run.foes do
		if foe.alive and foe.def.champion and foe.spec.onRelight then
			foe.spec.onRelight(run, foe, lantern)
		end
	end
	Spells.fx(run, { t = "ring", p = lantern.position + Vector3.new(0, 8, 0), r = 4, c = Color3.fromHex("ffcf7a"), s = "lantern" })
	if climber then
		climber.summary.relights += 1
		Gifts.onRelight(run, climber, lantern)
		Greats.onRelight(climber, lantern)
	end
end

function RunDirector.snuff(run, _room, lantern)
	if not lantern.burning then
		return
	end
	WorldBuilder.setLantern(lantern, false)
	Spells.fx(run, { t = "burst", p = lantern.position + Vector3.new(0, 8, 0), c = Color3.fromHex("6a5a48"), n = 6 })
end

-- Climbers --------------------------------------------------------------

local function allDown(run): boolean
	for _, climber in run.climbersList do
		if not climber.downed and climber.player.Parent then
			return false
		end
	end
	return #run.climbersList > 0
end

-- Nobody is left standing: the climb ends, or a raid spends a chance.
local function fallen(run, seconds: number)
	if run.raid then
		Raid.fell(run)
		return
	end
	run.phase = "ending"
	task.delay(seconds, function()
		RunDirector.finish(run, false)
	end)
end

function RunDirector.hurtClimber(run, climber, amount: number, source: string)
	if run.phase ~= "play" then
		return
	end
	local now = os.clock()
	-- The Parry Glove answers only a blow that would have landed.
	if now >= climber.graceUntil and now >= climber.dashUntil and Gifts.parried(run, climber) then
		Memory.count(run, climber, "warden")
		return
	end
	if Tricks.passes(run, climber, now) then
		return
	end
	local shieldBefore, wardsBefore = climber.shieldLeft, climber.wards
	local landed = Party.hurt(climber, amount, os.clock(), function(c)
		RunDirector.announce(
			run,
			`{c.player.DisplayName} is down`,
			if #run.climbersList > 1 then "Stand beside them to rekindle their light." else "",
			Color3.fromHex("e0a18b")
		)
		c.summary.downs = (c.summary.downs or 0) + 1
		Memory.blame(run, c)
		Powers.onAllyDowned(run, c)
	end, function(c)
		return Altar.catchFall(run, c) or Powers.catchFall(run, c)
	end)
	if not landed and climber.shieldLeft < shieldBefore then
		Powers.onBlocked(run, climber)
	end
	if not landed and climber.shieldLeft + climber.wards < shieldBefore + wardsBefore then
		Memory.count(run, climber, "warden")
	end
	if landed then
		climber.hurtHere = true
		if climber.fight then
			climber.fight.hurts += 1
		end
		if source == "the Hour Keeper's hand" then
			climber.handTouched = true
		end
		local actor = run.actor
		local trait = actor and Traits.list[actor.elite]
		if trait and trait.landed then
			trait.landed(run, actor, climber)
		end
		Powers.onHurt(run, climber)
		climber.lastHarm = source
		fxEvent:FireClient(climber.player, { { t = "hurt" } })
		if allDown(run) then
			fallen(run, 1.5)
		end
	end
end

-- A line in the party's feed: what a teammate took or agreed to.
function RunDirector.feed(run, climber, text: string, color: Color3?)
	for _, other in run.climbersList do
		if other ~= climber then
			calloutEvent:FireClient(other.player, { op = "feed", name = climber.player.DisplayName, text = text, color = color })
		end
	end
end

local function discover(climber, id: string)
	local profile = Profiles.get(climber.player, 0)
	if profile and not profile.discovered[id] and not table.find(climber.summary.newDiscoveries, id) then
		table.insert(climber.summary.newDiscoveries, id)
	end
end

function RunDirector.giveRelic(run, climber, id: string)
	Party.giveRelic(climber, id)
	local relic = Relics.byId[id]
	if relic then
		RunDirector.feed(run, climber, `took {relic.name}`, (Relics.RARITY_COLOR :: any)[relic.rarity])
	end
	if (Relics.byId[id] and Relics.byId[id].effects.compass or 0) > 0 then
		RunDirector.sendMap(run, climber.player) -- the compass shows the secrets
	end
	if relic and relic.rarity == "great" then
		Greats.taken(run, climber, id)
	end
	Tricks.taken(climber, id)
	discover(climber, id)
end

-- A spellbook as the cards on screen need it.
function RunDirector.bookCard(book)
	return {
		id = book.id,
		name = book.name,
		description = book.description,
		color = book.color,
		kind = book.kind,
		element = book.element,
		pattern = book.pattern,
		damage = book.damage,
		cooldown = book.cooldown,
		suits = book.suits,
	}
end

local function spawnPoint(run, climber): CFrame
	-- Late arrivals and respawns join a teammate who is standing.
	for _, other in run.climbersList do
		if other ~= climber and not other.downed then
			local root = Party.root(other)
			if root and WorldBuilder.roomAt(run.world, root.Position) then
				return root.CFrame * CFrame.new(3, 0, 3)
			end
		end
	end
	local start = run.world.startPosition
	return CFrame.new(start + Vector3.new(run.rng:float(-6, 6), 0, run.rng:float(-6, 6)))
end

-- The line a climber kept from an earlier climb, if this climb may use it.
-- A seeded tower deals everyone the same books.
local function shelfOf(run, climber): Pages.Page?
	if run.mode.seeded or run.mode.practice or run.raid then
		return nil
	end
	local data = Profiles.get(climber.player, 0)
	return if data then Pages.read(data.shelf) else nil
end

local function offerBooks(run, climber)
	local seed = run.bookSeed or run.seed -- the Training Yard's lectern deals new ones
	local shelf = shelfOf(run, climber)
	climber.books = if shelf then Forge.shelved(seed, shelf.line, shelf.root) else Forge.starters(seed)
	climber.shelfRead = Profiles.get(climber.player, 0) ~= nil
	local cards = {}
	for _, book in climber.books do
		local card = RunDirector.bookCard(book)
		if shelf and book.roots and book.roots[shelf.line] == shelf.root then
			card.note = `From your shelf · {string.lower(Woven.LINE_NAMES[shelf.line])}`
		end
		table.insert(cards, card)
	end
	offerEvent:FireClient(climber.player, { kind = "book", key = "book", options = cards, title = "Choose your spellbook" })
	-- Nobody stays bookless: the first book after a while.
	task.delay(40, function()
		if active == run and run.climbers[climber.player] and not climber.book then
			Party.setBook(climber, climber.books[1])
			offerEvent:FireClient(climber.player, { kind = "close" })
			RunDirector.saveClimb(run)
		end
	end)
end

local function placeCharacter(run, climber)
	local character = climber.player.Character
	if character then
		character:PivotTo(spawnPoint(run, climber) + Vector3.new(0, 3, 0))
	end
end

-- The floor's plan for a climber's map. Hidden doorways stay hidden until
-- a bomb opens them; the map reveals rooms as the climber walks.
local mapEvent = Net.event("Map")
local function sendMap(run, player: Player)
	local plan = run.world.plan
	local rooms = {}
	local whole = run.climbers[player] ~= nil and run.climbers[player].mapped == run.floorNumber
	for _, id in plan.order do
		local room = plan.rooms[id]
		local cells = {}
		for _, c in room.cells do
			table.insert(cells, { c.x, c.z })
		end
		table.insert(rooms, { id = id, t = room.type, cells = cells, m = Memory.markOf(run, id) })
	end
	local portals = {}
	-- The Cartographer (Hearthwood) sees where secret rooms hide.
	local climber = run.climbers[player]
	local hints = whole
		or climber ~= nil and ((climber.tree ~= nil and climber.tree.flags.cartographer == true) or (climber.stats.compass or 0) > 0)
	for id, portal in plan.portals do
		local seam = run.world.seams[id]
		table.insert(portals, {
			id = id,
			x = portal.cell.x,
			z = portal.cell.z,
			dx = portal.dir.x,
			dz = portal.dir.z,
			a = portal.a,
			b = portal.b,
			hidden = seam ~= nil and not seam.revealed,
			hint = hints and seam ~= nil and not seam.revealed,
		})
	end
	mapEvent:FireClient(player, {
		op = "floor",
		floor = run.floorNumber,
		origin = run.world.origin,
		cell = Config.CELL,
		rooms = rooms,
		portals = portals,
		whole = whole, -- the Mapmaker's copy
	})
end
RunDirector.sendMap = sendMap

-- The Mapmaker's copy: every room, walked or not.
function RunDirector.showMap(run, player: Player)
	run.climbers[player].mapped = run.floorNumber
	mapEvent:FireClient(player, { op = "whole" })
end

function RunDirector.revealOnMap(_run, portalId: string)
	mapEvent:FireAllClients({ op = "reveal", id = portalId })
end

-- What a room was marked for has been dealt with.
function RunDirector.unmark(_run, roomId: string)
	mapEvent:FireAllClients({ op = "unmark", id = roomId })
end

-- "Waking Cellar", then "Waking Cellar · Floor 2" once the climb goes deeper.
local function floorTitle(run): string
	if run.mode.practice then
		return run.mode.name
	end
	local name = run.world.floor.name
	if run.raid then
		return `{name} · Wing {run.floorNumber} of {run.lastFloor}`
	end
	if run.mode.id == "quick" then
		return `{name} · Quick Climb {run.floorNumber}/{run.lastFloor}`
	end
	return if run.floorNumber > 1 then `{name} · Floor {run.floorNumber}` else name
end

-- A floor's twist gets its own banner a moment after the floor's name.
local function announceTwist(run, player: Player)
	local twist = Floors.twistById[run.world.plan.twist or ""]
	if twist then
		task.delay(3.5, function()
			notify:FireClient(player, { title = twist.name, line = twist.line, color = Color3.fromHex("e8c0ff"), kind = "banner" })
		end)
	end
end

-- Kinship nodes work while climbing with others, Lone Flame nodes alone.
-- The climb's own twists (the week's, the Gauntlet's three, a holiday's):
-- one banner each, after the floor has been named.
local function announceTwists(run, player: Player)
	for i, id in run.twists do
		local twist = Twists.byId[id]
		task.delay(7 + i * 5, function()
			if active == run and player.Parent then
				notify:FireClient(player, { title = twist.name, line = twist.line, color = Twists.COLOR, kind = "banner" })
			end
		end)
	end
end

local function refreshPartySize(run)
	for _, c in run.climbersList do
		c.partySize = #run.climbersList
		Party.rebuild(c)
	end
end

-- A climber's Ember Tree joins their stats once their profile is in, and
-- its starting kit is handed over once per climb.
-- Resuming ------------------------------------------------------------------

-- The numbers of a climber's summary a save keeps.
local SUMMARY_NUMBERS = {
	"kills",
	"reactions",
	"crossReactions",
	"relights",
	"chests",
	"secrets",
	"itemsUsed",
	"props",
	"bargains",
	"trialsWon",
	"bestHit",
	"bestChain",
	"downs",
	"pages",
	"clean",
	"cleanBoss",
}

-- Whether this climb saves for picking up later: a solo climb, in a mode
-- that allows it, once its climber holds a book.
local function savable(run): boolean
	return run.mode.resumable and not run.mode.practice and #run.climbersList == 1 and (run.maxParty or 1) == 1 and run.phase == "play"
end

-- Saves a solo climb at the start of its floor (Shared/Climbs).
function RunDirector.saveClimb(run)
	if not savable(run) then
		return
	end
	local climber = run.climbersList[1]
	local book = climber.book
	if not book then
		return
	end
	local summary = {}
	for _, key in SUMMARY_NUMBERS do
		summary[key] = (climber.summary :: any)[key] or 0
	end
	local curses = {}
	for _, c in (climber :: any).curses or {} do
		table.insert(curses, { id = c.id, amount = c.amount })
	end
	local tuned = {}
	for id in (climber :: any).tuned or {} do
		table.insert(tuned, id)
	end
	local floor = run.floorNumber
	local record: Climbs.Resume = {
		seed = run.seed,
		mode = run.mode.id,
		heat = run.heat,
		floor = floor,
		at = os.time(),
		retried = if run.retriedFloor == floor then floor else 0,
		gentle = run.gentle == true,
		twists = table.clone(run.twists),
		seconds = math.floor(os.clock() - run.startedAt),
		book = 1,
		bookId = book.id,
		secondId = if (climber :: any).second then (climber :: any).second.id else nil,
		relics = table.clone(climber.relics),
		hp = climber.hp,
		coins = climber.coins,
		keys = climber.keys,
		bombs = climber.bombs,
		wards = climber.wards,
		active = climber.active or "",
		curses = curses,
		tuned = tuned,
		told = (climber :: any).told,
		calling = (climber :: any).calling,
		summary = summary,
		discoveries = table.clone(climber.summary.newDiscoveries),
		roomsCleared = run.roomsCleared,
		bossesKilled = run.bossesKilled or 0,
		floorIds = table.clone(run.floorIds or {}),
		floorRooms = table.clone(run.floorRooms or {}),
		bossesBeaten = table.clone(run.bossesBeaten or {}),
		tower = run.tower,
		deeds = table.clone(climber.deeds or {}),
	}
	Profiles.update(climber.player, function(data)
		data.resume = record
	end)
end

-- Puts a saved climb's state back on its climber. Returns false if the
-- save does not match this climb.
local function restore(run, climber, data): boolean
	local saved = data.resume
	if not saved or saved.seed ~= run.seed or saved.floor ~= run.floorNumber or saved.mode ~= run.mode.id then
		return false
	end
	if not Climbs.canResume(saved, os.time()) then
		return false
	end
	-- Saves from before living books name one of version 2's four.
	local book = if saved.bookId then Forge.lookup(saved.bookId) else Forge.starters(run.seed, 2)[saved.book]
	if not book then
		return false
	end
	-- This floor is now picked up: a second drop on it ends the climb.
	saved.retried = saved.floor
	run.retriedFloor = saved.floor
	Profiles.update(climber.player, function() end)
	Party.setBook(climber, book)
	climber.relics = table.clone(saved.relics)
	local c = climber :: any
	c.curses = table.clone(saved.curses)
	climber.coins = saved.coins
	climber.keys = saved.keys
	climber.bombs = saved.bombs
	climber.wards = saved.wards
	climber.active = if saved.active ~= "" then saved.active else nil
	climber.kitGiven = true -- the kit came with the first floor
	if saved.tuned and #saved.tuned > 0 then
		c.tuned, c.tunedOnce = {}, true
		for _, id in saved.tuned do
			c.tuned[id] = true
		end
	end
	c.told = saved.told
	c.second = if saved.secondId then Forge.lookup(saved.secondId) else nil
	Party.rebuild(climber)
	if (climber.stats.two_books or 0) > 0 and not c.second then
		task.delay(1, Greats.offerSecond, run, climber) -- it was never chosen
	end
	climber.hp = math.clamp(saved.hp, 1, climber.stats.max_hp)
	for key, value in saved.summary do
		c.summary[key] = value
	end
	climber.summary.newDiscoveries = table.clone(saved.discoveries)
	climber.deeds = table.clone(saved.deeds or {})
	run.roomsCleared = saved.roomsCleared
	run.bossesKilled = saved.bossesKilled
	run.bossKilled = saved.bossesKilled > 0
	run.floorIds = table.clone(saved.floorIds)
	if not table.find(run.floorIds, run.world.plan.floorId) then
		table.insert(run.floorIds, run.world.plan.floorId)
	end
	run.floorRooms = table.clone(saved.floorRooms)
	run.bossesBeaten = table.clone(saved.bossesBeaten)
	run.startedAt = os.clock() - saved.seconds
	offerEvent:FireClient(climber.player, { kind = "close" })
	notify:FireClient(climber.player, {
		title = "Picked up where you left off",
		line = `{book.name} and {#climber.relics} relic{if #climber.relics == 1 then "" else "s"}, as this floor began. If the game drops on this floor again, the climb ends here.`,
		color = Color3.fromHex("f1cc8a"),
		kind = "banner",
	})
	return true
end

local function loadTree(run, climber)
	task.spawn(function()
		local data = Profiles.get(climber.player, 20)
		if not data or active ~= run or not run.climbers[climber.player] then
			return
		end
		climber.treeSet = Growth.forClimb(data)
		-- A climb picked up goes on as it was, whatever is chosen by now.
		Called.take(run, climber, if run.resume and data.resume then data.resume.calling else data.calling)
		-- The gifts that can turn up are those of what they woke themselves.
		climber.woken = if run.remembers or run.mode.practice then table.clone(data.waking.woken) else {}
		climber.last = data.folk.last
		climber.practice = run.daily and data.dailyScored == Calendar.openDay(run.seed, os.time())
		Party.rebuild(climber)
		if run.resume then
			run.resume = false
			if not restore(run, climber, data) then
				offerBooks(run, climber)
			end
		elseif not climber.book and not climber.shelfRead and shelfOf(run, climber) then
			offerBooks(run, climber) -- their shelf came in after the first four
		end
		local kit = climber.tree and climber.tree.kit or {}
		if not climber.kitGiven and next(kit) then
			climber.kitGiven = true
			climber.keys += kit.keys or 0
			climber.bombs += kit.bombs or 0
			climber.coins += kit.coins or 0
			climber.wards += kit.wards or 0
			local parts = {}
			for _, pair in { { "keys", "key" }, { "bombs", "bomb" }, { "coins", "coin" }, { "wards", "ward charm" } } do
				local n = kit[pair[1]] or 0
				if n > 0 then
					table.insert(parts, `{n} {pair[2]}{if n == 1 then "" else "s"}`)
				end
			end
			notify:FireClient(climber.player, {
				title = "Starting kit",
				line = `The Hearthwood packed you {table.concat(parts, ", ")}.`,
				color = Color3.fromHex("f1cc8a"),
				kind = "small",
			})
		end
		-- A guest gets relics for the floors they missed, all at once.
		if climber.catchUp and climber.catchUp > 0 then
			local names = {}
			for i = 1, climber.catchUp do
				local id = Loot.offerRelics(run, climber, `catchup:{run.floorNumber}:{i}`, 1, 1)[1]
				if id then
					table.insert(climber.relics, id)
					discover(climber, id)
					table.insert(names, Relics.byId[id].name)
				end
			end
			climber.catchUp = 0
			Party.rebuild(climber)
			if #names > 0 then
				notify:FireClient(climber.player, {
					title = "Caught up",
					line = `For the floors you missed: {table.concat(names, ", ")}.`,
					color = Color3.fromHex("ffd27a"),
					kind = "banner",
				})
			end
		end
		Party.newRoom(climber) -- wards from the tree, at once
		Party.publish(climber)
		sendMap(run, climber.player)
	end)
end

-- How many of the party are this climber's Roblox friends. Asked when the
-- party changes, so the results never wait for the answer.
local function countFriends(run)
	for _, climber in run.climbersList do
		task.spawn(function()
			local others = {}
			for _, other in run.climbersList do
				table.insert(others, other.player)
			end
			climber.friends = math.max(climber.friends or 0, Friends.count(climber.player, others))
		end)
	end
end

-- From here on, the next payment counts from now.
local function countFromNow(run, climber, floors: number)
	climber.roomsBefore = run.roomsCleared
	climber.bossesBefore = #(run.bossesBeaten or {})
	climber.floorsBefore = floors
	climber.floorRoomsBefore = table.clone(run.floorRooms or {})
	climber.joinedSeconds = os.clock() - run.startedAt
	climber.questsSeen = {}
	local s = climber.summary
	for _, key in SUMMARY_NUMBERS do
		s[key] = 0
	end
	s.newDiscoveries = {}
	s.reactionsSeen = {}
end

-- `guest` marks someone who joins a climb already under way.
function RunDirector.addClimber(run, player: Player, guest: boolean?)
	if run.climbers[player] then
		return
	end
	local climber = Party.new(player)
	climber.run = run
	climber.woken = {}
	climber.deeds = {}
	climber.newDeeds = {}
	climber.joinedFloor = 1
	if guest then
		-- What the party did before they came is not theirs to be paid for.
		climber.joinedFloor = run.floorNumber
		climber.catchUp = if run.raid then 0 else Climbs.catchUp(run.floorNumber) -- a raid has its draft
		climber.roomsBefore = run.roomsCleared
		climber.bossesBefore = #(run.bossesBeaten or {})
		climber.floorsBefore = run.floorNumber - 1
		climber.floorRoomsBefore = table.clone(run.floorRooms or {})
		climber.joinedSeconds = os.clock() - run.startedAt
		climber.graceUntil = os.clock() + 8 -- time to look around and pick a book
	end
	if run.raid then
		countFromNow(run, climber, run.floorNumber - 1)
	end
	climber.kindleCooling = (if run.wind then 1.8 else 1) * run.rules.kindleFade
	climber.pace = run.rules.speed
	run.climbers[player] = climber
	table.insert(run.climbersList, climber)
	Memory.floorStarts(run, climber)
	run.maxParty = math.max(run.maxParty or 0, #run.climbersList)
	climber.joinedAt = os.clock()
	climber.connections = {
		player.CharacterAdded:Connect(function()
			task.wait(0.1)
			if active == run and run.climbers[player] then
				placeCharacter(run, climber)
				Party.rebuild(climber)
			end
		end),
	}
	placeCharacter(run, climber)
	refreshPartySize(run)
	countFriends(run)
	eachPlayer(run, function(p)
		sendMap(run, p) -- everyone's: a grudge shows once whoever it is against is here
	end)
	loadTree(run, climber)
	-- Heat 5 and 15, and Paper Hearts: the climb starts short of hearts.
	climber.hp = math.max(1, climber.hp - run.rules.startHearts)
	Party.publish(climber)
	if run.raid then
		Raid.join(run, climber)
	elseif not run.resume then
		offerBooks(run, climber)
	end
	notify:FireClient(player, {
		title = floorTitle(run),
		line = if run.mode.practice then run.mode.line else run.world.floor.epigraph,
		color = Color3.fromHex("ffd9a0"),
		kind = "floor",
	})
	announceTwist(run, player)
	Guests.publish(run)
	if guest then
		for _, other in run.climbersList do
			if other ~= climber then
				notify:FireClient(other.player, {
					title = `{player.DisplayName} joins the climb`,
					line = "",
					color = Color3.fromHex("b7ddc0"),
					kind = "banner",
				})
			end
		end
	elseif run.mode.practice then
		Yard.welcome(player)
	elseif run.heat > 0 and run.floorNumber == 1 then
		task.delay(7, function()
			notify:FireClient(player, {
				title = `Heat {run.heat} · {Heat.LEVELS[run.heat].name}`,
				line = `Every rule up to heat {run.heat} holds. The climb pays {math.floor((Heat.rewardScale(run.heat) - 1) * 100 + 0.5)}% more.`,
				color = Heat.COLOR,
				kind = "banner",
			})
		end)
	elseif run.gentle and run.floorNumber == 1 then
		task.delay(7, function()
			notify:FireClient(player, {
				title = "A gentle start",
				line = "Your first climbs have fewer foes in each room. Learn the tower at your own pace.",
				color = Color3.fromHex("b7ddc0"),
				kind = "banner",
			})
		end)
	elseif run.mode.id == "quick" and run.floorNumber == 1 then
		task.delay(7, function()
			notify:FireClient(player, {
				title = "Quick Climb",
				line = "Two floors. Beat the second floor's keeper and climb to the light.",
				color = run.mode.color,
				kind = "banner",
			})
		end)
	elseif run.mode.id == "gauntlet" then
		task.delay(7, function()
			notify:FireClient(player, {
				title = run.mode.name,
				line = "Three twists hold on every floor. Your best climb this week goes on the board, and each new floor fills the chest.",
				color = run.mode.color,
				kind = "banner",
			})
		end)
	elseif run.daily and run.floorNumber == 1 then
		task.delay(7, function()
			notify:FireClient(player, {
				title = "Today's climb",
				line = if climber.practice
					then "Practice: your first climb today is the one on the board. Quests still count this one."
					else "Everyone climbs this same tower today. This one goes on the board: reaching the second floor commits you to it.",
				color = Color3.fromHex("9fd3ff"),
				kind = "banner",
			})
		end)
	end
	announceTwists(run, player)
end

function RunDirector.removeClimber(run, player: Player)
	local climber = run.climbers[player]
	if not climber then
		return
	end
	for _, c in climber.connections do
		c:Disconnect()
	end
	run.climbers[player] = nil
	local index = table.find(run.climbersList, climber)
	if index then
		table.remove(run.climbersList, index)
	end
	-- Their loot simply vanishes.
	for id, pickup in run.pickups do
		if pickup.owner == climber then
			run.pickups[id] = nil
		end
	end
	Greats.clear(climber)
	Called.clear(climber)
	Keepsakes.clear(climber)
	Party.clear(player)
	refreshPartySize(run)
	if run.phase ~= "results" then
		Guests.publish(run)
	end
	if run.phase == "play" and allDown(run) and not run.mode.practice then
		fallen(run, 1)
	end
end

-- Rooms -----------------------------------------------------------------

local function setRoomDoors(run, room, closed: boolean)
	for _, portalId in room.doors do
		WorldBuilder.setDoor(run.world, portalId, closed)
	end
end

-- `kind` is what sort of fight, when it is not the room's own
-- (Shared/Fights).
local function beginFight(run, room, trigger, kind: string?)
	run.activeRoom = room.id
	run.foughtSince = os.clock()
	run.roomState[room.id] = "fighting"
	setRoomDoors(run, room, true)
	Spells.fx(run, { t = "shake", m = 0.25, p = room.center })
	-- The whole party fights together: anyone outside is drawn in.
	-- Whoever began it from a doorway stands just inside it.
	local root = Party.root(trigger)
	local door = root and root.Position
	if root and not WorldBuilder.inside(run.world, room, root.Position, 2) then
		door = WorldBuilder.wayIn(run.world, room, root.Position)
	end
	for _, climber in run.climbersList do
		local r = Party.root(climber)
		if r and door and not WorldBuilder.inside(run.world, room, r.Position, 2) then
			local character = climber.player.Character
			if character then
				local at = WorldBuilder.clearNear(run.world, room, door + Vector3.new(run.rng:float(-3, 3), 0, run.rng:float(-3, 3)), 1)
				character:PivotTo(CFrame.new(at + Vector3.new(0, 3.5, 0)) * r.CFrame.Rotation)
			end
		end
		Party.newRoom(climber)
		Powers.onFightBegan(run, climber)
		Memory.fightStarts(run, climber)
	end
	if room.plan.type == "boss" then
		local boss = run.world.floor.boss
		RunDirector.announce(run, boss.intro[1], boss.intro[2], Color3.fromHex("ffb38a"))
	end
	if run.raid then
		Raid.fightBegan(run)
	end
	if room.plan.hint then
		RunDirector.announce(run, room.plan.hint[1], room.plan.hint[2], Raids.COLOR)
	end
	if not Fights.begin(run, room, kind or room.plan.fight) and not Life.wake(run, room) then
		Foes.spawnEncounter(run, room)
	end
	if room.feud and not kind then
		RunDirector.announce(
			run,
			"They are at each other's throats",
			"Wait it out, pick a side, or take them all.",
			Color3.fromHex("e8c79a")
		)
	end
	local startled = run.startled
	run.startled = nil
	if startled and startled.foe.alive and startled.climber.book then
		-- The spell that began it.
		local caster = startled.climber
		Foes.damage(run, startled.foe, Spells.damageOf(caster, caster.book, caster.stats), { owner = caster, cause = "hit" })
	end
	if kind == "bell" then
		return
	end
	Memory.fightBegan(run, room)
	Altar.fightBegan(run, room)
end

RunDirector.fight = beginFight

-- `way` is where this stair leads, when there is a choice (Run/Folk).
local function buildStair(run, at: Vector3, way)
	local column = Instance.new("Part")
	column.Name = "Stair"
	column.Anchored = true
	column.CanCollide = false
	column.Shape = Enum.PartType.Cylinder
	column.Size = Vector3.new(Config.WALL_HEIGHT + 30, 7, 7)
	column.CFrame = CFrame.new(at + Vector3.new(0, (Config.WALL_HEIGHT + 30) / 2, 0)) * CFrame.Angles(0, 0, math.rad(90))
	column.Material = Enum.Material.Neon
	local color = if way then Floors.byId[way.floor].look.lamp else Color3.fromHex("ffd27a")
	column.Color = color
	column.Transparency = 0.55
	column.Parent = run.world.interact
	local light = Instance.new("PointLight")
	light.Color = color
	light.Range = 30
	light.Brightness = 3
	light.Parent = column
	local prompt = Instance.new("ProximityPrompt")
	prompt.ActionText = if run.floorNumber < run.lastFloor
		then (if run.raid then "On to the next wing" else "Climb the stair")
		else "Climb to the light"
	prompt.ObjectText = "The way up"
	if way then
		-- The sign over it: the floor, what bends it, and what it pays.
		local name, twist, prize = Folk.sign(way)
		prompt.ActionText = `Climb to {name}`
		prompt.ObjectText = prize
		column:SetAttribute("Way", `{name}|{twist}|{prize}`)
		column:AddTag("Way")
	end
	prompt.HoldDuration = 0.6
	prompt.MaxActivationDistance = 12
	prompt.RequiresLineOfSight = false
	-- A prompt measures distance from its parent. The column's centre is far
	-- overhead, out of reach, so the prompt sits on an attachment at chest
	-- height instead.
	local reach = Instance.new("Attachment")
	reach.Name = "PromptPoint"
	reach.Parent = column
	reach.WorldPosition = at + Vector3.new(0, 3, 0)
	prompt.Parent = reach
	prompt.Triggered:Connect(function(player)
		if not run.climbers[player] or run.phase ~= "play" then
			return
		end
		run.phase = "ending"
		if way then
			Folk.take(run, way)
		end
		RunDirector.announce(
			run,
			if way then Floors.byId[way.floor].name else "The way up",
			`{player.DisplayName} climbs toward the light`,
			Color3.fromHex("ffd27a")
		)
		task.delay(2.5, function()
			if run.floorNumber < run.lastFloor then
				RunDirector.nextFloor(run)
			else
				RunDirector.finish(run, true)
			end
		end)
	end)
end

local function clearRoom(run, room)
	if run.raid then
		Raid.fightOver(run, room)
	end
	local kind = run.fight and run.fight.kind
	Fights.won(run)
	Foes.clearScenery(run, room)
	run.activeRoom = nil
	run.roomState[room.id] = "cleared"
	if kind == "bell" then
		-- The room was won before: only the bell's own prize.
		setRoomDoors(run, room, false)
		Spells.clearAll(run)
		Fights.roomCleared(run, room, kind)
		for _, climber in run.climbersList do
			if climber.downed then
				Party.revive(climber)
			end
			Powers.onRoomCleared(run, climber)
		end
		return
	end
	run.roomsCleared += 1
	-- For floor masteries: rooms cleared on each floor theme.
	run.floorRooms = run.floorRooms or {}
	local theme = Floors.home(run.world.floor.id)
	run.floorRooms[theme] = (run.floorRooms[theme] or 0) + 1
	setRoomDoors(run, room, false)
	Spells.clearAll(run)
	Loot.roomCleared(run, room)
	Altar.roomCleared(run, room)
	PageStand.roomCleared(run, room)
	Memory.roomCleared(run, room)
	Fights.roomCleared(run, room, kind)
	if room.plan.type == "boss" then
		Loot.reliquary(run, room.center + Vector3.new(0, 0, -12), 3, 2.5, `boss:{run.floorNumber}`, Memory.floorGift(run))
		local ways = Folk.ways(run)
		if ways then
			for i, way in ways do
				buildStair(run, room.center + Vector3.new(if i == 1 then -8 else 8, 0, 6), way)
			end
			RunDirector.announce(run, "Two stairs", "The Mapmaker found another way up. Choose where to go.", Color3.fromHex("9fd3ff"))
		else
			buildStair(run, room.center)
		end
		if not run.raid and run.floorNumber < run.lastFloor then
			local lacking = false
			for _, climber in run.climbersList do
				lacking = lacking or Relics.greatOf(climber.relics) == nil
			end
			if lacking then
				Loot.greatStand(run, room.center + Vector3.new(-14, 0, -6), `great:{run.floorNumber}`)
				RunDirector.announce(
					run,
					"A Great Relic waits",
					"Choose one for the climb. It changes how you play.",
					Relics.RARITY_COLOR.great
				)
			end
		end
		if run.raid and run.raid.won then
			run.raid.won = false
			RunDirector.payWing(run)
			if run.floorNumber < run.lastFloor then
				Raid.wayHome(run, room.center + Vector3.new(14, 0, 0))
			end
		end
		runState:SetAttribute("BossName", nil)
	elseif room.plan.awardsRelic then
		Loot.reliquary(run, room.center, 2, 1, `fight:{run.floorNumber}:{room.id}`)
		RunDirector.announce(run, "A relic waits", "The room offers each of you a relic.", Color3.fromHex("ffd27a"))
	end
	for _, climber in run.climbersList do
		if climber.downed then
			Party.revive(climber) -- a won fight rekindles the fallen
		end
		Powers.onRoomCleared(run, climber)
		Memory.fightWon(run, climber)
	end
	Folk.roomCleared(run, room)
end

function RunDirector.bossDefeated(run, foe)
	run.bossKilled = true
	run.bossesKilled = (run.bossesKilled or 0) + 1
	run.bossesBeaten = run.bossesBeaten or {}
	table.insert(run.bossesBeaten, run.world.floor.id)
	local boss = run.world.floor.boss
	RunDirector.announce(run, `{boss.name} falls`, boss.defeated or "The way up opens.", Color3.fromHex("ffd27a"))
	Memory.bossFell(run)
	if run.raid then
		run.raid.won = true -- the wing pays once its last room counts as cleared
	end
	-- A shared moment: everyone's screen holds its breath for a beat.
	Spells.fx(run, { t = "beat", p = if foe then foe.position else run.world.startPosition, c = Color3.fromHex("ffd27a") })
end

-- A rest room's fire: each climber may sit by it once, for a heart.
local function buildRest(run, room)
	local at = room.center
	local fire = Instance.new("Part")
	fire.Name = "Campfire"
	fire.Anchored = true
	fire.CanCollide = false
	fire.Size = Vector3.new(5, 1, 5)
	fire.Shape = Enum.PartType.Cylinder
	fire.CFrame = CFrame.new(at + Vector3.new(0, 0.5, 0)) * CFrame.Angles(0, 0, math.rad(90))
	fire.Color = Color3.fromHex("3a2a22")
	fire.Material = Enum.Material.Slate
	fire.Parent = run.world.interact
	local flame = Instance.new("Fire")
	flame.Size = 6
	flame.Heat = 8
	flame.Color = Color3.fromHex("ff9a4a")
	flame.SecondaryColor = Color3.fromHex("ffd27a")
	flame.Parent = fire
	local light = Instance.new("PointLight")
	light.Color = Color3.fromHex("ffb070")
	light.Range = 26
	light.Brightness = 2.2
	light.Parent = fire
	local prompt = Instance.new("ProximityPrompt")
	prompt.ActionText = "Rest by the fire"
	prompt.ObjectText = if run.rules.restHeal >= 2 then "A heart, once" else "Half a heart, once"
	prompt.HoldDuration = 1.2
	prompt.MaxActivationDistance = 12
	prompt.RequiresLineOfSight = false
	prompt.Parent = fire
	local rested = {}
	prompt.Triggered:Connect(function(player)
		local climber = run.climbers[player]
		if not climber or rested[player] or climber.downed then
			return
		end
		rested[player] = true
		Party.heal(climber, run.rules.restHeal)
		TreePowers.rested(run, climber)
		Spells.fx(run, { t = "ring", p = at, r = 8, c = Color3.fromHex("ffd27a") })
		notify:FireClient(player, {
			title = "Rested",
			line = if run.rules.restHeal >= 2 then "The fire mends a heart." else "The fire mends half a heart.",
			color = Color3.fromHex("ffd27a"),
			kind = "small",
		})
	end)
end

local function tickRooms(run, dt: number)
	if run.phase ~= "play" then
		return
	end
	if run.activeRoom then
		local room = run.world.rooms[run.activeRoom]
		local left = Foes.aliveIn(run, room)
		-- How many foes still hold the room shut, for the HUD and the markers.
		if runState:GetAttribute("Remaining") ~= left then
			runState:SetAttribute("Remaining", left)
		end
		local goesOn = Fights.goesOn(run, dt)
		if goesOn == nil then
			goesOn = left > 0
		end
		if not goesOn then
			runState:SetAttribute("Remaining", nil)
			clearRoom(run, room)
		end
		return
	end
	if run.startled then
		return beginFight(run, run.world.rooms[run.startled.room], run.startled.climber)
	end
	Life.look(run)
	for _, climber in run.climbersList do
		if climber.downed or not climber.book then
			continue
		end
		local root = Party.root(climber)
		if not root then
			continue
		end
		local id = WorldBuilder.roomAt(run.world, root.Position)
		local room = id and run.world.rooms[id]
		if room and not run.roomState[id] and (room.plan.type == "combat" or room.plan.type == "boss") then
			if WorldBuilder.inside(run.world, room, root.Position, 6) then
				beginFight(run, room, climber)
				return
			end
		end
	end
end

local function tickRekindle(run, dt: number)
	for _, climber in run.climbersList do
		if not climber.downed then
			continue
		end
		local root = Party.root(climber)
		local helpers = {}
		if root then
			for _, other in run.climbersList do
				local r = Party.root(other)
				if other ~= climber and not other.downed and r and (r.Position - root.Position).Magnitude < Config.REKINDLE_RANGE then
					table.insert(helpers, other)
				end
			end
		end
		local helped = #helpers > 0
		local before = climber.rekindle
		-- Kinship nodes speed the best helper's hands.
		local pace = TreePowers.rekindleSpeed(helpers)
		climber.rekindle = math.clamp(climber.rekindle + (if helped then pace * dt / Config.REKINDLE_SECONDS else -dt * 0.2), 0, 1)
		if climber.rekindle >= 1 then
			Party.revive(climber)
			TreePowers.rekindled(run, climber, helpers)
			for _, helper in helpers do
				Memory.count(run, helper, "lifelight")
			end
			RunDirector.announce(run, `{climber.player.DisplayName} is rekindled`, "", Color3.fromHex("ffd27a"))
			Spells.fx(run, { t = "ring", p = root and root.Position or Vector3.zero, r = 6, c = Color3.fromHex("ffd27a") })
		elseif climber.rekindle ~= before then
			climber.player:SetAttribute("Rekindle", climber.rekindle)
		end
	end
end

-- Floors ----------------------------------------------------------------

-- `players` are those the floor is for: on the first, nobody has joined yet.
local function buildFloor(run, players: { Player })
	if run.world then
		run.world.folder:Destroy()
	end
	if run.spawn then
		run.spawn:Destroy()
		run.spawn = nil
	end
	run.rayParams = nil
	if run.residue then
		run.residue:destroy()
		run.residue = nil
	end
	local plan = if run.raid
		then RaidWings.plan(run.floorNumber, run.seed)
		elseif run.mode.practice then FloorGen.yard(run.seed)
		else FloorGen.generate(run.seed, run.floorNumber, Folk.bent(run))
	-- How far up the tower the foes think they are. A raid's wings are
	-- harder than the floors of the same number.
	run.depth = run.floorNumber + (if run.raid then 1 else 0)
	if not run.raid and not run.mode.practice then
		-- A champion needs room to move.
		local placed = if run.remembers then Waking.place(plan, run.tower) else nil
		Layouts.furnish(plan, placed and placed.champion and placed.champion.room)
		local keep: { [string]: any } = {}
		if placed then
			for id in placed.grudges do
				keep[id] = true
			end
			for id in placed.elites do
				keep[id] = true
			end
			for id in placed.foes do
				keep[id] = true
			end
			if placed.champion then
				keep[placed.champion.room] = true
			end
		end
		FightKinds.assign(plan, keep, run.gentle)
	end
	run.world = WorldBuilder.build(plan, Config.FLOOR_ORIGIN, Workspace, run.rules.dead)
	run.floorIds = run.floorIds or {}
	if not table.find(run.floorIds, plan.floorId) then
		table.insert(run.floorIds, plan.floorId)
	end
	run.roomState = {}
	run.activeRoom = nil
	run.blockers = {}
	run.waves = {}
	run.lobs = {}
	run.residue = Residue.new(run, run.world, run.world.folder)
	Memory.floorBuilt(run)
	-- A windswept floor: one draught for the whole floor, from the seed.
	run.wind = nil
	if plan.twist == "windswept" then
		local angle = (Rng.hash(`wind:{run.seed}:{run.floorNumber}`) % 3600) / 3600 * math.pi * 2
		run.wind = Vector3.new(math.cos(angle), 0, math.sin(angle)) * 2.4 * Config.STUDS_PER_METRE
	end
	runState:SetAttribute("Wind", run.wind or Vector3.zero)
	for _, climber in run.climbersList do
		climber.kindleCooling = (if run.wind then 1.8 else 1) * run.rules.kindleFade
	end
	Hazards.build(run)
	Gallery.hang(run, players)
	run.bells = {}
	for _, room in run.world.rooms do
		if room.plan.bell then
			Fights.hang(run, room)
		end
	end
	for id, room in run.world.rooms do
		local kind = room.plan.type
		if
			kind == "start"
			or kind == "treasure"
			or kind == "shop"
			or kind == "rest"
			or kind == "secret"
			or kind == "dark"
			or kind == "yard"
			or kind == "folk"
		then
			run.roomState[id] = "cleared"
		end
		local chest = room.plan.chest
		if chest then
			local spot = WorldBuilder.chestSpot(run.world, room, Rng.derive("chest-spot", run.seed, run.floorNumber, id))
			if spot then
				Loot.chest(run, room, chest, spot)
			end
		end
		if kind == "treasure" then
			Loot.reliquary(run, room.anchor, 3, 1, `treasure:{run.floorNumber}`)
		elseif kind == "shop" then
			Loot.shop(run, room)
		elseif kind == "rest" then
			buildRest(run, room)
		elseif kind == "dark" then
			Altar.build(run, room)
		end
	end
	if not run.studio then
		-- In a climb server, anyone who respawns comes back at the start.
		local spawn = Instance.new("SpawnLocation")
		spawn.Name = "ClimbSpawn"
		spawn.Anchored = true
		spawn.Neutral = true
		spawn.Duration = 0
		spawn.Size = Vector3.new(8, 1, 8)
		spawn.Transparency = 1
		spawn.CanCollide = false
		spawn.CFrame = CFrame.new(run.world.startPosition - Vector3.new(0, 3.4, 0))
		spawn.Parent = Workspace
		run.spawn = spawn
	end
	if run.raid then
		Raid.floorBuilt(run)
	elseif run.mode.practice then
		PageStand.yard(run, run.world.startPosition + Vector3.new(8, 0, 8))
	else
		PageStand.floorBuilt(run)
	end
	Folk.floorBuilt(run)
	if run.mode.practice then
		Yard.build(run, offerBooks, function(r, player)
			RunDirector.leave(r, player, "lobby")
		end)
	end
	runState:SetAttribute("FloorName", floorTitle(run))
	runState:SetAttribute("FloorNumber", run.floorNumber)
	runState:SetAttribute("Twist", plan.twist)
	runState:SetAttribute("ClimbTwists", table.concat(run.twists, ",")) -- for the floor map
	runState:SetAttribute("Seed", run.seed)
	runState:SetAttribute("Heat", run.heat)
	runState:SetAttribute("Daily", run.daily)
end

-- The party stands at the start of a floor, newly built.
function RunDirector.toFloor(run, number: number)
	runState:SetAttribute("Remaining", nil)
	Altar.leaveFloor(run)
	if number > run.floorNumber and not run.raid then
		Memory.floorCleared(run)
	end
	run.floorNumber = number
	Actives.clearFloor(run)
	Gifts.clearFloor(run)
	Rules.clearFloor(run)
	Greats.clearFloor(run)
	for _, climber in run.climbersList do
		Called.clear(climber)
		Keepsakes.clear(climber)
	end
	Footing.clearFloor(run)
	Fights.clearFloor(run)
	Folk.clearFloor(run)
	Life.clearFloor(run)
	Versions.clear(run)
	Foes.clearAll(run)
	Spells.clearAll(run)
	Loot.clearAll(run)
	local players = {}
	for _, climber in run.climbersList do
		table.insert(players, climber.player)
	end
	buildFloor(run, players)
	run.phase = "play"
	for _, climber in run.climbersList do
		if climber.downed then
			Party.revive(climber)
		end
		Rules.mend(climber)
		Tricks.newFloor(climber)
		Keepsakes.newFloor(run, climber)
		Memory.floorStarts(run, climber)
		placeCharacter(run, climber)
		sendMap(run, climber.player)
		notify:FireClient(
			climber.player,
			{ title = floorTitle(run), line = run.world.floor.epigraph, color = Color3.fromHex("ffd9a0"), kind = "floor" }
		)
		announceTwist(run, climber.player)
	end
end

function RunDirector.nextFloor(run)
	RunDirector.toFloor(run, run.floorNumber + 1)
	Folk.arrive(run)
	RunDirector.saveClimb(run)
	-- The daily climb: reaching the second floor spends the scored attempt.
	if run.daily and run.floorNumber == 2 then
		for _, climber in run.climbersList do
			Profiles.update(climber.player, function(data)
				climber.scoring = Retention.spendDaily(data, run.seed, os.time())
			end)
		end
	end
	Guests.floorBegan(run)
end

-- Results ---------------------------------------------------------------

-- What a climber's quests count, so far in this climb.
-- (A guest's start from when they joined.)
local function climbNumbers(run, climber, won: boolean): { [string]: number }
	local c = climber.summary
	local floors = if won then run.floorNumber else run.floorNumber - 1
	return {
		raidWings = if won and run.raid then 1 else 0,
		kills = c.kills,
		roomsCleared = run.roomsCleared - (climber.roomsBefore or 0),
		reactions = c.reactions,
		crossReactions = c.crossReactions,
		relights = c.relights,
		bossKills = (run.bossesKilled or 0) - (climber.bossesBefore or 0),
		floorsCleared = math.max(0, floors - (climber.floorsBefore or 0)),
		chests = c.chests or 0,
		secrets = c.secrets or 0,
		itemsUsed = c.itemsUsed or 0,
		props = c.props or 0,
		bargains = c.bargains or 0,
		trialsWon = c.trialsWon or 0,
	}
end

-- Quest progress toasts while the climb goes on.
local function watchQuests(run)
	if run.mode.practice then
		return -- the Training Yard counts for nothing
	end
	task.spawn(function()
		while run.alive and run.phase ~= "results" do
			task.wait(2)
			for _, climber in table.clone(run.climbersList) do
				local data = Profiles.get(climber.player, 0)
				if data and climber.player.Parent then
					climber.questsSeen = climber.questsSeen or {}
					Retention.live(climber.player, data, climbNumbers(run, climber, false), climber.questsSeen)
					if run.phase == "play" then
						Memory.check(run, climber)
					end
				end
			end
		end
	end)
end

-- A climber's build, for the results recap and the party card.
local function buildOf(climber)
	local counts = {}
	for id in climber.treeSet or {} do
		local node = Tree.byId[id]
		if node and node.root ~= "hearth" and node.root ~= "kin" then
			counts[node.root] = (counts[node.root] or 0) + 1
		end
	end
	local roots = {}
	for root, n in counts do
		table.insert(roots, { root = root, n = n })
	end
	table.sort(roots, function(a, b)
		return if a.n ~= b.n then a.n > b.n else a.root < b.root
	end)
	local names = {}
	for i = 1, math.min(2, #roots) do
		local info = Tree.INFO[roots[i].root]
		table.insert(names, if info then info.name else roots[i].root)
	end
	local book = climber.book
	local relics = table.clone(climber.relics)
	if climber.lent then
		table.insert(relics, climber.lent) -- the First Keeper has it, but it is theirs
	end
	return {
		name = climber.player.DisplayName,
		userId = climber.player.UserId,
		book = if book then book.name else "No book",
		element = if book then book.element else "",
		color = if book then book.color else Color3.fromHex("c4bda7"),
		relics = relics,
		roots = names,
		kills = climber.summary.kills,
		bestHit = climber.summary.bestHit or 0,
	}
end

-- What a climber was there for: the bosses beaten and the rooms cleared on
-- each floor theme since they joined.
local function shareOf(run, climber): ({ string }, { [string]: number })
	local bosses = {}
	for i, id in run.bossesBeaten or {} do
		if i > (climber.bossesBefore or 0) then
			table.insert(bosses, id)
		end
	end
	local rooms = {}
	local before = climber.floorRoomsBefore or {}
	for theme, n in run.floorRooms or {} do
		if n > (before[theme] or 0) then
			rooms[theme] = n - (before[theme] or 0)
		end
	end
	return bosses, rooms
end

local function partyOf(run)
	local party = {}
	for _, climber in run.climbersList do
		if climber.player.Parent then
			table.insert(party, buildOf(climber))
		end
	end
	return party
end

-- What a climber was paid, for the results.
type Paid = {
	xp: number,
	embers: number,
	lines: { { label: string, xp: number, embers: number? } },
	levelBefore: number,
	levelAfter: number,
	unlocks: { string },
	discoveries: { string },
	recap: { [string]: number },
	wake: { string }?, -- the cards to choose from, before anything else
	grudge: { [string]: any }?, -- who felled them, and what it took
	deeds: { string }?, -- done in this climb
}

-- Pays a climber for what the party did since they joined (in a raid, since
-- they were last paid: `wing` is set when its boss has just fallen). `done`
-- hears what it came to, once their profile has it.
local function pay(run, climber, won: boolean, wing: { seconds: number }?, done: (Paid) -> ())
	local player = climber.player
	local seconds = os.clock() - run.startedAt
	-- A Quick Climb finished is not a win: heat, Oaths and win quests need
	-- the whole tower, or at least half of it for a guest.
	local whole = Climbs.countsFrom(climber.joinedFloor or 1, run.lastFloor)
	local counted = won and run.mode.countsAsWin and whole
	local numbers = climbNumbers(run, climber, won)
	local bosses, floorRooms = shareOf(run, climber)
	local levels = {}
	local guild = player:GetAttribute("GuildId")
	local guildmate = false
	for _, other in run.climbersList do
		if other ~= climber then
			table.insert(levels, other.player:GetAttribute("Level") or 1)
			guildmate = guildmate or (guild ~= nil and other.player:GetAttribute("GuildId") == guild)
		end
	end
	local spent = seconds - (climber.joinedSeconds or 0)
	local summary: Progression.RunSummary = {
		won = won and whole,
		floorsCleared = numbers.floorsCleared,
		roomsCleared = numbers.roomsCleared,
		kills = climber.summary.kills,
		bossKilled = numbers.bossKills > 0,
		reactions = climber.summary.reactions,
		crossReactions = climber.summary.crossReactions,
		relights = climber.summary.relights,
		newDiscoveries = #climber.summary.newDiscoveries,
		seconds = spent,
		heat = run.heat,
		mode = run.mode.id,
		friends = math.min(climber.friends or 0, math.max(0, (run.maxParty or 1) - 1)),
		mentor = Parties.mentor(player:GetAttribute("Level") or 1, levels),
		guildmate = guildmate,
		wing = if wing then run.world.floor.name else nil,
	}
	local c = climber.summary
	local combos = {}
	for id in climber.pairings do
		table.insert(combos, `p:{id}`)
	end
	if climber.book and ((climber :: any).resonance or 0) > 0 then
		table.insert(combos, `e:{climber.book.element}`)
	end
	local climb: Retention.Climb = {
		won = counted,
		bossKilled = summary.bossKilled,
		floorsCleared = summary.floorsCleared,
		roomsCleared = summary.roomsCleared,
		kills = c.kills,
		seconds = spent,
		heat = run.heat,
		daily = run.daily,
		mode = run.mode.id,
		fromStart = (climber.joinedFloor or 1) == 1,
		scoring = climber.scoring == true,
		seed = run.seed,
		partySize = run.maxParty or #run.climbersList,
		numbers = numbers,
		reactionsSeen = c.reactionsSeen or {},
		combos = combos,
		floors = if run.raid then {} else Floors.reached(run.floorIds or {}), -- the journal lists the tower's
		element = if climber.book then climber.book.element else nil,
		pattern = if climber.book then climber.book.pattern else nil,
		floorRooms = if run.raid then {} else floorRooms,
		bossesBeaten = if run.raid then {} else bosses,
		raid = if wing
			then { difficulty = run.raid.difficulty.id, wing = run.floorNumber, seconds = wing.seconds, party = #run.climbersList }
			else nil,
	}
	local deeds = Memory.tally(run, climber)
	local firstPay = not climber.paidOnce -- a raid pays more than once, and is one climb
	climber.paidOnce = true
	local discovered = table.clone(climber.summary.newDiscoveries)
	local reward = Progression.reward(summary)
	-- The guild counts what the climb itself earned, before any boosts.
	local guildName = GuildHall.contribute(player, {
		xp = reward.xp,
		kills = summary.kills,
		rooms = summary.roomsCleared,
		bosses = numbers.bossKills,
		reactions = summary.reactions,
		climbs = if summary.floorsCleared >= 1 then 1 else 0,
	})
	local guildLine = if guildName then `{guildName} gained {reward.xp} guild XP` else nil
	task.spawn(function()
		local extraLines = {}
		local memory = {}
		local before, after = Profiles.grant(player, reward, function(profile)
			profile.resume = nil -- the climb is over: nothing to pick up
			if firstPay then
				profile.runs += 1
			end
			profile.kills += summary.kills
			if counted then
				profile.wins += 1
				if (climber.joinedFloor or 1) == 1 and (not profile.bestWinSeconds or spent < profile.bestWinSeconds) then
					profile.bestWinSeconds = math.floor(spent)
				end
			end
			if summary.bossKilled then
				profile.bossKills += 1
			end
			if not run.raid then
				profile.deepest = math.max(profile.deepest, summary.floorsCleared)
			end
			for _, id in discovered do
				profile.discovered[id] = true
			end
			-- A first line for an empty shelf; the results screen can change it.
			if profile.shelf == "" and climber.book and summary.roomsCleared > 0 then
				local laid = climber.lastPage
				local page = Pages.of(climber.book, if laid then laid.line else "path")
				profile.shelf = if page then Pages.write(page) else ""
			end
			extraLines = Retention.afterClimb(player, profile, climb, os.time())
			Folk.remember(run, climber, profile, won)
			if climber.freedNow then
				table.insert(extraLines, 1, `{FolkRules.byId[climber.freedNow].name} lives in the Hearth now`)
			end
			memory = Memory.settleClimb(run, climber, profile, won, summary.floorsCleared, deeds)
		end)
		local unlocks = table.clone(extraLines)
		for level = before + 1, after do
			for _, line in Progression.unlocksAt(level) do
				table.insert(unlocks, line)
			end
		end
		if guildLine then
			table.insert(unlocks, guildLine)
		end
		local discoveries = {}
		for _, id in discovered do
			local relic = Relics.byId[id]
			if relic then
				table.insert(discoveries, relic.name)
			end
		end
		done({
			xp = reward.xp,
			embers = reward.embers,
			lines = reward.lines,
			levelBefore = before,
			levelAfter = after,
			unlocks = unlocks,
			discoveries = discoveries,
			recap = {
				bestHit = c.bestHit or 0,
				bestChain = c.bestChain or 0,
				kills = c.kills,
				reactions = c.reactions,
				downs = c.downs or 0,
				rooms = summary.roomsCleared,
			},
			wake = memory.wake,
			grudge = memory.grudge,
			deeds = memory.deeds,
		})
	end)
end

-- The lines a climber could put on their shelf, and the one there now.
local function shelfChoice(run, climber)
	local book = climber.book
	local data = Profiles.get(climber.player, 0)
	if run.mode.practice or not book or not book.lines or not data then
		return nil
	end
	local lines = {}
	for _, line in Woven.PAGES do
		table.insert(lines, {
			line = line,
			name = Woven.LINE_NAMES[line],
			says = Woven.say(line, book.lines[line]),
			page = Pages.write(Pages.of(book, line) :: Pages.Page),
		})
	end
	local kept = Pages.read(data.shelf)
	return { lines = lines, kept = data.shelf, keptSays = if kept then Pages.say(kept) else nil }
end

-- Puts one line of the book a climb ended with on its climber's shelf.
function RunDirector.shelve(climber, line: string)
	local page = if climber.book then Pages.of(climber.book, line) else nil
	if page and table.find(Woven.PAGES, line) then
		Profiles.update(climber.player, function(data)
			data.shelf = Pages.write(page)
		end)
	end
end

local function sendResults(run, climber, won: boolean, seconds: number, party, paid: Paid, more: { [string]: any }?)
	local player = climber.player
	local data = Profiles.get(player, 0)
	local message = {
		won = won,
		seconds = math.floor(seconds),
		cause = climber.lastHarm,
		floor = run.world.floor.name,
		autoReturn = Config.RESULTS_SECONDS,
		mode = run.mode.id,
		modeName = run.mode.name,
		floorNumber = run.floorNumber,
		lastFloor = run.lastFloor,
		build = buildOf(climber),
		party = party,
		goal = if data then Retention.goal(data, os.time()) else nil,
		shelf = shelfChoice(run, climber),
	}
	for key, value in paid do
		message[key] = value
	end
	for key, value in more or {} do
		message[key] = value
	end
	resultsEvent:FireClient(player, message)
end

-- A raid's pay ---------------------------------------------------------------

-- Adds one payment to what the raid has paid a climber so far.
local function addTo(climber, paid: Paid)
	local all = climber.paid
	if not all then
		climber.paid = paid
		return
	end
	all.xp += paid.xp
	all.embers += paid.embers
	all.levelAfter = paid.levelAfter
	for _, key in { "unlocks", "discoveries" } do
		for _, line in (paid :: any)[key] do
			table.insert((all :: any)[key], line)
		end
	end
	-- One line for each reason, however many wings it came from.
	for _, line in paid.lines do
		local same = nil
		for _, l in all.lines do
			if l.label == line.label then
				same = l
			end
		end
		if same then
			same.xp += line.xp
			same.embers = if line.embers then (same.embers or 0) + line.embers else same.embers
		else
			table.insert(all.lines, line)
		end
	end
	for key, n in paid.recap do
		all.recap[key] = if key == "bestHit" or key == "bestChain" then math.max(all.recap[key], n) else all.recap[key] + n
	end
end

-- A wing's boss fell: everyone here is paid for the wing at once.
function RunDirector.payWing(run)
	local seconds = os.clock() - (run.raid.wingBegan or run.startedAt)
	for _, climber in table.clone(run.climbersList) do
		if climber.player.Parent then
			climber.wings = climber.wings or {}
			table.insert(climber.wings, run.world.floor.name)
			local before = Profiles.get(climber.player, 0)
			local marks = if before then before.marks else 0
			pay(run, climber, true, { seconds = seconds }, function(paid)
				addTo(climber, paid)
				local data = Profiles.get(climber.player, 0)
				local gained = if data then data.marks - marks else 0
				notify:FireClient(climber.player, {
					title = `{run.world.floor.name} is yours`,
					line = `+{paid.xp} XP{if paid.embers > 0 then `, +{paid.embers} Embers` else ""}{if gained > 0
						then `, +{gained} Marks`
						else ""}. This wing is saved, whatever comes next.`,
					color = Raids.COLOR,
					kind = "banner",
				})
			end)
			countFromNow(run, climber, run.floorNumber)
		end
	end
end

-- The rest of what a raider is owed, then `done` with all of it. `done`
-- hears nil if the raid has paid nothing.
local function settle(run, climber, done: (Paid?) -> ())
	local numbers = climbNumbers(run, climber, false)
	if numbers.roomsCleared > 0 or numbers.kills > 0 then
		pay(run, climber, false, nil, function(paid)
			addTo(climber, paid)
			done(climber.paid)
		end)
		countFromNow(run, climber, run.floorNumber)
	else
		done(climber.paid)
	end
end

-- Someone who has seen their results, or had none, goes home.
local function sendHome(run, player: Player)
	if run.departing then
		run.departing[player] = nil
	end
	if run.studio then
		if returnToLobby then
			returnToLobby(player)
		end
		if #run.climbersList == 0 and not (run.departing and next(run.departing)) then
			RunDirector.destroy(run)
		end
	else
		Teleport.toLobby({ player }, run.home)
	end
end

-- A raider sets the raid down: what they cleared is saved, and the others
-- go on without them.
function RunDirector.depart(run, player: Player)
	local climber = run.climbers[player]
	if not climber or run.phase == "results" then
		return
	end
	local party = partyOf(run)
	local seconds = os.clock() - run.startedAt
	run.departing = run.departing or {}
	run.departing[player] = true
	settle(run, climber, function(paid)
		RunDirector.removeClimber(run, player)
		if not player.Parent then
			return
		end
		RunDirector.announce(run, `{player.DisplayName} leaves the raid`, "", Raids.COLOR)
		if not paid then
			sendHome(run, player)
			return
		end
		sendResults(run, climber, #(climber.wings or {}) > 0, seconds, party, paid, { wings = climber.wings or {}, left = true })
		task.delay(Config.RESULTS_SECONDS, function()
			if run.departing[player] and player.Parent then
				sendHome(run, player)
			end
		end)
	end)
end

function RunDirector.finish(run, won: boolean)
	if run.phase == "results" or active ~= run then
		return
	end
	if won and not run.raid then
		Memory.won(run)
	end
	run.phase = "results"
	Guests.over(run)
	runState:SetAttribute("Phase", "results")
	runState:SetAttribute("Remaining", nil)
	runState:SetAttribute("BossName", nil)
	Spells.clearAll(run)
	Fights.clearFloor(run)
	Folk.clearFloor(run)
	Life.clearFloor(run)
	Versions.clear(run)
	Foes.clearAll(run)
	local seconds = os.clock() - run.startedAt
	local party = partyOf(run)
	for _, climber in table.clone(run.climbersList) do
		if not climber.player.Parent then
			continue
		elseif run.raid then
			settle(run, climber, function(paid)
				if paid then
					sendResults(run, climber, won, seconds, party, paid, { wings = climber.wings or {} })
				end
			end)
		else
			pay(run, climber, won, nil, function(paid)
				sendResults(run, climber, won, seconds, party, paid)
			end)
		end
	end
	task.delay(Config.RESULTS_SECONDS, function()
		if active == run then
			if run.studio then
				for _, climber in table.clone(run.climbersList) do
					RunDirector.leave(run, climber.player, "lobby")
				end
				return
			end
			-- One teleport for everyone still here, so they stay together.
			local players = {}
			for _, climber in table.clone(run.climbersList) do
				table.insert(players, climber.player)
				RunDirector.removeClimber(run, climber.player)
			end
			Teleport.toLobby(players, run.home)
		end
	end)
end

function RunDirector.destroy(run)
	if active == run then
		active = nil
	end
	if run.heartbeat then
		run.heartbeat:Disconnect()
	end
	run.alive = false
	Gifts.clearFloor(run)
	Rules.clearFloor(run)
	Greats.clearFloor(run)
	for _, climber in run.climbersList do
		Called.clear(climber)
		Keepsakes.clear(climber)
	end
	Fights.clearFloor(run)
	Folk.clearFloor(run)
	Life.clearFloor(run)
	Versions.clear(run)
	Foes.clearAll(run)
	Spells.clearAll(run)
	Loot.clearAll(run)
	if run.world then
		run.world.folder:Destroy()
	end
	if run.spawn then
		run.spawn:Destroy()
	end
	if run.residue then
		run.residue:destroy()
		run.residue = nil
	end
	Raid.clear()
	for _, name in
		{ "Active", "FloorName", "FloorNumber", "Twist", "ClimbTwists", "Seed", "Phase", "BossName", "BossHP", "BossMaxHP", "Wind", "Mode" }
	do
		runState:SetAttribute(name, nil)
	end
end

-- A climber leaves the results: back to the Hearth, or climb again.
function RunDirector.leave(run, player: Player, action: string)
	if not run.climbers[player] then
		if run.departing and run.departing[player] and action == "lobby" then
			sendHome(run, player)
		end
		return
	end
	if action == "again" then
		run.again = run.again or {}
		run.again[player] = true
		local waiting = 0
		for _, climber in run.climbersList do
			if not run.again[climber.player] then
				waiting += 1
			end
		end
		if waiting > 0 then
			notify:FireClient(
				player,
				{ title = "Waiting for the party", line = `{waiting} still deciding`, color = Color3.fromHex("ffd9a0"), kind = "small" }
			)
			return
		end
		local party = {}
		for _, climber in run.climbersList do
			table.insert(party, climber.player)
		end
		-- Again means the same kind of climb: the daily tower only once a day
		-- counts, so a daily climb goes again as a whole climb.
		local again = if run.mode.id == "daily" then "climb" else run.mode.id
		local runs, levels = {}, {}
		for _, p in party do
			table.insert(runs, (p:GetAttribute("Runs") :: number?) or 0)
			table.insert(levels, (p:GetAttribute("Level") :: number?) or 1)
		end
		-- The others may have gone home from a raid.
		local why = Parties.blocked(again, levels, run.studio and Config.STUDIO_SOLO_RAID)
		if why then
			run.again = nil
			for _, p in party do
				notify:FireClient(p, { title = "Not alone", line = why, color = Color3.fromHex("ffd9a0"), kind = "banner" })
			end
			return
		end
		local gentle = Climbs.gentle(runs, again, run.heat)
		local start = Calendar.launch(again, os.time(), gentle)
		local seed = start.seed or Random.new():NextInteger(1, 2147483646)
		local opts = {
			heat = run.heat,
			daily = false,
			mode = again,
			gentle = gentle,
			twists = start.twists,
			home = run.home,
			floor = if run.raid then Profiles.raidWing(party, run.raid.difficulty.id) else nil,
			tower = Profiles.tower(party, again),
		}
		if run.studio then
			RunDirector.destroy(run)
			RunDirector.start(party, seed, {
				studio = true,
				heat = opts.heat,
				mode = opts.mode,
				gentle = opts.gentle,
				twists = opts.twists,
				floor = opts.floor,
				tower = opts.tower,
				party = #party,
			})
		else
			Teleport.toNewRun(party, seed, opts)
		end
		return
	end
	RunDirector.removeClimber(run, player)
	sendHome(run, player)
end

-- The loop ------------------------------------------------------------

local function flush(run)
	if #run.endedShots > 0 then
		shotEndEvent:FireAllClients(run.endedShots)
		run.endedShots = {}
	end
	if #run.brightened > 0 then
		spellEvent:FireAllClients({ k = "bright", ids = run.brightened })
		run.brightened = {}
	end
	if #run.hitQueue > 0 then
		hitsEvent:FireAllClients(run.hitQueue)
		run.hitQueue = {}
	end
	if #run.fxQueue > 0 then
		fxEvent:FireAllClients(run.fxQueue)
		run.fxQueue = {}
	end
end

function RunDirector.start(players: { Player }, seed: number, opts)
	if active then
		RunDirector.destroy(active)
	end
	local mode = Climbs.mode(if opts and opts.daily then "daily" else opts and opts.mode)
	local raid = Raids.byId[mode.raid or ""]
	local heat = if raid then raid.heat elseif not mode.heat then 0 else math.clamp(math.floor(opts and opts.heat or 0), 0, Heat.MAX)
	-- One table for everything that bends the climb's numbers: its heat, then
	-- its twists on top.
	local twists = Twists.clean(opts and opts.twists)
	local rules = Twists.apply(Heat.rules(heat), twists)
	-- A saved climb picks up on the floor it was saved at.
	-- A raid starts at the first wing its party still needs.
	local resume = opts ~= nil and opts.resume == true and mode.resumable
	local firstFloor = if resume or raid then math.clamp(math.floor(opts.floor or 1), 1, mode.floors) else 1
	local run = {
		seed = seed,
		mode = mode,
		lastFloor = mode.floors,
		gentle = opts ~= nil and opts.gentle == true,
		resume = resume,
		heat = heat,
		rules = rules,
		twists = twists,
		heatHealth = rules.health,
		heatBoss = rules.bossHealth,
		heatTempo = rules.tempo,
		heatElites = rules.elites,
		heatPrices = rules.prices,
		heatCrowd = rules.encounter,
		heatShots = rules.shotSpeed,
		daily = mode.id == "daily",
		floorNumber = firstFloor,
		studio = opts and opts.studio or false,
		server = opts and opts.server or "",
		home = opts and opts.home,
		rng = Rng.derive("run", seed),
		climbers = {},
		climbersList = {},
		foes = {},
		shots = {},
		pickups = {},
		items = {},
		bombs = {},
		moths = {},
		waves = {},
		lobs = {},
		blockers = {},
		endedShots = {},
		brightened = {}, -- spells that have just flown through lantern light
		hitQueue = {},
		fxQueue = {},
		nextShotId = 0,
		nextFoeId = 0,
		nextPickupId = 0,
		roomsCleared = 0,
		bossKilled = false,
		phase = "play",
		startedAt = os.clock(),
		alive = true,
		noise = nil,
		Director = RunDirector,
		Foes = Foes,
		Spells = Spells,
		Weaving = Weaving,
		Loot = Loot,
		Party = Party,
		Builder = WorldBuilder,
		Powers = Powers,
		Relics = Powers,
		Actives = Actives,
		Altar = Altar,
		Raid = Raid,
		Gifts = Gifts,
		Tricks = Tricks,
		Keepsakes = Keepsakes,
		Greats = Greats,
		Called = Called,
		Life = Life,
		Fights = Fights,
		Memory = Memory,
		calm = {}, -- foes in rooms nobody has walked into, by room
		bells = {},
	}
	active = run
	Memory.begin(run, opts and opts.tower)
	Folk.begin(run)
	if raid then
		Raid.begin(run, raid, opts.party or #players)
	end
	buildFloor(run, players)
	runState:SetAttribute("Active", true)
	runState:SetAttribute("Phase", "play")
	runState:SetAttribute("Mode", mode.id)
	for _, player in players do
		if player.Parent then
			RunDirector.addClimber(run, player)
		end
	end
	local slow = 0
	run.heartbeat = RunService.Heartbeat:Connect(function(dt)
		if not run.alive then
			return
		end
		dt = math.min(dt, 0.1)
		if run.phase == "play" or run.phase == "ending" then
			Spells.step(run, dt)
			Foes.step(run, dt)
			Life.step(run, dt)
			Hazards.step(run, dt)
			Powers.step(run, dt)
			Actives.step(run, dt)
			Gifts.step(run, dt)
			Altar.step(run, dt)
			if run.residue then
				run.residue:step(dt)
			end
		end
		slow += dt
		if slow >= 0.1 then
			local step = slow
			slow = 0
			for _, climber in run.climbersList do
				Party.tick(climber, step)
			end
			if run.phase == "play" then
				tickRooms(run, step)
				tickRekindle(run, step)
				Loot.step(run)
				Footing.step(run)
				Folk.step(run)
			end
			if run.raid and run.phase == "play" then
				Raid.step(run)
			end
			if run.yard then
				Yard.step(run)
			end
		end
		flush(run)
	end)
	watchQuests(run)
	print(
		`[Emberkeep] Climb started: seed {seed}, {#run.climbersList} climber(s), {if run.world.plan.fallback
			then "fallback layout"
			else "generated layout"}`
	)
	return run
end

-- Remote handlers -----------------------------------------------------

function RunDirector.bindRemotes(onReturn: ((Player) -> ())?)
	returnToLobby = onReturn
	Guests.start(RunDirector.current)
	Net.event("Cast").OnServerEvent:Connect(function(player, aim, assisted, letGo)
		local run = active
		local climber = run and run.climbers[player]
		if climber and typeof(aim) == "Vector3" then
			Spells.cast(run, climber, aim, assisted == true, letGo == true)
		end
	end)
	Net.event("Dash").OnServerEvent:Connect(function(player, dir)
		local run = active
		local climber = run and run.climbers[player]
		if not climber or climber.downed then
			return
		end
		local now = os.clock()
		if not Dashes.use(climber.dashes, now, Party.dashCount(climber), Party.dashCooldown(climber), 0.08) then
			return
		end
		Rules.toll(climber)
		climber.dashUntil = now + Config.DASH_GRACE * (if Party.dashReach(climber) > 1 then 1.6 else 1)
		local root = Party.root(climber)
		if root then
			Spells.makeNoise(run, root.Position, 0.6)
			if typeof(dir) ~= "Vector3" or dir.Magnitude < 0.1 or dir.Magnitude ~= dir.Magnitude then
				dir = root.CFrame.LookVector
			end
			climber.dashDir = Vector3.new(dir.X, 0, dir.Z)
			if run.phase == "play" then
				Powers.onDash(run, climber, dir)
				Altar.onDash(run, climber)
			end
		end
	end)
	Net.event("Act").OnServerEvent:Connect(function(player, what, aim)
		local run = active
		local climber = run and run.climbers[player]
		if not climber then
			return
		end
		if what == "item" then
			Actives.use(run, climber)
		elseif what == "bomb" then
			Actives.placeBomb(run, climber, aim)
		end
	end)
	Net.event("Choose").OnServerEvent:Connect(function(player, payload)
		local run = active
		local climber = run and run.climbers[player]
		if not run or type(payload) ~= "table" then
			return
		end
		local kind, key, index = payload.kind, payload.key, payload.index
		if not climber then
			if kind == "results" and key == "lobby" then
				RunDirector.leave(run, player, key) -- a raider who left before the others
			end
			return
		end
		if kind == "book" and key == "second" and type(index) == "number" then
			Greats.takeSecond(run, climber, math.floor(index))
		elseif kind == "book" and type(index) == "number" and run.raid then
			Raid.chooseBook(run, climber, math.floor(index))
		elseif kind == "book" and type(index) == "number" and not climber.book then
			local books = climber.books or Forge.starters(run.bookSeed or run.seed)
			local book = books[math.floor(index)]
			if book then
				Party.setBook(climber, book)
				RunDirector.saveClimb(run)
			end
		elseif kind == "bargain" and type(key) == "string" and type(index) == "number" and type(payload.price) == "string" then
			Altar.seal(run, climber, key, math.floor(index), payload.price)
		elseif kind == "relic" and type(key) == "string" and type(index) == "number" then
			Loot.choose(run, climber, key, math.floor(index))
			if run.raid then
				Raid.chose(run, climber, key)
			end
		elseif kind == "folk" and type(key) == "string" and type(index) == "number" then
			Folk.choose(run, climber, key, math.floor(index))
		elseif kind == "page" and type(key) == "string" then
			PageStand.choose(run, climber, key, payload.what, payload.to)
		elseif kind == "wake" and type(key) == "string" and run.phase == "results" then
			Profiles.wake(player, key)
		elseif kind == "shelf" and type(key) == "string" and run.phase == "results" then
			RunDirector.shelve(climber, key)
		elseif kind == "results" and run.phase == "results" and (key == "lobby" or key == "again") then
			RunDirector.leave(run, player, key)
		end
	end)
	-- Pings and quick chat, relayed to everyone in the climb.
	local recent: { [Player]: { number } } = {}
	calloutEvent.OnServerEvent:Connect(function(player, message)
		local run = active
		local climber = run and run.climbers[player]
		if not climber or type(message) ~= "table" then
			return
		end
		local out
		if message.op == "ping" then
			local at, kind = message.at, message.kind
			if typeof(at) ~= "Vector3" or at.Magnitude ~= at.Magnitude or not Callouts.PINGS[kind] then
				return
			end
			local root = Party.root(climber)
			if not root or (at - root.Position).Magnitude > 600 then
				return
			end
			local target = message.target
			if typeof(target) ~= "Instance" or not target:IsDescendantOf(run.world.folder) then
				target = nil
			end
			out = { op = "ping", at = at, kind = kind, target = target }
		elseif message.op == "say" then
			local index = message.index
			if type(index) ~= "number" or not Callouts.PHRASES[index] then
				return
			end
			out = { op = "say", index = index }
		else
			return
		end
		recent[player] = recent[player] or {}
		if not Callouts.allow(recent[player], os.clock()) then
			return
		end
		out.from = player.UserId
		out.name = player.DisplayName
		for _, c in run.climbersList do
			if c.player.Parent then
				calloutEvent:FireClient(c.player, out)
			end
		end
	end)
	Players.PlayerRemoving:Connect(function(player)
		recent[player] = nil
		if active then
			RunDirector.removeClimber(active, player)
			if active.departing then
				active.departing[player] = nil
			end
		end
	end)
end

-- Studio's way in for a friend joining the climb on this same server.
function RunDirector.addGuest(player: Player)
	local run = active
	if run and run.phase ~= "results" and Guests.arrived(run, player) then
		RunDirector.addClimber(run, player, true)
	end
end

-- A published climb server: the first arrival's ticket names the seed.
function RunDirector.serveReserved()
	local function arrive(player: Player)
		local arrival = Teleport.arrivalOf(player)
		if arrival then
			-- A friend joining a climb in progress. If it ended while they were
			-- on the way, this server has no climb: back to a Hearth.
			local climbing = active ~= nil and active.phase ~= "results"
			if not climbing or not Guests.arrived(active, player) then
				Teleport.toLobby({ player }, if active then active.home else nil)
				return
			end
			Teleport.setCode(player, arrival.code)
			if not player.Character then
				player.CharacterAdded:Wait()
			end
			RunDirector.addClimber(active, player, true)
			return
		end
		local mine = Teleport.ticketOf(player)
		if mine then
			Teleport.keep(player, mine)
		end
		if not active then
			local ticket = mine
			local seed = if ticket then ticket.seed else Random.new():NextInteger(1, 2147483646)
			RunDirector.start({}, seed, {
				studio = false,
				heat = ticket and ticket.heat or 0,
				daily = ticket and ticket.daily or false,
				mode = ticket and ticket.mode or "climb",
				gentle = ticket ~= nil and ticket.gentle,
				twists = ticket and ticket.twists or {},
				resume = ticket ~= nil and ticket.resume,
				floor = ticket and ticket.floor or 1,
				tower = ticket and ticket.tower,
				party = ticket and #ticket.party or 1,
				server = ticket and ticket.server or "",
				home = ticket and ticket.home,
			})
		end
		local run = active
		if run.phase == "results" then
			Teleport.toLobby({ player }, run.home)
			return
		end
		if not player.Character then
			player.CharacterAdded:Wait()
		end
		RunDirector.addClimber(run, player)
	end
	Players.PlayerAdded:Connect(function(player)
		task.spawn(arrive, player)
	end)
	for _, player in Players:GetPlayers() do
		task.spawn(arrive, player)
	end
end

return RunDirector
