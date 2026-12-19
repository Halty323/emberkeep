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

-- The elements a hit carries: the book's, plus those its relics bring
-- (scripts/items/synergies.gd elements_of): burning brings ember, chill
-- frost, chains storm, poison venom.
local EFFECT_ELEMENTS = { { "burn", "ember" }, { "chill", "frost" }, { "chain", "storm" }, { "poison", "venom" } }

function Stats.elementsOf(bookElement: string, inventory: { string }): { string }
	local elements: { string } = {}
	if bookElement ~= "" then
		table.insert(elements, bookElement)
	end
	for _, id in inventory do
		local relic = Relics.byId[id]
		if relic then
			for _, pair in EFFECT_ELEMENTS do
				if (relic.effects[pair[1]] or 0) > 0 and not table.find(elements, pair[2]) then
					table.insert(elements, pair[2])
				end
			end
		end
	end
	return elements
end

return Stats
