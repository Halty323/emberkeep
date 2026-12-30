--!strict
-- What brings players back, on the server: the Ember Calendar and login
-- streak, First Light and the welcome-back boost, daily and weekly quests,
-- the daily climb and the Gauntlet, the Lantern Pass, holidays, heat
-- unlocks, the journal's records, badges, and saved settings.
--
-- Profiles calls `loaded` when a profile arrives, `boost` and
-- `afterClimb` inside a climb's payout, and the Meta actions (claim a box,
-- reroll a quest) when a player asks. This module never saves: whoever
-- calls it marks the profile dirty.

local BadgeService = game:GetService("BadgeService")

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Badges = require(Shared.Badges)
local Calendar = require(Shared.Calendar)
local Climbs = require(Shared.Climbs)
local Cosmetics = require(Shared.Cosmetics)
local Daily = require(Shared.Daily)
local Gauntlet = require(Shared.Gauntlet)
local Goals = require(Shared.Goals)
local Heat = require(Shared.Heat)
local Holidays = require(Shared.Holidays)
local Keeper = require(Shared.Keeper)
local Leagues = require(Shared.Leagues)
local Login = require(Shared.Login)
local Net = require(Shared.Net)
local Paintings = require(Shared.Paintings)
local Progression = require(Shared.Progression)
local Quests = require(Shared.Quests)
local Raids = require(Shared.Raids)
local Reactions = require(Shared.Reactions)
local Relics = require(Shared.Relics)
local Season = require(Shared.Season)

local Boards = require(script.Parent.Boards)
local CommunityGoal = require(script.Parent.CommunityGoal)
local Growth = require(script.Parent.Growth)
local LiveOps = require(script.Parent.LiveOps)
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
	mode: string,
	fromStart: boolean, -- there from the first floor: only those climbs are scored
	scoring: boolean, -- this climb already spent the day's scored attempt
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
	raid: { difficulty: string, wing: number, seconds: number, party: number }?, -- the wing just cleared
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
	return { heatUnlocked = data.heatUnlocked, level = levelOf(data) }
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

-- What Lantern Pass tiers held, put on the profile. Returns it in words.
local function take(data: Progression.Profile, rewards: { Season.Reward }): string
	local embers, glimmers = 0, 0
	local parts = {}
	for _, r in rewards do
		embers += r.embers
		glimmers += r.glimmers
		if r.cosmetic then
			local before = data.embers
			local name = give(data, r.cosmetic)
			if name then
				table.insert(parts, name)
			else
				-- Already owned: `give` paid Embers, which the line counts.
				embers += data.embers - before
				data.embers = before
			end
		end
	end
	data.embers += embers
	data.glimmers += glimmers
	if glimmers > 0 then
		table.insert(parts, `{glimmers} Glimmers`)
	end
	if embers > 0 then
		table.insert(parts, `{embers} Embers`)
	end
	return table.concat(parts, ", ")
end

-- A new season or holiday: what the last one still held is handed over.
-- Returns true if anything changed.
local function refreshEvents(player: Player, data: Progression.Profile, now: number): boolean
	local changed = false
	local season = Calendar.season(now)
	if data.season.number ~= season.number then
		local old = Season.defOf(data.season.number)
		local record, left = Season.roll(data.season, season.number)
		data.season = record
		changed = true
		if #left > 0 then
			local got = take(data, left)
			tell(player, 9, `{old.name} has ended`, `Left on your Lantern Pass: {got}.`, old.color)
		end
	end
	-- A holiday closes only when the calendar is sure it has: not while the
	-- owner has it on hold, nor before the server has read the owner's record.
	if LiveOps.ready(0) and Calendar.live.holiday ~= "none" then
		local holiday = Calendar.holiday(now)
		local old = Holidays.defOf(data.holiday.run)
		local record, embers = Holidays.roll(data.holiday, if holiday then holiday.run else nil)
		if record ~= data.holiday then
			data.holiday = record
			data.embers += embers
			changed = true
			if old and embers > 0 then
				tell(
					player,
					9,
					`{old.name} is over`,
					`Your last {old.tokens} turned into {embers} Embers. It comes back next year.`,
					old.color
				)
			end
			if holiday then
				tell(player, 14, holiday.def.name, `{holiday.def.line} See Events for its quests and shop.`, holiday.def.color)
			end
		end
	end
	return changed
end

-- On every profile load: the streak pays once a day, the calendar has a
-- new box, quests roll over. Returns true if the profile changed.
function Retention.loaded(player: Player, data: Progression.Profile, now: number): boolean
	local today = Daily.dayOf(now)
	local changed = refreshQuests(player, data, now)
	changed = refreshEvents(player, data, now) or changed
	changed = Paintings.settle(data :: any) or changed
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
		rerollTokens = data.rerollTokens,
		founder = data.founder,
		keeper = data.keeper,
		paintings = data.paintings,
		embers = data.embers,
		glimmers = data.glimmers,
		heatUnlocked = data.heatUnlocked,
		dailyBest = if data.dailyDay == today then data.dailyBest else 0,
		dailyScored = data.dailyScored == today,
		gauntlet = Gauntlet.clean(table.clone(data.gauntlet) :: any, Daily.weekOf(today)),
		season = data.season,
		holiday = data.holiday,
		community = data.community,
		raid = Raids.clean(data.raid, Daily.weekOf(today)),
		owned = owned,
		waking = data.waking,
		deeds = data.deeds,
		folk = data.folk,
		calling = data.calling,
		wins = data.wins,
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
	local raid = nil
	if level >= Raids.LEVEL then
		local record = Raids.clean(data.raid, Daily.weekOf(today))
		local wings = 0
		for wing = 1, Raids.WINGS do
			wings += if Raids.did(record, "normal", wing) then 0 else 1
		end
		raid = { wings = wings, marks = Raids.marksLeft(record, "normal") }
	end
	return Goals.next({
		boxReady = data.calendarDay ~= today,
		freePoints = math.max(0, Growth.points(data) - Tree.spent(Growth.treeSet(data))),
		level = level,
		xpInto = into,
		xpNeed = need,
		quests = quests,
		journey = if step then { text = step.text, hint = step.hint } else nil,
		tiers = Season.waiting(data.season),
		raid = raid,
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
	player:SetAttribute("Tokens", data.holiday.tokens)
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
		sound = "gift",
		color = CALENDAR,
		kind = "banner",
	})
	return { op = "claimed", number = box.number, embers = embers, glimmers = glimmers, cosmetic = cosmetic }
end

-- Collects every Lantern Pass tier reached. Returns true if any were.
function Retention.collectPass(player: Player, data: Progression.Profile): boolean
	local def = Season.defOf(data.season.number)
	local rewards = Season.collect(data.season, def)
	if #rewards == 0 then
		return false
	end
	local got = take(data, rewards)
	local last = rewards[#rewards].tier
	notify:FireClient(player, {
		title = if #rewards == 1 then `Lantern Pass, tier {last}` else `Lantern Pass, tiers {rewards[1].tier} to {last}`,
		line = `{got}.`,
		sound = "gift",
		color = def.color,
		kind = "banner",
	})
	return true
end

-- Opens this season's premium track, however it was paid for, and gives its
-- first look. False if it is open already.
function Retention.openPremium(player: Player, data: Progression.Profile, now: number): boolean
	refreshEvents(player, data, now)
	if not Season.buyPremium(data.season) then
		return false
	end
	local def = Season.defOf(data.season.number)
	local name = give(data, def.premium[1])
	tell(
		player,
		0,
		"The premium Lantern Pass is yours",
		`{if name then `{name} is in your Satchel. ` else ""}{Season.waiting(data.season)} tiers wait in Events, under Lantern Pass.`,
		def.color
	)
	return true
end

-- Swaps one unfinished quest. The first reroll each day is free; later
-- ones use a reroll bought in the shop, or cost Embers. Returns true if it happened.
function Retention.reroll(player: Player, data: Progression.Profile, weekly: boolean, index: number, now: number): boolean
	local today = Daily.dayOf(now)
	if data.rerollDay ~= today then
		data.rerollDay = today
		data.rerolls = 0
	end
	local token = data.rerolls > 0 and data.rerollTokens > 0
	local cost = if data.rerolls == 0 or token then 0 else Quests.REROLL_EMBERS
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
	data.rerollTokens -= if token then 1 else 0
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
				BadgeService:AwardBadgeAsync(player.UserId, def.id)
			end
		end)
		if ok then
			data.badges[key] = true
		else
			warn(`[Emberkeep] Badge {key} failed:`, err)
		end
	end)
end

-- Paintings ---------------------------------------------------------------------

-- Someone looks at a painting: what their screen shows.
function Retention.lookAt(player: Player, data: Progression.Profile, id: string): { [string]: any }
	local first, finished = Paintings.look(data :: any, id)
	if finished then
		tell(
			player,
			3,
			"Every painting in the tower",
			`A gift for the last one: the {Cosmetics.byId[Paintings.PRIZE].name} nameplate. It is in your Satchel.`,
			GOLD
		)
	end
	if Paintings.found(data.paintings) == #Paintings.list then
		award(player, data, "paintings")
	end
	return { id = id, embers = if first then Paintings.EMBERS else 0, found = Paintings.found(data.paintings) }
end

-- Leaderboards -----------------------------------------------------------------

-- A board for the Events screen and the Hearth's wall: the daily climb's,
-- the Gauntlet's, or the season's highest heat. Yields.
function Retention.board(which: string, league: string, now: number): { Boards.Row }
	if which == "gauntlet" then
		return Boards.top(Boards.gauntlet(Calendar.gauntlet(now).week, league), Daily.scoreText)
	elseif which == "raid" then
		return Boards.top(Boards.raid(Calendar.raid(now).week, league), Raids.scoreText)
	elseif which == "heat" then
		return Boards.top(Boards.heat(Calendar.season(now).number), Leagues.heatText)
	end
	return Boards.top(Boards.daily(Daily.seedOf(Daily.dayOf(now)), league), Daily.scoreText)
end

-- The day's one scored climb is spent on reaching the second floor, so
-- leaving a climb that is going badly does not buy another try. Returns true
-- if this climb is the one that counts.
function Retention.spendDaily(data: Progression.Profile, seed: number, now: number): boolean
	local day = Calendar.openDay(seed, now)
	if not day or data.dailyScored == day then
		return false
	end
	data.dailyScored = day
	return true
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
					sound = "quest",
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
-- A Hearth Keeper's tenth more Embers goes on here too.
function Retention.boost(data: Progression.Profile, reward: Progression.Reward, now: number, keeper: boolean?)
	local today = Daily.dayOf(now)
	local firstLight = data.firstLightDay ~= today
	local boosted = data.boostUntil >= today
	local scale = Login.xpScale(firstLight, boosted)
	data.firstLightDay = today
	local climbed = reward.xp
	if Calendar.kindling(now).on then
		-- Added beside First Light, not multiplied by it.
		local extra = math.floor(climbed * Calendar.KINDLING_XP + 0.5)
		table.insert(reward.lines, { label = "Weekend Kindling", xp = extra })
		reward.xp += extra
	end
	if scale > 1 then
		local extra = math.floor(climbed * (scale - 1) + 0.5)
		table.insert(
			reward.lines,
			{ label = if firstLight then "First Light: today's first climb" else "Welcome back: double XP", xp = extra }
		)
		reward.xp += extra
	end
	if keeper then
		local more = Keeper.embers(reward.embers)
		if more > 0 then
			table.insert(reward.lines, { label = Keeper.NAME, xp = 0, embers = more })
			reward.embers += more
		end
	end
end

-- Runs inside Profiles.grant: everything a finished climb changes on the
-- profile beyond XP and Embers. Returns lines for the results screen.
function Retention.afterClimb(player: Player, data: Progression.Profile, climb: Climb, now: number): { string }
	local lines = {}
	refreshQuests(player, data, now)
	refreshEvents(player, data, now)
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
	if climb.won and climb.mode == "climb" and levelOf(data) >= Heat.LEVEL then
		data.heatBest = math.max(data.heatBest, heat)
		if heat == data.heatUnlocked and data.heatUnlocked < Heat.MAX then
			data.heatUnlocked += 1
			local level = Heat.LEVELS[data.heatUnlocked]
			table.insert(lines, `Heat {data.heatUnlocked} unlocked: {level.name}. {level.line}`)
		end
	end
	local numbers = table.clone(climb.numbers)
	numbers.wins = if climb.won then 1 else 0
	numbers.heatWins2 = if climb.won and heat >= 2 then 1 else 0
	numbers.partyClimbs = if climb.partySize > 1 then 1 else 0
	local light = data.season.light
	local score = Daily.score(climb.won, climb.floorsCleared, climb.roomsCleared, climb.kills, climb.seconds)
	local league = Leagues.of(levelOf(data))
	local grace = Calendar.GRACE + 300 -- and a little for the last scores to be written
	-- The daily climb: the first of the day is the one on the board.
	local day = if climb.daily and climb.fromStart then Calendar.openDay(climb.seed, now) else nil
	if day and data.dailyDay <= day then
		numbers.dailyRuns = 1
		if data.dailyDay ~= day then
			data.dailyDay = day
			data.dailyBest = 0
			data.dailyRuns = 0
			numbers.dailyDays = 1
		end
		data.dailyRuns += 1
		if climb.scoring or Retention.spendDaily(data, climb.seed, now) then
			data.dailyBest = score
			table.insert(lines, `On today's {league.name} board: {Daily.scoreText(score)}`)
			Boards.enter(player, data, "daily", Boards.daily(climb.seed, league.id), score, (day + 1) * 86400 + grace)
		else
			table.insert(lines, `A practice climb: {Daily.scoreText(score)}. Today's first climb is the one on the board.`)
		end
	end
	-- The Gauntlet: the best climb of the week.
	local gauntlet = if climb.mode == "gauntlet" and climb.fromStart then Calendar.openGauntlet(climb.seed, now) else nil
	if gauntlet and data.gauntlet.week <= gauntlet.week then
		data.gauntlet = Gauntlet.clean(data.gauntlet, gauntlet.week)
		local record = data.gauntlet
		numbers.gauntletFloors = climb.floorsCleared
		record.runs += 1
		if score > record.best then
			record.best = score
			table.insert(lines, `Your best Gauntlet this week: {Daily.scoreText(score)}`)
			Boards.enter(player, data, "gauntlet", Boards.gauntlet(gauntlet.week, league.id), score, gauntlet.ends + grace)
		end
		local gain = Gauntlet.gain(record.floors, climb.floorsCleared)
		if gain.embers > 0 then
			record.floors = climb.floorsCleared
			data.embers += gain.embers
			Season.addLight(data.season, gain.light)
			table.insert(
				lines,
				`Gauntlet chest, {record.floors} floor{if record.floors == 1 then "" else "s"}: +{gain.embers} Embers and +{gain.light} Light`
			)
		end
		if climb.floorsCleared >= 1 then
			Growth.journey(player, data, "gauntlet")
		end
	end
	-- A raid's wing.
	local raid = climb.raid
	if raid then
		local week = Calendar.raid(now)
		data.raid = Raids.clean(data.raid, week.week)
		local def = Raids.byId[raid.difficulty]
		local clear = Raids.finishWing(data.raid, raid.difficulty, raid.wing, raid.seconds)
		if clear.marks > 0 then
			data.marks += clear.marks
			table.insert(lines, `Wing {raid.wing} on {def.name}, this week's first clear: +{clear.marks} Marks`)
		end
		if clear.fresh then
			Season.addLight(data.season, Raids.WING_LIGHT)
		end
		for _, id in clear.firsts do
			table.insert(lines, `{Raids.NAME} cleared on {Raids.byId[id].name}: +{Raids.TREE_POINTS} Ember Tree points`)
		end
		-- A raid that ran past Monday's change of week had last week's books
		-- and affix: its time belongs to neither board.
		if clear.total and raid.party >= Raids.MIN_PARTY and climb.seed == week.seed then
			table.insert(lines, `Your best {def.name} time this week: {Raids.clock(clear.total)}`)
			Boards.enter(player, data, "raid", Boards.raid(week.week, league.id), Raids.score(clear.total), week.ends + grace)
		end
	end
	-- The season's highest heat.
	if climb.won and climb.mode == "climb" and climb.fromStart and heat > 0 then
		task.spawn(Boards.post, Boards.heat(Calendar.season(now).number), player.UserId, Leagues.heatScore(heat, climb.seconds))
	end
	CommunityGoal.add(player, data, climb.numbers)
	-- Quests: dailies first, since finishing them counts toward a weekly.
	local level = levelOf(data)
	local function pay(quest: Quests.Quest, worth: number)
		local def = Quests.byId[quest.id]
		Season.addLight(data.season, worth)
		data.embers += def.embers
		data.xp += def.xp
		table.insert(lines, `Quest done: {Quests.text(quest)} (+{def.xp} XP, +{def.embers} Embers)`)
	end
	if level >= Quests.DAILY_LEVEL then
		local finished = Quests.advance(data.quests, numbers)
		for _, quest in finished do
			pay(quest, Season.DAILY_LIGHT)
		end
		numbers.dailyQuests = #finished
	end
	if level >= Quests.WEEKLY_LEVEL then
		for _, quest in Quests.advance(data.weekly, numbers) do
			pay(quest, Season.WEEKLY_LIGHT)
			Growth.journey(player, data, "weekly")
		end
	end
	-- The season's quests and the Lantern Pass.
	local season = Season.defOf(data.season.number)
	local done = Season.advance(data.season, season, numbers)
	for _, quest in done.finished do
		table.insert(lines, `Season quest done: {Season.text(quest)} (+{Season.QUEST_LIGHT} Light)`)
	end
	if done.all then
		local name = give(data, season.questReward)
		table.insert(lines, `Every quest of {season.name} done: {name or "Embers"}`)
	end
	if data.season.light > light then
		table.insert(lines, `Lantern Pass: +{data.season.light - light} Light, tier {Season.tier(data.season)}`)
	end
	-- The holiday's tokens and quests.
	local holiday = Holidays.defOf(data.holiday.run)
	if holiday then
		local found =
			Holidays.tokens({ rooms = climb.roomsCleared, bosses = numbers.bossKills or 0, won = climb.won }, Calendar.kindling(now).on)
		if found > 0 then
			data.holiday.tokens += found
			table.insert(lines, `{holiday.name}: +{found} {if found == 1 then holiday.token else holiday.tokens}`)
		end
		for _, quest in Holidays.advance(data.holiday, holiday, numbers) do
			table.insert(lines, `{holiday.name} quest done: {Holidays.text(quest)} (+{Holidays.QUEST_TOKENS} {holiday.tokens})`)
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
			relicsKnown = Relics.journalFound(data.discovered),
			raids = data.raid.firsts,
			reactionsTotal = #Reactions.ORDER,
			relicsTotal = Relics.journalCount(),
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
	music = function(v: any)
		return if type(v) == "number" and v == v then math.clamp(v, 0, 1) else nil
	end,
	sensitivity = function(v: any)
		return if type(v) == "number" and v == v then math.clamp(v, 0.4, 2.5) else nil
	end,
} :: { [string]: (any) -> any }

return Retention
