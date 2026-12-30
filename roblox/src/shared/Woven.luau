--!strict
-- Living spellbooks: a book is six lines and a look, each rolled by itself.
--
--   hand    how the cast leaves you (a fan, a ring, down from the sky...)
--   body    what flies (sparks, blades, orbs, beams, eruptions)
--   path    how it travels (Shared/Flight)
--   ending  what happens where it hits
--   rhythm  how your casting goes
--   ink     the element
--   look    its heart, moons, trail and impact
--
-- Each line grows from one number, so a line can be torn out of one book
-- and laid into another, and a book is written down as its seven numbers.
-- Forge puts the lines together and test-fires them (Shared/Proving);
-- this module only knows what the lines are and what they are called.

local Flight = require(script.Parent.Flight)
local Rng = require(script.Parent.Rng)

local Woven = {}

export type Hand = {
	id: string,
	n: number,
	spread: number, -- radians, for a fan
	width: number, -- metres between neighbours, for a row
	radius: number, -- metres, for spells that close in
	stagger: number, -- seconds between one spell of a cast and the next
	turn: number, -- radians a ring turns with each cast
	wait: number, -- seconds a halo circles before it flies
}
export type Body = { id: string, size: number, speed: number, steps: number }
export type Ending = { id: string, n: number, size: number }
export type Rhythm = { id: string, n: number, gap: number, pace: number }
export type Ink = { id: string, color: Color3 }
export type Look = {
	core: string,
	moons: number,
	moonRadius: number,
	ring: boolean,
	spin: number,
	trail: string,
	impact: string,
	pulse: number,
}
export type Lines = {
	hand: Hand,
	body: Body,
	path: Flight.Path,
	ending: Ending,
	rhythm: Rhythm,
	ink: Ink,
	look: Look,
}

-- The seven, in the order an id lists them. A page never carries a look.
Woven.ORDER = { "hand", "body", "path", "ending", "rhythm", "ink", "look" }
Woven.PAGES = { "hand", "body", "path", "ending", "rhythm", "ink" }
Woven.LINE_NAMES = {
	hand = "Hand",
	body = "Body",
	path = "Path",
	ending = "Ending",
	rhythm = "Rhythm",
	ink = "Ink",
}

type Weighted = { { any } }
Woven.HANDS = {
	{ "palm", 3 },
	{ "pair", 2 },
	{ "fan", 2.4 },
	{ "abreast", 2 },
	{ "ring", 2 },
	{ "halo", 1.8 },
	{ "surround", 1.8 },
	{ "sky", 1.6 },
} :: Weighted
Woven.BODIES = { { "spark", 3 }, { "blade", 2 }, { "orb", 2 }, { "beam", 1.8 }, { "strike", 2 } } :: Weighted
Woven.PATHS = {
	{ "straight", 1.2 },
	{ "weave", 1 },
	{ "swerve", 1 },
	{ "loop", 0.9 },
	{ "stall", 1 },
	{ "rush", 0.9 },
	{ "drift", 0.9 },
	{ "home", 1 },
	{ "skip", 0.9 },
} :: Weighted
Woven.ENDINGS = {
	{ "none", 1.6 },
	{ "burst", 1 },
	{ "split", 1 },
	{ "mine", 0.9 },
	{ "hop", 1 },
	{ "pool", 0.9 },
	{ "bloom", 0.9 },
	{ "pull", 0.8 },
} :: Weighted
Woven.RHYTHMS = { { "steady", 1.6 }, { "flurry", 1.2 }, { "build", 1 }, { "great", 1 }, { "swing", 1 } } :: Weighted

Woven.CORES = { "ball", "diamond", "needle", "disc", "star", "crescent" }
Woven.TRAILS = { "ribbon", "beads", "wisps", "smoke", "thread" }
Woven.IMPACTS = { "ring", "rays", "petals", "shards" }

-- What each element puts on a spell, and what it costs a book. The effects
-- are the ones every spellbook of that element has always had.
Woven.INKS = {
	ember = {
		effects = { burn = 0.7 },
		cost = 0.97,
		of = { "Cinders", "the Pyre", "Embers" },
		say = "Sets foes burning",
	},
	frost = {
		effects = { chill = 1.1 },
		cost = 0.97,
		of = { "Rime", "Winter", "First Snow" },
		say = "Chills foes",
	},
	storm = {
		effects = { chain = 1 },
		cost = 0.88,
		of = { "Thunder", "Storms", "Static" },
		say = "Arcs to a second foe",
	},
	venom = {
		effects = { poison = 0.8 },
		cost = 0.95,
		of = { "Nettles", "the Fen", "Moss" },
		say = "Poisons foes",
	},
	radiance = {
		effects = { homing = 1.8 },
		cost = 0.94,
		of = { "Dawn", "Gilt", "Noon" },
		say = "Bends toward foes",
	},
	glass = {
		effects = { split = 1 },
		cost = 0.91,
		of = { "Glass", "Prisms", "Mirrors" },
		say = "Splinters where it hits",
	},
	wax = {
		effects = { knockback = 0.6 },
		cost = 1,
		of = { "Tallow", "Wax", "Old Candles" },
		say = "Leaves wax behind it",
	},
	tide = {
		effects = { knockback = 1.2 },
		cost = 1,
		of = { "Rain", "the Tide", "Brine" },
		say = "Soaks foes and shoves them",
	},
} :: { [string]: { effects: { [string]: number }, cost: number, of: { string }, say: string } }
Woven.INK_ORDER = { "ember", "frost", "storm", "venom", "radiance", "glass", "wax", "tide" }
local INK_COLORS = {
	ember = { "ffb070", "ff9a5a", "ffc47a", "f58a4a" },
	frost = { "a2e2e3", "9fcff0", "c0e8f5", "8fd0e8" },
	storm = { "b5b0f7", "c4b8ff", "a8a0f0", "d0c8ff" },
	venom = { "9fdb8a", "b0e090", "8ac878", "c0e8a0" },
	radiance = { "ffe5b5", "fff0c8", "ffd890", "f8e0a8" },
	glass = { "b4e8ed", "c8f0f5", "a8e0e8", "d8f5f8" },
	wax = { "e7d2a8", "f0dcb0", "d8c098", "e8d8b8" },
	tide = { "8fd0d8", "a0d8e0", "7fc0c8", "b0e0e8" },
}

local function weigh(rng: Rng.Rng, list: Weighted): string
	local pick = rng:weighted(list, function(entry)
		return entry[2]
	end)
	return (pick :: any)[1]
end

-- Rolling a line ------------------------------------------------------------

local ROLL: { [string]: (Rng.Rng) -> any } = {}

function ROLL.hand(rng): Hand
	local id = weigh(rng, Woven.HANDS)
	local n = 1
	if id == "pair" then
		n = 2
	elseif id == "fan" then
		n = rng:int(3, 6)
	elseif id == "ring" then
		n = rng:int(5, 9)
	elseif id == "halo" then
		n = rng:int(2, 5)
	elseif id ~= "palm" then
		n = rng:int(3, 5)
	end
	return {
		id = id,
		n = n,
		spread = rng:float(0.35, 1.1),
		width = rng:float(0.5, 1.1),
		radius = rng:float(2.4, 3.8),
		stagger = if rng:chance(0.4) then rng:float(0.04, 0.12) else 0,
		turn = if rng:chance(0.5) then rng:float(0.2, 0.9) else 0,
		wait = rng:float(0.35, 0.7),
	}
end

local SIZES = { spark = { 0.16, 0.32 }, blade = { 0.6, 1.15 }, orb = { 0.5, 0.85 }, beam = { 0.16, 0.4 }, strike = { 0.8, 1.4 } }
local SPEEDS = { spark = { 12, 21 }, blade = { 9, 14 }, orb = { 5, 9 }, beam = { 14, 14 }, strike = { 12, 12 } }

function ROLL.body(rng): Body
	local id = weigh(rng, Woven.BODIES)
	local size, speed = (SIZES :: any)[id], (SPEEDS :: any)[id]
	return {
		id = id,
		size = rng:float(size[1], size[2]),
		speed = rng:float(speed[1], speed[2]),
		steps = rng:int(1, 4),
	}
end

function ROLL.path(rng): Flight.Path
	local first = weigh(rng, Woven.PATHS)
	local ids = { first }
	if first ~= "straight" and rng:chance(0.4) then
		local second = weigh(rng, Woven.PATHS)
		if second ~= "straight" and second ~= first then
			table.insert(ids, second)
		end
	end
	return {
		ids = ids,
		amp = rng:float(0.6, 1.7),
		cycles = rng:float(0.8, 2.4),
		loopAt = rng:float(0.25, 0.5),
		stallAt = rng:float(0.3, 0.5),
		hops = rng:int(3, 5),
		side = if rng:chance(0.5) then 1 else -1,
		reach = rng:float(9.5, 15),
	}
end

function ROLL.ending(rng): Ending
	return { id = weigh(rng, Woven.ENDINGS), n = rng:int(2, 4), size = rng:float(0.9, 1.5) }
end

function ROLL.rhythm(rng): Rhythm
	return { id = weigh(rng, Woven.RHYTHMS), n = rng:int(2, 4), gap = rng:float(0.07, 0.13), pace = rng:next() }
end

function ROLL.ink(rng): Ink
	local id = rng:pick(Woven.INK_ORDER)
	local hue, sat, value = Color3.fromHex(rng:pick((INK_COLORS :: any)[id])):ToHSV()
	return { id = id, color = Color3.fromHSV((hue + rng:float(-0.03, 0.03)) % 1, sat, value) }
end

function ROLL.look(rng): Look
	return {
		core = rng:pick(Woven.CORES),
		moons = rng:pick({ 0, 0, 2, 3, 4 }),
		moonRadius = rng:float(1.3, 2.1),
		ring = rng:chance(0.4),
		spin = rng:float(-7, 7),
		trail = rng:pick(Woven.TRAILS),
		impact = rng:pick(Woven.IMPACTS),
		pulse = rng:float(0, 0.25),
	}
end

-- One line, from the number it grows from.
function Woven.roll(line: string, root: number): any
	return ROLL[line](Rng.new(root))
end

function Woven.rollAll(roots: { [string]: number }): Lines
	local lines: any = {}
	for _, line in Woven.ORDER do
		lines[line] = Woven.roll(line, roots[line])
	end
	return lines
end

-- What a line mostly is: two pages with the same id feel the same.
function Woven.idOf(line: string, value: any): string
	return if line == "path" then table.concat(value.ids, "+") else value.id
end

-- Seconds between casts: heavier bodies and more spells take longer.
local PACE = { spark = { 0.24, 0.5 }, blade = { 0.45, 0.8 }, orb = { 0.6, 1 }, beam = { 0.34, 0.62 }, strike = { 0.55, 0.9 } }
function Woven.cooldown(lines: Lines): number
	local pace = (PACE :: any)[lines.body.id]
	local rhythm = lines.rhythm
	local crowd = math.min(1.7, 1 + 0.13 * (lines.hand.n - 1))
	local flurry = if rhythm.id == "flurry" then 1 + 0.4 * (rhythm.n - 1) else 1
	return math.floor((pace[1] + (pace[2] - pace[1]) * rhythm.pace) * crowd * flurry * 100 + 0.5) / 100
end

-- Seconds one spell flies.
function Woven.life(lines: Lines): number
	return lines.path.reach / lines.body.speed * (if lines.body.id == "orb" then 1.15 else 1)
end

-- A cast's own share of a rhythm that is not even: how hard and how large
-- it is, and which way it leans.
Woven.GREAT_EVERY = 4
Woven.GREAT_DAMAGE = 2.5
Woven.GREAT_SIZE = 1.5
function Woven.beat(rhythm: Rhythm, casts: number): (number, number, number)
	if rhythm.id == "great" and casts % Woven.GREAT_EVERY == 0 then
		return Woven.GREAT_DAMAGE, Woven.GREAT_SIZE, 1
	end
	return 1, 1, if rhythm.id == "swing" and casts % 2 == 1 then -1 else 1
end

-- How a building rhythm speeds up: times the cooldown after `held` casts
-- in a row. It starts over after ten.
Woven.BUILD_CASTS = 10
function Woven.build(rhythm: Rhythm, held: number): number
	return if rhythm.id == "build" then math.max(0.55, 1.5 - 0.16 * (held % Woven.BUILD_CASTS)) else 1
end

-- Masteries count the twelve old spell patterns: a woven book counts as
-- the one it is most like.
function Woven.patternOf(lines: Lines): string
	local hand, body, path = lines.hand.id, lines.body.id, lines.path.ids
	if hand == "sky" then
		return "lightning"
	elseif body == "beam" then
		return "ray"
	elseif body == "strike" then
		return "eruption"
	end
	local around = hand == "ring" or hand == "halo" or hand == "surround"
	if body == "orb" and not around then
		return "lob"
	elseif body == "blade" and not around then
		return "lance"
	elseif lines.rhythm.id == "flurry" then
		return "burst"
	elseif table.find(path, "home") then
		return "boomerang"
	elseif hand == "ring" then
		return "ring"
	elseif around then
		return "spiral"
	elseif hand == "fan" then
		return "fan"
	elseif hand == "pair" or hand == "abreast" then
		return "twin"
	end
	return "bolt"
end

-- Names -----------------------------------------------------------------------

local FIRST = {
	straight = { "Plain", "Honest", "Steady", "True" },
	weave = { "Drunken", "Swaying", "Restless" },
	swerve = { "Sly", "Crooked", "Sidelong" },
	loop = { "Waltzing", "Giddy", "Curling" },
	stall = { "Hesitant", "Patient", "Brooding" },
	rush = { "Eager", "Hungry", "Headlong" },
	drift = { "Weary", "Drowsy", "Sinking" },
	home = { "Homesick", "Faithful", "Returning" },
	skip = { "Skipping", "Flickering", "Hiccuping" },
}
local NOUNS = {
	spark = {
		palm = "Wick",
		pair = "Twins",
		fan = "Scatter",
		abreast = "Procession",
		ring = "Sunwheel",
		halo = "Halo",
		surround = "Ambush",
		sky = "Shower",
	},
	blade = {
		palm = "Scythe",
		pair = "Shears",
		fan = "Plumage",
		abreast = "Harvest",
		ring = "Corona",
		halo = "Carousel",
		surround = "Jaws",
		sky = "Guillotine",
	},
	orb = {
		palm = "Lantern",
		pair = "Pendulums",
		fan = "Orchard",
		abreast = "Avalanche",
		ring = "Planets",
		halo = "Orrery",
		surround = "Vigil",
		sky = "Hailstones",
	},
	beam = {
		palm = "Gaze",
		pair = "Scissors",
		fan = "Prism",
		abreast = "Organ",
		ring = "Spokes",
		halo = "Lighthouse",
		surround = "Snare",
		sky = "Pillars",
	},
	strike = {
		palm = "Footfall",
		pair = "Hooves",
		fan = "Claw",
		abreast = "Furrows",
		ring = "Quake",
		halo = "Dance",
		surround = "Trap",
		sky = "Meteors",
	},
}

-- "Giddy Scatter of Old Candles". Each word belongs to a line, so laying a
-- page changes only the word it touches.
function Woven.title(lines: Lines, roots: { [string]: number }): string
	local first = Rng.derive("first", roots.path):pick((FIRST :: any)[lines.path.ids[1]])
	local of = Rng.derive("of", roots.ink):pick(Woven.INKS[lines.ink.id].of)
	return `{first} {(NOUNS :: any)[lines.body.id][lines.hand.id]} of {of}`
end

local PATH_WORDS = {
	straight = "straight ahead",
	weave = "weaves side to side",
	swerve = "swings out and back in",
	loop = "loops the loop",
	stall = "stops, then darts",
	rush = "gathers speed",
	drift = "slows to a crawl",
	home = "turns back to you",
	skip = "blinks ahead in hops",
}

local function upper(text: string): string
	return string.upper(string.sub(text, 1, 1)) .. string.sub(text, 2)
end

-- A line in a few words, for the pages and the shelf.
function Woven.say(line: string, value: any): string
	local id, n = value.id, value.n
	if line == "hand" then
		return if id == "palm"
			then "From your palm"
			elseif id == "pair" then "Two, side by side"
			elseif id == "fan" then `A fan of {n}`
			elseif id == "abreast" then `A row of {n}`
			elseif id == "ring" then `A ring of {n} around you`
			elseif id == "halo" then `{n} circle you, then fly`
			elseif id == "surround" then `{n} close in on your aim`
			else `{n} fall from above`
	elseif line == "body" then
		return if id == "spark"
			then "Sparks: quick and small"
			elseif id == "blade" then "Blades: wide, cut through all"
			elseif id == "orb" then "Orbs: slow, grind what they touch"
			elseif id == "beam" then "Beams: the whole path at once"
			else `Eruptions: {value.steps + 1} along the path`
	elseif line == "path" then
		local words = {}
		for _, p in value.ids do
			table.insert(words, (PATH_WORDS :: any)[p])
		end
		return upper(table.concat(words, ", "))
	elseif line == "ending" then
		return if id == "none"
			then "Simply hits, a little harder"
			elseif id == "burst" then "Bursts"
			elseif id == "split" then `Splits in {n}`
			elseif id == "mine" then "Stays as a mine"
			elseif id == "hop" then `Leaps to {n - 1} more`
			elseif id == "pool" then "Leaves a burning pool"
			elseif id == "bloom" then "Blooms into a small ring"
			else "Drags foes together"
	elseif line == "rhythm" then
		return if id == "steady"
			then "Even casting"
			elseif id == "flurry" then `Quick bursts of {n}`
			elseif id == "build" then "Speeds up while you cast"
			elseif id == "great" then "Every fourth cast is huge"
			else "Mirrors left and right"
	end
	return `{upper(id)}: {string.lower(Woven.INKS[id].say)}`
end

local BODY_ONE = {
	spark = "spark",
	blade = "blade of light",
	orb = "heavy orb",
	beam = "beam",
	strike = "line of eruptions",
}
local BODY_MANY = {
	spark = "sparks",
	blade = "blades of light",
	orb = "heavy orbs",
	beam = "beams",
	strike = "lines of eruptions",
}
local PATH_VERBS = {
	weave = { "weaves", "weave" },
	swerve = { "swings wide", "swing wide" },
	loop = { "loops the loop", "loop the loop" },
	stall = { "stops, then darts", "stop, then dart" },
	rush = { "gathers speed", "gather speed" },
	drift = { "slows to a crawl", "slow to a crawl" },
	home = { "turns back to you", "turn back to you" },
	skip = { "blinks ahead in hops", "blink ahead in hops" },
}
-- Falling spells land along the path instead of flying it.
local FALL_VERBS = {
	weave = { "", "land in a wave" },
	swerve = { "", "land in a curve" },
	loop = { "", "land in a loop" },
	stall = { "", "land in two heaps" },
	rush = { "", "land wider and wider" },
	drift = { "", "land closer and closer" },
	home = { "", "walk out and back" },
	skip = { "", "land in clusters" },
}
local ENDING_VERBS = {
	burst = { "bursts", "burst" },
	split = { "splits apart", "split apart" },
	mine = { "stays as a mine", "stay as mines" },
	hop = { "leaps on to more foes", "leap on to more foes" },
	pool = { "leaves a burning pool", "leave burning pools" },
	bloom = { "blooms into a ring", "bloom into rings" },
	pull = { "drags foes together", "drag foes together" },
}

-- The whole book in two or three short sentences, for its card.
function Woven.describe(lines: Lines): string
	local hand, body = lines.hand, lines.body
	local n = hand.n
	local falling = hand.id == "sky"
	local one = n == 1
	local thing = if falling and body.id == "strike"
		then "eruptions"
		elseif one then (BODY_ONE :: any)[body.id]
		else (BODY_MANY :: any)[body.id]
	local opening = if hand.id == "palm"
		then `{if body.id == "orb" or string.sub(thing, 1, 1) ~= "e" then "A" else "An"} {thing}`
		elseif hand.id == "pair" then `Two {thing} side by side`
		elseif hand.id == "fan" then `A fan of {n} {thing}`
		elseif hand.id == "abreast" then `A row of {n} {thing}`
		elseif hand.id == "ring" then `A ring of {n} {thing} around you`
		elseif hand.id == "halo" then `{n} {thing} circle you, then fly`
		elseif hand.id == "surround" then `{n} {thing} close in on your aim`
		else `{n} {thing} fall where you aim`
	-- "A fan of 4 sparks that weave": the spells do it, not the fan.
	local which = if one then 1 else 2
	local verbs = {}
	for _, id in lines.path.ids do
		local v = (if falling then FALL_VERBS else PATH_VERBS :: any)[id]
		if v then
			table.insert(verbs, v[which])
		end
	end
	local finish = (ENDING_VERBS :: any)[lines.ending.id]
	if finish then
		table.insert(verbs, finish[which])
	end
	local first
	if #verbs == 0 then
		first = opening
	else
		local list = if #verbs == 1
			then verbs[1]
			else `{table.concat(verbs, ", ", 1, #verbs - 1)} and {verbs[#verbs]}`
		if hand.id == "halo" or hand.id == "surround" or falling then
			first = `{opening}. They {list}`
		else
			first = `{opening} that {list}`
		end
	end
	local rhythm = lines.rhythm.id
	local tempo = if rhythm == "steady"
		then ""
		elseif rhythm == "flurry" then ` In quick bursts of {lines.rhythm.n}.`
		elseif rhythm == "build" then " Faster the longer you cast."
		elseif rhythm == "great" then " Every fourth cast is huge."
		else " Each cast mirrors the last."
	return `{first}.{tempo} {Woven.INKS[lines.ink.id].say}.`
end

return Woven
