--!strict
-- Every relic of the Godot game (assets/data.json): same names, words and
-- numbers, with the pairings and resonances of scripts/items/synergies.gd.
--
-- unlockLevel: the account level that adds a relic to the random pools.
-- New players start with a smaller, readable pool (design doc: unlocks
-- only, never stat upgrades). Dark relics are never in the random pools:
-- Death offers them at the altar, for a price in hearts (cost).

export type Relic = {
	id: string,
	name: string,
	description: string,
	rarity: string,
	tag: string,
	effects: { [string]: number },
	unlockLevel: number,
	cost: number?,
	root: string?, -- an Ember Tree Root whose notables open it
	wakes: string?, -- what has to be woken for it (Shared/Waking): it is that thing's gift
	times: { [string]: number }?, -- stats it multiplies, after every relic has added its own
	simple: boolean?, -- a plain stat relic: at most one is offered at a time
	both: boolean?, -- cuts both ways: good for some builds, bad for others
	later: boolean?, -- came after the journal was bound, which counts without it
	deed: string?, -- a Great Relic that a deed opens (Shared/Deeds)
}

export type Pairing = { id: string, name: string, relics: { string }, color: Color3, description: string, hint: string }
export type Resonance = { name: string, relics: { string }, description: string, hint: string }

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
		simple = true,
	},
	{
		id = "quick_wick",
		name = "Quick Wick",
		description = "Cast 28% faster.",
		rarity = "common",
		tag = "TEMPO",
		effects = { rate = 0.28 },
		unlockLevel = 1,
		simple = true,
	},
	{
		id = "soft_boots",
		name = "Soft Boots",
		description = "Move 20% faster.",
		rarity = "common",
		tag = "MOTION",
		effects = { speed = 0.2 },
		unlockLevel = 1,
		simple = true,
	},
	{
		id = "heartstone",
		name = "Heartstone",
		description = "Gain two heart containers, filled.",
		rarity = "common",
		tag = "VITALITY",
		effects = { max_hp = 4 },
		unlockLevel = 1,
		simple = true,
	},
	{
		id = "long_match",
		name = "Long Match",
		description = "Spells fly 55% farther.",
		rarity = "common",
		tag = "REACH",
		effects = { range = 0.55 },
		unlockLevel = 1,
		simple = true,
	},
	{
		id = "brass_barrel",
		name = "Brass Lens",
		description = "A spell that flies through lantern light strikes half again as hard.",
		rarity = "common",
		tag = "LIGHT",
		effects = { lens = 1 },
		unlockLevel = 1,
	},
	{
		id = "heavy_ember",
		name = "Heavy Ember",
		description = "A third of the casts, each larger and nearly three times as hard.",
		rarity = "common",
		tag = "POWER",
		effects = { size = 0.25 },
		unlockLevel = 1,
		times = { rate = 1 / 3, power = 2.9 },
		both = true,
	},
	{
		id = "lucky_penny",
		name = "Lucky Penny",
		description = "8% more critical strikes. A critical kill flips a coin: double loot, or the foe explodes.",
		rarity = "common",
		tag = "FORTUNE",
		effects = { crit = 0.08, penny = 1 },
		unlockLevel = 2,
	},
	{
		id = "lodestone",
		name = "Lodestone",
		description = "Pickups fly to you from across the room.",
		rarity = "common",
		tag = "FORTUNE",
		effects = { magnet = 4.5 },
		unlockLevel = 1,
		simple = true,
	},
	{
		id = "pocket_change",
		name = "Pocket Change",
		description = "Foes drop 60% more coins.",
		rarity = "common",
		tag = "FORTUNE",
		effects = { coin_bonus = 0.6 },
		unlockLevel = 2,
		simple = true,
	},
	{
		id = "sugar_rush",
		name = "Sugar Rush",
		description = "Every pickup gives you four seconds of rush: cast and run a third faster.",
		rarity = "common",
		tag = "TEMPO",
		effects = { rush = 1 },
		unlockLevel = 2,
	},
	{
		id = "wide_wick",
		name = "Wide Wick",
		description = "Spells grow as they fly, up to twice their size.",
		rarity = "common",
		tag = "REACH",
		effects = { swell = 1 },
		unlockLevel = 1,
	},
	{
		id = "steady_hand",
		name = "Steady Hand",
		description = "25% more damage, and every spell knocks foes well back.",
		rarity = "common",
		tag = "POWER",
		effects = { damage = 0.25, knockback = 1.0 },
		unlockLevel = 1,
		simple = true,
	},
	{
		id = "red_thread",
		name = "Red Thread",
		description = "Critical strikes deal 110% more damage.",
		rarity = "common",
		tag = "FORTUNE",
		effects = { crit_damage = 1.1 },
		unlockLevel = 2,
		simple = true,
	},
	{
		id = "second_wind",
		name = "Second Wind",
		description = "Dash recharges 15% faster. Dash through an ember and you can dash again at once.",
		rarity = "common",
		tag = "MOTION",
		effects = { dash_cd = 0.15, gust = 1 },
		unlockLevel = 1,
	},
	{
		id = "dried_rose",
		name = "Dried Rose",
		description = "Heal a whole heart after every third room cleared.",
		rarity = "common",
		tag = "VITALITY",
		effects = { room_heal = 2 },
		unlockLevel = 1,
		simple = true,
	},
	{
		id = "warm_soup",
		name = "Warm Soup",
		description = "Gain one and a half hearts and move 10% faster.",
		rarity = "common",
		tag = "VITALITY",
		effects = { max_hp = 3, speed = 0.1 },
		unlockLevel = 2,
		simple = true,
	},
	{
		id = "sharp_spark",
		name = "Sharp Spark",
		description = "18% more critical strikes; spells fly 18% faster.",
		rarity = "common",
		tag = "FORTUNE",
		effects = { crit = 0.18, shot_speed = 0.18 },
		unlockLevel = 1,
		simple = true,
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
		id = "moon_shard",
		name = "Moon Shard",
		description = "Spells weave as they fly and strike 30% harder.",
		rarity = "uncommon",
		tag = "WEAVE",
		effects = { wave = 1, damage = 0.3 },
		unlockLevel = 3,
	},
	{
		id = "thorn_crown",
		name = "Thorn Crown",
		description = "Taking a hit sears every foe nearby.",
		rarity = "uncommon",
		tag = "DEFENSE",
		effects = { thorns = 5 },
		unlockLevel = 2,
	},
	{
		id = "cinder_steps",
		name = "Cinder Steps",
		description = "Dashing burns every foe you pass through.",
		rarity = "uncommon",
		tag = "DASH",
		effects = { dash_damage = 12 },
		unlockLevel = 3,
	},
	{
		id = "snowglobe",
		name = "Snowglobe",
		description = "Dashing scatters a ring of icy sparks.",
		rarity = "uncommon",
		tag = "DASH",
		effects = { dash_nova = 1.5 },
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
		simple = true,
	},
	{
		id = "firefly_jar",
		name = "Firefly Jar",
		description = "Two fireflies circle you and burn the foes they touch.",
		rarity = "uncommon",
		tag = "ORBITAL",
		effects = { orbitals = 2 },
		unlockLevel = 3,
	},
	{
		id = "hungry_flame",
		name = "Hungry Flame",
		description = "Each kill briefly quickens your casting.",
		rarity = "uncommon",
		tag = "TEMPO",
		effects = { kill_haste = 0.2 },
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
		id = "last_light",
		name = "Last Light",
		description = "Below half health, spells strike 55% harder.",
		rarity = "uncommon",
		tag = "POWER",
		effects = { low_hp = 0.55 },
		unlockLevel = 3,
	},
	{
		id = "honeycomb",
		name = "Honeycomb",
		description = "Every tenth foe you fell leaves a drop of honey that heals whoever picks it up.",
		rarity = "uncommon",
		tag = "VITALITY",
		effects = { honey = 1 },
		unlockLevel = 2,
	},
	{
		id = "old_clock",
		name = "Old Clock",
		description = "Every twelve seconds of a fight, time stops for every foe for a moment.",
		rarity = "uncommon",
		tag = "TEMPO",
		effects = { old_clock = 1 },
		unlockLevel = 2,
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
		id = "living_coal",
		name = "Living Coal",
		description = "Spells hunt foes down and set them blazing.",
		rarity = "rare",
		tag = "FIRE",
		effects = { homing = 4, burn = 2 },
		unlockLevel = 5,
	},
	{
		id = "deep_freeze",
		name = "Deep Freeze",
		description = "Spells freeze foes nearly solid; 30% more damage.",
		rarity = "rare",
		tag = "FROST",
		effects = { chill = 3, damage = 0.3 },
		unlockLevel = 4,
	},
	{
		id = "sunseed",
		name = "Sunseed",
		description = "Spells burst like small suns; 30% more damage.",
		rarity = "rare",
		tag = "BLAST",
		effects = { explosion = 3, damage = 0.3 },
		unlockLevel = 5,
	},
	{
		id = "moth_wings",
		name = "Moth Wings",
		description = "You can dash twice in a row. Move 15% faster.",
		rarity = "rare",
		tag = "MOTION",
		effects = { speed = 0.15, wings = 1 },
		unlockLevel = 4,
	},
	{
		id = "ghost_thread",
		name = "Ghost Thread",
		description = "Spells pass through six foes and fly 30% faster.",
		rarity = "rare",
		tag = "PIERCE",
		effects = { pierce = 6, shot_speed = 0.3 },
		unlockLevel = 5,
	},
	{
		id = "bottled_dawn",
		name = "Bottled Dawn",
		description = "Gain three hearts, filled, and strike 15% harder.",
		rarity = "rare",
		tag = "VITALITY",
		effects = { max_hp = 6, damage = 0.15 },
		unlockLevel = 4,
		simple = true,
	},
	{
		id = "tiny_planets",
		name = "Tiny Planets",
		description = "Four little worlds orbit you and strike foes.",
		rarity = "rare",
		tag = "ORBITAL",
		effects = { orbitals = 4 },
		unlockLevel = 5,
	},
	{
		id = "blood_orange",
		name = "Blood Orange",
		description = "4% of hits heal you. Healing you cannot use makes your next five casts strike twice as hard.",
		rarity = "rare",
		tag = "VITALITY",
		effects = { lifesteal = 0.04, squeeze = 1 },
		unlockLevel = 4,
	},
	{
		id = "mirror_box",
		name = "Mirror Box",
		description = "Spells bounce five times, and you also cast behind you.",
		rarity = "rare",
		tag = "BOUNCE",
		effects = { bounce = 5, backshot = 1 },
		unlockLevel = 5,
	},
	{
		id = "return_address",
		name = "Return Address",
		description = "Spells turn back to you mid-flight, piercing two foes; 20% more damage.",
		rarity = "rare",
		tag = "RETURN",
		effects = { returning = 1, pierce = 2, damage = 0.2 },
		unlockLevel = 4,
	},
	{
		id = "velvet_mantle",
		name = "Velvet Mantle",
		description = "Blocks the first hit of every fight and throws it back at whoever dealt it.",
		rarity = "rare",
		tag = "DEFENSE",
		effects = { shield = 1, mantle = 1 },
		unlockLevel = 5,
	},
	{
		id = "glass_sun",
		name = "Glass Sun",
		description = "Strike two and a half times as hard. Each hit you take cracks a relic until the next floor.",
		rarity = "mythic",
		tag = "POWER",
		effects = { glass_sun = 1 },
		unlockLevel = 6,
		times = { damage = 2.5 },
		both = true,
	},
	{
		id = "little_supernova",
		name = "Little Supernova",
		description = "Spells split, burst and set everything burning.",
		rarity = "mythic",
		tag = "BLAST",
		effects = { split = 3, explosion = 2.4, burn = 1.5 },
		unlockLevel = 7,
	},
	{
		id = "aurora",
		name = "Aurora",
		description = "Seeking, freezing spells that arc through three foes.",
		rarity = "mythic",
		tag = "FROST",
		effects = { homing = 3.5, chill = 2, chain = 3 },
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
	{
		id = "eternal_hearth",
		name = "Eternal Hearth",
		description = "Gain a heart. A small hearth burns where you enter each fight: stand by it to mend.",
		rarity = "mythic",
		tag = "VITALITY",
		effects = { max_hp = 2, hearth = 1 },
		unlockLevel = 7,
	},
	{
		id = "comet_heart",
		name = "Comet Heart",
		description = "Dashes erupt in starfire, four comets orbit you, and you dash far more often.",
		rarity = "mythic",
		tag = "DASH",
		effects = { dash_nova = 3, dash_damage = 24, orbitals = 4, dash_cd = 0.5 },
		unlockLevel = 6,
	},
	{
		id = "black_wick",
		name = "Black Wick",
		description = "80% more damage, but your casting slowly puts the lanterns out.",
		rarity = "dark",
		tag = "POWER",
		effects = { damage = 0.8, black_wick = 1 },
		unlockLevel = 99,
		cost = 5,
		both = true,
	},
	{
		id = "hollow_crown",
		name = "Hollow Crown",
		description = "Half of what your spells hit is struck critically. The other half feels nothing.",
		rarity = "dark",
		tag = "FORTUNE",
		effects = { crit_damage = 0.9, hollow = 1 },
		unlockLevel = 99,
		cost = 4,
		both = true,
	},
	{
		id = "widows_lantern",
		name = "Widow's Lantern",
		description = "Four more spells with every volley and 25% faster casting.",
		rarity = "dark",
		tag = "MULTISHOT",
		effects = { shots = 4, rate = 0.25 },
		unlockLevel = 99,
		cost = 5,
	},
	{
		id = "grave_glass",
		name = "Grave Glass",
		description = "Spells pierce three foes and shatter on every hit.",
		rarity = "dark",
		tag = "SPLIT",
		effects = { pierce = 3, split = 3 },
		unlockLevel = 99,
		cost = 4,
	},
	{
		id = "dark_star",
		name = "Dark Star",
		description = "Seeking spells that burst like dark suns.",
		rarity = "dark",
		tag = "BLAST",
		effects = { homing = 3, explosion = 2.6 },
		unlockLevel = 99,
		cost = 4,
	},
	{
		id = "starving_flame",
		name = "Starving Flame",
		description = "Kills feed you: much faster casting, and 15% of hits heal you.",
		rarity = "dark",
		tag = "TEMPO",
		effects = { kill_haste = 0.45, lifesteal = 0.15 },
		unlockLevel = 99,
		cost = 3,
	},
	{
		id = "night_moth",
		name = "Night Moth",
		description = "Five moths orbit you; move 25% faster.",
		rarity = "dark",
		tag = "ORBITAL",
		effects = { orbitals = 5, speed = 0.25 },
		unlockLevel = 99,
		cost = 3,
	},
	{
		id = "ash_mantle",
		name = "Ash Mantle",
		description = "Block three hits in every room; whatever hurts you burns.",
		rarity = "dark",
		tag = "DEFENSE",
		effects = { shield = 3, thorns = 8, dash_cd = 0.35 },
		unlockLevel = 99,
		cost = 3,
	},
	{
		id = "echo_bell",
		name = "Echo Bell",
		description = "Every cast rings out again a moment later, as an echo at 60% strength.",
		rarity = "rare",
		tag = "ECHO",
		effects = { echo = 1 },
		unlockLevel = 4,
	},
	{
		id = "war_drum",
		name = "War Drum",
		description = "Every fourth cast is a Great Cast: twice the damage, half again as large. Cast 10% faster.",
		rarity = "uncommon",
		tag = "TEMPO",
		effects = { crescendo = 1, rate = 0.1 },
		unlockLevel = 3,
	},
	{
		id = "black_pearl",
		name = "Black Pearl",
		description = "Every hit drags the foes around it in toward the one struck; 15% more damage.",
		rarity = "rare",
		tag = "PULL",
		effects = { vortex = 1, damage = 0.15 },
		unlockLevel = 5,
	},
	{
		id = "phantom_veil",
		name = "Phantom Veil",
		description = "A phantom of you stands at your shoulder and casts every spell you cast, at 70% strength.",
		rarity = "rare",
		tag = "MULTISHOT",
		effects = { phantom = 1 },
		unlockLevel = 4,
	},
	{
		id = "storm_crown",
		name = "Storm Crown",
		description = "Three hits in ten call lightning down from above onto the foe; every hit arcs on once more.",
		rarity = "mythic",
		tag = "LIGHTNING",
		effects = { thunder = 0.3, chain = 1 },
		unlockLevel = 7,
	},
	{
		id = "phoenix_feather",
		name = "Phoenix Feather",
		description = "Foes that fall erupt in flame where they stood; your spells set foes burning.",
		rarity = "mythic",
		tag = "FIRE",
		effects = { phoenix = 1, burn = 1 },
		unlockLevel = 6,
	},
	{
		id = "prism_lens",
		name = "Prism Lens",
		description = "Every hit throws a ray of light at the nearest other foe.",
		rarity = "rare",
		tag = "LIGHT",
		effects = { prism = 1 },
		unlockLevel = 5,
	},
	{
		id = "seismic_boots",
		name = "Seismic Boots",
		description = "Where your dash ends, the floor erupts in your spellbook's element; dash a little more often.",
		rarity = "uncommon",
		tag = "DASH",
		effects = { quake = 1, dash_cd = 0.15 },
		unlockLevel = 2,
	},
	{
		id = "spyglass",
		name = "Spyglass",
		description = "Spells strike up to 60% harder the farther off their foe stands, and reach 25% farther.",
		rarity = "common",
		tag = "REACH",
		effects = { focus = 1, range = 0.25 },
		unlockLevel = 1,
	},
	{
		id = "meteor_charm",
		name = "Meteor Charm",
		description = "One cast in four also calls a falling star down where you aim.",
		rarity = "rare",
		tag = "BLAST",
		effects = { meteor = 0.25 },
		unlockLevel = 4,
	},
	{
		id = "fractal_seed",
		name = "Fractal Seed",
		description = "Spells split in two on impact, and every shard splits again.",
		rarity = "mythic",
		tag = "SPLIT",
		effects = { split = 2, fractal = 1 },
		unlockLevel = 7,
	},
	{
		id = "crimson_grail",
		name = "Crimson Grail",
		description = "Every kill makes your spells 8% stronger until you leave the room, up to 80%; 5% of hits heal you.",
		rarity = "dark",
		tag = "POWER",
		effects = { bloodlust = 1, lifesteal = 0.05 },
		unlockLevel = 99,
		cost = 4,
	},
}

-- The Roots' relics (player-ready plan, update 3). Each element's three
-- join a climber's pools once they learn any notable on that element's
-- Root of the Ember Tree, so the tree widens what a climb can find. They
-- sing with their element's resonance. Six more open with account level.
local rootRelics: { Relic } = {
	-- Ember
	{
		id = "tinderbox",
		name = "Tinderbox",
		description = "Spells set foes burning, and burning foes take 15% more from you.",
		rarity = "uncommon",
		tag = "FIRE",
		effects = { burn = 1, tinder = 0.15 },
		unlockLevel = 1,
		root = "ember",
	},
	{
		id = "bellows",
		name = "Bellows",
		description = "Kills stoke your kindle twice as hot; 10% more damage.",
		rarity = "common",
		tag = "FIRE",
		effects = { stoke = 1, damage = 0.1 },
		unlockLevel = 1,
		root = "ember",
	},
	{
		id = "pyre_lantern",
		name = "Pyre Lantern",
		description = "Every fifth kill erupts in a firestorm around you that sets every foe near you burning.",
		rarity = "rare",
		tag = "FIRE",
		effects = { pyre = 1 },
		unlockLevel = 1,
		root = "ember",
	},
	-- Frost
	{
		id = "frostbite_gloves",
		name = "Frostbite Gloves",
		description = "Spells chill foes; move 10% faster.",
		rarity = "common",
		tag = "FROST",
		effects = { chill = 1, speed = 0.1 },
		unlockLevel = 1,
		root = "frost",
	},
	{
		id = "icicle_crown",
		name = "Icicle Crown",
		description = "Hits on frozen foes break off two ice shards; 15% more damage.",
		rarity = "uncommon",
		tag = "FROST",
		effects = { icicle = 1, damage = 0.15 },
		unlockLevel = 1,
		root = "frost",
	},
	{
		id = "winters_breath",
		name = "Winter's Breath",
		description = "Every third dash leaves a ring of frost that freezes the foes it touches.",
		rarity = "rare",
		tag = "FROST",
		effects = { winter_breath = 1, dash_cd = 0.1 },
		unlockLevel = 1,
		root = "frost",
	},
	-- Storm
	{
		id = "static_coat",
		name = "Static Coat",
		description = "Hits arc on to one more foe, and your dash shocks every foe beside you.",
		rarity = "common",
		tag = "LIGHTNING",
		effects = { chain = 1, static = 1 },
		unlockLevel = 1,
		root = "storm",
	},
	{
		id = "thunderclap",
		name = "Thunderclap",
		description = "Critical hits clap like thunder, striking every foe within two metres for half the hit.",
		rarity = "uncommon",
		tag = "LIGHTNING",
		effects = { thunderclap = 0.5, crit = 0.05 },
		unlockLevel = 1,
		root = "storm",
	},
	{
		id = "storm_bottle",
		name = "Storm in a Bottle",
		description = "Every five seconds in a fight, lightning strikes the three foes nearest you.",
		rarity = "rare",
		tag = "LIGHTNING",
		effects = { storm_bottle = 1 },
		unlockLevel = 1,
		root = "storm",
	},
	-- Venom
	{
		id = "nettle_wreath",
		name = "Nettle Wreath",
		description = "Spells poison foes; 6% more critical strikes.",
		rarity = "common",
		tag = "POISON",
		effects = { poison = 1, crit = 0.06 },
		unlockLevel = 1,
		root = "venom",
	},
	{
		id = "bile_flask",
		name = "Bile Flask",
		description = "A poisoned foe that falls bursts, poisoning and searing every foe beside it.",
		rarity = "uncommon",
		tag = "POISON",
		effects = { bile = 1 },
		unlockLevel = 1,
		root = "venom",
	},
	{
		id = "widows_kiss",
		name = "Widow's Kiss",
		description = "Spells strike poisoned foes critically 20% more often.",
		rarity = "rare",
		tag = "POISON",
		effects = { widow = 0.2, poison = 0.5 },
		unlockLevel = 1,
		root = "venom",
	},
	-- Radiance
	{
		id = "sun_disc",
		name = "Sun Disc",
		description = "Spells fly 25% faster and lay every foe they strike bare for a moment.",
		rarity = "common",
		tag = "LIGHT",
		effects = { shot_speed = 0.25, flare = 0.8 },
		unlockLevel = 1,
		root = "radiance",
	},
	{
		id = "halo_shard",
		name = "Halo Shard",
		description = "While your hearts are full, spells strike 30% harder.",
		rarity = "uncommon",
		tag = "LIGHT",
		effects = { halo_power = 0.3 },
		unlockLevel = 1,
		root = "radiance",
	},
	{
		id = "dawn_chorus",
		name = "Dawn Chorus",
		description = "Each room you clear mends half a heart for you and every ally within six metres.",
		rarity = "rare",
		tag = "VITALITY",
		effects = { dawn_chorus = 1 },
		unlockLevel = 1,
		root = "radiance",
	},
	-- Glass
	{
		id = "prism_splinter",
		name = "Prism Splinter",
		description = "Spells shatter into two on impact; 8% more critical strikes.",
		rarity = "common",
		tag = "SPLIT",
		effects = { split = 2, crit = 0.08 },
		unlockLevel = 1,
		root = "glass",
	},
	{
		id = "cut_glass",
		name = "Cut Glass",
		description = "Critical strikes deal 50% more damage, and spells pass through one more foe.",
		rarity = "uncommon",
		tag = "SPLIT",
		effects = { crit_damage = 0.5, pierce = 1 },
		unlockLevel = 1,
		root = "glass",
	},
	{
		id = "glass_heart",
		name = "Glass Heart",
		description = "Block the first hit in every room; the blow you block bursts into a ring of shards.",
		rarity = "rare",
		tag = "DEFENSE",
		effects = { shield = 1, glass_heart = 1 },
		unlockLevel = 1,
		root = "glass",
	},
	-- Wax
	{
		id = "candle_stub",
		name = "Candle Stub",
		description = "Gain a heart; each room you clear mends half a heart.",
		rarity = "common",
		tag = "VITALITY",
		effects = { max_hp = 2, heal_each_room = 1 },
		unlockLevel = 1,
		root = "wax",
		simple = true,
	},
	{
		id = "wax_seal",
		name = "Wax Seal",
		description = "When you block a hit, the nearest ally gains a ward too. Gain a ward each room.",
		rarity = "uncommon",
		tag = "DEFENSE",
		effects = { wax_seal = 1, shield = 1 },
		unlockLevel = 1,
		root = "wax",
	},
	{
		id = "drip_candle",
		name = "Drip Candle",
		description = "Spells leave wax where they fly, and foes standing in wax take 20% more from you.",
		rarity = "rare",
		tag = "POWER",
		effects = { wax_trail = 1, waxed = 0.2 },
		unlockLevel = 1,
		root = "wax",
	},
	-- Tide
	{
		id = "sea_glass",
		name = "Sea Glass",
		description = "Spells skip off two walls and soak every foe they strike.",
		rarity = "common",
		tag = "BOUNCE",
		effects = { bounce = 2, soak = 1 },
		unlockLevel = 1,
		root = "tide",
	},
	{
		id = "lifebuoy",
		name = "Lifebuoy",
		description = "You rekindle allies 40% faster, and when an ally falls you gain two wards.",
		rarity = "uncommon",
		tag = "DEFENSE",
		effects = { rekindle = 0.4, lifebuoy = 1 },
		unlockLevel = 1,
		root = "tide",
	},
	{
		id = "maelstrom_pearl",
		name = "Maelstrom Pearl",
		description = "Every eighth hit opens a whirlpool that drags foes in and soaks them.",
		rarity = "rare",
		tag = "PULL",
		effects = { maelstrom = 1, damage = 0.1 },
		unlockLevel = 1,
		root = "tide",
	},
	-- Opened by account level
	{
		id = "pathfinders_compass",
		name = "Pathfinder's Compass",
		description = "Move 12% faster, and your map shows where secret rooms hide.",
		rarity = "common",
		tag = "MOTION",
		effects = { speed = 0.12, compass = 1 },
		unlockLevel = 10,
	},
	{
		id = "merchants_ledger",
		name = "Merchant's Ledger",
		description = "The merchant charges you 25% less, and foes drop 30% more coins.",
		rarity = "common",
		tag = "FORTUNE",
		effects = { discount = 0.25, coin_bonus = 0.3 },
		unlockLevel = 12,
		simple = true,
	},
	{
		id = "hourglass",
		name = "Hourglass",
		description = "When a fight begins, cast much faster for five seconds.",
		rarity = "uncommon",
		tag = "TEMPO",
		effects = { hourglass = 5, rate = 0.08 },
		unlockLevel = 18,
	},
	{
		id = "gamblers_die",
		name = "Gambler's Die",
		description = "Each fight, your spells roll anywhere from 20% weaker to 70% harder.",
		rarity = "uncommon",
		tag = "FORTUNE",
		effects = { gamble = 1, luck = 1 },
		unlockLevel = 24,
	},
	{
		id = "kindred_lantern",
		name = "Kindred Lantern",
		description = "You, and every ally within six metres of you, strike 12% harder.",
		rarity = "rare",
		tag = "LIGHT",
		effects = { kindred = 1 },
		unlockLevel = 30,
	},
	{
		id = "phoenix_ash",
		name = "Phoenix Ash",
		description = "Once a climb, a blow that would put out your light leaves you on one heart instead.",
		rarity = "rare",
		tag = "VITALITY",
		effects = { last_breath = 1 },
		unlockLevel = 35,
	},
}
for _, relic in rootRelics do
	table.insert(list, relic)
end

-- Gifts of what wakes in the tower. Each joins a player's pool with the
-- thing that brings it, whatever their level.
local gifts: { Relic } = {
	{
		id = "return_to_sender",
		name = "Return to Sender",
		description = "Dash into an ember and it flies back at whoever cast it, striking hard.",
		rarity = "rare",
		tag = "MOTION",
		effects = { return_to_sender = 1 },
		unlockLevel = 1,
		wakes = "mirrored",
	},
	{
		id = "lamp_oil",
		name = "Lamp Oil",
		description = "Relighting a lantern sends out a ring of fire.",
		rarity = "common",
		tag = "LIGHT",
		effects = { lamp_oil = 1 },
		unlockLevel = 1,
		wakes = "tethered",
	},
	{
		id = "shared_bread",
		name = "Shared Bread",
		description = "When you heal, the nearest ally heals half as much. Alone, every second heal gives half a heart more.",
		rarity = "common",
		tag = "VITALITY",
		effects = { shared_bread = 1 },
		unlockLevel = 1,
		wakes = "leeching",
	},
	{
		id = "swap_charm",
		name = "Swap Charm",
		description = "Dash into a foe and you trade places. It is left stunned.",
		rarity = "rare",
		tag = "MOTION",
		effects = { swap_charm = 1 },
		unlockLevel = 1,
		wakes = "blinking",
	},
	{
		id = "elemental_dice",
		name = "Elemental Dice",
		description = "Every cast carries a second element, picked at random.",
		rarity = "rare",
		tag = "REACTION",
		effects = { elemental_dice = 1 },
		unlockLevel = 1,
		wakes = "stormbound",
	},
	{
		id = "bone_candle",
		name = "Bone Candle",
		description = "The first foe you fell in each fight gets back up and fights for you.",
		rarity = "rare",
		tag = "COMPANION",
		effects = { bone_candle = 1 },
		unlockLevel = 1,
		wakes = "haunted",
	},
}
for _, relic in gifts do
	table.insert(list, relic)
end

-- Relics that cut both ways: a gift for one build and a burden for another.
-- What the four older ones among them do is in the list above.
local bargains: { Relic } = {
	{
		id = "burning_glass",
		name = "Burning Glass",
		description = "All the spells of a cast melt into one large one, a fifth weaker than all of them together.",
		rarity = "uncommon",
		tag = "POWER",
		effects = { melt = 1 },
		unlockLevel = 1,
		both = true,
		later = true,
	},
	{
		id = "lead_ink",
		name = "Lead Ink",
		description = "Spells fly half as fast and strike 10% harder.",
		rarity = "common",
		tag = "POWER",
		effects = {},
		unlockLevel = 1,
		times = { shot_speed = 0.5, power = 1.1 },
		both = true,
		later = true,
	},
	{
		id = "short_fuse",
		name = "Short Fuse",
		description = "Spells reach half as far and strike 25% harder.",
		rarity = "common",
		tag = "REACH",
		effects = {},
		unlockLevel = 1,
		times = { range = 0.5, power = 1.25 },
		both = true,
		later = true,
	},
	{
		id = "backwards_ink",
		name = "Backwards Ink",
		description = "Spells start where they would end and fly home to you, 10% harder.",
		rarity = "uncommon",
		tag = "REACH",
		effects = { backwards = 1 },
		unlockLevel = 2,
		times = { power = 1.1 },
		both = true,
		later = true,
	},
	{
		id = "blown_ink",
		name = "Blown Ink",
		description = "Spells are twice as large and a fifth weaker.",
		rarity = "uncommon",
		tag = "REACH",
		effects = {},
		unlockLevel = 2,
		times = { size = 2, power = 0.8 },
		both = true,
		later = true,
	},
	{
		id = "blindfold",
		name = "Blindfold",
		description = "Your spells never seek a foe or lean toward one. Those that hit are half again as strong.",
		rarity = "rare",
		tag = "POWER",
		effects = { blind = 1 },
		unlockLevel = 3,
		times = { power = 1.5 },
		both = true,
		later = true,
	},
	{
		id = "cold_hearth",
		name = "Cold Hearth",
		description = "Your spells chill, twice as hard if they did already. You can no longer burn anything.",
		rarity = "uncommon",
		tag = "FROST",
		effects = { chill = 0.5, cold = 1 },
		unlockLevel = 3,
		both = true,
		later = true,
	},
	{
		id = "single_flame",
		name = "Single Flame",
		description = "Only your book's own element counts, and it is twice as strong.",
		rarity = "rare",
		tag = "REACTION",
		effects = { single = 1 },
		unlockLevel = 4,
		both = true,
		later = true,
	},
	{
		id = "misers_scale",
		name = "Miser's Scale",
		description = "1% more damage for every coin you hold. Merchants charge you double.",
		rarity = "uncommon",
		tag = "FORTUNE",
		effects = { miser = 1 },
		unlockLevel = 2,
		both = true,
		later = true,
	},
	{
		id = "light_pack",
		name = "Light Pack",
		description = "60% more damage, less 6% for each relic you take after this one.",
		rarity = "rare",
		tag = "POWER",
		effects = { light_pack = 1 },
		unlockLevel = 3,
		both = true,
		later = true,
	},
	{
		id = "weeping_candle",
		name = "Weeping Candle",
		description = "Each fight costs you half a heart. Every heart you are missing gives 15% more damage.",
		rarity = "rare",
		tag = "VITALITY",
		effects = { weeping = 1 },
		unlockLevel = 4,
		both = true,
		later = true,
	},
	{
		id = "toll_shoes",
		name = "Toll Shoes",
		description = "Dashing needs no rest while you have coins, but each dash costs one.",
		rarity = "uncommon",
		tag = "MOTION",
		effects = { toll = 1 },
		unlockLevel = 2,
		both = true,
		later = true,
	},
}
for _, relic in bargains do
	table.insert(list, relic)
end

-- Great Relics: they change how a climb is played. One in three is taken
-- after a climb's first boss, and nobody carries two. Four are open to
-- everyone; a deed opens each of the others.
local greats: { Relic } = {
	{
		id = "charged_wick",
		name = "Charged Wick",
		description = "Hold to gather up to five casts. Let go, and they leave as one huge spell.",
		rarity = "great",
		tag = "TEMPO",
		effects = { charged_wick = 1 },
		unlockLevel = 1,
		later = true,
	},
	{
		id = "powder_heart",
		name = "Powder Heart",
		description = "Every dash drops a small bomb, and no bomb of yours can hurt you.",
		rarity = "great",
		tag = "MOTION",
		effects = { powder_heart = 1 },
		unlockLevel = 1,
		later = true,
	},
	{
		id = "moth_queen",
		name = "Moth Queen",
		description = "Every foe you fell hatches a moth that fights for you, eight at most. Your own spells are a quarter weaker.",
		rarity = "great",
		tag = "COMPANION",
		effects = { moth_queen = 1 },
		unlockLevel = 1,
		times = { power = 0.75 },
		later = true,
	},
	{
		id = "wild_page",
		name = "Wild Page",
		description = "Your book rewrites itself for every fight, 15% stronger than a book should be.",
		rarity = "great",
		tag = "POWER",
		effects = { wild_page = 1 },
		unlockLevel = 1,
		times = { power = 1.15 },
		later = true,
	},
	{
		id = "wax_twin",
		name = "Wax Twin",
		description = "A wax copy of you stands where you last dashed from and casts when you cast. Foes go for it too.",
		rarity = "great",
		tag = "COMPANION",
		effects = { wax_twin = 1 },
		unlockLevel = 1,
		later = true,
		deed = "wax_twin",
	},
	{
		id = "comet_stride",
		name = "Comet Stride",
		description = "Your dash goes three times as far and strikes everything in its way with your spell. You cast a third slower.",
		rarity = "great",
		tag = "MOTION",
		effects = { comet_stride = 1 },
		unlockLevel = 1,
		times = { rate = 0.67 },
		later = true,
		deed = "comet_stride",
	},
	{
		id = "lamplit_choir",
		name = "Lamplit Choir",
		description = "Each fight puts two lanterns out. Every lantern you relight casts your spell until the fight ends.",
		rarity = "great",
		tag = "LIGHT",
		effects = { lamplit_choir = 1 },
		unlockLevel = 1,
		later = true,
		deed = "lamplit_choir",
	},
	{
		id = "blood_candle",
		name = "Blood Candle",
		description = "You live on a single heart. Every fight starts you with three wards.",
		rarity = "great",
		tag = "VITALITY",
		effects = { blood_candle = 1, shield = 3 },
		unlockLevel = 1,
		later = true,
		deed = "blood_candle",
	},
	{
		id = "storm_kite",
		name = "Storm Kite",
		description = "Jump twice. Spells you cast in the air rain down from above.",
		rarity = "great",
		tag = "MOTION",
		effects = { storm_kite = 1 },
		unlockLevel = 1,
		later = true,
		deed = "storm_kite",
	},
	{
		id = "cinder_chain",
		name = "Cinder Chain",
		description = "Foes you hit are chained together, and each shares what the others suffer.",
		rarity = "great",
		tag = "REACTION",
		effects = { cinder_chain = 1 },
		unlockLevel = 1,
		later = true,
		deed = "cinder_chain",
	},
	{
		id = "orbit_heart",
		name = "Orbit Heart",
		description = "Your spells circle you first, searing what they touch, then fly where you aim.",
		rarity = "great",
		tag = "POWER",
		effects = { orbit_heart = 1 },
		unlockLevel = 1,
		times = { power = 1.1 },
		later = true,
		deed = "orbit_heart",
	},
	{
		id = "two_books",
		name = "Two Books",
		description = "Carry a second spellbook. Your casts go from one to the other, both 15% harder.",
		rarity = "great",
		tag = "REACTION",
		effects = { two_books = 1 },
		unlockLevel = 1,
		times = { power = 1.15 },
		later = true,
		deed = "two_books",
	},
}
for _, relic in greats do
	table.insert(list, relic)
end

Relics.list = list
Relics.greats = greats
Relics.byId = {} :: { [string]: Relic }
for _, relic in list do
	Relics.byId[relic.id] = relic
end

-- How often each rarity turns up, by weight.
Relics.RARITY_WEIGHT = { common = 10, uncommon = 6, rare = 2.2, mythic = 0.6, dark = 0, great = 0 }
Relics.BOTH_WEIGHT = 1.5 -- a relic that cuts both ways is offered this much more often
Relics.RARITY_COLOR = {
	common = Color3.fromRGB(214, 200, 176),
	uncommon = Color3.fromRGB(126, 205, 140),
	rare = Color3.fromRGB(120, 170, 255),
	mythic = Color3.fromRGB(255, 160, 90),
	dark = Color3.fromRGB(176, 120, 220),
	great = Color3.fromRGB(255, 207, 106),
}

-- Pairings: two relics carried together unlock something new
-- (docs/COMBINATIONS.md).
Relics.pairings = {
	{
		id = "powder_keg",
		name = "Powder Keg",
		relics = { "chili_oil", "firecracker" },
		color = Color3.fromHex("ff8a4a"),
		description = "Foes you set burning explode when they fall.",
		hint = "Fire that waits for a funeral.",
	},
	{
		id = "icicle",
		name = "Icicle",
		relics = { "winter_mint", "splinter" },
		color = Color3.fromHex("bfe8f5"),
		description = "Your piercing spells shatter chilled foes as they pass through.",
		hint = "A cold that goes straight through.",
	},
	{
		id = "ricochet_arc",
		name = "Ricochet Arc",
		relics = { "copper_wire", "skipping_stone" },
		color = Color3.fromHex("b5b0f7"),
		description = "Every ricochet throws lightning at the nearest foe.",
		hint = "Each wall a little thunder.",
	},
	{
		id = "royal_jelly",
		name = "Royal Jelly",
		relics = { "honeycomb", "bitter_tea" },
		color = Color3.fromHex("f0d070"),
		description = "A foe you poisoned heals you half a heart when it falls.",
		hint = "Sweetness from bitterness.",
	},
	{
		id = "starfall",
		name = "Starfall",
		relics = { "sunseed", "shattered_star" },
		color = Color3.fromHex("ffd890"),
		description = "Every shard your spells split into bursts where it lands.",
		hint = "A star does not break quietly.",
	},
	{
		id = "hunters_moon",
		name = "Hunter's Moon",
		relics = { "moon_shard", "hunters_mark" },
		color = Color3.fromHex("d8d0ff"),
		description = "Your weaving spells finish off any foe below a quarter of its health (not bosses).",
		hint = "The tide turns on the wounded.",
	},
	{
		id = "lucky_star",
		name = "Lucky Star",
		relics = { "lucky_penny", "red_thread" },
		color = Color3.fromHex("ffe08a"),
		description = "Critical hits leap to a second foe at full strength.",
		hint = "Luck, tied with a red thread.",
	},
	{
		id = "northern_lights",
		name = "Northern Lights",
		relics = { "storm_lantern", "deep_freeze" },
		color = Color3.fromHex("a0f0e0"),
		description = "Lightning freezes the foes it leaps to.",
		hint = "A cold sky that crackles.",
	},
	{
		id = "homecoming",
		name = "Homecoming",
		relics = { "return_address", "seeking_spark" },
		color = Color3.fromHex("ffe5b5"),
		description = "Returning spells strike twice as hard on the way home.",
		hint = "Nothing hits harder than coming home.",
	},
	{
		id = "crossfire",
		name = "Crossfire",
		relics = { "rear_view", "side_candles" },
		color = Color3.fromHex("ffc890"),
		description = "Spells cast behind and beside you curve toward foes and pierce one.",
		hint = "Eyes in the back of your head.",
	},
	{
		id = "mirror_maze",
		name = "Mirror Maze",
		relics = { "mirror_box", "long_match" },
		color = Color3.fromHex("d8f0ff"),
		description = "Every ricochet makes a spell 30% stronger.",
		hint = "Each reflection a little brighter.",
	},
	{
		id = "candlemaker",
		name = "Candlemaker",
		relics = { "warm_wax", "wide_wick" },
		color = Color3.fromHex("f0dcb0"),
		description = "Your spells leave wax where they fly, and foes that walk through it are waxed.",
		hint = "Drip, and drip, and drip.",
	},
	{
		id = "constellation",
		name = "Constellation",
		relics = { "firefly_jar", "tiny_planets" },
		color = Color3.fromHex("fff3c4"),
		description = "Your orbiting lights cast little spells at nearby foes.",
		hint = "Small lights learn to bite.",
	},
	{
		id = "magpie",
		name = "Magpie",
		relics = { "lodestone", "pocket_change" },
		color = Color3.fromHex("ffd36b"),
		description = "Every coin you pick up gives +20% damage for five seconds, up to three times.",
		hint = "Shiny things are worth fighting for.",
	},
	{
		id = "bramble_ward",
		name = "Bramble Ward",
		relics = { "thorn_crown", "amber_guard" },
		color = Color3.fromHex("b0d080"),
		description = "When your guard takes a blow, a ring of thorns flies out.",
		hint = "A shield with teeth.",
	},
	{
		id = "snow_angel",
		name = "Snow Angel",
		relics = { "snowglobe", "second_wind" },
		color = Color3.fromHex("e0f4ff"),
		description = "Your dash nova freezes foes solid.",
		hint = "Fall back into the snow.",
	},
	{
		id = "frenzy",
		name = "Frenzy",
		relics = { "sugar_rush", "hungry_flame" },
		color = Color3.fromHex("ff9a8a"),
		description = "Each kill doubles your casting speed for two seconds.",
		hint = "Appetite feeds appetite.",
	},
	{
		id = "last_stand",
		name = "Last Stand",
		relics = { "heartstone", "last_light" },
		color = Color3.fromHex("ff7a6a"),
		description = "Below half health your spells pierce, and every kill heals a quarter heart.",
		hint = "The last ember burns the brightest.",
	},
	{
		id = "ember_dash",
		name = "Ember Dash",
		relics = { "cinder_steps", "chili_oil" },
		color = Color3.fromHex("ff8a5a"),
		description = "Dashing through foes sets them burning and marks them with your spellbook's element.",
		hint = "Leave a little fire behind.",
	},
	{
		id = "hearthkeeper",
		name = "Hearthkeeper",
		relics = { "eternal_hearth", "dried_rose" },
		color = Color3.fromHex("ffc080"),
		description = "Every room you clear gives you a ward.",
		hint = "A hearth keeps those who tend it.",
	},
	{
		id = "glass_cannon",
		name = "Glass Cannon",
		relics = { "glass_sun", "heavy_ember" },
		color = Color3.fromHex("e0f8ff"),
		description = "Foes that fall shatter into four glass shards that fly outward.",
		hint = "Break, and break again.",
	},
	{
		id = "choir",
		name = "Choir",
		relics = { "echo_bell", "forked_wick" },
		color = Color3.fromHex("f0e0a0"),
		description = "Every cast echoes twice.",
		hint = "One voice, then three.",
	},
	{
		id = "supercell",
		name = "Supercell",
		relics = { "storm_crown", "copper_wire" },
		color = Color3.fromHex("c4b8ff"),
		description = "Lightning comes down from above on half your hits and leaps on to two more foes.",
		hint = "The ceiling is only another cloud.",
	},
	{
		id = "event_horizon",
		name = "Event Horizon",
		relics = { "black_pearl", "sunseed" },
		color = Color3.fromHex("8a7ae0"),
		description = "When a hit drags three or more foes together, they implode.",
		hint = "Everything falls inward eventually.",
	},
	{
		id = "pyroclasm",
		name = "Pyroclasm",
		relics = { "phoenix_feather", "firecracker" },
		color = Color3.fromHex("ff7040"),
		description = "A fallen foe's eruption throws four burning shards.",
		hint = "The ashes do not settle.",
	},
	{
		id = "kaleidoscope",
		name = "Kaleidoscope",
		relics = { "prism_lens", "shattered_star" },
		color = Color3.fromHex("f0f8ff"),
		description = "The rays your hits throw split into shards when they strike.",
		hint = "Light, broken into every colour.",
	},
	{
		id = "aftershock",
		name = "Aftershock",
		relics = { "seismic_boots", "second_wind" },
		color = Color3.fromHex("c0a080"),
		description = "The floor your dash wakes erupts twice.",
		hint = "The ground remembers your step.",
	},
	{
		id = "deadeye",
		name = "Deadeye",
		relics = { "spyglass", "long_match" },
		color = Color3.fromHex("ffe0a0"),
		description = "Spells that strike a foe eight metres off or farther always strike critically.",
		hint = "Distance is only patience.",
	},
	{
		id = "meteor_shower",
		name = "Meteor Shower",
		relics = { "meteor_charm", "twin_flame" },
		color = Color3.fromHex("ffb070"),
		description = "Falling stars come down in threes.",
		hint = "Wish, and wish, and wish.",
	},
	{
		id = "legion",
		name = "Legion",
		relics = { "phantom_veil", "rear_view" },
		color = Color3.fromHex("d0d8f0"),
		description = "A second phantom stands at your other shoulder.",
		hint = "Never alone again.",
	},
	{
		id = "infinite_regress",
		name = "Infinite Regress",
		relics = { "fractal_seed", "splinter" },
		color = Color3.fromHex("d8f0f5"),
		description = "Shards split one generation further, and every shard pierces two foes.",
		hint = "Smaller, and smaller, and smaller.",
	},
	{
		id = "blood_moon",
		name = "Blood Moon",
		relics = { "crimson_grail", "hunters_mark" },
		color = Color3.fromHex("e05060"),
		description = "Every kill in a room also sharpens your critical strikes, 4% each.",
		hint = "The hunt feeds the hunter.",
	},
	{
		id = "overture",
		name = "Overture",
		relics = { "war_drum", "glass_sun" },
		color = Color3.fromHex("ffd0a0"),
		description = "Every third cast is a Great Cast, and Great Casts strike three times as hard.",
		hint = "Begin with thunder.",
	},
} :: { Pairing }

-- Resonance: relics that sing with the spellbook's element. Each one held
-- strengthens the element's resonance.
Relics.resonance = {
	ember = {
		name = "Spreading Fire",
		relics = {
			"chili_oil",
			"living_coal",
			"firecracker",
			"sunseed",
			"little_supernova",
			"cinder_steps",
			"phoenix_feather",
			"tinderbox",
			"bellows",
			"pyre_lantern",
		},
		description = "When a burning foe falls, its fire leaps to one nearby foe for each resonant relic.",
		hint = "Fire knows fire.",
	},
	frost = {
		name = "Deep Cold",
		relics = { "winter_mint", "deep_freeze", "aurora", "snowglobe", "frostbite_gloves", "icicle_crown", "winters_breath" },
		description = "Chill builds: a few frost hits in quick succession freeze a foe solid (fewer with each resonant relic).",
		hint = "Cold upon cold upon cold.",
	},
	storm = {
		name = "Thunderhead",
		relics = { "copper_wire", "storm_lantern", "aurora", "storm_crown", "static_coat", "thunderclap", "storm_bottle" },
		description = "Lightning leaps to one more foe for each resonant relic.",
		hint = "The storm gathers its own.",
	},
	venom = {
		name = "Virulence",
		relics = { "bitter_tea", "honeycomb", "blood_orange", "nettle_wreath", "bile_flask", "widows_kiss" },
		description = "Poison builds with every hit instead of only refreshing.",
		hint = "Bitterness accumulates.",
	},
	radiance = {
		name = "Dawn",
		relics = {
			"seeking_spark",
			"living_coal",
			"bottled_dawn",
			"dark_star",
			"prism_lens",
			"meteor_charm",
			"sun_disc",
			"halo_shard",
			"dawn_chorus",
		},
		description = "Your spells lay foes bare (they take 30% more damage) for a moment longer with each resonant relic.",
		hint = "Bright things reveal.",
	},
	glass = {
		name = "Facets",
		relics = {
			"shattered_star",
			"splinter",
			"ghost_thread",
			"glass_sun",
			"grave_glass",
			"fractal_seed",
			"prism_splinter",
			"cut_glass",
			"glass_heart",
		},
		description = "Spells split into one more shard for each resonant relic, and shards strike harder.",
		hint = "Every crack is another edge.",
	},
	wax = {
		name = "Molten",
		relics = { "warm_wax", "wide_wick", "heavy_ember", "steady_hand", "candle_stub", "wax_seal", "drip_candle" },
		description = "Your spells leave wax where they fly, and waxed foes are slowed.",
		hint = "Warm wax holds on.",
	},
	tide = {
		name = "Undertow",
		relics = { "skipping_stone", "moon_shard", "mirror_box", "black_pearl", "sea_glass", "lifebuoy", "maelstrom_pearl" },
		description = "Soaked foes take 12% more damage from everything for each resonant relic.",
		hint = "The deep pulls down.",
	},
} :: { [string]: Resonance }

-- Relics in the random pool at an account level (never dark or
-- Great ones). A
-- Root's relics only join for a climber whose tree opens that Root
-- (`roots`, from Tree.effects); shared pools such as the merchant's leave
-- them out.
-- A gift joins only for a climber who has woken what brings it (`woken`).
function Relics.poolFor(level: number, roots: { [string]: boolean }?, woken: { string }?): { Relic }
	local pool = {}
	for _, relic in list do
		local open = relic.root == nil or (roots ~= nil and roots[relic.root] == true)
		if relic.wakes and not (woken and table.find(woken, relic.wakes)) then
			open = false
		end
		if relic.rarity ~= "dark" and relic.rarity ~= "great" and relic.unlockLevel <= level and open then
			table.insert(pool, relic)
		end
	end
	return pool
end

-- The dark relics Death can offer.
function Relics.darkPool(): { Relic }
	local pool = {}
	for _, relic in list do
		if relic.rarity == "dark" then
			table.insert(pool, relic)
		end
	end
	return pool
end

-- The Great Relics open to someone who has done these deeds, or all of them.
function Relics.openGreats(done: { [string]: boolean }?): { Relic }
	local open = {}
	for _, relic in greats do
		if not relic.deed or not done or done[relic.deed] then
			table.insert(open, relic)
		end
	end
	return open
end

-- The Great Relic among these, if there is one.
function Relics.greatOf(inventory: { string }): string?
	for _, id in inventory do
		local relic = Relics.byId[id]
		if relic and relic.rarity == "great" then
			return id
		end
	end
	return nil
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

-- How many resonant relics an inventory holds for an element.
function Relics.resonanceOf(element: string, inventory: { string }): number
	local entry = Relics.resonance[element]
	if not entry then
		return 0
	end
	local count = 0
	for _, id in inventory do
		if table.find(entry.relics, id) then
			count += 1
		end
	end
	return count
end

-- The journal counts the relics it was bound for. Gifts of the tower and
-- the relics that came later stay outside the count, so nobody's journal
-- grows longer.
function Relics.inJournal(relic: Relic): boolean
	return relic.wakes == nil and not relic.later
end

function Relics.journalCount(): number
	local n = 0
	for _, relic in list do
		n += if Relics.inJournal(relic) then 1 else 0
	end
	return n
end

-- How many of a player's discoveries the journal counts.
function Relics.journalFound(discovered: { [string]: boolean }): number
	local n = 0
	for id in discovered do
		local relic = Relics.byId[id]
		n += if relic and not Relics.inJournal(relic) then 0 else 1
	end
	return n
end

return Relics
