--!nonstrict
-- Choices that pause your hands but not the game: picking a spellbook at
-- the start, a relic at a reliquary, Death's bargain at a dark altar, and
-- the results screen at the end.

local Players = game:GetService("Players")
local StarterGui = game:GetService("StarterGui")

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Format = require(Shared.Format)
local Goals = require(Shared.Goals)
local Net = require(Shared.Net)
local Raids = require(Shared.Raids)
local Relics = require(Shared.Relics)

local Sounds = require(script.Parent.Sounds)
local Ui = require(script.Parent.Ui)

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
	end
	staysOpen = false
end

local function overlay(title: string): (Frame, Frame)
	close()
	local shade = Ui.frame(gui, { Size = UDim2.fromScale(1, 1), BackgroundColor3 = Color3.new(0, 0, 0), BackgroundTransparency = 0.45 })
	shade.Active = true
	local panel = Ui.frame(shade, {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromOffset(880, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		BackgroundTransparency = 0.05,
	})
	local limit = Instance.new("UISizeConstraint")
	limit.MaxSize = Vector2.new(math.huge, 640)
	limit.Parent = panel
	-- Scaled to fit the screen, never below the size a thumb can still tap.
	Ui.fitTo(panel, 920, 660, 0.55)
	Ui.corner(panel, 16)
	Ui.stroke(panel, Ui.colors.warm, 2)
	Ui.padding(panel, 18)
	Ui.list(panel, Enum.FillDirection.Vertical, 12, Enum.HorizontalAlignment.Center)
	local heading = Ui.text(panel, title, 34, Ui.colors.gold, { TextXAlignment = Enum.TextXAlignment.Center, LayoutOrder = 1 })
	heading.Font = Enum.Font.Fantasy
	current = shade
	return shade, panel
end

local function card(parent: Instance, option, order: number, onPick: () -> (), narrow: boolean?)
	local b = Instance.new("TextButton")
	b.Text = ""
	b.AutoButtonColor = true
	b.BackgroundColor3 = Color3.fromHex("2a1f18")
	b.Size = if narrow then UDim2.fromOffset(158, 290) else UDim2.fromOffset(200, 250)
	b.LayoutOrder = order
	Ui.corner(b, 12)
	Ui.stroke(b, option.color or Ui.colors.panelEdge, 2)
	Ui.padding(b, 12)
	b.Parent = parent
	Ui.list(b, Enum.FillDirection.Vertical, 6)
	local name =
		Ui.text(b, option.name, 22, option.color or Ui.colors.text, { TextWrapped = true, Size = UDim2.new(1, 0, 0, 52), LayoutOrder = 1 })
	name.TextYAlignment = Enum.TextYAlignment.Top
	if option.tag then
		Ui.text(b, `{string.upper(option.rarity)} · {option.tag}`, 13, Ui.colors.muted, { LayoutOrder = 2 })
	elseif option.kind then
		local kind = if option.kind ~= "projectile" then string.upper(option.kind) else string.upper(option.pattern)
		Ui.text(b, `{kind} · {string.upper(option.element)}`, 13, Ui.colors.muted, { LayoutOrder = 2 })
	end
	local body = Ui.text(
		b,
		option.description,
		if narrow then 15 else 16,
		Ui.colors.text,
		{ TextWrapped = true, Size = UDim2.new(1, 0, 0, if narrow then 170 elseif option.held then 100 else 120), LayoutOrder = 3 }
	)
	body.Font = Ui.bodyFont
	body.TextYAlignment = Enum.TextYAlignment.Top
	-- In a raid: who has this book already, and whether it can still be taken.
	if option.held then
		Ui.text(
			b,
			`{option.held} {if string.find(option.held, ", ", 1, true) then "carry" else "carries"} it`,
			14,
			if option.full then Ui.colors.danger else Ui.colors.ward,
			{ LayoutOrder = 5, TextTruncate = Enum.TextTruncate.AtEnd }
		)
	end
	if option.full then
		b.AutoButtonColor = false
		b.BackgroundTransparency = 0.5
		body.TextColor3 = Ui.colors.muted
	end
	if option.damage then
		Ui.text(
			b,
			`{Format.number(option.damage, 1)} damage · every {Format.number(option.cooldown, 2)}s`,
			13,
			Ui.colors.muted,
			{ LayoutOrder = 4 }
		)
	end
	b.Activated:Connect(function()
		if option.full then
			return
		end
		Sounds.play("click")
		onPick()
	end)
	return b
end

local DEATH = Color3.fromHex("cdb6ef")

-- One of Death's offers: what you take, and the two ways to pay for it.
local function bargainCard(parent: Instance, option, order: number, onPay: (string) -> ())
	local f = Ui.frame(parent, { BackgroundColor3 = Color3.fromHex("1c1622"), Size = UDim2.fromOffset(260, 380), LayoutOrder = order })
	Ui.corner(f, 12)
	Ui.stroke(f, option.color or DEATH, 2)
	Ui.padding(f, 12)
	Ui.list(f, Enum.FillDirection.Vertical, 6)
	local name =
		Ui.text(f, option.name, 22, option.color or Ui.colors.text, { TextWrapped = true, Size = UDim2.new(1, 0, 0, 30), LayoutOrder = 1 })
	name.TextYAlignment = Enum.TextYAlignment.Top
	Ui.text(f, string.upper(option.tag or option.rarity or ""), 13, Ui.colors.muted, { LayoutOrder = 2 })
	local body = Ui.text(f, option.description, 15, Ui.colors.text, { TextWrapped = true, Size = UDim2.new(1, 0, 0, 74), LayoutOrder = 3 })
	body.Font = Ui.bodyFont
	body.TextYAlignment = Enum.TextYAlignment.Top
	for i, price in { { "curse", option.curse, "Pay with the curse" }, { "trial", option.trial, "Face the trial" } } do
		local line = Ui.text(f, price[2], 13, DEATH, { TextWrapped = true, Size = UDim2.new(1, 0, 0, 52), LayoutOrder = 2 + i * 2 })
		line.Font = Ui.bodyFont
		line.TextYAlignment = Enum.TextYAlignment.Top
		local pay = Ui.button(f, price[3], Color3.fromHex("3a2a3e"), { LayoutOrder = 3 + i * 2, Size = UDim2.new(1, 0, 0, 34) })
		pay.TextSize = 16
		pay.Activated:Connect(function()
			Sounds.play("curse")
			onPay(price[1])
		end)
	end
	return f
end

function Menus.offer(message)
	if message.kind == "close" then
		close()
		return
	end
	if message.kind == "bargain" then
		local _, panel = overlay(message.title or "Death's bargain")
		local intro = Ui.text(
			panel,
			"Take one thing. A curse lasts the rest of the climb; a trial holds the curse back, if you win it.",
			16,
			DEATH,
			{ TextXAlignment = Enum.TextXAlignment.Center, TextWrapped = true, Size = UDim2.new(1, 0, 0, 40), LayoutOrder = 2 }
		)
		intro.Font = Ui.bodyFont
		local row = Ui.frame(panel, { BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 380), LayoutOrder = 3 })
		Ui.list(row, Enum.FillDirection.Horizontal, 12, Enum.HorizontalAlignment.Center)
		for i, option in message.options do
			bargainCard(row, option, i, function(price)
				chooseEvent:FireServer({ kind = "bargain", key = message.key, index = i, price = price })
				close()
			end)
		end
		local leave = Ui.button(panel, "Walk away", Color3.fromHex("3a2a1e"), { LayoutOrder = 4 })
		leave.Activated:Connect(close)
		return
	end
	local _, panel = overlay(message.title or "Choose")
	local many = #message.options > 4
	local row = Ui.frame(panel, { BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, if many then 290 else 250), LayoutOrder = 2 })
	Ui.list(row, Enum.FillDirection.Horizontal, 12, Enum.HorizontalAlignment.Center)
	for i, option in message.options do
		card(row, option, i, function()
			chooseEvent:FireServer({ kind = message.kind, key = message.key, index = i })
			close()
		end, many)
	end
	-- The gate of a raid waits for every draft, so a draft is not put off.
	local draft = string.sub(tostring(message.key), 1, 6) == "draft:"
	if message.kind == "relic" and not draft then
		local later = Ui.button(panel, "Decide later", Color3.fromHex("3a2a1e"), { LayoutOrder = 3 })
		later.Activated:Connect(close)
	else
		local hint = Ui.text(
			panel,
			message.line
				or (
					if draft
						then "Everyone drafts their own. The gate opens when all are done."
						else "Every seed writes four books. Which one fits your hands?"
				),
			16,
			Ui.colors.muted,
			{ TextXAlignment = Enum.TextXAlignment.Center, LayoutOrder = 3 }
		)
		hint.Font = Ui.bodyFont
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
	Ui.corner(col, 8)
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
	Ui.corner(slab, 8)
	Ui.stroke(slab, member.color, 1.5)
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
	add.TextSize = 15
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
	local _, panel = overlay(title)
	staysOpen = message.left == true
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
	local subtitle = Ui.text(panel, sub, 18, Ui.colors.muted, { TextXAlignment = Enum.TextXAlignment.Center, LayoutOrder = 2 })
	subtitle.Font = Ui.bodyFont

	local body = Instance.new("ScrollingFrame")
	body.BackgroundTransparency = 1
	body.BorderSizePixel = 0
	body.Size = UDim2.new(1, 0, 0, 400)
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

	-- The party, with a way to keep in touch.
	local party = message.party or {}
	if #party > 1 then
		local row = Ui.frame(body, { BackgroundTransparency = 1, Size = UDim2.new(1, -8, 0, 0), AutomaticSize = Enum.AutomaticSize.Y })
		row.LayoutOrder = 2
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
			LayoutOrder = 3,
		})
		Ui.corner(goalCard, 8)
		Ui.stroke(goalCard, color, 2)
		Ui.padding(goalCard, 10)
		Ui.list(goalCard, Enum.FillDirection.Vertical, 2)
		Ui.text(goalCard, "NEXT GOAL", 13, Ui.colors.muted, { LayoutOrder = 1 })
		Ui.text(goalCard, goal.title, 20, color, { LayoutOrder = 2, TextWrapped = true, AutomaticSize = Enum.AutomaticSize.Y })
		wrapped(goalCard, goal.line, 16, Ui.colors.text, 3)
	end

	local buttons = Ui.frame(panel, { BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 48), LayoutOrder = 7 })
	Ui.list(buttons, Enum.FillDirection.Horizontal, 16, Enum.HorizontalAlignment.Center)
	local back = Ui.button(buttons, "Back to the Hearth", Color3.fromHex("3a2a1e"))
	local again = Ui.button(buttons, if raid then "Raid again" elseif quick then "Quick Climb again" else "Climb again", nil)
	if message.left then
		again:Destroy() -- the others are still in there
	end
	local auto = Ui.text(panel, "", 14, Ui.colors.muted, { TextXAlignment = Enum.TextXAlignment.Center, LayoutOrder = 8 })
	local deadline = os.clock() + (message.autoReturn or 60)
	task.spawn(function()
		while current and auto.Parent do
			auto.Text = `Back to the Hearth in {math.max(0, math.ceil(deadline - os.clock()))}s`
			task.wait(0.5)
		end
	end)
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
