--!nonstrict
-- Three tabs of the Climb screen. "Calling" is how you climb. "The tower" is what your climbs have
-- changed: a card still waiting, who holds a grudge, what is awake and what
-- the bosses have learned. "Deeds" is the wall: every deed, how far along
-- it is, and the three pinned to your screen. The wall in the Hearth opens
-- it too, and its stones light up here for the deeds you have done.

local Workspace = game:GetService("Workspace")

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Callings = require(Shared.Callings)
local Deeds = require(Shared.Deeds)
local Floors = require(Shared.Floors)
local Format = require(Shared.Format)
local Relics = require(Shared.Relics)
local Waking = require(Shared.Waking)

local Icons = require(script.Parent.Parent.Icons)
local MetaState = require(script.Parent.Parent.MetaState)
local Ui = require(script.Parent.Parent.Ui)
local WakeCards = require(script.Parent.Parent.WakeCards)
local Panel = require(script.Parent.Panel)

local TowerTabs = {}

local C = Ui.colors
local GRUDGE = Color3.fromHex("ff8a72")
local LEARNED = Color3.fromHex("e0a18b")
local ASLEEP = Color3.fromHex("8d9184")

local function bosses(s): { [string]: number }
	return if s.mastery then s.mastery.b else {}
end

-- Whether a card is waiting to be chosen: the menu bar's flame.
function TowerTabs.waiting(): boolean
	local s = MetaState.state
	return s ~= nil and s.waking ~= nil and #s.waking.offer > 0
end

-- A grid of cells `columns` across, each `tall`.
local function grid(body: Instance, columns: number, count: number, tall: number): Frame
	local rows = math.ceil(count / columns)
	local frame = Ui.frame(body, {
		BackgroundTransparency = 1,
		Size = UDim2.new(1, 0, 0, rows * tall + (rows - 1) * 8),
		LayoutOrder = Panel.nextOrder(body),
	})
	local layout = Instance.new("UIGridLayout")
	-- Whole units, and never a hair too wide: the last column would drop.
	layout.CellSize = UDim2.new(1 / columns, math.floor(-8 * (columns - 1) / columns), 0, tall)
	layout.CellPadding = UDim2.fromOffset(8, 8)
	layout.SortOrder = Enum.SortOrder.LayoutOrder
	layout.Parent = frame
	return frame
end

local function cell(parent: Instance, order: number, edge: Color3?): Frame
	local f = Ui.frame(parent, { BackgroundColor3 = C.shadow, BackgroundTransparency = 0.35, LayoutOrder = order })
	Ui.inset(f, edge)
	return f
end

local ASLEEP_AS = { elite = "An elite trait", champion = "A champion", foe = "A foe", floor = "Another floor" }

local function says(parent: Instance, text: string, size: number, color: Color3, x: number, y: number, right: number, h: number): TextLabel
	return Ui.text(parent, text, size, color, {
		Position = UDim2.fromOffset(x, y),
		Size = UDim2.new(1, -x - right, 0, h),
		TextWrapped = h > size + 12,
		TextYAlignment = if h > size + 12 then Enum.TextYAlignment.Top else Enum.TextYAlignment.Center,
		Font = Ui.bodyFont,
	})
end

function TowerTabs.tower(body: ScrollingFrame)
	local s = MetaState.state
	if not s or not s.waking then
		Panel.para(body, "The tower is thinking back...")
		return
	end
	local waking = s.waking

	if #waking.offer > 0 then
		local note = Panel.heading(body, "Something stirs. Choose what wakes for your next climb.")
		local row = Panel.row(body, WakeCards.TALL + 4)
		local wide = 1 / #waking.offer
		local cards = {}
		for i, id in waking.offer do
			local place = Ui.frame(row, {
				BackgroundTransparency = 1,
				Position = UDim2.new(wide * (i - 1), if i > 1 then 5 else 0, 0, 2),
				Size = UDim2.new(wide, if i == 1 or i == #waking.offer then -5 else -10, 0, WakeCards.TALL),
			})
			cards[id] = WakeCards.card(place, id, function()
				WakeCards.taken(cards, id)
				note.Text = WakeCards.woken(Waking.byId[id])
				MetaState.ask("wake", { id = id })
			end)
		end
	end

	local grudge = waking.grudge
	if grudge then
		local card = Panel.card(body, GRUDGE)
		Panel.heading(card, `{grudge.name} is waiting for you`).TextColor3 = GRUDGE
		local kind = string.gsub(Waking.kindName(grudge.kind), "^The ", "the ")
		local names = {}
		for _, id in grudge.relics do
			if Relics.byId[id] then
				table.insert(names, Relics.byId[id].name)
			end
		end
		local again = if grudge.wins > 1 then ` It has felled you {Format.times(grudge.wins)}.` else ""
		Panel.para(
			card,
			`It was {kind}, and it waits on floor {grudge.floor} of your next climb, casting the book you carried.{again}`,
			C.text
		)
		if #names > 0 then
			Panel.para(card, `Beat it to take back {Format.list(names)}.`, C.gold)
		end
	end

	-- The floors that opened by a deed.
	local open = {}
	for _, place in Waking.places do
		if table.find(waking.woken, place.id) then
			table.insert(open, place)
		end
	end
	if #open > 0 then
		Panel.heading(body, if #open == 1 then "A floor opened for you" else "Floors that opened for you")
		local places = grid(body, 2, #open, 96)
		for i, place in open do
			local f = cell(places, i, place.color)
			f.Name = "Place_" .. place.id
			Icons.draw(place.id, f, UDim2.fromOffset(28, 30))
			says(f, place.name, 17, C.text, 54, 6, 8, 24).Font = Ui.font
			says(f, place.line, 13, C.muted, 54, 30, 8, 36)
			local fresh = table.find(waking.fresh, place.id)
			says(f, if fresh then "Your next climb goes through it" else "Three relics came with it", 13, C.gold, 54, 70, 8, 18)
		end
	end

	local up = Waking.awake(waking)
	Panel.heading(body, `Awake in your tower: {up} of {#Waking.list}`)
	Panel.para(
		body,
		"After every climb that clears a floor, you choose one thing to wake. It takes another foe's place, and what it leaves joins your climbs for good."
	)
	-- What is awake first; what sleeps only says what it is.
	local frame = if up > 0 then grid(body, 3, up, 96) else nil
	local bed = if up < #Waking.list then grid(body, 4, #Waking.list - up, 44) else nil
	for i, thing in Waking.list do
		local awake = table.find(waking.woken, thing.id) ~= nil
		local f = cell(if awake then frame :: Frame else bed :: Frame, i, if awake then thing.color else nil)
		f.Name = "Thing_" .. thing.id
		if awake then
			Icons.draw(thing.id, f, UDim2.fromOffset(28, 30))
			says(f, thing.name, 17, C.text, 54, 6, 8, 24).Font = Ui.font
			says(f, thing.line, 13, C.muted, 54, 30, 8, 36)
			local name = WakeCards.gift(thing)
			says(f, if table.find(waking.fresh, thing.id) then `Next climb: {name}` else name, 13, C.gold, 54, 70, 8, 18)
		else
			Icons.draw("asleep", f, UDim2.fromOffset(24, 22), 0.8)
			says(f, ASLEEP_AS[thing.kind], 15, ASLEEP, 46, 11, 6, 22)
		end
	end

	-- The eight, and the bosses of whatever other floors are awake.
	local met = {}
	for _, floor in Waking.floors() do
		if (not floor.of and not floor.open) or table.find(waking.woken, floor.id) then
			table.insert(met, floor)
		end
	end
	local learned = {}
	for _, id in Waking.learnedOf(bosses(s)) do
		if table.find(met, Floors.byId[id]) then
			table.insert(learned, id)
		end
	end
	Panel.heading(body, `Bosses that learned from you: {#learned} of {#met}`)
	if #learned == 0 then
		Panel.para(body, "A boss you have beaten knows one more trick the next time you meet.")
	end
	for _, floor in met do
		if table.find(learned, floor.id) then
			local card = Panel.card(body, LEARNED)
			Panel.para(card, `<b>{Waking.kindName(floor.boss.kind)}</b> · {Waking.LESSONS[floor.id]}`, C.text)
		end
	end
end

-- Callings: how you climb. One is chosen, and stays until another is.
local CALLING_TALL = 122

local function callingCell(frame: Instance, order: number, calling, s, chosen: boolean)
	local open = Callings.open(calling.id, s.deeds)
	local place, f
	if open then
		place, f = Ui.tile(frame, { Name = "Calling_" .. calling.id, LayoutOrder = order }, calling.color:Lerp(C.panelEdge, 0.4), 4)
		if chosen then
			Ui.choose(place, calling.color)
		end
		place.Activated:Connect(function()
			if not chosen then
				MetaState.ask("calling", { id = calling.id })
			end
		end)
	else
		f = cell(frame, order)
		f.Name = "Calling_" .. calling.id
	end
	Icons.draw("calling_" .. calling.id, f, UDim2.fromOffset(30, 32), if open then 1 else 0.85)
	says(f, calling.name, 18, if open then C.text else ASLEEP, 58, 7, if chosen then 84 else 8, 24).Font = Ui.headFont
	if chosen then
		local mark = says(f, "CHOSEN", 12, Color3.fromHex("ffe3aa"), 58, 9, 12, 20)
		mark.TextXAlignment = Enum.TextXAlignment.Right
		mark.Font = Ui.font
	end
	says(f, calling.gives, 13, if open then C.text else ASLEEP, 58, 31, 10, 50)
	if open then
		if calling.takes ~= "" then
			says(f, calling.takes, 13, if chosen then Color3.fromHex("ffd8cc") else GRUDGE, 58, 83, 10, 34)
		end
		return
	end
	local deed = Deeds.byId[calling.id]
	local progress = Deeds.progress(deed, s.deeds, { wins = s.wins or 0, bosses = bosses(s) })
	says(f, `{deed.text}{if deed.need > 1 then ` ({progress} of {deed.need})` else ""}`, 13, Deeds.COLORS.calling, 58, 83, 10, 34)
end

function TowerTabs.callings(body: ScrollingFrame)
	local s = MetaState.state
	if not s or not s.deeds then
		Panel.para(body, "Listening for your calling...")
		return
	end
	Panel.para(
		body,
		"What kind of climber are you? Each gives something and takes something. In a party, everyone has their own. The daily climb and the Gauntlet are the same for everyone, so there you climb as a Captive Spark.",
		C.text
	)
	local now = Callings.clean(s.calling, s.deeds)
	local frame = grid(body, 2, #Callings.list, CALLING_TALL)
	for i, calling in Callings.list do
		callingCell(frame, i, calling, s, calling.id == now)
	end
end

local HEADS = {
	great = {
		"Great Relics",
		"Relics that change how you play. After each boss you may choose one of three, out of those you have opened. A climber carries only one.",
	},
	calling = { "Callings", "Seven more ways to be a climber. Choose yours under Calling before a climb." },
	floor = { "Floors", "New floors for the middle of the tower. They arrive in a coming update." },
}

function TowerTabs.deeds(body: ScrollingFrame)
	local s = MetaState.state
	if not s or not s.deeds then
		Panel.para(body, "Reading the wall...")
		return
	end
	local record = s.deeds
	local facts = { wins = s.wins or 0, bosses = bosses(s) }
	local done = 0
	for _, deed in Deeds.list do
		if record.done[deed.id] then
			done += 1
		end
	end
	Panel.para(
		body,
		`{done} of {#Deeds.list} deeds done. Pin up to {Deeds.PINS} and they follow you through a climb, at the side of your screen.`,
		C.text
	)
	for _, opens in { "great", "calling", "floor" } do
		local list = {}
		for _, deed in Deeds.list do
			if deed.opens == opens then
				table.insert(list, deed)
			end
		end
		local color = Deeds.COLORS[opens]
		Panel.heading(body, HEADS[opens][1]).TextColor3 = color
		Panel.para(body, HEADS[opens][2])
		local frame = grid(body, 2, #list, 112)
		for i, deed in list do
			local finished = record.done[deed.id] == true
			local progress = Deeds.progress(deed, record, facts)
			local f = cell(frame, i, if finished then color else nil)
			f.Name = "Deed_" .. deed.id
			Ui.diamond(f, Vector2.new(24, 28), 11, if finished then color else C.ring)
			if finished then
				Ui.diamond(f, Vector2.new(24, 29), 4.6, Color3.fromHex("fff0c6"))
			end
			local words = Ui.frame(f, { BackgroundTransparency = 1, Position = UDim2.fromOffset(46, 8), Size = UDim2.new(1, -56, 0, 64) })
			Ui.list(words, Enum.FillDirection.Vertical, 2)
			for order, part in { { deed.text, 16, if finished then color else C.text }, { `{deed.name}: {deed.line}`, 13, C.muted } } do
				Ui.text(words, part[1], part[2], part[3], {
					TextWrapped = true,
					AutomaticSize = Enum.AutomaticSize.Y,
					Size = UDim2.new(1, 0, 0, 0),
					LayoutOrder = order,
					Font = if order == 1 then Ui.font else Ui.bodyFont,
				})
			end
			if finished then
				says(f, if Deeds.ARRIVED[deed.id] then "Open to you" else "Done. Kept for you.", 14, color, 46, 78, 10, 22)
				continue
			end
			if deed.need > 1 then
				Panel.bar(f, progress / deed.need, color, {
					Position = UDim2.new(0, 46, 0, 90),
					Size = UDim2.new(1, -236, 0, 6),
				})
				Ui.text(f, `{progress} / {deed.need}`, 13, C.muted, {
					AnchorPoint = Vector2.new(1, 0),
					Position = UDim2.new(1, -112, 0, 82),
					Size = UDim2.fromOffset(70, 20),
					TextXAlignment = Enum.TextXAlignment.Right,
					Font = Ui.bodyFont,
				})
			end
			local pinned = table.find(record.pins, deed.id) ~= nil
			local b = Panel.button(f, if pinned then "Pinned" else "Pin", function()
				MetaState.ask("pin", { id = deed.id })
			end, {
				Name = "Pin_" .. deed.id,
				AnchorPoint = Vector2.new(1, 1),
				Position = UDim2.new(1, -8, 1, -8),
				Size = UDim2.fromOffset(94, 32),
				TextSize = 14,
			})
			if pinned then
				Ui.choose(b, color)
			end
		end
	end
end

-- The wall in the Hearth: its stones shine for the deeds this player has
-- done. Only they see it so.
local function light(stone: Instance)
	local s = MetaState.state
	local id = stone:GetAttribute("Deed")
	local deed = Deeds.byId[id or ""]
	if not deed or not stone:IsA("BasePart") or not s or not s.deeds then
		return
	end
	if s.deeds.done[id] then
		stone.Color = Deeds.COLORS[deed.opens]
		stone.Material = Enum.Material.Neon
	end
end

function TowerTabs.start()
	local function all()
		local hearth = Workspace:FindFirstChild("Hearth")
		for _, item in if hearth then hearth:GetDescendants() else {} do
			if item.Name == "DeedStone" then
				light(item)
			end
		end
	end
	MetaState.changed:Connect(function(op)
		if op == "state" then
			all()
		end
	end)
	all()
end

return TowerTabs
