--!strict
-- Hearth Keeper, the one subscription. While it runs: a sigil on the
-- nameplate, a tenth more Embers and two more build slots. Each month paid
-- for also gives Glimmers and a lantern in a new colour, to keep.
--
-- Roblox tells us when each month began and whether it was paid. The
-- profile remembers the start of the last one given, so a month is given
-- once on whichever server sees it first, and one missed while the player
-- was away is given when they return.

local PaidLooks = require(script.Parent.PaidLooks)

export type Record = { last: number, months: number }
export type Month = { start: number, paid: boolean }
export type Gift = { glimmers: number, lantern: string? }

local Keeper = {}

Keeper.NAME = "Hearth Keeper"
Keeper.GLIMMERS = 300
Keeper.PAST_GLIMMERS = 100 -- more, once every lantern is owned
Keeper.EMBERS = 0.1
Keeper.BUILD_SLOTS = 2

Keeper.LANTERNS = {} :: { string }
for _, row in PaidLooks.KEEPER do
	table.insert(Keeper.LANTERNS, row[1])
end

local function whole(v: any): number
	return if type(v) == "number" and v == v then math.max(0, math.floor(v)) else 0
end

function Keeper.clean(raw: any): Record
	raw = if type(raw) == "table" then raw else {}
	return { last = whole(raw.last), months = whole(raw.months) }
end

-- The months paid for and not given yet, oldest first.
function Keeper.due(r: Record, history: { Month }): { number }
	local out = {}
	for _, month in history do
		if month.paid and month.start > r.last then
			table.insert(out, month.start)
		end
	end
	table.sort(out)
	return out
end

-- Marks one month as given and says what it holds.
function Keeper.give(r: Record, start: number, owned: { [string]: boolean }): Gift
	r.last = math.max(r.last, math.floor(start))
	r.months += 1
	for _, id in Keeper.LANTERNS do
		if not owned[id] then
			return { glimmers = Keeper.GLIMMERS, lantern = id }
		end
	end
	return { glimmers = Keeper.GLIMMERS + Keeper.PAST_GLIMMERS, lantern = nil }
end

-- The extra Embers on a climb's pay.
function Keeper.embers(earned: number): number
	return math.floor(earned * Keeper.EMBERS + 0.5)
end

return Keeper
