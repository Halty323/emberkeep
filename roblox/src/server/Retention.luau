--!strict
-- What brings players back, on the server: the Ember Calendar and login
-- streak, First Light and the welcome-back boost, daily and weekly quests,
-- the daily climb's leaderboard, heat unlocks, the journal's records,
-- badges, and saved settings.
--
-- Profiles calls `loaded` when a profile arrives, `boost` and
-- `afterClimb` inside a climb's payout, and the Meta actions (claim a box,
-- reroll a quest) when a player asks. This module never saves: whoever
-- calls it marks the profile dirty.

local BadgeService = game:GetService("BadgeService")
local DataStoreService = game:GetService("DataStoreService")
local Players = game:GetService("Players")

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Badges = require(Shared.Badges)
local Climbs = require(Shared.Climbs)
local Cosmetics = require(Shared.Cosmetics)
local Daily = require(Shared.Daily)
local Goals = require(Shared.Goals)
local Heat = require(Shared.Heat)
local Login = require(Shared.Login)
local Net = require(Shared.Net)
local Progression = require(Shared.Progression)
local Quests = require(Shared.Quests)
local Reactions = require(Shared.Reactions)
local Relics = require(Shared.Relics)

local Growth = require(script.Parent.Growth)
local Satchel = require(script.Parent.Satchel)
local Journey = require(Shared.Journey)
local Tree = require(Shared.Tree)

local Retention = {}

local notify = Net.event("Notify")
local meta = Net.event("Meta")

export type Climb = {
	won: boolean,
	bossKilled: boolean,
	floorsCleared: number,
	roomsCleared: number,
	kills: number,
	seconds: number,
	heat: number,
	daily: boolean,
	seed: number,
	partySize: number,
	numbers: { [string]: number }, -- what the quests count
	reactionsSeen: { [string]: boolean },
	combos: { string },
	floors: { string },
	element: string?, -- the book carried at the end
	pattern: string?,
	floorRooms: { [string]: number },
	bossesBeaten: { string },
}

local GOLD = Color3.fromHex("f1cc8a")
local CALENDAR = Color3.fromHex("ffb14e")
local QUEST = Color3.fromHex("b7ddc0")

local function count(map: { [string]: any }): number
	local n = 0
	for _ in map do
		n += 1
	end
	return n
end

local function levelOf(data: Progression.Profile): number
	return (Progression.levelOf(data.xp))
end

local function context(data: Progression.Profile): Quests.Context
	return { heatUnlocked = data.heatUnlocked }
end

-- Banners wait until the player has looked around, then come one by one
-- (the HUD queues them).
local function tell(player: Player, delay: number, title: string, line: string, color: Color3, kind: string?)
	task.delay(delay, function()
		if player.Parent then
			notify:FireClient(player, { title = title, line = line, color = color, kind = kind or "banner" })
		end
	end)
end

-- A new day or week: fresh quests. Returns true if anything changed.
local function refreshQuests(player: Player, data: Progression.Profile, now: number): boolean
	local today = Daily.dayOf(now)
	local week = Daily.weekOf(today)
	local changed = false
	if data.questDay ~= today or not Quests.valid(data.quests, Quests.DAILY_COUNT) then
		data.questDay = today
		data.quests = Quests.dailyFor(player.UserId, today, context(data))
		changed = true
	end
	if data.questWeek ~= week or not Quests.valid(data.weekly, Quests.WEEKLY_COUNT) then
		data.questWeek = week
		data.weekly = Quests.weeklyFor(player.UserId, week, context(data))
		changed = true
	end
	return changed
end

-- Gives a cosmetic, or its Embers if already owned. Returns its name, or
-- nil if it turned into Embers.
local function give(data: Progression.Profile, id: string): string?
	local def = Cosmetics.byId[id]
	if not def then
		return nil
	end
	if data.owned[id] then
		data.embers += Cosmetics.DUPLICATE_EMBERS[def.rarity] or 100
		return nil
	end
	data.owned[id] = true
	return def.name
end

-- On every profile load: the streak pays once a day, the calendar has a
-- new box, quests roll over. Returns true if the profile changed.
function Retention.loaded(player: Player, data: Progression.Profile, now: number): boolean
	local today = Daily.dayOf(now)
	local changed = refreshQuests(player, data, now)
	local login = Login.onLogin(data :: any, today)
	if login then
		changed = true
		data.embers += login.streakEmbers
		local wait = 4
		if login.welcomeBack then
			data.embers += Login.WELCOME_EMBERS
			data.boostUntil = today + Login.WELCOME_BOOST_DAYS - 1
			give(data, Login.WELCOME_TITLE)
			tell(
				player,
				wait,
				"Welcome back",
				`The Hearth kept your place. +{Login.WELCOME_EMBERS} Embers, and double XP for {Login.WELCOME_BOOST_DAYS} days.`,
				GOLD
			)
			wait += 5
		end
		local line = `+{login.streakEmbers} Embers.`
		if login.candleUsed then
			line ..= " Your Ember Candle burned for the day you missed."
		end
		tell(player, wait, `Day {login.streak} of your streak`, line .. " Come back tomorrow for more.", GOLD)
		wait += 5
		tell(player, wait, "Today's box is ready", "Open it in Quests, on the bar at the bottom.", CALENDAR)
	end
	return changed
end

-- Everything the Quests and Events panels show, sent whole on each change.
function Retention.state(data: Progression.Profile, now: number): { [string]: any }
	local today = Daily.dayOf(now)
	local owned = {}
	for id in data.owned do
		table.insert(owned, id)
	end
	local state = {
		op = "state",
		today = today,
		level = levelOf(data),
		streak = data.streak,
		candleReady = Login.candleReady(data :: any, today),
		boxesOpened = data.calendarBoxes,
		boxReady = data.calendarDay ~= today,
		firstLight = data.firstLightDay ~= today,
		boostDays = math.max(0, data.boostUntil - today + 1),
		daily = data.quests,
		weekly = data.weekly,
		freeReroll = data.rerollDay ~= today or data.rerolls == 0,
		embers = data.embers,
		glimmers = data.glimmers,
		heatUnlocked = data.heatUnlocked,
		dailyBest = if data.dailyDay == today then data.dailyBest else 0,
		owned = owned,
	}
	for k, v in Growth.state(data) do
		state[k] = v
	end
	for k, v in Satchel.state(data, now) do
		state[k] = v
	end
	local saved = data.resume
	if saved then
		local ok, why = Climbs.canResume(saved, now)
		state.resume = {
			line = Climbs.resumeLine(saved),
			ok = ok,
			why = why,
			mode = saved.mode,
			floor = saved.floor,
			relics = #saved.relics,
			hp = saved.hp,
		}
	end
	return state
end

-- The Next goal card for the results screen (Shared/Goals chooses).
function Retention.goal(data: Progression.Profile, now: number): Goals.Goal
	local today = Daily.dayOf(now)
	local level, into, need = Progression.levelOf(data.xp)
	local quests = {}
	if level >= Quests.DAILY_LEVEL then
		for _, q in data.quests do
			table.insert(quests, { text = Quests.text(q), progress = q.progress, need = q.need, weekly = false })
		end
	end
	if level >= Quests.WEEKLY_LEVEL then
		for _, q in data.weekly do
			table.insert(quests, { text = Quests.text(q), progress = q.progress, need = q.need, weekly = true })
		end
	end
	local step = Journey.next(data.journey)
	return Goals.next({
		boxReady = data.calendarDay ~= today,
		freePoints = math.max(0, Growth.points(data) - Tree.spent(Growth.treeSet(data))),
		level = level,
		xpInto = into,
		xpNeed = need,
		quests = quests,
		journey = if step then { text = step.text, hint = step.hint } else nil,
	})
end

-- The numbers the HUD, lobby and panels read.
function Retention.publish(player: Player, data: Progression.Profile)
	player:SetAttribute("HeatUnlocked", data.heatUnlocked)
	local choice = player:GetAttribute("HeatChoice")
	if type(choice) ~= "number" or choice > data.heatUnlocked then
		player:SetAttribute("HeatChoice", data.heatUnlocked)
	end
	player:SetAttribute("Streak", data.streak)
	player:SetAttribute("Glimmers", data.glimmers)
	for key, value in data.settings do
		player:SetAttribute(`Set_{key}`, value)
	end
	meta:FireClient(player, Retention.state(data, os.time()))
end

-- Opens today's calendar box. Returns what it held, or nil if today's box
-- is already open.
function Retention.claimBox(player: Player, data: Progression.Profile, now: number): { [string]: any }?
	local today = Daily.dayOf(now)
	if data.calendarDay == today then
		return nil
	end
	local box = Login.box(data.calendarBoxes + 1)
	local embers, glimmers, cosmetic = Login.payout(box, data.owned)
	data.calendarBoxes += 1
	data.calendarDay = today
	data.embers += embers
	data.glimmers += glimmers
	local name = if cosmetic then give(data, cosmetic) else nil
	Growth.journey(player, data, "box")
	local parts = {}
	if name then
		table.insert(parts, name)
	end
	if glimmers > 0 then
		table.insert(parts, `{glimmers} Glimmers`)
	end
	if embers > 0 then
		table.insert(parts, `{embers} Embers`)
	end
	notify:FireClient(player, {
		title = `Box {box.day} of {Login.BOXES}`,
		line = table.concat(parts, " and ") .. ". Tomorrow's box waits.",
		color = CALENDAR,
		kind = "banner",
	})
	return { op = "claimed", number = box.number, embers = embers, glimmers = glimmers, cosmetic = cosmetic }
end

-- Swaps one unfinished quest. The first reroll each day is free; later
-- ones cost Embers. Returns true if it happened.
function Retention.reroll(player: Player, data: Progression.Profile, weekly: boolean, index: number, now: number): boolean
	local today = Daily.dayOf(now)
	if data.rerollDay ~= today then
		data.rerollDay = today
		data.rerolls = 0
	end
	local cost = if data.rerolls == 0 then 0 else Quests.REROLL_EMBERS
	if data.embers < cost then
		notify:FireClient(
			player,
			{ title = "Not enough Embers", line = `Another reroll costs {cost} Embers.`, color = GOLD, kind = "small" }
		)
		return false
	end
	local list = if weekly then data.weekly else data.quests
	local salt = today * 16 + data.rerolls
	if not Quests.reroll(list, index, weekly, player.UserId, salt, context(data)) then
		return false
	end
	data.embers -= cost
	data.rerolls += 1
	return true
end

-- Badges -----------------------------------------------------------------------

local function award(player: Player, data: Progression.Profile, key: string)
	local def = Badges.byKey[key]
	if not def or def.id == 0 or data.badges[key] then
		return
	end
	task.spawn(function()
		local ok, err = pcall(function()
			if not BadgeService:UserHasBadgeAsync(player.UserId, def.id) then
				BadgeService:AwardBadge(player.UserId, def.id)
			end
		end)
		if ok then
			data.badges[key] = true
		else
			warn(`[Emberkeep] Badge {key} failed:`, err)
		end
	end)
end

-- Daily leaderboard ------------------------------------------------------------

local function boardFor(seed: number): OrderedDataStore?
	local ok, store = pcall(function()
		return DataStoreService:GetOrderedDataStore(`EmberkeepDaily_{seed}`)
	end)
	return if ok then store else nil
end

function Retention.postDaily(player: Player, seed: number, score: number)
	task.spawn(function()
		local board = boardFor(seed)
		if not board then
			return
		end
		pcall(function()
			board:UpdateAsync(tostring(player.UserId), function(old: any)
				if type(old) == "number" and old >= score then
					return nil
				end
				return score
			end)
		end)
	end)
end

-- The top of a day's board: { { userId, score } }, best first.
function Retention.topDaily(seed: number, limit: number): { { userId: number, score: number } }
	local board = boardFor(seed)
	local out = {}
	if not board then
		return out
	end
	local ok, pages = pcall(function()
		return board:GetSortedAsync(false, limit)
	end)
	if ok and pages then
		for _, entry in (pages :: any):GetCurrentPage() do
			local id = tonumber(entry.key)
			if id then
				table.insert(out, { userId = id, score = entry.value })
			end
		end
	end
	return out
end

-- The board with names, cached for a minute so the Hearth's wall board and
-- every player's Events panel share one read.
local names: { [number]: string } = {}
local cache: { seed: number, at: number, rows: { { name: string, score: string } } }? = nil

function Retention.board(seed: number): { { name: string, score: string } }
	if cache and cache.seed == seed and os.clock() - cache.at < 60 then
		return cache.rows
	end
	local rows = {}
	for _, entry in Retention.topDaily(seed, 10) do
		if not names[entry.userId] then
			local ok, name = pcall(function()
				return Players:GetNameFromUserIdAsync(entry.userId)
			end)
			names[entry.userId] = if ok then name else "A climber"
		end
		table.insert(rows, { name = names[entry.userId], score = Daily.scoreText(entry.score) })
	end
	cache = { seed = seed, at = os.clock(), rows = rows }
	return rows
end

-- During a climb -----------------------------------------------------------------

-- Toasts quest progress as a climb goes: once at halfway and once when the
-- climb's numbers would finish a quest. `seen` remembers what was shown.
function Retention.live(player: Player, data: Progression.Profile, numbers: { [string]: number }, seen: { [string]: boolean })
	local level = levelOf(data)
	local lists = {}
	if level >= Quests.DAILY_LEVEL then
		table.insert(lists, data.quests)
	end
	if level >= Quests.WEEKLY_LEVEL then
		table.insert(lists, data.weekly)
	end
	for _, list in lists do
		for _, p in Quests.preview(list, numbers) do
			local key = `{p.quest.id}:{p.quest.need}`
			if p.finishes and not seen[key .. ":done"] then
				seen[key .. ":done"] = true
				seen[key .. ":half"] = true
				notify:FireClient(player, {
					title = "Quest done",
					line = `{Quests.text(p.quest)}. It pays when the climb ends.`,
					color = QUEST,
					kind = "small",
				})
			elseif
				not p.finishes
				and not seen[key .. ":half"]
				and p.quest.need >= 4
				and p.progress >= p.quest.need / 2
				and p.quest.progress < p.quest.need / 2
			then
				seen[key .. ":half"] = true
				notify:FireClient(player, {
					title = "Quest",
					line = `{Quests.text(p.quest)}: {p.progress}/{p.quest.need}`,
					color = QUEST,
					kind = "small",
				})
			end
		end
	end
end

-- After a climb ------------------------------------------------------------------

-- Before a climb's XP is added: First Light doubles the first climb each
-- day, and so do the welcome-back days (they do not stack).
function Retention.boost(data: Progression.Profile, reward: Progression.Reward, now: number)
	local today = Daily.dayOf(now)
	local firstLight = data.firstLightDay ~= today
	local boosted = data.boostUntil >= today
	local scale = Login.xpScale(firstLight, boosted)
	data.firstLightDay = today
	if scale > 1 then
		local extra = math.floor(reward.xp * (scale - 1) + 0.5)
		table.insert(
			reward.lines,
			{ label = if firstLight then "First Light: today's first climb" else "Welcome back: double XP", xp = extra }
		)
		reward.xp += extra
	end
end

-- Runs inside Profiles.grant: everything a finished climb changes on the
-- profile beyond XP and Embers. Returns lines for the results screen.
function Retention.afterClimb(player: Player, data: Progression.Profile, climb: Climb, now: number): { string }
	local lines = {}
	local today = Daily.dayOf(now)
	refreshQuests(player, data, now)
	-- The journal.
	for id in climb.reactionsSeen do
		data.reactions[id] = true
	end
	for _, id in climb.combos do
		data.combos[id] = true
	end
	for _, id in climb.floors do
		data.floors[id] = true
	end
	-- Kindling. The climb's heat came with the teleport, so it only counts
	-- up to what this climber has unlocked.
	local heat = math.min(climb.heat, data.heatUnlocked)
	if climb.won and not climb.daily and levelOf(data) >= Heat.LEVEL then
		data.heatBest = math.max(data.heatBest, heat)
		if heat == data.heatUnlocked and data.heatUnlocked < Heat.MAX then
			data.heatUnlocked += 1
			local level = Heat.LEVELS[data.heatUnlocked]
			table.insert(lines, `Heat {data.heatUnlocked} unlocked: {level.name}. {level.line}`)
		end
	end
	-- The daily climb.
	local numbers = table.clone(climb.numbers)
	numbers.wins = if climb.won then 1 else 0
	numbers.heatWins2 = if climb.won and heat >= 2 then 1 else 0
	numbers.partyClimbs = if climb.partySize > 1 then 1 else 0
	if climb.daily and climb.seed == Daily.seedOf(today) then
		numbers.dailyRuns = 1
		local score = Daily.score(climb.won, climb.floorsCleared, climb.roomsCleared, climb.kills, climb.seconds)
		if data.dailyDay ~= today then
			data.dailyDay = today
			data.dailyBest = 0
			data.dailyRuns = 0
			numbers.dailyDays = 1
		end
		if score > data.dailyBest then
			data.dailyBest = score
			table.insert(lines, `New daily best: {Daily.scoreText(score)}`)
		end
		data.dailyRuns += 1
		Retention.postDaily(player, climb.seed, score)
	end
	-- Quests: dailies first, since finishing them counts toward a weekly.
	local level = levelOf(data)
	local function pay(quest: Quests.Quest)
		local def = Quests.byId[quest.id]
		data.embers += def.embers
		data.xp += def.xp
		table.insert(lines, `Quest done: {Quests.text(quest)} (+{def.xp} XP, +{def.embers} Embers)`)
	end
	if level >= Quests.DAILY_LEVEL then
		local finished = Quests.advance(data.quests, numbers)
		for _, quest in finished do
			pay(quest)
		end
		numbers.dailyQuests = #finished
	end
	if level >= Quests.WEEKLY_LEVEL then
		for _, quest in Quests.advance(data.weekly, numbers) do
			pay(quest)
			Growth.journey(player, data, "weekly")
		end
	end
	-- Masteries, element wins and the Journey.
	for _, line in
		Growth.afterClimb(player, data, {
			won = climb.won,
			element = climb.element,
			pattern = climb.pattern,
			kills = climb.kills,
			floorsCleared = climb.floorsCleared,
			floorRooms = climb.floorRooms,
			bossesBeaten = climb.bossesBeaten,
			heat = heat,
			daily = climb.daily,
			partySize = climb.partySize,
		})
	do
		table.insert(lines, line)
	end
	-- Badges.
	for _, key in
		Badges.earned({
			won = climb.won,
			bossKilled = climb.bossKilled,
			floorsCleared = climb.floorsCleared,
			heat = heat,
			daily = climb.daily,
			partySize = climb.partySize,
			secrets = numbers.secrets or 0,
			bargains = numbers.bargains or 0,
			trialsWon = numbers.trialsWon or 0,
			reactionsKnown = count(data.reactions),
			relicsKnown = count(data.discovered),
			reactionsTotal = #Reactions.ORDER,
			relicsTotal = #Relics.list,
		})
	do
		award(player, data, key)
	end
	return lines
end

-- The journal's records, sent whole when asked for.
function Retention.journal(data: Progression.Profile)
	local discovered, combos, floors, reactions = {}, {}, {}, {}
	for id in data.discovered do
		table.insert(discovered, id)
	end
	for id in data.combos do
		table.insert(combos, id)
	end
	for id in data.floors do
		table.insert(floors, id)
	end
	for id in data.reactions do
		table.insert(reactions, id)
	end
	return {
		discovered = discovered,
		combos = combos,
		floors = floors,
		reactions = reactions,
		runs = data.runs,
		wins = data.wins,
		kills = data.kills,
		bossKills = data.bossKills,
		deepest = data.deepest,
		bestWinSeconds = data.bestWinSeconds,
		heatBest = data.heatBest,
	}
end

-- Settings a player may change, and how to clean each value.
Retention.SETTINGS = {
	shake = function(v: any)
		return if type(v) == "boolean" then v else nil
	end,
	numbers = function(v: any)
		return if type(v) == "boolean" then v else nil
	end,
	volume = function(v: any)
		return if type(v) == "number" and v == v then math.clamp(v, 0, 1) else nil
	end,
	sensitivity = function(v: any)
		return if type(v) == "number" and v == v then math.clamp(v, 0.4, 2.5) else nil
	end,
} :: { [string]: (any) -> any }

return Retention
