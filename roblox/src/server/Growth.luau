--!strict
-- Long-term growth on the server: the Ember Tree (learning, forgetting,
-- respec, saved builds and build codes), masteries, and the Journey.
--
-- The client only asks; every allocation is checked here (joined to the
-- centre, gate open, Oath free, points in hand). Callers save and publish.

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Cosmetics = require(Shared.Cosmetics)
local Journey = require(Shared.Journey)
local Keeper = require(Shared.Keeper)
local Mastery = require(Shared.Mastery)
local Net = require(Shared.Net)
local Progression = require(Shared.Progression)
local Raids = require(Shared.Raids)
local Relics = require(Shared.Relics)
local Tree = require(Shared.Tree)

local Growth = {}

local notify = Net.event("Notify")
local GOLD = Color3.fromHex("f1cc8a")
local TREE = Color3.fromHex("ffb14e")

local function count(map: { [string]: any }): number
	local n = 0
	for _ in map do
		n += 1
	end
	return n
end

local function levelOf(data: Progression.Profile): number
	return (Progression.levelOf(data.xp))
end

function Growth.context(data: Progression.Profile): Tree.Context
	return { level = levelOf(data), wins = data.elementWins }
end

-- Relics, pairings and resonances found, for the journal mastery.
function Growth.journalFound(data: Progression.Profile): number
	return Relics.journalFound(data.discovered) + count(data.combos)
end

function Growth.masteryPoints(data: Progression.Profile): number
	return Mastery.points(data.mastery, Growth.journalFound(data))
end

function Growth.points(data: Progression.Profile): number
	return Tree.levelPoints(levelOf(data)) + Growth.masteryPoints(data) + Raids.treePoints(data.raid)
end

-- The saved tree, repaired: points for removed or changed nodes come back.
function Growth.treeSet(data: Progression.Profile): { [string]: boolean }
	local set = Tree.clean(data.tree, Growth.context(data), Growth.points(data))
	data.tree = Tree.list(set)
	return set
end

local function say(player: Player, title: string, line: string, color: Color3?)
	notify:FireClient(player, { title = title, line = line, color = color or TREE, kind = "small" })
end

-- The Journey -------------------------------------------------------------------

-- Marks a Journey step done (once), pays it, and the whole Journey's prize
-- when the last of the twelve is done.
function Growth.journey(player: Player, data: Progression.Profile, id: string)
	local step = Journey.byId[id]
	if not step or data.journey[id] then
		return
	end
	data.journey[id] = true
	data.embers += Journey.STEP_EMBERS
	local n, total = Journey.counts(data.journey)
	task.delay(1.5, function()
		if player.Parent then
			notify:FireClient(player, {
				title = "Journey",
				line = `{step.text}: done ({n} of {total}). +{Journey.STEP_EMBERS} Embers.`,
				color = GOLD,
				kind = "small",
			})
		end
	end)
	if Journey.complete(data.journey) and not data.journeyPaid then
		data.journeyPaid = true
		data.owned[Journey.LANTERN] = true
		data.owned[Journey.TITLE] = true
		local lantern = Cosmetics.byId[Journey.LANTERN]
		notify:FireClient(player, {
			title = "The Journey is done",
			line = `{if lantern then lantern.name else "A lantern"} and the title Wayfinder are yours.`,
			color = GOLD,
			kind = "banner",
		})
	end
end

-- The tree ------------------------------------------------------------------------

-- Learns one node. Returns true if it did.
function Growth.learn(player: Player, data: Progression.Profile, id: string): boolean
	local set = Growth.treeSet(data)
	local ok, why = Tree.canLearn(set, id, Growth.context(data), Growth.points(data))
	if not ok then
		say(player, "Can't learn that yet", why or "", Color3.fromHex("e0a18b"))
		return false
	end
	set[id] = true
	data.tree = Tree.list(set)
	Growth.journey(player, data, "tree")
	return true
end

-- Learns the cheapest path to a node, if the points cover all of it.
function Growth.learnPath(player: Player, data: Progression.Profile, id: string): boolean
	local set = Growth.treeSet(data)
	local ctx = Growth.context(data)
	local path = Tree.path(set, id, ctx)
	if not path or #path == 0 then
		say(player, "No way there yet", "A gate or an Oath stands in the way.", Color3.fromHex("e0a18b"))
		return false
	end
	local cost = 0
	for _, step in path do
		cost += Tree.byId[step].cost
	end
	local free = Growth.points(data) - Tree.spent(set)
	if cost > free then
		say(player, "Not enough points", `That path costs {cost}; you have {free}.`, Color3.fromHex("e0a18b"))
		return false
	end
	for _, step in path do
		local ok = Tree.canLearn(set, step, ctx, Growth.points(data))
		if not ok then
			break
		end
		set[step] = true
	end
	data.tree = Tree.list(set)
	Growth.journey(player, data, "tree")
	return true
end

function Growth.forget(player: Player, data: Progression.Profile, id: string): boolean
	local set = Growth.treeSet(data)
	if not Tree.canForget(set, id) then
		say(player, "Can't forget that one", "Nodes further out rest on it. Forget those first.", Color3.fromHex("e0a18b"))
		return false
	end
	set[id] = nil
	data.tree = Tree.list(set)
	return true
end

-- Respec is free and instant in the Hearth.
function Growth.reset(_player: Player, data: Progression.Profile): boolean
	data.tree = {}
	return true
end

-- Builds ------------------------------------------------------------------------

-- A build's name: the Roots it leans on most.
function Growth.buildName(list: { string }): string
	local roots: { [string]: number } = {}
	for _, id in list do
		local node = Tree.byId[id]
		if node and Tree.INFO[node.root] and node.root ~= "hearth" and node.root ~= "kin" then
			roots[node.root] = (roots[node.root] or 0) + 1
		end
	end
	local order = {}
	for root, n in roots do
		table.insert(order, { root = root, n = n })
	end
	table.sort(order, function(a, b)
		return a.n > b.n
	end)
	if #order == 0 then
		return "Hearthwood"
	elseif #order == 1 or order[2].n < order[1].n / 3 then
		return Tree.INFO[order[1].root].name
	end
	return `{Tree.INFO[order[1].root].name} and {Tree.INFO[order[2].root].name}`
end

local function buildsOpen(player: Player, data: Progression.Profile): boolean
	if levelOf(data) < Progression.BUILDS_LEVEL then
		say(player, "Builds open at level 8", "Until then, learn and forget freely.", Color3.fromHex("e0a18b"))
		return false
	end
	return true
end

-- How many builds a player may save: a Hearth Keeper has two more. Builds
-- in those two can still be loaded after the subscription ends.
function Growth.buildSlots(player: Player, data: Progression.Profile): number
	return data.buildSlots + (if player:GetAttribute("Keeper") == true then Keeper.BUILD_SLOTS else 0)
end

function Growth.saveBuild(player: Player, data: Progression.Profile, slot: number): boolean
	if not buildsOpen(player, data) or slot < 1 or slot > Growth.buildSlots(player, data) then
		return false
	end
	local list = Tree.list(Growth.treeSet(data))
	-- Fill the slots in order: no gaps.
	slot = math.min(slot, #data.builds + 1)
	data.builds[slot] = { name = Growth.buildName(list), nodes = list }
	Growth.journey(player, data, "build")
	say(player, `Build {slot} saved`, `{data.builds[slot].name}, {#list} nodes.`, GOLD)
	return true
end

-- Puts a list of nodes in place of the tree, keeping whatever is valid.
local function apply(player: Player, data: Progression.Profile, list: { string }, label: string)
	local set, _ = Tree.clean(list, Growth.context(data), Growth.points(data))
	data.tree = Tree.list(set)
	local dropped = #list - count(set)
	say(
		player,
		label,
		if dropped > 0
			then `{dropped} node{if dropped == 1 then "" else "s"} could not be learned yet (gates or points).`
			else "Every node is in place.",
		GOLD
	)
end

function Growth.loadBuild(player: Player, data: Progression.Profile, slot: number): boolean
	local build = data.builds[slot]
	if not buildsOpen(player, data) or not build then
		return false
	end
	apply(player, data, build.nodes, `Build {slot}: {build.name}`)
	return true
end

function Growth.deleteBuild(_player: Player, data: Progression.Profile, slot: number): boolean
	if not data.builds[slot] then
		return false
	end
	table.remove(data.builds, slot)
	return true
end

function Growth.importCode(player: Player, data: Progression.Profile, code: string): boolean
	if not buildsOpen(player, data) then
		return false
	end
	local list = Tree.decode(code)
	if not list then
		say(player, "That code didn't work", "Build codes start with ET1.", Color3.fromHex("e0a18b"))
		return false
	end
	apply(player, data, list, "Build code")
	return true
end

-- Two more build slots, for Embers.
function Growth.buySlot(player: Player, data: Progression.Profile): boolean
	if data.buildSlots >= Progression.MAX_BUILD_SLOTS or not buildsOpen(player, data) then
		return false
	end
	if data.embers < Progression.BUILD_SLOT_EMBERS then
		say(player, "Not enough Embers", `A build slot costs {Progression.BUILD_SLOT_EMBERS} Embers.`, Color3.fromHex("e0a18b"))
		return false
	end
	data.embers -= Progression.BUILD_SLOT_EMBERS
	data.buildSlots += 1
	return true
end

-- After a climb -------------------------------------------------------------------

export type Climb = {
	won: boolean,
	element: string?,
	pattern: string?,
	kills: number,
	floorsCleared: number,
	floorRooms: { [string]: number },
	bossesBeaten: { string },
	heat: number,
	daily: boolean,
	partySize: number,
}

-- Masteries, element wins and Journey steps. Returns results lines.
function Growth.afterClimb(player: Player, data: Progression.Profile, climb: Climb): { string }
	local before = Growth.masteryPoints(data)
	local lines = Mastery.advance(data.mastery, {
		pattern = climb.pattern,
		kills = climb.kills,
		floorsCleared = climb.floorsCleared,
		won = climb.won,
		floorRooms = climb.floorRooms,
		bossesBeaten = climb.bossesBeaten,
		heat = climb.heat,
	})
	local gained = Growth.masteryPoints(data) - before
	if climb.won and climb.element and climb.element ~= "" and not data.elementWins[climb.element] then
		data.elementWins[climb.element] = true
		local info = Tree.INFO[climb.element]
		if info then
			table.insert(lines, `First win with a {info.name} book: its Oath opens at level 60`)
		end
	end
	-- Journal steps come from discoveries, counted after the climb's.
	if gained > 0 then
		table.insert(lines, `Masteries: +{gained} tree point{if gained == 1 then "" else "s"}`)
	end
	Growth.journey(player, data, "climb")
	if climb.daily then
		Growth.journey(player, data, "daily")
	end
	if climb.heat >= 1 then
		Growth.journey(player, data, "heat")
	end
	if climb.partySize > 1 then
		Growth.journey(player, data, "party")
	end
	if levelOf(data) >= 20 then
		Growth.journey(player, data, "level20")
	end
	return lines
end

-- What the Tree screen shows, sent with the rest of the state.
function Growth.state(data: Progression.Profile): { [string]: any }
	local set = Growth.treeSet(data)
	local builds = {}
	for i, b in data.builds do
		builds[i] = { name = b.name, count = #b.nodes, code = Tree.encode(Tree.clean(b.nodes, Growth.context(data), math.huge)) }
	end
	return {
		tree = Tree.list(set),
		points = Growth.points(data),
		masteryPoints = Growth.masteryPoints(data),
		journalFound = Growth.journalFound(data),
		code = Tree.encode(set),
		builds = builds,
		buildSlots = data.buildSlots,
		raidPoints = Raids.treePoints(data.raid),
		mastery = data.mastery,
		elementWins = data.elementWins,
		journey = data.journey,
	}
end

-- A player's tree for a climb: the clean set.
function Growth.forClimb(data: Progression.Profile): { [string]: boolean }
	return Growth.treeSet(data)
end

return Growth
