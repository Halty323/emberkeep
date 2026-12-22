--!strict
-- Seasons and the Lantern Pass. A season is eight weeks (Calendar says
-- which one it is). Its pass has fifty tiers, and every hundred Light
-- reaches the next. Light comes from quests, not from grinding: a few
-- climbs a week finish the free track.
--
-- The free track is for everyone. The premium track runs beside it on the
-- same Light and holds looks, and most of its price back in Glimmers. It
-- can be bought at any time: tiers already reached are paid at once.

local PaidLooks = require(script.Parent.PaidLooks)

export type Quest = { id: string, text: string, stat: string, need: number }
export type Def = {
	id: string,
	name: string,
	line: string,
	color: Color3,
	rewards: { [number]: string }, -- a cosmetic at these tiers
	questReward: string, -- for finishing every season quest
	premium: { string }, -- the premium track's looks, in order
	quests: { Quest },
}
export type Record = {
	number: number,
	light: number,
	claimed: number, -- the highest tier collected
	premium: boolean, -- the premium track is theirs this season
	claimedPremium: number,
	quests: { [string]: number },
	done: { [string]: boolean },
}
export type Reward = { tier: number, embers: number, glimmers: number, cosmetic: string?, premium: boolean? }

local Season = {}

Season.WEEKS = 8
Season.TIERS = 50
Season.TIER_LIGHT = 100
Season.DAILY_LIGHT = 20
Season.WEEKLY_LIGHT = 100
Season.QUEST_LIGHT = 150
Season.TIER_EMBERS = 40
Season.OVER_EMBERS = 25 -- each tier past the last
Season.PREMIUM_GLIMMERS = 480 -- what the premium track costs
Season.PREMIUM_BACK = 16 -- Glimmers at each tier without a look. Never Embers: those are not sold.
Season.PREMIUM_BACK_ALL = 0 -- all of them together, counted below

local function ids(rows: { PaidLooks.Row }): { string }
	local out = {}
	for i, row in rows do
		out[i] = row[1]
	end
	return out
end

-- The themes, in turn. A theme that comes round again pays Embers for the
-- cosmetics a player already has.
Season.SEASONS = {
	{
		id = "longnight",
		name = "The Long Night",
		line = "The dark is longest now, and the keep burns brightest.",
		color = Color3.fromHex("9fc8ff"),
		rewards = {
			[5] = "title_longnight",
			[15] = "trail_snowdrift",
			[25] = "nameplate_aurora",
			[35] = "familiar_frostpup",
			[45] = "finisher_northstar",
			[50] = "lantern_midnight",
		},
		questReward = "skin_aurora",
		premium = ids(PaidLooks.LONGNIGHT),
		quests = {
			{ id = "s_foes", text = "Defeat %d foes", stat = "kills", need = 1500 },
			{ id = "s_rooms", text = "Clear %d rooms", stat = "roomsCleared", need = 250 },
			{ id = "s_lanterns", text = "Relight %d lanterns", stat = "relights", need = 200 },
			{ id = "s_reactions", text = "Set off %d reactions", stat = "reactions", need = 600 },
			{ id = "s_bosses", text = "Defeat %d bosses", stat = "bossKills", need = 25 },
			{ id = "s_wins", text = "Win %d climbs", stat = "wins", need = 5 },
			{ id = "s_daily", text = "Climb the daily tower on %d days", stat = "dailyDays", need = 10 },
			{ id = "s_gauntlet", text = "Finish %d floors of the Gauntlet", stat = "gauntletFloors", need = 12 },
			{ id = "s_secrets", text = "Find %d secret rooms", stat = "secrets", need = 12 },
			{ id = "s_chests", text = "Open %d chests", stat = "chests", need = 40 },
		},
	},
	{
		id = "wakingroots",
		name = "The Waking Roots",
		line = "Something green is climbing the tower from below.",
		color = Color3.fromHex("a8d68a"),
		rewards = {
			[5] = "title_rootwoken",
			[15] = "trail_pollen",
			[25] = "nameplate_bramble",
			[35] = "familiar_budling",
			[45] = "finisher_thornbloom",
			[50] = "lantern_sapling",
		},
		questReward = "skin_verdant",
		premium = ids(PaidLooks.WAKINGROOTS),
		quests = {
			{ id = "s_foes", text = "Defeat %d foes", stat = "kills", need = 1500 },
			{ id = "s_floors", text = "Climb %d floors", stat = "floorsCleared", need = 40 },
			{ id = "s_props", text = "Break %d crates and barrels", stat = "props", need = 200 },
			{ id = "s_reactions", text = "Set off %d reactions", stat = "reactions", need = 600 },
			{ id = "s_bosses", text = "Defeat %d bosses", stat = "bossKills", need = 25 },
			{ id = "s_wins", text = "Win %d climbs", stat = "wins", need = 5 },
			{ id = "s_dailies", text = "Finish %d daily quests", stat = "dailyQuests", need = 40 },
			{ id = "s_gauntlet", text = "Finish %d floors of the Gauntlet", stat = "gauntletFloors", need = 12 },
			{ id = "s_items", text = "Use a held item %d times", stat = "itemsUsed", need = 40 },
			{ id = "s_deals", text = "Strike %d bargains with Death", stat = "bargains", need = 8 },
		},
	},
} :: { Def }

function Season.defOf(number: number): Def
	return Season.SEASONS[(math.max(1, number) - 1) % #Season.SEASONS + 1]
end

-- What a tier of the free track holds.
function Season.reward(def: Def, tier: number): Reward
	local r: Reward = { tier = tier, embers = 0, glimmers = 0, cosmetic = nil }
	if tier > Season.TIERS then
		r.embers = Season.OVER_EMBERS
	elseif def.rewards[tier] then
		r.cosmetic = def.rewards[tier]
	elseif tier % 10 == 0 then
		r.glimmers = 10
	else
		r.embers = Season.TIER_EMBERS
	end
	return r
end

-- What a tier of the premium track holds. Its first look comes with the
-- pass itself; past the last tier only the free track pays.
function Season.premiumReward(def: Def, tier: number): Reward
	local r: Reward = { tier = tier, embers = 0, glimmers = 0, cosmetic = nil, premium = true }
	if tier > Season.TIERS then
		return r
	elseif tier == Season.TIERS then
		r.cosmetic = def.premium[#def.premium]
	elseif tier % 2 == 0 and tier / 2 + 1 < #def.premium then
		r.cosmetic = def.premium[tier / 2 + 1]
	else
		r.glimmers = Season.PREMIUM_BACK
	end
	return r
end
for tier = 1, Season.TIERS do
	Season.PREMIUM_BACK_ALL += Season.premiumReward(Season.SEASONS[1], tier).glimmers
end

local function whole(v: any): number
	return if type(v) == "number" and v == v then math.max(0, math.floor(v)) else 0
end

-- A saved record repaired, or a fresh one for `number` if there is none.
-- An older season's record is kept as it is: `roll` pays it out.
function Season.clean(raw: any, number: number): Record
	local r: Record = { number = number, light = 0, claimed = 0, premium = false, claimedPremium = 0, quests = {}, done = {} }
	if type(raw) ~= "table" or type(raw.number) ~= "number" or raw.number < 1 or raw.number ~= raw.number then
		return r
	end
	r.number = math.floor(raw.number)
	r.light = whole(raw.light)
	r.claimed = math.min(whole(raw.claimed), r.light // Season.TIER_LIGHT)
	r.premium = raw.premium == true
	r.claimedPremium = math.min(whole(raw.claimedPremium), r.light // Season.TIER_LIGHT)
	for _, q in Season.defOf(r.number).quests do
		if type(raw.quests) == "table" then
			local have = whole(raw.quests[q.id])
			if have > 0 then
				r.quests[q.id] = math.min(have, q.need)
			end
		end
		if type(raw.done) == "table" and raw.done[q.id] == true then
			r.done[q.id] = true
		end
	end
	return r
end

function Season.addLight(r: Record, light: number)
	r.light += math.max(0, math.floor(light))
end

-- The tier reached.
function Season.tier(r: Record): number
	return r.light // Season.TIER_LIGHT
end

-- How many tiers wait to be collected.
function Season.waiting(r: Record): number
	local from = r.claimed
	if r.premium and r.claimedPremium < Season.TIERS then
		from = math.min(from, r.claimedPremium)
	end
	return math.max(0, Season.tier(r) - from)
end

-- Opens the premium track for this season. False if it is open already.
function Season.buyPremium(r: Record): boolean
	if r.premium then
		return false
	end
	r.premium = true
	return true
end

-- Collects every tier reached and not yet paid, the free track first.
function Season.collect(r: Record, def: Def): { Reward }
	local out = {}
	for tier = r.claimed + 1, Season.tier(r) do
		table.insert(out, Season.reward(def, tier))
	end
	r.claimed = math.max(r.claimed, Season.tier(r))
	if r.premium then
		for tier = r.claimedPremium + 1, math.min(Season.tier(r), Season.TIERS) do
			table.insert(out, Season.premiumReward(def, tier))
		end
		r.claimedPremium = math.max(r.claimedPremium, Season.tier(r))
	end
	return out
end

-- Moves on to season `number`. Returns the record to keep and whatever the
-- old pass still held, so nobody loses a tier they reached.
function Season.roll(r: Record, number: number): (Record, { Reward })
	if r.number == number then
		return r, {}
	end
	return Season.clean(nil, number), Season.collect(r, Season.defOf(r.number))
end

function Season.progress(r: Record, quest: Quest): number
	return if r.done[quest.id] then quest.need else math.min(quest.need, r.quests[quest.id] or 0)
end

function Season.text(quest: Quest): string
	return string.format(quest.text, quest.need)
end

-- Adds a climb's numbers to the season's quests, and their Light to the
-- pass. `all` is true the one time the last of them is done.
function Season.advance(r: Record, def: Def, numbers: { [string]: number }): { finished: { Quest }, all: boolean }
	local finished = {}
	for _, quest in def.quests do
		local n = numbers[quest.stat] or 0
		if n > 0 and not r.done[quest.id] then
			r.quests[quest.id] = math.min(quest.need, (r.quests[quest.id] or 0) + n)
			if r.quests[quest.id] >= quest.need then
				r.done[quest.id] = true
				Season.addLight(r, Season.QUEST_LIGHT)
				table.insert(finished, quest)
			end
		end
	end
	local all = #finished > 0
	for _, quest in def.quests do
		all = all and r.done[quest.id] == true
	end
	return { finished = finished, all = all }
end

return Season
