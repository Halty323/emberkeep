--!nonstrict
-- Choices that pause your hands but not the game: picking a spellbook at
-- the start, a relic at a reliquary, Death's bargain at a dark altar, and
-- the results screen at the end.
--
-- As in the original, the choices are not in a box: each card stands on its
-- own over the darkened room, dealt one after another, and lit by it.

local Players = game:GetService("Players")
local StarterGui = game:GetService("StarterGui")

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Deeds = require(Shared.Deeds)
local Format = require(Shared.Format)
local Goals = require(Shared.Goals)
local Net = require(Shared.Net)
local Raids = require(Shared.Raids)
local Relics = require(Shared.Relics)
local Waking = require(Shared.Waking)

local BookPreview = require(script.Parent.BookPreview)
local Icons = require(script.Parent.Icons)
local Lamplight = require(script.Parent.Lamplight)
local Motion = require(script.Parent.Motion)
local Sounds = require(script.Parent.Sounds)
local Ui = require(script.Parent.Ui)
local WakeCards = require(script.Parent.WakeCards)

local Menus = {}

local player = Players.LocalPlayer
local chooseEvent = Net.event("Choose")

local gui: ScreenGui
local current: Frame? = nil
-- A raider who left early reads the results after their raid has ended for
-- them, so the end does not close those.
local staysOpen = false

function Menus.isOpen(): boolean
	return current ~= nil
end

local function close()
	if current then
		current:Destroy()
		current = nil
		Ui.blurWorld("choice", false)
		Lamplight.settle(gui)
	end
	staysOpen = false
end

-- The dark over the room, with the hearth's emblem, a title and a quiet
-- line at the top. What comes under them goes in the frame it returns, a
-- list from top to bottom. `slab` puts it all on one piece of stone.
-- `tight` sets the emblem beside the title, for a page that needs a small
-- phone's whole height.
local function overlay(title: string, line: string?, width: number, height: number, slab: boolean?, color: Color3?, tight: boolean?): Frame
	close()
	local shade = Ui.frame(gui, { Size = UDim2.fromScale(1, 1), BackgroundColor3 = Color3.fromRGB(6, 8, 8), BackgroundTransparency = 0.28 })
	shade.Active = true
	Motion.embers(shade)(true)
	local holder = Ui.frame(shade, {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromOffset(width, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		BackgroundTransparency = 1,
	})
	-- Scaled to fit the screen, never below the size a thumb can still tap.
	Ui.fitTo(holder, width + 40, height + 20, 0.55)
	local panel = holder
	local emblem
	if slab then
		panel = Ui.frame(holder, {
			Size = UDim2.new(1, 0, 0, 0),
			AutomaticSize = Enum.AutomaticSize.Y,
			BackgroundTransparency = 0.08,
		})
		Ui.slab(panel)
		Ui.padding(panel, 18)
		-- Set in the slab's top edge, like a clasp.
		emblem = Ui.emblem(holder, UDim2.new(0.5, 0, 0, 0), 13, color)
		emblem.BackgroundTransparency = 0
		emblem.ZIndex = 3
	else
		local top = Ui.frame(panel, { BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, if tight then 0 else 42), LayoutOrder = 0 })
		emblem = Ui.emblem(top, if tight then UDim2.new(0.5, -250, 0, 30) else UDim2.new(0.5, 0, 0, 20), 11, color)
	end
	Ui.list(panel, Enum.FillDirection.Vertical, if slab then 10 else 8, Enum.HorizontalAlignment.Center)
	Ui.text(panel, title, 32, Ui.colors.text, {
		Font = Ui.headFont,
		TextXAlignment = Enum.TextXAlignment.Center,
		Size = UDim2.new(1, 0, 0, 40),
		LayoutOrder = 1,
	})
	if line then
		Ui.text(panel, line, 17, Ui.colors.muted, {
			Font = Ui.bodyFont,
			TextXAlignment = Enum.TextXAlignment.Center,
			Size = UDim2.new(1, 0, 0, 24),
			LayoutOrder = 2,
		})
	end
	current = shade
	Ui.blurWorld("choice", true)
	Motion.fade(shade, 1, 0.28, 0.25)
	if slab then
		Motion.rise(holder, UDim2.fromScale(0.5, 0.5))
	end
	Lamplight.kindle(gui, emblem, 0.6)
	return panel
end

-- A row of cards, each in a place of its own so that it can be dealt there.
local GAP = 16
local function dealt(panel: Instance, width: number, height: number): (number) -> Frame
	local row = Ui.frame(panel, { BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, height + 10), LayoutOrder = 3 })
	local layout = Ui.list(row, Enum.FillDirection.Horizontal, GAP, Enum.HorizontalAlignment.Center)
	layout.VerticalAlignment = Enum.VerticalAlignment.Center
	return function(i: number): Frame
		return Ui.frame(row, { BackgroundTransparency = 1, Size = UDim2.fromOffset(width, height), LayoutOrder = i })
	end
end

local WIDE = 1130
local TALL = 350

local function centred(parent: Instance, text: string, size: number, color: Color3, y: number, h: number, wrap: boolean?): TextLabel
	return Ui.text(parent, text, size, color, {
		Position = UDim2.fromOffset(16, y),
		Size = UDim2.new(1, -32, 0, h),
		TextXAlignment = Enum.TextXAlignment.Center,
		TextWrapped = wrap == true,
		TextYAlignment = if wrap then Enum.TextYAlignment.Top else Enum.TextYAlignment.Center,
		Font = if wrap then Ui.bodyFont else Ui.font,
	})
end

-- Which of the proving ground's two scenes shows a book at its best, and
-- the words for it.
local SUITS = {
	crowd = { "Best in a crowd", "pack" },
	single = { "Best on one foe", "boss" },
	both = { "Good at both", "pack" },
}

-- A relic, a spellbook or an item to take, `wide` across.
local function card(place: Instance, option, order: number, wide: number, onPick: () -> ())
	local color = option.color or Ui.colors.panelEdge
	local isBook = option.kind ~= nil and option.element ~= nil
	local b, face = Ui.tile(place, {
		Name = "Card",
		Size = UDim2.fromScale(1, 1),
		BackgroundColor3 = Color3.fromHex("3a3d36"),
		BackgroundTransparency = 0.06,
	}, color:Lerp(Ui.colors.panelEdge, 0.35), 6)
	Ui.pins(face)
	local label = if isBook then `{option.element} spellbook` elseif option.rarity then `{option.rarity} relic` else ""
	centred(face, string.upper(option.note or label), 13, if option.note then Ui.colors.gold else color, 15, 18)
	-- A living book is cast in front of you; anything else is its emblem.
	local suits = SUITS[option.suits or ""]
	if not (isBook and BookPreview.open(face, option.id, UDim2.new(0.5, 0, 0, 37), wide - 32, 88, if suits then suits[2] else nil)) then
		Icons.medallion(face, UDim2.new(0.5, 0, 0, 82), color, isBook)
	end
	centred(face, option.name, 21, Ui.colors.text, 128, 32).Font = Ui.headFont
	Ui.rule(face, { Position = UDim2.fromOffset(22, 165), Size = UDim2.new(1, -44, 0, 1) })
	local body = centred(face, option.description, 16, Ui.colors.muted:Lerp(Ui.colors.text, 0.45), 172, 88, true)
	-- Under it: what kind it is and, in a raid, who has it already.
	local foot, footColor = "", Ui.colors.muted
	if option.held then
		foot = `{option.held} {if string.find(option.held, ", ", 1, true) then "carry" else "carries"} it`
		footColor = if option.full then Ui.colors.danger else Ui.colors.ward
	elseif suits then
		foot = string.upper(suits[1])
	elseif option.damage then
		local kind = if option.kind ~= "projectile" then option.kind else option.pattern
		foot = `{string.upper(kind)} · {Format.number(option.damage, 1)} every {Format.number(option.cooldown, 2)}s`
	elseif option.says then
		-- What it would do to the very book in your hands (Shared/Gauge).
		foot = option.says
		footColor = if option.good == 1 then Ui.colors.ward elseif option.good == -1 then Ui.colors.danger else Ui.colors.gold
	elseif option.tag then
		foot, footColor = string.upper(option.tag), color
	end
	centred(face, foot, 13, footColor, 264, 18)
	local take =
		Ui.button(face, option.take or (if option.full then "Taken" elseif isBook then "Take up the book" else "Take this relic"), nil, {
			Name = "Take",
			AnchorPoint = Vector2.new(0.5, 1),
			Position = UDim2.new(0.5, 0, 1, -16),
			Size = UDim2.new(1, -34, 0, 46),
			TextSize = 18,
		})
	if option.full then
		for _, piece in { b, take } do
			piece:SetAttribute("Off", true)
		end
		Ui.unchoose(take, Ui.colors.ring)
		take.TextColor3 = Ui.colors.muted
		body.TextColor3 = Ui.colors.muted
	end
	local function pick()
		if option.full then
			return
		end
		Sounds.play("click")
		onPick()
	end
	b.Activated:Connect(pick)
	take.Activated:Connect(pick)
	Motion.rise(b, UDim2.new(), 70, 0.05 * order)
	return b
end

local DEATH = Color3.fromHex("cdb6ef")

-- One of Death's offers: what you take, and the two ways to pay for it.
local BARGAIN_TALL = 366
local function bargainCard(place: Instance, option, order: number, wide: number, onPay: (string) -> ())
	local color = option.color or DEATH
	local f = Ui.frame(place, { BackgroundColor3 = Color3.fromHex("332c39"), BackgroundTransparency = 0.05, Size = UDim2.fromScale(1, 1) })
	Ui.slab(f, color:Lerp(Ui.colors.panelEdge, 0.3))
	Ui.pins(f)
	centred(f, string.upper(option.tag or option.rarity or ""), 13, color, 15, 18)
	centred(f, option.name, 21, Ui.colors.text, 36, 32).Font = Ui.headFont
	Ui.rule(f, { Position = UDim2.fromOffset(22, 73), Size = UDim2.new(1, -44, 0, 1), BackgroundColor3 = color })
	-- A book, or what a dark page would make of yours, is cast above its words.
	local shown = BookPreview.open(f, option.book, UDim2.new(0.5, 0, 0, 78), wide - 34, 62) ~= nil
	centred(
		f,
		option.description,
		if shown then 14 else 16,
		Ui.colors.muted:Lerp(Ui.colors.text, 0.45),
		if shown then 142 else 80,
		if shown then 58 else 80,
		true
	).TextTruncate =
		Enum.TextTruncate.AtEnd
	local top, step = if shown then 200 else 164, if shown then 76 else 96
	for i, price in { { "curse", option.curse, "Pay with the curse" }, { "trial", option.trial, "Face the trial" } } do
		local y = top + (i - 1) * step
		centred(f, price[2], if shown then 13 else 14, DEATH, y, if shown then 36 else 44, true)
		local pay = Ui.button(f, price[3], Color3.fromHex("4a3552"), {
			Position = UDim2.fromOffset(17, y + (if shown then 35 else 47)),
			Size = UDim2.new(1, -34, 0, if shown then 36 else 40),
			TextSize = 17,
		})
		pay.Activated:Connect(function()
			Sounds.play("curse")
			onPay(price[1])
		end)
	end
	Motion.rise(f, UDim2.new(), 70, 0.05 * order)
	return f
end

-- A torn page: your book as it is, and as it would be, both casting. Lay
-- it, burn it, hand it to a friend, or leave it on its stone.
local PAGE = Color3.fromHex("f0dcb0")
local PAGE_TALL = 304

local function pageSide(place: Instance, head: string, book, wide: number, order: number, color: Color3, foot: string)
	local f = Ui.frame(place, { BackgroundTransparency = 0.05, Size = UDim2.fromScale(1, 1) })
	Ui.slab(f, color:Lerp(Ui.colors.panelEdge, 0.35))
	centred(f, string.upper(head), 13, color, 13, 18)
	BookPreview.open(f, book.id, UDim2.new(0.5, 0, 0, 36), wide - 34, 158)
	centred(f, book.name, 21, Ui.colors.text, 202, 32).Font = Ui.headFont
	centred(f, book.say, 17, Ui.colors.text, 236, 26)
	centred(f, foot, 14, Ui.colors.muted, 264, 22)
	Motion.rise(f, UDim2.new(), 70, 0.05 * order)
end

local function pageOffer(message)
	local panel = overlay(message.title, `{message.lineName}: {message.says}`, WIDE, 546, false, PAGE)
	local function answer(what: string, to: number?)
		chooseEvent:FireServer({ kind = "page", key = message.key, what = what, to = to })
		close()
	end
	local wide = 520
	local place = dealt(panel, wide, PAGE_TALL)
	pageSide(place(1), "Your book", message.before, wide, 1, Ui.colors.muted, `Its {string.lower(message.lineName)} today`)
	if message.after then
		local foot = `Hits {message.boost}% harder`
		if message.fault then
			foot ..= ` · but {message.fault}`
		end
		pageSide(place(2), "With this page", message.after, wide, 2, PAGE, foot)
	end
	local function row(order: number, height: number): Frame
		local r = Ui.frame(panel, { BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, height), LayoutOrder = order })
		Ui.list(r, Enum.FillDirection.Horizontal, 14, Enum.HorizontalAlignment.Center)
		return r
	end
	local buttons = row(4, 46)
	local function press(parent: Instance, text: string, color: Color3?, width: number, height: number, order: number, fn: () -> ())
		local b = Ui.button(parent, text, color, { Size = UDim2.fromOffset(width, height), TextSize = 18, LayoutOrder = order })
		b.Activated:Connect(function()
			Sounds.play("click")
			fn()
		end)
		return b
	end
	if message.after then
		press(buttons, "Lay it in your book", nil, 270, 46, 1, function()
			answer("lay")
		end)
	end
	press(buttons, `Burn it for {message.coins} coins`, Ui.colors.button, 250, 46, 2, function()
		answer("burn")
	end)
	press(buttons, "Decide later", Ui.colors.button, 190, 46, 3, close)
	if #message.friends > 0 then
		local gifts = row(5, 42)
		for i, friend in message.friends do
			local b = press(gifts, `Give it to {friend.name}`, Color3.fromHex("3a4a3a"), 270, 42, i, function()
				answer("give", friend.userId)
			end)
			local words = b:FindFirstChild("Words")
			if words then
				words.TextTruncate = Enum.TextTruncate.AtEnd
			end
		end
	end
end

function Menus.offer(message)
	if message.kind == "close" then
		close()
		return
	elseif message.kind == "page" then
		pageOffer(message)
		return
	end
	local count = #message.options
	local function widthOf(most: number): number
		return math.min(most, (WIDE - GAP * (count - 1)) // math.max(1, count))
	end
	if message.kind == "bargain" then
		local panel = overlay(
			message.title or "Death's bargain",
			"Take one thing. A curse lasts the rest of the climb; a trial holds the curse back, if you win it.",
			WIDE,
			546,
			false,
			DEATH
		)
		local place = dealt(panel, widthOf(330), BARGAIN_TALL)
		for i, option in message.options do
			bargainCard(place(i), option, i, widthOf(330), function(price)
				chooseEvent:FireServer({ kind = "bargain", key = message.key, index = i, price = price })
				close()
			end)
		end
		local leave = Ui.button(panel, "Walk away", Ui.colors.button, { LayoutOrder = 4, Size = UDim2.fromOffset(260, 44) })
		leave.Activated:Connect(close)
		return
	end
	-- The gate of a raid waits for every draft, so a draft is not put off.
	local draft = string.sub(tostring(message.key), 1, 6) == "draft:"
	local line = message.line
		or (
			if message.kind == "book"
				then "Every seed writes four books. Which one fits your hands?"
				elseif draft then "Everyone drafts their own. The gate opens when all are done."
				else "Choose one. Let it change the way you play."
		)
	local panel = overlay(message.title or "Choose", line, WIDE, 530, false, message.color)
	local place = dealt(panel, widthOf(320), TALL)
	for i, option in message.options do
		card(place(i), option, i, widthOf(320), function()
			chooseEvent:FireServer({ kind = message.kind, key = message.key, index = i })
			close()
		end)
	end
	if (message.kind == "relic" or message.kind == "folk") and not draft then
		local later = Ui.button(
			panel,
			if message.kind == "folk" then "Not today" else "Decide later",
			Ui.colors.button,
			{ LayoutOrder = 4, Size = UDim2.fromOffset(260, 44) }
		)
		later.Activated:Connect(close)
	end
end

-- A small heading in the results' columns.
local function columnHead(parent: Instance, text: string, order: number)
	local t = Ui.text(parent, string.upper(text), 14, Ui.colors.muted, { LayoutOrder = order })
	t.Font = Ui.font
	return t
end

-- One "label ... value" line in a column.
local function statRow(parent: Instance, label: string, value: string, order: number, color: Color3?)
	local row = Ui.frame(parent, { BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 22), LayoutOrder = order })
	local l = Ui.text(row, label, 17, Ui.colors.text, { Size = UDim2.new(0.68, 0, 1, 0) })
	l.Font = Ui.bodyFont
	Ui.text(
		row,
		value,
		17,
		color or Ui.colors.gold,
		{ Size = UDim2.new(0.32, 0, 1, 0), Position = UDim2.fromScale(0.68, 0), TextXAlignment = Enum.TextXAlignment.Right }
	)
	return row
end

local function column(parent: Instance, order: number): Frame
	local col = Ui.frame(parent, {
		Size = UDim2.fromOffset(410, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		BackgroundColor3 = Ui.colors.shadow,
		BackgroundTransparency = 0.35,
		LayoutOrder = order,
	})
	Ui.inset(col)
	Ui.padding(col, 12)
	Ui.list(col, Enum.FillDirection.Vertical, 4)
	return col
end

local function wrapped(parent: Instance, text: string, size: number, color: Color3, order: number): TextLabel
	local t = Ui.text(parent, text, size, color, {
		TextWrapped = true,
		AutomaticSize = Enum.AutomaticSize.Y,
		Size = UDim2.new(1, 0, 0, size + 4),
		LayoutOrder = order,
		RichText = true,
	})
	t.Font = Ui.bodyFont
	return t
end

-- "Warm Wax, Quick Wick and 4 more".
local function relicNames(ids: { string }, most: number): string
	local names = {}
	for i, id in ids do
		if i > most then
			break
		end
		local relic = Relics.byId[id]
		table.insert(names, if relic then relic.name else id)
	end
	if #ids == 0 then
		return "No relics"
	end
	local text = table.concat(names, ", ")
	if #ids > most then
		text ..= ` and {#ids - most} more`
	end
	return text
end

-- A teammate's card on the party row: their build, and Add Friend when
-- you are not friends yet.
local function partyCard(parent: Instance, member, order: number)
	local slab = Ui.frame(parent, {
		Size = UDim2.fromOffset(200, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		BackgroundColor3 = Ui.colors.shadow,
		BackgroundTransparency = 0.3,
		LayoutOrder = order,
	})
	Ui.inset(slab, member.color)
	Ui.padding(slab, 8)
	Ui.list(slab, Enum.FillDirection.Vertical, 2)
	Ui.text(slab, member.name, 17, Ui.colors.text, { LayoutOrder = 1, TextTruncate = Enum.TextTruncate.AtEnd })
	local book = Ui.text(slab, member.book, 14, member.color, { LayoutOrder = 2, TextTruncate = Enum.TextTruncate.AtEnd })
	book.Font = Ui.bodyFont
	local roots = if #member.roots > 0 then `{table.concat(member.roots, " · ")} Roots` else "No Roots yet"
	local line = Ui.text(slab, `{#member.relics} relics · {member.kills} foes · {roots}`, 13, Ui.colors.muted, {
		LayoutOrder = 3,
		TextWrapped = true,
		AutomaticSize = Enum.AutomaticSize.Y,
		Size = UDim2.new(1, 0, 0, 16),
	})
	line.Font = Ui.bodyFont
	if member.userId == player.UserId then
		return
	end
	local other = Players:GetPlayerByUserId(member.userId)
	if not other then
		return
	end
	local add = Ui.button(slab, "Add Friend", Color3.fromHex("3a4a3a"), { Size = UDim2.new(1, 0, 0, 28), LayoutOrder = 4, Visible = false })
	Ui.sizeText(add, 15)
	add.Activated:Connect(function()
		Sounds.play("click")
		pcall(function()
			StarterGui:SetCore("PromptSendFriendRequest", other)
		end)
		add.Text = "Request sent"
		add.Active = false
	end)
	task.spawn(function()
		local ok, friends = pcall(function()
			return player:IsFriendsWith(member.userId)
		end)
		if ok and not friends and add.Parent then
			add.Visible = true
		end
	end)
end

-- One line of this climb's book stays on the shelf in the Hearth, and one of
-- the next climb's four books is written with it.
local function shelfCard(parent: Instance, shelf, order: number)
	local slab = Ui.frame(parent, {
		Size = UDim2.new(1, -24, 0, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		BackgroundColor3 = Ui.colors.shadow,
		BackgroundTransparency = 0.25,
		LayoutOrder = order,
	})
	Ui.inset(slab, PAGE)
	Ui.padding(slab, 10)
	Ui.list(slab, Enum.FillDirection.Vertical, 6)
	Ui.text(slab, "YOUR SHELF", 13, Ui.colors.muted, { LayoutOrder = 1 })
	Ui.text(slab, "Keep one line for your next climb", 20, PAGE, { LayoutOrder = 2 })
	local held = false
	for _, line in shelf.lines do
		held = held or line.page == shelf.kept
	end
	local note = wrapped(
		slab,
		if shelf.keptSays and not held
			then `Kept from before: {shelf.keptSays}. Pick a line to keep it instead.`
			else "One of your next four books will be written with it.",
		15,
		Ui.colors.text,
		3
	)
	local grid = Ui.frame(slab, { BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 122), LayoutOrder = 4 })
	local layout = Instance.new("UIGridLayout")
	layout.CellSize = UDim2.new(1 / 3, -7, 0, 56)
	layout.CellPadding = UDim2.fromOffset(10, 10)
	layout.SortOrder = Enum.SortOrder.LayoutOrder
	layout.Parent = grid
	local tiles = {}
	for i, line in shelf.lines do
		local b, face = Ui.tile(grid, { Name = `Keep{line.name}`, LayoutOrder = i }, nil, 4)
		tiles[i] = b
		Ui.text(face, string.upper(line.name), 12, Ui.colors.muted, { Position = UDim2.fromOffset(12, 6), Size = UDim2.new(1, -24, 0, 18) })
		local says = Ui.text(face, line.says, 15, Ui.colors.text, {
			Position = UDim2.fromOffset(12, 26),
			Size = UDim2.new(1, -24, 0, 22),
			TextTruncate = Enum.TextTruncate.AtEnd,
		})
		says.Font = Ui.bodyFont
		if line.page == shelf.kept then
			Ui.choose(b, PAGE)
		end
		b.Activated:Connect(function()
			Sounds.play("click")
			for j, other in tiles do
				if j == i then
					Ui.choose(other, PAGE)
				else
					Ui.unchoose(other)
				end
			end
			note.Text = "Kept. One of your next four books will be written with it."
			chooseEvent:FireServer({ kind = "shelf", key = line.line })
		end)
	end
end

-- The way out of the results: when the server sends everyone home.
local function countdown(parent: Instance, deadline: number, props: { [string]: any }?)
	local auto = Ui.text(parent, "", 14, Ui.colors.muted, props or { TextXAlignment = Enum.TextXAlignment.Center, LayoutOrder = 8 })
	task.spawn(function()
		while current and auto.Parent do
			auto.Text = `Back to the Hearth in {math.max(0, math.ceil(deadline - os.clock()))}s`
			task.wait(0.5)
		end
	end)
end

local GRUDGE = Color3.fromHex("ff8a72")

-- "a charger" and "The Hearth Warden", inside a sentence.
local function inside(kind: string): string
	return if string.sub(kind, 1, 4) == "The " then "the " .. string.sub(kind, 5) else kind
end

-- Who felled you, what it took, and where it waits.
local function grudgeText(grudge): string
	local text = `<b>{grudge.name}</b>, {inside(grudge.kind)}, `
	text ..= if grudge.wins > 1 then `has felled you {Format.times(grudge.wins)}` else "put your light out"
	text ..= `. It waits on floor {grudge.floor}, casting your {grudge.book}`
	if #grudge.took > 0 then
		text ..= `, and it holds your {Format.list(grudge.took)}`
	end
	return text .. ". Beat it to take everything back."
end

local function deedText(ids: { string }): string
	local says = {}
	for i, id in ids do
		local deed = Deeds.byId[id]
		if i <= 2 and deed then
			table.insert(
				says,
				`<b>{deed.text}</b> ({Deeds.KINDS[deed.opens]}: {deed.name}{if deed.opens == "floor" then ", on your next climb" else ""})`
			)
		end
	end
	return table.concat(says, " · ") .. (if #ids > 2 then ` and {#ids - 2} more` else "")
end

-- The first page after a climb: how the tower has changed. Whoever felled
-- you has a name now, and one of three things wakes. What the climb paid
-- comes after it.
local function towerPage(message, title: string, sub: string, deadline: number, next: () -> ())
	local wake = message.wake or {}
	local noted = message.grudge ~= nil or (message.deeds ~= nil and #message.deeds > 0)
	local panel = overlay(title, sub, WIDE, if noted then 544 else 508, false, if message.won then nil else Color3.fromHex("c9845a"), noted)
	local strip =
		Ui.frame(panel, { BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, LayoutOrder = 3 })
	Ui.list(strip, Enum.FillDirection.Horizontal, 14, Enum.HorizontalAlignment.Center)
	local parts = {}
	if message.grudge then
		table.insert(parts, { "Someone holds a grudge", grudgeText(message.grudge), GRUDGE })
	end
	if message.deeds and #message.deeds > 0 then
		table.insert(parts, { if #message.deeds == 1 then "A deed done" else "Deeds done", deedText(message.deeds), Ui.colors.gold })
	end
	for i, part in parts do
		local note = Ui.frame(strip, {
			Size = UDim2.fromOffset(if #parts == 1 then 820 else 556, 76),
			BackgroundColor3 = Ui.colors.shadow,
			BackgroundTransparency = 0.25,
			LayoutOrder = i,
		})
		Ui.inset(note, part[3])
		Ui.text(note, string.upper(part[1]), 12, part[3], { Position = UDim2.fromOffset(14, 7), Size = UDim2.new(1, -28, 0, 17) })
		Ui.text(note, part[2], 15, Ui.colors.text, {
			Position = UDim2.fromOffset(14, 26),
			Size = UDim2.new(1, -28, 0, 48),
			TextWrapped = true,
			TextYAlignment = Enum.TextYAlignment.Top,
			RichText = true,
			Font = Ui.bodyFont,
		})
	end
	local ask = if #wake > 0
		then "Something in the tower stirs. Choose what wakes for your next climb."
		else "Clear a floor, and you choose what wakes in the tower next."
	local line = Ui.text(panel, ask, 18, Ui.colors.gold, {
		TextXAlignment = Enum.TextXAlignment.Center,
		Size = UDim2.new(1, 0, 0, 26),
		LayoutOrder = 4,
	})
	local go
	if #wake > 0 then
		local row = Ui.frame(panel, { BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, WakeCards.TALL + 6), LayoutOrder = 5 })
		local layout = Ui.list(row, Enum.FillDirection.Horizontal, GAP, Enum.HorizontalAlignment.Center)
		layout.VerticalAlignment = Enum.VerticalAlignment.Center
		local cards = {}
		for i, id in wake do
			local place = Ui.frame(row, { BackgroundTransparency = 1, Size = UDim2.fromOffset(350, WakeCards.TALL), LayoutOrder = i })
			cards[id] = WakeCards.card(place, id, function()
				chooseEvent:FireServer({ kind = "wake", key = id })
				WakeCards.taken(cards, id)
				Sounds.play("levelup")
				line.Text = WakeCards.woken(Waking.byId[id])
				line.TextColor3 = Waking.byId[id].color
				go.Text = "See what this climb paid"
			end)
			Motion.rise(cards[id], UDim2.new(), 70, 0.12 * i)
		end
	end
	local buttons = Ui.frame(panel, { BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 46), LayoutOrder = 7 })
	go = Ui.button(buttons, if #wake > 0 then "Choose later in the Hearth" else "See what this climb paid", nil, {
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.fromScale(0.5, 0),
		Size = UDim2.fromOffset(300, 44),
		TextSize = 18,
	})
	go.Activated:Connect(function()
		Sounds.play("click")
		next()
	end)
	-- Beside the button: on a phone there is no room under it.
	countdown(buttons, deadline, {
		Position = UDim2.new(0.5, 170, 0, 12),
		Size = UDim2.fromOffset(260, 20),
	})
end

local receipt: (any, string, string, number) -> ()

function Menus.results(message)
	local quick = message.mode == "quick"
	local raid = Raids.ofMode(message.mode)
	local wings = message.wings or {}
	local title = if raid
			and message.won
			and not message.left
		then "The crown is broken"
		elseif raid then `{#wings} wing{if #wings == 1 then "" else "s"} cleared`
		elseif message.won and quick then "Quick Climb complete"
		elseif message.won then "You reached the light"
		else "Your light went out"
	Sounds.play(if message.won then "victory" else "defeat")
	if message.levelAfter > message.levelBefore then
		task.delay(2.2, Sounds.play, "levelup")
	end
	local minutes = math.floor(message.seconds / 60)
	local seconds = message.seconds % 60
	local sub = `{message.floor} · {minutes}:{string.format("%02d", seconds)}`
	if raid then
		sub = `{message.modeName or Raids.NAME} · {minutes}:{string.format("%02d", seconds)}`
		if #wings > 0 then
			sub ..= ` · {table.concat(wings, ", ")}`
		end
	elseif message.lastFloor then
		sub ..= ` · floor {message.floorNumber} of {message.lastFloor}`
	end
	if not message.won and message.cause and not raid then
		sub ..= ` · felled by {message.cause}`
	end
	local deadline = os.clock() + (message.autoReturn or 60)
	if message.wake or message.grudge or message.deeds then
		towerPage(message, title, sub, deadline, function()
			receipt(message, title, sub, deadline)
		end)
		staysOpen = message.left == true
	else
		receipt(message, title, sub, deadline)
	end
end

-- What the climb paid, what happened in it, and where to go next.
function receipt(message, title: string, sub: string, deadline: number)
	local quick, raid = message.mode == "quick", Raids.ofMode(message.mode)
	-- After the first page the title has been read already.
	local heading = if message.wake or message.grudge or message.deeds then "What it paid" else title
	local panel = overlay(heading, sub, 900, 556, true, if message.won then nil else Color3.fromHex("c9845a"))
	staysOpen = message.left == true

	local body = Instance.new("ScrollingFrame")
	body.BackgroundTransparency = 1
	body.BorderSizePixel = 0
	body.Size = UDim2.new(1, 0, 0, 326)
	body.CanvasSize = UDim2.new()
	body.AutomaticCanvasSize = Enum.AutomaticSize.Y
	body.ScrollBarThickness = 6
	body.ScrollBarImageColor3 = Ui.colors.panelEdge
	body.LayoutOrder = 3
	body.Parent = panel
	Ui.list(body, Enum.FillDirection.Vertical, 10, Enum.HorizontalAlignment.Center)

	local columns = Ui.frame(body, { BackgroundTransparency = 1, Size = UDim2.new(1, -8, 0, 0), AutomaticSize = Enum.AutomaticSize.Y })
	columns.LayoutOrder = 1
	local columnsLayout = Ui.list(columns, Enum.FillDirection.Horizontal, 12, Enum.HorizontalAlignment.Center)
	columnsLayout.VerticalAlignment = Enum.VerticalAlignment.Top

	-- What it paid.
	local rewards = column(columns, 1)
	columnHead(rewards, "Rewards", 1)
	for i, line in message.lines do
		-- Some lines pay Embers instead of XP.
		statRow(rewards, line.label, if line.embers then `+{line.embers} Embers` else `+{line.xp} XP`, 1 + i)
	end
	local total = Ui.text(rewards, `+{message.xp} XP · +{message.embers} Embers`, 22, Ui.colors.gold, { LayoutOrder = 100 })
	total.Font = Ui.headFont
	if message.levelAfter > message.levelBefore then
		Ui.text(rewards, `Level up! You are level {message.levelAfter}`, 19, Color3.fromHex("ffe27a"), { LayoutOrder = 101 })
	end
	local extras = {}
	for _, line in message.unlocks do
		table.insert(extras, line)
	end
	if #message.discoveries > 0 then
		table.insert(extras, `New in your journal: {table.concat(message.discoveries, ", ")}`)
	end
	if #extras > 0 then
		wrapped(rewards, table.concat(extras, "\n"), 15, Ui.colors.text, 102)
	end

	-- What happened, and what you climbed with.
	local recap = column(columns, 2)
	columnHead(recap, if raid then "This raid" else "This climb", 1)
	local r = message.recap or {}
	statRow(recap, "Biggest hit", tostring(r.bestHit or 0), 2)
	statRow(recap, "Longest reaction chain", if (r.bestChain or 0) > 0 then `×{r.bestChain}` else "none", 3)
	statRow(recap, "Foes defeated", tostring(r.kills or 0), 4)
	statRow(recap, "Rooms cleared", tostring(r.rooms or 0), 5)
	if (r.downs or 0) > 0 then
		statRow(recap, "Times your light went out", tostring(r.downs), 6, Ui.colors.danger)
	end
	local build = message.build
	if build then
		columnHead(recap, "Your build", 10)
		local book = Ui.text(recap, build.book, 18, build.color, { LayoutOrder = 11, TextTruncate = Enum.TextTruncate.AtEnd })
		book.Font = Ui.headFont
		if #build.roots > 0 then
			wrapped(recap, `Ember Tree: {table.concat(build.roots, " and ")} Roots`, 15, Ui.colors.muted, 12)
		end
		wrapped(recap, relicNames(build.relics, 8), 15, Ui.colors.text, 13)
	end

	if message.shelf then
		shelfCard(body, message.shelf, 2)
	end

	-- The party, with a way to keep in touch.
	local party = message.party or {}
	if #party > 1 then
		local row = Ui.frame(body, { BackgroundTransparency = 1, Size = UDim2.new(1, -8, 0, 0), AutomaticSize = Enum.AutomaticSize.Y })
		row.LayoutOrder = 3
		local layout = Ui.list(row, Enum.FillDirection.Horizontal, 10, Enum.HorizontalAlignment.Center)
		layout.Wraps = true
		for i, member in party do
			partyCard(row, member, i)
		end
	end

	-- One next goal.
	local goal = message.goal
	if goal then
		local color = Goals.COLORS[goal.kind] or Ui.colors.gold
		local goalCard = Ui.frame(body, {
			Size = UDim2.new(1, -24, 0, 0),
			AutomaticSize = Enum.AutomaticSize.Y,
			BackgroundColor3 = Ui.colors.shadow,
			BackgroundTransparency = 0.25,
			LayoutOrder = 4,
		})
		Ui.inset(goalCard, color)
		Ui.padding(goalCard, 10)
		Ui.list(goalCard, Enum.FillDirection.Vertical, 2)
		Ui.text(goalCard, "NEXT GOAL", 13, Ui.colors.muted, { LayoutOrder = 1 })
		Ui.text(goalCard, goal.title, 20, color, { LayoutOrder = 2, TextWrapped = true, AutomaticSize = Enum.AutomaticSize.Y })
		wrapped(goalCard, goal.line, 16, Ui.colors.text, 3)
	end

	local buttons = Ui.frame(panel, { BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 46), LayoutOrder = 7 })
	Ui.list(buttons, Enum.FillDirection.Horizontal, 16, Enum.HorizontalAlignment.Center)
	local back = Ui.button(buttons, "Back to the Hearth", Ui.colors.button)
	local again = Ui.button(buttons, if raid then "Raid again" elseif quick then "Quick Climb again" else "Climb again", nil)
	if message.left then
		again:Destroy() -- the others are still in there
	end
	countdown(panel, deadline)
	back.Activated:Connect(function()
		chooseEvent:FireServer({ kind = "results", key = "lobby" })
		close()
	end)
	if message.left then
		return
	end
	again.Activated:Connect(function()
		chooseEvent:FireServer({ kind = "results", key = "again" })
		again.Text = "Waiting for the party..."
		again.Active = false
	end)
end

function Menus.start()
	gui = Ui.screen("EmberkeepMenus", 5)
	Net.event("Offer").OnClientEvent:Connect(Menus.offer)
	Net.event("Results").OnClientEvent:Connect(Menus.results)
	-- A menu left open when the climb ends or you leave it closes itself.
	player:GetAttributeChangedSignal("InRun"):Connect(function()
		if player:GetAttribute("InRun") ~= true and not staysOpen then
			close()
		end
	end)
end

return Menus
