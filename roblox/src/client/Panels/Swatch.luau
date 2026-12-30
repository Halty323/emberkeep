--!nonstrict
-- A cosmetic's picture for the Satchel and the shops: lanterns and
-- familiars turn slowly in a little window, built by the same LookKit the
-- world uses; trails, skins, finishers, nameplates and titles are drawn
-- flat in their own colours.

local RunService = game:GetService("RunService")

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Cosmetics = require(Shared.Cosmetics)
local LookKit = require(Shared.LookKit)

local Ui = require(script.Parent.Parent.Ui)

local Swatch = {}

local C = Ui.colors

-- A shop's tile: four to a row of a panel. Its button goes under it.
Swatch.SHOP = Vector2.new(194, 188)
local spinning: { [Model]: { model: Model, camera: Camera, at: number } } = {}
local stepping = false

local function spin()
	if stepping then
		return
	end
	stepping = true
	RunService.RenderStepped:Connect(function()
		local t = os.clock()
		for model, s in spinning do
			if not model.Parent then
				spinning[model] = nil
			else
				model:PivotTo(CFrame.Angles(0, (t - s.at) * 0.8, 0))
			end
		end
	end)
end

local function viewport(parent: Instance, model: Model, distance: number): ViewportFrame
	local vp = Instance.new("ViewportFrame")
	vp.Size = UDim2.fromScale(1, 1)
	vp.BackgroundTransparency = 1
	vp.Ambient = Color3.fromHex("8a7a66")
	vp.LightColor = Color3.fromHex("ffe1b0")
	vp.LightDirection = Vector3.new(-1, -1, -1)
	vp.Parent = parent
	local camera = Instance.new("Camera")
	camera.FieldOfView = 30
	camera.CFrame = CFrame.lookAt(Vector3.new(0, distance * 0.3, -distance), Vector3.zero)
	camera.Parent = vp
	vp.CurrentCamera = camera
	model:PivotTo(CFrame.new())
	model.Parent = vp
	spinning[model] = { model = model, camera = camera, at = os.clock() }
	spin()
	return vp
end

-- A finisher, caught halfway: each style has its own shape.
local function finisher(holder: Frame, style: string?, color: Color3)
	local function at(x: number, y: number): { [string]: any }
		return { AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.new(0.5, x, 0.5, y), BackgroundColor3 = color }
	end
	if style == "wisps" then
		for i, spot in { { -30, 18, 5 }, { -14, -8, 8 }, { 4, 22, 6 }, { 16, -20, 7 }, { 32, 6, 5 } } do
			Ui.circle(holder, Vector2.zero, spot[3] + 5, color, {
				Position = UDim2.new(0.5, spot[1], 0.5, spot[2]),
				BackgroundTransparency = 0.7,
			})
			Ui.circle(holder, Vector2.zero, spot[3] - 1, color, { Position = UDim2.new(0.5, spot[1], 0.5, spot[2]), ZIndex = 1 + i })
		end
		return
	elseif style == "wave" then
		for i, radius in { 12, 24, 36 } do
			local ring = Ui.circle(holder, Vector2.zero, radius, color, {
				Position = UDim2.fromScale(0.5, 0.5),
				BackgroundTransparency = 1,
			})
			Ui.stroke(ring, color, 5 - i)
		end
		return
	elseif style == "runes" then
		for i = 1, 5 do
			local a = i / 5 * math.pi * 2 - math.pi / 2
			local rune = Ui.frame(holder, at(math.cos(a) * 26, math.sin(a) * 26))
			rune.Size = UDim2.fromOffset(12, 12)
			rune.Rotation = 45
			rune.BackgroundTransparency = 0.6
			Ui.stroke(rune, color, 2)
		end
		Ui.circle(holder, Vector2.zero, 6, color, { Position = UDim2.fromScale(0.5, 0.5) })
		return
	elseif style == "shatter" then
		for i, spot in { { -26, -14, 20 }, { -8, 16, 14 }, { 6, -20, 16 }, { 22, 10, 22 }, { -30, 14, 10 }, { 34, -16, 10 }, { 0, 0, 12 } } do
			local shard = Ui.frame(holder, at(spot[1], spot[2]))
			shard.Size = UDim2.fromOffset(spot[3], spot[3] * 0.55)
			shard.Rotation = i * 53
			shard.BackgroundTransparency = 0.15 + (i % 3) * 0.15
		end
		return
	end
	for i = 1, 8 do
		local a = i / 8 * math.pi * 2
		local ray = Ui.frame(holder, at(math.cos(a) * 22, math.sin(a) * 22))
		ray.Size = UDim2.fromOffset(16, 4)
		ray.Rotation = math.deg(a)
		Ui.corner(ray, 2)
	end
	Ui.circle(holder, Vector2.zero, 10, color, { Position = UDim2.fromScale(0.5, 0.5) })
end

-- Draws `c` filling `parent` (a square frame).
function Swatch.draw(parent: GuiObject, c: Cosmetics.Cosmetic, dim: boolean?)
	local look = c.look
	local holder = Ui.frame(parent, { Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1 })
	if c.slot == "lantern" then
		viewport(holder, LookKit.lantern(look, false), 5.5)
	elseif c.slot == "familiar" then
		local model = LookKit.familiar(look)
		viewport(holder, model, 5)
	elseif c.slot == "trail" then
		for i = 0, 2 do
			local streak = Ui.frame(holder, {
				AnchorPoint = Vector2.new(0.5, 0.5),
				Position = UDim2.fromScale(0.5, 0.3 + i * 0.2),
				Size = UDim2.new(0.8 - i * 0.15, 0, 0, 8 + (look.width or 1.6) * 3),
				Rotation = -12,
				BackgroundColor3 = Color3.new(1, 1, 1),
			})
			Ui.corner(streak, 6)
			local g = Instance.new("UIGradient")
			g.Color = ColorSequence.new(Cosmetics.color(look.a, C.gold), Cosmetics.color(look.b, C.warm))
			g.Transparency = NumberSequence.new(0, 0.9)
			g.Parent = streak
		end
	elseif c.slot == "skin" then
		local accent = Cosmetics.color(look.accent, C.gold)
		local tail = Ui.frame(holder, {
			AnchorPoint = Vector2.new(1, 0.5),
			Position = UDim2.fromScale(0.62, 0.5),
			Size = UDim2.new(0.5, 0, 0, 14),
			BackgroundColor3 = Color3.new(1, 1, 1),
		})
		Ui.corner(tail, 7)
		local g = Instance.new("UIGradient")
		g.Color = ColorSequence.new(accent, C.warm)
		g.Transparency = NumberSequence.new(1, 0)
		g.Parent = tail
		Ui.circle(holder, Vector2.zero, 14, C.warm, { Position = UDim2.fromScale(0.66, 0.5) })
		for i = 1, 4 do
			local a = i * math.pi / 2 + 0.4
			Ui.circle(holder, Vector2.zero, 4, accent, {
				Position = UDim2.new(0.66, math.cos(a) * 24, 0.5, math.sin(a) * 24),
			})
		end
	elseif c.slot == "finisher" then
		local color = Cosmetics.color(look.color, C.gold)
		finisher(holder, look.style, color)
	elseif c.slot == "nameplate" then
		local plate = Ui.frame(holder, {
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromScale(0.5, 0.5),
			Size = UDim2.new(0.86, 0, 0, 30),
			BackgroundColor3 = Color3.fromHex("1c1712"),
			BackgroundTransparency = 0.2,
		})
		Ui.corner(plate, 6)
		Ui.stroke(plate, Cosmetics.color(look.edge, C.panelEdge), if look.glow then 2 else 1.5)
		Ui.text(plate, "Name", 18, Cosmetics.color(look.text, C.text), {
			Size = UDim2.fromScale(1, 1),
			TextXAlignment = Enum.TextXAlignment.Center,
			Font = Enum.Font.FredokaOne,
		})
	else
		Ui.text(holder, `"{c.name}"`, 18, Cosmetics.color(look.color, C.gold), {
			Size = UDim2.fromScale(1, 1),
			TextXAlignment = Enum.TextXAlignment.Center,
			TextWrapped = true,
			Font = Ui.headFont,
		})
	end
	if dim then
		local veil =
			Ui.frame(holder, { Size = UDim2.fromScale(1, 1), BackgroundColor3 = Color3.new(0, 0, 0), BackgroundTransparency = 0.45 })
		veil.ZIndex = 5
		Ui.text(veil, "LOCKED", 14, C.muted, {
			Size = UDim2.fromScale(1, 1),
			TextXAlignment = Enum.TextXAlignment.Center,
			ZIndex = 6,
		})
	end
	return holder
end

-- A tile: the picture, the name in its rarity's colour, and what it is.
-- Returns the tile's button so callers can wire it.
function Swatch.tile(parent: Instance, c: Cosmetics.Cosmetic, opts: { [string]: any }?): TextButton
	opts = opts or {}
	local tile = Instance.new("TextButton")
	tile.Text = ""
	tile.AutoButtonColor = false
	tile.BackgroundColor3 = C.shadow
	tile.BackgroundTransparency = 0.25
	tile.Size = UDim2.fromOffset(opts.width or 140, opts.height or 168)
	tile.LayoutOrder = opts.order or 0
	tile.Parent = parent
	local rarity = Cosmetics.RARITY_COLOR[c.rarity] or C.muted
	Ui.inset(tile, if opts.selected then C.gold else rarity, opts.selected)
	local pic = Ui.frame(tile, {
		Position = UDim2.fromOffset(10, 8),
		Size = UDim2.new(1, -20, 0, 86),
		BackgroundColor3 = Color3.fromHex("1c1712"),
		BackgroundTransparency = 0.4,
	})
	Ui.corner(pic, 4)
	Swatch.draw(pic, c, opts.locked)
	Ui.text(tile, c.name, 15, rarity, {
		Position = UDim2.fromOffset(8, 98),
		Size = UDim2.new(1, -16, 0, 20),
		TextXAlignment = Enum.TextXAlignment.Center,
		TextTruncate = Enum.TextTruncate.AtEnd,
	})
	Ui.text(tile, opts.sub or Cosmetics.kindText(c), 13, C.muted, {
		Position = UDim2.fromOffset(7, 119),
		Size = UDim2.new(1, -14, 1, -125),
		TextXAlignment = Enum.TextXAlignment.Center,
		TextYAlignment = Enum.TextYAlignment.Top,
		TextWrapped = true,
		Font = Ui.bodyFont,
	})
	if opts.fresh then
		Ui.circle(tile, Vector2.new(0, 0), 6, C.danger, { Position = UDim2.new(1, -10, 0, 10) })
	end
	if opts.onClick then
		Ui.touchable(tile)
		tile.Activated:Connect(opts.onClick)
	end
	return tile
end

-- A wrapping grid of tiles inside a card.
function Swatch.grid(parent: Instance, order: number, w: number?, h: number?): Frame
	local grid = Ui.frame(parent, {
		BackgroundTransparency = 1,
		Size = UDim2.new(1, 0, 0, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		LayoutOrder = order,
	})
	local layout = Instance.new("UIGridLayout")
	layout.CellSize = UDim2.fromOffset(w or 140, h or 168)
	layout.CellPadding = UDim2.fromOffset(8, 8)
	layout.SortOrder = Enum.SortOrder.LayoutOrder
	layout.Parent = grid
	return grid
end

return Swatch
