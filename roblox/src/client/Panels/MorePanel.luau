--!nonstrict
-- The More screen: the Journal (everything you have found, and your
-- records), Settings and Friends. During a climb the MENU diamond opens it.

local Players = game:GetService("Players")

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Floors = require(Shared.Floors)
local Net = require(Shared.Net)
local Reactions = require(Shared.Reactions)
local Relics = require(Shared.Relics)
local Waking = require(Shared.Waking)

local Settings = require(script.Parent.Parent.Settings)
local SocialState = require(script.Parent.Parent.SocialState)
local Ui = require(script.Parent.Parent.Ui)
local FriendsPanel = require(script.Parent.FriendsPanel)
local Panel = require(script.Parent.Panel)

local MorePanel = {}

local C = Ui.colors
local player = Players.LocalPlayer
local journal = nil -- Retention.journal's answer
local journalEvent = Net.event("Journal")

local function asSet(list: { string }?): { [string]: boolean }
	local out = {}
	for _, id in list or {} do
		out[id] = true
	end
	return out
end

local function clock(seconds: number?): string
	if not seconds then
		return "none yet"
	end
	return string.format("%d:%02d", seconds // 60, seconds % 60)
end

-- A wrapping grid of names: found ones in their colour, the rest as ???.
local function nameGrid(parent: Instance, entries: { { name: string, color: Color3, found: boolean } })
	local grid = Ui.frame(parent, {
		BackgroundTransparency = 1,
		Size = UDim2.new(1, 0, 0, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		LayoutOrder = Panel.nextOrder(parent),
	})
	local layout = Instance.new("UIGridLayout")
	layout.CellSize = UDim2.new(1 / 4, -6, 0, 22)
	layout.CellPadding = UDim2.fromOffset(6, 2)
	layout.SortOrder = Enum.SortOrder.LayoutOrder
	layout.Parent = grid
	for i, e in entries do
		Ui.text(grid, if e.found then e.name else "???", 14, if e.found then e.color else C.heartEmpty, {
			LayoutOrder = i,
			Font = Ui.bodyFont,
			TextTruncate = Enum.TextTruncate.AtEnd,
		})
	end
end

local function buildJournal(body: ScrollingFrame)
	if not journal then
		Panel.para(body, "Opening the journal...")
		return
	end
	local records = Panel.card(body, C.gold)
	Panel.heading(records, "Records")
	local lines = {
		`Climbs {journal.runs}  ·  Won {journal.wins}  ·  Foes defeated {journal.kills}  ·  Bosses {journal.bossKills}`,
		`Deepest floor {math.max(1, journal.deepest)}  ·  Fastest win {clock(journal.bestWinSeconds)}  ·  Highest heat won {if (
				journal.heatBest or -1
			) >= 0
			then journal.heatBest
			else "none yet"}`,
	}
	for _, line in lines do
		Panel.para(records, line, C.text)
	end

	local found = asSet(journal.discovered)
	local relics = {}
	local count = 0
	for _, relic in Relics.list do
		local has = found[relic.id] == true
		count += if has then 1 else 0
		table.insert(relics, { name = relic.name, color = Relics.RARITY_COLOR[relic.rarity] or C.text, found = has })
	end
	local card = Panel.card(body)
	Panel.heading(card, `Relics · {count} of {#Relics.list}`)
	nameGrid(card, relics)

	local seen = asSet(journal.reactions)
	local reactions = {}
	local rcount = 0
	for _, id in Reactions.ORDER do
		local r = Reactions.list[id]
		if r then
			local has = seen[id] == true
			rcount += if has then 1 else 0
			table.insert(reactions, { name = r.name, color = r.color, found = has })
		end
	end
	local rcard = Panel.card(body)
	Panel.heading(rcard, `Reactions · {rcount} of {#Reactions.ORDER}`)
	nameGrid(rcard, reactions)

	local reached = asSet(journal.floors)
	local floors = {}
	local fcount = 0
	for _, f in Floors.list do
		local has = reached[f.id] == true
		fcount += if has then 1 else 0
		table.insert(floors, { name = f.name, color = C.text, found = has })
	end
	local fcard = Panel.card(body)
	Panel.heading(fcard, `Floors reached · {fcount} of {#Floors.list}`)
	nameGrid(fcard, floors)
	-- The floors' other versions are only spoken of once one was seen.
	local others = {}
	for _, f in Floors.versions do
		if reached[f.id] then
			table.insert(others, { name = f.name, color = Waking.byId[f.id].color, found = true })
		end
	end
	local opened = {}
	for _, f in Floors.more do
		if reached[f.id] then
			table.insert(opened, { name = f.name, color = Waking.byId[f.id].color, found = true })
		end
	end
	if #opened > 0 then
		Panel.heading(fcard, `Floors that opened · {#opened} of {#Floors.more}`)
		nameGrid(fcard, opened)
	end
	if #others > 0 then
		Panel.heading(fcard, `Changed floors · {#others} of {#Floors.versions}`)
		nameGrid(fcard, others)
	end

	local pairings, resonances = 0, 0
	for _, id in journal.combos or {} do
		if string.sub(id, 1, 2) == "p:" then
			pairings += 1
		else
			resonances += 1
		end
	end
	Panel.para(
		body,
		`Pairings found: {pairings}. Resonances found: {resonances}. Carry the right relics together, or many of one element, to find more.`
	)
end

-- A row with a label and a control on the right.
local function settingRow(body: ScrollingFrame, label: string, hint: string): Frame
	local card = Panel.card(body)
	local row = Panel.row(card, 34)
	Ui.text(row, label, 18, C.text, { Size = UDim2.new(1, -240, 0, 22) })
	Ui.text(row, hint, 14, C.muted, { Position = UDim2.fromOffset(0, 20), Size = UDim2.new(1, -240, 0, 16), Font = Ui.bodyFont })
	local right = Ui.frame(row, {
		BackgroundTransparency = 1,
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.fromScale(1, 0),
		Size = UDim2.fromOffset(240, 34),
	})
	local layout = Ui.list(right, Enum.FillDirection.Horizontal, 6)
	layout.HorizontalAlignment = Enum.HorizontalAlignment.Right
	layout.VerticalAlignment = Enum.VerticalAlignment.Center
	return right
end

local function toggle(body: ScrollingFrame, key: string, label: string, hint: string)
	local right = settingRow(body, label, hint)
	local on = Settings.get(key) ~= false
	local b = Panel.button(right, if on then "On" else "Off", function()
		Settings.set(key, not on)
		Panel.refresh()
	end, { Size = UDim2.fromOffset(90, 30) })
	if on then
		Ui.choose(b)
	end
end

local function stepper(
	body: ScrollingFrame,
	key: string,
	label: string,
	hint: string,
	low: number,
	high: number,
	step: number,
	show: (number) -> string
)
	local right = settingRow(body, label, hint)
	local value = Settings.get(key)
	local function set(v: number)
		Settings.set(key, math.clamp(math.floor(v / step + 0.5) * step, low, high))
		Panel.refresh()
	end
	Panel.button(right, "-", function()
		set(value - step)
	end, { Size = UDim2.fromOffset(34, 30), LayoutOrder = 1 }, value > low)
	Ui.text(right, show(value), 17, C.gold, {
		Size = UDim2.fromOffset(70, 30),
		TextXAlignment = Enum.TextXAlignment.Center,
		LayoutOrder = 2,
	})
	Panel.button(right, "+", function()
		set(value + step)
	end, { Size = UDim2.fromOffset(34, 30), LayoutOrder = 3 }, value < high)
end

local function buildSettings(body: ScrollingFrame)
	stepper(body, "volume", "Sound", "Spells, doors, bells and buttons.", 0, 1, 0.1, function(v)
		return `{math.floor(v * 100 + 0.5)}%`
	end)
	stepper(body, "music", "Music", "The Hearth's, the tower's and the wardens'.", 0, 1, 0.1, function(v)
		return `{math.floor(v * 100 + 0.5)}%`
	end)
	stepper(body, "sensitivity", "Camera speed", "How fast the camera turns, for mouse, touch and stick.", 0.4, 2.5, 0.1, function(v)
		return string.format("%.1fx", v)
	end)
	toggle(body, "shake", "Screen shake", "Shake on big hits and blasts.")
	toggle(body, "numbers", "Damage numbers", "Numbers over foes when you hit them.")
	Panel.para(body, "Settings are saved with your profile, on every device you play on.")
end

function MorePanel.open(tab: number?)
	journalEvent:FireServer()
	local tabs = { { name = "Journal", build = buildJournal }, { name = "Settings", build = buildSettings } }
	if player:GetAttribute("InRun") ~= true then
		SocialState.refreshFriends()
		table.insert(tabs, { name = "Friends", build = FriendsPanel.buildFriends })
	end
	Panel.open({
		key = "more",
		title = "More",
		tab = tab,
		tabs = tabs,
	})
end

function MorePanel.start()
	journalEvent.OnClientEvent:Connect(function(answer)
		journal = answer
		if Panel.current() == "more" then
			Panel.refresh()
		end
	end)
	-- Changed elsewhere (another device): redraw.
	player.AttributeChanged:Connect(function(name)
		if string.sub(name, 1, 4) == "Set_" and Panel.current() == "more" then
			Panel.refresh()
		end
	end)
end

return MorePanel
