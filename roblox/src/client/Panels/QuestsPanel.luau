--!nonstrict
-- The Quests screen: today's three quests and the streak, this week's
-- five, and the Ember Calendar's 28 boxes.

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Cosmetics = require(Shared.Cosmetics)
local Daily = require(Shared.Daily)
local Journey = require(Shared.Journey)
local Login = require(Shared.Login)
local Quests = require(Shared.Quests)
local Season = require(Shared.Season)

local MetaState = require(script.Parent.Parent.MetaState)
local Purchases = require(script.Parent.Parent.Purchases)
local Ui = require(script.Parent.Parent.Ui)
local Panel = require(script.Parent.Panel)

local QuestsPanel = {}

local C = Ui.colors
local CALENDAR = Color3.fromHex("ffb14e")
local DONE = C.ward

local function questCard(body: ScrollingFrame, quest, index: number, weekly: boolean, s)
	local def = Quests.byId[quest.id]
	if not def then
		return
	end
	local card = Panel.card(body, if quest.done then DONE else nil)
	local top = Panel.row(card, 24)
	Ui.text(top, Quests.text(quest), 18, if quest.done then DONE else C.text, { Size = UDim2.new(1, -260, 1, 0) })
	Ui.text(
		top,
		`+{def.xp} XP · +{def.embers} Embers · +{if weekly then Season.WEEKLY_LIGHT else Season.DAILY_LIGHT} Light`,
		15,
		C.gold,
		{
			AnchorPoint = Vector2.new(1, 0),
			Position = UDim2.fromScale(1, 0),
			Size = UDim2.fromOffset(255, 24),
			TextXAlignment = Enum.TextXAlignment.Right,
			Font = Ui.bodyFont,
		}
	)
	Panel.bar(card, quest.progress / math.max(1, quest.need), if quest.done then DONE else C.gold)
	local bottom = Panel.row(card, 30)
	Ui.text(bottom, if quest.done then "Done" else `{quest.progress} / {quest.need}`, 15, C.muted, {
		Size = UDim2.new(1, -160, 1, 0),
		Font = Ui.bodyFont,
	})
	if not quest.done then
		local tokens = s.rerollTokens or 0
		local label = if s.freeReroll
			then "Reroll (free)"
			elseif tokens > 0 then `Reroll ({tokens} left)`
			else `Reroll ({Quests.REROLL_EMBERS} Embers)`
		Panel.button(bottom, label, function()
			MetaState.reroll(weekly, index)
		end, {
			AnchorPoint = Vector2.new(1, 0),
			Position = UDim2.fromScale(1, 0),
			Size = UDim2.fromOffset(160, 28),
			TextSize = 14,
		}, s.freeReroll or tokens > 0 or (s.embers or 0) >= Quests.REROLL_EMBERS)
	end
end

-- More rerolls, once the day's free one is used: a video where Roblox has
-- one, or the smallest thing in the shop.
local function moreRerolls(body: ScrollingFrame, s)
	if s.freeReroll or (s.rerollTokens or 0) > 0 then
		return
	end
	local ready, price = Purchases.video(), Purchases.price("quest_reroll")
	if not ready and not price then
		return
	end
	local row = Panel.row(body, 34)
	Ui.list(row, Enum.FillDirection.Horizontal, 8)
	if ready then
		Panel.button(row, "Watch a video for one quest reroll", Purchases.watch, {
			Size = UDim2.fromOffset(300, 32),
			TextSize = 15,
			LayoutOrder = 1,
		})
	end
	if price then
		Panel.button(row, `One quest reroll · {price}`, function()
			Purchases.buy("quest_reroll")
		end, { Size = UDim2.fromOffset(260, 32), TextSize = 15, LayoutOrder = 2 })
	end
end

-- The next Journey step, at the top of Today.
local function journeyCard(body: ScrollingFrame, s)
	local step = Journey.next(s.journey or {})
	if not step then
		return
	end
	local card = Panel.card(body, C.warm)
	Panel.heading(card, `Journey: {step.text}`).TextColor3 = C.warm
	Panel.para(card, step.hint)
end

local function buildToday(body: ScrollingFrame)
	local s = MetaState.state
	if not s then
		Panel.para(body, "Reading your quests...")
		return
	end
	local now = os.time()
	journeyCard(body, s)
	local streak = Panel.card(body, C.gold)
	Panel.heading(streak, `Day {s.streak} of your streak`)
	Panel.para(
		streak,
		`Each day in a row pays more Embers, up to {Login.STREAK_EMBERS[#Login.STREAK_EMBERS]} on day 7. `
			.. (
				if s.candleReady
					then "This week's Ember Candle is ready: it will save one missed day by itself."
					else "This week's Ember Candle has burned; a new one comes on Monday."
			),
		C.text
	)
	if s.boostDays > 0 then
		Panel.para(streak, `Welcome back: double XP for {s.boostDays} more day{if s.boostDays == 1 then "" else "s"}.`, C.gold)
	elseif s.firstLight then
		Panel.para(streak, "First Light: your first climb today pays double XP.", C.gold)
	end
	if s.level < Quests.DAILY_LEVEL then
		Panel.para(body, `Daily quests open at level {Quests.DAILY_LEVEL}. Every climb pays XP, win or lose.`)
		return
	end
	Panel.heading(body, "Today's quests")
	for i, quest in s.daily do
		questCard(body, quest, i, false, s)
	end
	moreRerolls(body, s)
	Panel.para(body, `New quests in {Daily.countdown(Daily.untilTomorrow(now))}. One reroll a day is free.`)
end

local function buildWeek(body: ScrollingFrame)
	local s = MetaState.state
	if not s then
		Panel.para(body, "Reading your quests...")
		return
	end
	if s.level < Quests.WEEKLY_LEVEL then
		Panel.para(body, `Weekly quests open at level {Quests.WEEKLY_LEVEL}. They pay 600 XP each.`)
		return
	end
	Panel.heading(body, "This week's quests")
	for i, quest in s.weekly do
		questCard(body, quest, i, true, s)
	end
	moreRerolls(body, s)
	Panel.para(body, `New weekly quests in {Daily.countdown(Daily.untilNextWeek(os.time()))}, on Monday.`)
end

local function boxLine(box): string
	if box.cosmetic then
		local def = Cosmetics.byId[box.cosmetic]
		local name = if def then def.name else box.cosmetic
		return if box.glimmers > 0 then `{name}\n+{box.glimmers} Glimmers` else name
	end
	return `{box.embers} Embers`
end

local function buildCalendar(body: ScrollingFrame)
	local s = MetaState.state
	if not s then
		Panel.para(body, "Reading your calendar...")
		return
	end
	local opened = s.boxesOpened
	-- Show the month the next box is in, or the one just finished today.
	local focus = if s.boxReady then opened + 1 else math.max(1, opened)
	local cycle = (focus - 1) // Login.BOXES + 1
	local first = (cycle - 1) * Login.BOXES + 1
	Panel.para(
		body,
		`Month {cycle} of the Ember Calendar. Each day you come back opens the next box, so a missed day loses nothing.`,
		C.text
	)
	local grid = Ui.frame(body, {
		BackgroundTransparency = 1,
		Size = UDim2.new(1, 0, 0, 4 * 78),
		LayoutOrder = Panel.nextOrder(body),
	})
	local layout = Instance.new("UIGridLayout")
	layout.CellSize = UDim2.new(1 / 7, -6, 0, 72)
	layout.CellPadding = UDim2.fromOffset(6, 6)
	layout.SortOrder = Enum.SortOrder.LayoutOrder
	layout.Parent = grid
	for n = first, first + Login.BOXES - 1 do
		local box = Login.box(n)
		local isOpen = n <= opened
		local isNext = n == opened + 1 and s.boxReady
		local special = box.cosmetic ~= nil
		local rarity = if special and Cosmetics.byId[box.cosmetic] then Cosmetics.byId[box.cosmetic].rarity else nil
		local edge = if isNext then CALENDAR elseif rarity then Cosmetics.RARITY_COLOR[rarity] else C.panelEdge
		local tile = Ui.frame(grid, {
			BackgroundColor3 = if isOpen then C.ring else C.shadow,
			BackgroundTransparency = if isOpen then 0.4 else 0.15,
			LayoutOrder = n,
		})
		Ui.corner(tile, 6)
		Ui.stroke(tile, edge, if isNext then 2.5 else 1)
		Ui.text(tile, tostring(box.day), 14, if isNext then CALENDAR else C.muted, {
			Position = UDim2.fromOffset(6, 2),
			Size = UDim2.fromOffset(30, 16),
		})
		Ui.text(tile, if isOpen then "Opened" else boxLine(box), 12, if isOpen then C.muted elseif special then edge else C.text, {
			Position = UDim2.fromOffset(4, 20),
			Size = UDim2.new(1, -8, 1, -22),
			TextWrapped = true,
			TextXAlignment = Enum.TextXAlignment.Center,
			TextYAlignment = Enum.TextYAlignment.Center,
			Font = Ui.bodyFont,
		})
	end
	if s.boxReady then
		local box = Login.box(opened + 1)
		Panel.button(body, `Open box {box.day}`, function()
			MetaState.claim()
		end, { Size = UDim2.fromOffset(220, 40), LayoutOrder = Panel.nextOrder(body), BackgroundColor3 = Color3.fromHex("7a5a2e") })
	else
		Panel.para(body, `Today's box is open. The next one waits in {Daily.countdown(Daily.untilTomorrow(os.time()))}.`)
	end
	Panel.para(body, "Day 7, 14, 21 and 28 hold cosmetics, and day 28 adds 50 Glimmers. Each month brings new ones.")
end

local function buildJourney(body: ScrollingFrame)
	local s = MetaState.state
	if not s then
		Panel.para(body, "Reading your Journey...")
		return
	end
	local done = s.journey or {}
	local n, total = Journey.counts(done)
	Panel.para(
		body,
		`Your first steps, one at a time: {n} of {total} done. Each pays {Journey.STEP_EMBERS} Embers, and finishing all twelve pays a lantern and the title Wayfinder.`,
		C.text
	)
	for _, step in Journey.STEPS do
		if not step.ready then
			continue
		end
		local isDone = done[step.id] == true
		local card = Panel.card(body, if isDone then DONE else nil)
		Ui.text(card, (if isDone then "Done: " else "") .. step.text, 17, if isDone then DONE else C.text, {
			LayoutOrder = Panel.nextOrder(card),
		})
		if not isDone then
			Panel.para(card, step.hint)
		end
	end
	local later = total < #Journey.STEPS
	if later then
		Panel.para(body, "More steps join as new parts of the game arrive.")
	end
end

function QuestsPanel.open(tab: number?)
	local s = MetaState.state
	Panel.open({
		key = "quests",
		title = "Quests",
		-- Open on the calendar while today's box waits.
		tab = tab or (if s and s.boxReady then 3 else 1),
		tabs = {
			{ name = "Today", build = buildToday },
			{ name = "This week", build = buildWeek },
			{ name = "Calendar", build = buildCalendar },
			{ name = "Journey", build = buildJourney },
		},
	})
end

return QuestsPanel
