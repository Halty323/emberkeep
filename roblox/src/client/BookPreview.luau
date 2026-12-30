--!nonstrict
-- A small window in which a living spellbook is really cast, over and over,
-- at a few wax dummies: the proving ground the forge tested it on
-- (Shared/Proving), seen from above and a little from behind. The caster
-- stands at the left, so what a card shows is what the book will do.
--
-- Everything in the window is one of a few dozen frames used again and
-- again, so four books can be cast at once on a phone.

local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Forge = require(Shared.Forge)
local Proving = require(Shared.Proving)

local Ui = require(script.Parent.Ui)

local BookPreview = {}

local WHITE = Color3.new(1, 1, 1)
local WAX = Color3.fromHex("d9c49a")
local DARK = Color3.fromHex("12170f")
local EDGE = Color3.fromHex("6c6a52")
local AHEAD = 12.6 -- metres in view ahead of the caster
local TILT = 0.74 -- how much the slant of the view narrows the sides
local LEFT = 20

local windows = {}

-- Frames to draw with, taken in turn and hidden when a picture needs fewer.
local function newPen(holder: Frame, w: number, h: number)
	local touch = UserInputService.TouchEnabled
	local most = { dot = if touch then 60 else 110, ring = if touch then 12 else 20, bar = if touch then 20 else 36 }
	local pool = { dot = {}, ring = {}, bar = {} }
	local used = { dot = 0, ring = 0, bar = 0 }
	local pen = {}

	local function take(kind: string): any
		local n = used[kind] + 1
		if n > most[kind] then
			return nil
		end
		used[kind] = n
		local item = pool[kind][n]
		if not item then
			local f = Instance.new("Frame")
			f.Name = kind
			f.AnchorPoint = Vector2.new(0.5, 0.5)
			f.BorderSizePixel = 0
			item = { frame = f, shown = false }
			if kind ~= "bar" then
				Ui.corner(f, 999)
			end
			if kind == "ring" then
				f.BackgroundTransparency = 1
				local s = Instance.new("UIStroke")
				s.Thickness = 1.5
				s.Parent = f
				item.stroke = s
			end
			f.Parent = holder
			pool[kind][n] = item
		end
		if not item.shown then
			item.shown = true
			item.frame.Visible = true
		end
		return item
	end

	function pen.dot(x: number, y: number, r: number, color: Color3, faint: number, z: number)
		if x < -r or y < -r or x > w + r or y > h + r then
			return
		end
		local item = take("dot")
		if item then
			local f = item.frame
			f.Position = UDim2.fromOffset(x, y)
			f.Size = UDim2.fromOffset(r * 2, r * 2)
			f.BackgroundColor3 = color
			f.BackgroundTransparency = faint
			f.ZIndex = z
		end
	end
	function pen.ring(x: number, y: number, r: number, color: Color3, faint: number, z: number)
		local item = take("ring")
		if item then
			local f = item.frame
			f.Position = UDim2.fromOffset(x, y)
			-- The floor is seen at a slant, so a ring on it is flat.
			f.Size = UDim2.fromOffset(r * 2, r * 2 * TILT)
			f.ZIndex = z
			item.stroke.Color = color
			item.stroke.Transparency = faint
		end
	end
	-- A line, cut to the window: turned frames are not clipped by it.
	function pen.bar(x1: number, y1: number, x2: number, y2: number, thick: number, color: Color3, faint: number, z: number)
		local dx, dy = x2 - x1, y2 - y1
		local from, to = 0, 1
		for _, side in { { -dx, x1 - 3 }, { dx, w - 3 - x1 }, { -dy, y1 - 3 }, { dy, h - 3 - y1 } } do
			local p, q = side[1], side[2]
			if math.abs(p) < 1e-6 then
				if q < 0 then
					return
				end
			elseif p < 0 then
				from = math.max(from, q / p)
			else
				to = math.min(to, q / p)
			end
		end
		if from >= to then
			return
		end
		local item = take("bar")
		if item then
			local f = item.frame
			local ax, ay, bx, by = x1 + dx * from, y1 + dy * from, x1 + dx * to, y1 + dy * to
			f.Position = UDim2.fromOffset((ax + bx) / 2, (ay + by) / 2)
			f.Size = UDim2.fromOffset(math.sqrt((bx - ax) ^ 2 + (by - ay) ^ 2) + 1, thick)
			f.Rotation = math.deg(math.atan2(by - ay, bx - ax))
			f.BackgroundColor3 = color
			f.BackgroundTransparency = faint
			f.ZIndex = z
		end
	end
	function pen.done()
		for kind, items in pool do
			for i = used[kind] + 1, #items do
				if items[i].shown then
					items[i].shown = false
					items[i].frame.Visible = false
				end
			end
			used[kind] = 0
		end
	end
	return pen
end

local function draw(v)
	local w, pen, k = v.world, v.pen, v.scale
	local color, look = v.book.color, v.book.lines.look
	local bright = color:Lerp(WHITE, 0.45)
	local mid = v.h / 2
	local function at(x: number, z: number): (number, number)
		return LEFT + z * k, mid + x * k * TILT
	end
	-- On the floor.
	for _, g in w.ground do
		local x, y = at(g.x, g.z)
		local fade = math.clamp(g.t / g.life, 0, 1)
		if g.mine then
			pen.ring(x, y, g.r * k * 0.7, color, 0.65, 2)
			pen.dot(x, y, 3.5, bright, 0, 3)
		else
			pen.dot(x, y, g.r * k * 0.9, color, 0.72 + 0.2 * fade, 2)
		end
	end
	for _, m in w.marks do
		local x, y = at(m.x, m.z)
		local u = math.clamp(m.t / m.life, 0, 1)
		local r = m.size * k
		if m.k == "warn" then
			pen.ring(x, y, r, color, 0.6, 2)
			pen.ring(x, y, math.max(1, r * u), color, 0.35, 2)
		elseif m.k == "fall" then
			pen.ring(x, y, r, color, 0.6, 2)
			local up = (1 - u) * v.h
			pen.dot(x - up * 0.25, y - up, math.max(3, r * 0.4), bright, 0.05, 8)
		elseif m.k == "strike" then
			pen.dot(x, y, r * (0.8 + 0.3 * u), color, 0.35 + 0.65 * u, 6)
			pen.dot(x, y - 10 * u, r * 0.5 * (1 - u), WHITE, 0.3 + 0.7 * u, 7)
		elseif m.k == "burst" then
			pen.ring(x, y, math.max(1, r * (0.4 + 0.7 * u)), bright, u, 6)
			pen.dot(x, y, r * 0.8 * (1 - u), color, 0.4 + 0.6 * u, 6)
		elseif m.k == "pull" then
			pen.ring(x, y, math.max(1, r * (1 - u)), color, 0.3 + 0.4 * u, 6)
		elseif m.k == "arc" then
			local x2, y2 = at(m.x2, m.z2)
			pen.bar(x, y, x2, y2, 2, bright, u, 7)
		elseif m.k == "beam" and m.points then
			local step = math.max(1, math.ceil((#m.points - 1) / 12))
			local px, py = at(m.points[1][1], m.points[1][2])
			local thick = math.max(2, m.size * k * 1.7 * (1 - 0.7 * u))
			for i = 1 + step, #m.points + step - 1, step do
				local p = m.points[math.min(i, #m.points)]
				local qx, qy = at(p[1], p[2])
				pen.bar(px, py, qx, qy, thick, color, u, 6)
				px, py = qx, qy
			end
		elseif m.k == "hit" then
			-- What it does where it lands, in the book's own way.
			local a = m.x * 5 + m.z * 3
			if look.impact == "ring" or look.impact == "petals" then
				pen.ring(x, y, 3 + 8 * u, bright, u, 9)
			else
				for i = 0, 2 do
					local c, s = math.cos(a + i * 2.1), math.sin(a + i * 2.1)
					local near, far = 3 + 5 * u, 6 + 9 * u
					pen.bar(x + c * near, y + s * near, x + c * far, y + s * far, 1.6, bright, u, 9)
				end
			end
		end
	end
	for _, f in w.foes do
		local x, y = at(f.x, f.z)
		local r = f.r * k * 0.95
		pen.dot(x, y + 1.5, r + 1.5, DARK, 0.2, 4)
		pen.dot(x, y, r, WAX:Lerp(WHITE, f.flash), 0, 5)
		-- Two eyes on whoever is casting.
		local dx, dy = LEFT - x, mid - y
		local far = math.max(1, math.sqrt(dx * dx + dy * dy))
		dx, dy = dx / far * r, dy / far * r
		for _, side in { -0.34, 0.34 } do
			pen.dot(x + dx * 0.42 - dy * side, y + dy * 0.42 + dx * side, math.max(1, r * 0.15), DARK, 0, 6)
		end
	end
	for _, s in w.shots do
		if not s.alive or (s.wait > 0 and not s.orbit) then
			continue
		end
		local x, y = at(s.x, s.z)
		local r = math.max(2.5, s.size * k * 0.9)
		local trail = s.trail
		if trail and not s.child then
			local thin = look.trail == "thread"
			local gap = if look.trail == "beads" then 3 else 2
			for i = #trail - 1, 1, -gap do
				local tx, ty = at(trail[i][1], trail[i][2])
				local age = 1 - i / #trail
				local size = if look.trail == "smoke" then 0.7 + 0.5 * age else 0.8 - 0.6 * age
				pen.dot(tx, ty, if thin then 1.3 else math.max(1, math.min(r, 7) * size), color, 0.45 + 0.5 * age, 7)
			end
		end
		if s.body == "blade" and not s.child then
			-- An edge across its flight.
			local dx, dy = math.sin(s.a) * TILT, math.cos(s.a)
			local half = s.size * k * 0.95
			pen.bar(x + dx * half, y - dy * half, x - dx * half, y + dy * half, 4, bright, 0, 8)
			pen.dot(x, y, 3, WHITE, 0, 9)
		elseif s.body == "orb" and not s.child then
			pen.dot(x, y, r, color, 0.45, 8)
			pen.dot(x, y, r * 0.45, WHITE, 0.1, 9)
		else
			local c, d = math.cos(s.a), math.sin(s.a) * TILT
			if look.core == "needle" and not s.child then
				pen.bar(x - c * r * 1.7, y - d * r * 1.7, x + c * r * 1.7, y + d * r * 1.7, math.max(2, r * 0.7), bright, 0, 8)
			elseif look.core == "star" and not s.child then
				local turn = w.t * look.spin
				for i = 0, 1 do
					local cx, cy = math.cos(turn + i * 1.571) * r * 1.4, math.sin(turn + i * 1.571) * r * 1.4
					pen.bar(x - cx, y - cy, x + cx, y + cy, 2, bright, 0, 8)
				end
			elseif look.core == "crescent" and not s.child then
				pen.bar(x - d * r * 1.3, y - c * r * 1.3, x + d * r * 1.3, y + c * r * 1.3, math.max(2, r * 0.6), bright, 0, 8)
			else
				pen.dot(x, y, if s.child then 2 else r, bright, 0, 8)
			end
		end
		if look.moons > 0 and not s.child and #w.shots < 9 then
			local far = r * look.moonRadius
			for i = 1, look.moons do
				local a = w.t * look.spin + i / look.moons * math.pi * 2
				pen.dot(x + math.cos(a) * far, y + math.sin(a) * far, 1.5, bright, 0.1, 8)
			end
		end
	end
	-- The caster, with the book.
	local cx, cy = at(0, 0)
	pen.dot(cx, cy + 1.5, 7.5, DARK, 0.2, 4)
	pen.dot(cx, cy, 6, Color3.fromHex("8f86a8"), 0, 10)
	pen.dot(cx + 6, cy, 3, color, 0, 11)
	pen.done()
end

local started = false
local function start()
	if started then
		return
	end
	started = true
	RunService.RenderStepped:Connect(function(dt: number)
		for i = #windows, 1, -1 do
			local v = windows[i]
			if v.holder.Parent == nil then
				table.remove(windows, i)
				continue
			end
			v.owed = math.min(v.owed + dt, 0.12)
			if v.owed < v.every then
				continue
			end
			while v.owed >= Proving.STEP do
				v.owed -= Proving.STEP
				Proving.step(v.world, Proving.STEP)
			end
			draw(v)
		end
	end)
end

-- Opens a window on a book, `w` by `h` at `position`. Nil when the book is
-- from before living books, and has nothing of the kind to show.
function BookPreview.open(parent: Instance, id: any, position: UDim2, w: number, h: number, scene: string?): Frame?
	local book = if type(id) == "string" then Forge.lookup(id) else nil
	if not book or not book.lines then
		return nil
	end
	local frame = Ui.frame(parent, {
		Name = "BookPreview",
		AnchorPoint = Vector2.new(0.5, 0),
		Position = position,
		Size = UDim2.fromOffset(w, h),
		BackgroundColor3 = DARK,
		BackgroundTransparency = 0.25,
	})
	Ui.corner(frame, 8)
	Ui.stroke(frame, book.color:Lerp(EDGE, 0.6), 1.5)
	local holder = Ui.frame(frame, {
		Name = "Arena",
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
		ClipsDescendants = true,
	})
	local v = {
		holder = holder,
		book = book,
		world = Proving.new(book, scene or "pack", nil, 3 + #windows, true),
		pen = newPen(holder, w, h),
		h = h,
		scale = (w - LEFT) / AHEAD,
		owed = 0,
		every = if UserInputService.TouchEnabled then 1 / 20 else Proving.STEP,
	}
	draw(v)
	table.insert(windows, v)
	start()
	return frame
end

return BookPreview
