--!nonstrict
-- The light on the interface. In the original every panel is a slab of stone
-- lit by the same lanterns that light the room (shaders/ui_stone.gdshader
-- and ui.gd's sync_lighting), which is why its menus belong to the dungeon
-- instead of lying on top of it. This is that light for Roblox: the lanterns
-- nearest the camera are found on the screen, and each piece of stone they
-- reach gets a warm pool, a radial gradient centred where the lantern is.
--
-- Three more lights reach the stone:
--   the cursor (or a fingertip), a small flame that warms what it is over;
--   the hearth emblem of a menu, so an open menu always has a light;
--   and when a menu opens its stone kindles from dark, top to bottom.
--
-- Ui.slab, Ui.inset and Ui.button register their stone here; nothing else
-- needs to know. Colours are worked out once per change, not every frame.

local GuiService = game:GetService("GuiService")
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local Lamplight = {}

-- Unlit stone: dim, and a little cool, as the original's key light leaves it.
local AMBIENT = Vector3.new(0.68, 0.71, 0.72)
local BRIGHTEST = 1.9 -- a light never washes out the words on the stone
local MAX_LAMPS = 6
local STEP = if UserInputService.TouchEnabled then 1 / 20 else 1 / 30 -- a phone has less to spare
local WARM = Vector3.new(1.12, 0.66, 0.34)

-- How far along the pool's radius each colour is worked out, and how much
-- light is left there.
local STOPS = { 0, 0.18, 0.36, 0.56, 0.78, 1 }

-- Round gradients are new to Roblox (2026). On a client without them stone
-- is lit from above, and nothing breaks.
Lamplight.round = pcall(function()
	local g = Instance.new("UIGradient")
	g.Type = Enum.GradientType.Radial
	g.Scale = 1
	g.TileMode = Enum.GradientTileMode.Clamp
end)

type Lamp = { x: number, y: number, reach: number, energy: number, color: Vector3, bulb: any?, seed: number }
type Rim = { stroke: UIStroke, color: Color3, gradient: UIGradient, low: number, gain: number }
type Stone = {
	object: GuiObject,
	base: Color3,
	rims: { Rim },
	gradient: UIGradient?, -- none on a face that carries words: it would tint them
	lively: boolean, -- flickers with its lamp
	lamp: Lamp?, -- the light on it now
	wanted: Lamp?, -- the one that should be: it fades over
	strength: number,
	over: boolean, -- under the cursor
	down: boolean,
	warmth: number,
	sunk: number,
	screen: any?,
	scroll: any?,
	shown: boolean,
	drawn: { number }?,
	since: number?, -- when the menu it is in opened
	fresh: boolean, -- not lit yet
}

local stones: { [GuiObject]: Stone } = {}
local bulbs: { [any]: number } = {}
local lamps: { Lamp } = {}
local hearths: { [any]: Lamp } = {} -- a menu's own light, by its ScreenGui
local kindled: { [any]: number } = {} -- when a menu, or a part of one, last opened
local pointer: Lamp = { x = 0, y = 0, reach = 170, energy = 0.62, color = WARM, seed = 0 }
local origin = Vector2.zero -- where the screen's corner is, in AbsolutePosition's terms
local probe: Frame? = nil
local clock = 0
local sinceStep, sinceLook = 0, 1
local seeds = 0

local function smooth(t: number): number
	t = math.clamp(t, 0, 1)
	return t * t * (3 - 2 * t)
end

-- A lantern never burns quite evenly.
local function flicker(lamp: Lamp): number
	local t = clock + lamp.seed
	return 1 + 0.05 * math.sin(t * 7.3) + 0.04 * math.sin(t * 12.7 + 1.3) + 0.03 * math.sin(t * 2.1)
end

-- The stone's colour under this much light.
local function lit(base: Color3, ambient: Vector3, light: Vector3, much: number): (number, number, number)
	return math.min(1, base.R * math.min(BRIGHTEST, ambient.X + light.X * much)),
		math.min(1, base.G * math.min(BRIGHTEST, ambient.Y + light.Y * much)),
		math.min(1, base.B * math.min(BRIGHTEST, ambient.Z + light.Z * much))
end

-- A gradient can only darken the colour under it. So the piece takes the
-- colour of its brightest point, and the gradient takes light away from there.
local function pool(base: Color3, ambient: Vector3, light: Vector3, much: number): (Color3, ColorSequence)
	local r, g, b = lit(base, ambient, light, much)
	local keys = {}
	for i, t in STOPS do
		local r2, g2, b2 = lit(base, ambient, light, much * (1 - t) * (1 - t))
		keys[i] = ColorSequenceKeypoint.new(t, Color3.new(r2 / math.max(r, 1e-3), g2 / math.max(g, 1e-3), b2 / math.max(b, 1e-3)))
	end
	return Color3.new(r, g, b), ColorSequence.new(keys)
end

-- With no lamp near, stone is lit from above.
local function plain(base: Color3, ambient: Vector3, low: number): (Color3, ColorSequence)
	local r, g, b = lit(base, ambient * 1.06, Vector3.zero, 0)
	return Color3.new(r, g, b), ColorSequence.new(Color3.new(1, 1, 1), Color3.new(low, low, low))
end

local function paint(stone: Stone, x: number, y: number, w: number, h: number, ambientScale: number)
	local lamp = stone.lamp
	local much = stone.strength
	local ambient = AMBIENT * ambientScale
	local function apply(gradient: UIGradient, target: any, property: string, base: Color3, low: number, gain: number)
		if not lamp or much < 0.02 or not Lamplight.round then
			local color, sequence = plain(base, ambient, low)
			target[property] = color
			gradient.Rotation = 90
			gradient.Offset = Vector2.zero
			if Lamplight.round then
				gradient.Type = Enum.GradientType.Linear
				gradient.Scale = 1
			end
			gradient.Color = sequence
			return
		end
		local color, sequence = pool(base, ambient, lamp.color, much * gain)
		target[property] = color
		gradient.Type = Enum.GradientType.Radial
		gradient.Rotation = 0
		gradient.Color = sequence
		local dx, dy = lamp.x - (x + w / 2), lamp.y - (y + h / 2)
		local turn = math.rad(stone.object.Rotation)
		if turn ~= 0 then
			dx, dy = dx * math.cos(turn) + dy * math.sin(turn), dy * math.cos(turn) - dx * math.sin(turn)
		end
		gradient.Offset = Vector2.new(dx / math.max(1, w), dy / math.max(1, h))
		gradient.Scale = math.max(0.01, lamp.reach / math.max(1, (w + h) / 4))
	end
	if stone.gradient then
		apply(stone.gradient, stone.object, "BackgroundColor3", stone.base, 0.86, 1)
	else
		stone.object.BackgroundColor3 = plain(stone.base, ambient, 1)
	end
	for _, rim in stone.rims do
		-- The bevel faces the light, so it catches more of it than the face.
		apply(rim.gradient, rim.stroke, "Color", rim.color, rim.low, rim.gain)
	end
end

-- Finding the lights ------------------------------------------------------------------

local function bulbPosition(bulb: any): Vector3?
	local holder = bulb.Parent
	if not holder then
		return nil
	elseif holder:IsA("BasePart") then
		return holder.CFrame.Position
	elseif holder:IsA("Attachment") then
		return holder.WorldPosition
	end
	return nil
end

-- Where a light shows on the screen, how wide its glow is there and how
-- strong. Nothing for one behind the camera.
local function see(bulb: any, lamp: Lamp): boolean
	local camera = Workspace.CurrentCamera
	local at = bulbPosition(bulb)
	if not camera or not at or not bulb.Enabled or bulb.Brightness <= 0 then
		return false
	end
	local spot = camera:WorldToViewportPoint(at)
	if spot.Z < 1 then
		return false
	end
	local view = camera.ViewportSize
	local focal = view.Y / 2 / math.tan(math.rad(camera.FieldOfView / 2))
	lamp.x, lamp.y = spot.X, spot.Y
	lamp.reach = math.clamp(bulb.Range * focal / spot.Z * 1.15, 60, math.max(view.X, view.Y) * 0.75)
	lamp.energy = math.min(1.15, bulb.Brightness * 0.62) * math.clamp(70 / spot.Z, 0.3, 1)
	local c = bulb.Color
	-- Deeper than the bulb itself: on grey-green stone a pale light reads as
	-- olive, and the original's reads as fire.
	lamp.color = Vector3.new(c.R * 1.12, c.G ^ 1.7, c.B ^ 1.9)
	return true
end

-- The few lights that matter most to the screen just now.
local function choose()
	local camera = Workspace.CurrentCamera
	if not camera then
		return
	end
	local view = camera.ViewportSize
	local found = {}
	for bulb, seed in bulbs do
		if bulb.Range >= 7 then
			local lamp: Lamp = { x = 0, y = 0, reach = 0, energy = 0, color = WARM, bulb = bulb, seed = seed }
			if see(bulb, lamp) then
				local outX = math.max(0, -lamp.x, lamp.x - view.X)
				local outY = math.max(0, -lamp.y, lamp.y - view.Y)
				local left = 1 - math.sqrt(outX * outX + outY * outY) / lamp.reach
				if left > 0 then
					table.insert(found, { lamp = lamp, score = lamp.energy * lamp.reach * left })
				end
			end
		end
	end
	table.sort(found, function(a, b)
		return a.score > b.score
	end)
	-- A light that stays keeps its table, so stones do not let go of it.
	local before = {}
	for _, lamp in lamps do
		before[lamp.bulb] = lamp
	end
	lamps = {}
	for i = 1, math.min(MAX_LAMPS, #found) do
		local lamp = found[i].lamp
		table.insert(lamps, before[lamp.bulb] or lamp)
	end
end

-- Lighting the stones -----------------------------------------------------------------

local function reachOf(lamp: Lamp, x: number, y: number, w: number, h: number): number
	local dx = lamp.x - math.clamp(lamp.x, x, x + w)
	local dy = lamp.y - math.clamp(lamp.y, y, y + h)
	local left = 1 - math.sqrt(dx * dx + dy * dy) / lamp.reach
	return if left > 0 then lamp.energy * left * left else 0
end

local function best(stone: Stone, x: number, y: number, w: number, h: number): Lamp?
	if stone.over then
		return pointer
	end
	local pick, most = nil, 0.02
	for _, lamp in lamps do
		local much = reachOf(lamp, x, y, w, h)
		if lamp == stone.lamp then
			much *= 1.25 -- not back and forth between two alike
		end
		if much > most then
			pick, most = lamp, much
		end
	end
	local hearth = hearths[stone.screen]
	if hearth and reachOf(hearth, x, y, w, h) * (if hearth == stone.lamp then 1.25 else 1) > most then
		pick = hearth
	end
	return pick
end

-- Whether a piece is on the screen at all: shown, and not scrolled away.
local function onScreen(stone: Stone): boolean
	local item: any = stone.object
	stone.scroll = nil
	stone.since = nil
	while item and item:IsA("GuiObject") do
		if not item.Visible then
			return false
		end
		if item:IsA("ScrollingFrame") and not stone.scroll then
			stone.scroll = item
		end
		stone.since = stone.since or kindled[item]
		item = item.Parent
	end
	stone.screen = item
	stone.since = stone.since or kindled[item]
	return item ~= nil and item:IsA("ScreenGui") and item.Enabled
end

local function light(stone: Stone, look: boolean, dt: number)
	if look then
		stone.shown = onScreen(stone)
	end
	if not stone.shown then
		stone.drawn = nil
		return
	end
	local object = stone.object
	local at, size = object.AbsolutePosition - origin, object.AbsoluteSize
	local x, y, w, h = at.X, at.Y, size.X, size.Y
	if stone.scroll then
		local top, tall = stone.scroll.AbsolutePosition - origin, stone.scroll.AbsoluteSize
		if y > top.Y + tall.Y or y + h < top.Y or x > top.X + tall.X or x + w < top.X then
			return
		end
	end
	if look or stone.over ~= (stone.wanted == pointer) then
		stone.wanted = best(stone, x, y, w, h)
	end
	local wanted = stone.wanted
	local quick = math.min(1, dt * (if stone.over or stone.lamp == pointer then 22 else 9))
	if stone.fresh then
		quick, stone.fresh = 1, false -- a rebuilt list must not blink
	end
	if wanted ~= stone.lamp and stone.strength > 0.03 then
		stone.strength -= stone.strength * quick -- one light goes before the next comes
	else
		stone.lamp = wanted
		local target = 0
		if wanted then
			target = if wanted == pointer then pointer.energy else reachOf(wanted, x, y, w, h)
			-- The pool is as strong at its middle as the lamp is, wherever
			-- the stone is: how far away it is shows by itself.
			target = if target > 0 then (wanted :: Lamp).energy else 0
			if stone.lively and wanted ~= pointer then
				target *= flicker(wanted :: Lamp)
			end
		end
		stone.strength += (target - stone.strength) * quick
	end
	stone.warmth += ((if stone.over then 1 else 0) - stone.warmth) * math.min(1, dt * 16)
	stone.sunk += ((if stone.down then 1 else 0) - stone.sunk) * math.min(1, dt * 30)
	local bright = (1 + 0.24 * stone.warmth) * (1 - 0.3 * stone.sunk)
	-- An opening menu kindles, its top first.
	local since = stone.since
	if since then
		local view = Workspace.CurrentCamera.ViewportSize
		bright *= 0.3 + 0.7 * smooth((clock - since - 0.22 * math.clamp((y + h / 2) / view.Y, 0, 1)) / 0.34)
	end
	local lamp = stone.lamp
	local now = {
		x,
		y,
		w,
		h,
		if lamp then lamp.x else 0,
		if lamp then lamp.y else 0,
		if lamp then lamp.reach else 0,
		stone.strength * 90,
		bright * 120,
	}
	local drawn = stone.drawn
	local moved = drawn == nil
	for i, value in now do
		if drawn and math.abs(value - drawn[i]) > 1 then
			moved = true
			break
		end
	end
	if moved then
		stone.drawn = now
		paint(stone, x, y, w, h, bright)
	end
end

function Lamplight.step(dt: number)
	clock += dt
	sinceStep += dt
	sinceLook += dt
	if sinceStep < STEP then
		return
	end
	local passed = sinceStep
	sinceStep = 0
	local look = sinceLook > 0.2
	if probe then
		origin = probe.AbsolutePosition
	end
	if look then
		sinceLook = 0
		choose()
	end
	for _, lamp in lamps do
		if not see(lamp.bulb, lamp) then
			lamp.energy = 0
		end
	end
	for _, hearth in hearths do
		local emblem = (hearth :: any).emblem
		local at, size = emblem.AbsolutePosition - origin, emblem.AbsoluteSize
		hearth.x, hearth.y = at.X + size.X / 2, at.Y + size.Y / 2
		hearth.reach = Workspace.CurrentCamera.ViewportSize.Y * (hearth :: any).wide
	end
	local chosen = GuiService.SelectedObject
	if chosen then
		local at, size = chosen.AbsolutePosition - origin, chosen.AbsoluteSize
		pointer.x, pointer.y = at.X + size.X / 2, at.Y + size.Y / 2
	else
		local mouse = UserInputService:GetMouseLocation()
		pointer.x, pointer.y = mouse.X, mouse.Y
	end
	pointer.reach = math.max(90, Workspace.CurrentCamera.ViewportSize.Y * 0.24)
	for object, stone in stones do
		if object.Parent == nil then
			stones[object] = nil
		else
			light(stone, look, passed)
		end
	end
end

-- What the interface asks for ----------------------------------------------------------

-- Makes a piece stone: its face, and the strokes of its frame. Each stroke
-- comes with how dark it gets toward the bottom and how well it catches light.
function Lamplight.stone(object: GuiObject, rims: { { stroke: UIStroke, low: number, gain: number } }, lively: boolean)
	local gradient: UIGradient? = nil
	local written = object:IsA("TextBox")
		or ((object:IsA("TextButton") or object:IsA("TextLabel")) and object.Text ~= "" and object.TextTransparency < 1)
	if not written then
		local made = Instance.new("UIGradient")
		if Lamplight.round then
			made.TileMode = Enum.GradientTileMode.Clamp
		end
		made.Parent = object
		gradient = made
	end
	local stone: Stone = {
		object = object,
		base = object.BackgroundColor3,
		rims = {},
		gradient = gradient,
		lively = lively,
		lamp = nil,
		wanted = nil,
		strength = 0,
		over = false,
		down = false,
		warmth = 0,
		sunk = 0,
		shown = false,
		fresh = true,
	}
	for _, rim in rims do
		local g = Instance.new("UIGradient")
		if Lamplight.round then
			g.TileMode = Enum.GradientTileMode.Clamp
		end
		g.Parent = rim.stroke
		table.insert(stone.rims, { stroke = rim.stroke, color = rim.stroke.Color, gradient = g, low = rim.low, gain = rim.gain })
	end
	stones[object] = stone
	-- As it looks until its first light: a new piece is never blank.
	paint(stone, 0, 0, 100, 100, 1)
	stone.shown = true
	sinceLook, sinceStep = 1, STEP
end

function Lamplight.isStone(object: Instance): boolean
	return stones[object :: any] ~= nil
end

-- The stone's own colour, whatever light is on it.
function Lamplight.baseOf(object: GuiObject): Color3
	local stone = stones[object]
	return if stone then stone.base else object.BackgroundColor3
end

-- Another colour of stone, and of frame: `edge` is given each rim's index.
function Lamplight.recolor(object: GuiObject, base: Color3, edge: ((number) -> Color3)?)
	local stone = stones[object]
	if not stone then
		object.BackgroundColor3 = base
		return
	end
	stone.base = base
	stone.drawn = nil
	if edge then
		for i, rim in stone.rims do
			rim.color = edge(i)
		end
	end
	local at, size = Vector2.zero, Vector2.new(100, 100)
	if stone.lamp then
		at, size = object.AbsolutePosition - origin, object.AbsoluteSize
	end
	paint(stone, at.X, at.Y, size.X, size.Y, 1)
end

-- Under the cursor, or not; pressed, or not.
function Lamplight.over(object: GuiObject, on: boolean)
	local stone = stones[object]
	if stone then
		stone.over = on
	end
end

function Lamplight.press(object: GuiObject, on: boolean)
	local stone = stones[object]
	if stone then
		stone.down = on
	end
end

-- A menu opens: its stone kindles, and its emblem is a light of its own,
-- `wide` as a share of the screen's height.
function Lamplight.kindle(screen: ScreenGui, emblem: GuiObject?, wide: number?)
	kindled[screen] = clock
	hearths[screen] = if emblem
		then { x = 0, y = 0, reach = 1, energy = 0.8, color = WARM, seed = 3, emblem = emblem, wide = wide or 0.55 } :: any
		else nil
	for _, stone in stones do
		if stone.screen == screen then
			stone.drawn = nil
		end
	end
	sinceLook = 1
end

-- A part of an open menu comes up from dark on its own: a tab's page.
function Lamplight.rekindle(part: GuiObject)
	kindled[part] = clock
	sinceLook = 1
end

function Lamplight.settle(screen: ScreenGui)
	hearths[screen] = nil
end

-- For the tests: how many pieces are lit, and by how many lights.
function Lamplight.count(): (number, number)
	local n = 0
	for _ in stones do
		n += 1
	end
	return n, #lamps
end

function Lamplight.start()
	local gui = Instance.new("ScreenGui")
	gui.Name = "EmberkeepLampProbe"
	gui.ResetOnSpawn = false
	gui.IgnoreGuiInset = true
	gui.DisplayOrder = -10
	gui.Parent = Players.LocalPlayer:WaitForChild("PlayerGui")
	local corner = Instance.new("Frame")
	corner.BackgroundTransparency = 1
	corner.Size = UDim2.fromScale(1, 1)
	corner.Parent = gui
	probe = corner
	local function add(item: Instance)
		if item:IsA("PointLight") then
			seeds += 1
			bulbs[item] = seeds * 1.7
		end
	end
	for _, item in Workspace:GetDescendants() do
		add(item)
	end
	Workspace.DescendantAdded:Connect(add)
	Workspace.DescendantRemoving:Connect(function(item)
		bulbs[item] = nil
	end)
	-- With a gamepad there is no cursor: what is chosen is what is lit.
	GuiService:GetPropertyChangedSignal("SelectedObject"):Connect(function()
		for object, stone in stones do
			stone.over = object == GuiService.SelectedObject
		end
	end)
	RunService.RenderStepped:Connect(Lamplight.step)
end

return Lamplight
