--!strict
-- The Weekly Gauntlet: one tower and three stacked twists for everyone,
-- from Monday to Sunday (Calendar.gauntlet picks them). Try as often as you
-- like; the best climb counts for the board, and a chest pays for the most
-- floors reached. Doing better later in the week pays the difference.

export type Chest = { embers: number, light: number }
export type Record = {
	week: number,
	floors: number, -- the most floors finished, which the chest has paid for
	best: number, -- the best score, on the board
	runs: number,
}

local Gauntlet = {}

Gauntlet.LEVEL = 10
Gauntlet.COLOR = Color3.fromHex("ff8f7a")
Gauntlet.TWISTS = 3

local EMBERS = { 40, 90, 150, 225, 320 }
local LIGHT = { 10, 25, 45, 70, 100 }
Gauntlet.FLOORS = #EMBERS

-- What the chest holds for this many floors.
function Gauntlet.chest(floors: number): Chest
	local n = math.clamp(math.floor(floors), 0, Gauntlet.FLOORS)
	return { embers = EMBERS[n] or 0, light = LIGHT[n] or 0 }
end

-- What reaching `to` floors adds for someone the chest has paid `from`.
function Gauntlet.gain(from: number, to: number): Chest
	if to <= from then
		return { embers = 0, light = 0 }
	end
	local a, b = Gauntlet.chest(from), Gauntlet.chest(to)
	return { embers = b.embers - a.embers, light = b.light - a.light }
end

local function whole(v: any): number
	return if type(v) == "number" and v == v then math.max(0, math.floor(v)) else 0
end

-- This week's record: the saved one, or a fresh one on a new week.
function Gauntlet.clean(raw: any, week: number): Record
	if type(raw) == "table" and raw.week == week then
		raw.floors = math.min(whole(raw.floors), Gauntlet.FLOORS)
		raw.best = whole(raw.best)
		raw.runs = whole(raw.runs)
		return raw :: Record
	end
	return { week = week, floors = 0, best = 0, runs = 0 }
end

return Gauntlet
