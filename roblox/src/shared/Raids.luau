--!strict
-- The Hollow Crown: a raid of three wings for two to four climbers, each
-- wing ending in a boss that cannot be beaten alone.
--
--   A raid is a climb of three floors, one for each wing. Everyone brings
--   their own Ember Tree, drafts relics at the door, and takes one of the
--   week's three spellbooks. Their elements all react with each other, and
--   at most half a party may carry the same one.
--   Each wing saves on its own. The first clear of a wing each week pays
--   Marks; a harder clear later in the same week pays the difference.
--   Monday 00:00 UTC starts a new week: new books, a new Mythic affix.
--   Clearing all three wings of a difficulty within a week for the first
--   time pays Ember Tree points.
--   A fallen party has three second chances in each wing. Only the fight
--   starts over; when the chances run out, the wing does.
--
-- Pure rules only. The floors are in Floors.raids and RaidWings; the
-- server's Run/Raid runs them and RaidFinder brings strangers together.

local Forge = require(script.Parent.Forge)
local Reactions = require(script.Parent.Reactions)
local Rng = require(script.Parent.Rng)

export type Difficulty = {
	id: string,
	mode: string, -- the kind of climb (Climbs.MODES)
	name: string,
	level: number, -- the account level that opens it
	heat: number, -- the heat whose rules hold
	marks: number, -- for the first clear of each wing in a week
	color: Color3,
	line: string,
	affix: boolean?, -- one more rule, new each week
	board: boolean?, -- clear times go on a leaderboard
}

-- A player's raids. `done` and `paid` are this week's.
export type Record = {
	week: number,
	done: { [string]: number }, -- "normal:1" -> the best time, in seconds
	paid: { [string]: number }, -- "1" -> Marks this wing has paid this week
	firsts: { [string]: boolean }, -- difficulties cleared, ever
	wings: number, -- wings cleared, ever
}

export type Clear = {
	marks: number,
	fresh: boolean, -- the first time this week at this difficulty
	firsts: { string }, -- difficulties cleared for the first time
	total: number?, -- a new best time for the week's three Mythic wings
}

export type Entry = {
	id: string, -- the party leader's user id
	size: number,
	need: number, -- the wing they start from
	at: number, -- when they began to wait
	seen: number, -- when their server last spoke for them
	job: string, -- that server
}

export type Group = { entries: { Entry }, wing: number, size: number }

local Raids = {}

Raids.NAME = "The Hollow Crown"
Raids.LEVEL = 20
Raids.WINGS = 3
Raids.MIN_PARTY = 2
Raids.CHANCES = 3 -- second chances, shared, in each wing
Raids.TREE_POINTS = 3 -- for each difficulty's first clear
Raids.WING_LIGHT = 40 -- Lantern Pass Light for a fresh wing
Raids.COLOR = Color3.fromHex("cdb6ef")

Raids.list = {
	{
		id = "normal",
		mode = "raid",
		name = "Normal",
		level = 20,
		heat = 0,
		marks = 30,
		color = Color3.fromHex("cdb6ef"),
		line = "Three wings for two to four climbers.",
	},
	{
		id = "heroic",
		mode = "raid_heroic",
		name = "Heroic",
		level = 40,
		heat = 5,
		marks = 50,
		color = Color3.fromHex("ff9a4a"),
		line = "Every rule of heat 5 holds.",
	},
	{
		id = "mythic",
		mode = "raid_mythic",
		name = "Mythic",
		level = 60,
		heat = 10,
		marks = 75,
		color = Color3.fromHex("ff5a6e"),
		line = "Every rule of heat 10, a weekly affix, and a leaderboard of clear times.",
		affix = true,
		board = true,
	},
} :: { Difficulty }

Raids.byId = {} :: { [string]: Difficulty }
local byMode: { [string]: Difficulty } = {}
local rank: { [string]: number } = {}
for i, d in Raids.list do
	Raids.byId[d.id] = d
	byMode[d.mode] = d
	rank[d.id] = i
end

function Raids.ofMode(mode: string?): Difficulty?
	return byMode[mode or ""]
end

-- What each wing asks of a party, in the words the Raid Portal uses.
Raids.TRICKS = {
	{
		boss = "Dawn and Dusk",
		line = "Two wardens, one on each side of a wall. Split up, and wear them down together: the one that falls a tenth behind can't be hurt.",
	},
	{
		boss = "The Lantern Choir",
		line = "A choir in the dark. Relight all four lanterns within a breath of each other, and it can be hurt while they burn.",
	},
	{
		boss = "The Hollow Crown",
		line = "Its shield breaks only when two climbers' elements react. It drinks your kindle, and near the end the floor falls away.",
	},
}

-- The week ----------------------------------------------------------------------

Raids.BOOKS = 3

-- The three elements a raid's books carry.
function Raids.inks(seed: number): { string }
	local order = Rng.derive("raid-inks", seed):shuffle(table.clone(Forge.ELEMENT_ORDER))
	return { order[1], order[2], order[3] }
end

-- (Kept, because every raider and every look at the Raids screen asks for
-- the same week's three.)
local forged: { seed: number, books: { Forge.Book } }? = nil
function Raids.books(seed: number): { Forge.Book }
	local kept = forged
	if not kept or kept.seed ~= seed then
		kept = { seed = seed, books = Forge.spread(seed, Raids.inks(seed)) }
		forged = kept
	end
	return table.clone((kept :: any).books)
end

-- The week's books as text and back: the server tells everyone, so that a
-- phone need not forge them again. Text for another week is ignored.
function Raids.writeBooks(seed: number): string
	local ids = {}
	for _, book in Raids.books(seed) do
		table.insert(ids, book.id)
	end
	return `{seed}|{table.concat(ids, "|")}`
end

function Raids.booksFrom(text: any, seed: number): { Forge.Book }
	local parts = if type(text) == "string" then string.split(text, "|") else {}
	if parts[1] == tostring(seed) and not (forged and forged.seed == seed) then
		local books = {}
		for i = 2, #parts do
			table.insert(books, Forge.lookup(parts[i]) :: any)
		end
		if #books == Raids.BOOKS then
			forged = { seed = seed, books = books }
		end
	end
	return Raids.books(seed)
end

local function harmony(seed: number): boolean
	local inks = Raids.inks(seed)
	for i = 1, Raids.BOOKS do
		for j = i + 1, Raids.BOOKS do
			if not Reactions.between(inks[i], inks[j]) then
				return false
			end
		end
	end
	return true
end

local seeds: { [number]: number } = {}

-- The seed a week's raid grows from: the first whose three books all react
-- with each other, whichever two meet.
function Raids.seedOf(week: number): number
	local known = seeds[week]
	if known then
		return known
	end
	local seed = 1
	for try = 0, 500 do
		seed = Rng.hash(`raid:{week}:{try}`) % 2147483646 + 1
		if harmony(seed) then
			break
		end
	end
	seeds[week] = seed
	return seed
end

-- The door --------------------------------------------------------------------------

Raids.DRAFT_OFFERS = 5
Raids.DRAFT_PICKS = 3
Raids.WING_RELICS = 2 -- about what a wing gives each climber

-- How many relics to draft for a raid that begins at this wing.
function Raids.picks(wing: number): number
	return Raids.DRAFT_PICKS + Raids.WING_RELICS * (wing - 1)
end

-- Whether a climber may take a book, given what the others hold: at most
-- half the party (rounded up) carries the same one, so there are always two
-- elements to react.
function Raids.mayTake(taken: { number }, slot: number, party: number): boolean
	if slot < 1 or slot > Raids.BOOKS then
		return false
	end
	local same = 0
	for _, other in taken do
		if other == slot then
			same += 1
		end
	end
	return same < math.ceil(party / 2)
end

-- Fights ----------------------------------------------------------------------------

-- How long there is to light every lantern of a verse.
local WINDOWS = { 9, 4.5, 3.5, 3 }
function Raids.window(party: number): number
	return WINDOWS[math.clamp(party, 1, #WINDOWS)]
end

-- How a verse stands. `lit` holds when each burning lantern caught.
function Raids.verse(lit: { number }, need: number, window: number, now: number): string
	if #lit == 0 then
		return "wait"
	end
	local first, last = math.huge, -math.huge
	for _, at in lit do
		first = math.min(first, at)
		last = math.max(last, at)
	end
	if #lit >= need then
		return if last - first <= window then "sung" else "lost"
	end
	return if now - first > window then "lost" else "wait"
end

Raids.TWIN_GAP = 0.1

-- Which of two twins has fallen too far behind to be hurt (1 or 2), from
-- the share of health each has left.
function Raids.lagging(a: number, b: number, gap: number?): number?
	if math.abs(a - b) <= (gap or Raids.TWIN_GAP) + 1e-6 then
		return nil
	end
	return if a < b then 1 else 2
end

-- How many climbers' worth of health a boss has. Twins on two sides of a
-- wall are worn down no faster than the smaller half of the party can.
function Raids.hands(party: number, twins: boolean): number
	return if twins and party == 3 then 2.2 else party
end

-- Which ring of an n by n floor a tile is in, 1 at the edge.
function Raids.ringOf(x: number, z: number, n: number): number
	return math.min(x, z, n + 1 - x, n + 1 - z)
end

-- How many rings have fallen when the crown has this share of health left.
function Raids.ringsDown(share: number): number
	return if share > 0.3 then 0 elseif share > 0.15 then 1 else 2
end

-- Records ------------------------------------------------------------------------------

local function whole(v: any): number
	return if type(v) == "number" and v == v and v < math.huge then math.max(0, math.floor(v)) else 0
end

-- A saved record repaired and moved on to `week`.
function Raids.clean(raw: any, week: number): Record
	local r: Record = { week = week, done = {}, paid = {}, firsts = {}, wings = 0 }
	if type(raw) ~= "table" then
		return r
	end
	r.wings = whole(raw.wings)
	for _, d in Raids.list do
		if type(raw.firsts) == "table" and raw.firsts[d.id] == true then
			r.firsts[d.id] = true
		end
	end
	if raw.week ~= week then
		return r
	end
	for wing = 1, Raids.WINGS do
		local paid = if type(raw.paid) == "table" then whole(raw.paid[tostring(wing)]) else 0
		if paid > 0 then
			r.paid[tostring(wing)] = paid
		end
		for _, d in Raids.list do
			local key = `{d.id}:{wing}`
			local seconds = if type(raw.done) == "table" then whole(raw.done[key]) else 0
			if seconds > 0 then
				r.done[key] = seconds
			end
		end
	end
	return r
end

-- Whether a wing was cleared this week, at this difficulty or a harder one.
function Raids.did(r: Record, difficulty: string, wing: number): boolean
	for i = rank[difficulty], #Raids.list do
		if r.done[`{Raids.list[i].id}:{wing}`] then
			return true
		end
	end
	return false
end

local function didAll(r: Record, difficulty: string): boolean
	for wing = 1, Raids.WINGS do
		if not Raids.did(r, difficulty, wing) then
			return false
		end
	end
	return true
end

-- The wing a party starts from: the first that anyone in it still needs
-- this week, or the first of all when everyone has cleared them.
function Raids.startWing(records: { Record }, difficulty: string): number
	for wing = 1, Raids.WINGS do
		for _, r in records do
			if not Raids.did(r, difficulty, wing) then
				return wing
			end
		end
	end
	return 1
end

-- Writes a cleared wing down and says what it earned.
function Raids.finishWing(r: Record, difficulty: string, wing: number, seconds: number): Clear
	local def = Raids.byId[difficulty]
	local fresh = not Raids.did(r, difficulty, wing)
	local key = `{difficulty}:{wing}`
	local time = math.max(1, math.floor(seconds))
	local best = r.done[key]
	local faster = best == nil or time < best
	if faster then
		r.done[key] = time
	end
	r.wings += 1
	local slot = tostring(wing)
	local marks = math.max(0, def.marks - (r.paid[slot] or 0))
	r.paid[slot] = (r.paid[slot] or 0) + marks
	local firsts = {}
	for i = 1, rank[difficulty] do
		local id = Raids.list[i].id
		if not r.firsts[id] and didAll(r, id) then
			r.firsts[id] = true
			table.insert(firsts, id)
		end
	end
	local total = nil
	if def.board and faster then
		local sum = 0
		for w = 1, Raids.WINGS do
			local s = r.done[`{difficulty}:{w}`]
			if not s then
				return { marks = marks, fresh = fresh, firsts = firsts, total = nil }
			end
			sum += s
		end
		total = sum
	end
	return { marks = marks, fresh = fresh, firsts = firsts, total = total }
end

-- The Marks this week's wings still hold at a difficulty.
function Raids.marksLeft(r: Record, difficulty: string): number
	local def = Raids.byId[difficulty]
	local left = 0
	for wing = 1, Raids.WINGS do
		left += math.max(0, def.marks - (r.paid[tostring(wing)] or 0))
	end
	return left
end

function Raids.treePoints(r: Record): number
	local n = 0
	for _ in r.firsts do
		n += Raids.TREE_POINTS
	end
	return n
end

-- Whether a cosmetic's raid has been cleared, if it asks for one.
function Raids.mayBuy(r: Record, cosmetic: { raid: string? }): boolean
	return cosmetic.raid == nil or r.firsts[cosmetic.raid] == true
end

-- The board ---------------------------------------------------------------------------

local SLOWEST = 100000

function Raids.score(seconds: number): number
	return math.max(1, SLOWEST - math.floor(seconds))
end

function Raids.clock(seconds: number): string
	return string.format("%d:%02d", seconds // 60, seconds % 60)
end

function Raids.scoreText(score: number): string
	return `Cleared in {Raids.clock(SLOWEST - score)}`
end

-- The Raid Finder ------------------------------------------------------------------------

Raids.STALE_SECONDS = 20 -- a server that has not spoken for a party this long has lost it
local MOST_COMPARED = 10

Raids.WAIT_THREE = 45 -- seconds until three are enough
Raids.WAIT_TWO = 90 -- and until two are

-- The smallest group that goes, once its first party has waited this long.
function Raids.quorum(waited: number): number
	return if waited >= Raids.WAIT_TWO then 2 elseif waited >= Raids.WAIT_THREE then 3 else 4
end

-- The parties to add to `room` places: as full as can be, then first come
-- first served.
local function fill(from: { Entry }, start: number, room: number): ({ Entry }, number)
	local best: { Entry }, bestSize = {}, 0
	for i = start, math.min(#from, MOST_COMPARED) do
		local e = from[i]
		if e.size <= room then
			local rest, size = fill(from, i + 1, room - e.size)
			if size + e.size > bestSize then
				bestSize = size + e.size
				best = { e }
				table.move(rest, 1, #rest, 2, best)
				if bestSize == room then
					break
				end
			end
		end
	end
	return best, bestSize
end

local function earlier(a: Entry, b: Entry): boolean
	if a.at ~= b.at then
		return a.at < b.at
	end
	return a.id < b.id
end

-- The groups that can go now. Every server that looks at the same entries
-- finds the same groups.
function Raids.match(entries: { Entry }, now: number): { Group }
	local waiting: { Entry } = {}
	for _, e in entries do
		if now - e.seen <= Raids.STALE_SECONDS and e.size >= 1 and e.size <= 4 then
			table.insert(waiting, e)
		end
	end
	table.sort(waiting, earlier)
	local groups: { Group } = {}
	local gone: { [string]: boolean } = {}
	for _, first in waiting do
		if gone[first.id] then
			continue
		end
		-- Parties that need the same wing come first.
		local others: { Entry } = {}
		for _, same in { true, false } do
			for _, e in waiting do
				if e ~= first and not gone[e.id] and (e.need == first.need) == same then
					table.insert(others, e)
				end
			end
		end
		local joined, size = fill(others, 1, 4 - first.size)
		size += first.size
		if size < Raids.quorum(now - first.at) then
			continue
		end
		local group: Group = { entries = joined, wing = first.need, size = size }
		table.insert(joined, first)
		table.sort(joined, earlier)
		for _, e in joined do
			gone[e.id] = true
			group.wing = math.min(group.wing, e.need)
		end
		table.insert(groups, group)
	end
	return groups
end

return Raids
