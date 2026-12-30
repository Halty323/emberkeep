--!strict
-- Builds what a room's layout asks for (Shared/Layouts): low walls and
-- high ones, ledges with a step up to them, pits with dark under them, and
-- furniture that breaks. Each piece is one plain solid box that spells and
-- feet meet, with the looks put on as small parts inside it.

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Config = require(Shared.Config)
local Floors = require(Shared.Floors)
local Layouts = require(Shared.Layouts)
local Rng = require(Shared.Rng)
local Ways = require(Shared.Ways)

local Decor = require(script.Parent.Decor)

local Furnish = {}

export type Block = { kind: string, rect: Ways.Rect, height: number, prop: any?, smash: (() -> ())? }
export type Ledge = { rect: Ways.Rect, inner: Ways.Rect, height: number }

local H = Config.WALL_HEIGHT
local PIT_DEEP = 18
Furnish.STEP = 2 -- how wide the step round a ledge is

local TIMBER = Color3.fromHex("7a5a38")
local DARK_TIMBER = Color3.fromHex("4a3624")
local IRON = Color3.fromHex("3a3a40")
local CLAY = { Color3.fromHex("9a6a48"), Color3.fromHex("7f8a78"), Color3.fromHex("b08a5a") }
local BOOKS =
	{ Color3.fromHex("6e2b23"), Color3.fromHex("2f4a5e"), Color3.fromHex("4b5a2e"), Color3.fromHex("7a5a2a"), Color3.fromHex("4a3050") }
local NAMES = {
	low = "LowWall",
	high = "HighWall",
	table = "LongTable",
	bench = "Bench",
	shelf = "Bookcase",
	press = "Press",
	crate = "Crate",
	jars = "Jars",
	powder = "Powder",
}

local function solid(parent: Instance, name: string, size: Vector3, at: Vector3, color: Color3, material: Enum.Material): Part
	local p = Instance.new("Part")
	p.Name = name
	p.Anchored = true
	p.Size = size
	p.CFrame = CFrame.new(at)
	p.Color = color
	p.Material = material
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	p.Parent = parent
	return p
end

-- A rect in studs from the floor's corner as a size and a middle.
local function box(origin: Vector3, r: Ways.Rect, bottom: number, height: number): (Vector3, Vector3)
	return Vector3.new(r.x1 - r.x0, height, r.z1 - r.z0), origin + Vector3.new((r.x0 + r.x1) / 2, bottom + height / 2, (r.z0 + r.z1) / 2)
end

-- What is left of some rects once a hole is cut in them.
local function cut(rects: { Ways.Rect }, hole: Ways.Rect): { Ways.Rect }
	local out = {}
	for _, r in rects do
		if hole.x0 >= r.x1 or hole.x1 <= r.x0 or hole.z0 >= r.z1 or hole.z1 <= r.z0 then
			table.insert(out, r)
			continue
		end
		local x0, x1 = math.max(r.x0, hole.x0), math.min(r.x1, hole.x1)
		for _, piece in
			{
				{ x0 = r.x0, x1 = hole.x0, z0 = r.z0, z1 = r.z1 },
				{ x0 = hole.x1, x1 = r.x1, z0 = r.z0, z1 = r.z1 },
				{ x0 = x0, x1 = x1, z0 = r.z0, z1 = hole.z0 },
				{ x0 = x0, x1 = x1, z0 = hole.z1, z1 = r.z1 },
			}
		do
			if piece.x1 - piece.x0 > 0.05 and piece.z1 - piece.z0 > 0.05 then
				table.insert(out, piece)
			end
		end
	end
	return out
end
Furnish.cut = cut

-- A cell's floor, with its pits left out.
function Furnish.floor(parent: Instance, origin: Vector3, cell: Ways.Rect, pits: { Ways.Rect }, color: Color3, material: Enum.Material)
	local rects = { cell }
	for _, pit in pits do
		rects = cut(rects, pit)
	end
	for _, r in rects do
		local size, at = box(origin, r, -2, 2)
		solid(parent, "Floor", size, at, color, material)
	end
end

local function pit(parent: Instance, origin: Vector3, r: Ways.Rect, look: Floors.Look)
	local dark = look.base:Lerp(Color3.new(0, 0, 0), 0.55)
	for _, side in
		{
			{ x0 = r.x0 - 1, x1 = r.x0, z0 = r.z0 - 1, z1 = r.z1 + 1 },
			{ x0 = r.x1, x1 = r.x1 + 1, z0 = r.z0 - 1, z1 = r.z1 + 1 },
			{ x0 = r.x0, x1 = r.x1, z0 = r.z0 - 1, z1 = r.z0 },
			{ x0 = r.x0, x1 = r.x1, z0 = r.z1, z1 = r.z1 + 1 },
		}
	do
		local size, at = box(origin, side, -2 - PIT_DEEP, PIT_DEEP)
		solid(parent, "PitWall", size, at, dark, Enum.Material.Slate).CanQuery = false
		-- A pale lip, so that the edge is seen in any light.
		local lip, over = box(origin, side, 0, 0.14)
		Decor.bit(parent, "PitLip", lip, CFrame.new(over), look.cap:Lerp(Color3.new(1, 1, 1), 0.18), Enum.Material.Slate)
	end
	local size, at = box(origin, r, -2 - PIT_DEEP, 1)
	local bottom = solid(parent, "PitFloor", size, at, Color3.new(0.01, 0.01, 0.02), Enum.Material.SmoothPlastic)
	bottom.CanQuery = false
	bottom.CastShadow = false
end

local function inset(r: Ways.Rect, by: number): Ways.Rect
	return { x0 = r.x0 + by, x1 = r.x1 - by, z0 = r.z0 + by, z1 = r.z1 - by }
end

local function ledge(parent: Instance, origin: Vector3, r: Ways.Rect, height: number, look: Floors.Look): Ledge
	local inner = inset(r, Furnish.STEP)
	local stone = look.wall:Lerp(look.cap, 0.45)
	local size, at = box(origin, r, 0, height / 2)
	solid(parent, "Ledge", size, at, stone:Lerp(look.base, 0.25), look.wallMaterial)
	size, at = box(origin, inner, 0, height)
	solid(parent, "Ledge", size, at, stone, look.wallMaterial)
	size, at = box(origin, inset(r, Furnish.STEP - 0.3), height - 0.25, 0.4)
	Decor.bit(parent, "LedgeTrim", size, CFrame.new(at), look.cap, Enum.Material.Slate)
	return { rect = r, inner = inner, height = height }
end

Furnish.ledge = ledge

-- The looks of each kind, given its solid box and where its foot stands.
type Dress = (box: Part, foot: Vector3, w: number, d: number, h: number, look: Floors.Look, rng: Rng.Rng) -> ()

local DRESS: { [string]: Dress } = {}

local function bit(parent: Instance, size: Vector3, at: Vector3, color: Color3, material: Enum.Material, turn: number?): Part
	return Decor.bit(parent, "Bit", size, CFrame.new(at) * CFrame.Angles(0, turn or 0, 0), color, material)
end

function DRESS.low(body, foot, w, d, h, look)
	body.Transparency = 0
	body.Color = look.wall:Lerp(look.cap, 0.3)
	body.Material = look.wallMaterial
	bit(body, Vector3.new(w + 0.6, 0.5, d + 0.6), foot + Vector3.new(0, h - 0.1, 0), look.cap, Enum.Material.Slate)
	bit(body, Vector3.new(w + 0.5, 0.7, d + 0.5), foot + Vector3.new(0, 0.35, 0), look.base, Enum.Material.Slate)
end

function DRESS.high(body, foot, w, d, h, look)
	DRESS.low(body, foot, w, d, h, look, nil :: any)
	-- Slits to peer through, painted on.
	local along = w > d
	local length = math.max(w, d)
	for i = 1, math.floor(length / 6) do
		local s = -length / 2 + (i - 0.5) * 6 + (length % 6) / 2
		local at = foot + (if along then Vector3.new(s, h * 0.62, 0) else Vector3.new(0, h * 0.62, s))
		bit(
			body,
			if along then Vector3.new(0.7, 3, d + 0.1) else Vector3.new(w + 0.1, 3, 0.7),
			at,
			look.base:Lerp(Color3.new(0, 0, 0), 0.5),
			Enum.Material.SmoothPlastic
		)
	end
end

function DRESS.table(body, foot, w, d, h, _, rng)
	bit(body, Vector3.new(w, 0.55, d), foot + Vector3.new(0, h - 0.28, 0), TIMBER, Enum.Material.WoodPlanks)
	for _, sx in { -1, 1 } do
		for _, sz in { -1, 1 } do
			local at = foot + Vector3.new(sx * (w / 2 - 0.6), (h - 0.5) / 2, sz * (d / 2 - 0.6))
			bit(body, Vector3.new(0.7, h - 0.5, 0.7), at, DARK_TIMBER, Enum.Material.Wood)
		end
	end
	local long = math.max(w, d)
	for i = 1, math.floor(long / 3.2) do
		local s = -long / 2 + i * 3.2 - 0.8
		local side = (if i % 2 == 0 then 1 else -1) * (math.min(w, d) / 2 - 1.1)
		local at = foot + (if w > d then Vector3.new(s, h, side) else Vector3.new(side, h, s))
		if rng:chance(0.3) then
			Decor.candle(body, at, rng:float(0.6, 1.3))
		else
			local plate = Decor.bit(
				body,
				"Bit",
				Vector3.new(0.15, 1.3, 1.3),
				CFrame.new(at + Vector3.new(0, 0.08, 0)) * CFrame.Angles(0, 0, math.rad(90)),
				Color3.fromHex("a8a090"),
				Enum.Material.Metal
			)
			plate.Shape = Enum.PartType.Cylinder
		end
	end
end

function DRESS.bench(body, foot, w, d, h)
	bit(body, Vector3.new(w, 0.4, d), foot + Vector3.new(0, h - 0.2, 0), TIMBER, Enum.Material.WoodPlanks)
	for _, s in { -1, 1 } do
		local along = if w > d then Vector3.new(s * (w / 2 - 0.8), 0, 0) else Vector3.new(0, 0, s * (d / 2 - 0.8))
		local size = if w > d then Vector3.new(0.5, h - 0.4, d * 0.8) else Vector3.new(w * 0.8, h - 0.4, 0.5)
		bit(body, size, foot + along + Vector3.new(0, (h - 0.4) / 2, 0), DARK_TIMBER, Enum.Material.Wood)
	end
end

function DRESS.shelf(body, foot, w, d, h, _, rng)
	local along = w > d
	local long, deep = math.max(w, d), math.min(w, d)
	local function put(s: number, y: number, length: number, height: number, thick: number, color: Color3, material: Enum.Material)
		bit(
			body,
			if along then Vector3.new(length, height, thick) else Vector3.new(thick, height, length),
			foot + (if along then Vector3.new(s, y, 0) else Vector3.new(0, y, s)),
			color,
			material
		)
	end
	put(0, h / 2, long, h, deep * 0.2, DARK_TIMBER, Enum.Material.Wood)
	for _, s in { -1, 1 } do
		put(s * (long / 2 - 0.2), h / 2, 0.4, h, deep, TIMBER, Enum.Material.Wood)
	end
	for level = 0, 3 do
		local y = 0.2 + level * (h - 0.4) / 3
		put(0, y, long, 0.35, deep, TIMBER, Enum.Material.Wood)
		if level < 3 then
			-- Books in runs of one colour: a few parts, read as many.
			local s = -long / 2 + 0.5
			while s < long / 2 - 1.2 do
				local run = math.min(rng:float(1.1, 2.6), long / 2 - 0.5 - s)
				if rng:chance(0.85) then
					local tall = rng:float(1.7, 2.4)
					put(s + run / 2, y + 0.18 + tall / 2, run, tall, deep * 0.8, rng:pick(BOOKS), Enum.Material.Fabric)
				end
				s += run + 0.1
			end
		end
	end
end

function DRESS.press(body, foot, w, d, h)
	body.Transparency = 0
	body.Color = TIMBER
	body.Material = Enum.Material.WoodPlanks
	bit(body, Vector3.new(w + 0.5, 0.5, d + 0.5), foot + Vector3.new(0, h, 0), DARK_TIMBER, Enum.Material.Wood)
	local along = w > d
	bit(
		body,
		if along then Vector3.new(0.2, h - 1, d + 0.15) else Vector3.new(w + 0.15, h - 1, 0.2),
		foot + Vector3.new(0, h / 2, 0),
		DARK_TIMBER,
		Enum.Material.Wood
	)
	for _, s in { -0.5, 0.5 } do
		bit(
			body,
			if along then Vector3.new(0.25, 0.7, d + 0.4) else Vector3.new(w + 0.4, 0.7, 0.25),
			foot + (if along then Vector3.new(s, h / 2, 0) else Vector3.new(0, h / 2, s)),
			IRON,
			Enum.Material.Metal
		)
	end
end

function DRESS.crate(body, foot, w, d, h)
	body.Transparency = 0
	body.Color = TIMBER
	body.Material = Enum.Material.WoodPlanks
	bit(body, Vector3.new(w + 0.2, 0.5, d + 0.2), foot + Vector3.new(0, 0.5, 0), DARK_TIMBER, Enum.Material.Wood)
	bit(body, Vector3.new(w + 0.2, 0.5, d + 0.2), foot + Vector3.new(0, h - 0.5, 0), DARK_TIMBER, Enum.Material.Wood)
end

function DRESS.jars(body, foot, _, _, h, _, rng)
	for i = 0, 2 do
		local a = i / 3 * math.pi * 2 + rng:float(0, 1)
		local tall = h * rng:float(0.65, 1)
		local at = foot + Vector3.new(math.cos(a) * 1, 0, math.sin(a) * 1)
		local jar = Decor.bit(
			body,
			"Bit",
			Vector3.new(tall * 0.8, 1.5, 1.5),
			CFrame.new(at + Vector3.new(0, tall * 0.4, 0)) * CFrame.Angles(0, 0, math.rad(90)),
			rng:pick(CLAY),
			Enum.Material.SmoothPlastic
		)
		jar.Shape = Enum.PartType.Cylinder
		local neck = Decor.bit(
			body,
			"Bit",
			Vector3.new(tall * 0.25, 0.9, 0.9),
			CFrame.new(at + Vector3.new(0, tall * 0.88, 0)) * CFrame.Angles(0, 0, math.rad(90)),
			DARK_TIMBER,
			Enum.Material.SmoothPlastic
		)
		neck.Shape = Enum.PartType.Cylinder
	end
end

function DRESS.powder(body, foot, _, _, h)
	local up = CFrame.Angles(0, 0, math.rad(90))
	local keg = Decor.bit(
		body,
		"Bit",
		Vector3.new(h, 2.9, 2.9),
		CFrame.new(foot + Vector3.new(0, h / 2, 0)) * up,
		Color3.fromHex("8a3a26"),
		Enum.Material.WoodPlanks
	)
	keg.Shape = Enum.PartType.Cylinder
	for _, y in { 0.25, 0.75 } do
		local hoop =
			Decor.bit(body, "Bit", Vector3.new(0.35, 3.1, 3.1), CFrame.new(foot + Vector3.new(0, h * y, 0)) * up, IRON, Enum.Material.Metal)
		hoop.Shape = Enum.PartType.Cylinder
	end
	-- The fuse, so nobody takes it for a barrel.
	bit(body, Vector3.new(0.2, 1, 0.2), foot + Vector3.new(0, h + 0.4, 0), Color3.fromHex("d8c8a0"), Enum.Material.Fabric)
	local spark = bit(body, Vector3.one * 0.5, foot + Vector3.new(0, h + 1, 0), Color3.fromHex("ff8a3a"), Enum.Material.Neon)
	spark.Shape = Enum.PartType.Ball
	spark.CastShadow = false
end

export type Built = { blocks: { Block }, pits: { Ways.Rect }, ledges: { Ledge } }

-- Where a room's pits are, before its floor is laid.
function Furnish.pits(room: any): { Ways.Rect }
	local out = {}
	if room.layout then
		local mx, mz = Layouts.middle(room)
		for _, piece in room.layout.pieces do
			if piece.kind == "pit" then
				table.insert(out, Layouts.rectOf(piece, mx, mz))
			end
		end
	end
	return out
end

-- Builds a room's furniture. `pillar(at)` and `breakable(part, position,
-- hits, loot)` hand back to WorldBuilder what it keeps lists of.
function Furnish.build(
	parent: Instance,
	origin: Vector3,
	room: any,
	look: Floors.Look,
	pillar: (Vector3) -> (),
	breakable: (part: BasePart, position: Vector3, rect: Ways.Rect, hits: number, loot: boolean, kind: string) -> any
): Built
	local built: Built = { blocks = {}, pits = Furnish.pits(room), ledges = {} }
	local mx, mz = Layouts.middle(room)
	local rng = Rng.derive("furnish", room.seed)
	for _, r in built.pits do
		pit(parent, origin, r, look)
	end
	for _, piece in room.layout.pieces do
		if piece.kind == "ledge" then
			table.insert(built.ledges, ledge(parent, origin, Layouts.rectOf(piece, mx, mz), Layouts.KINDS.ledge.height, look))
		end
	end
	for _, piece in room.layout.pieces do
		local kind = Layouts.KINDS[piece.kind]
		if piece.kind == "pit" or piece.kind == "ledge" then
			continue
		end
		local foot = origin + Vector3.new(mx + piece.x, Furnish.height(built.ledges, mx + piece.x, mz + piece.z), mz + piece.z)
		if piece.kind == "pillar" then
			pillar(Vector3.new(foot.X, origin.Y, foot.Z))
			continue
		end
		local rect = Layouts.rectOf(piece, mx, mz)
		local body = solid(
			parent,
			NAMES[piece.kind],
			Vector3.new(piece.w, kind.height, piece.d),
			foot + Vector3.new(0, kind.height / 2, 0),
			TIMBER,
			Enum.Material.Wood
		)
		body.Transparency = 1
		DRESS[piece.kind](body, foot, piece.w, piece.d, kind.height, look, rng)
		local block: Block = { kind = piece.kind, rect = rect, height = kind.height }
		if kind.hits then
			local loot = (piece.kind == "crate" or piece.kind == "jars" or piece.kind == "press") and rng:chance(0.35)
			block.prop = breakable(body, body.CFrame.Position, rect, kind.hits, loot, piece.kind)
			block.prop.block = block
		end
		table.insert(built.blocks, block)
	end
	return built
end

-- How high the floor is at a point, in studs from the floor's corner.
function Furnish.height(ledges: { Ledge }, x: number, z: number): number
	for _, l in ledges do
		if x > l.inner.x0 and x < l.inner.x1 and z > l.inner.z0 and z < l.inner.z1 then
			return l.height
		elseif x > l.rect.x0 and x < l.rect.x1 and z > l.rect.z0 and z < l.rect.z1 then
			return l.height / 2
		end
	end
	return 0
end

Furnish.TALL = H

return Furnish
