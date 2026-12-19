--!strict
-- Between-runs progression: account XP and levels, Embers (the free
-- currency), and what each level unlocks. Every run pays out, win or lose,
-- and what it pays buys variety and status, never raw power (design doc).

local Heat = require(script.Parent.Heat)
local Relics = require(script.Parent.Relics)

export type Profile = {
	version: number,
	xp: number,
	embers: number,
	runs: number,
	wins: number,
	kills: number,
	bossKills: number,
	deepest: number,
	bestWinSeconds: number?,
	discovered: { [string]: boolean },
	reactions: { [string]: boolean },
	title: string?,
	created: number,
	-- Kindling: the highest heat this player may climb at.
	heatUnlocked: number,
	heatBest: number, -- the highest heat won, -1 for none
	-- The journal: pairings ("p:id") and resonances ("e:element") found,
	-- and floor themes reached.
	combos: { [string]: boolean },
	floors: { [string]: boolean },
	-- Coming back: the login streak and its candle, the Ember Calendar,
	-- First Light, the welcome-back boost, quests, the daily climb.
	loginDay: number,
	streak: number,
	candleWeek: number,
	calendarBoxes: number, -- boxes opened, ever
	calendarDay: number, -- the day the last box was opened
	firstLightDay: number, -- the day First Light was last spent
	boostUntil: number, -- the last day of welcome-back double XP
	questDay: number,
	quests: { any },
	questWeek: number,
	weekly: { any },
	rerollDay: number,
	rerolls: number, -- used on rerollDay
	dailyDay: number,
	dailyBest: number,
	dailyRuns: number,
	badges: { [string]: boolean },
	settings: { [string]: any },
	-- Between climbs everything owned is cosmetic.
	glimmers: number,
	owned: { [string]: boolean },
}

export type RunSummary = {
	won: boolean,
	floorsCleared: number,
	roomsCleared: number,
	kills: number,
	bossKilled: boolean,
	reactions: number,
	crossReactions: number,
	relights: number,
	newDiscoveries: number,
	seconds: number,
	heat: number?,
}

export type Reward = { xp: number, embers: number, lines: { { label: string, xp: number } } }

local Progression = {}

Progression.PROFILE_VERSION = 3

function Progression.newProfile(now: number): Profile
	return {
		version = Progression.PROFILE_VERSION,
		xp = 0,
		embers = 0,
		runs = 0,
		wins = 0,
		kills = 0,
		bossKills = 0,
		deepest = 0,
		bestWinSeconds = nil,
		discovered = {},
		reactions = {},
		title = nil,
		created = now,
		heatUnlocked = 0,
		heatBest = -1,
		combos = {},
		floors = {},
		loginDay = 0,
		streak = 0,
		candleWeek = -1,
		calendarBoxes = 0,
		calendarDay = 0,
		firstLightDay = 0,
		boostUntil = 0,
		questDay = 0,
		quests = {},
		questWeek = 0,
		weekly = {},
		rerollDay = 0,
		rerolls = 0,
		dailyDay = 0,
		dailyBest = 0,
		dailyRuns = 0,
		badges = {},
		settings = {},
		glimmers = 0,
		owned = {},
	}
end

-- Fills in anything an older or damaged save is missing.
function Progression.migrate(data: any, now: number): Profile
	local fresh = Progression.newProfile(now)
	if type(data) ~= "table" then
		return fresh
	end
	for k, v in fresh :: any do
		if type(data[k]) ~= type(v) then
			data[k] = v
		end
	end
	if type(data.discovered) ~= "table" then
		data.discovered = {}
	end
	data.heatUnlocked = math.clamp(math.floor(data.heatUnlocked), 0, Heat.MAX)
	data.version = Progression.PROFILE_VERSION
	return data :: Profile
end

-- XP to go from level n to n + 1.
function Progression.xpToNext(level: number): number
	return 100 + 60 * (level - 1)
end

-- Level and progress into it, from total XP.
function Progression.levelOf(xp: number): (number, number, number)
	local level = 1
	local left = xp
	while left >= Progression.xpToNext(level) and level < 200 do
		left -= Progression.xpToNext(level)
		level += 1
	end
	return level, left, Progression.xpToNext(level)
end

Progression.TITLES = {
	[1] = "Captive Spark",
	[3] = "Wick-Bearer",
	[5] = "Lamplighter",
	[8] = "Cellar Breaker",
	[10] = "Keeper of Embers",
}

-- The best title a level has earned.
function Progression.titleFor(level: number): string
	local best, bestLevel = "Captive Spark", 0
	for at, title in Progression.TITLES do
		if at <= level and at > bestLevel then
			best, bestLevel = title, at
		end
	end
	return best
end

-- What reaching a level unlocks: relics joining the pool, and titles.
function Progression.unlocksAt(level: number): { string }
	local lines = {}
	for _, relic in Relics.list do
		if relic.unlockLevel == level and level > 1 then
			table.insert(lines, `New relic in the pool: {relic.name}`)
		end
	end
	if Progression.TITLES[level] and level > 1 then
		table.insert(lines, `Title: {Progression.TITLES[level]}`)
	end
	return lines
end

-- What a run pays. Cross-player reactions pay extra, which pushes strangers
-- to play together.
function Progression.reward(summary: RunSummary): Reward
	local lines = {}
	local function add(label: string, xp: number)
		if xp > 0 then
			table.insert(lines, { label = label, xp = xp })
		end
	end
	add(`Rooms cleared ×{summary.roomsCleared}`, summary.roomsCleared * 12)
	add(`Foes defeated ×{summary.kills}`, summary.kills * 2)
	add(`Reactions ×{summary.reactions}`, summary.reactions * 2)
	add(`Teamwork reactions ×{summary.crossReactions}`, summary.crossReactions * 5)
	add(`Lanterns relit ×{summary.relights}`, summary.relights * 2)
	add(`New discoveries ×{summary.newDiscoveries}`, summary.newDiscoveries * 8)
	if summary.bossKilled then
		add("Boss defeated", 80)
	end
	if summary.won then
		add("Climb completed", 120)
	end
	local xp = 0
	for _, line in lines do
		xp += line.xp
	end
	local heat = summary.heat or 0
	if heat > 0 then
		local bonus = math.floor(xp * (Heat.rewardScale(heat) - 1) + 0.5)
		add(`Heat {heat}`, bonus)
		xp += bonus
	end
	-- Every run pays something, even a quick fall.
	xp = math.max(xp, 15)
	local embers = math.floor(xp / 4 + 0.5)
	return { xp = xp, embers = embers, lines = lines }
end

return Progression
