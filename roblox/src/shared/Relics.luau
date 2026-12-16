--!strict
-- Relics ported from assets/data.json in the Godot game: same names, words
-- and numbers. Milestone 1 carries the 31 whose powers the Roblox spell
-- system already supports; the rest join as their powers are ported.
--
-- unlockLevel: the account level that adds a relic to the random pools.
-- New players start with a smaller, readable pool (design doc: unlocks
-- only, never stat upgrades).

export type Relic = {
	id: string,
	name: string,
	description: string,
	rarity: string,
	tag: string,
	effects: { [string]: number },
	unlockLevel: number,
}

local Relics = {}

local list: { Relic } = {
	{
		id = "warm_wax",
		name = "Warm Wax",
		description = "Each spell strikes 35% harder.",
		rarity = "common",
		tag = "POWER",
		effects = { damage = 0.35 },
		unlockLevel = 1,
	},
	{
		id = "quick_wick",
		name = "Quick Wick",
		description = "Cast 28% faster.",
		rarity = "common",
		tag = "TEMPO",
		effects = { rate = 0.28 },
		unlockLevel = 1,
	},
	{
		id = "soft_boots",
		name = "Soft Boots",
		description = "Move 20% faster.",
		rarity = "common",
		tag = "MOTION",
		effects = { speed = 0.2 },
		unlockLevel = 1,
	},
	{
		id = "heartstone",
		name = "Heartstone",
		description = "Gain two heart containers, filled.",
		rarity = "common",
		tag = "VITALITY",
		effects = { max_hp = 4 },
		unlockLevel = 1,
	},
	{
		id = "long_match",
		name = "Long Match",
		description = "Spells fly 55% farther.",
		rarity = "common",
		tag = "REACH",
		effects = { range = 0.55 },
		unlockLevel = 1,
	},
	{
		id = "brass_barrel",
		name = "Brass Lens",
		description = "Spells fly 40% faster and strike 15% harder.",
		rarity = "common",
		tag = "POWER",
		effects = { shot_speed = 0.4, damage = 0.15 },
		unlockLevel = 1,
	},
	{
		id = "heavy_ember",
		name = "Heavy Ember",
		description = "55% more damage; cast 10% slower.",
		rarity = "common",
		tag = "POWER",
		effects = { damage = 0.55, rate = -0.1 },
		unlockLevel = 1,
	},
	{
		id = "lucky_penny",
		name = "Lucky Penny",
		description = "12% more critical strikes and far better loot.",
		rarity = "common",
		tag = "FORTUNE",
		effects = { crit = 0.12, luck = 2 },
		unlockLevel = 2,
	},
	{
		id = "wide_wick",
		name = "Wide Wick",
		description = "Spells are 70% larger.",
		rarity = "common",
		tag = "REACH",
		effects = { size = 0.7 },
		unlockLevel = 1,
	},
	{
		id = "red_thread",
		name = "Red Thread",
		description = "Critical strikes deal 110% more damage.",
		rarity = "common",
		tag = "FORTUNE",
		effects = { crit_damage = 1.1 },
		unlockLevel = 2,
	},
	{
		id = "second_wind",
		name = "Second Wind",
		description = "Dash recharges 33% faster.",
		rarity = "common",
		tag = "MOTION",
		effects = { dash_cd = 0.33 },
		unlockLevel = 1,
	},
	{
		id = "sharp_spark",
		name = "Sharp Spark",
		description = "18% more critical strikes; spells fly 18% faster.",
		rarity = "common",
		tag = "FORTUNE",
		effects = { crit = 0.18, shot_speed = 0.18 },
		unlockLevel = 1,
	},
	{
		id = "pocket_change",
		name = "Pocket Change",
		description = "Foes drop 60% more coins.",
		rarity = "common",
		tag = "FORTUNE",
		effects = { coin_bonus = 0.6 },
		unlockLevel = 2,
	},
	{
		id = "splinter",
		name = "Splinter",
		description = "Spells pass through two more foes.",
		rarity = "uncommon",
		tag = "PIERCE",
		effects = { pierce = 2 },
		unlockLevel = 1,
	},
	{
		id = "skipping_stone",
		name = "Skipping Stone",
		description = "Spells skip off three walls.",
		rarity = "uncommon",
		tag = "BOUNCE",
		effects = { bounce = 3 },
		unlockLevel = 3,
	},
	{
		id = "seeking_spark",
		name = "Seeking Spark",
		description = "Spells turn to seek nearby foes.",
		rarity = "uncommon",
		tag = "HOMING",
		effects = { homing = 3.0 },
		unlockLevel = 1,
	},
	{
		id = "chili_oil",
		name = "Chili Oil",
		description = "Spells set foes burning fiercely.",
		rarity = "uncommon",
		tag = "FIRE",
		effects = { burn = 1.5 },
		unlockLevel = 1,
	},
	{
		id = "winter_mint",
		name = "Winter Mint",
		description = "Spells chill foes to a crawl.",
		rarity = "uncommon",
		tag = "FROST",
		effects = { chill = 1.5 },
		unlockLevel = 1,
	},
	{
		id = "bitter_tea",
		name = "Bitter Tea",
		description = "Spells poison foes for four seconds.",
		rarity = "uncommon",
		tag = "POISON",
		effects = { poison = 1.5 },
		unlockLevel = 2,
	},
	{
		id = "copper_wire",
		name = "Copper Wire",
		description = "Each hit arcs on to two more foes.",
		rarity = "uncommon",
		tag = "LIGHTNING",
		effects = { chain = 2 },
		unlockLevel = 1,
	},
	{
		id = "firecracker",
		name = "Firecracker",
		description = "Spells burst on impact.",
		rarity = "uncommon",
		tag = "BLAST",
		effects = { explosion = 1.6 },
		unlockLevel = 1,
	},
	{
		id = "forked_wick",
		name = "Forked Wick",
		description = "Cast one more spell with every volley, at full strength.",
		rarity = "uncommon",
		tag = "MULTISHOT",
		effects = { shots = 1 },
		unlockLevel = 1,
	},
	{
		id = "rear_view",
		name = "Backward Glance",
		description = "Also cast behind you; 10% more damage.",
		rarity = "uncommon",
		tag = "MULTISHOT",
		effects = { backshot = 1, damage = 0.1 },
		unlockLevel = 3,
	},
	{
		id = "side_candles",
		name = "Side Candles",
		description = "Also cast a spell to each side; 10% more damage.",
		rarity = "uncommon",
		tag = "MULTISHOT",
		effects = { side_shot = 1, damage = 0.1 },
		unlockLevel = 3,
	},
	{
		id = "honeycomb",
		name = "Honeycomb",
		description = "6% of hits heal you.",
		rarity = "uncommon",
		tag = "VITALITY",
		effects = { lifesteal = 0.06 },
		unlockLevel = 2,
	},
	{
		id = "hunters_mark",
		name = "Hunter’s Mark",
		description = "Spells deal 60% more to wounded foes.",
		rarity = "uncommon",
		tag = "POWER",
		effects = { execute = 0.6 },
		unlockLevel = 2,
	},
	{
		id = "amber_guard",
		name = "Amber Guard",
		description = "Block the first hit in every room; gain a heart.",
		rarity = "uncommon",
		tag = "DEFENSE",
		effects = { shield = 1, max_hp = 2 },
		unlockLevel = 4,
	},
	{
		id = "twin_flame",
		name = "Twin Flame",
		description = "Two more spells with every volley; each 10% weaker.",
		rarity = "rare",
		tag = "MULTISHOT",
		effects = { shots = 2, damage = -0.1 },
		unlockLevel = 4,
	},
	{
		id = "shattered_star",
		name = "Shattered Star",
		description = "Spells shatter into three on impact.",
		rarity = "rare",
		tag = "SPLIT",
		effects = { split = 3 },
		unlockLevel = 5,
	},
	{
		id = "storm_lantern",
		name = "Storm Lantern",
		description = "Hits arc through four foes; cast 15% faster.",
		rarity = "rare",
		tag = "LIGHTNING",
		effects = { chain = 4, rate = 0.15 },
		unlockLevel = 5,
	},
	{
		id = "glass_sun",
		name = "Glass Sun",
		description = "Spells strike two and a half times as hard; lose a heart container.",
		rarity = "mythic",
		tag = "POWER",
		effects = { damage = 1.5, max_hp = -2 },
		unlockLevel = 6,
	},
	{
		id = "thousand_wicks",
		name = "Thousand Wicks",
		description = "Five more spells with every volley and 35% faster casting.",
		rarity = "mythic",
		tag = "MULTISHOT",
		effects = { shots = 5, rate = 0.35, damage = -0.2 },
		unlockLevel = 7,
	},
}

Relics.list = list
Relics.byId = {} :: { [string]: Relic }
for _, relic in list do
	Relics.byId[relic.id] = relic
end

-- How often each rarity turns up, by weight.
Relics.RARITY_WEIGHT = { common = 10, uncommon = 6, rare = 2.2, mythic = 0.6 }
Relics.RARITY_COLOR = {
	common = Color3.fromRGB(214, 200, 176),
	uncommon = Color3.fromRGB(126, 205, 140),
	rare = Color3.fromRGB(120, 170, 255),
	mythic = Color3.fromRGB(255, 160, 90),
}

-- Pairings: two relics carried together unlock something new
-- (docs/COMBINATIONS.md). Milestone 1 ports three.
Relics.pairings = {
	{
		id = "powder_keg",
		name = "Powder Keg",
		relics = { "chili_oil", "firecracker" },
		description = "Foes you set burning explode when they fall.",
	},
	{
		id = "icicle",
		name = "Icicle",
		relics = { "winter_mint", "splinter" },
		description = "Piercing spells shatter chilled foes as they pass through.",
	},
	{
		id = "ricochet_arc",
		name = "Ricochet Arc",
		relics = { "copper_wire", "skipping_stone" },
		description = "Every ricochet throws lightning at the nearest foe.",
	},
}

-- Relics in the random pool at an account level.
function Relics.poolFor(level: number): { Relic }
	local pool = {}
	for _, relic in list do
		if relic.unlockLevel <= level then
			table.insert(pool, relic)
		end
	end
	return pool
end

-- Pairings completed by an inventory: { [pairingId] = true }.
function Relics.pairingsOf(inventory: { string }): { [string]: boolean }
	local owned: { [string]: boolean } = {}
	for _, id in inventory do
		owned[id] = true
	end
	local found = {}
	for _, pairing in Relics.pairings do
		if owned[pairing.relics[1]] and owned[pairing.relics[2]] then
			found[pairing.id] = true
		end
	end
	return found
end

return Relics
