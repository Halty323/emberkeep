-- Draws the game's screens without Studio, so a change to their look can be
-- seen before it is published:
--
--     lune run tools/preview.luau <scene> <width> <height> <out.json>
--     node tools/preview.js <out.json> <out.png> [background.png]
--
-- (from the roblox/ folder; preview.js needs Playwright and the npm packages
-- @fontsource/source-sans-pro, merriweather and fredoka-one, see there).
-- The scenes are at the end of this file. It runs the real client modules
-- the way tests/screens.luau does, works out where everything lands with
-- tests/layout.luau, and writes down what to paint.

local fs = require("@lune/fs")
local luau = require("@lune/luau")
local process = require("@lune/process")
local roblox = require("@lune/roblox")
local serde = require("@lune/serde")

local scene, W, H, out = process.args[1], tonumber(process.args[2]), tonumber(process.args[3]), process.args[4]
assert(scene and W and H and out, "usage: preview.luau <scene> <width> <height> <out.json>")

local Layout = require("../tests/layout")

-- The stand-in for Roblox's client is the screen tests': everything above
-- their first test, with what a preview needs handed back.
local source = fs.readFile("tests/screens.luau")
local cut = assert(string.find(source, "-- Tests %-%-%-"), "tests/screens.luau has no Tests heading")
local rig = luau.load(
	string.sub(source, 1, cut - 1)
		.. "\nreturn { newClient = newClient, stateOf = stateOf, signalOf = signalOf, clock = clock, layOut = layOut }",
	{
		debugName = "screens",
		environment = {
			require = function(path)
				return (require :: any)(if path == "./layout" then "../tests/layout" else path)
			end,
		},
		injectGlobals = true,
	}
)()

local rects: { [any]: Layout.Rect } = {}

-- Writing down what to paint -------------------------------------------------------------

local function hex(c): string
	return string.format("%d,%d,%d", math.round(c.R * 255), math.round(c.G * 255), math.round(c.B * 255))
end

local function gradientOf(item)
	local g = item:FindFirstChildOfClass("UIGradient")
	if not g or not g.Enabled then
		return nil
	end
	local color, alpha = {}, {}
	for _, k in g.Color.Keypoints do
		table.insert(color, { k.Time, k.Value.R, k.Value.G, k.Value.B })
	end
	for _, k in g.Transparency.Keypoints do
		table.insert(alpha, { k.Time, k.Value })
	end
	return { type = g.Type.Name, color = color, alpha = alpha, rotation = g.Rotation, x = g.Offset.X, y = g.Offset.Y, scale = g.Scale }
end

local paint = {}
local function write(item, clip, rot, alpha)
	if not item.Visible then
		return
	end
	local r = rects[item]
	if not r then
		return
	end
	local entry: any = {
		x = r.x,
		y = r.y,
		w = r.w,
		h = r.h,
		s = r.scale,
		rot = rot + item.Rotation,
		clip = clip,
		class = item.ClassName,
		name = item.Name,
		alpha = alpha,
		bg = hex(item.BackgroundColor3),
		bt = item.BackgroundTransparency,
		gradient = gradientOf(item),
		strokes = {},
	}
	local corner = item:FindFirstChildOfClass("UICorner")
	if corner then
		entry.radius = corner.CornerRadius.Scale * math.min(r.w, r.h) + corner.CornerRadius.Offset * r.scale
	end
	for _, s in item:GetChildren() do
		if s:IsA("UIStroke") and s.Enabled then
			table.insert(entry.strokes, {
				color = hex(s.Color),
				t = s.Transparency,
				thick = s.Thickness * r.scale,
				inner = s.BorderStrokePosition.Name,
				offset = s.BorderOffset.Offset * r.scale,
				z = s.ZIndex,
				gradient = gradientOf(s),
				text = s.ApplyStrokeMode.Name == "Contextual" and item:IsA("TextLabel"),
			})
		elseif s:IsA("UIShadow") and s.Enabled then
			entry.shadow = {
				blur = s.BlurRadius.Offset * r.scale,
				x = s.Offset.X.Offset * r.scale,
				y = s.Offset.Y.Offset * r.scale,
				color = hex(s.Color),
				t = s.Transparency,
				spread = s.Spread.X.Offset * r.scale,
			}
		end
	end
	table.sort(entry.strokes, function(a, b)
		return a.z < b.z
	end)
	if r.text then
		local font = Layout.fontOf(item)
		entry.text = {
			lines = r.text.lines,
			size = r.text.size,
			em = r.text.size / font.line,
			asc = font.asc * r.text.size / font.line,
			font = item.Font.Name,
			color = if item:IsA("TextBox") and item.Text == "" then hex(item.PlaceholderColor3) else hex(item.TextColor3),
			t = item.TextTransparency,
			stroke = hex(item.TextStrokeColor3),
			st = item.TextStrokeTransparency,
			ax = item.TextXAlignment.Name,
			ay = item.TextYAlignment.Name,
			shown = item.MaxVisibleGraphemes,
		}
		local p = item:FindFirstChildOfClass("UIPadding")
		if p then
			entry.pad = {
				p.PaddingLeft.Offset * r.scale,
				p.PaddingTop.Offset * r.scale,
				p.PaddingRight.Offset * r.scale,
				p.PaddingBottom.Offset * r.scale,
			}
		end
	end
	table.insert(paint, entry)
	local inner = clip
	if item.ClipsDescendants or item:IsA("ScrollingFrame") or item:IsA("CanvasGroup") then
		local x0, y0, x1, y1 = r.x, r.y, r.x + r.w, r.y + r.h
		if clip then
			x0, y0, x1, y1 = math.max(x0, clip[1]), math.max(y0, clip[2]), math.min(x1, clip[3]), math.min(y1, clip[4])
		end
		inner = { x0, y0, x1, y1 }
	end
	local kids = {}
	for i, child in item:GetChildren() do
		if child:IsA("GuiObject") then
			table.insert(kids, { child, child.ZIndex, i })
		end
	end
	table.sort(kids, function(a, b)
		return if a[2] ~= b[2] then a[2] < b[2] else a[3] < b[3]
	end)
	local through = if item:IsA("CanvasGroup") then alpha * (1 - item.GroupTransparency) else alpha
	for _, kid in kids do
		write(kid[1], inner, rot + item.Rotation, through)
	end
end

-- Scenes -----------------------------------------------------------------------------------

local scenes = require("./preview_scenes")
local build = assert(scenes[scene], `no scene called {scene}`)
local client = build(rig, W, H)

-- The words over a button follow its Text by a signal Lune does not have.
local function follow()
	for _, item in client.gui:GetDescendants() do
		local words = item:IsA("TextButton") and item:FindFirstChild("Words")
		if words then
			words.Text, words.TextColor3 = item.Text, item.TextColor3
		end
	end
end

local rendered = rig.signalOf(client.root, "rendered")
local seconds = tonumber(process.args[5]) or 3
for _ = 1, 8 do
	follow()
	rects = rig.layOut(client.gui, W, H)
	rendered.fire(seconds / 8)
end
follow()
rects = rig.layOut(client.gui, W, H)

local screens = {}
for i, gui in client.gui:GetChildren() do
	if gui:IsA("ScreenGui") and gui.Enabled then
		table.insert(screens, { gui, gui.DisplayOrder, i })
	end
end
table.sort(screens, function(a, b)
	return if a[2] ~= b[2] then a[2] < b[2] else a[3] < b[3]
end)
for _, entry in screens do
	for _, child in entry[1]:GetChildren() do
		if child:IsA("GuiObject") then
			write(child, nil, 0, 1)
		end
	end
end
local blur = client.lighting:FindFirstChildOfClass("BlurEffect")
fs.writeFile(out, serde.encode("json", { w = W, h = H, blur = if blur and blur.Enabled then blur.Size else 0, items = paint }))
process.exit(0) -- the screens keep loops of their own running
