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
	}
end

-- Stats from a relic inventory (ids, duplicates stack).
function Stats.fromRelics(inventory: { string }): Stats
	local stats = Stats.base()
	for _, id in inventory do
		local relic = Relics.byId[id]
		if relic then
			for k, v in relic.effects do
				stats[k] = (stats[k] or 0) + v
			end
		end
	end
	stats.max_hp = math.max(2, stats.max_hp)
	stats.range = math.max(0.35, stats.range)
	stats.damage = math.max(0.3, stats.damage)
	stats.rate = math.clamp(stats.rate, 0.35, 5.0)
	stats.speed = math.clamp(stats.speed, 0.55, 2.2)
	stats.size = math.clamp(stats.size, 0.5, 3.0)
	return stats
end

-- The numbers a spell carries: the player's stats plus the book's effects.
function Stats.forSpell(stats: Stats, bookEffects: { [string]: number }): Stats
	local out = table.clone(stats)
	for k, v in bookEffects do
		out[k] = (out[k] or 0) + v
	end
	out.size = math.clamp(out.size, 0.5, 3.0)
	return out
end

-- The elements a hit carries: the book's, plus relics that add their own.
-- Chili Oil adds ember, Winter Mint frost, Bitter Tea venom, Copper Wire and
-- Storm Lantern storm.
local RELIC_ELEMENTS: { [string]: string } = {
	chili_oil = "ember",
	winter_mint = "frost",
	bitter_tea = "venom",
	copper_wire = "storm",
	storm_lantern = "storm",
}

function Stats.elementsOf(bookElement: string, inventory: { string }): { string }
	local elements: { string } = { bookElement }
	for _, id in inventory do
		local element = RELIC_ELEMENTS[id]
		if element and not table.find(elements, element) then
			table.insert(elements, element)
		end
	end
	return elements
end

return Stats
