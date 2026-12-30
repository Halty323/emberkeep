--!strict
-- Foe numbers from scripts/enemy.gd and scripts/foes/*.gd: health, speed
-- (metres a second), radius (metres) and colour. The server converts metres
-- to studs with Config.STUDS_PER_METRE.
--
-- shape: how the gelatin body is drawn (ball, block, tall, flat).
-- inert: part of a fight's scenery (a post, a dropped lantern, an ember);
--        it never holds the room shut and goes when the fight ends.

export type FoeKind = {
	health: number,
	speed: number,
	radius: number,
	color: Color3,
	contact: boolean,
	coins: number, -- average coins it drops
	shape: string,
	boss: boolean?,
	flying: boolean?,
	inert: boolean?,
	mark: boolean?, -- scenery that is there to be struck: spells can aim at it
	ghost: boolean?, -- drifts through pillars and furniture
	noElite: boolean?,
	champion: boolean?, -- stands in for a whole fight (Shared/Waking)
	height: number?, -- metres, when it is not its diameter
}

local function hex(v: string): Color3
	return Color3.fromHex(v)
end

local function kind(health: number, speed: number, radius: number, color: string, extra: { [string]: any }?): FoeKind
	local k: any = {
		health = health,
		speed = speed,
		radius = radius,
		color = hex(color),
		contact = true,
		coins = 0.3,
		shape = "ball",
	}
	if extra then
		for key, value in extra do
			k[key] = value
		end
	end
	return k :: FoeKind
end

local Foes = {
	-- The five kinds every floor shares, and the splitter's wisps.
	mote = kind(15, 2.0, 0.37, "bf8173"),
	spitter = kind(19, 1.25, 0.4, "9caaa1", { coins = 0.4 }),
	charger = kind(25, 1.5, 0.44, "c68e65", { coins = 0.4 }),
	splitter = kind(27, 1.65, 0.5, "9f8eb2", { coins = 0.4 }),
	brute = kind(48, 1.15, 0.62, "968b78", { coins = 0.6, shape = "block" }),
	wisp = kind(9, 3.3, 0.26, "d1b6d6", { coins = 0.1, noElite = true }),
	-- The Waking Cellar
	snuffer = kind(10, 3.0, 0.3, "cfc7b0", { flying = true }),
	drip = kind(14, 2.2, 0.38, "d9c9a0"),
	shackled = kind(70, 1.0, 0.7, "8a8172", { coins = 1.5, shape = "block", height = 2.3 * 0.7 }),
	-- The Drowned Cistern
	lurker = kind(24, 2.6, 0.4, "5f8f8a", { shape = "flat" }),
	bailer = kind(22, 1.2, 0.45, "7a8f96", { shape = "tall" }),
	-- The Mosslit Halls
	sporecap = kind(30, 1.0, 0.5, "b9a98a", { shape = "tall", coins = 0.4 }),
	rootling = kind(22, 0, 0.42, "6f8a4e", { shape = "tall", noElite = true }),
	lichen = kind(36, 1.6, 0.5, "7f9a83", { shape = "flat", coins = 0.4 }),
	-- The Candle Crypt
	mourner = kind(28, 1.35, 0.42, "c9c0d8", { shape = "tall", ghost = true, contact = false }),
	tallow = kind(58, 1.0, 0.62, "d8c39a", { shape = "block", coins = 0.6 }),
	lampwright = kind(34, 1.5, 0.45, "c9a46a", { shape = "tall", coins = 0.5 }),
	-- The Frostbound Archive
	pages = kind(6, 3.0, 0.22, "e8e4d8", { shape = "flat", flying = true, coins = 0.1, noElite = true }),
	scrivener = kind(30, 1.3, 0.45, "6b6f88", { shape = "tall", coins = 0.4 }),
	prism = kind(40, 1.2, 0.5, "bfe6ff", { shape = "tall", coins = 0.5 }),
	-- The Ashen Kiln
	clinker = kind(44, 1.25, 0.5, "6a5a50", { shape = "block", coins = 0.5 }),
	bellows = kind(34, 1.1, 0.5, "8a6a4a", { shape = "block", coins = 0.4 }),
	cinderling = kind(18, 2.6, 0.34, "f08a4b", { coins = 0.2 }),
	-- The Clockwork Belfry
	cog = kind(26, 1.0, 0.4, "b08a4a", { shape = "flat", coins = 0.3 }),
	chime = kind(30, 0.8, 0.48, "c9a860", { shape = "tall", coins = 0.4 }),
	-- Scenery of a fight
	shackle_post = kind(30, 0, 0.35, "6b5a46", { contact = false, inert = true, mark = true, coins = 0, shape = "tall", height = 2.6 }),
	dropped_lantern = kind(1, 0, 0.3, "f7bb6d", { contact = false, inert = true, coins = 0 }),
	ember = kind(1, 0, 0.25, "ff9a4a", { contact = false, inert = true, coins = 0 }),
	-- The Training Yard: they never strike back, and stand up again.
	dummy = kind(400, 0, 0.55, "c9a96a", { contact = false, coins = 0, shape = "tall", height = 2.4, noElite = true }),
	dummy_walker = kind(400, 1.1, 0.5, "b89a5a", { contact = false, coins = 0, shape = "tall", height = 2.2, noElite = true }),
	dummy_marked = kind(400, 0, 0.55, "a8b8c8", { contact = false, coins = 0, shape = "tall", height = 2.4, noElite = true }),
	-- The Hollow Crown (Shared/Raids): each wing's small foe has its boss's
	-- trick. A pair that must be worn down together; a singer that only
	-- light can hurt; a courtier whose ward only two climbers' elements break.
	dawnling = kind(110, 1.5, 0.5, "f0c070", { coins = 0.6, noElite = true, shape = "tall", height = 1.9 }),
	duskling = kind(110, 1.4, 0.5, "8a7ad0", { coins = 0.6, noElite = true, shape = "tall", height = 1.9 }),
	chorister = kind(100, 1.1, 0.45, "b8b0d8", { coins = 0.5, noElite = true, shape = "tall", height = 2.1, ghost = true }),
	courtier = kind(110, 1.35, 0.5, "d8d0c0", { coins = 0.7, noElite = true, shape = "tall", height = 2.2 }),
	-- The champions that wake in the tower (Shared/Waking), and what they
	-- bring to a fight. One stands in for a whole room.
	grand_mimic = kind(180, 1.5, 0.85, "8a5f30", { coins = 5, shape = "block", height = 1.7, noElite = true, champion = true }),
	kegmaster = kind(180, 1.1, 0.75, "a5673a", { coins = 3, shape = "block", height = 2.1, noElite = true, champion = true }),
	lamp_thief = kind(155, 1.9, 0.6, "6a5638", { coins = 3, shape = "tall", height = 2.3, noElite = true, champion = true }),
	swarm_mother = kind(190, 1.0, 0.8, "8f7fb8", { coins = 3, noElite = true, champion = true }),
	duelist = kind(170, 1.9, 0.5, "b8483c", { coins = 3, shape = "tall", height = 2.3, noElite = true, champion = true, contact = false }),
	bellringer = kind(170, 0.8, 0.65, "b59a52", { coins = 3, shape = "tall", height = 2.5, noElite = true, champion = true }),
	keg = kind(16, 0, 0.42, "9a6a3a", { contact = false, inert = true, mark = true, coins = 0, height = 0.9 }),
	brood = kind(7, 3.1, 0.22, "b7a6d8", { coins = 0, flying = true, noElite = true }),
	-- The ordinary foes that wake in the tower, and join its crowd.
	doorkeeper = kind(46, 1.05, 0.55, "8f7a62", { coins = 0.8, shape = "block", height = 2.1 }),
	pilferer = kind(20, 2.5, 0.36, "7d8a5a", { coins = 0.4, noElite = true }),
	mender = kind(26, 1.35, 0.42, "d8a6b0", { coins = 0.5, shape = "tall", height = 1.7, contact = false }),
	kegling = kind(13, 1.7, 0.42, "a5673a", { coins = 0.3, noElite = true, contact = false }),
	sighter = kind(25, 1.1, 0.42, "b8564a", { coins = 0.5, shape = "tall", height = 2.0 }),
	mimic = kind(46, 2.2, 0.55, "8a5f30", { coins = 0, shape = "block", height = 1.2, noElite = true }),
	angler = kind(44, 1.5, 0.62, "3f6f78", { coins = 0.7, shape = "flat", noElite = true }),
	tocker = kind(38, 2.9, 0.42, "c9b27a", { coins = 0.5, shape = "tall", height = 1.8 }),
	shade = kind(66, 2.1, 0.42, "6f66a8", { coins = 1, shape = "tall", height = 2.0, noElite = true, contact = false }),
	sunspot = kind(34, 0, 0.5, "ff9a3a", { coins = 0.5, shape = "flat", noElite = true, contact = false }),
	lure = kind(1, 0, 0.24, "ffe08a", { contact = false, inert = true, mark = true, coins = 0 }),
	-- A Mosskeeper that remembers grows hearts that are not its own.
	false_heart = kind(16, 0, 0.45, "d07a8a", { contact = false, inert = true, mark = true, coins = 0 }),
	-- Summoned by bosses
	effigy = kind(34, 2.4, 0.38, "e8d8b8", { contact = false, coins = 0, shape = "tall", noElite = true }),
	bulb = kind(70, 0, 0.55, "9bc46a", { coins = 0, noElite = true }),
	-- The eight bosses
	warden = kind(260, 1.0, 1.0, "c4a27a", { coins = 0, boss = true, shape = "block", height = 2.4 }),
	sluice = kind(280, 1.7, 0.95, "4f7f86", { coins = 0, boss = true, shape = "flat", height = 1.4 }),
	mosskeeper = kind(300, 0, 1.1, "6f9a5a", { coins = 0, boss = true, height = 2.0 }),
	chandler = kind(300, 1.3, 0.8, "d9c49a", { coins = 0, boss = true, shape = "tall", height = 3.0 }),
	archivist = kind(290, 1.2, 0.8, "a8c0d8", { coins = 0, boss = true, shape = "tall", height = 2.8 }),
	kilnmother = kind(320, 0, 1.3, "6a4a3a", { coins = 0, boss = true, shape = "block", height = 3.2 }),
	hourkeeper = kind(300, 0, 1.1, "c9a860", { coins = 0, boss = true, shape = "tall", height = 2.6 }),
	last_light = kind(300, 2.2, 0.8, "4a3a6e", { coins = 0, boss = true, height = 2.2 }),
	-- The bosses of the floors' second versions, and what they bring
	collector = kind(290, 1.1, 0.9, "8a7a9c", { coins = 0, boss = true, shape = "block", height = 2.7 }),
	diver = kind(290, 0.95, 0.95, "b8923e", { coins = 0, boss = true, shape = "tall", height = 2.8 }),
	coupling = kind(40, 0, 0.42, "d8a24a", { contact = false, inert = true, mark = true, coins = 0, shape = "tall", height = 1.6 }),
	stag = kind(310, 1.6, 0.95, "7a6a60", { coins = 0, boss = true, height = 1.9 }),
	gravedigger = kind(290, 1.2, 0.8, "6e7088", { coins = 0, boss = true, shape = "tall", height = 2.9 }),
	grave = kind(20, 0, 0.8, "3a332c", { contact = false, inert = true, mark = true, coins = 0, shape = "flat", height = 0.5 }),
	misprint = kind(290, 1.15, 0.85, "5a4a72", { coins = 0, boss = true, shape = "tall", height = 2.7 }),
	glassblower = kind(290, 1.2, 0.85, "c98a78", { coins = 0, boss = true, shape = "tall", height = 2.7 }),
	bubble = kind(9, 1.5, 0.75, "ffd8c4", { contact = false, coins = 0, noElite = true, height = 1.5 }),
	reflection = kind(12, 0, 0.85, "e8c8bc", { contact = false, coins = 0, noElite = true, shape = "tall", height = 2.7 }),
	cuckoo = kind(290, 1.4, 0.9, "5f8f98", { coins = 0, boss = true, height = 2.0 }),
	wall_clock = kind(1, 0, 0.9, "8a6a42", { contact = false, inert = true, coins = 0, shape = "tall", height = 2.8 }),
	first_keeper = kind(320, 2.1, 0.75, "8a5a48", { coins = 0, boss = true, shape = "tall", height = 2.6, contact = false }),
	-- The Keepers' Theatre
	marionette = kind(30, 2.0, 0.42, "d8a87a", { shape = "tall", height = 1.9, coins = 0.5 }),
	prompter = kind(28, 1.35, 0.45, "7a4a5a", { shape = "tall", height = 1.8, coins = 0.6, contact = false }),
	stagehand = kind(44, 1.15, 0.55, "5a5a62", { shape = "block", height = 2.0, coins = 0.7 }),
	understudy = kind(320, 1.5, 0.85, "c9b8d0", { coins = 0, boss = true, shape = "tall", height = 2.7 }),
	-- The Observatory
	star_moth = kind(13, 2.4, 0.32, "b8c8ff", { flying = true, coins = 0.25 }),
	lensman = kind(32, 1.3, 0.45, "c9a860", { shape = "tall", height = 2.0, coins = 0.6, contact = false }),
	lens = kind(13, 0, 0.3, "7d5c22", { contact = false, inert = true, mark = true, coins = 0, shape = "tall", height = 1.7 }),
	orrery = kind(38, 1.15, 0.55, "ffd27a", { coins = 0.7, noElite = true }),
	astronomer = kind(320, 1.3, 0.8, "5a6aa8", { coins = 0, boss = true, shape = "tall", height = 2.9 }),
	star_point = kind(13, 0, 0.36, "dfe8ff", { contact = false, inert = true, mark = true, coins = 0, height = 0.9 }),
	-- The raid's bosses: a whole party's work (healthFor counts the party)
	dawn = kind(560, 1.5, 0.95, "f0b060", { coins = 0, boss = true, shape = "block", height = 2.8 }),
	dusk = kind(560, 1.1, 0.85, "7a68c8", { coins = 0, boss = true, shape = "tall", height = 3.0 }),
	choir = kind(900, 0, 1.2, "a8a0d0", { coins = 0, boss = true, shape = "tall", height = 3.4, contact = false }),
	hollow_crown = kind(1100, 1.0, 1.0, "e8dcc0", { coins = 0, boss = true, shape = "tall", height = 3.2 }),
} :: { [string]: FoeKind }

-- The five kinds every floor shares; a floor's own foes are what make it.
Foes.CLASSICS = { "mote", "spitter", "charger", "splitter", "brute" } :: any
-- Foes of floors already climbed this run come back, rarer, one at a time.
Foes.EARLIER_WEIGHT = 0.3 :: any
Foes.ELITE_CHANCE = { 0.0, 0.2, 0.3, 0.36, 0.42 } :: any
Foes.ELITES = { "gilded", "twinned", "volatile", "warded" } :: any
Foes.ELITE_COLOR = {
	gilded = hex("ffd36b"),
	twinned = hex("c9a4ff"),
	volatile = hex("ff8a6a"),
	warded = hex("a3dacf"),
	-- These wait to be woken (Shared/Waking).
	mirrored = hex("d5e6f2"),
	tethered = hex("e8a94a"),
	leeching = hex("d9596a"),
	blinking = hex("7fe0c8"),
	stormbound = hex("a99cff"),
	haunted = hex("dfe6cf"),
} :: any
-- Combinations make players stronger; the upper floors answer.
Foes.TOUGHNESS = { 1.0, 1.0, 1.1, 1.2, 1.3 } :: any

return Foes
