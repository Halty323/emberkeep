--!strict
-- What stands in a fight room: 24 ways to furnish one, each a place to
-- fight in. Low walls to duck behind, high ones to lose sight behind,
-- ledges, pits with bridges over them, and furniture that breaks.
--
-- Pure data. A layout is a list of pieces in studs from the middle of the
-- room, drawn for one way round; `furnish` turns and mirrors it, leaves the
-- doorways free and checks that everything can be walked to
-- (Shared/Ways). The server's Furnish builds it.

local Config = require(script.Parent.Config)
local FloorGen = require(script.Parent.FloorGen)
local Floors = require(script.Parent.Floors)
local Rng = require(script.Parent.Rng)
local Ways = require(script.Parent.Ways)

local Layouts = {}

local CELL = Config.CELL

-- kind, x, z, width along x, depth along z. Rounds have no size.
export type Piece = { kind: string, x: number, z: number, w: number, d: number }
export type Layout = {
	id: string,
	name: string,
	shape: string, -- cell, hall, great or bend
	open: boolean?, -- room for a champion: no pits, nothing close together
	pieces: { Piece },
	crates: number, -- how many more crates and barrels along each cell's walls
	likes: { [string]: number }?, -- floors it suits, and how much oftener it is seen there
}

-- How each kind stands in the way.
--   height   studs; nothing here is over a jump but `high`, `shelf` and `press`
--   hits     how many blows break it; without it nothing does
Layouts.KINDS = {
	pillar = { height = Config.WALL_HEIGHT, round = 2.5 },
	low = { height = 3.4 },
	high = { height = 9 },
	ledge = { height = 3 },
	pit = { height = 0 },
	table = { height = 3.2, hits = 3 },
	bench = { height = 1.7, hits = 1 },
	shelf = { height = 9.5, hits = 5 },
	press = { height = 7, hits = 4 }, -- a cupboard
	crate = { height = 3.6, hits = 1 },
	jars = { height = 2.6, hits = 1 },
	powder = { height = 3.2, hits = 1 }, -- a keg that goes off
} :: { [string]: { height: number, round: number?, hits: number? } }

local function p(kind: string, x: number, z: number, w: number?, d: number?): Piece
	return { kind = kind, x = x, z = z, w = w or 3.6, d = d or w or 3.6 }
end

-- The same pieces again, mirrored: "x", "z" or both ways.
local function twice(pieces: { Piece }, ways: string): { Piece }
	local out = table.clone(pieces)
	for _, way in string.split(ways, "") do
		for _, piece in table.clone(out) do
			local other = table.clone(piece)
			if way == "x" then
				other.x = -other.x
			else
				other.z = -other.z
			end
			if other.x ~= piece.x or other.z ~= piece.z then
				table.insert(out, other)
			end
		end
	end
	return out
end

local function join(...: { Piece }): { Piece }
	local out = {}
	for _, list in { ... } do
		table.move(list, 1, #list, #out + 1, out)
	end
	return out
end

Layouts.list = {
	-- One cell: 48 studs a side, walls at 23.
	{
		id = "columns",
		name = "Columns",
		shape = "cell",
		open = true,
		crates = 2,
		pieces = twice({ p("pillar", 10.5, 9) }, "xz"),
	},
	{
		id = "well",
		name = "The well",
		shape = "cell",
		crates = 2,
		pieces = { p("pit", 0, 0, 11), p("jars", 17, 11), p("jars", -17, -11) },
		likes = { cistern = 2, crypt = 1.5 },
	},
	{
		id = "feast",
		name = "The long table",
		shape = "cell",
		crates = 0,
		pieces = join(
			{ p("table", -6, 0, 11, 4.4), p("table", 6, 0, 11, 4.4) },
			twice({ p("bench", 6, 5.4, 8, 1.6), p("press", 14.5, 20.6, 6, 3) }, "xz")
		),
		likes = { hearth = 2, halls = 1.5 },
	},
	{
		id = "aisles",
		name = "The aisles",
		shape = "cell",
		crates = 0,
		pieces = twice({ p("shelf", 7.5, 5.5, 11, 2.4), p("jars", 17, 0) }, "xz"),
		likes = { archive = 3 },
	},
	{
		id = "dais",
		name = "The dais",
		shape = "cell",
		crates = 2,
		pieces = join({ p("ledge", 0, 0, 17) }, { p("low", 0, 0, 5, 2) }),
		likes = { belfry = 1.5, hearth = 1.5 },
	},
	{
		id = "causeway",
		name = "The causeway",
		shape = "cell",
		crates = 0,
		pieces = join(twice({ p("pit", 11, 0, 6, 19) }, "x"), { p("low", 0, 6, 3, 2), p("low", 0, -6, 3, 2) }),
		likes = { cistern = 2, kiln = 1.5 },
	},
	{
		id = "pinwheel",
		name = "The pinwheel",
		shape = "cell",
		open = true,
		crates = 1,
		pieces = {
			p("low", -6, -9, 13, 2.2),
			p("low", 9, -6, 2.2, 13),
			p("low", 6, 9, 13, 2.2),
			p("low", -9, 6, 2.2, 13),
		},
	},
	{
		id = "stores",
		name = "The storeroom",
		shape = "cell",
		crates = 3,
		pieces = join(
			twice({ p("crate", 9, 7), p("crate", 12.8, 7), p("crate", 9, 10.8) }, "xz"),
			{ p("powder", 3.5, 0), p("powder", -3.5, 0) }
		),
		likes = { cellar = 2.5, kiln = 1.5 },
	},
	{
		id = "screen",
		name = "The screen",
		shape = "cell",
		crates = 2,
		pieces = join({ p("high", 0, 0, 21, 2) }, twice({ p("low", 10, 10, 6, 2) }, "xz")),
		likes = { crypt = 1.5 },
	},
	-- Two cells in a row: 96 by 48, drawn along x.
	{
		id = "bridge",
		name = "The bridge",
		shape = "hall",
		crates = 1,
		pieces = join({ p("pit", 0, 14, 10, 18), p("pit", 0, -14, 10, 18) }, twice({ p("low", 12, 9, 2.2, 8), p("pillar", 32, 10) }, "xz")),
		likes = { cistern = 2, belfry = 1.5 },
	},
	{
		id = "balconies",
		name = "The balconies",
		shape = "hall",
		crates = 1,
		pieces = join(
			twice({ p("ledge", 0, 16.5, 30, 13) }, "z"),
			twice({ p("low", 9, 11, 7, 1.6) }, "xz"),
			twice({ p("pillar", 25, 0) }, "x")
		),
		likes = { hearth = 2, belfry = 1.5 },
	},
	{
		id = "colonnade",
		name = "The colonnade",
		shape = "hall",
		open = true,
		crates = 1,
		pieces = twice({ p("pillar", 9, 9), p("pillar", 34, 9) }, "xz"),
		likes = { halls = 2 },
	},
	{
		id = "banquet",
		name = "The banquet",
		shape = "hall",
		crates = 0,
		pieces = join(
			twice({ p("table", 7, 0, 12, 4.4), p("table", 27, 0, 12, 4.4) }, "x"),
			twice({ p("bench", 7, 5.4, 9, 1.6), p("bench", 27, 5.4, 9, 1.6) }, "xz")
		),
		likes = { hearth = 2, crypt = 1.5 },
	},
	{
		id = "barricades",
		name = "The barricades",
		shape = "hall",
		open = true,
		crates = 1,
		pieces = {
			p("low", -27, -6, 2.2, 15),
			p("low", -9, 6, 2.2, 15),
			p("low", 9, -6, 2.2, 15),
			p("low", 27, 6, 2.2, 15),
			p("jars", -18, 4),
			p("jars", 18, -4),
		},
	},
	{
		id = "stacks",
		name = "The stacks",
		shape = "hall",
		crates = 0,
		pieces = twice({ p("shelf", 0, 11, 2.4, 13), p("shelf", 13, 11, 2.4, 13), p("shelf", 34, 9, 2.4, 11) }, "xz"),
		likes = { archive = 3 },
	},
	-- Four cells: 96 a side.
	{
		id = "crossing",
		name = "The crossing",
		shape = "great",
		crates = 1,
		pieces = join(
			twice({ p("pit", 14, 14, 15) }, "xz"),
			twice({ p("low", 0, 33, 9, 2.2) }, "z"),
			twice({ p("low", 33, 0, 2.2, 9) }, "x")
		),
		likes = { cistern = 2, kiln = 1.5 },
	},
	{
		id = "stage",
		name = "The stage",
		shape = "great",
		crates = 1,
		pieces = join({ p("ledge", 0, 0, 26) }, twice({ p("pillar", 19, 19), p("low", 8, 8, 6, 2) }, "xz")),
		likes = { hearth = 2, belfry = 2 },
	},
	{
		id = "warren",
		name = "The warren",
		shape = "great",
		crates = 1,
		pieces = join(
			{ p("high", -13, -26, 2, 20), p("high", 13, 26, 2, 20), p("high", 26, -13, 20, 2), p("high", -26, 13, 20, 2) },
			{ p("high", -13, 6, 2, 13), p("high", 13, -6, 2, 13) },
			twice({ p("crate", 32, 32), p("jars", 32, 27.5) }, "xz")
		),
		likes = { crypt = 2, archive = 1.5 },
	},
	{
		id = "market",
		name = "The market",
		shape = "great",
		open = true,
		crates = 2,
		pieces = join(
			twice({ p("table", 13, 13, 9, 4), p("press", 13, 24, 6, 3), p("crate", 23, 13), p("crate", 26.8, 13) }, "xz"),
			{ p("powder", 0, 13), p("powder", 0, -13) }
		),
		likes = { cellar = 2, kiln = 1.5 },
	},
	{
		id = "keep",
		name = "The keep",
		shape = "great",
		crates = 1,
		pieces = join(
			twice({ p("pit", 19, 0, 7, 14) }, "x"),
			twice({ p("pit", 0, 19, 14, 7) }, "z"),
			twice({ p("pillar", 6, 6) }, "xz"),
			twice({ p("low", 32, 32, 8, 2.2) }, "xz")
		),
		likes = { hearth = 1.5, belfry = 1.5 },
	},
	-- Three cells round a corner. The bend is at -24,-24; the arms run
	-- along +x and +z, and the quarter at +x,+z is another room's.
	{
		id = "tower_foot",
		name = "The tower's foot",
		shape = "bend",
		crates = 1,
		pieces = {
			p("ledge", -24, -24, 17),
			p("pillar", -24, -24),
			p("low", 16, -31, 2.2, 9),
			p("low", 30, -18, 2.2, 9),
			p("low", -31, 16, 9, 2.2),
			p("low", -18, 30, 9, 2.2),
		},
	},
	{
		id = "broken_walk",
		name = "The broken walk",
		shape = "bend",
		crates = 1,
		pieces = {
			p("pit", 8, -30, 11, 12),
			p("pit", 30, -17, 11, 12),
			p("pit", -30, 8, 12, 11),
			p("pit", -17, 30, 12, 11),
			p("pillar", -24, -24),
		},
		likes = { cistern = 1.5, crypt = 1.5 },
	},
	{
		id = "reading_corner",
		name = "The reading corner",
		shape = "bend",
		crates = 0,
		pieces = {
			p("table", -24, -24, 9, 5),
			p("bench", -24, -18.4, 7, 1.6),
			p("bench", -24, -29.6, 7, 1.6),
			p("shelf", 10, -34, 2.4, 12),
			p("shelf", 20, -14, 2.4, 12),
			p("shelf", 32, -34, 2.4, 12),
			p("shelf", -34, 10, 12, 2.4),
			p("shelf", -14, 20, 12, 2.4),
			p("shelf", -34, 32, 12, 2.4),
		},
		likes = { archive = 3 },
	},
	{
		id = "powder_road",
		name = "The powder road",
		shape = "bend",
		open = true,
		crates = 2,
		pieces = {
			p("low", 4, -24, 2.2, 11),
			p("low", -24, 4, 11, 2.2),
			p("powder", 10, -30),
			p("powder", 24, -16),
			p("powder", -30, 10),
			p("powder", -16, 24),
			p("pillar", 33, -31),
			p("pillar", -31, 33),
			p("crate", -17, -31),
			p("crate", -31, -17),
		},
		likes = { cellar = 2, kiln = 2 },
	},
} :: { Layout }

Layouts.byId = {} :: { [string]: Layout }
for _, layout in Layouts.list do
	Layouts.byId[layout.id] = layout
end

-- What a room is given: which layout, and its pieces as they stand.
export type Furnished = { id: string, pieces: { Piece }, crates: number }

local SHAPES = { "cell", "hall", "bend", "great" }
function Layouts.shapeOf(room: FloorGen.Room): string
	return SHAPES[#room.cells]
end

-- The middle of the box round a room, in studs from the floor's corner.
function Layouts.middle(room: FloorGen.Room): (number, number)
	local x0: number, x1: number, z0: number, z1: number = math.huge, -math.huge, math.huge, -math.huge
	for _, c in room.cells do
		x0, x1 = math.min(x0, c.x), math.max(x1, c.x)
		z0, z1 = math.min(z0, c.z), math.max(z1, c.z)
	end
	return (x0 + x1 + 1) / 2 * CELL, (z0 + z1 + 1) / 2 * CELL
end

-- A piece turned by quarter turns, after being mirrored.
local function turned(piece: Piece, turns: number, flip: boolean): Piece
	local x, z, w, d = piece.x, piece.z, piece.w, piece.d
	if flip then
		z = -z
	end
	for _ = 1, turns % 4 do
		x, z, w, d = -z, x, d, w
	end
	return { kind = piece.kind, x = x + 0, z = z + 0, w = w, d = d }
end

function Layouts.rectOf(piece: Piece, mx: number, mz: number): Ways.Rect
	return {
		x0 = mx + piece.x - piece.w / 2,
		x1 = mx + piece.x + piece.w / 2,
		z0 = mz + piece.z - piece.d / 2,
		z1 = mz + piece.z + piece.d / 2,
	}
end

local function overlap(a: Ways.Rect, b: Ways.Rect, by: number): boolean
	return a.x0 < b.x1 + by and a.x1 > b.x0 - by and a.z0 < b.z1 + by and a.z1 > b.z0 - by
end

-- The floor in front of each of a room's doorways, which stays free.
local DOOR_DEEP = 9
function Layouts.thresholds(plan: FloorGen.FloorPlan, room: FloorGen.Room): { Ways.Rect }
	local out = {}
	for _, pid in room.portals do
		local portal = plan.portals[pid]
		local x = (portal.cell.x + 0.5 + portal.dir.x / 2) * CELL
		local z = (portal.cell.z + 0.5 + portal.dir.z / 2) * CELL
		local half = Config.DOOR_WIDTH / 2
		if portal.dir.x ~= 0 then
			table.insert(out, { x0 = x - DOOR_DEEP, x1 = x + DOOR_DEEP, z0 = z - half, z1 = z + half })
		else
			table.insert(out, { x0 = x - half, x1 = x + half, z0 = z - DOOR_DEEP, z1 = z + DOOR_DEEP })
		end
	end
	return out
end

function Layouts.cellsOf(room: FloorGen.Room): { [string]: boolean }
	local cells = {}
	for _, c in room.cells do
		cells[FloorGen.key(c.x, c.z)] = true
	end
	return cells
end

-- What of a room's furniture is in a walker's way.
function Layouts.gridOf(room: FloorGen.Room, pieces: { Piece }): Ways.Grid
	local mx, mz = Layouts.middle(room)
	local rects, rounds = {}, {}
	for _, piece in pieces do
		local round = Layouts.KINDS[piece.kind].round
		if round then
			table.insert(rounds, { x = mx + piece.x, z = mz + piece.z, r = round })
		elseif piece.kind ~= "ledge" then
			table.insert(rects, Layouts.rectOf(piece, mx, mz))
		end
	end
	return Ways.new(Layouts.cellsOf(room), rects, rounds)
end

-- Whether everyone can get everywhere, from every doorway.
function Layouts.works(plan: FloorGen.FloorPlan, room: FloorGen.Room, pieces: { Piece }): boolean
	local grid = Layouts.gridOf(room, pieces)
	local first: number? = nil
	for _, rect in Layouts.thresholds(plan, room) do
		local node = Ways.nearest(grid, (rect.x0 + rect.x1) / 2, (rect.z0 + rect.z1) / 2, 4)
		if not node then
			return false
		end
		first = first or node
		if Ways.field(grid, first :: number)[node] == nil then
			return false
		end
	end
	return first == nil or Ways.whole(grid, first)
end

-- One way round for a room of its shape.
local function lay(plan: FloorGen.FloorPlan, room: FloorGen.Room, layout: Layout, turns: number, flip: boolean): { Piece }
	local mx, mz = Layouts.middle(room)
	local doors = Layouts.thresholds(plan, room)
	local out: { Piece } = {}
	for _, piece in layout.pieces do
		local t = turned(piece, turns, flip)
		local rect = Layouts.rectOf(t, mx, mz)
		local clear = true
		for _, door in doors do
			if overlap(rect, door, 0.5) then
				clear = false
			end
		end
		if clear then
			table.insert(out, t)
		end
	end
	return out
end

-- Quarter turns that fit a layout of this room's shape onto it.
local function fits(room: FloorGen.Room): { number }
	if #room.cells == 2 then
		return if room.cells[1].x == room.cells[2].x then { 1, 3 } else { 0, 2 }
	elseif #room.cells == 3 then
		local own = Layouts.cellsOf(room)
		local x0, z0 = math.huge, math.huge
		for _, c in room.cells do
			x0, z0 = math.min(x0, c.x), math.min(z0, c.z)
		end
		-- The empty quarter goes round +x+z, -x+z, -x-z, +x-z.
		for turns, corner in { { 1, 1 }, { 0, 1 }, { 0, 0 }, { 1, 0 } } do
			if not own[FloorGen.key(x0 + corner[1], z0 + corner[2])] then
				return { turns - 1 }
			end
		end
	end
	return { 0, 1, 2, 3 }
end

-- Furnishes one room. `open` leaves room for a champion.
function Layouts.furnishRoom(plan: FloorGen.FloorPlan, room: FloorGen.Room, open: boolean?, only: string?): Furnished
	local rng = Rng.derive("layout", plan.seed, plan.number, room.id)
	local shape = Layouts.shapeOf(room)
	local pool: { Layout } = {}
	for _, layout in Layouts.list do
		if layout.shape == shape and (layout.open or not open) and (not only or layout.id == only) then
			table.insert(pool, layout)
		end
	end
	local turns = fits(room)
	while #pool > 0 do
		local layout = rng:weighted(pool, function(l: Layout)
			return (l.likes and (l.likes[plan.floorId] or l.likes[Floors.home(plan.floorId)])) or 1
		end) :: Layout
		table.remove(pool, table.find(pool, layout) :: number)
		-- An L has one way round and no mirror image but its own.
		local pieces = lay(plan, room, layout, rng:pick(turns), #room.cells ~= 3 and rng:chance(0.5))
		if #pieces >= 2 and Layouts.works(plan, room, pieces) then
			return { id = layout.id, pieces = pieces, crates = layout.crates }
		end
	end
	return { id = "bare", pieces = {}, crates = 2 }
end

-- Furnishes a floor's fight rooms. `champion` is the room one stands in.
function Layouts.furnish(plan: FloorGen.FloorPlan, champion: string?)
	local last = ""
	for _, id in plan.order do
		local room = plan.rooms[id]
		if room.type == "combat" then
			room.layout = Layouts.furnishRoom(plan, room, id == champion)
			last = (room.layout :: Furnished).id
		end
	end
	return last
end

return Layouts
