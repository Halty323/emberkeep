--!strict
-- Between-runs progression: account XP and levels, Embers (the free
-- currency), and what each level unlocks. Every run pays out, win or lose,
-- and what it pays buys variety and status, never raw power (design doc).

local Calendar = require(script.Parent.Calendar)
local Callings = require(script.Parent.Callings)
local Climbs = require(script.Parent.Climbs)
local Community = require(script.Parent.Community)
local Cosmetics = require(script.Parent.Cosmetics)
local Daily = require(script.Parent.Daily)
local Deeds = require(script.Parent.Deeds)
local Folk = require(script.Parent.Folk)
local Gauntlet = require(script.Parent.Gauntlet)
local Guilds = require(script.Parent.Guilds)
local Heat = require(script.Parent.Heat)
local Keeper = require(script.Parent.Keeper)
local Holidays = require(script.Parent.Holidays)
local Mastery = require(script.Parent.Mastery)
local Pages = require(script.Parent.Pages)
local Parties = require(script.Parent.Parties)
local Raids = require(script.Parent.Raids)
local Relics = require(script.Parent.Relics)
local Season = require(script.Parent.Season)
local Waking = require(script.Parent.Waking)
local Wardrobe = require(script.Parent.Wardrobe)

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
	-- The Satchel: what is worn in each slot, saved outfits, and which
	-- cosmetics the player has looked at (the rest carry a dot).
	equipped: Wardrobe.Equipped,
	outfits: { Wardrobe.Outfit },
	seen: { [string]: boolean },
	-- The Ember Tree (learned node ids), saved builds, masteries, and the
	-- elements a climb has been won with (keystones need one).
	tree: { string },
	builds: { { name: string, nodes: { string } } },
	buildSlots: number,
	mastery: { p: { [string]: number }, f: { [string]: number }, b: { [string]: number } },
	elementWins: { [string]: boolean },
	journey: { [string]: boolean },
	journeyPaid: boolean,
	-- A solo climb the game dropped, to pick up from the Climb screen.
	resume: Climbs.Resume?,
	-- The guild this player belongs to and the one they asked to join (""
	-- for none), Marks (raids and guild contracts pay them), and the last
	-- week a contract paid.
	guild: string,
	guildAsk: string,
	marks: number,
	contractWeek: number,
	-- Events: the day the one scored daily climb was spent, this week's
	-- Gauntlet, the season's Lantern Pass, the holiday's tokens and quests,
	-- this player's part in the week's community goal, boards still to
	-- close, and the notification waiting for tomorrow.
	dailyScored: number,
	gauntlet: Gauntlet.Record,
	season: Season.Record,
	holiday: Holidays.Record,
	community: Community.Share,
	standings: { Standing },
	reminder: { id: string, day: number },
	-- Raids: this week's wings, and the difficulties ever cleared.
	raid: Raids.Record,
	-- What Robux has bought: the last purchases handled (so none is given
	-- twice), rerolls not used yet, Hearth Keeper's months, the Founder's
	-- Pack, and the paintings found in the tower.
	receipts: { string },
	rerollTokens: number,
	keeper: Keeper.Record,
	founder: boolean,
	paintings: { [string]: boolean },
	shelf: string, -- one line kept for the next climb (Pages.write), or ""
	-- What the tower remembers of this player, and their deeds.
	waking: Waking.Record,
	deeds: Deeds.Record,
	folk: Folk.Record, -- who they have freed, and what their last climb left to talk about
	calling: string, -- how they climb (Shared/Callings)
}

-- A leaderboard this player is on that has not closed yet, or has closed
-- since they were last here (server/Boards pays its nameplates).
export type Standing = { board: string, kind: string, score: number, closes: number }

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
	mode: string?, -- Climbs.MODES
	friends: number?, -- Roblox friends in the party
	mentor: boolean?, -- the party spans 30 or more levels from this climber
	guildmate: boolean?, -- someone from the same guild was in the party
	wing: string?, -- the raid wing this pays for
}

export type Reward = { xp: number, embers: number, lines: { { label: string, xp: number, embers: number? } } }

local Progression = {}

Progression.PROFILE_VERSION = 12
Progression.MAX_LEVEL = 100 -- levels past this are Rekindled levels
Progression.REKINDLED_XP = 25000
Progression.BUILD_SLOTS = 3
Progression.MAX_BUILD_SLOTS = 5
Progression.BUILD_SLOT_EMBERS = 2000
Progression.RECEIPTS = 100 -- purchases a profile remembers
Progression.STANDINGS = 12 -- boards a profile remembers at most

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
		equipped = {},
		outfits = Wardrobe.cleanOutfits(nil),
		seen = {},
		tree = {},
		builds = {},
		buildSlots = Progression.BUILD_SLOTS,
		mastery = { p = {}, f = {}, b = {} },
		elementWins = {},
		journey = {},
		journeyPaid = false,
		guild = "",
		guildAsk = "",
		marks = 0,
		contractWeek = 0,
		dailyScored = 0,
		gauntlet = Gauntlet.clean(nil, 0),
		season = Season.clean(nil, Calendar.season(now).number),
		holiday = Holidays.clean(nil, ""),
		community = Community.clean(nil),
		standings = {},
		reminder = { id = "", day = 0 },
		raid = Raids.clean(nil, Daily.weekOf(Daily.dayOf(now))),
		receipts = {},
		rerollTokens = 0,
		keeper = Keeper.clean(nil),
		founder = false,
		paintings = {},
		shelf = "",
		waking = Waking.newRecord(),
		deeds = Deeds.newRecord(),
		folk = Folk.newRecord(),
		calling = Callings.DEFAULT,
	}
end

-- Writes a purchase down. False if it was handled before.
function Progression.newReceipt(data: Profile, id: string): boolean
	if table.find(data.receipts, id) then
		return false
	end
	table.insert(data.receipts, id)
	while #data.receipts > Progression.RECEIPTS do
		table.remove(data.receipts, 1)
	end
	return true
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
	data.buildSlots = math.clamp(math.floor(data.buildSlots), Progression.BUILD_SLOTS, Progression.MAX_BUILD_SLOTS)
	local tree = {}
	for _, id in data.tree do
		if type(id) == "string" then
			table.insert(tree, id)
		end
	end
	data.tree = tree
	local builds = {}
	for _, b in data.builds do
		if type(b) == "table" and type(b.name) == "string" and type(b.nodes) == "table" and #builds < Progression.MAX_BUILD_SLOTS then
			table.insert(builds, b)
		end
	end
	data.builds = builds
	data.mastery = Mastery.clean(data.mastery)
	data.resume = Climbs.clean(data.resume)
	data.equipped = Wardrobe.cleanEquipped(data.equipped)
	data.outfits = Wardrobe.cleanOutfits(data.outfits)
	data.gauntlet = Gauntlet.clean(data.gauntlet, Daily.weekOf(Daily.dayOf(now)))
	data.raid = Raids.clean(data.raid, Daily.weekOf(Daily.dayOf(now)))
	data.season = Season.clean(data.season, Calendar.season(now).number)
	data.holiday = Holidays.clean(data.holiday, "")
	data.community = Community.clean(data.community)
	local standings = {}
	for _, s in data.standings do
		if
			type(s) == "table"
			and type(s.board) == "string"
			and type(s.kind) == "string"
			and type(s.score) == "number"
			and type(s.closes) == "number"
			and #standings < Progression.STANDINGS
		then
			table.insert(standings, s)
		end
	end
	data.standings = standings
	local receipts = {}
	for _, id in data.receipts do
		if type(id) == "string" then
			table.insert(receipts, id)
		end
	end
	data.receipts = receipts
	data.rerollTokens = math.max(0, math.floor(data.rerollTokens))
	data.keeper = Keeper.clean(data.keeper)
	if type(data.reminder.id) ~= "string" or type(data.reminder.day) ~= "number" then
		data.reminder = { id = "", day = 0 }
	end
	local kept = Pages.read(data.shelf)
	data.shelf = if kept then Pages.write({ line = kept.line, root = kept.root }) else ""
	data.waking = Waking.clean(data.waking)
	data.deeds = Deeds.clean(data.deeds)
	-- Deeds from before their floors were built open them now.
	Waking.open(data.waking, Deeds.reached(data.deeds, { wins = data.wins, bosses = data.mastery.b }))
	data.folk = Folk.clean(data.folk)
	data.calling = Callings.clean(data.calling, data.deeds)
	data.version = Progression.PROFILE_VERSION
	return data :: Profile
end

-- XP to go from level n to n + 1: 100 for level 2, 60 more for each
-- level after, and a flat 25,000 for each Rekindled level past 100.
function Progression.xpToNext(level: number): number
	if level >= Progression.MAX_LEVEL then
		return Progression.REKINDLED_XP
	end
	return 100 + 60 * (level - 1)
end

-- "Level 57", or "Level 100 · Rekindled 3".
function Progression.levelText(level: number): string
	if level > Progression.MAX_LEVEL then
		return `Level {Progression.MAX_LEVEL} · Rekindled {level - Progression.MAX_LEVEL}`
	end
	return `Level {level}`
end

-- Level and progress into it, from total XP.
function Progression.levelOf(xp: number): (number, number, number)
	local level = 1
	local left = xp
	while left >= Progression.xpToNext(level) and level < 5000 do
		left -= Progression.xpToNext(level)
		level += 1
	end
	return level, left, Progression.xpToNext(level)
end

-- A title every five levels (and the early ones sooner).
Progression.TITLES = {
	[1] = "Captive Spark",
	[3] = "Wick-Bearer",
	[5] = "Lamplighter",
	[8] = "Cellar Breaker",
	[10] = "Keeper of Embers",
	[15] = "Cistern Diver",
	[20] = "Moss Walker",
	[25] = "Candle Warden",
	[30] = "Frostbound",
	[35] = "Kiln Tender",
	[40] = "Bellringer",
	[45] = "Ember Sworn",
	[50] = "Hearthkeeper",
	[55] = "Lantern Saint",
	[60] = "Oathbearer",
	[65] = "Flame Unbowed",
	[70] = "Ashwalker",
	[75] = "Last Light's Friend",
	[80] = "Tower Breaker",
	[85] = "Kindler of Kings",
	[90] = "The Undimmed",
	[95] = "Eternal Wick",
	[100] = "Rekindled",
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

-- What each early level opens, so a new player meets one system at a time.
Progression.GATES = {
	{ level = 2, text = "the Ember Tree" },
	{ level = 3, text = "the daily climb and daily quests" },
	{ level = 5, text = "heat, weekly quests and the Satchel's wardrobe" },
	{ level = 8, text = "saved builds and build codes" },
	{ level = 10, text = "founding a guild (joining one is open to all) and the Weekly Gauntlet" },
	{ level = 15, text = "the Roots' second ring and the Kinship band" },
	{ level = 20, text = "raids: the Hollow Crown, for two to four climbers" },
	{ level = 40, text = "the Roots' third ring and Heroic raids" },
	{ level = 60, text = "the Oaths and Mythic raids" },
}
Progression.BUILDS_LEVEL = 8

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
	local gift = Cosmetics.atLevel(level)
	if gift then
		table.insert(lines, `{Cosmetics.kindText(gift)}: {gift.name}`)
	end
	if level >= 2 then
		table.insert(lines, `Level {level}: +1 Ember Tree point`)
	end
	for _, gate in Progression.GATES do
		if gate.level == level then
			table.insert(lines, `Opened: {gate.text}`)
		end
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
		local mode = Climbs.mode(summary.mode)
		if summary.wing then
			add(`{summary.wing} cleared`, mode.completeXp)
		else
			add(if mode.id == "climb" then "Climb completed" else `{mode.name} completed`, mode.completeXp)
		end
	end
	local xp = 0
	for _, line in lines do
		xp += line.xp
	end
	local heat = summary.heat or 0
	if heat > 0 then
		local bonus = math.floor(xp * (Heat.rewardScale(heat) - 1) + 0.5)
		-- A raid's heat goes by its difficulty's name.
		local raid = Raids.ofMode(summary.mode)
		add(if raid then raid.name else `Heat {heat}`, bonus)
		xp += bonus
	end
	-- Climbing together: both are shares of the climb itself, so they add
	-- up rather than multiply.
	local climbed = xp
	local friends = summary.friends or 0
	if friends > 0 then
		local bonus = math.floor(climbed * Parties.friendBonus(friends) + 0.5)
		add(if friends == 1 then "Climbing with a friend" else `Climbing with {friends} friends`, bonus)
		xp += bonus
	end
	if summary.mentor then
		local bonus = math.floor(climbed * Parties.MENTOR_BONUS + 0.5)
		add("Mentor bonus", bonus)
		xp += bonus
	end
	-- Every run pays something, even a quick fall.
	xp = math.max(xp, 15)
	local embers = math.floor(xp / 4 + 0.5)
	if summary.guildmate then
		local bonus = math.floor(embers * (1 + Guilds.EMBER_BONUS) + 0.5) - embers
		if bonus > 0 then
			table.insert(lines, { label = "Climbing with a guildmate", xp = 0, embers = bonus })
			embers += bonus
		end
	end
	return { xp = xp, embers = embers, lines = lines }
end

return Progression
