--!strict
-- Daily and weekly quests: a short goal for every session and a longer
-- one for the week. Each climber rolls their own from the day or week, so
-- quests stay the same all day on every server.
--
-- Three rules keep them fair: every quest can be finished alone (a weekly
-- asks for a friend at most once, and a reroll swaps it), none needs a
-- purchase, and progress shows live during a climb.

local Rng = require(script.Parent.Rng)

export type Quest = { id: string, need: number, progress: number, done: boolean }

export type Def = {
	id: string,
	text: string, -- with %d for the amount
	one: string?, -- the words when the amount is one
	stat: string, -- the climb number it counts
	need: { number }, -- possible amounts
	embers: number,
	xp: number,
	minHeat: number?, -- only rolled for climbers who have this heat unlocked
	social: boolean?, -- needs another player
	minLevel: number?, -- only rolled from this account level
}

-- What a roll may depend on.
export type Context = { heatUnlocked: number, level: number? }

local Quests = {}

Quests.DAILY_COUNT = 3
Quests.WEEKLY_COUNT = 5
Quests.DAILY_LEVEL = 3 -- level gates, so a new player meets one system at a time
Quests.WEEKLY_LEVEL = 5
Quests.REROLL_EMBERS = 60 -- after the free reroll each day

local DAILY_XP, WEEKLY_XP = 150, 600

Quests.DAILY = {
	{ id = "foes", text = "Defeat %d foes", stat = "kills", need = { 40, 60, 90 }, embers = 30, xp = DAILY_XP },
	{ id = "rooms", text = "Clear %d rooms", stat = "roomsCleared", need = { 8, 12, 16 }, embers = 30, xp = DAILY_XP },
	{ id = "reactions", text = "Set off %d reactions", stat = "reactions", need = { 15, 25, 40 }, embers = 30, xp = DAILY_XP },
	{ id = "lanterns", text = "Relight %d lanterns", stat = "relights", need = { 6, 10, 15 }, embers = 30, xp = DAILY_XP },
	{ id = "bosses", text = "Defeat %d bosses", one = "Defeat a boss", stat = "bossKills", need = { 1, 2 }, embers = 40, xp = DAILY_XP },
	{ id = "floors", text = "Climb %d floors", stat = "floorsCleared", need = { 3, 5, 8 }, embers = 35, xp = DAILY_XP },
	{ id = "chests", text = "Open %d chests", stat = "chests", need = { 2, 3, 5 }, embers = 30, xp = DAILY_XP },
	{
		id = "secrets",
		text = "Find %d secret rooms",
		one = "Find a secret room",
		stat = "secrets",
		need = { 1, 2 },
		embers = 40,
		xp = DAILY_XP,
	},
	{ id = "items", text = "Use a held item %d times", stat = "itemsUsed", need = { 3, 6 }, embers = 30, xp = DAILY_XP },
	{ id = "props", text = "Break %d crates and barrels", stat = "props", need = { 10, 20 }, embers = 25, xp = DAILY_XP },
	{
		id = "bargains",
		text = "Strike %d bargains with Death",
		one = "Strike a bargain with Death",
		stat = "bargains",
		need = { 1 },
		embers = 35,
		xp = DAILY_XP,
	},
	{
		id = "daily",
		text = "Climb today's daily tower %d times",
		one = "Climb today's daily tower",
		stat = "dailyRuns",
		need = { 1 },
		embers = 30,
		xp = DAILY_XP,
	},
} :: { Def }

Quests.WEEKLY = {
	{ id = "w_wins", text = "Win %d climbs", one = "Win a climb", stat = "wins", need = { 1, 2 }, embers = 150, xp = WEEKLY_XP },
	{
		id = "w_heat",
		text = "Win a climb at heat %d or higher",
		stat = "heatWins2",
		need = { 1 },
		one = "Win a climb at heat 2 or higher",
		embers = 175,
		xp = WEEKLY_XP,
		minHeat = 2,
	},
	{ id = "w_foes", text = "Defeat %d foes", stat = "kills", need = { 300, 400, 500 }, embers = 150, xp = WEEKLY_XP },
	{ id = "w_rooms", text = "Clear %d rooms", stat = "roomsCleared", need = { 50, 70 }, embers = 150, xp = WEEKLY_XP },
	{ id = "w_bosses", text = "Defeat %d bosses", stat = "bossKills", need = { 4, 6 }, embers = 150, xp = WEEKLY_XP },
	{ id = "w_reactions", text = "Set off %d reactions", stat = "reactions", need = { 120, 180 }, embers = 150, xp = WEEKLY_XP },
	{ id = "w_lanterns", text = "Relight %d lanterns", stat = "relights", need = { 40, 60 }, embers = 150, xp = WEEKLY_XP },
	{ id = "w_secrets", text = "Find %d secret rooms", stat = "secrets", need = { 3, 5 }, embers = 150, xp = WEEKLY_XP },
	{ id = "w_chests", text = "Open %d chests", stat = "chests", need = { 10, 15 }, embers = 150, xp = WEEKLY_XP },
	{ id = "w_dailies", text = "Finish %d daily quests", stat = "dailyQuests", need = { 6, 9 }, embers = 150, xp = WEEKLY_XP },
	{ id = "w_daily", text = "Climb the daily tower on %d days", stat = "dailyDays", need = { 3 }, embers = 150, xp = WEEKLY_XP },
	{ id = "w_deals", text = "Strike %d bargains with Death", stat = "bargains", need = { 3 }, embers = 150, xp = WEEKLY_XP },
	{
		id = "w_party",
		text = "Finish %d climbs with another player",
		stat = "partyClimbs",
		need = { 2 },
		embers = 175,
		xp = WEEKLY_XP,
		social = true,
	},
	{
		id = "w_raid",
		text = "Clear %d raid wings",
		stat = "raidWings",
		need = { 2, 3 },
		embers = 200,
		xp = WEEKLY_XP,
		social = true,
		minLevel = 20, -- Raids.LEVEL
	},
} :: { Def }

Quests.byId = {} :: { [string]: Def }
for _, list in { Quests.DAILY, Quests.WEEKLY } do
	for _, def in list do
		assert(not Quests.byId[def.id], `two quests share the id {def.id}`)
		Quests.byId[def.id] = def
	end
end

local function allowed(def: Def, ctx: Context, taken: { [string]: boolean }): boolean
	if taken[def.id] then
		return false
	end
	if def.minHeat and ctx.heatUnlocked < def.minHeat then
		return false
	end
	if def.minLevel and (ctx.level or 1) < def.minLevel then
		return false
	end
	return true
end

local function pick(pool: { Def }, rng: any, ctx: Context, taken: { [string]: boolean }, social: boolean): Quest?
	local open = {}
	for _, def in pool do
		if allowed(def, ctx, taken) and not (social and def.social) then
			table.insert(open, def)
		end
	end
	if #open == 0 then
		return nil
	end
	local def = open[rng:int(1, #open)]
	taken[def.id] = true
	return { id = def.id, need = def.need[rng:int(1, #def.need)], progress = 0, done = false }
end

local function roll(pool: { Def }, count: number, rng: any, ctx: Context): { Quest }
	local out: { Quest } = {}
	local taken: { [string]: boolean } = {}
	for _ = 1, count do
		local hasSocial = false
		for _, q in out do
			hasSocial = hasSocial or Quests.byId[q.id].social == true
		end
		local q = pick(pool, rng, ctx, taken, hasSocial)
		if q then
			table.insert(out, q)
		end
	end
	return out
end

-- A climber's quests for a day, and for a week.
function Quests.dailyFor(userId: number, day: number, ctx: Context): { Quest }
	return roll(Quests.DAILY, Quests.DAILY_COUNT, Rng.derive("quests", userId, day), ctx)
end

function Quests.weeklyFor(userId: number, week: number, ctx: Context): { Quest }
	return roll(Quests.WEEKLY, Quests.WEEKLY_COUNT, Rng.derive("weekly", userId, week), ctx)
end

-- Swaps quest `index` for a different one from the same pool. `salt`
-- makes each reroll of the day land somewhere new. Returns false if the
-- quest is done or nothing else fits.
function Quests.reroll(list: { Quest }, index: number, weekly: boolean, userId: number, salt: number, ctx: Context): boolean
	local old = list[index]
	if not old or old.done then
		return false
	end
	local taken: { [string]: boolean } = {}
	local hasSocial = false
	for i, q in list do
		taken[q.id] = true
		if i ~= index and Quests.byId[q.id] and Quests.byId[q.id].social then
			hasSocial = true
		end
	end
	local pool = if weekly then Quests.WEEKLY else Quests.DAILY
	local q = pick(pool, Rng.derive("reroll", userId, salt, index), ctx, taken, hasSocial)
	if not q then
		return false
	end
	list[index] = q
	return true
end

function Quests.text(quest: Quest): string
	local def = Quests.byId[quest.id]
	if not def then
		return ""
	end
	if quest.need == 1 and def.one then
		return def.one
	end
	return string.format(def.text, quest.need)
end

-- Adds a climb's numbers to a list of quests. Returns the quests it
-- finished, which pay out once.
function Quests.advance(list: { Quest }, numbers: { [string]: number }): { Quest }
	local finished = {}
	for _, quest in list do
		local def = Quests.byId[quest.id]
		if def and not quest.done then
			quest.progress = math.min(quest.need, quest.progress + (numbers[def.stat] or 0))
			if quest.progress >= quest.need then
				quest.done = true
				table.insert(finished, quest)
			end
		end
	end
	return finished
end

-- During a climb: which unfinished quests these numbers would finish,
-- and the progress each quest would show, without changing anything.
function Quests.preview(list: { Quest }, numbers: { [string]: number }): { { quest: Quest, progress: number, finishes: boolean } }
	local out = {}
	for _, quest in list do
		local def = Quests.byId[quest.id]
		if def and not quest.done then
			local progress = math.min(quest.need, quest.progress + (numbers[def.stat] or 0))
			table.insert(out, { quest = quest, progress = progress, finishes = progress >= quest.need })
		end
	end
	return out
end

-- Whether a saved list is still sound (ids known, amounts sane).
function Quests.valid(list: any, count: number): boolean
	if type(list) ~= "table" or #list ~= count then
		return false
	end
	for _, q in list do
		if type(q) ~= "table" or not Quests.byId[q.id] or type(q.need) ~= "number" or type(q.progress) ~= "number" then
			return false
		end
	end
	return true
end

return Quests
