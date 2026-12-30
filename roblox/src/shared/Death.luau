--!strict
-- Death's terms at a dark altar, ported from scripts/items/death_bargain.gd.
--
-- Its right hand holds what you may take: a dark relic, a dark-forged
-- spellbook, a dark page for your own book or a precious relic. Its left hand holds the price: a curse, a
-- weakness for the rest of the climb as heavy as the thing taken is
-- strong, or a trial. Fail the trial and the curse falls anyway; what was
-- taken is kept either way. Death deals once per altar, with each climber.

local Forge = require(script.Parent.Forge)
local Pages = require(script.Parent.Pages)
local Relics = require(script.Parent.Relics)
local Rng = require(script.Parent.Rng)

export type Curse = { id: string, amount: number }
export type Offer = {
	kind: string, -- relic, book or page
	id: string,
	price: number, -- power, 2 to 5
	curse: Curse,
	trial: string,
}

local Death = {}

Death.COLOR = Color3.fromHex("cdb6ef")

-- A point of power weighs this much: power 2 to 5 makes 12% to 30%.
Death.STEP = 0.06

Death.CURSE_ORDER = { "withering", "slow_hand", "leaden_feet", "heavy_chains", "short_reach" }
Death.CURSES = {
	withering = { name = "Withering", stat = "damage", weight = -1.0, text = "Your spells strike %d%% weaker." },
	slow_hand = { name = "Slow Hand", stat = "rate", weight = -1.0, text = "You cast %d%% slower." },
	leaden_feet = { name = "Leaden Feet", stat = "speed", weight = -1.0, text = "You move %d%% slower." },
	heavy_chains = { name = "Heavy Chains", stat = "dash_cd", weight = -1.5, text = "Your dash takes %d%% longer to return." },
	short_reach = { name = "Short Reach", stat = "range", weight = -1.0, text = "Your spells fly %d%% less far." },
	-- Only for a dark page, and never rolled: it costs a heart.
	hollow_heart = { name = "Hollow Heart", stat = "max_hp", weight = 0, text = "You carry one heart fewer." },
	-- The Old Warden's rules (Shared/Folk): taken on freely, and lifted when
	-- the floor's boss falls. Never Death's to roll.
	rule_blunt = { name = "Rule of the Dull Blade", stat = "damage", weight = 0, rule = true, text = "Your spells strike %d%% weaker." },
	rule_slow = { name = "Rule of the Quiet Step", stat = "speed", weight = 0, rule = true, text = "You move %d%% slower." },
	rule_dash = { name = "Rule of the Tied Laces", stat = "dash_cd", weight = 0, rule = true, text = "Your dash returns %d%% slower." },
	rule_heart = { name = "Rule of the Short Candle", stat = "max_hp", weight = 0, rule = true, text = "You carry one heart fewer." },
	rule_mend = { name = "Rule of the Closed Kitchen", stat = "mendless", weight = 0, rule = true, text = "Nothing heals you." },
	rule_bruise = { name = "Rule of the Thin Coat", stat = "bruise", weight = 0, rule = true, text = "Every hit costs half a heart more." },
} :: { [string]: { name: string, stat: string, weight: number, text: string, rule: boolean? } }
Death.RULES = {
	{ id = "rule_blunt", amount = -0.25 },
	{ id = "rule_slow", amount = -0.2 },
	{ id = "rule_dash", amount = -0.4 },
	{ id = "rule_heart", amount = -2 },
	{ id = "rule_mend", amount = 1 },
	{ id = "rule_bruise", amount = 1 },
}
Death.PAGE_CURSE = { id = "hollow_heart", amount = -2 }
Death.PAGE_CHANCE = 0.5 -- of the book Death would offer, how often it is a page

Death.TRIAL_ORDER = { "waves", "quarry", "harvest", "no_dash", "last_breath" }
Death.TRIALS = {
	waves = {
		name = "Waves against the clock",
		text = "Death raises three waves of foes in this room. Clear them all within %d seconds.",
		time = 60,
	},
	quarry = { name = "Reaper's quarry", text = "Death summons a champion. Kill it within %d seconds.", time = 30 },
	harvest = { name = "Soul harvest", text = "Catch seven of Death's soul-wisps within %d seconds while foes hunt you.", time = 40 },
	no_dash = { name = "No dashing", text = "Win your next fight without dashing once.", time = 0 },
	last_breath = { name = "Last breath", text = "Fight one wave on half a heart. Your health returns when it is done.", time = 0 },
}
-- Trials fought at once, in Death's own room.
Death.AT_ONCE = { waves = true, quarry = true, harvest = true, last_breath = true }
Death.WAVES = 3
Death.WISPS = 7

local PRECIOUS_PRICE = { common = 2, uncommon = 2, rare = 3, mythic = 4 }

-- Gives an offer its price: a curse sized to its power, and a trial.
function Death.terms(kind: string, id: string, price: number, rng: Rng.Rng): Offer
	local power = math.clamp(math.floor(price), 2, 5)
	local curse = Death.CURSE_ORDER[rng:int(1, #Death.CURSE_ORDER)]
	local amount = math.floor(Death.STEP * power * Death.CURSES[curse].weight * 1000 + 0.5) / 1000
	return {
		kind = kind,
		id = id,
		price = power,
		curse = { id = curse, amount = amount },
		trial = Death.TRIAL_ORDER[rng:int(1, #Death.TRIAL_ORDER)],
	}
end

-- Death's three offers for one climber: a dark relic; a dark-forged
-- spellbook or a dark page for the book you carry (55%) or a precious
-- relic; and a second dark relic.
function Death.offers(
	seed: number,
	floor: number,
	roomId: string,
	userId: number,
	owned: { string },
	level: number,
	book: Forge.Book?
): { Offer }
	local rng = Rng.derive("dark-offers", seed, floor, roomId, userId)
	local dark = Relics.darkPool()
	local first = dark[rng:int(1, #dark)]
	local offers = { Death.terms("relic", first.id, first.cost or 3, rng) }
	if rng:next() < 0.55 then
		local bookSeed = Rng.hash(`dark:{seed}:{roomId}`)
		local slot = rng:int(0, 99)
		local page = if book and rng:chance(Death.PAGE_CHANCE) then Pages.find(`dark:{seed}:{floor}:{roomId}:{userId}`, book, true) else nil
		if page then
			local offer = Death.terms("page", Pages.write(page), 4, rng)
			offer.curse = table.clone(Death.PAGE_CURSE)
			table.insert(offers, offer)
		else
			table.insert(offers, Death.terms("book", Forge.write(bookSeed, slot, 1).id, 4, rng))
		end
	else
		local have = {}
		for _, r in owned do
			have[r] = true
		end
		local pool = {}
		for _, relic in Relics.poolFor(level) do
			if not have[relic.id] and (relic.rarity == "rare" or relic.rarity == "mythic") then
				table.insert(pool, relic)
			end
		end
		if #pool == 0 then
			pool = Relics.poolFor(level)
		end
		local precious = pool[rng:int(1, #pool)]
		table.insert(offers, Death.terms("relic", precious.id, PRECIOUS_PRICE[precious.rarity] or 3, rng))
	end
	local others = {}
	for _, relic in dark do
		if relic.id ~= first.id then
			table.insert(others, relic)
		end
	end
	local second = others[rng:int(1, #others)]
	table.insert(offers, Death.terms("relic", second.id, second.cost or 3, rng))
	return offers
end

function Death.curseName(curse: Curse): string
	return Death.CURSES[curse.id].name
end

function Death.curseText(curse: Curse): string
	return string.format(Death.CURSES[curse.id].text, math.floor(math.abs(curse.amount) * 100 + 0.5))
end

function Death.trialName(id: string): string
	local trial = Death.TRIALS[id]
	return if trial then trial.name else ""
end

function Death.trialText(id: string): string
	local trial = Death.TRIALS[id]
	if not trial then
		return ""
	end
	return if string.find(trial.text, "%d", 1, true) then string.format(trial.text, trial.time) else trial.text
end

-- Curses as the stat changes Stats.fromRelics takes.
function Death.statChanges(curses: { Curse }?): { { stat: string, amount: number } }
	local out = {}
	for _, curse in curses or {} do
		local def = Death.CURSES[curse.id]
		if def then
			table.insert(out, { stat = def.stat, amount = curse.amount })
		end
	end
	return out
end

return Death
