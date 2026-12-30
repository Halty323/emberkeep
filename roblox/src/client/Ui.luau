--!strict
-- Small helpers for building the interface in code, after the Godot game's
-- scripts/ui.gd: parchment ink on slabs of misty stone framed in old brass, diamonds for hearts and relics, and quiet round touch rings.

local Lighting = game:GetService("Lighting")
local Players = game:GetService("Players")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local Lamplight = require(script.Parent.Lamplight)
local Motion = require(script.Parent.Motion)
local Sounds = require(script.Parent.Sounds)

local Ui = {}

Ui.colors = {
	panel = Color3.fromHex("44463e"),
	panelEdge = Color3.fromHex("a18c62"),
	button = Color3.fromHex("41473f"),
	primary = Color3.fromHex("62533c"),
	text = Color3.fromHex("f5ead2"),
	muted = Color3.fromHex("c4bda7"),
	warm = Color3.fromHex("ffb14e"),
	gold = Color3.fromHex("f1cc8a"),
	heart = Color3.fromHex("f4c68c"),
	heartEmpty = Color3.fromHex("717061"),
	shadow = Color3.fromHex("252c27"),
	ring = Color3.fromHex("2e352e"),
	danger = Color3.fromHex("e07a5f"),
	ward = Color3.fromHex("b7ddc0"),
	curse = Color3.fromHex("cdb6ef"),
}

-- Open Sans and DejaVu Serif in the original; Source Sans and Merriweather
-- are Roblox's nearest built-in faces.
Ui.font = Enum.Font.SourceSansBold
Ui.bodyFont = Enum.Font.SourceSans
Ui.headFont = Enum.Font.Merriweather

-- The original lays its HUD out on a 1280 x 720 canvas and scales it to the
-- screen, so a phone gets a smaller HUD than a monitor. Every group that
-- registers here follows the same scale.
local scales: { UIScale } = {}

-- Everything is drawn this much larger than the original's canvas, and every
-- text this many points larger than the size it is written with.
Ui.GROW = 1.15
Ui.TEXT_UP = 4

function Ui.scale(): number
	local view = Workspace.CurrentCamera.ViewportSize
	return math.clamp(math.min(view.X / 1280, view.Y / 720), 0.55, 1) * Ui.GROW
end

function Ui.fit(object: GuiObject): UIScale
	local s = Instance.new("UIScale")
	s.Scale = Ui.scale()
	s.Parent = object
	table.insert(scales, s)
	return s
end

-- Menus need to stay readable and easy to tap on a phone, so they scale
-- to fit their own size on screen, and never below `low` (before GROW).
local fitted: { { scale: UIScale, w: number, h: number, low: number } } = {}

local function fitValue(w: number, h: number, low: number): number
	local view = Workspace.CurrentCamera.ViewportSize
	return math.clamp(math.min(view.X / w, view.Y / h), low * Ui.GROW, Ui.GROW)
end

function Ui.fitTo(object: GuiObject, w: number, h: number, low: number): UIScale
	local s = Instance.new("UIScale")
	s.Scale = fitValue(w, h, low)
	s.Parent = object
	table.insert(fitted, { scale = s, w = w, h = h, low = low })
	return s
end

local function refit()
	local value = Ui.scale()
	for _, s in scales do
		s.Scale = value
	end
	-- Menus come and go: forget the ones that were destroyed.
	for i = #fitted, 1, -1 do
		local f = fitted[i]
		if f.scale.Parent == nil then
			table.remove(fitted, i)
		else
			f.scale.Scale = fitValue(f.w, f.h, f.low)
		end
	end
end
Workspace.CurrentCamera:GetPropertyChangedSignal("ViewportSize"):Connect(refit)

function Ui.screen(name: string, order: number?): ScreenGui
	local gui = Instance.new("ScreenGui")
	gui.Name = name
	gui.ResetOnSpawn = false
	gui.IgnoreGuiInset = true
	gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	gui.DisplayOrder = order or 0
	gui.Parent = Players.LocalPlayer:WaitForChild("PlayerGui")
	return gui
end

function Ui.frame(parent: Instance, props: { [string]: any }?): Frame
	local f = Instance.new("Frame")
	f.BorderSizePixel = 0
	f.BackgroundColor3 = Ui.colors.panel
	if props then
		for k, v in props do
			(f :: any)[k] = v
		end
	end
	f.Parent = parent
	return f
end

function Ui.corner(parent: Instance, radius: number?)
	local c = Instance.new("UICorner")
	c.CornerRadius = UDim.new(0, radius or 10)
	c.Parent = parent
end

function Ui.stroke(parent: Instance, color: Color3?, thickness: number?)
	local s = Instance.new("UIStroke")
	s.Color = color or Ui.colors.panelEdge
	s.Thickness = thickness or 2
	s.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	s.Parent = parent
end

-- The original's frame (shaders/ui_stone.gdshader), drawn inside the edge so
-- nothing grows: a thick bevel between stone and brass, brightest along its
-- outer rim, then a dark hairline cut into the stone. Lamplight lights the
-- face and the frame from the room's lanterns.
local function edges(base: Color3, edge: Color3, strength: number): (number) -> Color3
	return function(i: number): Color3
		return if i == 1
			then base:Lerp(edge, 0.34 * strength)
			elseif i == 2 then base:Lerp(edge, 0.72 * strength)
			else base:Lerp(Color3.new(), 0.62)
	end
end

local function framed(parent: GuiObject, edge: Color3, thick: number, lively: boolean, strength: number)
	local colorOf = edges(parent.BackgroundColor3, edge, strength)
	local rims = {}
	local function line(index: number, thickness: number, inset: number, low: number, gain: number)
		local s = Instance.new("UIStroke")
		s.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
		s.BorderStrokePosition = Enum.BorderStrokePosition.Inner
		s.BorderOffset = UDim.new(0, -inset)
		s.Color = colorOf(index)
		s.Thickness = thickness
		s.ZIndex = index
		s.Parent = parent
		rims[index] = { stroke = s, low = low, gain = gain }
	end
	line(1, thick, 0, 0.66, 1.25)
	line(2, math.max(1, thick * 0.24), 0, 0.5, 1.5)
	line(3, math.max(1, thick * 0.26), thick + 1.2, 0.85, 0.7)
	Lamplight.stone(parent, rims, lively)
end

local function shadow(parent: Instance, blur: number, drop: number, clear: number)
	local s = Instance.new("UIShadow")
	s.BlurRadius = UDim.new(0, blur)
	s.Offset = UDim2.fromOffset(0, drop)
	s.Color = Color3.fromHex("040504")
	s.Transparency = clear
	s.ShowBehindParent = false
	s.Parent = parent
end

-- Roblox's own blur behind one piece of the interface. While it is still a
-- Studio beta this does nothing in the published game, and the slab reads
-- as plain misty stone; players get it on the day Roblox turns it on.
local function frost(parent: Instance)
	pcall(function()
		local blur = Instance.new("UIBlur" :: any) :: any
		blur.Strength = (Enum :: any).UIBlurStrength.Medium
		blur.Parent = parent
	end)
end

-- A slab: stone you can just see through, in the original's thick brass
-- frame, with a soft shadow under it.
function Ui.slab(parent: GuiObject, edge: Color3?)
	Ui.corner(parent, 9)
	if parent.BackgroundTransparency == 0 then
		parent.BackgroundTransparency = 0.1
	end
	framed(parent, edge or Ui.colors.panelEdge, 6, true, 1)
	frost(parent)
	shadow(parent, 14, 6, 0.4)
end

-- The brass pins in a large slab's corners. Not for a slab with a list in
-- it: the list would lay them out as rows.
function Ui.pins(parent: GuiObject)
	for x = 0, 1 do
		for y = 0, 1 do
			local at = UDim2.new(x, 17 - 34 * x, y, 17 - 34 * y)
			Ui.circle(parent, Vector2.zero, 4, Color3.fromHex("1d211d"), { Position = at, ZIndex = 2 })
			local pin = Ui.circle(parent, Vector2.zero, 3, Ui.colors.panelEdge, { Position = at, ZIndex = 2 })
			Lamplight.stone(pin, {}, false)
		end
	end
end

-- A smaller stone set on a slab: a card, a tile, a row of the settings. It
-- stands a little proud of the slab, as the original's rows do. `edge` tints
-- its frame; `strong` is for the one that matters now.
function Ui.inset(parent: GuiObject, edge: Color3?, strong: boolean?)
	Ui.corner(parent, 7)
	framed(parent, edge or Color3.fromHex("7d745a"), if strong then 5 else 4, strong == true, if strong then 1.15 else 1)
	shadow(parent, 7, 3, 0.55)
end

-- The world goes soft behind an open screen. Each screen says when it opens
-- and closes; the blur clears once none is open.
local blur: BlurEffect? = nil
local blurring: { [string]: boolean } = {}
function Ui.blurWorld(screen: string, on: boolean)
	blurring[screen] = if on then true else nil
	local wanted = next(blurring) ~= nil
	if not blur then
		if not wanted then
			return
		end
		local made = Instance.new("BlurEffect")
		made.Name = "EmberkeepMenuBlur"
		made.Enabled = false
		made.Parent = Lighting
		blur = made
	end
	local effect = blur :: BlurEffect
	if wanted and not effect.Enabled then
		effect.Size = 0
		TweenService:Create(effect, TweenInfo.new(0.18), { Size = 11 }):Play()
	end
	effect.Enabled = wanted
end

-- The original's diamond: hearts, relics, the held item. `r` is the distance
-- from the centre to a point.
function Ui.diamond(parent: Instance, at: Vector2, r: number, color: Color3, props: { [string]: any }?): Frame
	local side = r * 1.414
	local d = Ui.frame(parent, {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromOffset(at.X, at.Y),
		Size = UDim2.fromOffset(side, side),
		Rotation = 45,
		BackgroundColor3 = color,
	})
	if props then
		for k, v in props do
			(d :: any)[k] = v
		end
	end
	return d
end

-- A small circle, for coins, bombs and touch rings.
function Ui.circle(parent: Instance, at: Vector2, r: number, color: Color3, props: { [string]: any }?): Frame
	local c = Ui.frame(parent, {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromOffset(at.X, at.Y),
		Size = UDim2.fromOffset(r * 2, r * 2),
		BackgroundColor3 = color,
	})
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0.5, 0)
	corner.Parent = c
	if props then
		for k, v in props do
			(c :: any)[k] = v
		end
	end
	return c
end

function Ui.padding(parent: Instance, px: number)
	local p = Instance.new("UIPadding")
	p.PaddingLeft = UDim.new(0, px)
	p.PaddingRight = UDim.new(0, px)
	p.PaddingTop = UDim.new(0, px)
	p.PaddingBottom = UDim.new(0, px)
	p.Parent = parent
end

function Ui.list(parent: Instance, direction: Enum.FillDirection, gap: number, align: Enum.HorizontalAlignment?): UIListLayout
	local l = Instance.new("UIListLayout")
	l.FillDirection = direction
	l.Padding = UDim.new(0, gap)
	l.SortOrder = Enum.SortOrder.LayoutOrder
	if align then
		l.HorizontalAlignment = align
	end
	l.Parent = parent
	return l
end

-- Sets a text's size, TEXT_UP above the one asked for, and its dark outline.
-- In a box of fixed size the text gives way before it spills: it shrinks
-- until it fits, so a long name or a translation still reads.
local OUTLINE = Color3.fromHex("0c0f0d")
function Ui.sizeText(t: TextLabel | TextButton | TextBox, size: number)
	local label = t :: any
	local want = size + Ui.TEXT_UP
	local words = label:FindFirstChild("Words")
	if words then
		Ui.sizeText(words, size)
	end
	label.TextSize = want
	label.TextStrokeColor3 = OUTLINE
	label.TextStrokeTransparency = if words then 1 else 0
	local limit = label:FindFirstChildOfClass("UITextSizeConstraint")
	if label.AutomaticSize ~= Enum.AutomaticSize.None or label.TextTruncate ~= Enum.TextTruncate.None then
		if limit then
			limit:Destroy()
		end
		label.TextScaled = false
		return
	end
	limit = limit or Instance.new("UITextSizeConstraint")
	limit.MaxTextSize = want
	limit.MinTextSize = math.min(9, want)
	limit.Parent = label
	label.TextScaled = true
end

function Ui.text(parent: Instance, text: string, size: number, color: Color3?, props: { [string]: any }?): TextLabel
	local t = Instance.new("TextLabel")
	t.BackgroundTransparency = 1
	t.Font = Ui.font
	t.TextColor3 = color or Ui.colors.text
	t.Text = text
	t.TextXAlignment = Enum.TextXAlignment.Left
	t.Size = UDim2.new(1, 0, 0, size + Ui.TEXT_UP)
	if props then
		for k, v in props do
			(t :: any)[k] = v
		end
	end
	Ui.sizeText(t, size)
	t.Parent = parent
	return t
end

-- What a finger or the cursor does to a piece of stone: it warms under the
-- cursor, and sinks when pressed. `words` go down with it.
function Ui.touchable(b: GuiButton, words: GuiObject?)
	local home = if words then words.Position else UDim2.new()
	local down = false
	local function press(on: boolean)
		if down == on then
			return
		end
		down = on
		Lamplight.press(b, on)
		if words then
			words.Position = if on then home + UDim2.fromOffset(0, 2) else home
		end
	end
	local function live(): boolean
		return b:GetAttribute("Off") ~= true
	end
	b.AutoButtonColor = false
	b.MouseEnter:Connect(function()
		if live() then
			Lamplight.over(b, true)
			if UserInputService.MouseEnabled then
				Sounds.play("tab", 0.3, 1.5)
			end
		end
	end)
	b.MouseLeave:Connect(function()
		Lamplight.over(b, false)
		press(false)
	end)
	b.InputBegan:Connect(function(input)
		if live() and (input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch) then
			press(true)
		end
	end)
	b.InputEnded:Connect(function(input)
		if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
			press(false)
			if input.UserInputType == Enum.UserInputType.Touch then
				Lamplight.over(b, false) -- a lifted finger is over nothing
			end
		end
	end)
end

-- A little slab of its own. The words stand on a label over the stone (the
-- light on the stone would tint the button's own text) and follow the
-- button's Text and TextColor3 wherever those are changed.
function Ui.button(parent: Instance, text: string, color: Color3?, props: { [string]: any }?): TextButton
	local b = Instance.new("TextButton")
	b.BackgroundColor3 = color or Ui.colors.primary
	b.Font = Ui.font
	b.TextSize = 22
	b.TextColor3 = if color then Ui.colors.text else Ui.colors.gold
	b.Text = text
	b.Size = UDim2.fromOffset(220, 48)
	local pad = Instance.new("UIPadding") -- the words stay off the frame
	pad.PaddingLeft = UDim.new(0, 9)
	pad.PaddingRight = UDim.new(0, 9)
	pad.Parent = b
	if props then
		for k, v in props do
			(b :: any)[k] = v
		end
	end
	b.TextTransparency = 1
	b.TextStrokeTransparency = 1
	Ui.corner(b, 7)
	local tall = b.Size.Y.Offset
	framed(b, if color then Ui.colors.panelEdge else Ui.colors.gold, if tall >= 44 then 5 elseif tall >= 30 then 4 else 3, true, 1)
	shadow(b, 6, 3, 0.5)
	local words = Ui.text(b, text, b.TextSize, b.TextColor3, {
		Name = "Words",
		Size = UDim2.fromScale(1, 1),
		Font = b.Font,
		TextXAlignment = b.TextXAlignment,
	})
	for _, name in { "Text", "TextColor3" } do
		b:GetPropertyChangedSignal(name):Connect(function()
			(words :: any)[name] = (b :: any)[name]
		end)
	end
	Ui.sizeText(b, b.TextSize)
	Ui.touchable(b, words)
	b.Parent = parent
	return b
end

-- Marks a button as the one chosen of several, in the choice's own colour.
function Ui.choose(b: GuiButton, color: Color3?)
	local gold = color or Ui.colors.gold
	local base = Ui.colors.primary:Lerp(gold, 0.24)
	Lamplight.recolor(b, base, edges(base, gold, 1.25))
	if b:IsA("TextButton") then
		b.TextColor3 = Color3.fromHex("ffe3aa")
	end
end

-- Back to one of the others.
function Ui.unchoose(b: GuiButton, color: Color3?)
	local base = color or Ui.colors.button
	Lamplight.recolor(b, base, edges(base, Ui.colors.panelEdge, 1))
end

-- A stone to press that carries more than words: an icon with its name, a
-- card. What stands on it goes in the frame it hands back second, which
-- sinks with it.
function Ui.tile(parent: Instance, props: { [string]: any }?, edge: Color3?, thick: number?): (TextButton, Frame)
	local b = Instance.new("TextButton")
	b.Text = ""
	b.BackgroundColor3 = Ui.colors.button
	if props then
		for k, v in props do
			(b :: any)[k] = v
		end
	end
	Ui.corner(b, 8)
	framed(b, edge or Ui.colors.panelEdge, thick or 5, true, 1)
	shadow(b, 8, 4, 0.45)
	local face = Ui.frame(b, { Name = "Face", Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1 })
	Ui.touchable(b, face)
	b.Parent = parent
	return b, face
end

-- Another colour of stone for a piece already made.
function Ui.recolor(object: GuiObject, base: Color3, edge: Color3?)
	Lamplight.recolor(object, base, if edge then edges(base, edge, 1) else nil)
end

-- The original's hearth emblem: a flame's diamond in a thin gold ring, that
-- breathes. `r` is the diamond's reach.
function Ui.emblem(parent: Instance, at: UDim2, r: number, color: Color3?): Frame
	local gold = color or Ui.colors.gold
	local size = (r + 8) * 2
	local ring = Ui.circle(parent, Vector2.zero, r + 8, Color3.fromHex("0b0e0c"), { Position = at, BackgroundTransparency = 0.72 })
	ring.Name = "Emblem"
	Ui.stroke(ring, gold, 1.2);
	(ring :: any).UIStroke.Transparency = 0.6
	local middle = Vector2.new(size / 2, size / 2)
	Ui.diamond(ring, middle + Vector2.new(0, 1.5), r, Color3.fromHex("20251f"))
	local flame = Ui.diamond(ring, middle, r * 0.8, gold)
	Ui.diamond(ring, middle + Vector2.new(0, r * 0.12), r * 0.36, Color3.fromHex("fff0c6"))
	Motion.breathe(flame, (ring :: any).UIStroke)
	return ring
end

-- A quiet rule, brightest in its middle, as the original's dividers.
function Ui.rule(parent: Instance, props: { [string]: any }?): Frame
	local f = Ui.frame(parent, { Size = UDim2.new(1, 0, 0, 1), BackgroundColor3 = Ui.colors.panelEdge })
	if props then
		for k, v in props do
			(f :: any)[k] = v
		end
	end
	local fade = Instance.new("UIGradient")
	fade.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 1),
		NumberSequenceKeypoint.new(0.5, 0.15),
		NumberSequenceKeypoint.new(1, 1),
	})
	fade.Parent = f
	return f
end

return Ui
