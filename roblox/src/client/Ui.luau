--!strict
-- Small helpers for building the interface in code, after the Godot game's
-- scripts/ui.gd: parchment ink on slabs of misty stone framed in old brass, diamonds for hearts and relics, and quiet round touch rings.

local Lighting = game:GetService("Lighting")
local Players = game:GetService("Players")
local TweenService = game:GetService("TweenService")
local Workspace = game:GetService("Workspace")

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
-- outer rim and lit from above, then a dark hairline cut into the stone.
local function framed(parent: GuiObject, edge: Color3, thick: number)
	local base = parent.BackgroundColor3
	local function line(color: Color3, thickness: number, inset: number, order: number, low: number)
		local s = Instance.new("UIStroke")
		s.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
		s.BorderStrokePosition = Enum.BorderStrokePosition.Inner
		s.BorderOffset = UDim.new(0, -inset)
		s.Color = color
		s.Thickness = thickness
		s.ZIndex = order
		local light = Instance.new("UIGradient")
		light.Rotation = 90
		light.Color = ColorSequence.new(Color3.new(1, 1, 1), Color3.new(low, low, low))
		light.Parent = s
		s.Parent = parent
	end
	line(base:Lerp(edge, 0.42), thick, 0, 1, 0.62)
	line(base:Lerp(edge, 0.9), math.max(1, thick * 0.25), 0, 2, 0.55)
	line(base:Lerp(Color3.new(), 0.62), math.max(1, thick * 0.25), thick + 1.5, 3, 0.8)
end

local function sheen(parent: Instance, low: number)
	local shade = Instance.new("UIGradient")
	shade.Rotation = 90
	shade.Color = ColorSequence.new(Color3.fromRGB(255, 252, 240), Color3.fromRGB(low, low, low - 6))
	shade.Parent = parent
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

-- A slab: misty stone you can just see through, in the original's thick
-- brass frame, with a soft shadow under it.
function Ui.slab(parent: GuiObject, edge: Color3?)
	Ui.corner(parent, 9)
	if parent.BackgroundTransparency == 0 then
		parent.BackgroundTransparency = 0.14
	end
	framed(parent, edge or Ui.colors.panelEdge, 5)
	sheen(parent, 178)
	frost(parent)
	local shadow = Instance.new("UIShadow")
	shadow.BlurRadius = UDim.new(0, 12)
	shadow.Offset = UDim2.fromOffset(0, 5)
	shadow.Color = Color3.fromHex("040504")
	shadow.Transparency = 0.45
	shadow.ShowBehindParent = false
	shadow.Parent = parent
end

-- The brass pins in a large slab's corners. Not for a slab with a list in
-- it: the list would lay them out as rows.
function Ui.pins(parent: GuiObject)
	for x = 0, 1 do
		for y = 0, 1 do
			local at = UDim2.new(x, 15 - 30 * x, y, 15 - 30 * y)
			Ui.circle(parent, Vector2.zero, 3.6, Color3.fromHex("1d211d"), { Position = at, ZIndex = 2 })
			Ui.circle(parent, Vector2.zero, 2.6, Ui.colors.panelEdge, { Position = at, ZIndex = 2 })
		end
	end
end

-- A card set into a slab: darker glass in a thin double border.
function Ui.inset(parent: GuiObject, edge: Color3?, strong: boolean?)
	Ui.corner(parent, 7)
	framed(parent, edge or Color3.fromHex("6f6a55"), if strong then 4 else 2)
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
		TweenService:Create(effect, TweenInfo.new(0.18), { Size = 16 }):Play()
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
	label.TextSize = want
	label.TextStrokeColor3 = OUTLINE
	label.TextStrokeTransparency = 0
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

function Ui.button(parent: Instance, text: string, color: Color3?, props: { [string]: any }?): TextButton
	local b = Instance.new("TextButton")
	b.AutoButtonColor = true
	b.BackgroundColor3 = color or Ui.colors.primary
	b.Font = Ui.font
	b.TextSize = 22
	b.TextColor3 = if color then Ui.colors.text else Ui.colors.gold
	b.Text = text
	b.Size = UDim2.fromOffset(220, 48)
	local pad = Instance.new("UIPadding") -- the words stay off the frame
	pad.PaddingLeft = UDim.new(0, 8)
	pad.PaddingRight = UDim.new(0, 8)
	pad.Parent = b
	if props then
		for k, v in props do
			(b :: any)[k] = v
		end
	end
	Ui.corner(b, 7)
	framed(b, if color then Ui.colors.panelEdge else Ui.colors.gold, 3)
	sheen(b, 200)
	Ui.sizeText(b, b.TextSize)
	b.Parent = parent
	return b
end

-- Marks a button as the one chosen of several, in the choice's own colour.
function Ui.choose(b: TextButton, color: Color3?)
	local gold = color or Ui.colors.gold
	b.BackgroundColor3 = Ui.colors.primary:Lerp(gold, 0.25)
	b.TextColor3 = Color3.fromHex("fff2cd")
	for _, s in b:GetChildren() do
		if s:IsA("UIStroke") and s.ZIndex < 3 then
			s.Color = gold
		end
	end
end

return Ui
