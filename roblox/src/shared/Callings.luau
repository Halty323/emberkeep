--!strict
-- Callings: what kind of climber you are, picked in the Hearth before a
-- climb and kept to its end. Each gives something and takes something, and
-- is meant to be as strong as the plain Captive Spark, only different.
-- Seven are opened by deeds (Shared/Deeds, under the same names).
--
-- `effects` are added to the climber's stats and `times` multiplied on top;
-- what a Calling does beyond numbers is in server Run/Called.
--
-- Pure data and rules: no Instances.

local Climbs = require(script.Parent.Climbs)
local Deeds = require(script.Parent.Deeds)

local Callings = {}

export type Calling = {
	id: string,
	name: string,
	gives: string,
	takes: string, -- "" for none
	color: Color3,
	effects: { [string]: number },
	times: { [string]: number },
}

Callings.DEFAULT = "spark"

Callings.list = {
	{
		id = "spark",
		name = "Captive Spark",
		gives = "Three hearts, one dash and your book. Everyone starts as one.",
		takes = "",
		color = Color3.fromHex("ffbf73"),
		effects = {},
		times = {},
	},
	{
		id = "bombardier",
		name = "Bombardier",
		gives = "Three bombs in every fight, and more as it goes on. They hit harder and never hurt you.",
		takes = "Your spells are a fifth weaker.",
		color = Color3.fromHex("e88a64"),
		effects = {},
		times = { power = 0.8 },
	},
	{
		id = "lamplighter",
		name = "Lamplighter",
		gives = "Lanterns light as you walk past, and every lit lantern burns the foes around it.",
		takes = "One heart less.",
		color = Color3.fromHex("ffd98a"),
		effects = { max_hp = -2 },
		times = {},
	},
	{
		id = "dancer",
		name = "Dancer",
		gives = "Two dashes, and each strikes whatever it passes like a spell.",
		takes = "One heart less.",
		color = Color3.fromHex("f3a6c0"),
		effects = { max_hp = -2 },
		times = {},
	},
	{
		id = "waxwright",
		name = "Waxwright",
		gives = "A wax golem fights in front of you, draws foes and takes their blows. You cast through it.",
		takes = "Your spells are a fifth weaker, and it melts for a while when it has taken enough.",
		color = Color3.fromHex("f0dcb0"),
		effects = {},
		times = { power = 0.8 },
	},
	{
		id = "gambler",
		name = "Gambler",
		gives = "One more relic in every choice, often a rare one.",
		takes = "That one lies face down.",
		color = Color3.fromHex("b8a0f0"),
		effects = {},
		times = {},
	},
	{
		id = "warden",
		name = "Warden",
		gives = "A shield that takes a blow, throws foes back, and grows again.",
		takes = "You walk a fifth slower.",
		color = Color3.fromHex("9fc4e8"),
		effects = { shield = 1 },
		times = { speed = 0.8 },
	},
	{
		id = "lifelight",
		name = "Lifelight",
		gives = "Allies in the line of your spells are mended. Alone, a small light fights beside you and mends you after a fight.",
		takes = "Your spells are a sixth weaker.",
		color = Color3.fromHex("a8e0b0"),
		effects = {},
		times = { power = 0.84 },
	},
} :: { Calling }

Callings.byId = {} :: { [string]: Calling }
for _, c in Callings.list do
	Callings.byId[c.id] = c
end

-- On a tower that is the same for everyone, so is the climber.
function Callings.allowed(mode: string): boolean
	return not Climbs.mode(mode).seeded
end

function Callings.open(id: string, deeds: Deeds.Record): boolean
	return id == Callings.DEFAULT or (Callings.byId[id] ~= nil and deeds.done[id] == true)
end

-- The Calling a profile names, or the plain one if it is not open.
function Callings.clean(raw: any, deeds: Deeds.Record): string
	return if type(raw) == "string" and Callings.open(raw, deeds) then raw else Callings.DEFAULT
end

return Callings
