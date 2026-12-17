--!strict
-- Small helpers for building the interface in code: warm parchment text on
-- dark stone slabs edged in old brass, after the Godot game's HUD slab.

local Players = game:GetService("Players")

local Ui = {}

Ui.colors = {
	panel = Color3.fromHex("1f1d1b"),
	panelEdge = Color3.fromHex("8a7752"),
	text = Color3.fromHex("f3e9d6"),
	muted = Color3.fromHex("b3a68e"),
	warm = Color3.fromHex("ffc27f"),
	gold = Color3.fromHex("ffd47e"),
	heart = Color3.fromHex("e8524a"),
	heartEmpty = Color3.fromHex("4a2e2a"),
	danger = Color3.fromHex("e0a18b"),
}

-- Clean sans like the original's Open Sans, rather than a cartoon face.
Ui.font = Enum.Font.GothamBold
Ui.bodyFont = Enum.Font.Gotham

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
	shade.Color = ColorSequence.new(Color3.new(1, 1, 1), Color3.fromRGB(160, 155, 150))
	shade.Parent = parent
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
	b.BackgroundColor3 = color or Color3.fromHex("6b3f22")
	b.Font = Ui.font
	b.TextSize = 22
	b.TextColor3 = Ui.colors.text
	b.Text = text
	b.Size = UDim2.fromOffset(220, 48)
	Ui.corner(b, 8)
	Ui.stroke(b, Ui.colors.warm, 1.5)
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
