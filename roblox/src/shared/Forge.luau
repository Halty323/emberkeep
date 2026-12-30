--!strict
-- Spellbooks written fresh for every seed, ported from
-- scripts/items/forge.gd. A book is a casting pattern (or a ray), an element
-- and two traits, balanced against one damage budget and named from its
-- parts. Its id, "forged:<version>:<seed>:<slot>:<tier>", is all a server
-- needs to rebuild it exactly.
--
-- Version 2 forges more than flying spells: rays, lightning and eruptions
-- from the floor (ARCHETYPES), with all eight elements and fourteen traits.
-- Every roll stays logical: an archetype only takes the elements and traits
-- that make sense for it. Version 1 ids (four elements, nine traits) still
-- rebuild exactly as before.
--
-- Version 3 is the living spellbook (Shared/Woven): six lines and a look,
-- each rolled by itself, so archetypes, behaviour and looks are all random.
-- The forge fires every book it writes in a small arena (Shared/Proving):
-- what lands there sets its damage, and a book that is weak against one
-- foe, weak in a crowd or slow to land is thrown back and written again.
-- A version 3 id holds the lines and the damage themselves,
-- "forged:3:<tier>:<boost>:<damage x10>:<seven numbers>", so rebuilding
-- one takes no test-firing, and a torn page only changes one number in it.

local Proving = require(script.Parent.Proving)
local Rng = require(script.Parent.Rng)
local Woven = require(script.Parent.Woven)

export type Book = {
	id: string,
	name: string,
	description: string,
	color: Color3,
	kind: string, -- "projectile", "ray", "lightning", "eruption" or "woven"
	pattern: string,
	element: string,
	traits: { string },
	damage: number,
	cooldown: number,
	speed: number, -- metres a second, as in the Godot game
	count: number,
	spread: number,
	burst: number,
	burstGap: number,
	twin: number,
	spin: number,
	radial: boolean,
	form: string,
	effects: { [string]: number },
	tier: number,
	trail: string?, -- residue a flying spell leaves behind it
	-- Version 3 only:
	lines: Woven.Lines?,
	roots: { [string]: number }?, -- the number each line grows from
	boost: number?, -- what pages have added, in percent
	suits: string?, -- fresh from the arena: "crowd", "single" or "both"
}

local Forge = {}

Forge.VERSION = 3
Forge.VERSIONS = { 1, 2, 3 }
Forge.WRITTEN = 2 -- the last version made from patterns and traits
Forge.PREFIX = "forged:"
Forge.STARTERS = 4
Forge.BUDGET = 34.0
Forge.COST_SHARE = 0.6
Forge.DARK_BUDGET = 1.35

local TAU = math.pi * 2

type Pattern = {
	count: number,
	spread: number,
	cooldown: { number },
	speed: { number },
	lands: number,
	burst: number?,
	twin: number?,
	spin: number?,
	radial: boolean?,
	extraCount: number?,
	effects: { [string]: number }?,
}

Forge.PATTERNS = {
	bolt = { count = 1, spread = 0.03, cooldown = { 0.22, 0.3 }, speed = { 14, 18 }, lands = 1.0 },
	burst = { count = 1, spread = 0.05, cooldown = { 0.5, 0.62 }, speed = { 15, 18 }, lands = 1.0, burst = 3 },
	fan = { count = 5, spread = 0.7, cooldown = { 0.55, 0.7 }, speed = { 12, 14 }, lands = 0.6, extraCount = 2 },
	twin = { count = 2, spread = 0, cooldown = { 0.28, 0.36 }, speed = { 15, 18 }, lands = 0.9, twin = 0.32 },
	ring = { count = 8, spread = TAU, cooldown = { 0.6, 0.72 }, speed = { 12, 14 }, lands = 0.3, radial = true, extraCount = 2 },
	spiral = { count = 2, spread = TAU, cooldown = { 0.11, 0.15 }, speed = { 11, 13 }, lands = 0.45, radial = true, spin = 2.4 },
	lance = { count = 1, spread = 0.01, cooldown = { 0.3, 0.4 }, speed = { 24, 28 }, lands = 1.0, effects = { pierce = 1, size = -0.2 } },
	lob = { count = 1, spread = 0.02, cooldown = { 0.7, 0.9 }, speed = { 8, 10 }, lands = 1.0, effects = { explosion = 1.4, size = 0.5 } },
	boomerang = {
		count = 1,
		spread = 0.01,
		cooldown = { 0.48, 0.58 },
		speed = { 12, 14 },
		lands = 1.0,
		effects = { returning = 1, pierce = 2, size = 0.3 },
	},
} :: { [string]: Pattern }
Forge.PATTERN_ORDER = { "bolt", "burst", "fan", "twin", "ring", "spiral", "lance", "lob", "boomerang" }

Forge.RAY = {
	count = 1,
	spread = 0,
	cooldown = { 0.34, 0.46 },
	speed = { 72, 72 },
	lands = 1.0,
	elements = { "frost", "ember", "venom" },
	traits = { "piercing", "ricochet", "chaining", "splitting", "volatile", "keen", "heavy", "kindled" },
}

-- Spells that do not fly (version 2): the elements that suit them, and
-- the traits they take.
Forge.ARCHETYPES = {
	ray = {
		count = 1,
		spread = 0,
		cooldown = { 0.34, 0.46 },
		speed = { 72, 72 },
		lands = 1.0,
		elements = { "radiance", "frost", "ember", "glass", "tide", "venom" },
		traits = { "piercing", "ricochet", "chaining", "splitting", "volatile", "keen", "heavy", "kindled" },
	},
	lightning = {
		count = 1,
		spread = 0,
		cooldown = { 0.42, 0.56 },
		speed = { 1, 1 },
		lands = 1.1,
		elements = { "storm", "radiance" },
		traits = { "chaining", "volatile", "splitting", "keen", "heavy", "kindled" },
	},
	eruption = {
		count = 1,
		spread = 0,
		cooldown = { 0.62, 0.8 },
		speed = { 1, 1 },
		lands = 1.15,
		elements = { "ember", "frost", "storm", "venom", "radiance", "glass", "wax", "tide" },
		traits = { "lingering", "growing", "chaining", "splitting", "keen", "heavy", "kindled", "seeking" },
	},
}
Forge.ARCHETYPE_ORDER = { "ray", "lightning", "eruption" }
Forge.ARCHETYPE_NOUNS = {
	ray = { "Ray", "Beam", "Gaze", "Shaft" },
	lightning = { "Thunderbolt", "Stormcall", "Smite", "Skybolt" },
}
-- An eruption is named for what rises: by element.
Forge.RISING_NOUNS = {
	ember = { "Pyre", "Firewell", "Flamespout" },
	frost = { "Icespire", "Rimefang", "Frost Bloom" },
	storm = { "Skyfall", "Thunderwell", "Stormroot" },
	venom = { "Bogburst", "Mirebloom", "Fenwell" },
	radiance = { "Pillar", "Dawnspire", "Sunwell" },
	glass = { "Crystal Bloom", "Shardspring", "Prism Spire" },
	wax = { "Wax Geyser", "Tallow Spout", "Candlewell" },
	tide = { "Waterspout", "Wellspring", "Tidewell" },
}
Forge.ARCHETYPE_WORDS = {
	ray = "instant rays",
	lightning = "lightning at the nearest foe ahead",
	eruption = "eruptions from the floor where you aim",
}
Forge.ARCHETYPE_PHRASES = {
	eruption = {
		lingering = "erupt a second time",
		growing = "reach wider",
		seeking = "rise beneath the nearest foe",
		heavy = "throw foes back hard",
	},
	ray = { ricochet = "glance off walls" },
	lightning = { chaining = "leap on to more foes" },
}
-- Elements that lay a trail of residue as they fly.
Forge.TRAILS = { wax = "wax", tide = "water", frost = "ice" }

type Element = { effects: { [string]: number }, colors: { string }, adjectives: { string }, cost: number, phrase: string }
Forge.ELEMENTS = {
	ember = {
		effects = { burn = 0.7 },
		colors = { "ffb070", "ff9a5a", "ffc47a", "f58a4a" },
		adjectives = { "Smouldering", "Cinder", "Hearth", "Scorching" },
		cost = 0.95,
		phrase = "that set foes burning",
	},
	frost = {
		effects = { chill = 1.1 },
		colors = { "a2e2e3", "9fcff0", "c0e8f5", "8fd0e8" },
		adjectives = { "Rime", "Winter", "Frostbitten", "Pale" },
		cost = 0.95,
		phrase = "that chill foes",
	},
	storm = {
		effects = { chain = 1 },
		colors = { "b5b0f7", "c4b8ff", "a8a0f0", "d0c8ff" },
		adjectives = { "Thunder", "Storm", "Crackling", "Static" },
		cost = 0.8,
		phrase = "that leap to nearby foes",
	},
	venom = {
		effects = { poison = 0.8 },
		colors = { "9fdb8a", "b0e090", "8ac878", "c0e8a0" },
		adjectives = { "Moss", "Bitter", "Fen", "Verdant" },
		cost = 0.92,
		phrase = "that poison foes",
	},
	radiance = {
		effects = { homing = 1.8 },
		colors = { "ffe5b5", "fff0c8", "ffd890", "f8e0a8" },
		adjectives = { "Dawn", "Gilded", "Radiant", "Hallowed" },
		cost = 0.9,
		phrase = "that seek out foes",
	},
	glass = {
		effects = { split = 1 },
		colors = { "b4e8ed", "c8f0f5", "a8e0e8", "d8f5f8" },
		adjectives = { "Glass", "Prism", "Crystal", "Mirrored" },
		cost = 0.85,
		phrase = "that split when they strike",
	},
	wax = {
		effects = { knockback = 0.6 },
		colors = { "e7d2a8", "f0dcb0", "d8c098", "e8d8b8" },
		adjectives = { "Waxen", "Tallow", "Dripping", "Molten" },
		cost = 1.0,
		phrase = "that leave wax where they fly",
	},
	tide = {
		effects = { knockback = 1.2 },
		colors = { "8fd0d8", "a0d8e0", "7fc0c8", "b0e0e8" },
		adjectives = { "Tidal", "Drowned", "Brine", "Rain" },
		cost = 1.0,
		phrase = "that push foes back and leave water behind",
	},
} :: { [string]: Element }
Forge.ELEMENT_ORDER = { "ember", "frost", "storm", "venom", "radiance", "glass", "wax", "tide" }
local V1_ELEMENTS = { "ember", "frost", "storm", "venom" }

type Trait = { effects: { [string]: number }, cost: number, phrase: string, unsuited: { string } }
Forge.TRAITS = {
	piercing = { effects = { pierce = 1 }, cost = 0.85, phrase = "pierce through", unsuited = { "lance", "boomerang" } },
	ricochet = { effects = { bounce = 2 }, cost = 0.85, phrase = "ricochet off walls", unsuited = { "boomerang" } },
	seeking = { effects = { homing = 1.6 }, cost = 0.85, phrase = "curve toward foes", unsuited = {} },
	splitting = { effects = { split = 1 }, cost = 0.8, phrase = "split on impact", unsuited = {} },
	volatile = { effects = { explosion = 1.1 }, cost = 0.75, phrase = "burst on impact", unsuited = { "lob" } },
	chaining = { effects = { chain = 1 }, cost = 0.85, phrase = "arc to the next foe", unsuited = {} },
	kindled = { effects = { kindled = 1 }, cost = 0.9, phrase = "grow fiercer with the kindle", unsuited = {} },
	keen = { effects = { crit = 0.12, crit_damage = 0.5 }, cost = 0.9, phrase = "strike critically more often", unsuited = {} },
	heavy = { effects = { knockback = 1.5, size = 0.3 }, cost = 0.95, phrase = "hit heavily", unsuited = {} },
	waving = { effects = { wave = 1 }, cost = 0.95, phrase = "weave as they fly", unsuited = { "ring", "spiral" } },
	accelerating = { effects = { accel = 1 }, cost = 0.95, phrase = "gather speed", unsuited = { "lob" } },
	lingering = { effects = { linger = 1 }, cost = 0.9, phrase = "hang in the air as mines", unsuited = { "boomerang", "lance" } },
	growing = { effects = { grow = 1 }, cost = 0.9, phrase = "swell as they travel", unsuited = {} },
	forking = { effects = { fork = 1 }, cost = 0.85, phrase = "fork apart at the end of their flight", unsuited = { "boomerang" } },
} :: { [string]: Trait }
Forge.TRAIT_ORDER = {
	"piercing",
	"ricochet",
	"seeking",
	"waving",
	"splitting",
	"volatile",
	"chaining",
	"accelerating",
	"lingering",
	"growing",
	"forking",
	"kindled",
	"keen",
	"heavy",
}
local V1_TRAITS = { "piercing", "ricochet", "seeking", "splitting", "volatile", "chaining", "kindled", "keen", "heavy" }

Forge.NOUNS = {
	bolt = { "Wick", "Taper", "Glimmer", "Spark" },
	burst = { "Flicker", "Sputter", "Candelabra", "Triple Wick" },
	fan = { "Hearthfan", "Brazier", "Scatterlamp", "Spray" },
	twin = { "Twin Tapers", "Sister Flames", "Paired Wicks", "Two Candles" },
	ring = { "Sunwheel", "Halo", "Corona", "Lantern Ring" },
	spiral = { "Pinwheel", "Whirl", "Spindle", "Catherine Wheel" },
	lance = { "Lance", "Needle", "Spear", "Javelin" },
	lob = { "Mortar", "Censer", "Firepot", "Lamp Bomb" },
	boomerang = { "Homecomer", "Moth", "Swallow", "Wanderer" },
	ray = { "Ray", "Beam", "Gaze", "Shaft" },
}
Forge.PATTERN_WORDS = {
	bolt = "steady single bolts",
	burst = "bolts in bursts of three",
	fan = "a wide spray of motes",
	twin = "paired bolts side by side",
	ring = "a full ring of sparks",
	spiral = "a turning spiral of sparks",
	lance = "fast piercing darts",
	lob = "slow bursting orbs",
	boomerang = "wisps that come back to you",
	ray = "instant rays",
}
Forge.ELEMENT_FORMS = {
	ember = { "orb", "comet" },
	frost = { "shard", "needle", "orb" },
	storm = { "needle", "mote" },
	venom = { "orb", "mote" },
	radiance = { "orb", "comet" },
	glass = { "shard", "disc" },
	wax = { "orb", "comet" },
	tide = { "orb", "disc" },
}
Forge.PATTERN_FORMS = {
	bolt = { "orb", "shard", "needle", "comet", "mote" },
	burst = { "orb", "shard", "needle", "comet", "mote" },
	fan = { "mote", "shard", "orb" },
	twin = { "orb", "shard", "needle", "comet" },
	ring = { "mote", "orb", "shard" },
	spiral = { "mote", "orb", "shard" },
	lance = { "needle", "shard" },
	lob = { "orb", "comet" },
	boomerang = { "orb", "disc" },
}

local function softened(cost: number): number
	return 1 - (1 - cost) * Forge.COST_SHARE
end

local function snap(value: number, step: number): number
	-- Divide by a whole number so 11.6 stays 11.6, not 11.600000000000001.
	local per = math.floor(1 / step + 0.5)
	return math.floor(value * per + 0.5) / per
end

local function addEffects(into: { [string]: number }, effects: { [string]: number })
	for k, v in effects do
		into[k] = (into[k] or 0) + v
	end
end

local function contains(list: { string }, value: string): boolean
	return table.find(list, value) ~= nil
end

local function isArchetype(pattern: string): boolean
	return pattern == "ray" or pattern == "lightning" or pattern == "eruption"
end

local function suitedElements(pattern: string, version: number): { string }
	if version == 1 then
		return if pattern == "ray" then Forge.RAY.elements else V1_ELEMENTS
	end
	if isArchetype(pattern) then
		return Forge.ARCHETYPES[pattern].elements
	end
	return Forge.ELEMENT_ORDER
end

-- Ids, plans and books of versions 1 and 2.
function Forge.idFor(seed: number, slot: number, tier: number?, version: number?): string
	return `{Forge.PREFIX}{version or Forge.WRITTEN}:{seed}:{slot}:{tier or 0}`
end

-- A seed's four starters: each slot is a flying pattern or a ray (two
-- rays may meet, in different elements), no two share a pattern or an
-- element, and there is always at least one flying book.
function Forge.starterPlan(seed: number, version: number?): { { string } }
	local v = version or Forge.WRITTEN
	local order = Rng.derive("forge-order", v, seed)
	local patterns = order:shuffle(table.clone(Forge.PATTERN_ORDER))
	local elements = order:shuffle(table.clone(if v == 1 then V1_ELEMENTS else Forge.ELEMENT_ORDER))
	local archetypes = order:shuffle(table.clone(Forge.ARCHETYPE_ORDER))
	local picked: { string } = {}
	local rays = 0
	for slot = 1, Forge.STARTERS do
		local ray = order:chance(0.3) and rays < 2 and slot < Forge.STARTERS
		if ray then
			rays += 1
			-- Version 2: the spells that do not fly, no two alike.
			table.insert(picked, if v == 1 then "ray" else table.remove(archetypes, 1) :: string)
		else
			table.insert(picked, table.remove(patterns, 1) :: string)
		end
	end
	-- Rays choose their element first: they take fewer.
	local slots = { 1, 2, 3, 4 }
	table.sort(slots, function(a, b)
		local sa, sb = #suitedElements(picked[a], v), #suitedElements(picked[b], v)
		if sa ~= sb then
			return sa < sb
		end
		return a < b
	end)
	local plan: { { string } } = {}
	local used: { [string]: boolean } = {}
	for _, slot in slots do
		local element: string? = nil
		for _, candidate in elements do
			if not used[candidate] and contains(suitedElements(picked[slot], v), candidate) then
				element = candidate
				break
			end
		end
		local chosen = element or suitedElements(picked[slot], v)[1]
		used[chosen] = true
		plan[slot] = { picked[slot], chosen }
	end
	return plan
end

function Forge.make(seed: number, slot: number, tier: number, version: number?): Book
	local v = version or Forge.WRITTEN
	local gen = Rng.derive("forge", v, seed, slot, tier)
	local patternId: string
	local elementId: string
	if tier == 0 and slot >= 1 and slot <= Forge.STARTERS then
		local plan = Forge.starterPlan(seed, v)[slot]
		patternId, elementId = plan[1], plan[2]
	else
		if gen:chance(0.3) then
			patternId = if v == 1 then "ray" else gen:pick(Forge.ARCHETYPE_ORDER)
		else
			patternId = gen:pick(Forge.PATTERN_ORDER)
		end
		elementId = gen:pick(suitedElements(patternId, v))
	end
	local isRay = isArchetype(patternId)
	local archetype = if v == 1 then Forge.RAY else Forge.ARCHETYPES[patternId]
	local pattern: Pattern = if isRay then archetype :: any else Forge.PATTERNS[patternId]
	local element = Forge.ELEMENTS[elementId]
	local effects: { [string]: number } = {}
	if pattern.effects then
		addEffects(effects, pattern.effects)
	end
	addEffects(effects, element.effects)
	local cost = softened(element.cost)
	local pool: { string } = {}
	for _, traitId in (if v == 1 then V1_TRAITS else Forge.TRAIT_ORDER) do
		local trait = Forge.TRAITS[traitId]
		local suits = if isRay then contains(archetype.traits, traitId) else not contains(trait.unsuited, patternId)
		if suits then
			table.insert(pool, traitId)
		end
	end
	local chosen: { string } = {}
	local phrases = {}
	for _ = 1, 2 + tier do
		if #pool == 0 then
			break
		end
		local traitId = table.remove(pool, gen:int(1, #pool)) :: string
		-- A second chain source would only double the storm's own.
		if traitId == "chaining" and elementId == "storm" then
			if #pool == 0 then
				break
			end
			traitId = table.remove(pool, gen:int(1, #pool)) :: string
		end
		local trait = Forge.TRAITS[traitId]
		table.insert(chosen, traitId)
		addEffects(effects, trait.effects)
		cost *= softened(trait.cost)
		local own = Forge.ARCHETYPE_PHRASES[patternId]
		table.insert(phrases, if isRay and own and own[traitId] then own[traitId] else trait.phrase)
	end
	local count = pattern.count + gen:int(0, pattern.extraCount or 0)
	local cooldown = snap(gen:float(pattern.cooldown[1], pattern.cooldown[2]), 0.01)
	local burst = pattern.burst or 1
	local budget = Forge.BUDGET * (if tier > 0 then Forge.DARK_BUDGET else 1)
	local lands = pattern.lands
	if (effects.homing or 0) > 0 and not isRay then
		lands += (1 - lands) * 0.6
	end
	local damage = snap(math.max(1, budget * cooldown / (count * burst * lands) * cost), 0.1)
	local hue, sat, value = Color3.fromHex(gen:pick(element.colors)):ToHSV()
	local color = Color3.fromHSV((hue + gen:float(-0.03, 0.03)) % 1, sat, value)
	local noun = if patternId == "eruption"
		then gen:pick(Forge.RISING_NOUNS[elementId])
		elseif isRay then gen:pick(Forge.ARCHETYPE_NOUNS[patternId])
		else gen:pick(Forge.NOUNS[patternId])
	local title = `{gen:pick(element.adjectives)} {noun}`
	local form: string = "beam"
	if not isRay then
		local suited: { string } = {}
		for _, f in Forge.PATTERN_FORMS[patternId] do
			if contains(Forge.ELEMENT_FORMS[elementId], f) then
				table.insert(suited, f)
			end
		end
		form = if #suited > 0 then gen:pick(suited) else Forge.PATTERN_FORMS[patternId][1]
	end
	local words = if isRay then Forge.ARCHETYPE_WORDS[patternId] else Forge.PATTERN_WORDS[patternId]
	local line = `Casts {words} {element.phrase}`
	local description
	if #phrases == 0 then
		description = line .. "."
	elseif #phrases == 1 then
		description = `{line}. They {phrases[1]}.`
	else
		description = `{line}. They {table.concat(phrases, ", ", 1, #phrases - 1)} and {phrases[#phrases]}.`
	end
	return {
		id = Forge.idFor(seed, slot, tier, v),
		name = title,
		description = description,
		color = color,
		kind = if isRay then patternId else "projectile",
		pattern = patternId,
		element = elementId,
		traits = chosen,
		damage = damage,
		cooldown = cooldown,
		speed = snap(gen:float(pattern.speed[1], pattern.speed[2]), 0.1),
		count = count,
		spread = pattern.spread,
		burst = burst,
		burstGap = 0.07,
		twin = pattern.twin or 0,
		spin = pattern.spin or 0,
		radial = pattern.radial == true,
		form = form,
		effects = effects,
		tier = tier,
		trail = if isRay or v == 1 then nil else Forge.TRAILS[elementId],
	}
end

-- Living spellbooks (version 3) ----------------------------------------------

-- A living book always lands what it is made for, so it gets a little less
-- to spend than the old ones, a fifth of which never flew at all.
Forge.LIVING_BUDGET = 31

-- What a book must do in the arena, as shares of its budget.
Forge.BOSS_SHARE = 0.5
Forge.PACK_SHARE = 0.75
Forge.LONE_SHARE = 0.4
Forge.FIRST_HIT = 1.8 -- seconds
Forge.MOST_SPELLS = 48
Forge.MOST_DAMAGE = 95
Forge.TRIES = 60
Forge.PROVING_SECONDS = 9

-- What each page laid adds, in percent. Dark pages add more.
Forge.PAGE_BOOST = 4
Forge.DARK_PAGE_BOOST = 15

type Roots = { [string]: number }

-- A book from its seven numbers, at a damage already known.
local function weave(roots: Roots, tier: number, boost: number, damage: number): Book
	local lines = Woven.rollAll(roots)
	local ink = Woven.INKS[lines.ink.id]
	local numbers = {}
	for i, line in Woven.ORDER do
		numbers[i] = string.format("%d", roots[line])
	end
	return {
		id = `{Forge.PREFIX}3:{tier}:{boost}:{string.format("%d", math.floor(damage * 10 + 0.5))}:{table.concat(numbers, ".")}`,
		name = Woven.title(lines, roots),
		description = Woven.describe(lines),
		color = lines.ink.color,
		kind = "woven",
		pattern = Woven.patternOf(lines),
		element = lines.ink.id,
		traits = {},
		damage = damage,
		cooldown = Woven.cooldown(lines),
		speed = lines.body.speed,
		count = lines.hand.n,
		spread = lines.hand.spread,
		burst = 1,
		burstGap = 0.07,
		twin = 0,
		spin = 0,
		radial = lines.hand.id == "ring",
		form = lines.body.id,
		effects = ink.effects,
		tier = tier,
		trail = Forge.TRAILS[lines.ink.id],
		lines = lines,
		roots = roots,
		boost = boost,
	}
end

-- Fires a book in the arena and sets its damage from what lands. The
-- second answer is what is wrong with it, or nil when nothing is.
local function prove(roots: Roots, tier: number, boost: number): (Book?, string?)
	local book = weave(roots, tier, boost, 1)
	local boss = Proving.measure(book, "boss", nil, Forge.PROVING_SECONDS)
	local pack = Proving.measure(book, "pack", nil, Forge.PROVING_SECONDS)
	-- A crowd is where most of the hits are, so it counts for less.
	local worth = (0.6 * boss.damage + 0.4 * 0.55 * pack.damage) / 0.82
	if worth <= 0 then
		return nil, "never hits"
	end
	local budget = Forge.LIVING_BUDGET * Woven.INKS[book.element].cost
	local fair = budget / worth -- before a tier or a page adds to it
	local damage = fair * (if tier > 0 then Forge.DARK_BUDGET else 1) * (1 + boost / 100)
	local made = weave(roots, tier, boost, math.max(0.1, snap(damage, 0.1)))
	local lean = pack.damage / math.max(0.01, boss.damage)
	made.suits = if lean > 3.2 then "crowd" elseif lean < 1.9 then "single" else "both"
	local fault: string? = nil
	if boss.damage * fair < Forge.LIVING_BUDGET * Forge.BOSS_SHARE then
		fault = "weak against one foe"
	elseif pack.damage * fair < Forge.LIVING_BUDGET * Forge.PACK_SHARE then
		fault = "weak in a crowd"
	elseif math.max(boss.first, pack.first) > Forge.FIRST_HIT then
		fault = "slow to land"
	elseif math.max(boss.most, pack.most) > Forge.MOST_SPELLS then
		fault = "too much at once"
	elseif fair > Forge.MOST_DAMAGE then
		fault = "one huge hit"
	elseif Proving.measure(book, "lone", nil, Forge.PROVING_SECONDS).damage * fair < Forge.LIVING_BUDGET * Forge.LONE_SHARE then
		-- Strong in a crowd and on a boss, and helpless against the last
		-- mote in the room.
		fault = "misses one small foe"
	end
	return made, fault
end

-- Writes books for a seed and slot until one passes. `avoid` lists, by
-- line, the kinds other books of a spread already have; `fixed` holds
-- lines that must be in it.
local function write(seed: number, slot: number, tier: number, avoid: { [string]: { string } }, fixed: Roots): (Book, boolean)
	local last: Book? = nil
	for try = 1, Forge.TRIES do
		local roots: Roots = {}
		for _, line in Woven.ORDER do
			if fixed[line] then
				roots[line] = fixed[line]
				continue
			end
			for again = 1, 40 do
				local root = Rng.hash(`woven:{seed}:{slot}:{tier}:{try}:{line}:{again}`)
				roots[line] = root
				local taken = avoid[line]
				if not taken then
					break
				end
				local rolled = Woven.roll(line, root)
				local id = if line == "path" then rolled.ids[1] else rolled.id
				if not table.find(taken, id) then
					break
				end
			end
		end
		local book, fault = prove(roots, tier, 0)
		if book then
			last = book
			if not fault then
				return book, true
			end
		end
	end
	-- Sixty books thrown back does not happen by chance; the last that hits
	-- anything still has a fair damage.
	return (last or Forge.lookup(Forge.idFor(seed, 1, tier))) :: Book, false
end

local function without(avoid: { [string]: { string } }, book: Book)
	local lines = book.lines :: Woven.Lines
	table.insert(avoid.hand, lines.hand.id)
	table.insert(avoid.path, lines.path.ids[1])
	table.insert(avoid.ink, lines.ink.id)
end

local spreads: { [string]: { Book } } = {}
local spreadCount = 0

-- Four starting books, no two with the same hand, path or element. `inks`
-- names the elements they must have, in order (a raid's three).
function Forge.spread(seed: number, inks: { string }?): { Book }
	local key = `{seed}:{if inks then table.concat(inks, ",") else ""}`
	local known = spreads[key]
	if known then
		return table.clone(known)
	end
	local books = {}
	local avoid = { hand = {}, path = {}, ink = {} }
	for slot = 1, if inks then #inks else Forge.STARTERS do
		local fixed: Roots = {}
		if inks then
			local again = 0
			repeat
				again += 1
				fixed.ink = Rng.hash(`woven-ink:{seed}:{slot}:{again}`)
			until Woven.roll("ink", fixed.ink).id == inks[slot] or again >= 500
		end
		local book = write(seed, slot, 0, avoid, fixed)
		table.insert(books, book)
		without(avoid, book)
	end
	if spreadCount >= 64 then
		spreads, spreadCount = {}, 0
	end
	spreads[key] = books
	spreadCount += 1
	return table.clone(books)
end

-- A single book outside the spread: Death's dark ones are tier 1.
function Forge.write(seed: number, slot: number, tier: number): Book
	return (write(seed, slot, tier, {}, {}))
end

-- The four starting books with the last written anew around one line from
-- the shelf, or the plain four if no book will hold it.
function Forge.shelved(seed: number, line: string, root: number): { Book }
	local books = Forge.spread(seed)
	local avoid = { hand = {}, path = {}, ink = {} }
	for slot = 1, Forge.STARTERS - 1 do
		without(avoid, books[slot])
	end
	local book, passed = write(seed, 100 + Forge.STARTERS, 0, avoid, { [line] = root })
	if passed then
		books[Forge.STARTERS] = book
	end
	return books
end

-- A book with one line replaced by a page's. The second answer is what is
-- wrong with the result, or nil; the book is nil if it would never hit.
function Forge.lay(book: Book, line: string, root: number, dark: boolean?): (Book?, string?)
	if not book.roots or not table.find(Woven.PAGES, line) then
		return nil, "not a living book"
	end
	local roots = table.clone(book.roots)
	roots[line] = root
	return prove(roots, book.tier, (book.boost or 0) + (if dark then Forge.DARK_PAGE_BOOST else Forge.PAGE_BOOST))
end

local cache: { [string]: Book } = {}

local function rebuild(id: string): Book?
	local tier, boost, damage, list = string.match(id, "^forged:3:(%d+):(%d+):(%d+):([%d%.]+)$")
	if not tier then
		return nil
	end
	local roots: Roots = {}
	local n = 0
	for number in string.gmatch(list :: string, "%d+") do
		n += 1
		local line = Woven.ORDER[n]
		local value = tonumber(number) :: number
		if not line or value >= 2 ^ 32 then
			return nil
		end
		roots[line] = value
	end
	if n ~= #Woven.ORDER then
		return nil
	end
	return weave(
		roots,
		math.min(1, tonumber(tier) :: number),
		math.min(500, tonumber(boost) :: number),
		math.min(10000, tonumber(damage) :: number) / 10
	)
end

-- Rebuilds a book from its id; nil when the id is not a forged book.
function Forge.lookup(id: string): Book?
	if cache[id] then
		return cache[id]
	end
	local book = rebuild(id)
	if not book then
		local version, seed, slot, tier = string.match(id, "^forged:(%d+):(%d+):(%d+):(%d+)$")
		if not version or (version ~= "1" and version ~= "2") then
			return nil
		end
		book = Forge.make(tonumber(seed) :: number, tonumber(slot) :: number, tonumber(tier) :: number, tonumber(version))
	end
	cache[id] = book :: Book
	return book
end

-- A seed's starting books; older versions for climbs saved before them.
function Forge.starters(seed: number, version: number?): { Book }
	if (version or Forge.VERSION) == 3 then
		return Forge.spread(seed)
	end
	local books = {}
	for slot = 1, Forge.STARTERS do
		table.insert(books, Forge.lookup(Forge.idFor(seed, slot, 0, version)) :: Book)
	end
	return books
end

return Forge
