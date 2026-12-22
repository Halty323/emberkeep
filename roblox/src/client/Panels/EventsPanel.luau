--!nonstrict
-- The Events screen: everything that runs on the clock.
--   Now            Weekend Kindling, the week's twist, the community goal,
--                  what happens in the Hearth, news and reminders
--   Lantern Pass   the season's track and quests (PassTabs)
--   Gauntlet       this week's three twists, the chest and your best
--   Boards         the daily climb, the Gauntlet and the season's heat
--   a holiday      only while one is on (PassTabs)
-- Hearth stations open a tab by its number, so the order is fixed.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Calendar = require(Shared.Calendar)
local Climbs = require(Shared.Climbs)
local Community = require(Shared.Community)
local Cosmetics = require(Shared.Cosmetics)
local Daily = require(Shared.Daily)
local Gauntlet = require(Shared.Gauntlet)
local Leagues = require(Shared.Leagues)
local Net = require(Shared.Net)
local Twists = require(Shared.Twists)
local Wardrobe = require(Shared.Wardrobe)

local MetaState = require(script.Parent.Parent.MetaState)
local Outside = require(script.Parent.Parent.Outside)
local Ui = require(script.Parent.Parent.Ui)
local Panel = require(script.Parent.Panel)
local PassTabs = require(script.Parent.PassTabs)

local EventsPanel = {}

local C = Ui.colors
local DAILY = Climbs.MODES.daily.color
local HOLIDAY_TAB = 5
local player = Players.LocalPlayer

local function levelNow(): number
	return (player:GetAttribute("Level") :: number?) or 1
end

-- Now ---------------------------------------------------------------------------

local function goalCard(body: ScrollingFrame, now: number)
	local week = Daily.weekOf(Daily.dayOf(now))
	if ReplicatedStorage:GetAttribute("GoalWeek") ~= week then
		return -- the server has not read this week's count yet
	end
	local goal = Community.goalOf(week)
	local need = math.max(1, ReplicatedStorage:GetAttribute("GoalNeed") or goal.base)
	local total = ReplicatedStorage:GetAttribute("GoalTotal") or 0
	local card = Panel.card(body, Community.COLOR)
	Panel.heading(card, "This week, together").TextColor3 = Community.COLOR
	Panel.para(card, `<b>{Community.text(goal, need)}</b>. Every climb on every server counts.`, C.text)
	Panel.bar(card, total / need, Community.COLOR)
	local share = (MetaState.state or {}).community
	local mine = if share and share.week == week then share.amount else 0
	Panel.para(card, `{Community.number(total)} of {Community.number(need)} {goal.verb}. Your part: {Community.number(mine)}.`, C.text)
	Panel.para(
		card,
		if total >= need
			then "The goal is met! Everyone who helped is paid in the Hearth."
			else `When it is met, everyone who helped gets {Community.EMBERS} Embers and {Community.LIGHT} Light. It closes in {Daily.countdown(
				Daily.untilNextWeek(now)
			)}.`
	)
end

local function outsideCard(body: ScrollingFrame, now: number)
	local list = Outside.events()
	if #list > 0 then
		local card = Panel.card(body, C.curse)
		Panel.heading(card, "Coming up").TextColor3 = C.curse
		for _, e in list do
			local when = if e.started or e.starts <= now then "On now" else `In {Daily.countdown(e.starts - now)}`
			local right = Panel.person(card, e.title, if e.line ~= "" then `{when} · {e.line}` else when, nil, 170)
			Panel.button(right, if e.going then "You're going" else "Notify me", function()
				task.spawn(Outside.rsvp, e.id)
			end, { Size = UDim2.fromOffset(160, 34) })
		end
	end
	if Outside.canRemind() then
		local card = Panel.card(body)
		Panel.heading(card, "A reminder from Roblox")
		Panel.para(
			card,
			"If you like, Roblox can tell you when your streak is about to end or a new daily tower is up: one message a day at most, and none on days you have played.",
			C.text
		)
		Panel.button(card, "Remind me", Outside.remind, { Size = UDim2.fromOffset(200, 36), LayoutOrder = Panel.nextOrder(card) })
	end
end

local function buildNow(body: ScrollingFrame)
	local now = os.time()
	local news = Calendar.news(now)
	if news then
		local card = Panel.card(body, C.gold)
		Panel.heading(card, "News")
		-- Typed by the owner, so shown as it is, without markup.
		Panel.para(card, news, C.text).RichText = false
	end

	local kindling = Calendar.kindling(now)
	local kindle = Panel.card(body, Calendar.KINDLING_COLOR)
	Panel.heading(kindle, "Weekend Kindling").TextColor3 = Calendar.KINDLING_COLOR
	local extra = math.floor(Calendar.KINDLING_XP * 100 + 0.5)
	Panel.para(
		kindle,
		if kindling.on
			then `On now, for {Daily.countdown(kindling.left)}: every climb pays {extra}% more XP, and holiday tokens double.`
			else `From Friday 18:00 UTC to Sunday night, every climb pays {extra}% more XP, and holiday tokens double. It begins in {Daily.countdown(
				kindling.nextIn
			)}.`,
		C.text
	)

	local weekly = Twists.byId[Calendar.weeklyTwist(now) or ""]
	if weekly then
		local card = Panel.card(body, Twists.COLOR)
		Panel.heading(card, `The Weekly Twist: {weekly.name}`).TextColor3 = Twists.COLOR
		Panel.para(
			card,
			`{weekly.line} It holds on every Climb and Quick Climb, and changes in {Daily.countdown(Daily.untilNextWeek(now))}.`,
			C.text
		)
	end

	goalCard(body, now)

	local holiday = Calendar.holiday(now)
	if not holiday then
		local nextOne = Calendar.nextHoliday(now)
		local card = Panel.card(body, nextOne.def.color)
		Panel.heading(card, `Next holiday: {nextOne.def.name}`).TextColor3 = nextOne.def.color
		Panel.para(
			card,
			`It begins in {Daily.countdown(nextOne.starts - now)}, with its own quests, shop and a touch on the tower.`,
			C.text
		)
	end

	outsideCard(body, now)

	local hour = Wardrobe.clock(now)
	local happen = Panel.card(body, C.warm)
	Panel.heading(happen, "In the Hearth every hour").TextColor3 = C.warm
	Panel.para(
		happen,
		`<b>The Ember Shower</b>, on the hour: embers fall in the middle of the Hearth for two minutes. Each one you catch pays {Wardrobe.SHOWER_EMBERS} Embers. {if hour.shower
			then `Falling now, for {Daily.countdown(hour.showerLeft)}.`
			else `Next in {Daily.countdown(hour.showerNext)}.`}`,
		C.text
	)
	Panel.para(
		happen,
		`<b>The Wandering Pedlar</b>, at half past: a cart by the Market for ten minutes, with three rare cosmetics for Embers. {if hour.pedlar
			then `Here now, for {Daily.countdown(hour.pedlarLeft)}.`
			else `Next in {Daily.countdown(hour.pedlarNext)}.`}`,
		C.text
	)

	local clock = Panel.card(body)
	Panel.heading(clock, "On the clock")
	Panel.para(
		clock,
		`<b>Every day</b> at 00:00 UTC: a new daily tower, new daily quests, First Light and a free reroll. Next in {Daily.countdown(
			Daily.untilTomorrow(now)
		)}.`,
		C.text
	)
	Panel.para(
		clock,
		`<b>Every Monday</b>: a new Gauntlet, twist and community goal, new weekly quests and a fresh Ember Candle. Next in {Daily.countdown(
			Daily.untilNextWeek(now)
		)}.`,
		C.text
	)
end

-- The Gauntlet ---------------------------------------------------------------------

local function buildGauntlet(body: ScrollingFrame)
	local now = os.time()
	local g = Calendar.gauntlet(now)
	local s = MetaState.state or {}
	local record = s.gauntlet or { floors = 0, best = 0, runs = 0 }

	local card = Panel.card(body, Gauntlet.COLOR)
	Panel.heading(card, "The Weekly Gauntlet").TextColor3 = Gauntlet.COLOR
	Panel.para(
		card,
		`One tower and three twists, the same for everyone, at no heat. Try as often as you like: your best climb is the one that counts. A new one in {Daily.countdown(
			g.ends - now
		)}.`,
		C.text
	)
	for _, id in g.twists do
		Panel.para(card, `<b>{Twists.byId[id].name}.</b> {Twists.byId[id].line}`, Twists.COLOR)
	end
	if levelNow() < Gauntlet.LEVEL then
		Panel.para(card, `The Gauntlet opens at level {Gauntlet.LEVEL}.`, C.danger)
	else
		Panel.button(card, "Go to the Gauntlet pad", function()
			Net.event("Lobby"):FireServer("go", "gauntlet")
			Panel.close()
		end, { Size = UDim2.fromOffset(240, 38), LayoutOrder = Panel.nextOrder(card) })
	end

	local chest = Panel.card(body, C.gold)
	Panel.heading(chest, "This week's chest")
	Panel.para(
		chest,
		"It fills with the most floors you finish in one climb. Go higher later in the week and it pays the difference.",
		C.text
	)
	local row = Panel.row(chest, 66)
	Ui.list(row, Enum.FillDirection.Horizontal, 8)
	for n = 1, Gauntlet.FLOORS do
		local paid = n <= record.floors
		local gain = Gauntlet.gain(n - 1, n)
		local tile = Ui.frame(row, {
			Size = UDim2.new(1 / Gauntlet.FLOORS, -7, 1, 0),
			BackgroundColor3 = if paid then C.ring else C.shadow,
			BackgroundTransparency = 0.2,
			LayoutOrder = n,
		})
		Ui.corner(tile, 6)
		Ui.stroke(tile, if paid then C.ward else C.panelEdge, if paid then 2 else 1)
		for i, line in { `Floor {n}`, if paid then "Paid" else `{gain.embers} Embers`, if paid then "" else `{gain.light} Light` } do
			Ui.text(tile, line, if i == 1 then 16 else 14, if paid then C.ward elseif i == 1 then C.gold else C.text, {
				Position = UDim2.fromOffset(0, 4 + (i - 1) * 19),
				Size = UDim2.new(1, 0, 0, 19),
				TextXAlignment = Enum.TextXAlignment.Center,
				Font = if i == 1 then Ui.font else Ui.bodyFont,
			})
		end
	end
	if record.best > 0 then
		Panel.para(
			chest,
			`Your best this week: {Daily.scoreText(record.best)}, in {record.runs} climb{if record.runs == 1 then "" else "s"}.`,
			C.gold
		)
	else
		Panel.para(chest, "You have not climbed it yet this week.")
	end
	Panel.button(body, "See the board", function()
		EventsPanel.board("gauntlet")
	end, { Size = UDim2.fromOffset(200, 36), LayoutOrder = Panel.nextOrder(body) })
end

-- Boards ------------------------------------------------------------------------------

local BOARDS = {
	{
		id = "daily",
		name = "Daily climb",
		line = "Today's tower. Only the first climb of your day is scored. A win beats any fall, and a faster win beats a slower one.",
		color = DAILY,
	},
	{
		id = "gauntlet",
		name = "Gauntlet",
		line = "This week's tower. Your best climb of the week is the one that counts.",
		color = Gauntlet.COLOR,
	},
	{
		id = "raid",
		name = "Mythic raid",
		line = "The best time for each of this week's three Mythic wings, added up. The faster raid stands higher.",
		color = Color3.fromHex("cdb6ef"),
	},
	{
		id = "heat",
		name = "Highest heat",
		line = "The highest heat won this season, the faster climb first. All levels together.",
		color = Color3.fromHex("ff9a4a"),
	},
}
local which = 1
local league: string? = nil -- nil for the player's own

local function choices(card: Frame, list: { any }, chosen: string, pick: (number, string) -> ())
	local row = Panel.row(card, 36)
	Ui.list(row, Enum.FillDirection.Horizontal, 6)
	for i, entry in list do
		local b = Panel.button(row, entry.name, function()
			pick(i, entry.id)
			Panel.refresh()
		end, { Size = UDim2.fromOffset(170, 34), LayoutOrder = i })
		if entry.id == chosen then
			b.BackgroundColor3 = entry.color or C.gold
			b.TextColor3 = C.shadow
		end
	end
end

-- What the board pays when it closes, in words.
local function prizeLine(id: string): string?
	local prizes = Leagues.PRIZES[id]
	if not prizes then
		return nil
	end
	local function one(p): string
		local def = Cosmetics.byId[p.cosmetic]
		return `the nameplate {if def then def.name else p.cosmetic}, or {p.embers} Embers if you have it`
	end
	local text = `When it closes, the top tenth of each league earns {one(prizes.top10)}.`
	if prizes.top1 then
		text ..= ` The top hundredth also earns {one(prizes.top1)}.`
	end
	return text .. " You are paid in the Hearth."
end

local function buildBoards(body: ScrollingFrame)
	local now = os.time()
	local s = MetaState.state or {}
	local own = Leagues.of(levelNow())
	local def = BOARDS[which]
	local byLeague = def.id ~= "heat"
	local shown = Leagues.byId[league or ""] or own

	local card = Panel.card(body, def.color)
	choices(card, BOARDS, def.id, function(i)
		which = i
	end)
	if byLeague then
		choices(card, Leagues.list, shown.id, function(_, id)
			league = id
		end)
		Panel.para(card, `{shown.name}: {shown.line}.{if shown.id == own.id then " This is yours." else ""}`, C.gold)
	end
	Panel.para(card, def.line, C.text)

	local rows = MetaState.board(def.id, if byLeague then shown.id else own.id)
	if not rows then
		Panel.para(card, "Reading the board...")
	elseif #rows == 0 then
		Panel.para(card, "Nobody is on it yet. Be the first.")
	else
		for i, entry in rows do
			local me = entry.userId == player.UserId
			local line = Panel.row(card, 22)
			Ui.text(line, `{i}.  {entry.name}`, 16, if me then C.warm elseif i <= 3 then C.gold else C.text, {
				Size = UDim2.new(0.55, 0, 1, 0),
				TextTruncate = Enum.TextTruncate.AtEnd,
			})
			Ui.text(line, entry.score, 16, if me then C.warm else C.muted, {
				Position = UDim2.fromScale(0.55, 0),
				Size = UDim2.new(0.45, 0, 1, 0),
				TextXAlignment = Enum.TextXAlignment.Right,
				Font = Ui.bodyFont,
			})
		end
	end
	local best = if def.id == "daily" then s.dailyBest or 0 elseif def.id == "gauntlet" then (s.gauntlet or {}).best or 0 else 0
	if best > 0 then
		Panel.para(card, `Yours: {Daily.scoreText(best)}`, C.warm)
	end
	local closes = if def.id == "daily"
		then Daily.untilTomorrow(now)
		elseif def.id == "gauntlet" or def.id == "raid" then Daily.untilNextWeek(now)
		else Calendar.season(now).ends - now
	Panel.para(card, `It closes in {Daily.countdown(closes)}. {prizeLine(def.id) or ""}`)
end

-- Opening -------------------------------------------------------------------------------

function EventsPanel.open(tab: number?)
	Outside.read()
	PassTabs.reset()
	local tabs = {
		{ name = "Now", build = buildNow },
		{ name = "Lantern Pass", build = PassTabs.pass },
		{ name = "Gauntlet", build = buildGauntlet },
		{ name = "Boards", build = buildBoards },
	}
	local holiday = Calendar.holiday(os.time())
	if holiday then
		table.insert(tabs, { name = holiday.def.name, build = PassTabs.holiday })
	elseif tab == HOLIDAY_TAB then
		tab = 1
	end
	local waiting = MetaState.waiting().events == true
	Panel.open({ key = "events", title = "Events", tab = tab or (if waiting then 2 else 1), tabs = tabs })
end

-- Shows one of the boards.
function EventsPanel.board(id: string)
	for i, def in BOARDS do
		if def.id == id then
			which = i
		end
	end
	if Panel.current() == "events" then
		Panel.showTab(4)
	else
		EventsPanel.open(4)
	end
end

function EventsPanel.start()
	Outside.changed:Connect(function()
		if Panel.current() == "events" then
			Panel.refresh()
		end
	end)
end

return EventsPanel
