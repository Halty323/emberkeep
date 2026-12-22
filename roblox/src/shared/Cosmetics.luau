--!strict
-- The cosmetic catalog. Everything a player owns between climbs is
-- cosmetic: power only comes from the Ember Tree and from what a climb
-- finds. Every cosmetic is built in code from parts, particles and beams
-- (shared/LookKit draws them), so none needs an uploaded asset.
--
-- Each entry carries its build recipe in `look`:
--   skin      accent, trail (long, sparkle, ribbon, smoke), impact (stars,
--             ring, petals, shards, flare). A skin never changes a spell's
--             core colour, which tells its element.
--   lantern   frame, glass, flame, shape (round, box, tall, orb, star, moon,
--             cage, hive, crown, keep)
--   familiar  body, glow, shape (wisp, moth, bird, pup, beetle, owl, golem,
--             cat, fox, bat, bee, jelly, drake)
--   trail     a, b (start and end colours), width, sparks
--   finisher  color, style (sparks, ash, bloom, star, nova, bell, shatter,
--             wisps, runes, wave)
--   nameplate text, edge, glow
--   title     color
--
-- What Robux can pay for (the Glimmer shop, a season's premium pass, Hearth
-- Keeper, the Founder's Pack) is in PaidLooks.
--
-- Where it comes from is `source`: the Ember Calendar, the Journey, the
-- welcome-back gift, a level (every 10 levels), the Ember shop, the
-- Wandering Pedlar, the Valor shop, which takes Marks (some of its shelf
-- only from those who have cleared a raid), a season's Lantern Pass, a
-- holiday's shop, or the top of a leaderboard. Free rewards that
-- land on something already owned turn into Embers. Nothing random is ever
-- sold.

export type Cosmetic = {
	id: string,
	name: string,
	slot: string,
	rarity: string,
	source: string,
	line: string,
	look: { [string]: any },
	price: number?, -- Embers, for the shop and the Pedlar
	level: number?, -- for level rewards
	marks: number?, -- Marks, for the Valor shop
	glimmers: number?, -- Glimmers, for the Glimmer shop
	from: string?, -- the season or holiday it belongs to
	at: string?, -- where on the Lantern Pass
	raid: string?, -- the raid difficulty to clear before it can be bought
}

local PaidLooks = require(script.Parent.PaidLooks)
local Raids = require(script.Parent.Raids)

local Cosmetics = {}

Cosmetics.SLOTS = {
	skin = "Spell skin",
	lantern = "Lantern",
	familiar = "Familiar",
	trail = "Dash trail",
	finisher = "Finisher",
	title = "Title",
	nameplate = "Nameplate",
	banner = "Banner",
	emote = "Emote",
}

-- The slots the wardrobe fills today, in the order it lists them.
Cosmetics.WEARABLE = { "skin", "lantern", "familiar", "trail", "finisher", "nameplate", "title" }

Cosmetics.RARITIES = { "common", "rare", "epic", "legendary" }
Cosmetics.RARITY_COLOR = {
	common = Color3.fromHex("c4bda7"),
	rare = Color3.fromHex("8ec5ff"),
	epic = Color3.fromHex("cdb6ef"),
	legendary = Color3.fromHex("ffcf6e"),
}

-- What a duplicate from a free reward turns into.
Cosmetics.DUPLICATE_EMBERS = { common = 40, rare = 100, epic = 200, legendary = 400 }

-- Ember prices by rarity (the shop's; the Pedlar takes a quarter off what
-- the shop also sells).
Cosmetics.PRICE = { common = 300, rare = 900, epic = 2400, legendary = 5000 }

-- Glimmer prices by rarity.
Cosmetics.GLIMMERS = { rare = 120, epic = 240, legendary = 480 }

local function item(id: string, name: string, slot: string, rarity: string, source: string, line: string, look: { [string]: any }): Cosmetic
	local c: Cosmetic = { id = id, name = name, slot = slot, rarity = rarity, source = source, line = line, look = look }
	if source == "shop" or source == "pedlar" then
		c.price = Cosmetics.PRICE[rarity]
	end
	return c
end

local function atLevel(level: number, c: Cosmetic): Cosmetic
	c.level = level
	return c
end

local function forMarks(marks: number, c: Cosmetic): Cosmetic
	c.marks = marks
	return c
end

local function forRaiders(difficulty: string, c: Cosmetic): Cosmetic
	c.raid = difficulty
	return c
end

local function fromSeason(season: string, at: string, c: Cosmetic): Cosmetic
	c.from = season
	c.at = at
	return c
end

local function onHoliday(holiday: string, c: Cosmetic): Cosmetic
	c.from = holiday
	return c
end

Cosmetics.list = {
	-- The Ember Calendar, first cycle.
	item("trail_cinder", "Cinder Trail", "trail", "rare", "calendar", "Your dash leaves a line of falling cinders.", {
		a = "ffb14e",
		b = "7a2e24",
		width = 1.6,
		sparks = true,
	}),
	item("title_hearthbound", "Hearthbound", "title", "rare", "calendar", "For two weeks of coming home.", { color = "ffcf9a" }),
	item("familiar_wisp", "Ember Wisp", "familiar", "epic", "calendar", "A small flame that bobs at your shoulder.", {
		body = "ff9a4a",
		glow = "ffd27a",
		shape = "wisp",
	}),
	item(
		"lantern_first",
		"First Flame Lantern",
		"lantern",
		"legendary",
		"calendar",
		"A brass lantern holding the first flame you kept.",
		{ frame = "b8863b", glass = "ffe3a8", flame = "ffb14e", shape = "round" }
	),
	-- Later cycles rotate these into the same days.
	item("trail_rime", "Rime Trail", "trail", "rare", "calendar", "Your dash leaves frost on the stone.", {
		a = "d8f4ff",
		b = "6fb7e0",
		width = 1.6,
		sparks = false,
	}),
	item("title_faithful", "The Faithful", "title", "rare", "calendar", "For coming back, again and again.", { color = "f1cc8a" }),
	item("familiar_moth", "Wax Moth", "familiar", "epic", "calendar", "A soft white moth that circles your light.", {
		body = "efe6cf",
		glow = "fff4d6",
		shape = "moth",
	}),
	item(
		"lantern_tide",
		"Tidewater Lantern",
		"lantern",
		"legendary",
		"calendar",
		"Green glass, and a flame that sways like water.",
		{ frame = "3d6b66", glass = "8fd8c8", flame = "7fe0d0", shape = "tall" }
	),
	item("trail_static", "Static Trail", "trail", "rare", "calendar", "Your dash crackles and sparks.", {
		a = "fff27a",
		b = "8ec5ff",
		width = 1.2,
		sparks = true,
	}),
	item("title_unbroken", "Unbroken", "title", "rare", "calendar", "Twelve weeks, and the flame never went out.", { color = "ffd27a" }),
	item("familiar_finch", "Glass Finch", "familiar", "epic", "calendar", "A little bird of coloured glass.", {
		body = "9fd3ff",
		glow = "cdb6ef",
		shape = "bird",
	}),
	item(
		"lantern_dawn",
		"Dawn Lantern",
		"lantern",
		"legendary",
		"calendar",
		"It burns the colour of first light.",
		{ frame = "d8b37a", glass = "ffd9c2", flame = "ff9f8a", shape = "orb" }
	),
	-- The Journey's reward.
	item(
		"lantern_journey",
		"Wayfarer's Lantern",
		"lantern",
		"rare",
		"journey",
		"A plain tin lantern that has seen every first step.",
		{ frame = "8f8a80", glass = "f4e2b8", flame = "ffc27a", shape = "box" }
	),
	item("title_wayfinder", "Wayfinder", "title", "rare", "journey", "For finishing the Journey.", { color = "b7ddc0" }),
	-- The welcome-back gift.
	item("title_returned", "Returned", "title", "common", "welcome", "For finding the way back to the Hearth.", { color = "e8dcc0" }),

	-- Every 10 levels, something larger.
	atLevel(
		10,
		item("skin_kindled", "Kindled", "skin", "rare", "level", "Your spells trail sparks and land in a flare.", {
			accent = "ffb14e",
			trail = "sparkle",
			impact = "flare",
		})
	),
	atLevel(
		20,
		item("familiar_cinderpup", "Cinder Pup", "familiar", "epic", "level", "A small hound of coals that trots at your heel.", {
			body = "7a3a24",
			glow = "ff8a3a",
			shape = "pup",
		})
	),
	atLevel(
		30,
		item(
			"lantern_frostbound",
			"Frostbound Lantern",
			"lantern",
			"epic",
			"level",
			"Iron cold to the touch, with a blue flame inside.",
			{ frame = "5a6f80", glass = "cfeeff", flame = "8ec5ff", shape = "tall" }
		)
	),
	atLevel(
		40,
		item("finisher_bell", "Bell Toll", "finisher", "epic", "level", "Foes you defeat ring out like the tower's bell.", {
			color = "ffd27a",
			style = "bell",
		})
	),
	atLevel(
		50,
		item("familiar_hearthcat", "Hearth Cat", "familiar", "epic", "level", "It has slept by every fire in the keep.", {
			body = "4a3a30",
			glow = "ffcf6e",
			shape = "cat",
		})
	),
	atLevel(
		60,
		item("skin_oathfire", "Oathfire", "skin", "epic", "level", "Ribbons of red flame, and impacts that split like glass.", {
			accent = "ff6a3a",
			trail = "ribbon",
			impact = "shards",
		})
	),
	atLevel(
		70,
		item("trail_ashwalker", "Ashwalker Trail", "trail", "epic", "level", "Grey ash, and embers still glowing in it.", {
			a = "b5aca0",
			b = "ff7a2a",
			width = 2,
			sparks = true,
		})
	),
	atLevel(
		80,
		item("familiar_towerling", "Towerling", "familiar", "legendary", "level", "A little tower of stone that walks with you.", {
			body = "6f6a62",
			glow = "ffb14e",
			shape = "golem",
		})
	),
	atLevel(
		90,
		item("nameplate_undimmed", "Undimmed", "nameplate", "legendary", "level", "A nameplate that never stops glowing.", {
			text = "fff4d6",
			edge = "ffcf6e",
			glow = "ffb14e",
		})
	),
	atLevel(
		100,
		item(
			"lantern_rekindled",
			"Rekindled Lantern",
			"lantern",
			"legendary",
			"level",
			"White gold, and the flame of a hundred climbs.",
			{ frame = "f1e2b8", glass = "fffaf0", flame = "ffffff", shape = "orb" }
		)
	),

	-- The Ember shop: six of these each day.
	item("nameplate_brass", "Brass Plate", "nameplate", "common", "shop", "Plain brass, polished bright.", {
		text = "ffe1b0",
		edge = "b8863b",
	}),
	item("nameplate_moss", "Mossy Plate", "nameplate", "common", "shop", "Green with the cellar's moss.", {
		text = "d7f0c8",
		edge = "6f9a5a",
	}),
	item("nameplate_frost", "Rimed Plate", "nameplate", "rare", "shop", "Frost creeps along its edge.", {
		text = "e6f7ff",
		edge = "8ec5ff",
		glow = "8ec5ff",
	}),
	item("nameplate_ember", "Ember Plate", "nameplate", "rare", "shop", "Its letters smoulder.", {
		text = "ffd27a",
		edge = "ff7a2a",
		glow = "ff7a2a",
	}),
	item("trail_moss", "Moss Trail", "trail", "common", "shop", "A soft green smear on the stone.", {
		a = "9bc46a",
		b = "3a5a2e",
		width = 1.4,
		sparks = false,
	}),
	item("trail_petal", "Petal Trail", "trail", "rare", "shop", "Pink petals, scattered as you go.", {
		a = "ffb7c8",
		b = "cf6f8f",
		width = 1.4,
		sparks = true,
	}),
	item("trail_ink", "Ink Trail", "trail", "rare", "shop", "A stroke of the Archivist's ink.", {
		a = "4a4870",
		b = "0f0e1a",
		width = 2,
		sparks = false,
	}),
	item("finisher_sparks", "Spark Shower", "finisher", "common", "shop", "Foes you defeat go up in sparks.", {
		color = "ffcf7a",
		style = "sparks",
	}),
	item("finisher_ash", "Ash Fall", "finisher", "rare", "shop", "Foes you defeat fall to ash where they stood.", {
		color = "b5aca0",
		style = "ash",
	}),
	item("finisher_bloom", "Moss Bloom", "finisher", "rare", "shop", "Flowers open where your foes fall.", {
		color = "9bc46a",
		style = "bloom",
	}),
	item("skin_tallow", "Tallow", "skin", "common", "shop", "Soft candle smoke behind every spell.", {
		accent = "f4e2b8",
		trail = "smoke",
		impact = "ring",
	}),
	item("skin_verdigris", "Verdigris", "skin", "rare", "shop", "Green copper ribbons and a ringing impact.", {
		accent = "5fbf9f",
		trail = "ribbon",
		impact = "ring",
	}),
	item("skin_moonlit", "Moonlit", "skin", "epic", "shop", "Long silver tails and a spray of stars.", {
		accent = "dfe8ff",
		trail = "long",
		impact = "stars",
	}),
	item("lantern_tin", "Tin Lantern", "lantern", "common", "shop", "Dented, honest, and warm.", {
		frame = "9a958c",
		glass = "f4e2b8",
		flame = "ffc27a",
		shape = "box",
	}),
	item("lantern_copper", "Copper Lantern", "lantern", "rare", "shop", "Green at the seams, bright inside.", {
		frame = "b06a3a",
		glass = "ffd9a0",
		flame = "ff9a4a",
		shape = "round",
	}),
	item("familiar_beetle", "Lamp Beetle", "familiar", "rare", "shop", "A beetle with a glowing back.", {
		body = "3a3226",
		glow = "c8f07a",
		shape = "beetle",
	}),
	item("title_curator", "Curator", "title", "rare", "shop", "For keeping a fine Satchel.", { color = "cdb6ef" }),

	-- The Wandering Pedlar brings these, and nobody else does.
	item("familiar_owl", "Lamp Owl", "familiar", "epic", "pedlar", "It watches the dark so you do not have to.", {
		body = "8a7356",
		glow = "ffe1b0",
		shape = "owl",
	}),
	item(
		"lantern_pedlar",
		"Pedlar's Lantern",
		"lantern",
		"epic",
		"pedlar",
		"Hung with charms from a hundred towers.",
		{ frame = "6a4a8a", glass = "e8d0ff", flame = "cdb6ef", shape = "round" }
	),
	item("trail_comet", "Comet Trail", "trail", "epic", "pedlar", "A blue-white tail, like a falling star.", {
		a = "ffffff",
		b = "6f8fff",
		width = 2.4,
		sparks = true,
	}),
	item("skin_starlit", "Starlit", "skin", "legendary", "pedlar", "Your spells carry the night sky with them.", {
		accent = "b8c8ff",
		trail = "sparkle",
		impact = "stars",
	}),
	item("finisher_nova", "Nova", "finisher", "legendary", "pedlar", "A small star bursts where each foe you defeat stood.", {
		color = "fff4d6",
		style = "nova",
	}),
	item("nameplate_gilded", "Gilded Plate", "nameplate", "epic", "pedlar", "Gold leaf, a little worn.", {
		text = "fff0c8",
		edge = "ffcf6e",
		glow = "ffcf6e",
	}),
	item("title_wanderer", "Wanderer", "title", "rare", "pedlar", "For buying from someone who never stays.", { color = "e0c8a0" }),

	-- The Valor shop: paid in Marks, which guild contracts give.
	forMarks(
		60,
		item("title_guildsworn", "Guildsworn", "title", "rare", "valor", "For keeping a promise to your guild.", { color = "e08a54" })
	),
	forMarks(
		90,
		item("nameplate_standard", "Standard Bearer", "nameplate", "rare", "valor", "Red cloth and a bright brass rim.", {
			text = "ffe9c8",
			edge = "e08a54",
			glow = "c0503a",
		})
	),
	forMarks(
		120,
		item("trail_pennant", "Pennant Trail", "trail", "rare", "valor", "A long red pennant that streams behind your dash.", {
			a = "e0563a",
			b = "7a2e24",
			width = 2.6,
			sparks = false,
		})
	),
	forMarks(
		150,
		item("finisher_salute", "Salute", "finisher", "epic", "valor", "A star goes up for each foe you defeat.", {
			color = "ffb14e",
			style = "star",
		})
	),
	forMarks(
		180,
		item(
			"lantern_watchfire",
			"Watchfire Lantern",
			"lantern",
			"epic",
			"valor",
			"Iron and red glass, from the guild's own gate.",
			{ frame = "2a2622", glass = "ff9a7a", flame = "ff6a3a", shape = "tall" }
		)
	),
	forMarks(
		210,
		item("familiar_herald", "Herald Bird", "familiar", "epic", "valor", "It carries your guild's news up the tower.", {
			body = "c0503a",
			glow = "ffcf6e",
			shape = "bird",
		})
	),
	forMarks(
		240,
		item("skin_valor", "Valor", "skin", "legendary", "valor", "Red ribbons, and impacts that flare like a watchfire.", {
			accent = "e0563a",
			trail = "ribbon",
			impact = "flare",
		})
	),

	-- The raiders' shelf.
	forRaiders(
		"normal",
		forMarks(
			90,
			item("title_crownbreaker", "Crownbreaker", "title", "epic", "valor", "It gave you an order. You declined.", {
				color = "e8c8ff",
			})
		)
	),
	forRaiders(
		"normal",
		forMarks(
			140,
			item("trail_daydusk", "Dawn and Dusk Trail", "trail", "epic", "valor", "Morning on one side, night on the other.", {
				a = "ffc070",
				b = "5a48b0",
				width = 2.2,
				sparks = true,
			})
		)
	),
	forRaiders(
		"normal",
		forMarks(
			170,
			item("lantern_gate", "Gatekeeper's Lantern", "lantern", "epic", "valor", "Half its glass is gold and half is violet.", {
				frame = "8a7444",
				glass = "cdb6ef",
				flame = "ffc070",
				shape = "box",
			})
		)
	),
	forRaiders(
		"normal",
		forMarks(
			200,
			item("familiar_echo", "Last Chorister", "familiar", "epic", "valor", "It hums along, a little behind the tune.", {
				body = "b8b0d8",
				glow = "fff0c8",
				shape = "wisp",
			})
		)
	),
	forRaiders(
		"heroic",
		forMarks(
			230,
			item("lantern_choir", "Choir Lantern", "lantern", "legendary", "valor", "Four small flames that only burn together.", {
				frame = "3c4058",
				glass = "a8b8ff",
				flame = "fff4d8",
				shape = "orb",
			})
		)
	),
	forRaiders(
		"heroic",
		forMarks(
			260,
			item("familiar_courtier", "Loyal Courtier", "familiar", "legendary", "valor", "It has decided that you are in charge now.", {
				body = "d8d0c0",
				glow = "ffd35a",
				shape = "golem",
			})
		)
	),
	forRaiders(
		"mythic",
		forMarks(
			300,
			item("title_unruled", "Nobody's Subject", "title", "legendary", "valor", "For those who took the throne room apart.", {
				color = "ff9aa8",
			})
		)
	),
	forRaiders(
		"mythic",
		forMarks(
			360,
			item("lantern_crown", "Crown Lantern", "lantern", "legendary", "valor", "What is left of the crown makes a good lamp.", {
				frame = "ffd35a",
				glass = "e8dcc0",
				flame = "cdb6ef",
				shape = "round",
			})
		)
	),

	-- Season 1, The Long Night: the Lantern Pass's free track.
	fromSeason(
		"The Long Night",
		"tier 5",
		item("title_longnight", "Of the Long Night", "title", "rare", "season", "For keeping a light through the longest nights.", {
			color = "9fc8ff",
		})
	),
	fromSeason(
		"The Long Night",
		"tier 15",
		item("trail_snowdrift", "Snowdrift Trail", "trail", "rare", "season", "Fine snow, blown off your heels.", {
			a = "ffffff",
			b = "9fc8ff",
			width = 2,
			sparks = true,
		})
	),
	fromSeason(
		"The Long Night",
		"tier 25",
		item("nameplate_aurora", "Aurora Plate", "nameplate", "epic", "season", "Green and violet light, slow along the edge.", {
			text = "e8fff4",
			edge = "7fe0b8",
			glow = "a88fff",
		})
	),
	fromSeason(
		"The Long Night",
		"tier 35",
		item("familiar_frostpup", "Frost Pup", "familiar", "epic", "season", "It has never once been cold.", {
			body = "dfeeff",
			glow = "6fb7ff",
			shape = "pup",
		})
	),
	fromSeason(
		"The Long Night",
		"tier 45",
		item("finisher_northstar", "North Star", "finisher", "epic", "season", "A cold white star rises from each foe you defeat.", {
			color = "cfe4ff",
			style = "star",
		})
	),
	fromSeason(
		"The Long Night",
		"tier 50",
		item("lantern_midnight", "Midnight Lantern", "lantern", "legendary", "season", "The whole night sky, and one flame in it.", {
			frame = "1f2a4a",
			glass = "8fa8ff",
			flame = "f4f8ff",
			shape = "orb",
		})
	),
	fromSeason(
		"The Long Night",
		"all ten season quests",
		item("skin_aurora", "Aurora", "skin", "legendary", "season", "Ribbons of northern light behind every spell.", {
			accent = "8ff0c8",
			trail = "ribbon",
			impact = "stars",
		})
	),
	-- Season 2, The Waking Roots.
	fromSeason(
		"The Waking Roots",
		"tier 5",
		item("title_rootwoken", "Rootwoken", "title", "rare", "season", "For listening to what grows in the dark.", { color = "a8d68a" })
	),
	fromSeason(
		"The Waking Roots",
		"tier 15",
		item("trail_pollen", "Pollen Trail", "trail", "rare", "season", "A golden dust that hangs where you were.", {
			a = "ffe58a",
			b = "8fae4a",
			width = 1.8,
			sparks = true,
		})
	),
	fromSeason(
		"The Waking Roots",
		"tier 25",
		item("nameplate_bramble", "Bramble Plate", "nameplate", "epic", "season", "Thorns outside, berries within.", {
			text = "f4ffe0",
			edge = "5a8a3a",
			glow = "c0506a",
		})
	),
	fromSeason(
		"The Waking Roots",
		"tier 35",
		item("familiar_budling", "Budling", "familiar", "epic", "season", "A walking bud that has not decided what to be.", {
			body = "5a7a3a",
			glow = "ffb7d8",
			shape = "golem",
		})
	),
	fromSeason(
		"The Waking Roots",
		"tier 45",
		item("finisher_thornbloom", "Thornbloom", "finisher", "epic", "season", "Red flowers open where your foes fall.", {
			color = "e0607a",
			style = "bloom",
		})
	),
	fromSeason(
		"The Waking Roots",
		"tier 50",
		item("lantern_sapling", "Sapling Lantern", "lantern", "legendary", "season", "Living wood, grown around a green flame.", {
			frame = "6a4a2a",
			glass = "d8f0b0",
			flame = "9be06a",
			shape = "tall",
		})
	),
	fromSeason(
		"The Waking Roots",
		"all ten season quests",
		item("skin_verdant", "Verdant", "skin", "legendary", "season", "Long green tails, and petals where they land.", {
			accent = "a8e07a",
			trail = "long",
			impact = "petals",
		})
	),

	-- Holidays: their shops take the holiday's tokens, and come back yearly.
	onHoliday(
		"Midwinter",
		item("title_snowbound", "Snowbound", "title", "common", "holiday", "Snowed in, and happy about it.", { color = "e6f4ff" })
	),
	onHoliday(
		"Midwinter",
		item("trail_garland", "Garland Trail", "trail", "rare", "holiday", "Green and red, wound together.", {
			a = "4a9a5a",
			b = "d0403a",
			width = 1.8,
			sparks = true,
		})
	),
	onHoliday(
		"Midwinter",
		item("familiar_snowmoth", "Snow Moth", "familiar", "epic", "holiday", "It lands on your nose. It is very cold.", {
			body = "f4faff",
			glow = "bfe0ff",
			shape = "moth",
		})
	),
	onHoliday(
		"Midwinter",
		item("lantern_yule", "Yule Lantern", "lantern", "epic", "holiday", "Red glass, gold wire, and a smell of oranges.", {
			frame = "c9a24a",
			glass = "d0403a",
			flame = "ffd27a",
			shape = "box",
		})
	),
	onHoliday(
		"Spring Thaw",
		item("title_thawed", "First Bloom", "title", "common", "holiday", "Up before the snowdrops.", { color = "ffc8dc" })
	),
	onHoliday(
		"Spring Thaw",
		item("trail_blossom", "Blossom Trail", "trail", "rare", "holiday", "Cherry blossom, a whole branch of it.", {
			a = "fff0f6",
			b = "ff9fc4",
			width = 2,
			sparks = true,
		})
	),
	onHoliday(
		"Spring Thaw",
		item("familiar_nestling", "Nestling", "familiar", "epic", "holiday", "It thinks you are its mother.", {
			body = "ffe08a",
			glow = "ffc8dc",
			shape = "bird",
		})
	),
	onHoliday(
		"Spring Thaw",
		item("lantern_bloom", "Bloom Lantern", "lantern", "epic", "holiday", "Pink glass petals, half open.", {
			frame = "7a9a5a",
			glass = "ffb7d0",
			flame = "fff0c8",
			shape = "round",
		})
	),

	-- Earned on the leaderboards, and nowhere else.
	item("nameplate_daybreak", "Daybreak Plate", "nameplate", "epic", "daily", "For a daily climb few could better.", {
		text = "fff4e0",
		edge = "9fd3ff",
		glow = "ffcf9a",
	}),
	item("nameplate_gauntlet", "Gauntlet Plate", "nameplate", "epic", "gauntlet", "Scorched at the corners.", {
		text = "ffe0d4",
		edge = "ff8f7a",
		glow = "c0503a",
	}),
	item("nameplate_crown", "Gauntlet Crown", "nameplate", "legendary", "gauntlet", "One climber in a hundred wears it.", {
		text = "fff8e0",
		edge = "ffd35a",
		glow = "ff5a3a",
	}),
	item("nameplate_throne", "Throne Plate", "nameplate", "legendary", "raid", "Cut from the back of the empty throne.", {
		text = "fff4e0",
		edge = "cdb6ef",
		glow = "7a5ac8",
	}),

	-- For looking at every painting in the tower (Paintings.PRIZE).
	item("nameplate_gilt", "Gilt Frame", "nameplate", "epic", "paintings", "Carved for a picture, and worn by a name.", {
		text = "fff0d0",
		edge = "c9a04a",
		glow = "8a6a3c",
	}),
} :: { Cosmetic }

local function shelve(rows: { PaidLooks.Row }, source: string, dress: ((Cosmetic, number) -> ())?)
	for i, row in rows do
		local c = item(row[1], row[2], row[3], row[4], source, row[5], row[6])
		if dress then
			dress(c, i)
		end
		table.insert(Cosmetics.list, c)
	end
end

for _, season in { { "The Long Night", PaidLooks.LONGNIGHT }, { "The Waking Roots", PaidLooks.WAKINGROOTS } } :: { any } do
	local rows = season[2]
	shelve(rows, "premium", function(c, i)
		c.from = season[1]
		c.at = if i == 1 then "yours at once" elseif i == #rows then "tier 50" else `tier {(i - 1) * 2}`
	end)
end
shelve(PaidLooks.GLIMMER, "glimmer", function(c)
	c.glimmers = Cosmetics.GLIMMERS[c.rarity]
end)
shelve(PaidLooks.KEEPER, "keeper")
shelve(PaidLooks.FOUNDER, "founder")

Cosmetics.byId = {} :: { [string]: Cosmetic }
for _, c in Cosmetics.list do
	Cosmetics.byId[c.id] = c
end

-- "Rare dash trail".
function Cosmetics.kindText(c: Cosmetic): string
	local slot = Cosmetics.SLOTS[c.slot] or c.slot
	return `{string.upper(string.sub(c.rarity, 1, 1))}{string.sub(c.rarity, 2)} {string.lower(slot)}`
end

-- Where one comes from in a few words, for a locked tile.
local SOURCES = {
	calendar = "Ember Calendar",
	journey = "The Journey",
	welcome = "Welcome back",
	shop = "Ember shop",
	pedlar = "The Pedlar",
	valor = "Valor shop",
	daily = "Daily board",
	gauntlet = "Gauntlet board",
	glimmer = "Glimmer shop",
	keeper = "Hearth Keeper",
	founder = "Founder's Pack",
	raid = "Raid board",
	paintings = "The paintings",
}
function Cosmetics.sourceName(c: Cosmetic): string
	if c.source == "level" then
		return `Level {c.level or 0}`
	elseif c.source == "season" then
		return `Lantern Pass, {c.from or ""}`
	elseif c.source == "premium" then
		return `Premium pass, {c.from or ""}`
	elseif c.source == "holiday" then
		return `{c.from or ""} shop`
	end
	return SOURCES[c.source] or ""
end

-- Exactly how to get one, for the Collection's locked cards.
function Cosmetics.howToGet(c: Cosmetic): string
	if c.source == "calendar" then
		return "A gift from the Ember Calendar. Open a box each day you play."
	elseif c.source == "journey" then
		return "Finish the Journey's twelve steps."
	elseif c.source == "welcome" then
		return "Come back to the Hearth after two weeks away."
	elseif c.source == "level" then
		return `Reach level {c.level or 0}.`
	elseif c.source == "shop" then
		return `In the Ember shop on some days, for {c.price or 0} Embers. The Pedlar sometimes has it for less.`
	elseif c.source == "pedlar" then
		return `Only the Wandering Pedlar sells it, for {c.price or 0} Embers. The Pedlar comes at half past each hour.`
	elseif c.source == "valor" then
		local raid = Raids.byId[c.raid or ""]
		return `In the Valor shop, for {c.marks or 0} Marks{if raid then `, once you have cleared {Raids.NAME} on {raid.name}` else ""}. Raids and your guild's weekly contract pay Marks.`
	elseif c.source == "season" then
		return `On the free Lantern Pass in the season of {c.from or ""}: {c.at or ""}.`
	elseif c.source == "holiday" then
		return `In the {c.from or ""} shop, for the tokens you find while it is on. It comes back every year.`
	elseif c.source == "daily" then
		return "Finish a day's climb in the top tenth of your league."
	elseif c.source == "gauntlet" then
		return `Finish a week's Gauntlet in the top {if c.rarity == "legendary" then "hundredth" else "tenth"} of your league.`
	end
	if c.source == "premium" then
		return `On the premium Lantern Pass in the season of {c.from or ""}: {c.at or ""}.`
	elseif c.source == "glimmer" then
		return `In the Glimmer shop on some days, for {c.glimmers or 0} Glimmers, and in its set's weekly bundle for less.`
	elseif c.source == "keeper" then
		return "One new colour for each month as Hearth Keeper, to keep."
	elseif c.source == "founder" then
		return "In the Founder's Pack, sold only in the game's first months."
	elseif c.source == "paintings" then
		return "Look at all ten paintings in the tower. One hangs in each floor's resting room, and more in the hidden galleries."
	elseif c.source == "raid" then
		return `Clear the week's Mythic wings of {Raids.NAME} faster than nine in ten of your league.`
	end
	return "Coming soon."
end

-- The Valor shop's shelf, cheapest first. It never changes: Marks come
-- slowly, so what you save for stays there.
function Cosmetics.valor(): { Cosmetic }
	local out = {}
	for _, c in Cosmetics.list do
		if c.source == "valor" then
			table.insert(out, c)
		end
	end
	table.sort(out, function(a, b)
		return (a.marks or 0) < (b.marks or 0)
	end)
	return out
end

-- The level rewards up to and including a level.
function Cosmetics.levelRewards(level: number): { Cosmetic }
	local out = {}
	for _, c in Cosmetics.list do
		if c.source == "level" and (c.level or math.huge) <= level then
			table.insert(out, c)
		end
	end
	return out
end

-- The level reward given at exactly this level, if any.
function Cosmetics.atLevel(level: number): Cosmetic?
	for _, c in Cosmetics.list do
		if c.source == "level" and c.level == level then
			return c
		end
	end
	return nil
end

function Cosmetics.color(hex: string?, fallback: Color3): Color3
	if type(hex) ~= "string" then
		return fallback
	end
	local ok, color = pcall(Color3.fromHex, hex)
	return if ok then color else fallback
end

return Cosmetics
