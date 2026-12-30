--!nonstrict
-- The Climb screen: start a climb or today's daily climb from anywhere in
-- the Hearth, and choose your heat.

local Players = game:GetService("Players")

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Calendar = require(Shared.Calendar)
local Callings = require(Shared.Callings)
local Climbs = require(Shared.Climbs)
local Daily = require(Shared.Daily)
local Heat = require(Shared.Heat)
local Net = require(Shared.Net)
local Raids = require(Shared.Raids)
local Twists = require(Shared.Twists)

local MetaState = require(script.Parent.Parent.MetaState)
local SocialState = require(script.Parent.Parent.SocialState)
local Ui = require(script.Parent.Parent.Ui)
local FriendsPanel = require(script.Parent.FriendsPanel)
local Panel = require(script.Parent.Panel)
local RaidPanel = require(script.Parent.RaidPanel)
local TowerTabs = require(script.Parent.TowerTabs)

local ClimbPanel = {}

local C = Ui.colors
local player = Players.LocalPlayer

local function goTo(kind: string)
	Net.event("Lobby"):FireServer("go", kind)
	Panel.close()
end

local function buildClimb(body: ScrollingFrame)
	local s = MetaState.state or {}
	local level = player:GetAttribute("Level") or 1
	local now = os.time()

	-- A solo climb the game dropped: pick it up, or set it down.
	local saved = s.resume
	if saved then
		local card = Panel.card(body, C.gold)
		Panel.heading(card, "Pick up your climb")
		Panel.para(card, `{saved.line} · {saved.relics} relic{if saved.relics == 1 then "" else "s"}`, C.text)
		if saved.ok then
			Panel.para(card, "The floor starts over, with your book, relics and hearts as it began. Each floor can be picked up once.")
			Panel.button(card, "Pick it up", function()
				Net.event("Lobby"):FireServer("resume")
				Panel.close()
			end, { Size = UDim2.fromOffset(220, 38), LayoutOrder = Panel.nextOrder(card) })
		else
			Panel.para(card, saved.why or "", C.danger)
		end
		Panel.button(card, "Set it down", function()
			MetaState.ask("abandon")
		end, { Size = UDim2.fromOffset(220, 34), LayoutOrder = Panel.nextOrder(card) })
		Panel.para(card, "Setting it down pays XP for the floors you finished, as if you fell there.", C.muted)
	end

	-- A party starts from its own screen, without walking to a pad.
	local party = SocialState.party
	if party and #party.members > 1 then
		local names = {}
		for _, member in party.members do
			table.insert(names, member.name)
		end
		local card = Panel.card(body, C.gold)
		Panel.heading(card, "Your party")
		Panel.para(card, table.concat(names, ", "), C.text)
		Panel.button(card, if SocialState.leads() then "Choose a climb and start" else "See the party", function()
			Panel.close()
			FriendsPanel.open(1)
		end, { Size = UDim2.fromOffset(260, 38), LayoutOrder = Panel.nextOrder(card) })
	end

	local climb = Panel.card(body, C.panelEdge)
	Panel.heading(climb, "Climb the tower")
	Panel.para(
		climb,
		"Five floors, a new tower every time. Up to four climb together: everyone on the same pad climbs as one party.",
		C.text
	)
	if s.firstLight then
		Panel.para(climb, "<b>First Light:</b> your first climb today pays double XP, win or lose.", C.gold)
	else
		Panel.para(climb, `First Light is spent for today. It comes back in {Daily.countdown(Daily.untilTomorrow(now))}.`)
	end
	if (player:GetAttribute("Runs") or 0) < Climbs.GENTLE_CLIMBS then
		Panel.para(climb, "Your first climbs are gentle: fewer foes in every room while you learn the tower.", C.ward)
	else
		for _, id in Calendar.climbTwists(now) do
			local twist = Twists.byId[id]
			Panel.para(climb, `<b>{twist.name}:</b> {twist.line}`, Twists.COLOR)
		end
	end
	local calling = Callings.byId[s.calling or ""] or Callings.byId[Callings.DEFAULT]
	Panel.para(climb, `You climb as: <b>{calling.name}</b>`, calling.color)
	local start = Panel.row(climb, 40)
	Ui.list(start, Enum.FillDirection.Horizontal, 10)
	Panel.button(start, "Go to a climb pad", function()
		goTo("climb")
	end, { Size = UDim2.fromOffset(220, 38), LayoutOrder = 1 })
	Panel.button(start, "Change your Calling", function()
		Panel.showTab(4)
	end, { Size = UDim2.fromOffset(220, 38), LayoutOrder = 2 })

	local quickMode = Climbs.MODES.quick
	local quick = Panel.card(body, quickMode.color)
	Panel.heading(quick, "Quick Climb").TextColor3 = quickMode.color
	Panel.para(
		quick,
		"Two floors in about eight minutes, at no heat. It pays less and never counts as a win, but every room, foe and boss counts for your quests.",
		C.text
	)
	Panel.button(quick, "Go to the Quick Climb pad", function()
		goTo("quick")
	end, { Size = UDim2.fromOffset(260, 38), LayoutOrder = Panel.nextOrder(quick) })

	local dailyMode = Climbs.MODES.daily
	local daily = Panel.card(body, dailyMode.color)
	Panel.heading(daily, `Today's climb · {Daily.label(Daily.dayOf(now))}`).TextColor3 = dailyMode.color
	if level < Climbs.requiredLevel("daily") then
		Panel.para(daily, `Everyone climbs the same tower each day. It opens at level {Climbs.requiredLevel("daily")}.`)
	else
		Panel.para(
			daily,
			"Everyone climbs the same tower today, at no heat. Your first climb of the day is the one on the board; after that you can practise on it.",
			C.text
		)
		local best = s.dailyBest or 0
		Panel.para(
			daily,
			if best > 0
				then `Your score today: {Daily.scoreText(best)}`
				elseif s.dailyScored then "Today's scored climb is spent. The tower is still open for practice."
				else "You have not climbed it yet today."
		)
		Panel.para(daily, `A new tower in {Daily.countdown(Daily.untilTomorrow(now))}.`)
		Panel.button(daily, "Go to the daily pad", function()
			goTo("daily")
		end, { Size = UDim2.fromOffset(220, 38), LayoutOrder = Panel.nextOrder(daily) })
	end

	local gauntletMode = Climbs.MODES.gauntlet
	local g = Calendar.gauntlet(now)
	local gauntlet = Panel.card(body, gauntletMode.color)
	Panel.heading(gauntlet, "The Weekly Gauntlet").TextColor3 = gauntletMode.color
	if level < Climbs.requiredLevel("gauntlet") then
		Panel.para(gauntlet, `One tower and three twists for everyone, all week. It opens at level {Climbs.requiredLevel("gauntlet")}.`)
	else
		local names = {}
		for _, id in g.twists do
			table.insert(names, Twists.byId[id].name)
		end
		Panel.para(gauntlet, `{gauntletMode.line} This week: <b>{table.concat(names, ", ")}</b>.`, C.text)
		Panel.para(gauntlet, `A new one in {Daily.countdown(g.ends - now)}. Its chest and board are under Events.`)
		Panel.button(gauntlet, "Go to the Gauntlet pad", function()
			goTo("gauntlet")
		end, { Size = UDim2.fromOffset(240, 38), LayoutOrder = Panel.nextOrder(gauntlet) })
	end

	local raid = Panel.card(body, Raids.COLOR)
	Panel.heading(raid, `Raid: {Raids.NAME}`).TextColor3 = Raids.COLOR
	if level < Raids.LEVEL then
		Panel.para(raid, `Three wings and three bosses for two to four climbers. It opens at level {Raids.LEVEL}.`)
	else
		Panel.para(
			raid,
			"Three wings and three bosses for two to four climbers. Each wing pays Marks once a week. No party? The Raid Finder brings you one.",
			C.text
		)
	end
	Panel.button(raid, "Open the Raid Portal", function()
		Panel.close()
		RaidPanel.open()
	end, { Size = UDim2.fromOffset(240, 38), LayoutOrder = Panel.nextOrder(raid) })

	local yardMode = Climbs.MODES.yard
	local yard = Panel.card(body, yardMode.color)
	Panel.heading(yard, "The Training Yard").TextColor3 = yardMode.color
	Panel.para(
		yard,
		"Try your tree and a spellbook on dummies that never strike back. A damage meter, relics to try, and a lectern for another book. It pays nothing.",
		C.text
	)
	Panel.button(yard, "Go to the yard pad", function()
		goTo("yard")
	end, { Size = UDim2.fromOffset(220, 38), LayoutOrder = Panel.nextOrder(yard) })

	local heat = Panel.card(body, Heat.COLOR)
	Panel.heading(heat, "Heat").TextColor3 = Heat.COLOR
	local unlocked = s.heatUnlocked or player:GetAttribute("HeatUnlocked") or 0
	if level < Heat.LEVEL then
		Panel.para(heat, `Heat makes the tower harder and pays more. It opens at level {Heat.LEVEL}.`)
		return
	end
	if unlocked == 0 then
		Panel.para(heat, `Win a climb to unlock heat 1. Each win at your highest heat unlocks the next, up to {Heat.MAX}.`)
		return
	end
	local choice = math.clamp(player:GetAttribute("HeatChoice") or 0, 0, unlocked)
	Panel.para(heat, "A party climbs at the lowest heat any of its members chose.", C.muted)
	local row = Panel.row(heat, 40)
	Ui.list(row, Enum.FillDirection.Horizontal, 5)
	for level_ = 0, unlocked do
		local b = Panel.button(row, tostring(level_), function()
			Net.event("Heat"):FireServer(level_)
			player:SetAttribute("HeatChoice", level_) -- shown at once; the server agrees
			Panel.refresh()
		end, { Size = UDim2.fromOffset(38, 36), LayoutOrder = level_ })
		if level_ == choice then
			Ui.choose(b, Heat.COLOR)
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

function ClimbPanel.open(tab: number?)
	Panel.open({
		key = "climb",
		title = "Climb",
		tab = tab,
		tabs = {
			{ name = "Climb", build = buildClimb },
			{ name = "The tower", build = TowerTabs.tower },
			{ name = "Deeds", build = TowerTabs.deeds },
			{ name = "Calling", build = TowerTabs.callings },
		},
	})
end

return ClimbPanel
