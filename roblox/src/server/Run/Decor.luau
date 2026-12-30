--!strict
-- The dressing on top of a floor's walls: timber ceilings with joists and
-- hanging candle rings, lanterns on stone plinths with glass cages, door
-- frames, wall sconces, banners, candles, rugs and furniture. None of it
-- changes play. Everything here is anchored, almost all of it is ignored by
-- raycasts (CanQuery off) so spells and the camera behave as before, and
-- furniture that you can bump into only stands in rooms without fights.
--
-- Reference: the Godot game's cellar (docs/images/theme-cellar.png) has a
-- dark plank ceiling on heavy joists, cool stone in shadow, warm pools under
-- caged lanterns and candle clutter along the walls.

local Lighting = game:GetService("Lighting")

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Config = require(Shared.Config)
local Floors = require(Shared.Floors)
local Rng = require(Shared.Rng)

local Decor = {}

local CELL = Config.CELL
local H = Config.WALL_HEIGHT
local T = Config.WALL_THICKNESS

local IRON = Color3.fromHex("26241f")
local WAX = Color3.fromHex("e9dcc0")
local FLAME = Color3.fromHex("ffc879")
local CANDLE_LIGHT = Color3.fromHex("ffcf96")
local TIMBER = Color3.fromHex("4a3a2a")
local DARK_TIMBER = Color3.fromHex("2f251c")

export type Hole = { center: Vector3, half: number }

-- A decorative part: anchored, no collision, ignored by raycasts.
local function bit(parent: Instance, name: string, size: Vector3, cframe: CFrame, color: Color3, material: Enum.Material): Part
	local p = Instance.new("Part")
	p.Name = name
	p.Anchored = true
	p.Size = size
	p.CFrame = cframe
	p.Color = color
	p.Material = material
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.CastShadow = true
	p.Parent = parent
	return p
end
Decor.bit = bit

local function solid(parent: Instance, name: string, size: Vector3, cframe: CFrame, color: Color3, material: Enum.Material): Part
	local p = bit(parent, name, size, cframe, color, material)
	p.CanCollide = true
	return p
end

-- Furniture you bump into; spells and the camera stop on it like a wall.
local function furniture(parent: Instance, name: string, size: Vector3, cframe: CFrame, color: Color3, material: Enum.Material): Part
	local p = solid(parent, name, size, cframe, color, material)
	p.CanQuery = true
	return p
end

local function cylinder(
	parent: Instance,
	name: string,
	diameter: number,
	height: number,
	at: Vector3,
	color: Color3,
	material: Enum.Material
): Part
	local p =
		bit(parent, name, Vector3.new(height, diameter, diameter), CFrame.new(at) * CFrame.Angles(0, 0, math.rad(90)), color, material)
	p.Shape = Enum.PartType.Cylinder
	return p
end

local function flame(parent: Instance, at: Vector3, size: number): Part
	local f = bit(parent, "Flame", Vector3.new(size, size * 1.5, size), CFrame.new(at), FLAME, Enum.Material.Neon)
	f.Shape = Enum.PartType.Ball
	f.CastShadow = false
	return f
end

local function light(parent: Instance, range: number, brightness: number, color: Color3, shadows: boolean): PointLight
	local l = Instance.new("PointLight")
	l.Range = range
	l.Brightness = brightness
	l.Color = color
	l.Shadows = shadows
	l.Parent = parent
	return l
end

-- No candle burns on a floor that was never given any (Floors.Look.candles).
local cold = false

-- One candle standing on `at` (the floor or a table top).
local function candle(parent: Instance, at: Vector3, height: number)
	if cold then
		return
	end
	cylinder(parent, "Candle", 0.55, height, at + Vector3.new(0, height / 2, 0), WAX, Enum.Material.SmoothPlastic)
	flame(parent, at + Vector3.new(0, height + 0.3, 0), 0.32)
end
Decor.candle = candle

-- Rectangles on the XZ plane, for cutting a hole out of ceilings and beams.
type Rect = { x0: number, x1: number, z0: number, z1: number }

local function subtract(r: Rect, hole: Rect?): { Rect }
	if not hole or hole.x0 >= r.x1 or hole.x1 <= r.x0 or hole.z0 >= r.z1 or hole.z1 <= r.z0 then
		return { r }
	end
	local out = {}
	local function add(x0: number, x1: number, z0: number, z1: number)
		if x1 - x0 > 0.05 and z1 - z0 > 0.05 then
			table.insert(out, { x0 = x0, x1 = x1, z0 = z0, z1 = z1 })
		end
	end
	add(r.x0, hole.x0, r.z0, r.z1)
	add(hole.x1, r.x1, r.z0, r.z1)
	local mx0, mx1 = math.max(r.x0, hole.x0), math.min(r.x1, hole.x1)
	add(mx0, mx1, r.z0, hole.z0)
	add(mx0, mx1, hole.z1, r.z1)
	return out
end

local function slab(
	parent: Instance,
	name: string,
	r: Rect,
	y: number,
	height: number,
	color: Color3,
	material: Enum.Material,
	collide: boolean
): Part
	local size = Vector3.new(r.x1 - r.x0, height, r.z1 - r.z0)
	local at = CFrame.new((r.x0 + r.x1) / 2, y, (r.z0 + r.z1) / 2)
	local p = if collide then solid(parent, name, size, at, color, material) else bit(parent, name, size, at, color, material)
	return p
end

-- A plank ceiling over one cell, carried on two joists and a cross beam. The
-- ceiling slab stops the camera (CanQuery on), so the over-the-shoulder view
-- stays inside the room.
function Decor.ceiling(parent: Instance, centre: Vector3, look: Floors.Look, hole: Hole?)
	local half = (CELL + T) / 2
	local cellRect = { x0 = centre.X - half, x1 = centre.X + half, z0 = centre.Z - half, z1 = centre.Z + half }
	local holeRect: Rect? = if hole
		then {
			x0 = hole.center.X - hole.half,
			x1 = hole.center.X + hole.half,
			z0 = hole.center.Z - hole.half,
			z1 = hole.center.Z + hole.half,
		}
		else nil
	local y = centre.Y
	for _, r in subtract(cellRect, holeRect) do
		local roof = slab(parent, "Ceiling", r, y + H + 0.75, 1.5, look.ceiling, look.ceilingMaterial, true)
		roof.CanQuery = true
		roof.CastShadow = false
	end
	-- Joists run along z, a cross beam along x; both sit just under the planks.
	for _, x in { -CELL * 0.27, CELL * 0.27 } do
		local beam = { x0 = centre.X + x - 0.8, x1 = centre.X + x + 0.8, z0 = cellRect.z0, z1 = cellRect.z1 }
		for _, r in subtract(beam, holeRect) do
			slab(parent, "Joist", r, y + H - 0.9, 1.8, look.beam, Enum.Material.Wood, false)
		end
	end
	local cross = { x0 = cellRect.x0, x1 = cellRect.x1, z0 = centre.Z - 0.7, z1 = centre.Z + 0.7 }
	for _, r in subtract(cross, holeRect) do
		slab(parent, "Beam", r, y + H - 0.7, 1.4, look.beam:Lerp(DARK_TIMBER, 0.3), Enum.Material.Wood, false)
	end
end

-- An open light well above the stair: a shaft through the ceiling that ends
-- in a pale skylight, so the way up reads as "climb toward the light".
function Decor.lightWell(parent: Instance, hole: Hole, look: Floors.Look)
	local c = hole.center
	local h = hole.half
	local rise = 32
	for _, side in { { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 } } do
		local size = if side[1] ~= 0 then Vector3.new(1, rise, h * 2 + 2) else Vector3.new(h * 2 + 2, rise, 1)
		bit(
			parent,
			"WellWall",
			size,
			CFrame.new(c + Vector3.new(side[1] * (h + 0.5), H + rise / 2, side[2] * (h + 0.5))),
			look.wall,
			look.wallMaterial
		)
		-- A stone rim around the opening, below the planks.
		local rimSize = if side[1] ~= 0 then Vector3.new(1.4, 1.2, h * 2 + 2.8) else Vector3.new(h * 2 + 2.8, 1.2, 1.4)
		bit(
			parent,
			"WellRim",
			rimSize,
			CFrame.new(c + Vector3.new(side[1] * (h + 0.7), H - 0.4, side[2] * (h + 0.7))),
			look.cap,
			Enum.Material.Slate
		)
	end
	local cap = bit(
		parent,
		"Skylight",
		Vector3.new(h * 2 + 2, 1, h * 2 + 2),
		CFrame.new(c + Vector3.new(0, H + rise + 0.5, 0)),
		Color3.fromHex("cfe0ff"),
		Enum.Material.Neon
	)
	cap.CastShadow = false
	local sky = Instance.new("SurfaceLight")
	sky.Face = Enum.NormalId.Bottom
	sky.Angle = 70
	sky.Range = 60
	sky.Brightness = 3
	sky.Color = Color3.fromHex("cfdcf5")
	sky.Shadows = true
	sky.Parent = cap
end

-- A ring of candles hung from the cross beam in the middle of a cell, or
-- from a ceiling `ceiling` studs up.
function Decor.chandelier(parent: Instance, centre: Vector3, rng: Rng.Rng, ceiling: number?)
	local h = ceiling or H
	local top = centre.Y + h - 1.4
	local ringY = centre.Y + h - 6.5 - rng:float(0, 1)
	bit(parent, "Chain", Vector3.new(0.22, top - ringY, 0.22), CFrame.new(centre.X, (top + ringY) / 2, centre.Z), IRON, Enum.Material.Metal)
	local radius = 2.4
	for i = 0, 7 do
		local a = i / 8 * math.pi * 2
		local at = Vector3.new(centre.X + math.cos(a) * radius, ringY, centre.Z + math.sin(a) * radius)
		bit(
			parent,
			"Ring",
			Vector3.new(0.3, 0.3, radius * 0.8),
			CFrame.lookAt(at, at + Vector3.new(-math.sin(a), 0, math.cos(a))),
			IRON,
			Enum.Material.Metal
		)
		if i % 2 == 0 then
			candle(parent, at + Vector3.new(0, 0.15, 0), rng:float(0.7, 1.3))
		end
	end
	for i = 0, 3 do
		local a = i / 4 * math.pi * 2 + math.pi / 4
		local foot = Vector3.new(centre.X + math.cos(a) * radius, ringY, centre.Z + math.sin(a) * radius)
		local head = Vector3.new(centre.X, ringY + 2.2, centre.Z)
		local mid = (foot + head) / 2
		bit(parent, "Strut", Vector3.new(0.14, 0.14, (head - foot).Magnitude), CFrame.lookAt(mid, head), IRON, Enum.Material.Metal)
	end
	local holder = bit(parent, "ChandelierLight", Vector3.one * 0.2, CFrame.new(centre.X, ringY + 0.8, centre.Z), IRON, Enum.Material.Metal)
	holder.Transparency = 1
	light(holder, 34, 1.15, CANDLE_LIGHT, false)
end

-- The body of a lantern standing at `position` (on the floor): a stone
-- plinth, an iron post and a glass cage. The flame inside belongs to
-- WorldBuilder, which lights and snuffs it.
function Decor.lantern(parent: Instance, position: Vector3, look: Floors.Look)
	local plinth = solid(
		parent,
		"LanternPlinth",
		Vector3.new(2.8, 1.4, 2.8),
		CFrame.new(position + Vector3.new(0, 0.7, 0)),
		look.cap:Lerp(look.base, 0.35),
		Enum.Material.Slate
	)
	plinth.CanQuery = false
	bit(
		parent,
		"LanternPlinthTop",
		Vector3.new(2.2, 0.3, 2.2),
		CFrame.new(position + Vector3.new(0, 1.55, 0)),
		look.cap,
		Enum.Material.Slate
	)
	local post =
		solid(parent, "LanternPost", Vector3.new(0.45, 5.4, 0.45), CFrame.new(position + Vector3.new(0, 4.3, 0)), IRON, Enum.Material.Metal)
	post.CanQuery = false
	bit(parent, "LanternBase", Vector3.new(2, 0.3, 2), CFrame.new(position + Vector3.new(0, 7.05, 0)), IRON, Enum.Material.Metal)
	for _, corner in { Vector3.new(1, 0, 1), Vector3.new(-1, 0, 1), Vector3.new(1, 0, -1), Vector3.new(-1, 0, -1) } do
		bit(
			parent,
			"LanternBar",
			Vector3.new(0.2, 2.5, 0.2),
			CFrame.new(position + corner * 0.85 + Vector3.new(0, 8.4, 0)),
			IRON,
			Enum.Material.Metal
		)
	end
	local glass = bit(
		parent,
		"LanternGlass",
		Vector3.new(1.6, 2.4, 1.6),
		CFrame.new(position + Vector3.new(0, 8.4, 0)),
		Color3.fromHex("ffe7c4"),
		Enum.Material.Glass
	)
	glass.Transparency = 0.75
	glass.CastShadow = false
	bit(parent, "LanternHood", Vector3.new(2.3, 0.35, 2.3), CFrame.new(position + Vector3.new(0, 9.8, 0)), IRON, Enum.Material.Metal)
	bit(parent, "LanternHood", Vector3.new(1.2, 0.4, 1.2), CFrame.new(position + Vector3.new(0, 10.15, 0)), IRON, Enum.Material.Metal)
	local ring =
		bit(parent, "LanternRing", Vector3.new(0.15, 0.9, 0.9), CFrame.new(position + Vector3.new(0, 10.75, 0)), IRON, Enum.Material.Metal)
	ring.Shape = Enum.PartType.Cylinder
end

-- Where things hang on one inner wall face. `along` slides along the wall,
-- `up` is height above the floor, `out` is distance from the wall face.
local function onWall(centre: Vector3, d: { x: number, z: number }, along: number, up: number, out: number): CFrame
	local normal = Vector3.new(d.x, 0, d.z)
	local tangent = Vector3.new(math.abs(d.z), 0, math.abs(d.x))
	local face = centre + normal * (CELL / 2 - T / 2)
	local at = face - normal * out + tangent * along + Vector3.new(0, up, 0)
	return CFrame.lookAt(at, at - normal)
end

local function sconce(parent: Instance, centre: Vector3, d: { x: number, z: number }, along: number)
	bit(parent, "SconcePlate", Vector3.new(0.9, 1.6, 0.2), onWall(centre, d, along, 8.6, 0.1), IRON, Enum.Material.Metal)
	bit(parent, "SconceArm", Vector3.new(0.25, 0.25, 1.4), onWall(centre, d, along, 8.4, 0.8), IRON, Enum.Material.Metal)
	local cup = onWall(centre, d, along, 8.6, 1.4)
	bit(parent, "SconceCup", Vector3.new(0.9, 0.25, 0.9), cup, IRON, Enum.Material.Metal)
	local base = cup.Position + Vector3.new(0, 0.12, 0)
	if cold then
		return
	end
	candle(parent, base, 1.1)
	local holder = bit(parent, "SconceLight", Vector3.one * 0.2, CFrame.new(base + Vector3.new(0, 1.6, 0)), IRON, Enum.Material.Metal)
	holder.Transparency = 1
	light(holder, 16, 0.9, CANDLE_LIGHT, false)
end

local BANNERS = { Color3.fromHex("5e2a28"), Color3.fromHex("2d3a58"), Color3.fromHex("3d4a2b"), Color3.fromHex("4a2d4a") }

local function banner(parent: Instance, centre: Vector3, d: { x: number, z: number }, along: number, rng: Rng.Rng)
	local color = rng:pick(BANNERS)
	local length = rng:float(7, 9.5)
	local top = H - 2.2
	bit(parent, "BannerRod", Vector3.new(5.2, 0.3, 0.3), onWall(centre, d, along, top, 0.5), IRON, Enum.Material.Metal)
	bit(parent, "Banner", Vector3.new(4.2, length, 0.12), onWall(centre, d, along, top - length / 2, 0.45), color, Enum.Material.Fabric)
	bit(
		parent,
		"BannerTrim",
		Vector3.new(4.2, 0.5, 0.14),
		onWall(centre, d, along, top - length + 0.4, 0.44),
		Color3.fromHex("b8924e"),
		Enum.Material.Fabric
	)
	bit(
		parent,
		"BannerSigil",
		Vector3.new(1.4, 1.4, 0.14),
		onWall(centre, d, along, top - length * 0.45, 0.43) * CFrame.Angles(0, 0, math.rad(45)),
		Color3.fromHex("d8b26a"),
		Enum.Material.Fabric
	)
end

local BOOKS = {
	Color3.fromHex("6e2b23"),
	Color3.fromHex("2f4a5e"),
	Color3.fromHex("4b5a2e"),
	Color3.fromHex("7a5a2a"),
	Color3.fromHex("4a3050"),
	Color3.fromHex("8a7a5a"),
}

local function shelf(parent: Instance, centre: Vector3, d: { x: number, z: number }, along: number, rng: Rng.Rng)
	local width, height, depth = 8, 10, 2.2
	furniture(parent, "Shelf", Vector3.new(width, height, 0.4), onWall(centre, d, along, height / 2, 0.2), DARK_TIMBER, Enum.Material.Wood)
	for _, side in { -1, 1 } do
		furniture(
			parent,
			"ShelfSide",
			Vector3.new(0.4, height, depth),
			onWall(centre, d, along + side * (width / 2 - 0.2), height / 2, depth / 2),
			TIMBER,
			Enum.Material.Wood
		)
	end
	for level = 0, 3 do
		local y = 0.3 + level * 3.1
		furniture(parent, "ShelfBoard", Vector3.new(width, 0.35, depth), onWall(centre, d, along, y, depth / 2), TIMBER, Enum.Material.Wood)
		if level < 3 then
			local x = -width / 2 + 0.6
			while x < width / 2 - 0.9 do
				if rng:chance(0.85) then
					local w = rng:float(0.35, 0.6)
					local h = rng:float(1.6, 2.5)
					local lean = if rng:chance(0.12) then math.rad(rng:float(-14, 14)) else 0
					bit(
						parent,
						"Book",
						Vector3.new(w, h, rng:float(1.3, 1.7)),
						onWall(centre, d, along + x + w / 2, y + 0.18 + h / 2, depth / 2) * CFrame.Angles(0, 0, lean),
						rng:pick(BOOKS),
						Enum.Material.Fabric
					)
					x += w + 0.05
				else
					x += 0.5
				end
			end
		end
	end
	furniture(
		parent,
		"ShelfTop",
		Vector3.new(width + 0.4, 0.4, depth + 0.3),
		onWall(centre, d, along, height + 0.2, depth / 2),
		DARK_TIMBER,
		Enum.Material.Wood
	)
end

local function table_(parent: Instance, centre: Vector3, d: { x: number, z: number }, along: number, rng: Rng.Rng)
	local top = onWall(centre, d, along, 3.3, 2.4)
	furniture(parent, "Table", Vector3.new(7, 0.5, 3.6), top, TIMBER, Enum.Material.WoodPlanks)
	for _, sx in { -1, 1 } do
		for _, sz in { -1, 1 } do
			furniture(
				parent,
				"TableLeg",
				Vector3.new(0.5, 3.05, 0.5),
				top * CFrame.new(sx * 3, -1.77, sz * 1.4),
				DARK_TIMBER,
				Enum.Material.Wood
			)
		end
	end
	local surface = top.Position + Vector3.new(0, 0.25, 0)
	local right = top.RightVector
	for _ = 1, rng:int(2, 3) do
		candle(parent, surface + right * rng:float(-3, 3) + top.LookVector * rng:float(-1, 1), rng:float(0.6, 1.5))
	end
	bit(
		parent,
		"Book",
		Vector3.new(1.6, 0.35, 1.2),
		CFrame.new(surface + right * rng:float(-2, 2) + Vector3.new(0, 0.18, 0)) * CFrame.Angles(0, rng:float(0, math.pi), 0),
		rng:pick(BOOKS),
		Enum.Material.Fabric
	)
end

-- Candles in a little cluster on the floor near a wall.
local function candleCluster(parent: Instance, centre: Vector3, d: { x: number, z: number }, along: number, rng: Rng.Rng)
	local base = onWall(centre, d, along, 0, 2.2).Position
	for _ = 1, rng:int(3, 5) do
		candle(parent, base + Vector3.new(rng:float(-1.4, 1.4), 0, rng:float(-1.4, 1.4)), rng:float(0.6, 2.2))
	end
	cylinder(
		parent,
		"Wax",
		2.6,
		0.1,
		base + Vector3.new(0, 0.05, 0),
		WAX:Lerp(Color3.new(0.5, 0.45, 0.4), 0.4),
		Enum.Material.SmoothPlastic
	)
end

-- Stone jambs and a lintel moulding framing a doorway, on one room's side.
local function doorFrame(parent: Instance, centre: Vector3, d: { x: number, z: number }, look: Floors.Look)
	local w = Config.DOOR_WIDTH
	local trim = look.cap
	for _, side in { -1, 1 } do
		bit(
			parent,
			"Jamb",
			Vector3.new(1.4, Config.DOOR_HEIGHT + 1.2, 0.8),
			onWall(centre, d, side * (w / 2 + 0.7), (Config.DOOR_HEIGHT + 1.2) / 2, 0.4),
			trim,
			Enum.Material.Slate
		)
	end
	bit(
		parent,
		"DoorLintel",
		Vector3.new(w + 2.8, 1.4, 0.9),
		onWall(centre, d, 0, Config.DOOR_HEIGHT + 0.7, 0.45),
		trim:Lerp(look.base, 0.2),
		Enum.Material.Slate
	)
	bit(parent, "Keystone", Vector3.new(1.6, 2, 1.1), onWall(centre, d, 0, Config.DOOR_HEIGHT + 1, 0.55), trim, Enum.Material.Slate)
end

-- Dress the inside of one wall edge of a room cell. `hasPortal` puts a
-- doorway in the middle of it.
function Decor.wallSide(
	parent: Instance,
	centre: Vector3,
	d: { x: number, z: number },
	hasPortal: boolean,
	roomType: string,
	rng: Rng.Rng,
	look: Floors.Look,
	hidden: boolean?,
	picture: boolean? -- a painting hangs in the middle
)
	local fight = roomType == "combat" or roomType == "boss"
	cold = look.candles == 0
	if hidden then
		-- A hidden doorway keeps a bare wall: nothing to give it away, and
		-- nothing left hanging once a bomb opens it.
		rng:chance(0.6)
	elseif hasPortal then
		doorFrame(parent, centre, d, look)
	elseif rng:chance(0.6) and not picture then
		sconce(parent, centre, d, 0)
	end
	-- The two stretches between the doorway and the corner lanterns.
	for _, side in { -1, 1 } do
		local along = side * CELL * 0.25
		if fight then
			if rng:chance(0.3) then
				banner(parent, centre, d, along, rng)
			elseif rng:chance(0.35) and not cold then
				candleCluster(parent, centre, d, along, rng)
			end
		else
			local roll = rng:float(0, 1)
			if roll < 0.3 then
				shelf(parent, centre, d, along, rng)
			elseif roll < 0.5 then
				table_(parent, centre, d, along, rng)
			elseif roll < 0.7 then
				banner(parent, centre, d, along, rng)
				if rng:chance(0.5) and not cold then
					candleCluster(parent, centre, d, along, rng)
				end
			end
		end
	end
end

-- A rug in the middle of a calm room's cell.
function Decor.rug(parent: Instance, centre: Vector3, rng: Rng.Rng)
	local color = rng:pick(BANNERS)
	local turn = if rng:chance(0.5) then math.rad(90) else 0
	local at = CFrame.new(centre + Vector3.new(0, 0.06, 0)) * CFrame.Angles(0, turn, 0)
	bit(parent, "RugBorder", Vector3.new(18, 0.1, 26), at, Color3.fromHex("8c6a3c"), Enum.Material.Fabric).CastShadow = false
	bit(parent, "Rug", Vector3.new(16.4, 0.12, 24.4), at, color, Enum.Material.Fabric).CastShadow = false
	bit(
		parent,
		"RugPattern",
		Vector3.new(5, 0.14, 5),
		at * CFrame.Angles(0, math.rad(45), 0),
		color:Lerp(Color3.fromHex("d8b26a"), 0.45),
		Enum.Material.Fabric
	).CastShadow =
		false
end

-- The stair column RunDirector raises after the boss: soften it into a shaft
-- of light with motes rising through it and a glowing ring at its foot.
function Decor.dressStair(column: BasePart)
	column.Color = Color3.fromHex("fff0d2")
	column.Transparency = 0.82
	column.CastShadow = false
	column.CanQuery = false -- the camera and aim rays pass through the light
	local ring = Instance.new("Part")
	ring.Name = "StairRing"
	ring.Anchored = true
	ring.CanCollide = false
	ring.CanQuery = false
	ring.CanTouch = false
	ring.Shape = Enum.PartType.Cylinder
	ring.Size = Vector3.new(0.2, 10, 10)
	local base = column.CFrame.Position - Vector3.new(0, column.Size.X / 2, 0)
	ring.CFrame = CFrame.new(base + Vector3.new(0, 0.1, 0)) * CFrame.Angles(0, 0, math.rad(90))
	ring.Material = Enum.Material.Neon
	ring.Color = Color3.fromHex("ffd9a0")
	ring.Transparency = 0.45
	ring.Parent = column
	local motes = Instance.new("ParticleEmitter")
	motes.Color = ColorSequence.new(Color3.fromHex("fff1d0"))
	motes.LightEmission = 1
	motes.Size = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0),
		NumberSequenceKeypoint.new(0.2, 0.25),
		NumberSequenceKeypoint.new(1, 0),
	})
	motes.Lifetime = NumberRange.new(3, 5)
	motes.Rate = 24
	motes.Speed = NumberRange.new(3, 6)
	motes.SpreadAngle = Vector2.new(8, 8)
	motes.Shape = Enum.ParticleEmitterShape.Disc
	motes.ShapeStyle = Enum.ParticleEmitterShapeStyle.Volume
	motes.EmissionDirection = Enum.NormalId.Right -- the cylinder's axis points up
	motes.Parent = ring
	local glow = column:FindFirstChildOfClass("PointLight")
	if glow then
		glow.Color = Color3.fromHex("ffe2b4")
		glow.Brightness = 2
	end
end

-- The floor's ambient light and fog. Lighting is shared by the whole server
-- (in Studio the lobby too), so this only nudges the values the project file
-- sets toward the floor's own tint. CLIMB is the project file's own values,
-- which the Hearth's warmer light (Hearth.lighting) changes.
local CLIMB: { [string]: number } = {
	Brightness = 0,
	EnvironmentDiffuseScale = 0.3,
	EnvironmentSpecularScale = 0.5,
	ExposureCompensation = 0.3,
}
function Decor.applyLighting(look: Floors.Look)
	for name, value in CLIMB do
		(Lighting :: any)[name] = value
	end
	Lighting.Ambient = look.ambient
	Lighting.OutdoorAmbient = look.ambient:Lerp(Color3.new(0, 0, 0), 0.25)
	local atmosphere = Lighting:FindFirstChildOfClass("Atmosphere")
	if atmosphere then
		atmosphere.Color = look.fog
	end
end

return Decor
