--!nonstrict
-- Choices that pause your hands but not the game: picking a spellbook at
-- the start, a relic at a reliquary, Death's bargain at a dark altar, and
-- the results screen at the end.

local Players = game:GetService("Players")

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Format = require(Shared.Format)
local Net = require(Shared.Net)

local Sounds = require(script.Parent.Sounds)
local Ui = require(script.Parent.Ui)

local Menus = {}

local player = Players.LocalPlayer
local chooseEvent = Net.event("Choose")

local gui: ScreenGui
local current: Frame? = nil

function Menus.isOpen(): boolean
	return current ~= nil
end

local function close()
	if current then
		current:Destroy()
		current = nil
	end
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
	limit.MaxSize = Vector2.new(math.huge, 620)
	limit.Parent = panel
	local scale = Instance.new("UIScale")
	scale.Parent = panel
	local function fit()
		local view = workspace.CurrentCamera.ViewportSize
		scale.Scale = math.min(1, view.X / 920, view.Y / 640)
	end
	fit()
	workspace.CurrentCamera:GetPropertyChangedSignal("ViewportSize"):Connect(fit)
	Ui.corner(panel, 16)
	Ui.stroke(panel, Ui.colors.warm, 2)
	Ui.padding(panel, 18)
	Ui.list(panel, Enum.FillDirection.Vertical, 12, Enum.HorizontalAlignment.Center)
	local heading = Ui.text(panel, title, 34, Ui.colors.gold, { TextXAlignment = Enum.TextXAlignment.Center, LayoutOrder = 1 })
	heading.Font = Enum.Font.Fantasy
	current = shade
	return shade, panel
end

local function card(parent: Instance, option, order: number, onPick: () -> ())
	local b = Instance.new("TextButton")
	b.Text = ""
	b.AutoButtonColor = true
	b.BackgroundColor3 = Color3.fromHex("2a1f18")
	b.Size = UDim2.fromOffset(200, 250)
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
	local body = Ui.text(b, option.description, 16, Ui.colors.text, { TextWrapped = true, Size = UDim2.new(1, 0, 0, 120), LayoutOrder = 3 })
	body.Font = Ui.bodyFont
	body.TextYAlignment = Enum.TextYAlignment.Top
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
		Sounds.play("click", 0.5, 1)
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
			Sounds.play("click", 0.5, 0.8)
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
	local row = Ui.frame(panel, { BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 250), LayoutOrder = 2 })
	Ui.list(row, Enum.FillDirection.Horizontal, 12, Enum.HorizontalAlignment.Center)
	for i, option in message.options do
		card(row, option, i, function()
			chooseEvent:FireServer({ kind = message.kind, key = message.key, index = i })
			close()
		end)
	end
	if message.kind == "relic" then
		local later = Ui.button(panel, "Decide later", Color3.fromHex("3a2a1e"), { LayoutOrder = 3 })
		later.Activated:Connect(close)
	else
		local hint = Ui.text(
			panel,
			"Every seed writes four books. Which one fits your hands?",
			16,
			Ui.colors.muted,
			{ TextXAlignment = Enum.TextXAlignment.Center, LayoutOrder = 3 }
		)
		hint.Font = Ui.bodyFont
	end
end

function Menus.results(message)
	local title = if message.won then "You reached the light" else "Your light went out"
	local _, panel = overlay(title)
	if message.won then
		Sounds.play("victory", 0.6, 1)
	end
	local minutes = math.floor(message.seconds / 60)
	local seconds = message.seconds % 60
	local sub = `{message.floor} · {minutes}:{string.format("%02d", seconds)}`
	if not message.won and message.cause then
		sub ..= ` · felled by {message.cause}`
	end
	local subtitle = Ui.text(panel, sub, 18, Ui.colors.muted, { TextXAlignment = Enum.TextXAlignment.Center, LayoutOrder = 2 })
	subtitle.Font = Ui.bodyFont
	local list = Ui.frame(
		panel,
		{ BackgroundTransparency = 1, Size = UDim2.fromOffset(460, 0), AutomaticSize = Enum.AutomaticSize.Y, LayoutOrder = 3 }
	)
	Ui.list(list, Enum.FillDirection.Vertical, 4)
	for i, line in message.lines do
		local row = Ui.frame(list, { BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 22), LayoutOrder = i })
		local label = Ui.text(row, line.label, 18, Ui.colors.text, { Size = UDim2.new(0.75, 0, 1, 0) })
		label.Font = Ui.bodyFont
		Ui.text(
			row,
			`+{line.xp} XP`,
			18,
			Ui.colors.gold,
			{ Size = UDim2.new(0.25, 0, 1, 0), Position = UDim2.fromScale(0.75, 0), TextXAlignment = Enum.TextXAlignment.Right }
		)
	end
	Ui.text(
		panel,
		`+{message.xp} XP   ·   +{message.embers} Embers`,
		26,
		Ui.colors.gold,
		{ TextXAlignment = Enum.TextXAlignment.Center, LayoutOrder = 4 }
	)
	if message.levelAfter > message.levelBefore then
		Ui.text(
			panel,
			`Level up! You are level {message.levelAfter}`,
			24,
			Color3.fromHex("ffe27a"),
			{ TextXAlignment = Enum.TextXAlignment.Center, LayoutOrder = 5 }
		)
	end
	local extras = {}
	for _, line in message.unlocks do
		table.insert(extras, line)
	end
	if #message.discoveries > 0 then
		table.insert(extras, `New in your index: {table.concat(message.discoveries, ", ")}`)
	end
	if #extras > 0 then
		local text = Ui.text(panel, table.concat(extras, "\n"), 16, Ui.colors.text, {
			TextXAlignment = Enum.TextXAlignment.Center,
			TextWrapped = true,
			AutomaticSize = Enum.AutomaticSize.Y,
			Size = UDim2.fromOffset(600, 20),
			LayoutOrder = 6,
		})
		text.Font = Ui.bodyFont
	end
	local buttons = Ui.frame(panel, { BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 48), LayoutOrder = 7 })
	Ui.list(buttons, Enum.FillDirection.Horizontal, 16, Enum.HorizontalAlignment.Center)
	local back = Ui.button(buttons, "Back to the Hearth", Color3.fromHex("3a2a1e"))
	local again = Ui.button(buttons, "Climb again", nil)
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
		if player:GetAttribute("InRun") ~= true then
			close()
		end
	end)
end

return Menus
