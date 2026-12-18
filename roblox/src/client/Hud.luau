--!nonstrict
-- The play screen keeps out of the way: one small slab top left (hearts,
-- coins, sparks, kindle, spellbook, relics), a crosshair, the boss's bar only
-- while it fights, and short banners. In the Hearth it shows your level,
-- XP and Embers, and the queue pad's countdown.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Net = require(Shared.Net)
local Items = require(Shared.Items)
local Relics = require(Shared.Relics)

local Controls = require(script.Parent.Controls)
local CameraController = require(script.Parent.CameraController)
local Sounds = require(script.Parent.Sounds)
local Ui = require(script.Parent.Ui)

local Hud = {}

local player = Players.LocalPlayer
local runState = ReplicatedStorage:WaitForChild("RunState")

local gui: ScreenGui
local slab: Frame
local heartsRow: Frame
local coinsLabel: TextLabel
local sparksLabel: TextLabel
local kindleBar: Frame
local kindleFill: Frame
local bookLabel: TextLabel
local relicRow: Frame
local suppliesLabel: TextLabel
local cursesLabel: TextLabel
local trialLabel: TextLabel
local itemFrame: Frame
local itemName: TextLabel
local itemWait: TextLabel
local itemKey: TextLabel
local crosshair: Frame
local bossFrame: Frame
local bossName: TextLabel
local bossFill: Frame
local banner: Frame
local bannerTitle: TextLabel
local bannerLine: TextLabel
local toast: TextLabel
local vignette: Frame
local downed: Frame
local downedFill: Frame
local touchButtons: Frame
local lobbyPanel: Frame
local levelLabel: TextLabel
local titleLabel: TextLabel
local xpFill: Frame
local xpLabel: TextLabel
local embersLabel: TextLabel
local padPanel: Frame
local padLabel: TextLabel

local bannerQueue = {}
local bannerBusy = false

local function heart(parent: Instance, fill: number)
	local holder = Ui.frame(parent, { BackgroundTransparency = 1, Size = UDim2.fromOffset(26, 24) })
	local empty =
		Ui.text(holder, "♥", 26, Ui.colors.heartEmpty, { Size = UDim2.fromScale(1, 1), TextXAlignment = Enum.TextXAlignment.Center })
	empty.TextYAlignment = Enum.TextYAlignment.Center
	if fill > 0 then
		local clip = Ui.frame(holder, { BackgroundTransparency = 1, ClipsDescendants = true, Size = UDim2.new(fill, 0, 1, 0) })
		local full =
			Ui.text(clip, "♥", 26, Ui.colors.heart, { Size = UDim2.fromOffset(26, 24), TextXAlignment = Enum.TextXAlignment.Center })
		full.TextYAlignment = Enum.TextYAlignment.Center
	end
end

local function refreshHearts()
	for _, child in heartsRow:GetChildren() do
		if child:IsA("Frame") or child:IsA("TextLabel") then
			child:Destroy()
		end
	end
	local hp = player:GetAttribute("HP") or 0
	local max = player:GetAttribute("MaxHP") or 6
	for i = 1, math.ceil(max / 2) do
		local value = math.clamp(hp - (i - 1) * 2, 0, 2)
		heart(heartsRow, value / 2)
	end
	local shield = player:GetAttribute("Shield") or 0
	for _ = 1, shield do
		local s = Ui.text(heartsRow, "◆", 20, Color3.fromHex("ffe0a0"), { Size = UDim2.fromOffset(20, 24) })
		s.TextXAlignment = Enum.TextXAlignment.Center
	end
end

local function refreshRelics()
	for _, child in relicRow:GetChildren() do
		if child:IsA("TextLabel") then
			child:Destroy()
		end
	end
	local list = string.split(player:GetAttribute("Relics") or "", ",")
	for _, id in list do
		local relic = Relics.byId[id]
		if relic then
			local chip = Ui.text(relicRow, "●", 16, Relics.RARITY_COLOR[relic.rarity], { Size = UDim2.fromOffset(14, 16) })
			chip.TextXAlignment = Enum.TextXAlignment.Center
		end
	end
end

local function refreshRun()
	local inRun = player:GetAttribute("InRun") == true
	slab.Visible = inRun
	crosshair.Visible = inRun
	lobbyPanel.Visible = not inRun
	touchButtons.Visible = inRun and UserInputService.TouchEnabled
	if not inRun then
		return
	end
	refreshHearts()
	coinsLabel.Text = `● {player:GetAttribute("Coins") or 0}`
	local sparks = player:GetAttribute("Sparks") or 0
	sparksLabel.Text = string.rep("✦", sparks) .. string.rep("·", 3 - sparks)
	local kindle = player:GetAttribute("Kindle") or 0
	kindleFill.Size = UDim2.fromScale(kindle / 3, 1)
	kindleFill.BackgroundColor3 = if kindle >= 3 then Color3.fromHex("ffe27a") else Ui.colors.warm
	local book = player:GetAttribute("BookName") or ""
	bookLabel.Text = if book == "" then "Choose a spellbook" else book
	bookLabel.TextColor3 = player:GetAttribute("BookColor") or Ui.colors.text
	refreshRelics()
	local keys, bombs, wards = player:GetAttribute("Keys") or 0, player:GetAttribute("Bombs") or 0, player:GetAttribute("Wards") or 0
	suppliesLabel.Text = `⚷ {keys}   ● {bombs} bomb{if bombs == 1 then "" else "s"}{if wards > 0
		then `   ◇ {wards} ward{if wards == 1 then "" else "s"}`
		else ""}`
	local curses = player:GetAttribute("Curses") or ""
	cursesLabel.Text = curses
	cursesLabel.Visible = curses ~= ""
	local trial = player:GetAttribute("TrialLine") or ""
	trialLabel.Text = trial
	trialLabel.Visible = trial ~= ""
	local held = Items.activeById[player:GetAttribute("Active") or ""]
	itemFrame.Visible = held ~= nil
	if held then
		local wait = player:GetAttribute("ActiveWait") or 0
		itemName.Text = held.name
		itemName.TextColor3 = held.color
		itemWait.Text = if wait > 0 then `{wait}s` else "Ready"
		itemWait.TextColor3 = if wait > 0 then Ui.colors.muted else Ui.colors.gold
		itemKey.Text = if UserInputService.TouchEnabled then "ITEM" elseif UserInputService.GamepadEnabled then "RB" else "F"
	end
	local isDown = player:GetAttribute("Downed") == true
	downed.Visible = isDown
	downedFill.Size = UDim2.fromScale(player:GetAttribute("Rekindle") or 0, 1)
end

local function refreshLobby()
	local level = player:GetAttribute("Level") or 1
	levelLabel.Text = `Level {level}`
	titleLabel.Text = player:GetAttribute("Title") or "Captive Spark"
	local into = player:GetAttribute("LevelXP") or 0
	local need = player:GetAttribute("LevelNeed") or 100
	xpFill.Size = UDim2.fromScale(math.clamp(into / need, 0, 1), 1)
	xpLabel.Text = `{into} / {need} XP`
	embersLabel.Text = `Embers {player:GetAttribute("Embers") or 0}   ·   Climbs won {player:GetAttribute("Wins") or 0}`
	local pad = player:GetAttribute("Pad")
	padPanel.Visible = pad ~= nil and player:GetAttribute("InRun") ~= true
	if pad then
		local count = player:GetAttribute("PadCount") or 1
		local time = player:GetAttribute("PadTime")
		padLabel.Text = `Climb party {count}/4` .. (if time then `  ·  starts in {time}s` else "")
	end
end

local function refreshBoss()
	local name = runState:GetAttribute("BossName")
	local hp = runState:GetAttribute("BossHP") or 0
	local max = runState:GetAttribute("BossMaxHP") or 1
	bossFrame.Visible = name ~= nil and player:GetAttribute("InRun") == true
	if name then
		bossName.Text = name
		bossFill.Size = UDim2.fromScale(math.clamp(hp / max, 0, 1), 1)
	end
end

local function showNextBanner()
	if bannerBusy or #bannerQueue == 0 then
		return
	end
	bannerBusy = true
	local item = table.remove(bannerQueue, 1)
	bannerTitle.Text = item.title
	bannerTitle.TextColor3 = item.color or Ui.colors.gold
	bannerLine.Text = item.line or ""
	banner.Visible = true
	banner.GroupTransparency = 1
	TweenService:Create(banner, TweenInfo.new(0.25), { GroupTransparency = 0 }):Play()
	task.delay(if item.kind == "floor" then 3.6 else 2.6, function()
		local fade = TweenService:Create(banner, TweenInfo.new(0.4), { GroupTransparency = 1 })
		fade:Play()
		fade.Completed:Wait()
		banner.Visible = false
		bannerBusy = false
		showNextBanner()
	end)
end

function Hud.notify(item)
	if item.kind == "small" then
		toast.Text = item.title .. (if item.line ~= "" then `  ·  {item.line}` else "")
		toast.TextColor3 = item.color or Ui.colors.text
		toast.TextTransparency = 0
		toast.Visible = true
		task.delay(2, function()
			TweenService:Create(toast, TweenInfo.new(0.4), { TextTransparency = 1 }):Play()
		end)
		return
	end
	if item.kind == "relic" then
		Sounds.play("relic", 0.5, 1)
	end
	table.insert(bannerQueue, item)
	showNextBanner()
end

function Hud.flashHurt()
	vignette.BackgroundTransparency = 0.55
	TweenService:Create(vignette, TweenInfo.new(0.45), { BackgroundTransparency = 1 }):Play()
end

local function touchButton(parent: Instance, text: string, size: number, position: UDim2): TextButton
	local b = Instance.new("TextButton")
	b.Text = text
	b.Font = Ui.font
	b.TextSize = math.floor(size / 4)
	b.TextColor3 = Ui.colors.text
	b.BackgroundColor3 = Color3.fromHex("3a2418")
	b.BackgroundTransparency = 0.25
	b.Size = UDim2.fromOffset(size, size)
	b.Position = position
	b.AnchorPoint = Vector2.new(0.5, 0.5)
	b.AutoButtonColor = false
	Ui.corner(b, size)
	Ui.stroke(b, Ui.colors.warm, 2)
	b.Parent = parent
	return b
end

local function build()
	gui = Ui.screen("EmberkeepHud", 1)

	-- The slab, top left.
	slab = Ui.frame(gui, {
		Position = UDim2.fromOffset(16, 56),
		Size = UDim2.fromOffset(300, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		BackgroundTransparency = 0.2,
	})
	Ui.slab(slab)
	Ui.padding(slab, 10)
	Ui.list(slab, Enum.FillDirection.Vertical, 6)
	heartsRow = Ui.frame(slab, { BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 24), LayoutOrder = 1 })
	Ui.list(heartsRow, Enum.FillDirection.Horizontal, 2)
	local row = Ui.frame(slab, { BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 22), LayoutOrder = 2 })
	Ui.list(row, Enum.FillDirection.Horizontal, 14)
	coinsLabel = Ui.text(row, "● 0", 20, Ui.colors.gold, { Size = UDim2.fromOffset(70, 22) })
	sparksLabel = Ui.text(row, "···", 20, Color3.fromHex("fff3c4"), { Size = UDim2.fromOffset(60, 22) })
	local kindleHolder = Ui.frame(row, { BackgroundTransparency = 1, Size = UDim2.fromOffset(120, 22) })
	Ui.text(kindleHolder, "Kindle", 14, Ui.colors.muted, { Size = UDim2.fromOffset(50, 22) })
	kindleBar = Ui.frame(
		kindleHolder,
		{ Position = UDim2.fromOffset(52, 6), Size = UDim2.fromOffset(64, 10), BackgroundColor3 = Color3.fromHex("3a2a1e") }
	)
	Ui.corner(kindleBar, 5)
	kindleFill = Ui.frame(kindleBar, { Size = UDim2.fromScale(0, 1), BackgroundColor3 = Ui.colors.warm })
	Ui.corner(kindleFill, 5)
	bookLabel = Ui.text(slab, "", 18, Ui.colors.text, { LayoutOrder = 3, TextTruncate = Enum.TextTruncate.AtEnd })
	relicRow =
		Ui.frame(slab, { BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 16), LayoutOrder = 4, AutomaticSize = Enum.AutomaticSize.Y })
	suppliesLabel = Ui.text(slab, "", 16, Ui.colors.muted, { LayoutOrder = 5, Size = UDim2.new(1, 0, 0, 20) })
	cursesLabel = Ui.text(slab, "", 13, Color3.fromHex("cdb6ef"), {
		LayoutOrder = 7,
		TextWrapped = true,
		AutomaticSize = Enum.AutomaticSize.Y,
		Size = UDim2.new(1, 0, 0, 0),
		Visible = false,
	})
	cursesLabel.Font = Ui.bodyFont
	trialLabel = Ui.text(gui, "", 18, Color3.fromHex("cdb6ef"), {
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.new(0.5, 0, 0, 104),
		Size = UDim2.fromOffset(640, 24),
		TextXAlignment = Enum.TextXAlignment.Center,
		TextStrokeTransparency = 0.4,
		Visible = false,
	})
	itemFrame = Ui.frame(slab, { BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 22), LayoutOrder = 6, Visible = false })
	itemKey = Ui.text(itemFrame, "F", 14, Ui.colors.text, {
		Size = UDim2.fromOffset(40, 20),
		BackgroundTransparency = 0.3,
		BackgroundColor3 = Color3.fromHex("3a2418"),
		TextXAlignment = Enum.TextXAlignment.Center,
	})
	Ui.corner(itemKey, 4)
	itemName = Ui.text(itemFrame, "", 17, Ui.colors.text, {
		Position = UDim2.fromOffset(46, 0),
		Size = UDim2.new(1, -110, 1, 0),
		TextTruncate = Enum.TextTruncate.AtEnd,
	})
	itemWait = Ui.text(itemFrame, "", 15, Ui.colors.gold, {
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.fromScale(1, 0),
		Size = UDim2.fromOffset(60, 22),
		TextXAlignment = Enum.TextXAlignment.Right,
	})
	local grid = Instance.new("UIGridLayout")
	grid.CellSize = UDim2.fromOffset(14, 16)
	grid.CellPadding = UDim2.fromOffset(2, 2)
	grid.Parent = relicRow

	-- Crosshair.
	crosshair = Ui.frame(gui, {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromOffset(8, 8),
		BackgroundColor3 = Color3.fromHex("fff3d8"),
		BackgroundTransparency = 0.15,
	})
	Ui.corner(crosshair, 4)
	Ui.stroke(crosshair, Color3.fromHex("1a1210"), 1.5)

	-- Boss bar.
	bossFrame = Ui.frame(gui, {
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.new(0.5, 0, 0, 52),
		Size = UDim2.fromOffset(520, 46),
		BackgroundTransparency = 1,
		Visible = false,
	})
	bossName = Ui.text(bossFrame, "", 22, Color3.fromHex("ffb38a"), { TextXAlignment = Enum.TextXAlignment.Center })
	local bossBar = Ui.frame(
		bossFrame,
		{ Position = UDim2.fromOffset(0, 26), Size = UDim2.new(1, 0, 0, 14), BackgroundColor3 = Color3.fromHex("2a1a14") }
	)
	Ui.corner(bossBar, 7)
	Ui.stroke(bossBar, Color3.fromHex("6b3f22"), 2)
	bossFill = Ui.frame(bossBar, { Size = UDim2.fromScale(1, 1), BackgroundColor3 = Color3.fromHex("e8784a") })
	Ui.corner(bossFill, 7)

	-- Banner.
	local group = Instance.new("CanvasGroup")
	group.AnchorPoint = Vector2.new(0.5, 0)
	group.Position = UDim2.new(0.5, 0, 0.16, 0)
	group.Size = UDim2.fromOffset(640, 90)
	group.BackgroundTransparency = 1
	group.Visible = false
	group.Parent = gui
	banner = group :: any
	bannerTitle = Ui.text(
		group,
		"",
		40,
		Ui.colors.gold,
		{ TextXAlignment = Enum.TextXAlignment.Center, TextStrokeTransparency = 0.5, Size = UDim2.new(1, 0, 0, 46) }
	)
	bannerTitle.Font = Enum.Font.Fantasy
	bannerLine = Ui.text(group, "", 20, Ui.colors.text, {
		TextXAlignment = Enum.TextXAlignment.Center,
		TextStrokeTransparency = 0.5,
		Position = UDim2.fromOffset(0, 50),
		Size = UDim2.new(1, 0, 0, 26),
	})
	bannerLine.Font = Ui.bodyFont

	toast = Ui.text(gui, "", 20, Ui.colors.text, {
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.new(0.5, 0, 1, -120),
		Size = UDim2.fromOffset(600, 26),
		TextXAlignment = Enum.TextXAlignment.Center,
		TextStrokeTransparency = 0.4,
		Visible = false,
	})

	vignette =
		Ui.frame(gui, { Size = UDim2.fromScale(1, 1), BackgroundColor3 = Color3.fromHex("8a1a12"), BackgroundTransparency = 1, ZIndex = 0 })
	vignette.Active = false

	-- Downed.
	downed = Ui.frame(gui, {
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.new(0.5, 0, 0.62, 0),
		Size = UDim2.fromOffset(460, 70),
		BackgroundTransparency = 0.25,
		Visible = false,
	})
	Ui.slab(downed, Ui.colors.danger)
	Ui.padding(downed, 10)
	Ui.text(
		downed,
		"Your light is out. A teammate standing beside you rekindles it.",
		16,
		Ui.colors.text,
		{ TextWrapped = true, Size = UDim2.new(1, 0, 0, 36), TextXAlignment = Enum.TextXAlignment.Center }
	)
	local downBar =
		Ui.frame(downed, { Position = UDim2.fromOffset(0, 40), Size = UDim2.new(1, 0, 0, 10), BackgroundColor3 = Color3.fromHex("3a2a1e") })
	Ui.corner(downBar, 5)
	downedFill = Ui.frame(downBar, { Size = UDim2.fromScale(0, 1), BackgroundColor3 = Ui.colors.gold })
	Ui.corner(downedFill, 5)

	-- Touch buttons.
	touchButtons = Ui.frame(gui, { Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, Visible = false })
	local fire = touchButton(touchButtons, "FIRE", 110, UDim2.new(1, -110, 1, -150))
	local dash = touchButton(touchButtons, "DASH", 76, UDim2.new(1, -230, 1, -90))
	local view = touchButton(touchButtons, "VIEW", 56, UDim2.new(1, -60, 0, 140))
	local item = touchButton(touchButtons, "ITEM", 64, UDim2.new(1, -60, 1, -260))
	local bomb = touchButton(touchButtons, "BOMB", 56, UDim2.new(1, -150, 1, -250))
	item.Activated:Connect(Controls.useItem)
	bomb.Activated:Connect(Controls.bomb)
	fire.InputBegan:Connect(function(input)
		if input.UserInputType == Enum.UserInputType.Touch then
			Controls.setFiring(true, true)
		end
	end)
	fire.InputEnded:Connect(function(input)
		if input.UserInputType == Enum.UserInputType.Touch then
			Controls.setFiring(false)
		end
	end)
	dash.Activated:Connect(Controls.dash)
	view.Activated:Connect(CameraController.toggleView)

	-- The Hearth: your level and Embers.
	lobbyPanel = Ui.frame(gui, {
		Position = UDim2.fromOffset(16, 56),
		Size = UDim2.fromOffset(300, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		BackgroundTransparency = 0.2,
	})
	Ui.slab(lobbyPanel)
	Ui.padding(lobbyPanel, 12)
	Ui.list(lobbyPanel, Enum.FillDirection.Vertical, 4)
	titleLabel = Ui.text(lobbyPanel, "Captive Spark", 16, Ui.colors.muted, { LayoutOrder = 1 })
	levelLabel = Ui.text(lobbyPanel, "Level 1", 28, Ui.colors.gold, { LayoutOrder = 2 })
	local xpBar = Ui.frame(lobbyPanel, { Size = UDim2.new(1, 0, 0, 12), BackgroundColor3 = Color3.fromHex("3a2a1e"), LayoutOrder = 3 })
	Ui.corner(xpBar, 6)
	xpFill = Ui.frame(xpBar, { Size = UDim2.fromScale(0, 1), BackgroundColor3 = Ui.colors.warm })
	Ui.corner(xpFill, 6)
	xpLabel = Ui.text(lobbyPanel, "", 14, Ui.colors.muted, { LayoutOrder = 4 })
	embersLabel = Ui.text(lobbyPanel, "", 16, Ui.colors.text, { LayoutOrder = 5 })
	Ui.text(
		lobbyPanel,
		"Step on a glowing pad to climb, alone or with up to three friends.",
		14,
		Ui.colors.muted,
		{ LayoutOrder = 6, TextWrapped = true, Size = UDim2.new(1, 0, 0, 36) }
	).Font =
		Ui.bodyFont

	padPanel = Ui.frame(gui, {
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.new(0.5, 0, 1, -40),
		Size = UDim2.fromOffset(420, 100),
		BackgroundTransparency = 0.15,
		Visible = false,
	})
	Ui.slab(padPanel, Ui.colors.warm)
	Ui.padding(padPanel, 10)
	padLabel = Ui.text(padPanel, "", 22, Ui.colors.gold, { TextXAlignment = Enum.TextXAlignment.Center })
	local go = Ui.button(padPanel, "Climb now", nil, { AnchorPoint = Vector2.new(0.5, 1), Position = UDim2.new(0.5, 0, 1, 0) })
	go.Activated:Connect(function()
		Sounds.play("click", 0.5, 1)
		Net.event("Lobby"):FireServer("start")
	end)
end

function Hud.start()
	build()
	Net.event("Notify").OnClientEvent:Connect(Hud.notify)
	for _, name in
		{
			"InRun",
			"HP",
			"MaxHP",
			"Coins",
			"Kindle",
			"Sparks",
			"Downed",
			"Rekindle",
			"Shield",
			"Relics",
			"BookName",
			"BookColor",
			"Keys",
			"Bombs",
			"Wards",
			"Active",
			"ActiveWait",
			"Curses",
			"TrialLine",
		}
	do
		player:GetAttributeChangedSignal(name):Connect(refreshRun)
	end
	for _, name in { "Level", "LevelXP", "LevelNeed", "Embers", "Title", "Wins", "Pad", "PadCount", "PadTime", "InRun" } do
		player:GetAttributeChangedSignal(name):Connect(refreshLobby)
	end
	for _, name in { "BossName", "BossHP", "BossMaxHP" } do
		runState:GetAttributeChangedSignal(name):Connect(refreshBoss)
	end
	local lastCoins = player:GetAttribute("Coins") or 0
	player:GetAttributeChangedSignal("Coins"):Connect(function()
		local coins = player:GetAttribute("Coins") or 0
		if coins > lastCoins then
			Sounds.play("coin", 0.35, 1.2)
		end
		lastCoins = coins
	end)
	refreshRun()
	refreshLobby()
	refreshBoss()
	RunService.Heartbeat:Connect(function()
		crosshair.Visible = player:GetAttribute("InRun") == true
	end)
end

return Hud
