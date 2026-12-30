--!strict
-- What a relic would do to the book you hold, before you take it: the book
-- is cast in the proving ground (Shared/Proving) with it and without it.
-- The line goes at the foot of the relic's card.
--
-- Only relics whose worth depends on the book are measured. A relic that
-- says "35% harder" has said it all, and what a relic does with lanterns,
-- dashes or coins is not a matter of spells.

local Bends = require(script.Parent.Bends)
local Proving = require(script.Parent.Proving)
local Relics = require(script.Parent.Relics)
local Stats = require(script.Parent.Stats)

local Gauge = {}

local SECONDS = 6
local SEEDS = { 5, 11 }
local SAME = 3 -- points apart that count as one number
local SMALL = 3 -- and what is no change worth telling

-- Stats the arena answers to.
local SPELL = {
	"damage",
	"rate",
	"size",
	"range",
	"shot_speed",
	"shots",
	"pierce",
	"bounce",
	"homing",
	"returning",
	"explosion",
	"split",
	"chain",
	"linger",
	"grow",
	"fork",
	"wave",
	"accel",
	"backshot",
	"side_shot",
	"melt",
	"swell",
	"backwards",
	"orbit_heart",
	"hollow",
	"single",
	"blind",
	"miser",
	"weeping",
	"light_pack",
}

function Gauge.measures(id: string): boolean
	local relic = Relics.byId[id]
	if not relic or relic.simple or (relic.rarity == "great" and id ~= "orbit_heart") then
		return false
	end
	if relic.times then
		return true
	end
	for _, key in SPELL do
		if (relic.effects[key] or 0) ~= 0 then
			return true
		end
	end
	return false
end

export type Holder = {
	relics: { string },
	extra: { [string]: number }?, -- the Ember Tree's layer
	curses: { { stat: string, amount: number } }?,
	coins: number?,
	hp: number?,
}

local kept: { [string]: { number } } = {}
local count = 0

-- Damage a second on a boss and in a crowd, with these relics.
local function worth(book: any, relics: { string }, who: Holder): { number }
	local coins, hp = who.coins or 0, who.hp or 6
	local stats = Stats.fromRelics(relics, who.curses, who.extra)
	local key = `{book.id}|{table.concat(relics, ",")}|{math.min(coins, 200)}|{hp}|{stats.damage}|{stats.rate}`
	local known = kept[key]
	if known then
		return known
	end
	local passing = Bends.passing(stats, coins, hp)
	local out = {}
	for i, scene in { "boss", "pack" } do
		local sum = 0
		for _, seed in SEEDS do
			sum += Proving.measure(book, scene, stats, SECONDS, seed).damage
		end
		out[i] = sum / #SEEDS * passing
	end
	if count > 200 then
		table.clear(kept)
		count = 0
	end
	kept[key] = out
	count += 1
	return out
end

-- The change in percent on a boss and in a crowd, or nil if this relic is
-- not one to measure.
function Gauge.change(book: any, id: string, who: Holder): (number?, number?)
	if not book or not book.lines or not Gauge.measures(id) then
		return nil, nil
	end
	local with = table.clone(who.relics)
	table.insert(with, id)
	local before, after = worth(book, who.relics, who), worth(book, with, who)
	local function percent(i: number): number
		return math.floor((after[i] / math.max(before[i], 0.1) - 1) * 100 + 0.5)
	end
	return percent(1), percent(2)
end

local function signed(n: number): string
	return if n > 0 then `+{n}%` elseif n < 0 then `−{-n}%` else "±0%"
end

-- For the foot of a card: the words, and whether it is good (1), bad (-1)
-- or some of both (0) for this book.
function Gauge.line(book: any, id: string, who: Holder): (string?, number?)
	local boss, pack = Gauge.change(book, id, who)
	if not boss or not pack then
		return nil, nil
	end
	if math.abs(boss) < SMALL and math.abs(pack) < SMALL then
		return "Changes little for your book", 0
	end
	local good = if boss >= -SMALL and pack >= -SMALL then 1 elseif boss <= SMALL and pack <= SMALL then -1 else 0
	if math.abs(boss - pack) <= SAME then
		return `{signed(math.floor((boss + pack) / 2 + 0.5))} with your book`, good
	end
	return `{signed(boss)} on a boss, {signed(pack)} in a crowd`, good
end

return Gauge
