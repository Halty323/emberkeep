--!strict
-- Between-runs progression: account XP and levels, Embers (the free
-- currency), and what each level unlocks. Every run pays out, win or lose,
-- and what it pays buys variety and status, never raw power (design doc).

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
}

export type Reward = { xp: number, embers: number, lines: { { label: string, xp: number } } }

local Progression = {}

Progression.PROFILE_VERSION = 1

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
	if type(data.reactions) ~= "table" then
		data.reactions = {}
	end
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
	-- Every run pays something, even a quick fall.
	xp = math.max(xp, 15)
	local embers = math.floor(xp / 4 + 0.5)
	return { xp = xp, embers = embers, lines = lines }
end

return Progression
