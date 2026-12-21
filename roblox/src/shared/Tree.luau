--!strict
-- The Ember Tree: the progression backbone. A radial tree of 361 nodes:
--
--   * the Hearthwood in the middle (utility for every build, and starting
--     kits), where everyone starts;
--   * eight Roots, one per spell element, each running out through three
--     gated rings (levels 15, 40, 60) to an Oath pair of keystones;
--   * the Kinship band, crossing between the Roots' second and third rings,
--     whose nodes work while you climb with others, with a Lone Flame mirror
--     for solo climbers in every gap.
--
-- Points come from levels, masteries and (later) raids. The tree adds power,
-- but every stat has a hard cap for a full tree (at most +30% damage, two
-- more hearts and 20% faster dashes), so heat stays a wall worth pushing.
--
-- Element nodes marked "with a Frost book" only count while you carry a
-- spellbook of that element: the tree makes a Frost book a jackpot without
-- fixing what the climb gives you.
--
-- Hand-written: every notable, keystone, kit and Kinship node. Generated:
-- the minor nodes, from per-element templates, and every position.

export type Node = {
	id: string,
	index: number, -- stable order, for build codes
	kind: string, -- start, minor, notable, attune, kit, keystone, kinship
	root: string, -- "hearth", "kin", or an element
	ring: number, -- 0 Hearthwood, 1-3 the gated rings, 4 the Oath tip
	gate: number, -- account level needed
	cost: number,
	name: string,
	text: string,
	stats: { [string]: number }?, -- always
	bookStats: { [string]: number }?, -- only with a book of this root's element
	effect: string?, -- a named power the climb checks (TreePowers)
	kit: { [string]: number }?, -- start each climb with these
	party: string?, -- "group": while climbing with others; "solo": alone
	oath: string?, -- keystones sharing an oath exclude each other
	x: number,
	y: number,
	links: { string },
}

export type Context = { level: number, wins: { [string]: boolean } }

export type Effects = {
	stats: { [string]: number },
	flags: { [string]: boolean },
	kit: { [string]: number },
	attune: { [string]: boolean },
	roots: { [string]: boolean }, -- Roots with a notable learned: their relics join the pools
}

local Tree = {}

Tree.START = "hearthwood"
Tree.OPEN_LEVEL = 2 -- the tree opens at level 2
Tree.RING_GATES = { 2, 15, 40, 60 } -- rings 1, 2, 3 and the Oath tip
Tree.KINSHIP_GATE = 15
Tree.MAX_LEVEL = 100 -- levels past this are Rekindled levels: still a point each

Tree.ELEMENTS = { "ember", "frost", "storm", "venom", "radiance", "glass", "wax", "tide" }

Tree.INFO = {
	ember = { name = "Ember", color = Color3.fromHex("ff9a4a") },
	frost = { name = "Frost", color = Color3.fromHex("8fd8ff") },
	storm = { name = "Storm", color = Color3.fromHex("b9a7ff") },
	venom = { name = "Venom", color = Color3.fromHex("b5e05a") },
	radiance = { name = "Radiance", color = Color3.fromHex("fff0a8") },
	glass = { name = "Glass", color = Color3.fromHex("d8f4ff") },
	wax = { name = "Wax", color = Color3.fromHex("f4d9a3") },
	tide = { name = "Tide", color = Color3.fromHex("7fd6c8") },
	hearth = { name = "Hearthwood", color = Color3.fromHex("f1cc8a") },
	kin = { name = "Kinship", color = Color3.fromHex("ffb7a0") },
} :: { [string]: { name: string, color: Color3 } }

-- What a full tree may add, at most, per stat. The tree never pushes a
-- stat past these, however many points it holds.
Tree.CAPS = {
	damage = 0.30,
	max_hp = 4, -- half-hearts: two hearts
	dash_cd = 0.25, -- dash cooldown / 1.25: 20% faster
	rate = 0.25,
	crit = 0.10,
	crit_damage = 0.60,
	speed = 0.12,
	range = 0.20,
	shot_speed = 0.20,
	size = 0.25,
	burn = 1.0,
	chill = 1.0,
	poison = 1.0,
	chain = 2,
	orbitals = 1,
	coin_bonus = 0.40,
	knockback = 0.40,
	lifesteal = 0.04,
	execute = 0.15,
	shield = 1,
	thorns = 3,
	magnet = 0.6,
	heal_each_room = 1,
	room_heal = 1,
	rekindle = 0.6,
} :: { [string]: number }

-- Words for stat lines.
local STAT_WORDS: { [string]: (number) -> string } = {
	damage = function(v)
		return `{math.floor(v * 100 + 0.5)}% more damage`
	end,
	rate = function(v)
		return `{math.floor(v * 100 + 0.5)}% faster casting`
	end,
	crit = function(v)
		return `+{math.floor(v * 1000 + 0.5) / 10}% critical chance`
	end,
	crit_damage = function(v)
		return `+{math.floor(v * 100 + 0.5)}% critical damage`
	end,
	speed = function(v)
		return `{math.floor(v * 100 + 0.5)}% faster on your feet`
	end,
	range = function(v)
		return `+{math.floor(v * 100 + 0.5)}% spell range`
	end,
	shot_speed = function(v)
		return `{math.floor(v * 100 + 0.5)}% faster spells`
	end,
	size = function(v)
		return `{math.floor(v * 100 + 0.5)}% larger spells`
	end,
	burn = function(v)
		return `burns {math.floor(v * 100 + 0.5)}% hotter`
	end,
	chill = function(v)
		return `chill bites {math.floor(v * 100 + 0.5)}% deeper`
	end,
	poison = function(v)
		return `poison {math.floor(v * 100 + 0.5)}% stronger`
	end,
	dash_cd = function(v)
		return `dash recovers {math.floor(v * 100 + 0.5)}% faster`
	end,
	coin_bonus = function(v)
		return `{math.floor(v * 100 + 0.5)}% more coins`
	end,
	knockback = function(v)
		return `{math.floor(v * 100 + 0.5)}% more knockback`
	end,
	rekindle = function(v)
		return `rekindle allies {math.floor(v * 100 + 0.5)}% faster`
	end,
}

local function statLine(stats: { [string]: number }, prefix: string?): string
	local parts = {}
	local keys = {}
	for k in stats do
		table.insert(keys, k)
	end
	table.sort(keys)
	for _, k in keys do
		local word = STAT_WORDS[k]
		if word then
			table.insert(parts, word(stats[k]))
		end
	end
	local line = table.concat(parts, ", ")
	line = string.upper(string.sub(line, 1, 1)) .. string.sub(line, 2)
	return if prefix then `{line} {prefix}.` else `{line}.`
end
Tree.statLine = statLine

-- Minor templates: each Root's minors cycle through four.
type Template = { stats: { [string]: number }?, bookStats: { [string]: number }? }
local MINORS: { [string]: { Template } } = {
	ember = { { bookStats = { damage = 0.03 } }, { bookStats = { burn = 0.1 } }, { stats = { rate = 0.02 } }, { stats = { crit = 0.01 } } },
	frost = {
		{ bookStats = { damage = 0.03 } },
		{ bookStats = { chill = 0.1 } },
		{ stats = { range = 0.03 } },
		{ bookStats = { rate = 0.02 } },
	},
	storm = {
		{ bookStats = { damage = 0.03 } },
		{ bookStats = { shot_speed = 0.04 } },
		{ stats = { rate = 0.02 } },
		{ stats = { crit_damage = 0.04 } },
	},
	venom = {
		{ bookStats = { damage = 0.03 } },
		{ bookStats = { poison = 0.1 } },
		{ stats = { speed = 0.01 } },
		{ stats = { crit = 0.01 } },
	},
	radiance = {
		{ bookStats = { damage = 0.03 } },
		{ bookStats = { crit = 0.015 } },
		{ stats = { range = 0.03 } },
		{ stats = { coin_bonus = 0.03 } },
	},
	glass = {
		{ bookStats = { damage = 0.03 } },
		{ bookStats = { crit_damage = 0.05 } },
		{ stats = { crit = 0.01 } },
		{ stats = { shot_speed = 0.03 } },
	},
	wax = {
		{ bookStats = { damage = 0.03 } },
		{ bookStats = { size = 0.03 } },
		{ stats = { rate = 0.02 } },
		{ stats = { dash_cd = 0.01 } },
	},
	tide = {
		{ bookStats = { damage = 0.03 } },
		{ bookStats = { rate = 0.02 } },
		{ stats = { speed = 0.01 } },
		{ stats = { dash_cd = 0.01 } },
	},
}

-- A Root's named nodes: notables a-g, its Oath pair, and its attunement.
type Named = {
	name: string,
	text: string?,
	stats: { [string]: number }?,
	bookStats: { [string]: number }?,
	effect: string?,
}

local ROOTS: { [string]: { [string]: Named } } = {
	ember = {
		a = { name = "Kindling", bookStats = { burn = 0.3 } },
		b = {
			name = "Banked Coals",
			effect = "banked_coals",
			text = "Felling a burning foe mends half a heart, once a room.",
		},
		c = { name = "Fan the Flames", effect = "fan_flames", text = "Your spells strike burning foes 10% harder." },
		d = { name = "Firewalker", effect = "firewalker", text = "Your dash sets foes beside you burning." },
		e = { name = "Flashover", effect = "flashover", text = "A burning foe that falls bursts, setting foes near it burning." },
		f = { name = "Hearthfire", stats = { max_hp = 2 }, text = "One more heart." },
		g = { name = "Cinderstorm", bookStats = { rate = 0.06, damage = 0.04 } },
		k1 = {
			name = "Oath of the Pyre",
			stats = { burn = 1, max_hp = -2 },
			text = "Your burns are far fiercer, but you have one heart less.",
		},
		k2 = {
			name = "Oath of the Hearth",
			stats = { heal_each_room = 1, damage = -0.1 },
			text = "Each room you clear mends half a heart, but your spells deal 10% less damage.",
		},
	},
	frost = {
		a = { name = "Hoarfrost", bookStats = { chill = 0.3 } },
		b = { name = "Brittle Bones", effect = "brittle", text = "Your spells strike chilled foes 12% harder." },
		c = { name = "Cold Snap", effect = "cold_snap", text = "Your dash chills every foe within 2 metres." },
		d = { name = "Glacial Ward", stats = { shield = 1 }, text = "Each fight starts with a ward that stops one blow." },
		e = { name = "Shatterpoint", effect = "shatterpoint", text = "A chilled foe that falls shatters into frost shards." },
		f = { name = "Winter Coat", stats = { max_hp = 2 }, text = "One more heart." },
		g = { name = "Rime", bookStats = { damage = 0.05 }, stats = { range = 0.05 } },
		k1 = {
			name = "Oath of the Glacier",
			stats = { chill = 1.5, rate = -0.1 },
			text = "Your chill bites far deeper, but you cast 10% slower.",
		},
		k2 = {
			name = "Oath of the Thaw",
			effect = "thaw",
			stats = { crit_damage = -0.6 },
			text = "Every hit on a chilled foe is critical, but criticals deal 60% less.",
		},
	},
	storm = {
		a = { name = "Static", bookStats = { chain = 1 }, text = "Storm spells leap to one more foe." },
		b = { name = "Overcharge", effect = "overcharge", text = "Every eighth hit calls lightning down on its foe." },
		c = { name = "Tailwind", stats = { speed = 0.04 } },
		d = { name = "Ball Lightning", bookStats = { orbitals = 1 }, text = "With a Storm book, a ball of lightning circles you." },
		e = {
			name = "Arc Conductor",
			bookStats = { chain = 1, damage = 0.03 },
			text = "Storm spells leap to one more foe, and strike 3% harder.",
		},
		f = { name = "Thunderhead", bookStats = { crit = 0.04, crit_damage = 0.1 } },
		g = { name = "Stormrider", stats = { dash_cd = 0.06 } },
		k1 = {
			name = "Oath of the Tempest",
			stats = { chain = 2, damage = -0.15 },
			text = "Every spell leaps to two more foes, but deals 15% less damage.",
		},
		k2 = {
			name = "Oath of the Eye",
			stats = { damage = 0.1, crit = 0.05, speed = -0.1 },
			text = "10% more damage and 5% more critical chance, but you move 10% slower.",
		},
	},
	venom = {
		a = { name = "Toxin", bookStats = { poison = 0.3 } },
		b = { name = "Festering", effect = "festering", text = "Your spells strike poisoned foes 10% harder." },
		c = { name = "Serpent Step", stats = { speed = 0.04 } },
		d = { name = "Leech", stats = { lifesteal = 0.02 }, text = "A 2% chance on each hit to mend half a heart." },
		e = { name = "Plague Bloom", effect = "plague_bloom", text = "A poisoned foe that falls poisons every foe within 2 metres." },
		f = { name = "Black Blood", stats = { thorns = 2 }, text = "Foes that strike you are hurt in turn." },
		g = { name = "Venomcraft", bookStats = { damage = 0.05, rate = 0.03 } },
		k1 = {
			name = "Oath of the Viper",
			stats = { poison = 1.5, max_hp = -2 },
			text = "Your poison is far stronger, but you have one heart less.",
		},
		k2 = {
			name = "Oath of the Antidote",
			effect = "antidote",
			stats = { damage = -0.1 },
			text = "A poisoned foe that falls mends a quarter heart (once every 4 seconds), but your spells deal 10% less damage.",
		},
	},
	radiance = {
		a = { name = "Glow", bookStats = { crit = 0.03, range = 0.05 } },
		b = { name = "Halo", effect = "halo", text = "Clearing a room gives you a ward, if you have none." },
		c = { name = "Sunlit Path", stats = { coin_bonus = 0.1 } },
		d = { name = "Lantern Bearer", stats = { range = 0.08 } },
		e = { name = "Dawnbreak", effect = "dawnbreak", text = "Critical hits flash, striking foes beside the target." },
		f = { name = "Blessed", stats = { max_hp = 2 }, text = "One more heart." },
		g = { name = "Brilliance", bookStats = { damage = 0.05 }, stats = { crit_damage = 0.1 } },
		k1 = {
			name = "Oath of Noon",
			stats = { crit = 0.06, crit_damage = 0.3, max_hp = -2 },
			text = "Far deadlier critical hits, but you have one heart less.",
		},
		k2 = {
			name = "Oath of Dusk",
			effect = "dusk",
			text = "Below half your hearts your spells deal 25% more damage; above it, 10% less.",
		},
	},
	glass = {
		a = { name = "Facets", bookStats = { crit_damage = 0.1 } },
		b = { name = "Splinters", effect = "splinters", text = "Critical hits split into two glass shards." },
		c = { name = "Clear Sight", stats = { crit = 0.02 } },
		d = { name = "Refraction", bookStats = { shot_speed = 0.08, range = 0.05 } },
		e = { name = "Mirrorshard", effect = "mirrorshard", text = "Felled foes burst into glass shards (once a second)." },
		f = { name = "Lens Grinder", stats = { crit_damage = 0.15 } },
		g = {
			name = "Sharp Edge",
			bookStats = { damage = 0.05 },
			stats = { execute = 0.1 },
			text = "Glass spells strike 5% harder, and wounded foes 10% harder.",
		},
		k1 = {
			name = "Shattered Lens",
			stats = { crit_damage = 1.0, max_hp = -4 },
			text = "Critical hits deal triple damage, but you have two hearts less.",
		},
		k2 = {
			name = "Tempered Lens",
			effect = "tempered",
			stats = { damage = 0.25 },
			text = "You never strike a critical hit, but all your damage is 25% higher.",
		},
	},
	wax = {
		a = { name = "Tallow", bookStats = { size = 0.06 } },
		b = { name = "Candlelight", stats = { heal_each_room = 0.5 }, text = "Each room you clear mends a quarter heart." },
		c = { name = "Waxen Wings", stats = { dash_cd = 0.06 } },
		d = { name = "Slow Burn", bookStats = { burn = 0.2, damage = 0.02 } },
		e = { name = "Wick Trimmer", stats = { rate = 0.05 } },
		f = { name = "Beeswax", stats = { max_hp = 2 }, text = "One more heart." },
		g = { name = "Gutter Flame", bookStats = { damage = 0.05, size = 0.04 } },
		k1 = {
			name = "Oath of the Taper",
			stats = { max_hp = 2, damage = -0.1 },
			text = "One more heart, but your spells deal 10% less damage.",
		},
		k2 = {
			name = "Oath of the Bonfire",
			stats = { size = 0.2, damage = 0.1, rate = -0.1 },
			text = "Larger spells that strike 10% harder, but you cast 10% slower.",
		},
	},
	tide = {
		a = { name = "Current", bookStats = { damage = 0.03, shot_speed = 0.05 } },
		b = { name = "Tidal Mend", stats = { room_heal = 1 }, text = "Every third room you clear mends half a heart." },
		c = { name = "Flowing Step", stats = { speed = 0.04 } },
		d = { name = "Swell", stats = { knockback = 0.15 } },
		e = { name = "Breakwater", stats = { shield = 1 }, text = "Each fight starts with a ward that stops one blow." },
		f = { name = "Deep Water", stats = { max_hp = 2 }, text = "One more heart." },
		g = { name = "High Tide", bookStats = { damage = 0.05, rate = 0.03 } },
		k1 = {
			name = "Oath of the Flood",
			stats = { rate = 0.1, max_hp = -2 },
			text = "You cast 10% faster, but have one heart less.",
		},
		k2 = {
			name = "Oath of the Ebb",
			stats = { room_heal = 1, heal_each_room = 0.5, damage = -0.1 },
			text = "Rooms mend you more often, but your spells deal 10% less damage.",
		},
	},
}

-- The Hearthwood: a centre, an inner ring of eight and an outer ring of
-- sixteen (twelve starting kits and four notables).
local HEARTH_INNER: { { [string]: number } } = {
	{ damage = 0.02 },
	{ rate = 0.02 },
	{ speed = 0.02 },
	{ crit = 0.01 },
	{ range = 0.03 },
	{ dash_cd = 0.03 },
	{ coin_bonus = 0.05 },
	{ shot_speed = 0.03 },
}

type Outer = { name: string, text: string, kit: { [string]: number }?, effect: string?, stats: { [string]: number }? }
local HEARTH_OUTER: { Outer } = {
	{ name = "Spare Key", text = "Start each climb with a key.", kit = { keys = 1 } },
	{ name = "Powder Pouch", text = "Start each climb with one more bomb.", kit = { bombs = 1 } },
	{ name = "Cartographer", text = "Your map shows where secret rooms hide.", effect = "cartographer" },
	{ name = "Purse", text = "Start each climb with 8 more coins.", kit = { coins = 8 } },
	{ name = "Ward Charm", text = "Start each climb with a ward charm.", kit = { wards = 1 } },
	{ name = "Haggler", text = "Merchants charge you 10% less.", effect = "haggler" },
	{ name = "Second Key", text = "Start each climb with a key.", kit = { keys = 1 } },
	{ name = "Fuse Box", text = "Start each climb with one more bomb.", kit = { bombs = 1 } },
	{ name = "Treasure Sense", text = "Reliquaries offer you one more relic to choose from.", effect = "treasure_sense" },
	{ name = "Heavy Purse", text = "Start each climb with 8 more coins.", kit = { coins = 8 } },
	{ name = "Satchel of Powder", text = "Start each climb with one more bomb.", kit = { bombs = 1 } },
	{ name = "Magnetism", text = "Coins and pickups fly to you from further away.", stats = { magnet = 0.5 } },
	{ name = "Lucky Coin", text = "Start each climb with 8 more coins.", kit = { coins = 8 } },
	{ name = "Warded", text = "Start each climb with a ward charm.", kit = { wards = 1 } },
	{ name = "Skeleton Key", text = "Start each climb with a key.", kit = { keys = 1 } },
	{ name = "Coin Sense", text = "Foes drop 10% more coins.", stats = { coin_bonus = 0.1 } },
}

-- The Kinship band: three nodes in each gap between Roots, and a Lone
-- Flame mirror for solo climbers hanging off the middle one.
type Kin = { name: string, text: string?, stats: { [string]: number }?, effect: string?, party: string }
local KIN_CHAIN: { Kin } = {
	{ name = "Steady Hands", stats = { rekindle = 0.15 }, party = "group" },
	{ name = "Kindred Fire", stats = { damage = 0.03 }, party = "group", text = "3% more damage while you climb with others." },
	{ name = "Shared Rhythm", stats = { rate = 0.03 }, party = "group", text = "3% faster casting while you climb with others." },
}
local KIN_NAMED: { [number]: Kin } = {
	-- One named node replaces the middle of the chain in four of the gaps.
	[1] = {
		name = "Shared Hearth",
		effect = "shared_hearth",
		party = "group",
		text = "Resting at a fire also mends allies within 6 metres a quarter heart.",
	},
	[3] = { name = "Rally", effect = "rally", party = "group", text = "When you rekindle an ally, you both gain a ward." },
	[5] = {
		name = "Shield Wall",
		stats = { shield = 1 },
		party = "group",
		text = "While you climb with others, each fight starts with a ward.",
	},
	[7] = { name = "Beacon", stats = { rekindle = 0.3 }, party = "group" },
}
local SOLO: { Kin } = {
	{ name = "Lone Flame", stats = { damage = 0.04 }, party = "solo", text = "4% more damage while you climb alone." },
	{ name = "Self-Reliant", stats = { max_hp = 2 }, party = "solo", text = "One more heart while you climb alone." },
	{ name = "Quiet Steps", stats = { speed = 0.04 }, party = "solo", text = "4% faster on your feet while you climb alone." },
	{ name = "Own Counsel", stats = { rate = 0.04 }, party = "solo", text = "4% faster casting while you climb alone." },
	{ name = "Hermit's Ward", stats = { shield = 1 }, party = "solo", text = "While you climb alone, each fight starts with a ward." },
	{ name = "Solitude", stats = { crit = 0.02 }, party = "solo", text = "+2% critical chance while you climb alone." },
	{ name = "Last Light", stats = { dash_cd = 0.05 }, party = "solo", text = "Your dash recovers 5% faster while you climb alone." },
	{ name = "Wanderer", stats = { coin_bonus = 0.1 }, party = "solo", text = "10% more coins while you climb alone." },
}

-- Building the graph ----------------------------------------------------------

local nodes: { Node } = {}
local byId: { [string]: Node } = {}

local function polar(r: number, angle: number): (number, number)
	return r * math.cos(angle), r * math.sin(angle)
end

local function add(node: any): Node
	node.index = #nodes + 1
	node.links = node.links or {}
	node.cost = node.cost or 1
	table.insert(nodes, node :: Node)
	byId[node.id] = node :: Node
	return node :: Node
end

local function link(a: string, b: string)
	table.insert(byId[a].links, b)
	table.insert(byId[b].links, a)
end

local function rootAngle(i: number): number
	-- Ember points up; the Roots go round clockwise.
	return -math.pi / 2 + (i - 1) * (math.pi / 4)
end

local function describe(node: any, element: string?)
	if node.text then
		return
	end
	local parts = {}
	if node.stats then
		table.insert(parts, statLine(node.stats, if node.party == "group" then "while you climb with others" else nil))
	end
	if node.bookStats then
		local name = Tree.INFO[element or ""].name
		local article = if string.find("AEIOU", string.sub(name, 1, 1), 1, true) then "an" else "a"
		table.insert(parts, statLine(node.bookStats, `with {article} {name} book`))
	end
	node.text = table.concat(parts, " ")
end

-- The Hearthwood.
do
	add({
		id = Tree.START,
		kind = "start",
		root = "hearth",
		ring = 0,
		gate = 1,
		cost = 0,
		name = "Hearthwood",
		text = "Where every path begins.",
		x = 0,
		y = 0,
	})
	for i = 1, 8 do
		local x, y = polar(70, rootAngle(i))
		local node = add({
			id = `h.in{i}`,
			kind = "minor",
			root = "hearth",
			ring = 0,
			gate = Tree.OPEN_LEVEL,
			name = "Hearthwood",
			stats = HEARTH_INNER[i],
			x = x,
			y = y,
		})
		node.name = "Hearth " .. ({ "Warmth", "Rhythm", "Footing", "Insight", "Reach", "Breath", "Fortune", "Swiftness" })[i]
		describe(node)
		link(Tree.START, node.id)
	end
	for i = 1, 8 do
		link(`h.in{i}`, `h.in{i % 8 + 1}`)
	end
	for j = 1, 16 do
		local def = HEARTH_OUTER[j]
		local x, y = polar(135, rootAngle(1) + (j - 1.5) * (math.pi / 8))
		local kind = if def.kit then "kit" else "notable"
		local node = add({
			id = `h.out{j}`,
			kind = kind,
			root = "hearth",
			ring = 0,
			gate = Tree.OPEN_LEVEL,
			name = def.name,
			text = def.text,
			kit = def.kit,
			effect = def.effect,
			stats = def.stats,
			x = x,
			y = y,
		})
		link(node.id, `h.in{(j - 1) // 2 + 1}`)
	end
	for j = 1, 16 do
		link(`h.out{j}`, `h.out{j % 16 + 1}`)
	end
end

-- The Roots. Each has three lanes (left, centre, right) per ring.
local LAYOUT = {
	-- ring, lane, radii of its nodes, and which named node ends it
	{ ring = 1, lane = 0, steps = { 230, 280 }, ends = "a" },
	{ ring = 1, lane = -1, steps = { 230, 280 }, ends = "attune" },
	{ ring = 1, lane = 1, steps = { 230, 280, 330, 380 } },
	{ ring = 2, lane = 0, steps = { 440, 490, 540 }, ends = "b" },
	{ ring = 2, lane = -1, steps = { 440, 490 }, ends = "c" },
	{ ring = 2, lane = 1, steps = { 440, 490 }, ends = "d" },
	{ ring = 3, lane = 0, steps = { 680, 730, 780 }, ends = "e" },
	{ ring = 3, lane = -1, steps = { 680, 730, 780 }, ends = "f" },
	{ ring = 3, lane = 1, steps = { 680, 730, 780 }, ends = "g" },
	{ ring = 4, lane = 0, steps = { 880, 930, 980 } },
}

for i, element in Tree.ELEMENTS do
	local named = ROOTS[element]
	local base = rootAngle(i)
	local templates = MINORS[element]
	local minorCount = 0
	local function at(r: number, lane: number): (number, number)
		return polar(r, base + lane * (52 / r))
	end
	local ex, ey = polar(185, base)
	local entry = add({
		id = `{element}.entry`,
		kind = "minor",
		root = element,
		ring = 1,
		gate = Tree.RING_GATES[1],
		name = `{Tree.INFO[element].name} Root`,
		x = ex,
		y = ey,
	})
	do
		local t = templates[1]
		entry.stats, entry.bookStats = t.stats, t.bookStats
		describe(entry, element)
		minorCount += 1
	end
	link(entry.id, `h.out{2 * i - 1}`)
	link(entry.id, `h.out{2 * i}`)
	local laneEnd: { [string]: string } = {} -- "ring:lane" -> last node id
	for _, part in LAYOUT do
		local prev: string = if part.ring == 1
			then entry.id
			elseif part.ring == 4 then laneEnd["3:0"]
			else laneEnd[`{part.ring - 1}:{part.lane}`]
		local radii = table.clone(part.steps)
		if part.ends then
			table.insert(radii, radii[#radii] + 50)
		end
		for s, r in radii do
			local x, y = at(r, part.lane)
			local id = `{element}.{part.ring}{({ [-1] = "l", [0] = "c", [1] = "r" })[part.lane]}{s}`
			local isEnd = part.ends ~= nil and s == #radii
			local node: Node
			if isEnd and part.ends == "attune" then
				node = add({
					id = id,
					kind = "attune",
					root = element,
					ring = part.ring,
					gate = Tree.RING_GATES[part.ring],
					name = `{Tree.INFO[element].name} Attunement`,
					text = `{Tree.INFO[element].name} relics turn up 25% more often (not in the daily climb).`,
					x = x,
					y = y,
				})
			elseif isEnd then
				local def = named[part.ends :: string]
				node = add({
					id = id,
					kind = "notable",
					root = element,
					ring = part.ring,
					gate = Tree.RING_GATES[part.ring],
					name = def.name,
					text = def.text,
					stats = def.stats,
					bookStats = def.bookStats,
					effect = def.effect,
					x = x,
					y = y,
				})
				describe(node, element)
			else
				minorCount += 1
				local t = templates[(minorCount - 1) % #templates + 1]
				node = add({
					id = id,
					kind = "minor",
					root = element,
					ring = part.ring,
					gate = Tree.RING_GATES[part.ring],
					name = `{Tree.INFO[element].name} Root`,
					stats = t.stats,
					bookStats = t.bookStats,
					x = x,
					y = y,
				})
				describe(node, element)
			end
			link(prev, node.id)
			prev = node.id
		end
		laneEnd[`{part.ring}:{part.lane}`] = prev
	end
	-- Lanes cross where the first ring ends.
	link(laneEnd["1:0"], laneEnd["1:-1"])
	link(laneEnd["1:0"], laneEnd["1:1"])
	-- The Oath pair at the tip.
	for k, key in { "k1", "k2" } do
		local def = named[key]
		local x, y = at(1045, if k == 1 then -0.7 else 0.7)
		local node = add({
			id = `{element}.{key}`,
			kind = "keystone",
			root = element,
			ring = 4,
			gate = Tree.RING_GATES[4],
			cost = 2,
			name = def.name,
			text = def.text,
			stats = def.stats,
			effect = def.effect,
			oath = element,
			x = x,
			y = y,
		})
		link(laneEnd["4:0"], node.id)
	end
end

-- The Kinship band, between each Root and the next.
for i = 1, 8 do
	local a = Tree.ELEMENTS[i]
	local b = Tree.ELEMENTS[i % 8 + 1]
	local from = rootAngle(i) + 52 / 540
	local to = rootAngle(i) + math.pi / 4 - 52 / 540
	local ids = {}
	for k = 1, 3 do
		local def = if k == 2 and KIN_NAMED[i] then KIN_NAMED[i] else KIN_CHAIN[k]
		local x, y = polar(610, from + (to - from) * (k / 4))
		local node = add({
			id = `kin.{i}.{k}`,
			kind = "kinship",
			root = "kin",
			ring = 2,
			gate = Tree.KINSHIP_GATE,
			name = def.name,
			text = def.text,
			stats = def.stats,
			effect = def.effect,
			party = def.party,
			x = x,
			y = y,
		})
		describe(node)
		table.insert(ids, node.id)
	end
	link(`{a}.2r3`, ids[1])
	link(ids[1], ids[2])
	link(ids[2], ids[3])
	link(ids[3], `{b}.2l3`)
	local solo = SOLO[i]
	local x, y = polar(560, (from + to) / 2)
	local node = add({
		id = `kin.{i}.solo`,
		kind = "kinship",
		root = "kin",
		ring = 2,
		gate = Tree.KINSHIP_GATE,
		name = solo.name,
		text = solo.text,
		stats = solo.stats,
		party = "solo",
		x = x,
		y = y,
	})
	describe(node)
	link(ids[2], node.id)
end

Tree.nodes = nodes
Tree.byId = byId

-- Points and rules ------------------------------------------------------------

-- Points from levels: one for every level past the first, Rekindled levels
-- included. Masteries and raids add their own.
function Tree.levelPoints(level: number): number
	return math.max(0, math.floor(level) - 1)
end

function Tree.spent(set: { [string]: boolean }): number
	local n = 0
	for id in set do
		local node = byId[id]
		if node then
			n += node.cost
		end
	end
	return n
end

-- Whether a node's gate is open. Returns the reason if not.
function Tree.gateOpen(node: Node, ctx: Context): (boolean, string?)
	if ctx.level < node.gate then
		return false, `Opens at level {node.gate}`
	end
	if node.kind == "keystone" and not ctx.wins[node.root] then
		local name = Tree.INFO[node.root].name
		local article = if string.find("AEIOU", string.sub(name, 1, 1), 1, true) then "an" else "a"
		return false, `Win a climb with {article} {name} book first`
	end
	return true, nil
end

local function oathTaken(set: { [string]: boolean }, node: Node): boolean
	if not node.oath then
		return false
	end
	for _, other in nodes do
		if other.oath == node.oath and other.id ~= node.id and set[other.id] then
			return true
		end
	end
	return false
end

local function touches(set: { [string]: boolean }, node: Node): boolean
	for _, l in node.links do
		if set[l] or l == Tree.START then
			return true
		end
	end
	return false
end

-- Whether `id` can be learned now. Returns the reason if not.
function Tree.canLearn(set: { [string]: boolean }, id: string, ctx: Context, points: number): (boolean, string?)
	local node = byId[id]
	if not node or node.kind == "start" then
		return false, "Not a node"
	end
	if set[id] then
		return false, "Already learned"
	end
	local open, why = Tree.gateOpen(node, ctx)
	if not open then
		return false, why
	end
	if oathTaken(set, node) then
		return false, "You swore the other Oath"
	end
	if not touches(set, node) then
		return false, "Learn a node next to it first"
	end
	if Tree.spent(set) + node.cost > points then
		return false, "Not enough points"
	end
	return true, nil
end

-- Every learned node still joined to the Hearthwood through learned nodes.
function Tree.reachable(set: { [string]: boolean }): { [string]: boolean }
	local seen: { [string]: boolean } = { [Tree.START] = true }
	local queue = { Tree.START }
	while #queue > 0 do
		local id = table.remove(queue, 1) :: string
		for _, l in byId[id].links do
			if set[l] and not seen[l] then
				seen[l] = true
				table.insert(queue, l)
			end
		end
	end
	seen[Tree.START] = nil
	return seen
end

-- Whether `id` can be forgotten without cutting off anything beyond it.
function Tree.canForget(set: { [string]: boolean }, id: string): boolean
	if not set[id] then
		return false
	end
	local without = table.clone(set)
	without[id] = nil
	local reach = Tree.reachable(without)
	for other in without do
		if not reach[other] then
			return false
		end
	end
	return true
end

-- The cheapest run of unlearned nodes that reaches `target`, learnable in
-- order. Returns nil if there is none (gates, oaths).
function Tree.path(set: { [string]: boolean }, target: string, ctx: Context): { string }?
	local goal = byId[target]
	if not goal or set[target] then
		return nil
	end
	-- Dijkstra over open nodes, starting from everything already learned.
	local dist: { [string]: number } = {}
	local from: { [string]: string } = {}
	local open: { string } = {}
	local function usable(node: Node): boolean
		return Tree.gateOpen(node, ctx) and not oathTaken(set, node)
	end
	dist[Tree.START] = 0
	table.insert(open, Tree.START)
	for id in set do
		dist[id] = 0
		table.insert(open, id)
	end
	local done: { [string]: boolean } = {}
	while #open > 0 do
		local bestIndex, best = 1, open[1]
		for k, id in open do
			if dist[id] < dist[best] then
				bestIndex, best = k, id
			end
		end
		table.remove(open, bestIndex)
		if not done[best] then
			done[best] = true
			if best == target then
				break
			end
			for _, l in byId[best].links do
				local node = byId[l]
				if not set[l] and node.kind ~= "start" and usable(node) then
					local d = dist[best] + node.cost
					-- Two keystones of one Oath never sit on one path.
					if node.oath and best ~= target and byId[best].oath == node.oath then
						continue
					end
					if dist[l] == nil or d < dist[l] then
						dist[l] = d
						from[l] = best
						table.insert(open, l)
					end
				end
			end
		end
	end
	if dist[target] == nil then
		return nil
	end
	local path = {}
	local id = target
	while id and not set[id] and id ~= Tree.START do
		table.insert(path, 1, id)
		id = from[id]
	end
	return path
end

-- Repairs a saved allocation: drops unknown nodes, closed gates, second
-- Oaths and anything cut off, then trims from the outside in if it costs
-- more than `points`. Returns the clean set and how many points came back.
function Tree.clean(list: { string }, ctx: Context, points: number): ({ [string]: boolean }, number)
	local set: { [string]: boolean } = {}
	local before = 0
	for _, id in list do
		local node = byId[id]
		if node then
			before += node.cost
		end
		if node and node.kind ~= "start" and not set[id] and Tree.gateOpen(node, ctx) and not oathTaken(set, node) then
			set[id] = true
		end
	end
	set = Tree.reachable(set)
	while Tree.spent(set) > points do
		-- Forget the learned node furthest from the centre that can go.
		local far, farDist = nil, -1
		for id in set do
			local node = byId[id]
			local d = node.x * node.x + node.y * node.y
			if d > farDist and Tree.canForget(set, id) then
				far, farDist = id, d
			end
		end
		if not far then
			break
		end
		set[far] = nil
	end
	return set, math.max(0, before - Tree.spent(set))
end

function Tree.list(set: { [string]: boolean }): { string }
	local out = {}
	for id in set do
		table.insert(out, id)
	end
	table.sort(out, function(a, b)
		return byId[a].index < byId[b].index
	end)
	return out
end

-- What an allocation gives a climber carrying a book of `element`, in a
-- party of `partySize`. Every stat is held to its cap.
function Tree.effects(set: { [string]: boolean }, element: string, partySize: number): Effects
	local stats: { [string]: number } = {}
	local flags: { [string]: boolean } = {}
	local kit: { [string]: number } = {}
	local attune: { [string]: boolean } = {}
	local roots: { [string]: boolean } = {}
	local function addAll(from: { [string]: number }?)
		if from then
			for k, v in from do
				stats[k] = (stats[k] or 0) + v
			end
		end
	end
	for id in set do
		local node = byId[id]
		if not node then
			continue
		end
		if node.party == "group" and partySize < 2 then
			continue
		end
		if node.party == "solo" and partySize > 1 then
			continue
		end
		addAll(node.stats)
		if node.bookStats and node.root == element then
			addAll(node.bookStats)
		end
		if node.effect then
			flags[node.effect] = true
		end
		if node.kit then
			for k, v in node.kit do
				kit[k] = (kit[k] or 0) + v
			end
		end
		if node.kind == "attune" then
			attune[node.root] = true
		end
		if node.kind == "notable" and node.root then
			roots[node.root] = true
		end
	end
	for k, v in stats do
		local cap = Tree.CAPS[k]
		if cap and v > cap then
			stats[k] = cap
		end
	end
	return { stats = stats, flags = flags, kit = kit, attune = attune, roots = roots }
end

-- Build codes ---------------------------------------------------------------------

local ALPHABET = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_"
Tree.CODE_PREFIX = "ET1."

-- A short code for an allocation: one bit per node, six to a character.
function Tree.encode(set: { [string]: boolean }): string
	local chars = {}
	for start = 1, #nodes, 6 do
		local v = 0
		for bit = 0, 5 do
			local node = nodes[start + bit]
			if node and set[node.id] then
				v += 2 ^ bit
			end
		end
		table.insert(chars, string.sub(ALPHABET, v + 1, v + 1))
	end
	-- Trailing empty groups say nothing.
	while #chars > 0 and chars[#chars] == "A" do
		table.remove(chars)
	end
	return Tree.CODE_PREFIX .. table.concat(chars)
end

function Tree.decode(code: string): { string }?
	if type(code) ~= "string" or string.sub(code, 1, #Tree.CODE_PREFIX) ~= Tree.CODE_PREFIX or #code > 200 then
		return nil
	end
	local out = {}
	local body = string.sub(code, #Tree.CODE_PREFIX + 1)
	for i = 1, #body do
		local v = string.find(ALPHABET, string.sub(body, i, i), 1, true)
		if not v then
			return nil
		end
		v -= 1
		for bit = 0, 5 do
			if v % 2 == 1 then
				local node = nodes[(i - 1) * 6 + bit + 1]
				if node then
					table.insert(out, node.id)
				end
			end
			v = v // 2
		end
	end
	return out
end

return Tree
