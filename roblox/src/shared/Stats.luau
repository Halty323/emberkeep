--!strict
-- A player's numbers during a run: base stats plus every relic, added up
-- the way scripts/run.gd rebuild_stats() does, then the spellbook's own
-- effects on top for its spells.

local Relics = require(script.Parent.Relics)

export type Stats = { [string]: number }

local Stats = {}

function Stats.base(): Stats
	return {
		damage = 1.0,
		power = 1.0, -- times what your spells deal, and nothing else
		rate = 1.0,
		speed = 1.0,
		max_hp = 6.0,
		shot_speed = 1.0,
		range = 1.0,
		shots = 0,
		pierce = 0,
		bounce = 0,
		homing = 0,
		burn = 0,
		chill = 0,
		poison = 0,
		chain = 0,
		explosion = 0,
		split = 0,
		size = 1.0,
		crit = 0.05,
		crit_damage = 2.0,
		lifesteal = 0,
		shield = 0,
		luck = 0,
		dash_cd = 0,
		coin_bonus = 0,
		knockback = 1.0,
		backshot = 0,
		side_shot = 0,
		returning = 0,
		execute = 0,
		kindled = 0,
		-- Relic powers (scripts/items/relic_powers.gd and adventurer.gd)
		magnet = 0,
		room_heal = 0,
		heal_each_room = 0,
		wave = 0,
		thorns = 0,
		dash_damage = 0,
		dash_nova = 0,
		orbitals = 0,
		kill_haste = 0,
		focus = 0,
		fractal = 0,
		echo = 0,
		phantom = 0,
		crescendo = 0,
		meteor = 0,
		quake = 0,
		thunder = 0,
		prism = 0,
		vortex = 0,
		phoenix = 0,
		bloodlust = 0,
		-- The Old Warden's rules (Shared/Death)
		mendless = 0,
		bruise = 0,
	}
end

-- Stats from a relic inventory (ids, duplicates stack), less any of
-- Death's curses ({ stat, amount } pairs, amounts negative), plus `extra`
-- (the Ember Tree's layer, already held to its caps).
function Stats.fromRelics(inventory: { string }, curses: { { stat: string, amount: number } }?, extra: Stats?): Stats
	local stats = Stats.base()
	for k, v in extra or {} do
		stats[k] = (stats[k] or 0) + v
	end
	for _, id in inventory do
		local relic = Relics.byId[id]
		if relic then
			for k, v in relic.effects do
				stats[k] = (stats[k] or 0) + v
			end
		end
	end
	for _, curse in curses or {} do
		stats[curse.stat] = (stats[curse.stat] or 0) + curse.amount
	end
	stats.dash_cd = math.max(-0.7, stats.dash_cd)
	stats.max_hp = math.max(2, stats.max_hp)
	stats.range = math.max(0.35, stats.range)
	stats.damage = math.max(0.3, stats.damage)
	stats.rate = math.clamp(stats.rate, 0.35, 5.0)
	stats.speed = math.clamp(stats.speed, 0.55, 2.2)
	stats.size = math.clamp(stats.size, 0.5, 3.0)
	-- What relics multiply comes last, on top of every bound. A second of the
	-- same relic does not multiply again.
	local times: { [string]: boolean } = {}
	for i, id in inventory do
		local relic = Relics.byId[id]
		if relic and relic.times and not times[id] then
			times[id] = true
			for k, v in relic.times do
				stats[k] = (stats[k] or 1) * v
			end
		end
		if id == "light_pack" and not times[id] then
			times[id] = true
			stats.power *= math.max(Stats.PACK_LEAST, 1.6 - 0.06 * (#inventory - i))
		end
	end
	stats.size = math.min(stats.size, 3.5)
	if (stats.blood_candle or 0) > 0 then
		stats.max_hp = 2
	end
	return stats
end

Stats.PACK_LEAST = 0.7 -- Light Pack never weighs more than this

local STATUSES = { "burn", "chill", "poison", "chain" }

-- The numbers a spell carries: the player's stats plus the book's effects.
function Stats.forSpell(stats: Stats, bookEffects: { [string]: number }): Stats
	local out = table.clone(stats)
	local own = 1
	if (stats.single or 0) > 0 then
		-- Single Flame: what other relics lay on a spell is gone, and what
		-- the book's own ink does is doubled.
		own = 2
		for _, k in STATUSES do
			out[k] = 0
		end
	end
	for k, v in bookEffects do
		out[k] = (out[k] or 0) + v * own
	end
	if (stats.cold or 0) > 0 then
		out.burn = 0
		out.chill = (out.chill or 0) * 2
	end
	if (stats.blind or 0) > 0 then
		out.homing = 0
	end
	out.size = math.clamp(out.size, 0.5, 3.5)
	return out
end

-- Whether a climber can lay a status on a foe at all: Cold Hearth burns
-- nothing, and a Single Flame knows only its book's element.
local STATUS_ELEMENT = { burn = "ember", chill = "frost", poison = "venom" }
function Stats.lays(stats: Stats, bookElement: string, status: string): boolean
	if status == "burn" and (stats.cold or 0) > 0 then
		return false
	end
	return (stats.single or 0) <= 0 or STATUS_ELEMENT[status] == bookElement
end

-- The elements a hit carries: the book's, plus those its relics bring
-- (scripts/items/synergies.gd elements_of): burning brings ember, chill
-- frost, chains storm, poison venom.
local EFFECT_ELEMENTS = { { "burn", "ember" }, { "chill", "frost" }, { "chain", "storm" }, { "poison", "venom" } }

function Stats.elementsOf(bookElement: string, inventory: { string }): { string }
	local elements: { string } = {}
	if bookElement ~= "" then
		table.insert(elements, bookElement)
	end
	if table.find(inventory, "single_flame") then
		return elements
	end
	local cold = table.find(inventory, "cold_hearth") ~= nil
	for _, id in inventory do
		local relic = Relics.byId[id]
		if relic then
			for _, pair in EFFECT_ELEMENTS do
				if cold and pair[1] == "burn" then
					continue
				end
				if (relic.effects[pair[1]] or 0) > 0 and not table.find(elements, pair[2]) then
					table.insert(elements, pair[2])
				end
			end
		end
	end
	return elements
end

return Stats
