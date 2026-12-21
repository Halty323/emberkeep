--!strict
-- Small helpers for building the interface in code, after the Godot game's
-- scripts/ui.gd: parchment ink on small slabs of mossy stone edged in old
-- brass, diamonds for hearts and relics, and quiet round touch rings.

local Players = game:GetService("Players")
local Workspace = game:GetService("Workspace")

local Ui = {}

Ui.colors = {
	panel = Color3.fromHex("42433a"),
	panelEdge = Color3.fromHex("a18c62"),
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

function Ui.scale(): number
	local view = Workspace.CurrentCamera.ViewportSize
	return math.clamp(math.min(view.X / 1280, view.Y / 720), 0.55, 1)
end

function Ui.fit(object: GuiObject): UIScale
	local s = Instance.new("UIScale")
	s.Scale = Ui.scale()
	s.Parent = object
	table.insert(scales, s)
	return s
end

-- Menus need to stay readable and easy to tap on a phone, so they scale
-- to fit their own size on screen, and never below `low`.
local fitted: { { scale: UIScale, w: number, h: number, low: number } } = {}

local function fitValue(w: number, h: number, low: number): number
	local view = Workspace.CurrentCamera.ViewportSize
	return math.clamp(math.min(view.X / w, view.Y / h, 1), low, 1)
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

-- A HUD slab: rounded stone with a brass edge, lit from above.
function Ui.slab(parent: GuiObject, edge: Color3?)
	Ui.corner(parent, 8)
	Ui.stroke(parent, edge, 1.5)
	local shade = Instance.new("UIGradient")
	shade.Rotation = 90
	shade.Color = ColorSequence.new(Color3.fromRGB(255, 252, 240), Color3.fromRGB(150, 150, 140))
	shade.Parent = parent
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

function Ui.text(parent: Instance, text: string, size: number, color: Color3?, props: { [string]: any }?): TextLabel
	local t = Instance.new("TextLabel")
	t.BackgroundTransparency = 1
	t.Font = Ui.font
	t.TextSize = size
	t.TextColor3 = color or Ui.colors.text
	t.Text = text
	t.TextXAlignment = Enum.TextXAlignment.Left
	t.Size = UDim2.new(1, 0, 0, size + 4)
	if props then
		for k, v in props do
			(t :: any)[k] = v
		end
	end
	t.Parent = parent
	return t
end

function Ui.button(parent: Instance, text: string, color: Color3?, props: { [string]: any }?): TextButton
	local b = Instance.new("TextButton")
	b.AutoButtonColor = true
	b.BackgroundColor3 = color or Color3.fromHex("5a4a32")
	b.Font = Ui.font
	b.TextSize = 22
	b.TextColor3 = Ui.colors.text
	b.Text = text
	b.Size = UDim2.fromOffset(220, 48)
	Ui.corner(b, 8)
	Ui.stroke(b, Ui.colors.panelEdge, 1.5)
	local shade = Instance.new("UIGradient")
	shade.Rotation = 90
	shade.Color = ColorSequence.new(Color3.new(1, 1, 1), Color3.fromRGB(175, 165, 155))
	shade.Parent = b
	if props then
		for k, v in props do
			(b :: any)[k] = v
		end
	end
	b.Parent = parent
	return b
end

return Ui
