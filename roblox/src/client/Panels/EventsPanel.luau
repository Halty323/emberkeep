--!nonstrict
-- The Events screen: what runs on the clock. Today it holds the daily
-- climb's board and when the daily and weekly resets come; the events
-- update adds the Gauntlet, the Weekly Twist and seasons here.

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Daily = require(Shared.Daily)
local Wardrobe = require(Shared.Wardrobe)

local MetaState = require(script.Parent.Parent.MetaState)
local Ui = require(script.Parent.Parent.Ui)
local Panel = require(script.Parent.Panel)

local EventsPanel = {}

local C = Ui.colors
local DAILY = Color3.fromHex("9fd3ff")

local function buildNow(body: ScrollingFrame)
	local now = os.time()
	local today = Daily.dayOf(now)
	local s = MetaState.state or {}

	local board = Panel.card(body, DAILY)
	Panel.heading(board, `Today's climb · {Daily.label(today)}`).TextColor3 = DAILY
	Panel.para(
		board,
		"One tower for everyone, the same seed on every server. A win beats any fall, and a faster win beats a slower one.",
		C.text
	)
	local rows = MetaState.board and MetaState.board.day == today and MetaState.board.rows
	if not rows then
		Panel.para(board, "Reading the board...")
	elseif #rows == 0 then
		Panel.para(board, "Nobody has climbed it yet today. Be the first.")
	else
		for i, row in rows do
			local line = Panel.row(board, 22)
			Ui.text(line, `{i}.  {row.name}`, 16, if i <= 3 then C.gold else C.text, { Size = UDim2.new(0.6, 0, 1, 0) })
			Ui.text(line, row.score, 16, C.muted, {
				Position = UDim2.fromScale(0.6, 0),
				Size = UDim2.new(0.4, 0, 1, 0),
				TextXAlignment = Enum.TextXAlignment.Right,
				Font = Ui.bodyFont,
			})
		end
	end
	if (s.dailyBest or 0) > 0 then
		Panel.para(board, `Your best today: {Daily.scoreText(s.dailyBest)}`, C.gold)
	end

	local hour = Wardrobe.clock(now)
	local happen = Panel.card(body, C.warm)
	Panel.heading(happen, "In the Hearth every hour").TextColor3 = C.warm
	Panel.para(
		happen,
		`<b>The Ember Shower</b>, on the hour: embers fall around the bonfire for two minutes. Each one you catch pays {Wardrobe.SHOWER_EMBERS} Embers. {if hour.shower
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
		`<b>Every Monday</b>: new weekly quests and a fresh Ember Candle. Next in {Daily.countdown(Daily.untilNextWeek(now))}.`,
		C.text
	)
end

function EventsPanel.open()
	MetaState.askBoard()
	Panel.open({ key = "events", title = "Events", tabs = { { name = "Now", build = buildNow } } })
end

return EventsPanel
