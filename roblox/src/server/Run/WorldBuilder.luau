--!strict
-- Builds a floor plan into parts: stone floors, walls with doorways, doors
-- that slam shut during fights, pillars, lanterns, breakable crates and
-- drifting motes. Ceilings, furniture and other dressing come from Decor.
-- Everything is made from plain parts so the climb works before any art is
-- imported; Studio models can replace pieces later.

local TweenService = game:GetService("TweenService")

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Config = require(Shared.Config)
local FloorGen = require(Shared.FloorGen)
local Floors = require(Shared.Floors)
local Layouts = require(Shared.Layouts)
local Raids = require(Shared.Raids)
local Rng = require(Shared.Rng)
local Ways = require(Shared.Ways)

local Decor = require(script.Parent.Decor)
local Furnish = require(script.Parent.Furnish)

export type Lantern = {
	id: number,
	position: Vector3,
	burning: boolean,
	first: boolean, -- as the floor was built
	flame: BasePart,
	light: PointLight,
}
export type Prop = {
	id: number,
	part: BasePart,
	position: Vector3,
	radius: number,
	hp: number, -- how many blows it still takes
	room: string,
	kind: string?, -- a layout's piece (Shared/Layouts)
	rect: Ways.Rect?, -- its foot, when that is no circle
	loot: boolean?, -- false: nothing in it
	block: Furnish.Block?,
	hitAt: number?,
}
export type Pillar = { position: Vector3, radius: number, parts: { BasePart }? }
export type Seam = { id: string, point: Vector3, parts: { BasePart }, revealed: boolean, rooms: { string } }
export type Tile = { part: BasePart, ring: number, home: CFrame, color: Color3, material: Enum.Material }
export type Mount = { id: string, position: Vector3, normal: Vector3, canvas: BasePart }
export type RoomWorld = {
	id: string,
	plan: FloorGen.Room,
	cells: { [string]: boolean },
	lanterns: { Lantern },
	pillars: { Pillar },
	props: { Prop },
	doors: { string },
	center: Vector3,
	anchor: Vector3, -- centre of the room's first cell
	middle: Vector3, -- of the box round it, whatever stands there
	mounts: { Mount }, -- where paintings hang
	tiles: { Tile }, -- a floor that can fall (the raid's last hall)
	shrink: number, -- how far its edges have fallen in, in studs
	blocks: { Furnish.Block }, -- furniture and low walls
	pits: { Ways.Rect },
	ledges: { Furnish.Ledge },
	rise: number, -- how high its highest floor is
	grid: Ways.Grid?, -- where feet can go; made when first asked for
}
export type World = {
	folder: Model,
	geometry: Folder,
	foes: Folder,
	interact: Folder,
	origin: Vector3,
	plan: FloorGen.FloorPlan,
	floor: Floors.Floor,
	rooms: { [string]: RoomWorld },
	doors: { [string]: { part: BasePart, closed: boolean, open: CFrame, shut: CFrame } },
	lanterns: { Lantern },
	props: { [number]: Prop },
	seams: { [string]: Seam }, -- hidden doorways, until a bomb opens them
	startPosition: Vector3,
}

local WorldBuilder = {}

local CELL = Config.CELL
local SIDES = { { x = 1, z = 0 }, { x = -1, z = 0 }, { x = 0, z = 1 }, { x = 0, z = -1 } }
local H = Config.WALL_HEIGHT
local T = Config.WALL_THICKNESS

local function part(parent: Instance, name: string, size: Vector3, cframe: CFrame, color: Color3, material: Enum.Material): Part
	local p = Instance.new("Part")
	p.Name = name
	p.Anchored = true
	p.Size = size
	p.CFrame = cframe
	p.Color = color
	p.Material = material
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	p.Parent = parent
	return p
end

function WorldBuilder.cellCenter(origin: Vector3, x: number, z: number): Vector3
	return origin + Vector3.new((x + 0.5) * CELL, 0, (z + 0.5) * CELL)
end

function WorldBuilder.cellOf(origin: Vector3, position: Vector3): (number, number)
	local p = position - origin
	return math.floor(p.X / CELL), math.floor(p.Z / CELL)
end

-- Where a room keeps what stands in its middle: a campfire, a relic, the
-- stair. That is the middle of the box round it, except in an L, where the
-- inner walls meet there: an L keeps it in the cell at its bend.
local function middleOf(origin: Vector3, cells: { FloorGen.Cell }, box: Vector3): Vector3
	if #cells ~= 3 then
		return box
	end
	for _, c in cells do
		local besideX, besideZ = false, false
		for _, o in cells do
			besideX = besideX or (o.z == c.z and math.abs(o.x - c.x) == 1)
			besideZ = besideZ or (o.x == c.x and math.abs(o.z - c.z) == 1)
		end
		if besideX and besideZ then
			return WorldBuilder.cellCenter(origin, c.x, c.z)
		end
	end
	return box -- three in a row
end

-- The cell a point is in, as rooms list theirs.
function WorldBuilder.keyAt(world: World, position: Vector3): string
	return FloorGen.key(WorldBuilder.cellOf(world.origin, position))
end

-- The room a point stands in, if any.
function WorldBuilder.roomAt(world: World, position: Vector3): string?
	local x, z = WorldBuilder.cellOf(world.origin, position)
	return world.plan.owners[FloorGen.key(x, z)]
end

-- Whether a point is inside a room, at least `margin` studs from its walls.
function WorldBuilder.inside(world: World, room: RoomWorld, position: Vector3, margin: number): boolean
	local x, z = WorldBuilder.cellOf(world.origin, position)
	if not room.cells[FloorGen.key(x, z)] then
		return false
	end
	local p = position - world.origin
	local lx, lz = p.X - x * CELL, p.Z - z * CELL
	local m = margin + T / 2 + room.shrink
	if lx < m and not room.cells[FloorGen.key(x - 1, z)] then
		return false
	end
	if lx > CELL - m and not room.cells[FloorGen.key(x + 1, z)] then
		return false
	end
	if lz < m and not room.cells[FloorGen.key(x, z - 1)] then
		return false
	end
	if lz > CELL - m and not room.cells[FloorGen.key(x, z + 1)] then
		return false
	end
	return true
end

-- How high the floor stands at a point: a ledge is higher than the rest.
function WorldBuilder.groundAt(world: World, position: Vector3): number
	local room = world.rooms[WorldBuilder.roomAt(world, position) or ""]
	if not room or room.rise == 0 then
		return world.origin.Y
	end
	return world.origin.Y + Furnish.height(room.ledges, position.X - world.origin.X, position.Z - world.origin.Z)
end

-- The floor under a point.
function WorldBuilder.onFloor(world: World, position: Vector3): Vector3
	return Vector3.new(position.X, WorldBuilder.groundAt(world, position), position.Z)
end

-- The pit a point is over, if any, at least `margin` studs from its edge.
function WorldBuilder.pitAt(world: World, position: Vector3, margin: number?): Ways.Rect?
	local room = world.rooms[WorldBuilder.roomAt(world, position) or ""]
	if not room or #room.pits == 0 then
		return nil
	end
	local x, z, m = position.X - world.origin.X, position.Z - world.origin.Z, margin or 0
	for _, pit in room.pits do
		if x > pit.x0 + m and x < pit.x1 - m and z > pit.z0 + m and z < pit.z1 - m then
			return pit
		end
	end
	return nil
end

-- The middle of the pit nearest a point, or the point itself.
function WorldBuilder.pitNear(world: World, position: Vector3): Vector3
	local room = world.rooms[WorldBuilder.roomAt(world, position) or ""]
	local best, bestDist = position, math.huge
	for _, pit in if room then room.pits else {} do
		local at = world.origin + Vector3.new((pit.x0 + pit.x1) / 2, 0, (pit.z0 + pit.z1) / 2)
		local d = Vector3.new(at.X - position.X, 0, at.Z - position.Z).Magnitude
		if d < bestDist then
			best, bestDist = at, d
		end
	end
	return best
end

-- Whether something `r` wide would stand in a pillar, in furniture or over
-- a pit.
function WorldBuilder.blocked(world: World, room: RoomWorld, position: Vector3, r: number): boolean
	local x, z = position.X - world.origin.X, position.Z - world.origin.Z
	for _, pillar in room.pillars do
		local dx, dz = position.X - pillar.position.X, position.Z - pillar.position.Z
		if dx * dx + dz * dz < (pillar.radius + r) ^ 2 then
			return true
		end
	end
	for _, block in room.blocks do
		if Ways.touches(block.rect, x, z, r) then
			return true
		end
	end
	for _, pit in room.pits do
		if Ways.touches(pit, x, z, r) then
			return true
		end
	end
	return false
end

-- The nearest place to a point where something `r` wide can stand.
function WorldBuilder.clearNear(world: World, room: RoomWorld, position: Vector3, r: number): Vector3
	local function good(at: Vector3): boolean
		return WorldBuilder.inside(world, room, at, r) and not WorldBuilder.blocked(world, room, at, r)
	end
	if good(position) then
		return WorldBuilder.onFloor(world, position)
	end
	for ring = 1, 16 do
		for i = 0, 11 do
			local a = i / 12 * math.pi * 2
			local at = position + Vector3.new(math.cos(a), 0, math.sin(a)) * ring * 2
			if good(at) then
				return WorldBuilder.onFloor(world, at)
			end
		end
	end
	return position
end

-- Where feet can go in a room (Shared/Ways).
function WorldBuilder.gridOf(world: World, room: RoomWorld): Ways.Grid
	local grid = room.grid
	if not grid then
		local rects, rounds = table.clone(room.pits), {}
		for _, block in room.blocks do
			table.insert(rects, block.rect)
		end
		for _, pillar in room.pillars do
			local p = pillar.position - world.origin
			table.insert(rounds, { x = p.X, z = p.Z, r = pillar.radius })
		end
		grid = Ways.new(room.cells, rects, rounds)
		room.grid = grid
	end
	return grid :: Ways.Grid
end

-- Something breakable is gone: the way is free there.
function WorldBuilder.propGone(world: World, prop: Prop)
	local room = world.rooms[prop.room]
	local index = room and prop.block and table.find(room.blocks, prop.block :: Furnish.Block)
	if index then
		table.remove(room.blocks, index)
		room.grid = nil
	end
end

-- Whether a breakable thing is within `r` studs of a point.
function WorldBuilder.propWithin(world: World, prop: Prop, at: Vector3, r: number): boolean
	if prop.rect then
		return Ways.touches(prop.rect, at.X - world.origin.X, at.Z - world.origin.Z, r)
	end
	local dx, dz = prop.position.X - at.X, prop.position.Z - at.Z
	return dx * dx + dz * dz <= (r + prop.radius) ^ 2
end

-- Whether a line passes a breakable thing, `r` studs wide.
function WorldBuilder.meetsProp(world: World, prop: Prop, a: Vector3, b: Vector3, r: number): boolean
	local rect = prop.rect
	if not rect then
		return false
	end
	local o = world.origin
	local wide = { x0 = rect.x0 - r, x1 = rect.x1 + r, z0 = rect.z0 - r, z1 = rect.z1 + r }
	local ax, az, dx, dz = a.X - o.X, a.Z - o.Z, b.X - a.X, b.Z - a.Z
	local t0, t1 = 0, 1
	for _, axis in { { ax, dx, wide.x0, wide.x1 }, { az, dz, wide.z0, wide.z1 } } do
		if math.abs(axis[2]) < 1e-6 then
			if axis[1] < axis[3] or axis[1] > axis[4] then
				return false
			end
		else
			local p, q = (axis[3] - axis[1]) / axis[2], (axis[4] - axis[1]) / axis[2]
			t0, t1 = math.max(t0, math.min(p, q)), math.min(t1, math.max(p, q))
		end
	end
	if t0 > t1 then
		return false
	end
	local half = prop.part.Size.Y / 2 + r
	local y = a.Y + (b.Y - a.Y) * t0
	return math.abs(y - prop.position.Y) < half
end

-- Just inside the doorway of a room nearest to a point.
function WorldBuilder.wayIn(world: World, room: RoomWorld, position: Vector3): Vector3
	local best, bestDist = room.anchor, math.huge
	for _, id in room.doors do
		local portal = world.plan.portals[id]
		if portal.concealed then
			continue
		end
		local dir = Vector3.new(portal.dir.x, 0, portal.dir.z)
		local edge = WorldBuilder.cellCenter(world.origin, portal.cell.x, portal.cell.z) + dir * (CELL / 2)
		for _, way in { dir, -dir } do
			local at = edge + way * 7
			local d = Vector3.new(at.X - position.X, 0, at.Z - position.Z).Magnitude
			if d < bestDist and room.cells[WorldBuilder.keyAt(world, at)] then
				best, bestDist = at, d
			end
		end
	end
	return WorldBuilder.clearNear(world, room, best, 1.5)
end

-- A random standing point inside a room, clear of pillars and furniture.
function WorldBuilder.randomPoint(world: World, room: RoomWorld, rng: Rng.Rng, margin: number): Vector3
	for _ = 1, 30 do
		local cell = rng:pick(room.plan.cells)
		local c = WorldBuilder.cellCenter(world.origin, cell.x, cell.z)
		local p = c + Vector3.new(rng:float(-0.5, 0.5) * (CELL - 2 * margin), 0, rng:float(-0.5, 0.5) * (CELL - 2 * margin))
		local clear = WorldBuilder.inside(world, room, p, margin)
		for _, pillar in room.pillars do
			if (Vector3.new(p.X, 0, p.Z) - Vector3.new(pillar.position.X, 0, pillar.position.Z)).Magnitude < pillar.radius + 4 then
				clear = false
			end
		end
		if clear and not WorldBuilder.blocked(world, room, p, 3) then
			return WorldBuilder.onFloor(world, p)
		end
	end
	return room.anchor
end

local function buildLantern(world: World, parent: Instance, position: Vector3, burning: boolean, color: Color3): Lantern
	Decor.lantern(parent, position, world.floor.look)
	local flame =
		part(parent, "LanternFlame", Vector3.new(1.1, 1.5, 1.1), CFrame.new(position + Vector3.new(0, 8.4, 0)), color, Enum.Material.Neon)
	flame.Shape = Enum.PartType.Ball
	flame.CanCollide = false
	flame.CanQuery = false
	flame.CastShadow = false
	local light = Instance.new("PointLight")
	light.Color = color
	light.Range = Config.LANTERN_REACH + 10
	light.Brightness = 1.5
	light.Shadows = true
	light.Parent = flame
	local lantern: Lantern = {
		id = #world.lanterns + 1,
		position = position,
		burning = true,
		first = burning,
		flame = flame,
		light = light,
	}
	table.insert(world.lanterns, lantern)
	WorldBuilder.setLantern(lantern, burning, true)
	return lantern
end

function WorldBuilder.setLantern(lantern: Lantern, burning: boolean, instant: boolean?)
	lantern.burning = burning
	lantern.light.Enabled = burning
	lantern.flame.Color = if burning then Color3.fromHex("ffbf73") else Color3.fromHex("2a2520")
	lantern.flame.Material = if burning then Enum.Material.Neon else Enum.Material.Slate
	lantern.flame.Transparency = if burning then 0 else 0.2
	if not instant then
		lantern.flame.Size = if burning then Vector3.new(1.6, 2.1, 1.6) else Vector3.new(0.8, 0.9, 0.8)
		TweenService:Create(lantern.flame, TweenInfo.new(0.35, Enum.EasingStyle.Back), {
			Size = if burning then Vector3.new(1.1, 1.5, 1.1) else Vector3.new(0.9, 1.1, 0.9),
		}):Play()
	end
end

local function doorFrames(origin: Vector3, portal: FloorGen.Portal): (CFrame, CFrame, Vector3)
	local c = WorldBuilder.cellCenter(origin, portal.cell.x, portal.cell.z)
	local edge = c + Vector3.new(portal.dir.x * CELL / 2, 0, portal.dir.z * CELL / 2)
	local size = if portal.dir.x ~= 0
		then Vector3.new(T * 0.7, Config.DOOR_HEIGHT, Config.DOOR_WIDTH)
		else Vector3.new(Config.DOOR_WIDTH, Config.DOOR_HEIGHT, T * 0.7)
	local shut = CFrame.new(edge + Vector3.new(0, Config.DOOR_HEIGHT / 2, 0))
	local open = CFrame.new(edge + Vector3.new(0, -Config.DOOR_HEIGHT / 2 - 1.5, 0))
	return open, shut, size
end

-- One wall along a cell edge, with a doorway gap when a portal crosses it.
local function buildEdge(world: World, cell: FloorGen.Cell, dir: FloorGen.Cell, portal: FloorGen.Portal?, look: any)
	local c = WorldBuilder.cellCenter(world.origin, cell.x, cell.z)
	local edge = c + Vector3.new(dir.x * CELL / 2, 0, dir.z * CELL / 2)
	local alongX = dir.z ~= 0 -- the wall runs along x when it faces z
	local function segment(offset: number, length: number, height: number, bottom: number, name: string)
		local size = if alongX then Vector3.new(length, height, T) else Vector3.new(T, height, length)
		local shift = if alongX then Vector3.new(offset, 0, 0) else Vector3.new(0, 0, offset)
		local p = part(
			world.geometry,
			name,
			size,
			CFrame.new(edge + shift + Vector3.new(0, bottom + height / 2, 0)),
			look.wall,
			look.wallMaterial
		)
		local capSize = if alongX then Vector3.new(length, 0.8, T + 0.8) else Vector3.new(T + 0.8, 0.8, length)
		if bottom == 0 then
			local base = part(
				world.geometry,
				"WallBase",
				capSize + Vector3.new(0, 1.2, 0),
				CFrame.new(edge + shift + Vector3.new(0, 1, 0)),
				look.base,
				Enum.Material.Slate
			)
			base.CanQuery = false
		end
		if bottom + height >= H - 0.01 then
			-- A cornice where the wall meets the ceiling.
			local cap = part(
				world.geometry,
				"WallCap",
				capSize,
				CFrame.new(edge + shift + Vector3.new(0, H - 0.4, 0)),
				look.cap,
				Enum.Material.Slate
			)
			cap.CanQuery = false
		end
		return p
	end
	local length = CELL + T
	if not portal then
		segment(0, length, H, 0, "Wall")
		return
	end
	local side = (length - Config.DOOR_WIDTH) / 2
	segment(-(Config.DOOR_WIDTH / 2 + side / 2), side, H, 0, "Wall")
	segment(Config.DOOR_WIDTH / 2 + side / 2, side, H, 0, "Wall")
	segment(0, Config.DOOR_WIDTH, H - Config.DOOR_HEIGHT, Config.DOOR_HEIGHT, "Lintel")
	local open, shut, size = doorFrames(world.origin, portal)
	local door = part(world.geometry, "Door", size, open, Color3.fromHex("4a3626"), Enum.Material.WoodPlanks)
	door.CanCollide = false
	door.Transparency = 1
	world.doors[portal.id] = { part = door, closed = false, open = open, shut = shut }
	if portal.concealed then
		-- A hidden doorway: walled up like the rest, but the stones are a
		-- little paler and cracked, for sharp eyes and the Miner's Lantern.
		local fill = segment(0, Config.DOOR_WIDTH, Config.DOOR_HEIGHT, 0, "Seam")
		fill.Color = look.wall:Lerp(Color3.fromHex("b8a890"), 0.12)
		local parts: { BasePart } = { fill }
		for i, crack in { { 0.35, -0.2, 0.5 }, { 0.6, 0.15, -0.6 }, { 0.2, 0.3, 0.3 } } do
			for _, face in { -1, 1 } do
				local along = crack[2] * Config.DOOR_WIDTH
				local y = crack[1] * Config.DOOR_HEIGHT + 1.5
				local offset = if alongX then Vector3.new(along, y, face * (T / 2 + 0.05)) else Vector3.new(face * (T / 2 + 0.05), y, along)
				local line = part(
					world.geometry,
					"Crack",
					if alongX then Vector3.new(3.2, 0.25, 0.1) else Vector3.new(0.1, 0.25, 3.2),
					CFrame.new(edge + offset) * CFrame.Angles(if alongX then 0 else crack[3], 0, if alongX then crack[3] else 0),
					Color3.fromHex("2a221c"),
					Enum.Material.Slate
				)
				line.CanCollide = false
				line.CanQuery = false
				line.Name = `Crack{i}`
				table.insert(parts, line)
			end
		end
		world.seams[portal.id] = {
			id = portal.id,
			point = edge + Vector3.new(0, 2, 0),
			parts = parts,
			revealed = false,
			rooms = { portal.a, portal.b },
		}
	end
end

-- A bomb breaks a hidden doorway open for good.
function WorldBuilder.revealSeam(world: World, id: string): boolean
	local seam = world.seams[id]
	if not seam or seam.revealed then
		return false
	end
	seam.revealed = true
	for _, p in seam.parts do
		p:Destroy()
	end
	return true
end

-- The hidden doorway in a room, if it is still hidden.
function WorldBuilder.hiddenSeam(world: World, roomId: string): Seam?
	for _, seam in world.seams do
		if not seam.revealed and table.find(seam.rooms, roomId) then
			return seam
		end
	end
	return nil
end

-- The walls of a room that hold a painting: each one without a doorway in a
-- hidden gallery, and one of them where a floor rests.
local function pictureWalls(plan: FloorGen.FloorPlan, room: FloorGen.Room): { [string]: boolean }
	local walls = {}
	local most = if room.type == "secret" and room.variant == "gallery" then 4 elseif room.type == "rest" then 1 else 0
	local own = {}
	for _, c in room.cells do
		own[FloorGen.key(c.x, c.z)] = true
	end
	for _, c in room.cells do
		for _, d in SIDES do
			local id = FloorGen.portalId(c, d)
			if most > 0 and not own[FloorGen.key(c.x + d.x, c.z + d.z)] and not plan.portals[id] then
				walls[id] = true
				most -= 1
			end
		end
	end
	return walls
end

-- The canvases on those walls. Run/Gallery frames a painting on each.
local function buildMounts(world: World, room: RoomWorld, c: FloorGen.Cell, centre: Vector3, walls: { [string]: boolean })
	for _, d in SIDES do
		if not walls[FloorGen.portalId(c, d)] then
			continue
		end
		local normal = Vector3.new(-d.x, 0, -d.z)
		local face = centre - normal * (CELL / 2 - T / 2 - 0.3) + Vector3.new(0, 8.5, 0)
		local look = CFrame.lookAt(face, face + normal)
		local canvas = part(world.geometry, "Canvas", Vector3.new(9.6, 6.6, 0.2), look, Color3.fromHex("5c5348"), Enum.Material.Fabric)
		canvas.CanCollide = false
		-- A lamp a little way out, so the picture itself is lit.
		local lamp = Instance.new("Attachment")
		lamp.Name = "PictureLamp"
		lamp.Position = Vector3.new(0, 2.5, -4)
		lamp.Parent = canvas
		local light = Instance.new("PointLight")
		light.Range = 11
		light.Brightness = 1.1
		light.Color = Color3.fromHex("ffe9c8")
		light.Parent = lamp
		table.insert(room.mounts, { id = `{room.id}:m{#room.mounts}`, position = face, normal = normal, canvas = canvas })
	end
end

-- Where a chest can sit in a room: a spot near a cell's edge, clear of
-- pillars and crates (floor_generator.gd CHEST_OFFSETS).
local CHEST_OFFSETS = {
	Vector3.new(0, 0, -4.2),
	Vector3.new(0, 0, 4.2),
	Vector3.new(-5.6, 0, 0),
	Vector3.new(5.6, 0, 0),
	Vector3.new(-5.4, 0, -3.9),
	Vector3.new(5.4, 0, 3.9),
	Vector3.new(-5.4, 0, 3.9),
	Vector3.new(5.4, 0, -3.9),
}
function WorldBuilder.chestSpot(world: World, room: RoomWorld, rng: Rng.Rng): Vector3?
	if room.plan.type == "secret" then
		return room.center
	end
	local S = Config.STUDS_PER_METRE
	local spots = {}
	for _, c in room.plan.cells do
		local centre = WorldBuilder.cellCenter(world.origin, c.x, c.z)
		for _, offset in CHEST_OFFSETS do
			local at = centre + offset * S
			if not WorldBuilder.inside(world, room, at, 1.4 * S) then
				continue
			end
			local clear = true
			for _, pillar in room.pillars do
				if (Vector3.new(pillar.position.X, at.Y, pillar.position.Z) - at).Magnitude < 2.2 * S then
					clear = false
				end
			end
			for _, prop in room.props do
				if (Vector3.new(prop.position.X, at.Y, prop.position.Z) - at).Magnitude < 2.2 * S then
					clear = false
				end
			end
			if clear and not WorldBuilder.blocked(world, room, at, 1.1 * S) then
				table.insert(spots, WorldBuilder.onFloor(world, at))
			end
		end
	end
	if #spots == 0 then
		return nil
	end
	return spots[rng:int(1, #spots)]
end

function WorldBuilder.setDoor(world: World, portalId: string, closed: boolean)
	local door = world.doors[portalId]
	if not door or door.closed == closed then
		return
	end
	door.closed = closed
	door.part.CanCollide = closed
	if closed then
		door.part.Transparency = 0
		door.part.CFrame = door.open
		TweenService:Create(door.part, TweenInfo.new(0.16, Enum.EasingStyle.Bounce), { CFrame = door.shut }):Play()
	else
		local tween =
			TweenService:Create(door.part, TweenInfo.new(0.5, Enum.EasingStyle.Quad, Enum.EasingDirection.In), { CFrame = door.open })
		tween.Completed:Connect(function()
			if not door.closed then
				door.part.Transparency = 1
			end
		end)
		tween:Play()
	end
end

local function keepProp(world: World, room: RoomWorld, prop: Prop)
	prop.id = #world.props + 1
	prop.part:SetAttribute("PropId", prop.id)
	world.props[prop.id] = prop
	table.insert(room.props, prop)
end

-- A breakable thing somebody else built.
WorldBuilder.addProp = keepProp

local function buildProp(world: World, room: RoomWorld, position: Vector3, rng: Rng.Rng)
	local barrel = rng:chance(0.45)
	local p: Part
	if barrel then
		p = part(
			world.geometry,
			"Barrel",
			Vector3.new(4.2, 3.6, 3.6),
			CFrame.new(position + Vector3.new(0, 2.1, 0)) * CFrame.Angles(0, 0, math.rad(90)),
			Color3.fromHex("6b4a2e"),
			Enum.Material.WoodPlanks
		)
		p.Shape = Enum.PartType.Cylinder
	else
		p = part(
			world.geometry,
			"Crate",
			Vector3.new(3.6, 3.6, 3.6),
			CFrame.new(position + Vector3.new(0, 1.8, 0)) * CFrame.Angles(0, rng:float(0, math.pi), 0),
			Color3.fromHex("7a5a38"),
			Enum.Material.WoodPlanks
		)
	end
	keepProp(world, room, { id = 0, part = p, position = position + Vector3.new(0, 2, 0), radius = 2.4, hp = 1, room = room.id })
end

-- A square stone column with a plinth and a capital, up to the ceiling joists.
local function buildPillar(geometry: Instance, room: RoomWorld, at: Vector3, look: any)
	local parts = {
		part(
			geometry,
			"Pillar",
			Vector3.new(4, H, 4),
			CFrame.new(at + Vector3.new(0, H / 2, 0)),
			look.wall:Lerp(look.cap, 0.3),
			look.wallMaterial
		),
	}
	for _, trim in { { y = 0.8, h = 1.6 }, { y = H - 2.6, h = 1.2 } } do
		table.insert(
			parts,
			Decor.bit(
				geometry,
				"PillarTrim",
				Vector3.new(5.2, trim.h, 5.2),
				CFrame.new(at + Vector3.new(0, trim.y, 0)),
				look.cap,
				Enum.Material.Slate
			)
		)
	end
	table.insert(room.pillars, { position = at, radius = 2.5, parts = parts })
end

-- Something broke a pillar: only its foot is left, and it stops nothing.
function WorldBuilder.fellPillar(_world: World, room: RoomWorld, pillar: Pillar): boolean
	local index = table.find(room.pillars, pillar)
	if not index then
		return false
	end
	table.remove(room.pillars, index)
	room.grid = nil
	for i, p in pillar.parts or {} do
		if i == 2 then
			p.CanCollide = false -- its plinth stays, broken off
		else
			p:Destroy()
		end
	end
	return true
end

-- A wall across a two by two hall, too high to jump and low enough to see
-- over, with a gap in the middle of each half.
local DIVIDER, GAP = 8.5, 14
local function buildDivider(geometry: Instance, center: Vector3, look: any)
	local long = CELL - GAP
	for _, piece in { { -CELL + (long / 2) / 2, long / 2 }, { 0, long }, { CELL - (long / 2) / 2, long / 2 } } do
		local at = center + Vector3.new(0, 0, piece[1])
		part(
			geometry,
			"Divider",
			Vector3.new(3, DIVIDER, piece[2]),
			CFrame.new(at + Vector3.new(0, DIVIDER / 2, 0)),
			look.wall:Lerp(look.cap, 0.3),
			look.wallMaterial
		)
		Decor.bit(
			geometry,
			"DividerCap",
			Vector3.new(4, 0.8, piece[2] + 0.8),
			CFrame.new(at + Vector3.new(0, DIVIDER + 0.4, 0)),
			look.cap,
			Enum.Material.Slate
		)
	end
end

-- A two by two hall's floor in `n` by `n` slabs, so that its edges can fall.
local function buildTiles(geometry: Instance, room: RoomWorld, n: number, color: Color3, material: Enum.Material)
	local size = CELL * 2 / n
	for x = 1, n do
		for z = 1, n do
			local at = room.center + Vector3.new((x - 0.5) * size - CELL, -1, (z - 0.5) * size - CELL)
			local shade = if (x + z) % 2 == 0 then color else color:Lerp(Color3.new(0, 0, 0), 0.12)
			local slab = part(geometry, "Tile", Vector3.new(size - 0.15, 2, size - 0.15), CFrame.new(at), shade, material)
			table.insert(room.tiles, {
				part = slab,
				ring = Raids.ringOf(x, z, n),
				home = slab.CFrame,
				color = shade,
				material = material,
			})
		end
	end
end

-- The slabs of one ring, warned, dropped, or all put back.
function WorldBuilder.warnRing(room: RoomWorld, ring: number)
	for _, tile in room.tiles do
		if tile.ring == ring then
			tile.part.Color = tile.color:Lerp(Color3.fromHex("ff5a3a"), 0.6)
			tile.part.Material = Enum.Material.CrackedLava
		end
	end
end

function WorldBuilder.dropRing(room: RoomWorld, ring: number)
	for _, tile in room.tiles do
		if tile.ring == ring then
			tile.part.CanCollide = false
			TweenService:Create(tile.part, TweenInfo.new(1.1, Enum.EasingStyle.Quad, Enum.EasingDirection.In), {
				CFrame = tile.home * CFrame.new(0, -60, 0) * CFrame.Angles(0.4, 0, 0.3),
				Transparency = 1,
			}):Play()
		end
	end
	room.shrink = math.max(room.shrink, ring * CELL * 2 / math.sqrt(#room.tiles))
end

function WorldBuilder.raiseTiles(room: RoomWorld)
	for _, tile in room.tiles do
		tile.part.CanCollide = true
		tile.part.Color = tile.color
		tile.part.Material = tile.material
		TweenService:Create(tile.part, TweenInfo.new(0.6, Enum.EasingStyle.Quad), { CFrame = tile.home, Transparency = 0 }):Play()
	end
	room.shrink = 0
end

local function buildMotes(parent: Instance, center: Vector3, size: Vector3, color: Color3)
	local holder = part(parent, "Motes", size, CFrame.new(center + Vector3.new(0, H / 2, 0)), color, Enum.Material.SmoothPlastic)
	holder.Transparency = 1
	holder.CanCollide = false
	holder.CanQuery = false
	holder.CanTouch = false
	local emitter = Instance.new("ParticleEmitter")
	emitter.Color = ColorSequence.new(color)
	emitter.LightEmission = 1
	emitter.Size =
		NumberSequence.new({ NumberSequenceKeypoint.new(0, 0), NumberSequenceKeypoint.new(0.5, 0.18), NumberSequenceKeypoint.new(1, 0) })
	emitter.Transparency = NumberSequence.new(0.2)
	emitter.Lifetime = NumberRange.new(5, 9)
	emitter.Rate = 3 * size.X * size.Z / (CELL * CELL)
	emitter.Speed = NumberRange.new(0.3, 1)
	emitter.SpreadAngle = Vector2.new(180, 180)
	emitter.Acceleration = Vector3.new(0, 0.15, 0)
	emitter.Shape = Enum.ParticleEmitterShape.Box
	emitter.ShapeStyle = Enum.ParticleEmitterShapeStyle.Volume
	emitter.Parent = holder
end

-- The Tidal Cistern's dry places: a ledge in every corner that has room for
-- one, with that corner's lantern on it.
local ISLAND = { from = CELL / 2 - 13, to = CELL / 2 - 1.2 }
local function buildIslands(world: World, room: RoomWorld, look: any)
	for _, c in room.plan.cells do
		local centre = WorldBuilder.cellCenter(world.origin, c.x, c.z) - world.origin
		for _, sx in { -1, 1 } do
			for _, sz in { -1, 1 } do
				local xa, xb = centre.X + sx * ISLAND.from, centre.X + sx * ISLAND.to
				local za, zb = centre.Z + sz * ISLAND.from, centre.Z + sz * ISLAND.to
				local rect = { x0 = math.min(xa, xb), x1 = math.max(xa, xb), z0 = math.min(za, zb), z1 = math.max(za, zb) }
				local taken = false
				local function meets(other: Ways.Rect): boolean
					return other.x0 < rect.x1 and other.x1 > rect.x0 and other.z0 < rect.z1 and other.z1 > rect.z0
				end
				for _, block in room.blocks do
					taken = taken or meets(block.rect)
				end
				for _, pit in room.pits do
					taken = taken or meets(pit)
				end
				for _, ledge in room.ledges do
					taken = taken or meets(ledge.rect)
				end
				if not taken then
					local height = Layouts.KINDS.ledge.height
					table.insert(room.ledges, Furnish.ledge(world.geometry, world.origin, rect, height, look))
					room.rise = height
				end
			end
		end
	end
end

-- `dead` adds to the share of lanterns that start dead (heat, twists).
function WorldBuilder.build(plan: FloorGen.FloorPlan, origin: Vector3, parent: Instance, dead: number?): World
	local floor = Floors.byId[plan.floorId]
	local look = floor.look
	local folder = Instance.new("Model")
	folder.Name = "Run"
	local geometry = Instance.new("Folder")
	geometry.Name = "Geometry"
	geometry.Parent = folder
	local foes = Instance.new("Folder")
	foes.Name = "Foes"
	foes.Parent = folder
	local interact = Instance.new("Folder")
	interact.Name = "Interact"
	interact.Parent = folder
	local world: World = {
		folder = folder,
		geometry = geometry,
		foes = foes,
		interact = interact,
		origin = origin,
		plan = plan,
		floor = floor,
		rooms = {},
		doors = {},
		lanterns = {},
		props = {},
		seams = {},
		startPosition = WorldBuilder.cellCenter(origin, 0, 0) + Vector3.new(0, 4, 0),
	}
	local deadShare = floor.deadLanterns + (if plan.twist == "dim" then 0.25 else 0) + (dead or 0)
	local builtEdges: { [string]: boolean } = {}
	for _, id in plan.order do
		local room = plan.rooms[id]
		local rng = Rng.new(room.seed)
		local cells: { [string]: boolean } = {}
		local minP, maxP = Vector3.one * math.huge, -Vector3.one * math.huge
		for _, c in room.cells do
			cells[FloorGen.key(c.x, c.z)] = true
			local centre = WorldBuilder.cellCenter(origin, c.x, c.z)
			minP = minP:Min(centre)
			maxP = maxP:Max(centre)
		end
		local first = room.cells[1]
		local roomWorld: RoomWorld = {
			id = id,
			plan = room,
			cells = cells,
			lanterns = {},
			pillars = {},
			props = {},
			doors = room.portals,
			center = middleOf(origin, room.cells, (minP + maxP) / 2),
			anchor = WorldBuilder.cellCenter(origin, first.x, first.z),
			middle = (minP + maxP) / 2,
			mounts = {},
			tiles = {},
			shrink = 0,
			blocks = {},
			pits = {},
			ledges = {},
			rise = 0,
		}
		world.rooms[id] = roomWorld
		if room.layout then
			local built = Furnish.build(geometry, origin, room, look, function(at)
				buildPillar(geometry, roomWorld, at, look)
			end, function(p, position, rect, hits, loot, kind)
				local prop: Prop = {
					id = 0,
					part = p,
					position = position,
					radius = math.min(rect.x1 - rect.x0, rect.z1 - rect.z0) / 2,
					hp = hits,
					room = id,
					kind = kind,
					rect = rect,
					loot = loot,
				}
				keepProp(world, roomWorld, prop)
				return prop
			end)
			roomWorld.blocks, roomWorld.pits, roomWorld.ledges = built.blocks, built.pits, built.ledges
			roomWorld.rise = if #built.ledges > 0 then Layouts.KINDS.ledge.height else 0
			-- What stands in its middle stands on clear floor.
			roomWorld.center = WorldBuilder.clearNear(world, roomWorld, roomWorld.center, 4)
			roomWorld.anchor = WorldBuilder.clearNear(world, roomWorld, roomWorld.anchor, 4)
		end
		if floor.hazard == "tide" and (room.type == "combat" or room.type == "boss") then
			buildIslands(world, roomWorld, look)
		end
		-- Dressing has its own stream so it never shifts the layout's rolls.
		local decorRng = Rng.new(room.seed + 7919)
		local calm = room.type ~= "combat" and room.type ~= "boss"
		-- The boss room keeps an open well in its ceiling over the stair.
		local pictures = pictureWalls(plan, room)
		local hole: Decor.Hole? = if room.type == "boss" then { center = roomWorld.center, half = 6 } else nil
		if hole then
			Decor.lightWell(geometry, hole, look)
		end
		local floorColor = rng:pick(look.floor)
		if room.type == "boss" then
			floorColor = floorColor:Lerp(Color3.fromHex("5a3a2a"), 0.35)
		end
		if room.type == "dark" then
			floorColor = floorColor:Lerp(Color3.fromHex("2a1a26"), 0.55)
		end
		if room.tiles then
			buildTiles(geometry, roomWorld, room.tiles, floorColor, look.floorMaterial)
		end
		for _, c in room.cells do
			local centre = WorldBuilder.cellCenter(origin, c.x, c.z)
			if not room.tiles then
				local x0, z0 = c.x * CELL - T / 2, c.z * CELL - T / 2
				local whole = { x0 = x0, x1 = x0 + CELL + T, z0 = z0, z1 = z0 + CELL + T }
				Furnish.floor(geometry, origin, whole, roomWorld.pits, floorColor, look.floorMaterial)
			end
			-- Walls on every edge this room does not share with itself.
			for _, d in SIDES do
				if cells[FloorGen.key(c.x + d.x, c.z + d.z)] then
					continue
				end
				local pid = FloorGen.portalId(c, d)
				if builtEdges[pid] then
					continue
				end
				builtEdges[pid] = true
				buildEdge(world, c, d, plan.portals[pid], look)
			end
			-- This room's side of each of its walls.
			for _, d in SIDES do
				if not cells[FloorGen.key(c.x + d.x, c.z + d.z)] then
					local portal = plan.portals[FloorGen.portalId(c, d)]
					local hidden = portal ~= nil and portal.concealed == true
					Decor.wallSide(
						geometry,
						centre,
						d,
						portal ~= nil and not hidden,
						room.type,
						decorRng,
						look,
						hidden,
						pictures[FloorGen.portalId(c, d)]
					)
				end
			end
			buildMounts(world, roomWorld, c, centre, pictures)
			Decor.ceiling(geometry, centre, look, hole)
			if
				not hole
				or (Vector3.new(centre.X, 0, centre.Z) - Vector3.new(hole.center.X, 0, hole.center.Z)).Magnitude > hole.half + 4
			then
				if look.candles > 0 then
					Decor.chandelier(geometry, centre, decorRng)
				end
			end
			if calm then
				Decor.rug(geometry, centre, decorRng)
			end
			-- Lanterns stand near the corners; the cellar keeps many dead.
			local corner = CELL / 2 - 5
			for _, offset in
				if room.lanterns
					then {}
					else {
						Vector3.new(-corner, 0, -corner),
						Vector3.new(corner, 0, -corner),
						Vector3.new(-corner, 0, corner),
						Vector3.new(corner, 0, corner),
					}
			do
				if rng:chance(0.75) or #roomWorld.lanterns == 0 then
					-- Death keeps its room dark: every lantern there is cold.
					local burning = room.type ~= "dark"
						and (
							room.type == "start"
							or room.type == "shop"
							or room.type == "treasure"
							or room.type == "rest"
							or room.type == "secret"
							or room.type == "yard"
							or room.type == "folk"
							or not rng:chance(deadShare)
						)
					local at = centre + offset
					if not WorldBuilder.blocked(world, roomWorld, at, 1.3) then
						at = WorldBuilder.onFloor(world, at)
						table.insert(roomWorld.lanterns, buildLantern(world, geometry, at, burning, look.lamp))
					end
				end
			end
			-- Fights get pillars to hide behind and crates to break.
			if room.layout then
				for _ = 1, room.layout.crates do
					local along = rng:float(-0.4, 0.4) * CELL
					local wallSide = rng:pick({ -1, 1 }) * (CELL / 2 - 4.5)
					local at = centre + (if rng:chance(0.5) then Vector3.new(along, 0, wallSide) else Vector3.new(wallSide, 0, along))
					if
						math.abs(along) > 8 -- never in a doorway
						and WorldBuilder.inside(world, roomWorld, at, 3)
						and not WorldBuilder.blocked(world, roomWorld, at, 4.5)
					then
						buildProp(world, roomWorld, WorldBuilder.onFloor(world, at), rng)
					end
				end
			elseif room.type == "combat" or room.type == "boss" then
				local spots = if room.pillars
					then {}
					elseif rng:chance(0.5) then { Vector3.new(-CELL * 0.22, 0, -CELL * 0.18), Vector3.new(CELL * 0.22, 0, CELL * 0.18) }
					else { Vector3.new(CELL * 0.22, 0, -CELL * 0.18), Vector3.new(-CELL * 0.22, 0, CELL * 0.18) }
				for _, s in spots do
					if room.type == "boss" and #room.cells == 1 then
						s *= 1.35
					end
					buildPillar(geometry, roomWorld, centre + s, look)
				end
				if room.type == "combat" then
					for _ = 1, rng:int(1, 3) do
						local along = rng:float(-0.4, 0.4) * CELL
						local wallSide = rng:pick({ -1, 1 }) * (CELL / 2 - 4.5)
						local at = if rng:chance(0.5)
							then centre + Vector3.new(along, 0, wallSide)
							else centre + Vector3.new(wallSide, 0, along)
						if WorldBuilder.inside(world, roomWorld, at, 3) then
							buildProp(world, roomWorld, at, rng)
						end
					end
				end
			end
		end
		-- What a raid's room places for itself, from its middle.
		for _, l in room.lanterns or {} do
			table.insert(roomWorld.lanterns, buildLantern(world, geometry, roomWorld.center + Vector3.new(l.x, 0, l.z), l.lit, look.lamp))
		end
		for _, p in room.pillars or {} do
			buildPillar(geometry, roomWorld, roomWorld.center + Vector3.new(p.x, 0, p.z), look)
		end
		if room.divided then
			buildDivider(geometry, roomWorld.center, look)
		end
		buildMotes(geometry, (minP + maxP) / 2, Vector3.new(maxP.X - minP.X + CELL - 6, H - 2, maxP.Z - minP.Z + CELL - 6), look.motes)
	end
	Decor.applyLighting(look)
	-- RunDirector raises the stair after the boss falls; dress it once its
	-- light is attached.
	interact.ChildAdded:Connect(function(child)
		if child.Name == "Stair" and child:IsA("BasePart") then
			task.defer(Decor.dressStair, child)
		end
	end)
	folder.Parent = parent
	return world
end

return WorldBuilder
