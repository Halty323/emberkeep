--!strict
-- Pickups, held (active) items and drop tables, ported from
-- content/pickups.json, content/actives.json and content/drop_tables.json.
--
-- Emberkeep's current expeditions (balance version 3) roll the leaner
-- "_hard" tables, so those are the ones kept here, under their plain names.
-- A table never grants a held item on its own: only a chest may (Godot's
-- ExpeditionBalance.allows_active).

local Rng = require(script.Parent.Rng)

export type Pickup = {
	id: string,
	name: string,
	kind: string, -- coin, heal, ward, key, bomb, battery, battery_full
	value: number,
	cap: number?,
	visual: string,
	color: Color3,
	scale: number,
}

export type Active = {
	id: string,
	name: string,
	description: string,
	handler: string,
	cooldown: number,
	coinCost: number,
	params: { [string]: any },
	color: Color3,
	wakes: string?, -- the champion that has to be woken for it (Shared/Waking)
}

export type Roll = {
	coins: number?,
	minimum: number?,
	pickup: string?,
	chance: number?,
	luck: number?,
	count: number?,
	oneOf: { { pickup: string, weight: number, count: number? } }?,
	active: number?,
}

export type Drop = { def: string?, active: string? }

local Items = {}

local function pickup(id, name, kind, value, cap, visual, color, scale): Pickup
	return {
		id = id,
		name = name,
		kind = kind,
		value = value,
		cap = cap,
		visual = visual,
		color = Color3.fromHex(color),
		scale = scale,
	}
end

Items.pickups = {
	copper_coin = pickup("copper_coin", "Copper coin", "coin", 1, nil, "coin", "e7bd70", 1.0),
	silver_coin = pickup("silver_coin", "Silver coin", "coin", 5, nil, "coin", "d9dde0", 1.3),
	half_heart = pickup("half_heart", "Half heart", "heal", 1, nil, "heart", "d99083", 0.8),
	full_heart = pickup("full_heart", "Full heart", "heal", 2, nil, "heart", "e8897a", 1.15),
	ward = pickup("ward", "Ward", "ward", 1, 3, "ward", "a3dacf", 1.0),
	key = pickup("key", "Key", "key", 1, 9, "key", "e3c27a", 1.0),
	bomb = pickup("bomb", "Bomb", "bomb", 1, 9, "bomb", "6a6e70", 1.0),
	small_battery = pickup("small_battery", "Small battery", "battery", 15, nil, "battery", "9fd3c7", 1.0),
	full_battery = pickup("full_battery", "Full battery", "battery_full", 1, nil, "battery", "c4f2dd", 1.3),
} :: { [string]: Pickup }

local function active(id, name, description, handler, cooldown, coinCost, params, color): Active
	return {
		id = id,
		name = name,
		description = description,
		handler = handler,
		cooldown = cooldown,
		coinCost = coinCost,
		params = params,
		color = Color3.fromHex(color),
	}
end

Items.actives = {
	active("pocket_hearth", "Pocket Hearth", "Spend 3 coins to heal 2; foes close by catch fire.", "heal", 60, 3, { amount = 2 }, "f2b26b"),
	active(
		"gale_bell",
		"Gale Bell",
		"Clear nearby hostile embers and push foes away; burning foes spread their fire.",
		"gale",
		35,
		0,
		{ radius = 6.5, push = 9.0 },
		"c8e0e4"
	),
	active(
		"ember_flask",
		"Ember Flask",
		"Release a ring of burning embers.",
		"ember_burst",
		25,
		0,
		{ count = 14, damage = 7.0, speed = 11.0, burn = 1.0 },
		"f28b5c"
	),
	active(
		"winter_globe",
		"Winter Globe",
		"Slow and chill every foe in the room for 4 seconds.",
		"slow_field",
		45,
		0,
		{ duration = 4.0, slow = 0.55, boss_slow = 0.25 },
		"a2e2e3"
	),
	active(
		"copper_kettle",
		"Copper Kettle",
		"For 8 seconds, hit 35% harder, cast 30% faster and soak every foe you hit.",
		"modifier",
		60,
		0,
		{ duration = 8.0, damage = 0.35, rate = 0.3, wet = 1.0 },
		"d58d5a"
	),
	active(
		"moth_jar",
		"Moth Jar",
		"Two moths flutter out and nip at foes for 12 seconds, carrying your spellbook's element.",
		"companions",
		45,
		0,
		{ count = 2, duration = 12.0, damage = 6.0 },
		"e7d9a6"
	),
	active(
		"miners_lantern",
		"Miner's Lantern",
		"Shows a hidden seam in this room, if there is one.",
		"secret_hint",
		40,
		0,
		{ duration = 10.0 },
		"f6d48a"
	),
	active("bell_jar", "Bell Jar", "Shelter under glass: untouchable for 3 seconds.", "invulnerable", 50, 0, { duration = 3.0 }, "d6e9f0"),
	-- New in the player-ready update: two for a party, two for anyone.
	active(
		"rally_horn",
		"Rally Horn",
		"You and every ally within 8 metres gain a ward and cast faster for 6 seconds; a fallen ally in reach is rekindled at once.",
		"rally",
		70,
		0,
		{ radius = 8.0, duration = 6.0 },
		"ffc98a"
	),
	active(
		"chain_hook",
		"Chain Hook",
		"Yank every foe within 7 metres toward you and lay them bare for 4 seconds.",
		"hook",
		35,
		0,
		{ radius = 7.0, duration = 4.0, pull = 0.7 },
		"c9b79a"
	),
	active(
		"mirror_lantern",
		"Mirror Lantern",
		"Turn every hostile ember within 6 metres into a spell of your own, flying at the nearest foe.",
		"reflect",
		30,
		0,
		{ radius = 6.0, damage = 8.0 },
		"e0f4ff"
	),
	active(
		"ember_totem",
		"Ember Totem",
		"Plant a totem that casts at the nearest foe twice a second for 10 seconds.",
		"totem",
		55,
		0,
		{ duration = 10.0, every = 0.5, damage = 5.0, range = 9.0 },
		"ff9a4a"
	),
	-- Gifts of the champions that wake in the tower.
	active(
		"hungry_chest",
		"Hungry Chest",
		"Swallows the nearest ordinary foe whole and spits out 3 coins. Champions and bosses only get bitten.",
		"swallow",
		50,
		0,
		{ range = 7.0, coins = 3, bite = 40.0 },
		"e0b050"
	),
	active(
		"rolling_keg",
		"Rolling Keg",
		"Sets a keg rolling ahead of you. It bursts on the first thing it meets.",
		"keg",
		30,
		0,
		{ speed = 9.0, range = 14.0, radius = 2.8, damage = 30.0 },
		"c9803f"
	),
	active(
		"pocket_dark",
		"Pocket Dark",
		"Puts out every lantern in the room. Foes lose sight of you for 5 seconds.",
		"dark",
		50,
		0,
		{ duration = 5.0 },
		"8d7bd0"
	),
	active(
		"paper_swarm",
		"Paper Swarm",
		"Lets out a flock of paper birds for 8 seconds. Foes chase the flock instead of you, and it nips them.",
		"flock",
		50,
		0,
		{ duration = 8.0, damage = 4.0, range = 9.0 },
		"d9cdec"
	),
	active(
		"parry_glove",
		"Parry Glove",
		"For a blink you can throw anything back: embers turn on their casters and foes who touch you reel.",
		"parry",
		8,
		0,
		{ window = 0.55, damage = 16.0, stun = 1.5 },
		"e06a5a"
	),
	active(
		"stopped_watch",
		"Stopped Watch",
		"Stops every foe and every ember in the room for 3 seconds. Bosses stop for one.",
		"stop_time",
		60,
		0,
		{ duration = 3.0, boss = 1.0 },
		"d8c07a"
	),
}
for id, champion in
	{
		hungry_chest = "grand_mimic",
		rolling_keg = "kegmaster",
		pocket_dark = "lamp_thief",
		paper_swarm = "swarm_mother",
		parry_glove = "duelist",
		stopped_watch = "bellringer",
	}
do
	for _, a in Items.actives do
		if a.id == id then
			a.wakes = champion
		end
	end
end

Items.activeById = {} :: { [string]: Active }
for _, a in Items.actives do
	Items.activeById[a.id] = a
end

Items.CHEST_TABLES = { locked_chest = true, secret_cache = true, normal_chest = true }

Items.tables = {
	enemy_common = {
		{ coins = 0.2 },
		{ pickup = "half_heart", chance = 0.03, luck = 0.008 },
		{ pickup = "bomb", chance = 0.014 },
		{ pickup = "key", chance = 0.016 },
		{ pickup = "small_battery", chance = 0.012 },
	},
	boss = {
		{ coins = 5.0, minimum = 3 },
		{ pickup = "full_heart", chance = 0.35 },
		{ pickup = "key", chance = 0.3 },
	},
	room_clear = {
		{ pickup = "half_heart", chance = 0.12 },
	},
	breakable_small = {
		{ coins = 0.14 },
		{ pickup = "half_heart", chance = 0.018 },
		{ pickup = "bomb", chance = 0.018 },
		{ pickup = "key", chance = 0.014 },
	},
	locked_chest = {
		{ coins = 3.0, minimum = 1 },
		{
			oneOf = {
				{ pickup = "bomb", weight = 3 },
				{ pickup = "half_heart", weight = 3 },
				{ pickup = "ward", weight = 1 },
				{ pickup = "small_battery", weight = 1 },
				{ pickup = "key", weight = 1 },
			},
		},
		{ active = 0.25 },
	},
	secret_cache = {
		{ coins = 5.0, minimum = 3 },
		{ pickup = "bomb", chance = 0.65 },
		{ pickup = "ward", chance = 0.35 },
		{ pickup = "key", chance = 0.25 },
		{ active = 0.22 },
	},
	normal_chest = {
		{ coins = 2.0 },
		{
			oneOf = {
				{ pickup = "bomb", weight = 3 },
				{ pickup = "half_heart", weight = 3 },
				{ pickup = "key", weight = 2 },
				{ pickup = "small_battery", weight = 1 },
			},
		},
		{ active = 0.18 },
	},
} :: { [string]: { Roll } }

-- Coins as silver fives and copper ones.
function Items.coins(amount: number): { Drop }
	local out: { Drop } = {}
	for _ = 1, amount // 5 do
		table.insert(out, { def = "silver_coin" })
	end
	for _ = 1, amount % 5 do
		table.insert(out, { def = "copper_coin" })
	end
	return out
end

-- Resolves a table into concrete drops. `source` must be "chest" for a
-- held item to be possible; `exclude` is the item already in hand. A
-- champion's item is possible only for a climber who has woken it (`woken`).
function Items.roll(
	tableId: string,
	rng: Rng.Rng,
	luck: number?,
	coinBonus: number?,
	exclude: string?,
	source: string?,
	woken: { string }?
): { Drop }
	local rolls = Items.tables[tableId]
	assert(rolls, `unknown drop table {tableId}`)
	local out: { Drop } = {}
	for _, entry in rolls do
		if entry.coins then
			local expected = entry.coins * (1 + (coinBonus or 0))
			local whole = math.floor(expected)
			local amount = whole + (if rng:next() < expected - whole then 1 else 0)
			for _, d in Items.coins(math.max(amount, entry.minimum or 0)) do
				table.insert(out, d)
			end
		elseif entry.pickup then
			if rng:next() < (entry.chance or 1) + (entry.luck or 0) * (luck or 0) then
				for _ = 1, entry.count or 1 do
					table.insert(out, { def = entry.pickup })
				end
			end
		elseif entry.oneOf then
			local total = 0
			for _, choice in entry.oneOf do
				total += choice.weight
			end
			local pick = rng:next() * total
			for _, choice in entry.oneOf do
				pick -= choice.weight
				if pick <= 0 then
					for _ = 1, choice.count or 1 do
						table.insert(out, { def = choice.pickup })
					end
					break
				end
			end
		elseif entry.active then
			if source ~= "chest" or not Items.CHEST_TABLES[tableId] then
				continue
			end
			local value = rng:next()
			local pool = {}
			for _, a in Items.actives do
				local awake = a.wakes == nil or (woken ~= nil and table.find(woken, a.wakes) ~= nil)
				if a.id ~= exclude and awake then
					table.insert(pool, a)
				end
			end
			if value < entry.active and #pool > 0 then
				table.insert(out, { active = pool[rng:int(1, #pool)].id })
			end
		end
	end
	return out
end

return Items
