--!nonstrict
-- The Climb screen: start a climb or today's daily climb from anywhere in
-- the Hearth, and choose your heat.

local Players = game:GetService("Players")

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Daily = require(Shared.Daily)
local Heat = require(Shared.Heat)
local Net = require(Shared.Net)
local Quests = require(Shared.Quests)

local MetaState = require(script.Parent.Parent.MetaState)
local Ui = require(script.Parent.Parent.Ui)
local Panel = require(script.Parent.Panel)

local ClimbPanel = {}

local C = Ui.colors
local player = Players.LocalPlayer
local DAILY = Color3.fromHex("9fd3ff")

local function goTo(kind: string)
	Net.event("Lobby"):FireServer("go", kind)
	Panel.close()
end

local function buildClimb(body: ScrollingFrame)
	local s = MetaState.state or {}
	local level = player:GetAttribute("Level") or 1
	local now = os.time()

	local climb = Panel.card(body, C.panelEdge)
	Panel.heading(climb, "Climb the tower")
	Panel.para(climb, "Five floors, a new tower every time. Up to four climb together: friends on the same pad climb as one party.", C.text)
	if s.firstLight then
		Panel.para(climb, "<b>First Light:</b> your first climb today pays double XP, win or lose.", C.gold)
	else
		Panel.para(climb, `First Light is spent for today. It comes back in {Daily.countdown(Daily.untilTomorrow(now))}.`)
	end
	Panel.button(climb, "Go to a climb pad", function()
		goTo("climb")
	end, { Size = UDim2.fromOffset(220, 38), LayoutOrder = Panel.nextOrder(climb) })

	local daily = Panel.card(body, DAILY)
	Panel.heading(daily, `Today's climb · {Daily.label(Daily.dayOf(now))}`).TextColor3 = DAILY
	if level < Quests.DAILY_LEVEL then
		Panel.para(daily, `Everyone climbs the same tower each day. It opens at level {Quests.DAILY_LEVEL}.`)
	else
		Panel.para(daily, "Everyone climbs the same tower today, at no heat. Your best goes on the board in the Hearth.", C.text)
		local best = s.dailyBest or 0
		Panel.para(daily, if best > 0 then `Your best today: {Daily.scoreText(best)}` else "You have not climbed it yet today.", C.muted)
		Panel.para(daily, `A new tower in {Daily.countdown(Daily.untilTomorrow(now))}.`)
		Panel.button(daily, "Go to the daily pad", function()
			goTo("daily")
		end, { Size = UDim2.fromOffset(220, 38), LayoutOrder = Panel.nextOrder(daily) })
	end

	local heat = Panel.card(body, Heat.COLOR)
	Panel.heading(heat, "Heat").TextColor3 = Heat.COLOR
	local unlocked = s.heatUnlocked or player:GetAttribute("HeatUnlocked") or 0
	if level < Heat.LEVEL then
		Panel.para(heat, `Heat makes the tower harder and pays more. It opens at level {Heat.LEVEL}.`)
		return
	end
	if unlocked == 0 then
		Panel.para(heat, "Win a climb to unlock heat 1. Each win at your highest heat unlocks the next, up to 10.")
		return
	end
	local choice = math.clamp(player:GetAttribute("HeatChoice") or 0, 0, unlocked)
	Panel.para(heat, "A party climbs at the lowest heat any of its members chose.", C.muted)
	local row = Panel.row(heat, 40)
	Ui.list(row, Enum.FillDirection.Horizontal, 6)
	for level_ = 0, unlocked do
		local b = Panel.button(row, tostring(level_), function()
			Net.event("Heat"):FireServer(level_)
			player:SetAttribute("HeatChoice", level_) -- shown at once; the server agrees
			Panel.refresh()
		end, { Size = UDim2.fromOffset(40, 36), LayoutOrder = level_ })
		if level_ == choice then
			b.BackgroundColor3 = Heat.COLOR
			b.TextColor3 = C.shadow
		end
	end
	if choice == 0 then
		Panel.para(heat, "No heat: the tower as it was made.", C.text)
	else
		Panel.para(
			heat,
			`<b>Heat {choice} · {Heat.LEVELS[choice].name}.</b> Pays {math.floor((Heat.rewardScale(choice) - 1) * 100 + 0.5)}% more XP and Embers.`,
			C.text
		)
		for _, line in Heat.lines(choice) do
			Panel.para(heat, `· {line}`)
		end
	end
end

function ClimbPanel.open()
	Panel.open({ key = "climb", title = "Climb", tabs = { { name = "Climb", build = buildClimb } } })
end

return ClimbPanel
