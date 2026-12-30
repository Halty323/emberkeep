--!nonstrict
-- The play screen, after the original's scripts/ui.gd. It is laid out on a
-- 1280 x 720 canvas in three groups that scale with the screen (Ui.fit), so a
-- phone gets the same small HUD the original shows there:
--   left:   one small slab (hearts, kindle, coins, keys, bombs, wards,
--           spellbook, held item) with relics and curses beneath it;
--   middle: the boss's plate while it fights, banners, the room's state;
--   right:  on touch, the action rings where the original puts them
--           (CAST, JUMP, DASH, ITEM, BOMB) and a small VIEW toggle.
-- In the Hearth it shows your level, XP and Embers, and the queue pad.

local GuiService = game:GetService("GuiService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Deeds = require(Shared.Deeds)
local Folk = require(Shared.Folk)
local Net = require(Shared.Net)
local Items = require(Shared.Items)
local Relics = require(Shared.Relics)
local Progression = require(Shared.Progression)

local Callouts = require(script.Parent.Callouts)
local Controls = require(script.Parent.Controls)
local CameraController = require(script.Parent.CameraController)
local Motion = require(script.Parent.Motion)
local Sounds = require(script.Parent.Sounds)
local Ui = require(script.Parent.Ui)

local Hud = {}

local player = Players.LocalPlayer
local runState = ReplicatedStorage:WaitForChild("RunState")
local C = Ui.colors

local MAX_HEARTS = 7
local RELICS_SHOWN = 12

local gui: ScreenGui
local leftGroup: Frame
local hearts = {}
local moreHearts: TextLabel
local flames = {}
local sparkDots = {}
local coinsLabel: TextLabel
local keysLabel: TextLabel
local bombsLabel: TextLabel
local wardsLabel: TextLabel
local guardLabel: TextLabel
local bookLabel: TextLabel
local itemDiamond: Frame
local itemName: TextLabel
local itemWait: TextLabel
local relicRow: Frame
local cursesLabel: TextLabel
local pinRows: Frame
local trialLabel: TextLabel
local crosshair: Frame
local chargeLights: { Frame } = {}
type Plate = { frame: Frame, name: TextLabel, fill: Frame, trail: Frame }
local bossPlates: { Plate } = {} -- two, for a raid's pair of wardens
local banner: CanvasGroup
local bannerTitle: TextLabel
local bannerLine: TextLabel
local bannerRule: Frame
local toast: TextLabel
local roomLabel: TextLabel
local vignette: Frame
local downed: Frame
local downedFill: Frame
local watchLabel: TextButton
local touchGroup: Frame
local rings = {}
local lobbyPanel: Frame
local levelLabel: TextLabel
local titleLabel: TextLabel
local xpFill: Frame
local xpLabel: TextLabel
local embersLabel: TextLabel
local padPanel: Frame
local padLabel: TextLabel
local hidJump = false

local bannerQueue = {}
local bannerBusy = false

local function topInset(): number
	local inset = GuiService:GetGuiInset()
	return math.max(inset.Y, 36)
end

local function label(parent: Instance, text: string, size: number, color: Color3, at: Vector2, props): TextLabel
	local t = Ui.text(parent, text, size, color, {
		AnchorPoint = Vector2.new(0, 0.5),
		Position = UDim2.fromOffset(at.X, at.Y),
		Size = UDim2.fromOffset(120, size + 4),
	})
	if props then
		for k, v in props do
			t[k] = v
		end
	end
	return t
end

-- Resource icons, drawn the way the original draws them.
local function keyIcon(parent: Instance, at: Vector2)
	local tint = Color3.fromHex("e3c27a")
	local bow = Ui.circle(parent, at + Vector2.new(-4, 0), 4.5, tint, { BackgroundTransparency = 1 })
	Ui.stroke(bow, tint, 2.2)
	Ui.frame(parent, {
		AnchorPoint = Vector2.new(0, 0.5),
		Position = UDim2.fromOffset(at.X, at.Y),
		Size = UDim2.fromOffset(9, 2.4),
		BackgroundColor3 = tint,
	})
	Ui.frame(parent, { Position = UDim2.fromOffset(at.X + 6, at.Y), Size = UDim2.fromOffset(2.2, 4), BackgroundColor3 = tint })
end

local function bombIcon(parent: Instance, at: Vector2)
	Ui.circle(parent, at + Vector2.new(0, 2), 7, C.shadow)
	Ui.circle(parent, at + Vector2.new(0, 1), 6.5, Color3.fromHex("8f9497"))
	Ui.frame(parent, {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromOffset(at.X + 4.5, at.Y - 7),
		Size = UDim2.fromOffset(1.6, 5),
		Rotation = 35,
		BackgroundColor3 = Color3.fromHex("c9b183"),
	})
	Ui.circle(parent, at + Vector2.new(6.5, -9.5), 1.8, Color3.fromHex("ffd38a"))
end

local function wardIcon(parent: Instance, at: Vector2)
	Ui.diamond(parent, at, 7, Color3.fromHex("a3dacf"))
	Ui.frame(parent, {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromOffset(at.X, at.Y),
		Size = UDim2.fromOffset(1.2, 9),
		BackgroundColor3 = Color3.fromHex("e9f5ef"),
	})
end

local function coinIcon(parent: Instance, at: Vector2)
	Ui.circle(parent, at + Vector2.new(1, 2), 7, Color3.fromHex("302f23"))
	Ui.circle(parent, at, 6, Color3.fromHex("ceab68"))
	Ui.frame(parent, {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromOffset(at.X, at.Y),
		Size = UDim2.fromOffset(1.4, 6),
		BackgroundColor3 = Color3.fromHex("f7dfa5"),
	})
end

local function refreshHearts()
	local hp = player:GetAttribute("HP") or 0
	local max = player:GetAttribute("MaxHP") or 6
	local count = math.ceil(max / 2)
	for i, h in hearts do
		local shown = i <= math.min(count, MAX_HEARTS)
		h.shadow.Visible = shown
		h.base.Visible = shown
		local fill = math.clamp((hp - (i - 1) * 2) / 2, 0, 1)
		h.fill.Visible = shown and fill > 0
		local r = if fill < 1 then 10 * 0.58 else 10
		local size = UDim2.fromOffset(r * 1.414, r * 1.414)
		-- A heart that changed beats once.
		if h.last ~= nil and h.last ~= fill then
			Motion.beat(h.fill, size, if fill > h.last then 1.7 else 0.4)
		elseif h.last == nil then
			h.fill.Size = size
		end
		h.last = fill
	end
	moreHearts.Visible = count > MAX_HEARTS
	moreHearts.Text = `+{count - MAX_HEARTS}`
end

local function refreshRelics()
	for _, child in relicRow:GetChildren() do
		child:Destroy()
	end
	local cracked = `,{player:GetAttribute("Cracked") or ""},`
	local tuned = `,{player:GetAttribute("Tuned") or ""},`
	local list = {}
	for _, id in string.split(player:GetAttribute("Relics") or "", ",") do
		if Relics.byId[id] then
			table.insert(list, Relics.byId[id])
		end
	end
	for i, relic in list do
		if i > RELICS_SHOWN then
			label(relicRow, `+{#list - RELICS_SHOWN}`, 14, C.gold, Vector2.new(4 + RELICS_SHOWN * 17, 8))
			break
		end
		local broken = string.find(cracked, `,{relic.id},`, 1, true) ~= nil
		Ui.diamond(
			relicRow,
			Vector2.new(12 + (i - 1) * 17, 8),
			if relic.rarity == "great" then 7.5 else 6,
			Relics.RARITY_COLOR[relic.rarity],
			{ Name = "Relic", BackgroundTransparency = if broken then 0.75 else 0 }
		)
		if string.find(tuned, `,{relic.id},`, 1, true) then
			-- The Tinker's mark: a bright heart in it.
			Ui.diamond(relicRow, Vector2.new(12 + (i - 1) * 17, 8), 2.6, C.shadow, { Name = "Tuned" })
			Ui.diamond(relicRow, Vector2.new(12 + (i - 1) * 17, 8), 1.7, Color3.new(1, 1, 1), { Name = "Tuned" })
		end
	end
end

local function refreshItem()
	local held = Items.activeById[player:GetAttribute("Active") or ""]
	itemDiamond.Visible = held ~= nil
	itemWait.Visible = held ~= nil
	if not held then
		itemName.Text = "No item in hand"
		itemName.TextColor3 = C.muted
		itemName.Position = UDim2.fromOffset(14, 97)
		return
	end
	local wait = player:GetAttribute("ActiveWait") or 0
	itemDiamond.BackgroundColor3 = held.color
	itemName.Text = held.name
	itemName.TextColor3 = C.text
	itemName.Position = UDim2.fromOffset(32, 97)
	local key = if UserInputService.TouchEnabled then "" elseif UserInputService.GamepadEnabled then " · RB" else " · F"
	itemWait.Text = if wait > 0 then `{wait}s` else `ready{key}`
	itemWait.TextColor3 = if wait > 0 then C.muted else C.gold
end

-- "id:progress" for each deed this player pinned (server Run/Memory).
local shownPins = nil
local function refreshPins()
	local feat = player:GetAttribute("Feat") or "" -- what the Fortune Teller foretold
	local pins = feat .. "#" .. (player:GetAttribute("Pins") or "")
	pinRows.Position = UDim2.fromOffset(6, if cursesLabel.Visible then 166 else 148)
	if pins == shownPins then
		return
	end
	shownPins = pins
	for _, child in pinRows:GetChildren() do
		if child:IsA("GuiObject") then
			child:Destroy()
		end
	end
	local order = 0
	local function add(text: string, n: string, need: number, color: Color3)
		order += 1
		local row = Ui.frame(pinRows, { BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 18), LayoutOrder = order })
		Ui.diamond(row, Vector2.new(6, 9), 4.5, color)
		local counts = need > 1
		Ui.text(row, text, 11, C.text, {
			Position = UDim2.fromOffset(17, 0),
			Size = UDim2.new(1, if counts then -72 else -17, 1, 0),
			TextTruncate = Enum.TextTruncate.AtEnd,
			Font = Ui.bodyFont,
		})
		if counts then
			Ui.text(row, `{n}/{need}`, 11, C.gold, {
				AnchorPoint = Vector2.new(1, 0),
				Position = UDim2.fromScale(1, 0),
				Size = UDim2.new(0, 52, 1, 0),
				TextXAlignment = Enum.TextXAlignment.Right,
			})
		end
	end
	local text, done, need = string.match(feat, "^(.*)|(%d+)|(%d+)$")
	if text then
		add(text, done, tonumber(need), Folk.byId.teller.color)
	end
	for id, n in string.gmatch(string.match(pins, "#(.*)$") or "", "([%w_]+):(%d+)") do
		local deed = Deeds.byId[id]
		if deed then
			add(deed.text, n, deed.need, Deeds.COLORS[deed.opens])
		end
	end
end

-- Five lights under the crosshair while a Charged Wick gathers.
local function refreshCharge()
	local n = player:GetAttribute("Charge")
	for i, light in chargeLights do
		light.Visible = n ~= nil
		light.BackgroundTransparency = if n and i <= n then 0 else 0.7
	end
end

local function refreshRun()
	local inRun = player:GetAttribute("InRun") == true
	leftGroup.Visible = inRun
	crosshair.Visible = inRun
	lobbyPanel.Visible = not inRun
	touchGroup.Visible = inRun and UserInputService.TouchEnabled
	if not inRun then
		return
	end
	refreshHearts()
	coinsLabel.Text = string.format("%02d", player:GetAttribute("Coins") or 0)
	local sparks = player:GetAttribute("Sparks") or 0
	for i, dot in sparkDots do
		dot.Visible = i <= sparks
	end
	local kindle = player:GetAttribute("Kindle") or 0
	for i, flame in flames do
		local lit = i <= kindle
		flame.BackgroundTransparency = if lit then 0 else 1
		flame.BackgroundColor3 = if kindle >= 3 then Color3.fromHex("ffe08a") else C.warm
		flame.UIStroke.Transparency = if lit then 1 else 0.5
	end
	local keys, bombs, wards = player:GetAttribute("Keys") or 0, player:GetAttribute("Bombs") or 0, player:GetAttribute("Wards") or 0
	keysLabel.Text = tostring(keys)
	keysLabel.TextColor3 = if keys > 0 then C.text else C.muted
	bombsLabel.Text = tostring(bombs)
	bombsLabel.TextColor3 = if bombs > 0 then C.text else C.muted
	wardsLabel.Text = tostring(wards)
	wardsLabel.TextColor3 = if wards > 0 then C.ward else C.muted
	local shield = player:GetAttribute("Shield") or 0
	guardLabel.Visible = shield > 0
	guardLabel.Text = `{shield} guard`
	local book = player:GetAttribute("BookName") or ""
	local second = player:GetAttribute("SecondBook")
	bookLabel.Text = if book == "" then "Choose a spellbook" elseif second then `{book} & {second}` else book
	bookLabel.TextColor3 = if book == "" then C.muted else (player:GetAttribute("BookColor") or C.text)
	refreshCharge()
	refreshRelics()
	refreshItem()
	local curses = player:GetAttribute("Curses") or ""
	cursesLabel.Text = if curses == "" then "" else "CURSED · " .. string.upper(curses)
	cursesLabel.Visible = curses ~= ""
	refreshPins()
	local trial = player:GetAttribute("TrialLine") or ""
	trialLabel.Text = trial
	trialLabel.Visible = trial ~= ""
	downed.Visible = player:GetAttribute("Downed") == true
	Motion.fill(downedFill, player:GetAttribute("Rekindle") or 0, 0.15)
end

local roomColor = C.muted
local function refreshRoom()
	local left = runState:GetAttribute("Remaining")
	local task_ = runState:GetAttribute("Task") -- what this fight asks for (Shared/Fights)
	roomLabel.TextColor3 = if task_ then C.gold else roomColor
	if task_ then
		roomLabel.Text = task_
	elseif left and left > 0 then
		roomLabel.Text = if left == 1 then "1 little trouble remains" else `{left} little troubles remain`
	else
		roomLabel.Text = "Doorways are open · keep exploring"
	end
end

local function refreshLobby()
	local level = player:GetAttribute("Level") or 1
	levelLabel.Text = Progression.levelText(level)
	titleLabel.Text = player:GetAttribute("Title") or "Captive Spark"
	local into = player:GetAttribute("LevelXP") or 0
	local need = player:GetAttribute("LevelNeed") or 100
	Motion.fill(xpFill, into / need, 0.6)
	xpLabel.Text = `{into} / {need} XP`
	local glimmers = player:GetAttribute("Glimmers") or 0
	embersLabel.Text = `Embers {player:GetAttribute("Embers") or 0}`
		.. (if glimmers > 0 then `   ·   Glimmers {glimmers}` else "")
		.. `   ·   Won {player:GetAttribute("Wins") or 0}`
	local pad = player:GetAttribute("Pad")
	padPanel.Visible = pad ~= nil and player:GetAttribute("InRun") ~= true
	-- Above the menu bar, which is 86 tall on the canvas and at least 0.75 of it.
	padPanel.Position = UDim2.new(0.5, 0, 1, -math.floor(16 + 92 * math.max(0.75, Ui.scale())))
	if pad then
		local count = player:GetAttribute("PadCount") or 1
		local time = player:GetAttribute("PadTime")
		padLabel.Text = `Climb party {count}/4` .. (if time then `  ·  starts in {time}s` else "")
	end
end

local function refreshBoss()
	local pair = runState:GetAttribute("Boss2Name") ~= nil
	for i, plate in bossPlates do
		local key = if i == 1 then "Boss" else "Boss2"
		local name = runState:GetAttribute(key .. "Name")
		local hp = runState:GetAttribute(key .. "HP") or 0
		local max = runState:GetAttribute(key .. "MaxHP") or 1
		plate.frame.Visible = name ~= nil and player:GetAttribute("InRun") == true
		-- Side by side when there are two.
		plate.frame.AnchorPoint = Vector2.new(if not pair then 0.5 elseif i == 1 then 1.03 else -0.03, 0)
		if name then
			plate.name.Text = name
			Motion.fill(plate.fill, hp / max, 0.2)
			Motion.fill(plate.trail, hp / max, 0.9)
		end
	end
end

local function showNextBanner()
	if bannerBusy or #bannerQueue == 0 then
		return
	end
	bannerBusy = true
	local item = table.remove(bannerQueue, 1)
	bannerTitle.Text = item.title
	bannerTitle.TextColor3 = item.color or C.gold
	bannerLine.Text = item.line or ""
	banner.Visible = true
	banner.GroupTransparency = 1
	TweenService:Create(banner, TweenInfo.new(0.25), { GroupTransparency = 0 }):Play()
	-- The rule under the title grows from its middle. A floor's name is
	-- spelled out letter by letter, as the original's is.
	bannerRule.Size = UDim2.fromOffset(0, 1)
	TweenService
		:Create(bannerRule, TweenInfo.new(0.9, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), { Size = UDim2.fromOffset(300, 1) })
		:Play()
	bannerTitle.MaxVisibleGraphemes = -1
	if item.kind == "floor" then
		local letters = utf8.len(item.title) or #item.title
		bannerTitle.MaxVisibleGraphemes = 0
		TweenService:Create(bannerTitle, TweenInfo.new(0.055 * letters, Enum.EasingStyle.Linear), { MaxVisibleGraphemes = letters }):Play()
	end
	task.delay(if item.kind == "floor" then 3.6 else 2.6, function()
		local fade = TweenService:Create(banner, TweenInfo.new(0.4), { GroupTransparency = 1 })
		fade:Play()
		fade.Completed:Wait()
		banner.Visible = false
		bannerBusy = false
		showNextBanner()
	end)
end

-- While something covers the HUD (the title screen), its news waits.
local onHold: { any }? = nil
function Hud.hold(on: boolean)
	if on then
		onHold = onHold or {}
	elseif onHold then
		local waiting = onHold
		onHold = nil
		for _, item in waiting do
			Hud.notify(item)
		end
	end
end

function Hud.notify(item)
	if item.kind == "say" then
		return -- someone's words, over their own head (People)
	end
	if onHold then
		table.insert(onHold, item)
		return
	end
	-- Good news says how it sounds; a plain banner in the Hearth gets a soft
	-- bell, and one in the tower none, since the tower makes its own noises.
	if item.sound then
		Sounds.play(item.sound)
	elseif item.kind == "relic" or item.kind == "item" then
		Sounds.play("relic")
	elseif item.kind == "banner" and player:GetAttribute("InRun") ~= true then
		Sounds.play("notice")
	end
	if item.kind == "small" then
		toast.Text = item.title .. (if item.line ~= "" then `  ·  {item.line}` else "")
		toast.TextColor3 = item.color or C.text
		toast.TextTransparency = 0
		toast.TextStrokeTransparency = 0
		toast.Visible = true
		task.delay(2, function()
			TweenService:Create(toast, TweenInfo.new(0.4), { TextTransparency = 1, TextStrokeTransparency = 1 }):Play()
		end)
		return
	end
	table.insert(bannerQueue, item)
	showNextBanner()
end

function Hud.flashHurt()
	vignette.BackgroundTransparency = 0.55
	TweenService:Create(vignette, TweenInfo.new(0.45), { BackgroundTransparency = 1 }):Play()
end

-- A touch ring the way the original draws them: a dark disc with a soft
-- shadow and a thin rim that turns gold when the action is ready.
local function ring(name: string, at: Vector2, r: number)
	Ui.circle(touchGroup, at + Vector2.new(0, 4), r, Color3.fromHex("050807"), { BackgroundTransparency = 0.3 })
	local b = Instance.new("TextButton")
	b.Name = name
	b:SetAttribute("Round", true)
	b.Text = ""
	b.AutoButtonColor = false
	b.AnchorPoint = Vector2.new(0.5, 0.5)
	b.Position = UDim2.fromOffset(at.X, at.Y)
	b.Size = UDim2.fromOffset(r * 2, r * 2)
	b.BackgroundColor3 = C.ring
	b.BackgroundTransparency = 0.12
	b.BorderSizePixel = 0
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0.5, 0)
	corner.Parent = b
	local rim = Instance.new("UIStroke")
	rim.Color = C.muted
	rim.Transparency = 0.55
	rim.Thickness = 2
	rim.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	rim.Parent = b
	b.Parent = touchGroup
	local text = Ui.text(b, "", 18, C.gold, {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.new(0.5, 0, 0.5, 0),
		Size = UDim2.fromScale(1, 0.4),
		TextXAlignment = Enum.TextXAlignment.Center,
	})
	b.InputBegan:Connect(function(input)
		if input.UserInputType == Enum.UserInputType.Touch or input.UserInputType == Enum.UserInputType.MouseButton1 then
			b.BackgroundTransparency = 0
			b.Size = UDim2.fromOffset(r * 1.86, r * 1.86)
		end
	end)
	b.InputEnded:Connect(function(input)
		if input.UserInputType == Enum.UserInputType.Touch or input.UserInputType == Enum.UserInputType.MouseButton1 then
			b.BackgroundTransparency = 0.12
			Motion.beat(b, UDim2.fromOffset(r * 2, r * 2), 0.93)
		end
	end)
	local entry = { button = b, rim = rim, text = text, r = r }
	rings[name] = entry
	return entry
end

local function setRing(entry, ready: boolean, color: Color3?)
	entry.rim.Color = if ready then (color or C.gold) else C.muted
	entry.rim.Transparency = if ready then 0 else 0.55
	entry.rim.Thickness = if ready then 2.5 else 2
end

local function refreshTouch()
	local dashLeft = Controls.dashLeft()
	local dash = rings.dash
	setRing(dash, dashLeft <= 0)
	local ready, of = Controls.dashesReady()
	dash.text.Text = if dashLeft > 0 then string.format("%.1f", dashLeft) elseif of > 1 then `DASH {ready}` else "DASH"
	dash.text.TextColor3 = if dashLeft > 0 then C.muted else C.gold
	local item = rings.item
	local held = Items.activeById[player:GetAttribute("Active") or ""]
	local wait = player:GetAttribute("ActiveWait") or 0
	item.diamond.Visible = held ~= nil
	if held then
		item.diamond.BackgroundColor3 = held.color
		item.diamond.BackgroundTransparency = if wait > 0 then 0.6 else 0
		setRing(item, wait <= 0, C.gold)
		item.text.Text = if wait > 0 then tostring(wait) else "USE"
		item.text.TextColor3 = if wait > 0 then C.text else C.gold
		item.text.Position = UDim2.new(0.5, 0, 0.5, 22)
	else
		setRing(item, false)
		item.text.Text = "ITEM"
		item.text.TextColor3 = C.muted
		item.text.Position = UDim2.new(0.5, 0, 0.5, 0)
	end
	local bombs = player:GetAttribute("Bombs") or 0
	setRing(rings.bomb, bombs > 0)
	rings.bomb.text.Text = `×{bombs}`
	rings.bomb.text.TextColor3 = if bombs > 0 then C.text else C.muted
	setRing(rings.fire, true)
	setRing(rings.jump, true)
	rings.view.text.Text = if CameraController.isFirstPerson() then "3RD" else "1ST"
	setRing(rings.ping, true, C.muted)
	setRing(rings.chat, Callouts.isChatOpen(), C.gold)
end

-- Roblox's own jump button would sit on top of CAST; in a climb ours
-- replaces it, in its place in the original's layout.
local function hideRobloxJump(hide: boolean)
	local touch = player.PlayerGui:FindFirstChild("TouchGui")
	local jump = touch and touch:FindFirstChild("JumpButton", true)
	if not jump then
		return
	end
	if hide then
		jump.Visible = false
		hidJump = true
	elseif hidJump then
		jump.Visible = true
		hidJump = false
	end
end

local function buildLeft()
	-- Under Roblox's own buttons at the top left, where the original keeps it.
	leftGroup = Ui.frame(gui, {
		BackgroundTransparency = 1,
		Position = UDim2.fromOffset(12, topInset() + 6),
		Size = UDim2.fromOffset(292, 176),
	})
	leftGroup.Name = "HudSlab"
	Ui.fit(leftGroup)
	local slab = Ui.frame(leftGroup, { Size = UDim2.fromOffset(292, 119), BackgroundTransparency = 0.12 })
	Ui.slab(slab)
	for i = 1, MAX_HEARTS do
		local at = Vector2.new(20 + (i - 1) * 24, 22)
		hearts[i] = {
			shadow = Ui.diamond(slab, at + Vector2.new(0, 2), 11, C.shadow),
			base = Ui.diamond(slab, at, 10, C.heartEmpty),
			fill = Ui.diamond(slab, at, 10, C.heart),
		}
	end
	moreHearts = label(slab, "+0", 15, C.gold, Vector2.new(20 + MAX_HEARTS * 24 - 8, 22), { Font = Ui.font })
	-- The kindle: three small flames, lit one by one; caught sparks beside.
	for i = 1, 3 do
		local flame = Ui.diamond(slab, Vector2.new(276 - (3 - i) * 16, 22), 7, C.warm)
		Ui.stroke(flame, C.muted, 1.2)
		Motion.breathe(flame)
		flames[i] = flame
	end
	-- Six with an Ember Net: a second row of three.
	for i = 1, 6 do
		local at = Vector2.new(276 - 32 - 22 - (i - 1) % 3 * 9, if i > 3 then 32 else 23)
		sparkDots[i] = Ui.circle(slab, at, 2.6, Color3.fromHex("fff3c4"), { Visible = false })
	end
	coinIcon(slab, Vector2.new(20, 50))
	coinsLabel = label(slab, "00", 18, C.gold, Vector2.new(31, 50))
	keyIcon(slab, Vector2.new(86, 50))
	keysLabel = label(slab, "0", 18, C.text, Vector2.new(100, 50))
	bombIcon(slab, Vector2.new(138, 50))
	bombsLabel = label(slab, "0", 18, C.text, Vector2.new(152, 50))
	wardIcon(slab, Vector2.new(190, 50))
	wardsLabel = label(slab, "0", 18, C.text, Vector2.new(204, 50))
	guardLabel = label(slab, "", 14, C.ward, Vector2.new(278, 50), {
		AnchorPoint = Vector2.new(1, 0.5),
		TextXAlignment = Enum.TextXAlignment.Right,
		Visible = false,
	})
	bookLabel = label(slab, "", 16, C.text, Vector2.new(14, 75), {
		Size = UDim2.fromOffset(264, 20),
		TextTruncate = Enum.TextTruncate.AtEnd,
		Font = Ui.bodyFont,
	})
	itemDiamond = Ui.diamond(slab, Vector2.new(20, 97), 6, C.gold)
	itemName = label(slab, "", 15, C.text, Vector2.new(32, 97), {
		Size = UDim2.fromOffset(180, 19),
		TextTruncate = Enum.TextTruncate.AtEnd,
		Font = Ui.bodyFont,
	})
	itemWait = label(slab, "", 14, C.gold, Vector2.new(278, 97), {
		AnchorPoint = Vector2.new(1, 0.5),
		TextXAlignment = Enum.TextXAlignment.Right,
	})
	relicRow = Ui.frame(leftGroup, { BackgroundTransparency = 1, Position = UDim2.fromOffset(0, 127), Size = UDim2.fromOffset(292, 16) })
	-- The deeds pinned at the wall, under everything else.
	pinRows = Ui.frame(leftGroup, {
		Name = "Pins",
		BackgroundTransparency = 1,
		Position = UDim2.fromOffset(6, 166),
		Size = UDim2.fromOffset(292, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
	})
	Ui.list(pinRows, Enum.FillDirection.Vertical, 2)
	cursesLabel = label(leftGroup, "", 12, C.curse, Vector2.new(6, 155), {
		Size = UDim2.fromOffset(292, 16),
		TextWrapped = true,
		Visible = false,
	})
end

local function buildMiddle()
	local inset = topInset()
	-- The boss's plate, top centre.
	for i = 1, 2 do
		local frame = Ui.frame(gui, {
			AnchorPoint = Vector2.new(0.5, 0),
			Position = UDim2.new(0.5, 0, 0, inset - 30),
			Size = UDim2.fromOffset(308, 46),
			BackgroundTransparency = 1,
			Visible = false,
		})
		Ui.fit(frame)
		local name = Ui.text(frame, "", 15, Color3.fromHex("efbd9f"), {
			TextXAlignment = Enum.TextXAlignment.Center,
			Size = UDim2.new(1, 0, 0, 20),
		})
		local bar = Ui.frame(
			frame,
			{ Position = UDim2.fromOffset(0, 24), Size = UDim2.new(1, 0, 0, 6), BackgroundColor3 = Color3.fromHex("252b27") }
		)
		-- What a blow took stays pale for a moment.
		local trail =
			Ui.frame(bar, { Size = UDim2.fromScale(1, 1), BackgroundColor3 = Color3.fromHex("f3e2bd"), BackgroundTransparency = 0.35 })
		local fill = Ui.frame(bar, { Size = UDim2.fromScale(1, 1), BackgroundColor3 = Color3.fromHex("d79275") })
		for _, piece in { bar, trail, fill } do
			Ui.corner(piece, 3)
		end
		bossPlates[i] = { frame = frame, name = name, fill = fill, trail = trail }
	end

	trialLabel = Ui.text(gui, "", 17, C.curse, {
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.new(0.5, 0, 0, inset + 22),
		Size = UDim2.fromOffset(640, 22),
		TextXAlignment = Enum.TextXAlignment.Center,
		Visible = false,
	})
	Ui.fit(trialLabel)

	-- Banner.
	local group = Instance.new("CanvasGroup")
	group.AnchorPoint = Vector2.new(0.5, 0)
	group.Position = UDim2.new(0.5, 0, 0.18, 0)
	group.Size = UDim2.fromOffset(640, 84)
	group.BackgroundTransparency = 1
	group.Visible = false
	group.Parent = gui
	banner = group
	Ui.fit(group)
	bannerTitle = Ui.text(group, "", 34, C.gold, {
		TextXAlignment = Enum.TextXAlignment.Center,
		Size = UDim2.new(1, 0, 0, 44),
		Font = Ui.headFont,
	})
	bannerRule = Ui.rule(group, {
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.new(0.5, 0, 0, 47),
		Size = UDim2.fromOffset(300, 1),
		BackgroundColor3 = C.gold,
	})
	bannerLine = Ui.text(group, "", 18, C.text, {
		TextXAlignment = Enum.TextXAlignment.Center,
		Position = UDim2.fromOffset(0, 53),
		Size = UDim2.new(1, 0, 0, 24),
		Font = Ui.bodyFont,
	})

	toast = Ui.text(gui, "", 18, C.text, {
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.new(0.5, 0, 1, -99),
		Size = UDim2.fromOffset(560, 24),
		TextXAlignment = Enum.TextXAlignment.Center,
		Visible = false,
	})
	Ui.fit(toast)

	-- The room's state, bottom centre, as in the original.
	roomLabel = Ui.text(gui, "", 15, C.muted, {
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.new(0.5, 0, 1, -10),
		Size = UDim2.fromOffset(420, 20),
		TextXAlignment = Enum.TextXAlignment.Center,
		Font = Ui.bodyFont,
	})
	Ui.fit(roomLabel)

	-- The sight: a small dot with a tick either side.
	crosshair = Ui.frame(gui, {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromOffset(26, 6),
		BackgroundTransparency = 1,
	})
	for i = 1, 5 do
		chargeLights[i] = Ui.diamond(crosshair, Vector2.new(13 + (i - 3) * 12, 40), 4.5, C.gold, { Name = "Charge", Visible = false })
	end
	local dot = Ui.circle(crosshair, Vector2.new(13, 3), 2, C.text)
	Ui.stroke(dot, Color3.fromHex("0c0f0d"), 1)
	for _, side in { -1, 1 } do
		Ui.frame(crosshair, {
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromOffset(13 + side * 9.5, 3),
			Size = UDim2.fromOffset(5, 1.5),
			BackgroundColor3 = C.gold,
		})
	end

	vignette =
		Ui.frame(gui, { Size = UDim2.fromScale(1, 1), BackgroundColor3 = Color3.fromHex("8a1a12"), BackgroundTransparency = 1, ZIndex = 0 })
	vignette.Active = false

	-- Downed.
	downed = Ui.frame(gui, {
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.new(0.5, 0, 0.62, 0),
		Size = UDim2.fromOffset(440, 104),
		BackgroundTransparency = 0.12,
		Visible = false,
	})
	Ui.slab(downed, C.danger)
	Ui.fit(downed)
	Ui.padding(downed, 16)
	Ui.text(downed, "Your light is out. A teammate standing beside you rekindles it.", 16, C.text, {
		TextWrapped = true,
		Size = UDim2.new(1, 0, 0, 34),
		TextXAlignment = Enum.TextXAlignment.Center,
		Font = Ui.bodyFont,
	})
	local downBar = Ui.frame(downed, { Position = UDim2.fromOffset(0, 38), Size = UDim2.new(1, 0, 0, 6), BackgroundColor3 = C.shadow })
	downedFill = Ui.frame(downBar, { Size = UDim2.fromScale(0, 1), BackgroundColor3 = C.gold })
	-- Who the camera follows while you wait; tap (or C) for the next.
	watchLabel = Instance.new("TextButton")
	watchLabel.BackgroundTransparency = 1
	watchLabel.Position = UDim2.fromOffset(0, 46)
	watchLabel.Size = UDim2.new(1, 0, 0, 20)
	watchLabel.Font = Ui.font
	Ui.sizeText(watchLabel, 15)
	watchLabel.TextColor3 = C.gold
	watchLabel.Text = ""
	watchLabel.Parent = downed
	watchLabel.Activated:Connect(CameraController.nextWatch)
end

-- The right group: the original's ACTION_BUTTONS, measured from the bottom
-- right corner of its 1280 x 720 canvas.
local GROUP = Vector2.new(440, 360)
local function spot(x: number, y: number): Vector2
	return Vector2.new(GROUP.X - (1280 - x), GROUP.Y - (720 - y))
end

local function buildTouch()
	touchGroup = Ui.frame(gui, {
		AnchorPoint = Vector2.new(1, 1),
		Position = UDim2.fromScale(1, 1),
		Size = UDim2.fromOffset(GROUP.X, GROUP.Y),
		BackgroundTransparency = 1,
		Visible = false,
	})
	Ui.fit(touchGroup)
	local fire = ring("fire", spot(1178, 552), 56)
	fire.text.Text = "CAST"
	local jump = ring("jump", spot(1178, 660), 48)
	jump.text.Text = "JUMP"
	Ui.sizeText(jump.text, 15)
	ring("dash", spot(973, 610), 48)
	local item = ring("item", spot(904, 510), 44)
	Ui.sizeText(item.text, 15)
	item.diamond = Ui.diamond(item.button, Vector2.new(44, 38), 13, C.gold, { Visible = false })
	local bomb = ring("bomb", spot(1032, 486), 38)
	Ui.sizeText(bomb.text, 15)
	bomb.text.Position = UDim2.new(0.5, 0, 0.5, 14)
	bombIcon(bomb.button, Vector2.new(38, 30))
	local view = ring("view", spot(1240, 456), 24)
	Ui.sizeText(view.text, 13)
	view.text.TextColor3 = C.muted

	-- CAST: hold to cast; the same thumb drags to turn while it casts. The
	-- thumb may slide off the ring while turning, so the cast ends when that
	-- touch lifts, wherever it is.
	local fireTouch: InputObject? = nil
	fire.button.InputBegan:Connect(function(input)
		if input.UserInputType == Enum.UserInputType.Touch then
			fireTouch = input
			Controls.setFiring(true, true)
			CameraController.takeTouch(input)
		end
	end)
	UserInputService.TouchEnded:Connect(function(input)
		if input == fireTouch then
			fireTouch = nil
			Controls.setFiring(false)
			fire.button.BackgroundTransparency = 0.12
			fire.button.Size = UDim2.fromOffset(fire.r * 2, fire.r * 2)
		end
	end)
	jump.button.InputBegan:Connect(function(input)
		if input.UserInputType == Enum.UserInputType.Touch then
			Controls.jump()
		end
	end)
	rings.dash.button.Activated:Connect(Controls.dash)
	item.button.Activated:Connect(Controls.useItem)
	bomb.button.Activated:Connect(Controls.bomb)
	view.button.Activated:Connect(CameraController.toggleView)
	-- Talking to the party: a ping and the quick chat lines.
	local ping = ring("ping", spot(1126, 436), 24)
	ping.text.Text = "PING"
	Ui.sizeText(ping.text, 12)
	ping.button.Activated:Connect(Callouts.ping)
	local chat = ring("chat", spot(1186, 428), 24)
	chat.text.Text = "CHAT"
	Ui.sizeText(chat.text, 12)
	chat.button.Activated:Connect(Callouts.toggleChat)
end

local function buildLobby()
	lobbyPanel = Ui.frame(gui, {
		Position = UDim2.fromOffset(12, topInset() + 6),
		Size = UDim2.fromOffset(292, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		BackgroundTransparency = 0.12,
	})
	Ui.slab(lobbyPanel)
	Ui.fit(lobbyPanel)
	Ui.padding(lobbyPanel, 14)
	Ui.list(lobbyPanel, Enum.FillDirection.Vertical, 4)
	titleLabel = Ui.text(lobbyPanel, "Captive Spark", 15, C.muted, { LayoutOrder = 1, Font = Ui.bodyFont })
	levelLabel = Ui.text(lobbyPanel, "Level 1", 24, C.gold, { LayoutOrder = 2, Font = Ui.headFont })
	local xpBar = Ui.frame(lobbyPanel, { Size = UDim2.new(1, 0, 0, 6), BackgroundColor3 = C.shadow, LayoutOrder = 3 })
	xpFill = Ui.frame(xpBar, { Size = UDim2.fromScale(0, 1), BackgroundColor3 = C.gold })
	xpLabel = Ui.text(lobbyPanel, "", 14, C.muted, { LayoutOrder = 4, Font = Ui.bodyFont })
	embersLabel = Ui.text(lobbyPanel, "", 16, C.text, { LayoutOrder = 5 })
	Ui.text(lobbyPanel, "Step on a glowing pad to climb, alone or with up to three friends, or press Climb below.", 14, C.muted, {
		LayoutOrder = 6,
		TextWrapped = true,
		Size = UDim2.new(1, 0, 0, 34),
		Font = Ui.bodyFont,
	})

	padPanel = Ui.frame(gui, {
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.new(0.5, 0, 1, -24),
		Size = UDim2.fromOffset(380, 108),
		BackgroundTransparency = 0.12,
		Visible = false,
	})
	Ui.slab(padPanel, C.gold)
	Ui.fit(padPanel)
	Ui.padding(padPanel, 15)
	padLabel = Ui.text(padPanel, "", 20, C.gold, { TextXAlignment = Enum.TextXAlignment.Center })
	local go = Ui.button(padPanel, "Climb now", nil, {
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.new(0.5, 0, 1, 0),
		Size = UDim2.fromOffset(200, 40),
	})
	go.Activated:Connect(function()
		Sounds.play("click")
		Net.event("Lobby"):FireServer("start")
	end)
end

local function build()
	gui = Ui.screen("EmberkeepHud", 1)
	-- Clear of notches and rounded corners; Roblox's top bar is avoided by hand.
	gui.ScreenInsets = Enum.ScreenInsets.DeviceSafeInsets
	buildLeft()
	buildMiddle()
	buildTouch()
	buildLobby()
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
			"Pins",
			"Feat",
			"Tuned",
			"Cracked",
			"SecondBook",
			"Charge",
		}
	do
		player:GetAttributeChangedSignal(name):Connect(refreshRun)
	end
	for _, name in { "Level", "LevelXP", "LevelNeed", "Embers", "Glimmers", "Title", "Wins", "Pad", "PadCount", "PadTime", "InRun" } do
		player:GetAttributeChangedSignal(name):Connect(refreshLobby)
	end
	for _, name in { "BossName", "BossHP", "BossMaxHP", "Boss2Name", "Boss2HP", "Boss2MaxHP" } do
		runState:GetAttributeChangedSignal(name):Connect(refreshBoss)
	end
	runState:GetAttributeChangedSignal("Remaining"):Connect(refreshRoom)
	runState:GetAttributeChangedSignal("Task"):Connect(refreshRoom)
	local lastCoins = player:GetAttribute("Coins") or 0
	player:GetAttributeChangedSignal("Coins"):Connect(function()
		local coins = player:GetAttribute("Coins") or 0
		if coins > lastCoins then
			Sounds.play("coin", 1, 0.96 + math.random() * 0.1)
		end
		lastCoins = coins
	end)
	refreshRun()
	refreshLobby()
	refreshBoss()
	refreshRoom()
	RunService.RenderStepped:Connect(function()
		local inRun = player:GetAttribute("InRun") == true
		crosshair.Visible = inRun
		roomLabel.Visible = inRun
		if downed.Visible then
			local target = CameraController.watching()
			local touchHint = if UserInputService.TouchEnabled then "tap" else "C"
			watchLabel.Text = if target
				then `Watching {target.DisplayName} · {touchHint} to switch`
				else (if #Players:GetPlayers() > 1 then `Watching yourself · {touchHint} to switch` else "")
		end
		local touch = inRun and UserInputService.TouchEnabled
		touchGroup.Visible = touch
		if touch then
			refreshTouch()
		end
		hideRobloxJump(touch)
	end)
end

return Hud
