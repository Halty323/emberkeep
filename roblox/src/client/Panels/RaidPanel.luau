--!nonstrict
-- The Raid Portal's screen: this week's raid at each difficulty, a group to
-- raid with, what each wing asks of a party, and what raids pay.

local Players = game:GetService("Players")

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Calendar = require(Shared.Calendar)
local Config = require(Shared.Config)
local Cosmetics = require(Shared.Cosmetics)
local Daily = require(Shared.Daily)
local Guilds = require(Shared.Guilds)
local Leagues = require(Shared.Leagues)
local Raids = require(Shared.Raids)
local Twists = require(Shared.Twists)

local GuildState = require(script.Parent.Parent.GuildState)
local MetaState = require(script.Parent.Parent.MetaState)
local SocialState = require(script.Parent.Parent.SocialState)
local Ui = require(script.Parent.Parent.Ui)
local EventsPanel = require(script.Parent.EventsPanel)
local FriendsPanel = require(script.Parent.FriendsPanel)
local GuildPanel = require(script.Parent.GuildPanel)
local Panel = require(script.Parent.Panel)
local ShopPanel = require(script.Parent.ShopPanel)
local Swatch = require(script.Parent.Swatch)

local RaidPanel = {}

local C = Ui.colors
local player = Players.LocalPlayer
local GOOD = Color3.fromHex("b7ddc0")

local function levelNow(): number
	return player:GetAttribute("Level") or 1
end

local function record(): Raids.Record
	local s = MetaState.state
	return Raids.clean(s and s.raid, Calendar.raid(os.time()).week)
end

-- Whether you may choose for your party: you lead it, or have none.
local function decides(): boolean
	return SocialState.party == nil or SocialState.leads()
end

-- This week -------------------------------------------------------------------------

local function lookingCard(body: ScrollingFrame)
	local looking = SocialState.finder
	if not looking then
		return
	end
	local def = Raids.byId[looking.difficulty]
	local card = Panel.card(body, GOOD)
	Panel.heading(card, `Looking for a {def.name} group`).TextColor3 = GOOD
	Panel.para(
		card,
		`<b>{looking.waiting} waiting</b> on all servers. Four go at once. After {Raids.WAIT_THREE} seconds three are enough, and after {Raids.WAIT_TWO} two.`,
		C.text
	)
	Panel.para(card, "Stay in the Hearth and do what you like. You are taken there when the group is ready.")
	if decides() then
		Panel.button(card, "Stop looking", function()
			SocialState.ask("unseek")
		end, { Size = UDim2.fromOffset(200, 36), LayoutOrder = Panel.nextOrder(card) })
	else
		Panel.para(card, "Your party's leader can stop it.")
	end
end

local function guildCard(body: ScrollingFrame)
	local g = GuildState.guild
	local notice = g and Guilds.raidNotice(g.raidAt, os.time())
	if notice then
		GuildPanel.nightCard(body, g)
	end
end

local function wingCell(row: Frame, r: Raids.Record, def: Raids.Difficulty, wing: number)
	local time = r.done[`{def.id}:{wing}`]
	local done = Raids.did(r, def.id, wing)
	local cell = Ui.frame(row, {
		Size = UDim2.new(1 / 3, -6, 1, 0),
		Position = UDim2.new((wing - 1) / 3, 0, 0, 0),
		BackgroundColor3 = if done then Color3.fromHex("26382c") else C.shadow,
		BackgroundTransparency = 0.2,
	})
	Ui.inset(cell, if done then GOOD else nil)
	Ui.diamond(cell, Vector2.new(15, 21), 9, if done then GOOD else C.heartEmpty)
	Ui.text(cell, `Wing {wing} · {Raids.TRICKS[wing].boss}`, 14, if done then GOOD else C.text, {
		Position = UDim2.fromOffset(30, 3),
		Size = UDim2.new(1, -34, 0, 19),
		TextTruncate = Enum.TextTruncate.AtEnd,
	})
	Ui.text(
		cell,
		if time then `Cleared in {Raids.clock(time)}` elseif done then "Cleared on a harder raid" else "Not cleared this week",
		13,
		C.muted,
		{ Position = UDim2.fromOffset(30, 21), Size = UDim2.new(1, -34, 0, 17), Font = Ui.bodyFont, TextTruncate = Enum.TextTruncate.AtEnd }
	)
end

local function difficultyCard(body: ScrollingFrame, r: Raids.Record, def: Raids.Difficulty)
	local open = levelNow() >= def.level
	local card = Panel.card(body, if open then def.color else nil)
	if not open then
		Panel.heading(card, `{def.name} opens at level {def.level}`).TextColor3 = C.muted
		Panel.para(card, def.line)
		return
	end
	local left = Raids.marksLeft(r, def.id)
	Panel.heading(card, def.name).TextColor3 = def.color
	Panel.para(
		card,
		`{def.line} {if left > 0 then `<b>{left} Marks left</b> for you this week.` else "You have all its Marks this week."}`,
		C.text
	)
	local row = Panel.row(card, 42)
	for wing = 1, Raids.WINGS do
		wingCell(row, r, def, wing)
	end
	if def.affix then
		local affix = Twists.byId[Calendar.raid(os.time()).affix]
		Panel.para(card, `<b>{affix.name}:</b> {affix.line}`, Twists.COLOR)
	end
	local party = SocialState.party
	local buttons = Panel.row(card, 38)
	Ui.list(buttons, Enum.FillDirection.Horizontal, 8)
	local size = UDim2.fromOffset(210, 36)
	if not decides() then
		Panel.para(card, "Your party's leader chooses the raid.")
		buttons:Destroy()
		return
	end
	Panel.button(buttons, "Raid with your party", function()
		if not party then
			SocialState.ask("make")
		end
		SocialState.ask("mode", { mode = def.mode })
		Panel.close()
		FriendsPanel.open(1)
	end, { Size = size, LayoutOrder = 1 })
	local full = party ~= nil and #party.members >= Config.MAX_PARTY
	local looking = SocialState.finder
	if not full and not (looking and looking.difficulty == def.id) then
		Panel.button(buttons, "Find a group", function()
			SocialState.ask("seek", { difficulty = def.id })
		end, { Size = UDim2.fromOffset(170, 36), LayoutOrder = 2 })
	end
	if def.board then
		Panel.button(buttons, "See the board", function()
			Panel.close()
			EventsPanel.board("raid")
		end, { Size = UDim2.fromOffset(170, 36), LayoutOrder = 3 })
	end
end

local function buildWeek(body: ScrollingFrame)
	local now = os.time()
	local week = Calendar.raid(now)
	local r = record()
	lookingCard(body)
	guildCard(body)
	local intro = Panel.card(body, Raids.COLOR)
	Panel.heading(intro, Raids.NAME).TextColor3 = Raids.COLOR
	Panel.para(
		intro,
		`A raid for two to four climbers: three wings, about ten minutes each, and a boss at the end of each that nobody beats alone. Every wing you clear counts for the week, so you can do one a night. A new week begins in {Daily.countdown(
			week.ends - now
		)}.`,
		C.text
	)
	if levelNow() < Raids.LEVEL then
		Panel.para(intro, `The Raid Portal opens at level {Raids.LEVEL}. You are level {levelNow()}.`, C.gold)
	end
	local names = {}
	for _, book in Raids.booksFrom(ReplicatedStorage:GetAttribute("RaidBooks"), week.seed) do
		table.insert(names, `<font color="#{book.color:ToHex()}">{book.name}</font> ({book.element})`)
	end
	Panel.para(
		intro,
		`<b>This week's books:</b> {table.concat(names, ", ")}. You choose one at the door, then draft {Raids.DRAFT_PICKS} relics.`,
		C.text
	)
	for _, def in Raids.list do
		difficultyCard(body, r, def)
	end
end

-- The wings ------------------------------------------------------------------------------

local function buildWings(body: ScrollingFrame)
	for wing, trick in Raids.TRICKS do
		local card = Panel.card(body, Raids.COLOR)
		Panel.heading(card, `Wing {wing} · {trick.boss}`).TextColor3 = Raids.COLOR
		Panel.para(card, trick.line, C.text)
	end
	local falls = Panel.card(body)
	Panel.heading(falls, "When you fall")
	Panel.para(
		falls,
		`A teammate beside you rekindles you, as in a climb. If the whole party falls, a second chance starts that fight over. There are {Raids.CHANCES} in each wing, shared; after that the wing begins again, with what you carried into it. Nothing you cleared is lost.`,
		C.text
	)
	local books = Panel.card(body)
	Panel.heading(books, "Mix your elements")
	Panel.para(
		books,
		"The week's three books always react with each other. At most half the party may carry the same one, so there are always two elements to bring together.",
		C.text
	)
end

-- What raids pay ------------------------------------------------------------------------------

local function buildRewards(body: ScrollingFrame)
	local r = record()
	local marks = {}
	for _, def in Raids.list do
		table.insert(marks, `{def.marks} on {def.name}`)
	end
	local pay = Panel.card(body, C.gold)
	Panel.heading(pay, "Each wing, once a week")
	Panel.para(pay, `Marks for the Valor shop: {table.concat(marks, ", ")}. A harder clear later in the week pays the difference.`, C.text)
	Panel.para(pay, "Clearing a wing again pays XP and Embers, but no more Marks until Monday.")

	local first = Panel.card(body, C.warm)
	Panel.heading(first, "The first time you clear all three").TextColor3 = C.warm
	Panel.para(
		first,
		`{Raids.TREE_POINTS} Ember Tree points and a badge for each difficulty. A harder one counts for the easier ones too.`,
		C.text
	)
	for _, def in Raids.list do
		local done = r.firsts[def.id] == true
		Panel.para(first, `{def.name}: {if done then "cleared" else "not yet"}`, if done then GOOD else C.muted)
	end

	local prize = Leagues.PRIZES.raid
	local frame = prize and Cosmetics.byId[prize.top10.cosmetic]
	if frame then
		local board = Panel.card(body, Raids.byId.mythic.color)
		Panel.heading(board, "The Mythic board").TextColor3 = Raids.byId.mythic.color
		Panel.para(
			board,
			`Your best time for each Mythic wing this week, added up. When the week closes, the fastest tenth of each league earns the nameplate {frame.name}.`,
			C.text
		)
	end

	local shop = Panel.card(body, Raids.COLOR)
	Panel.heading(shop, `In the Valor shop · {player:GetAttribute("Marks") or 0} Marks`).TextColor3 = Raids.COLOR
	local grid = Swatch.grid(shop, Panel.nextOrder(shop), Swatch.SHOP.X, Swatch.SHOP.Y + 42)
	local owned = ShopPanel.owned()
	local order = 0
	for _, c in Cosmetics.valor() do
		if c.raid then
			order += 1
			ShopPanel.offerCard(grid, { id = c.id, price = c.marks }, "valor", order, owned)
		end
	end
	Panel.para(shop, "All of it is for looks.")
end

-- Opening it ----------------------------------------------------------------------------------

function RaidPanel.open(tab: number?)
	Panel.open({
		key = "raid",
		title = "The Raid Portal",
		tab = tab,
		tabs = {
			{ name = "This week", build = buildWeek },
			{ name = "The wings", build = buildWings },
			{ name = "Rewards", build = buildRewards },
		},
	})
end

function RaidPanel.start()
	local function redraw()
		if Panel.current() == "raid" then
			Panel.refresh()
		end
	end
	SocialState.changed:Connect(function(op)
		if op == "party" or op == "finder" then
			redraw()
		end
	end)
	MetaState.changed:Connect(redraw)
	GuildState.changed:Connect(redraw)
	player:GetAttributeChangedSignal("Level"):Connect(redraw)
end

return RaidPanel
