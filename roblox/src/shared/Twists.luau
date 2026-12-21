--!strict
-- Twists that hold for a whole climb: the Weekly Twist on normal climbs,
-- three at once in the Weekly Gauntlet, and a holiday's touch on the tower.
-- (A floor's own twist, such as Gilded or Restless, is in Floors.)
--
-- A twist is a small change to the numbers heat already changes, so the
-- climb reads one table of rules: Heat.rules, then Twists.apply. A new
-- twist is one entry below and nothing else.

local Heat = require(script.Parent.Heat)

export type Twist = {
	id: string,
	name: string,
	line: string,
	group: string, -- the Gauntlet never stacks two of one group
	-- Multiplied into the rules, or added to them.
	times: { [string]: number }?,
	plus: { [string]: number }?,
	set: { [string]: number }?,
	layer: { patch: string, floors: { string }? }?,
}

local Twists = {}

Twists.COLOR = Color3.fromHex("e8c0ff")

local list: { Twist } = {
	-- The Weekly Twist: light, and never only bad news.
	{
		id = "slow_fuse",
		name = "Slow Fuse",
		line = "Foes burn twice as long.",
		group = "fire",
		times = { burnTime = 2 },
	},
	{
		id = "charged_air",
		name = "Charged Air",
		line = "Reactions hit 40% harder.",
		group = "reaction",
		times = { reaction = 1.4 },
	},
	{
		id = "gold_rush",
		name = "Gold Rush",
		line = "Coins fall far more often, and the merchant charges a fifth more.",
		group = "coins",
		times = { prices = 1.2 },
		plus = { coins = 0.6 },
	},
	{
		id = "tailwind",
		name = "Tailwind",
		line = "Everyone is quicker: you walk 15% faster, and foes act 8% faster.",
		group = "tempo",
		times = { speed = 1.15, tempo = 1.08 },
	},
	{
		id = "steady_flame",
		name = "Steady Flame",
		line = "Your kindle cools half as fast.",
		group = "kindle",
		times = { kindleFade = 0.5 },
	},
	{
		id = "open_house",
		name = "Open House",
		line = "Fights bring a fifth more foes, each with a fifth less health.",
		group = "crowd",
		times = { encounter = 1.2, health = 0.8 },
	},
	{
		id = "thin_glass",
		name = "Thin Glass",
		line = "Foes have 20% less health, and their embers fly 15% faster.",
		group = "shots",
		times = { health = 0.8, shotSpeed = 1.15 },
	},
	{
		id = "lamplight",
		name = "Lamplight",
		line = "Foes standing in lantern light take a fifth more damage again.",
		group = "light",
		times = { exposed = 1.2 },
	},
	{
		id = "rising_damp",
		name = "Rising Damp",
		line = "Water stands on every floor. Storm and frost love it.",
		group = "ground",
		layer = { patch = "flooded" },
	},
	{
		id = "champions",
		name = "Champions",
		line = "Elites turn up more often, and foes carry more coins.",
		group = "elites",
		plus = { elites = 0.1, coins = 0.35 },
	},

	-- The Gauntlet: hard, and three of them at once.
	{
		id = "full_house",
		name = "Full House",
		line = "Fights bring 40% more foes.",
		group = "crowd",
		times = { encounter = 1.4 },
	},
	{
		id = "fever",
		name = "Fever",
		line = "Foes act a fifth faster.",
		group = "tempo",
		times = { tempo = 1.2 },
	},
	{
		id = "blackout",
		name = "Blackout",
		line = "Most lanterns are dead.",
		group = "light",
		plus = { dead = 0.45 },
	},
	{
		id = "old_stone",
		name = "Old Stone",
		line = "Foes have 40% more health.",
		group = "health",
		times = { health = 1.4 },
	},
	{
		id = "paper_hearts",
		name = "Paper Hearts",
		line = "You start a whole heart short.",
		group = "hearts",
		plus = { startHearts = 2 },
	},
	{
		id = "thin_fires",
		name = "Thin Fires",
		line = "Rest fires mend only a half-heart.",
		group = "hearts",
		set = { restHeal = 1 },
	},
	{
		id = "hall_of_champions",
		name = "Hall of Champions",
		line = "Elites are everywhere.",
		group = "elites",
		plus = { elites = 0.25 },
	},
	{
		id = "swift_embers",
		name = "Swift Embers",
		line = "Hostile embers fly a third faster.",
		group = "shots",
		times = { shotSpeed = 1.33 },
	},
	{
		id = "wardens_roused",
		name = "Wardens Roused",
		line = "Bosses have half again as much health.",
		group = "health",
		times = { bossHealth = 1.5 },
	},
	{
		id = "frozen_halls",
		name = "Frozen Halls",
		line = "Ice on every floor. Mind your feet.",
		group = "ground",
		layer = { patch = "frost" },
	},
	{
		id = "cold_wind",
		name = "Cold Wind",
		line = "Your kindle cools three times as fast.",
		group = "kindle",
		times = { kindleFade = 3 },
	},

	-- Holidays.
	{
		id = "midwinter",
		name = "Midwinter",
		line = "Snow has blown in under the tower door: the first floor is icy.",
		group = "holiday",
		layer = { patch = "frost", floors = { "cellar", "cistern" } },
	},
	{
		id = "spring_thaw",
		name = "Spring Thaw",
		line = "Meltwater and moss on the first floor.",
		group = "holiday",
		layer = { patch = "overgrown", floors = { "cellar", "cistern" } },
	},
}

Twists.WEEKLY = {
	"slow_fuse",
	"charged_air",
	"gold_rush",
	"tailwind",
	"steady_flame",
	"open_house",
	"thin_glass",
	"lamplight",
	"rising_damp",
	"champions",
}

Twists.GAUNTLET = {
	"full_house",
	"fever",
	"blackout",
	"old_stone",
	"paper_hearts",
	"thin_fires",
	"hall_of_champions",
	"swift_embers",
	"wardens_roused",
	"frozen_halls",
	"cold_wind",
}

-- Mythic raids take one a week (Calendar.raid), on top of heat 10's rules.
Twists.RAID = {
	"full_house",
	"fever",
	"old_stone",
	"paper_hearts",
	"hall_of_champions",
	"swift_embers",
	"wardens_roused",
	"frozen_halls",
	"cold_wind",
}

Twists.byId = {} :: { [string]: Twist }
for _, t in list do
	assert(not Twists.byId[t.id], `two twists share the id {t.id}`)
	Twists.byId[t.id] = t
end

-- A climb's rules with these twists on top. Returns a new table.
function Twists.apply(rules: Heat.Rules, ids: { string }): Heat.Rules
	local out = table.clone(rules) :: any
	out.layers = table.clone(rules.layers)
	for _, id in ids do
		local t = Twists.byId[id]
		if not t then
			continue
		end
		for key, by in t.times or {} do
			out[key] *= by
		end
		for key, by in t.plus or {} do
			out[key] += by
		end
		for key, value in t.set or {} do
			out[key] = value
		end
		if t.layer then
			table.insert(out.layers, t.layer)
		end
	end
	return out
end

-- The known twists in a list that came with a teleport or a saved climb.
function Twists.clean(ids: any): { string }
	local out: { string } = {}
	if type(ids) == "table" then
		for _, id in ids do
			if type(id) == "string" and Twists.byId[id] and not table.find(out, id) and #out < 6 then
				table.insert(out, id)
			end
		end
	end
	return out
end

return Twists
