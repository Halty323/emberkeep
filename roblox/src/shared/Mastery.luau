--!strict
-- Masteries: a second track beside levels, so a player who loves one style
-- still moves forward. Each spellbook pattern, floor and boss has ranks,
-- and so does the journal. Milestones pay Ember Tree points (about fifty
-- in all) and titles.
--
--   * Patterns (12): XP from foes felled, floors climbed and wins with a
--     book of that pattern. Ten ranks; a tree point at ranks 5 and 10.
--   * Floors (8): rooms cleared on that floor, and its boss beaten. Five
--     ranks; a tree point at rank 5.
--   * Bosses (8): beaten at heat 0, 3, 6 and 10. A tree point at the top.
--   * Journal: a step for every tenth of the relics, pairings and
--     resonances found. A tree point per step.

local Floors = require(script.Parent.Floors)
local Forge = require(script.Parent.Forge)
local Relics = require(script.Parent.Relics)

export type Record = {
	p: { [string]: number }, -- pattern -> XP
	f: { [string]: number }, -- floor -> score
	b: { [string]: number }, -- boss (by floor) -> highest heat beaten at
}

-- What a finished climb adds.
export type Climb = {
	pattern: string?, -- the book carried at the end
	kills: number,
	floorsCleared: number,
	won: boolean,
	floorRooms: { [string]: number },
	bossesBeaten: { string },
	heat: number,
}

local Mastery = {}

Mastery.PATTERNS = table.clone(Forge.PATTERN_ORDER)
for _, a in Forge.ARCHETYPE_ORDER do
	table.insert(Mastery.PATTERNS, a)
end
Mastery.FLOORS = {}
for _, f in Floors.list do
	table.insert(Mastery.FLOORS, f.id)
end

Mastery.PATTERN_RANKS = 10
Mastery.FLOOR_RANKS = 5
Mastery.BOSS_TIERS = { 0, 3, 6, 10 }
Mastery.JOURNAL_STEPS = 10

-- XP for rank k of a pattern: 150, 450, 900, ... 8,250 for rank 10.
function Mastery.patternNeed(rank: number): number
	return 150 * rank * (rank + 1) // 2
end

Mastery.FLOOR_NEED = { 20, 50, 100, 170, 260 }

function Mastery.new(): Record
	return { p = {}, f = {}, b = {} }
end

function Mastery.patternRank(xp: number): number
	local rank = 0
	while rank < Mastery.PATTERN_RANKS and xp >= Mastery.patternNeed(rank + 1) do
		rank += 1
	end
	return rank
end

function Mastery.floorRank(score: number): number
	local rank = 0
	while rank < Mastery.FLOOR_RANKS and score >= Mastery.FLOOR_NEED[rank + 1] do
		rank += 1
	end
	return rank
end

-- Tiers of a boss beaten: 0 to 4. `best` is -1 when never beaten.
function Mastery.bossTier(best: number?): number
	local tier = 0
	for _, heat in Mastery.BOSS_TIERS do
		if best and best >= heat then
			tier += 1
		end
	end
	return tier
end

-- How much of the journal is found, out of everything findable.
function Mastery.journalTotal(): number
	local resonances = 0
	for _ in Relics.resonance do
		resonances += 1
	end
	return Relics.journalCount() + #Relics.pairings + resonances
end

function Mastery.journalSteps(found: number): number
	return math.clamp(math.floor(Mastery.JOURNAL_STEPS * found / Mastery.journalTotal()), 0, Mastery.JOURNAL_STEPS)
end

-- Tree points from masteries.
function Mastery.points(m: Record, journalFound: number): number
	local points = 0
	for _, xp in m.p do
		local rank = Mastery.patternRank(xp)
		points += (if rank >= 5 then 1 else 0) + (if rank >= 10 then 1 else 0)
	end
	for _, id in Mastery.FLOORS do
		local score = m.f[id] or 0
		points += if Mastery.floorRank(score) >= Mastery.FLOOR_RANKS then 1 else 0
	end
	-- Only the eight floors' usual bosses pay: more bosses must not mean more
	-- of the tree.
	for _, id in Mastery.FLOORS do
		points += if Mastery.bossTier(m.b[id]) >= #Mastery.BOSS_TIERS then 1 else 0
	end
	return points + Mastery.journalSteps(journalFound)
end

-- The most mastery points there are.
function Mastery.maxPoints(): number
	return #Mastery.PATTERNS * 2 + #Mastery.FLOORS * 2 + Mastery.JOURNAL_STEPS
end

local function floorName(id: string): string
	local f = Floors.byId[id]
	return if f then f.name else id
end

local function bossName(id: string): string
	local f = Floors.byId[id]
	if f and f.boss then
		local name = string.lower(f.boss.name)
		return (string.gsub(name, "(%a)([%w']*)", function(a, b)
			return string.upper(a) .. b
		end))
	end
	return id
end
Mastery.bossName = bossName
Mastery.floorName = floorName

function Mastery.patternName(id: string): string
	return string.upper(string.sub(id, 1, 1)) .. string.sub(id, 2)
end

-- Adds a climb. Returns lines for the results screen (rank-ups).
function Mastery.advance(m: Record, climb: Climb): { string }
	local lines = {}
	if climb.pattern and table.find(Mastery.PATTERNS, climb.pattern) then
		local before = Mastery.patternRank(m.p[climb.pattern] or 0)
		local gain = climb.kills + 50 * climb.floorsCleared + (if climb.won then 150 else 0)
		m.p[climb.pattern] = (m.p[climb.pattern] or 0) + gain
		local after = Mastery.patternRank(m.p[climb.pattern])
		if after > before then
			local point = if (before < 5 and after >= 5) or (before < 10 and after >= 10) then " · +1 tree point" else ""
			table.insert(lines, `{Mastery.patternName(climb.pattern)} mastery rank {after}{point}`)
		end
	end
	local beatenHere: { [string]: boolean } = {}
	for _, id in climb.bossesBeaten do
		beatenHere[Floors.home(id)] = true
		local before = Mastery.bossTier(m.b[id])
		m.b[id] = math.max(m.b[id] or -1, climb.heat)
		local after = Mastery.bossTier(m.b[id])
		if after > before then
			local point = if after >= #Mastery.BOSS_TIERS and table.find(Mastery.FLOORS, id) then " · +1 tree point" else ""
			table.insert(lines, `{bossName(id)} beaten at heat {Mastery.BOSS_TIERS[after]}{point}`)
		end
	end
	for id, rooms in climb.floorRooms do
		if not table.find(Mastery.FLOORS, id) then
			continue
		end
		local before = Mastery.floorRank(m.f[id] or 0)
		-- A boss beaten counts ten rooms, and more at higher heat.
		local gain = rooms + (if beatenHere[id] then 10 + climb.heat else 0)
		m.f[id] = (m.f[id] or 0) + gain
		local after = Mastery.floorRank(m.f[id])
		if after > before then
			local point = if after >= Mastery.FLOOR_RANKS then " · +1 tree point" else ""
			table.insert(lines, `{floorName(id)} mastery rank {after}{point}`)
		end
	end
	return lines
end

-- Whether a saved record is sound.
function Mastery.clean(m: any): Record
	if type(m) ~= "table" then
		return Mastery.new()
	end
	local out = Mastery.new()
	for _, key in { "p", "f", "b" } do
		if type(m[key]) == "table" then
			for k, v in m[key] do
				if type(k) == "string" and type(v) == "number" and v == v then
					(out :: any)[key][k] = v
				end
			end
		end
	end
	return out
end

return Mastery
