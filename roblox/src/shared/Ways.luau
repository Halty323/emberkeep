--!strict
-- Where things can walk in a room that has furniture and pits in it. A room
-- is cut into small squares; from any point, a flood of steps says which
-- way is shortest to it. Foes and test bots follow that, and a layout is
-- checked with it before anyone sees it (Shared/Layouts).
--
-- Pure data: positions are studs from the floor's corner, as x and z.

local Config = require(script.Parent.Config)

local Ways = {}

local CELL = Config.CELL
Ways.STEP = 3 -- studs a side
Ways.ROOM = 2.4 -- how much room a walker needs around it
local N = CELL / Ways.STEP
local WALL = Config.WALL_THICKNESS / 2

export type Rect = { x0: number, x1: number, z0: number, z1: number }
export type Round = { x: number, z: number, r: number }
export type Field = { [number]: number } -- steps from each square
export type Grid = {
	cells: { [string]: boolean },
	rects: { Rect },
	rounds: { Round },
	open: { [number]: boolean },
	fields: { [number]: Field },
	kept: { number }, -- which fields, oldest first
}

local WIDE = 4096
local function id(i: number, j: number): number
	return (i + 1024) * WIDE + (j + 1024)
end
local function place(node: number): (number, number)
	local i, j = node // WIDE - 1024, node % WIDE - 1024
	return (i + 0.5) * Ways.STEP, (j + 0.5) * Ways.STEP
end
Ways.place = place

local function cellKey(x: number, z: number): string
	return `{x // CELL + 0},{z // CELL + 0}`
end

-- Whether a point keeps `r` clear of a room's walls.
local function indoors(cells: { [string]: boolean }, x: number, z: number, r: number): boolean
	local m = r + WALL
	return cells[cellKey(x - m, z - m)] ~= nil
		and cells[cellKey(x + m, z - m)] ~= nil
		and cells[cellKey(x - m, z + m)] ~= nil
		and cells[cellKey(x + m, z + m)] ~= nil
end

function Ways.touches(rect: Rect, x: number, z: number, r: number): boolean
	local dx = x - math.clamp(x, rect.x0, rect.x1)
	local dz = z - math.clamp(z, rect.z0, rect.z1)
	return dx * dx + dz * dz < r * r
end

-- Whether something `r` wide can stand at a point.
function Ways.free(grid: Grid, x: number, z: number, r: number): boolean
	if not indoors(grid.cells, x, z, r) then
		return false
	end
	for _, rect in grid.rects do
		if Ways.touches(rect, x, z, r) then
			return false
		end
	end
	for _, round in grid.rounds do
		local dx, dz = x - round.x, z - round.z
		if dx * dx + dz * dz < (r + round.r) * (r + round.r) then
			return false
		end
	end
	return true
end

-- `cells` are the room's, as "x,z"; `rects` and `rounds` what is in the way.
function Ways.new(cells: { [string]: boolean }, rects: { Rect }, rounds: { Round }): Grid
	local grid: Grid = { cells = cells, rects = rects, rounds = rounds, open = {}, fields = {}, kept = {} }
	for key in cells do
		local parts = string.split(key, ",")
		local cx, cz = tonumber(parts[1]) :: number, tonumber(parts[2]) :: number
		for i = cx * N, cx * N + N - 1 do
			for j = cz * N, cz * N + N - 1 do
				local node = id(i, j)
				local x, z = place(node)
				if Ways.free(grid, x, z, Ways.ROOM) then
					grid.open[node] = true
				end
			end
		end
	end
	return grid
end

-- The open square nearest a point, if there is one within `reach` squares.
function Ways.nearest(grid: Grid, x: number, z: number, reach: number?): number?
	local i, j = x // Ways.STEP, z // Ways.STEP
	for ring = 0, reach or 6 do
		local best, bestDist = nil, math.huge
		for a = -ring, ring do
			for b = -ring, ring do
				if math.max(math.abs(a), math.abs(b)) == ring then
					local node = id(i + a, j + b)
					if grid.open[node] then
						local px, pz = place(node)
						local d = (px - x) ^ 2 + (pz - z) ^ 2
						if d < bestDist then
							best, bestDist = node, d
						end
					end
				end
			end
		end
		if best then
			return best
		end
	end
	return nil
end

local STRAIGHT = { WIDE, -WIDE, 1, -1 }
local SLANT = { { WIDE, 1 }, { WIDE, -1 }, { -WIDE, 1 }, { -WIDE, -1 } }

-- Steps from every open square to one of them.
function Ways.field(grid: Grid, to: number): Field
	local known = grid.fields[to]
	if known then
		return known
	end
	local open = grid.open
	local field: Field = { [to] = 0 }
	local queue, head = { to }, 1
	while head <= #queue do
		local node = queue[head]
		head += 1
		local d = field[node]
		for _, by in STRAIGHT do
			local next = node + by
			if open[next] and not field[next] then
				field[next] = d + 1
				table.insert(queue, next)
			end
		end
	end
	grid.fields[to] = field
	table.insert(grid.kept, to)
	if #grid.kept > 12 then
		grid.fields[table.remove(grid.kept, 1) :: number] = nil
	end
	return field
end

-- Whether something `r` wide can go straight from one point to another.
function Ways.straight(grid: Grid, ax: number, az: number, bx: number, bz: number, r: number): boolean
	local dx, dz = bx - ax, bz - az
	for _, rect in grid.rects do
		local x0, x1, z0, z1 = rect.x0 - r, rect.x1 + r, rect.z0 - r, rect.z1 + r
		local t0, t1 = 0, 1
		if math.abs(dx) < 1e-6 then
			if ax <= x0 or ax >= x1 then
				continue
			end
		else
			local a, b = (x0 - ax) / dx, (x1 - ax) / dx
			t0, t1 = math.max(t0, math.min(a, b)), math.min(t1, math.max(a, b))
		end
		if math.abs(dz) < 1e-6 then
			if az <= z0 or az >= z1 then
				continue
			end
		else
			local a, b = (z0 - az) / dz, (z1 - az) / dz
			t0, t1 = math.max(t0, math.min(a, b)), math.min(t1, math.max(a, b))
		end
		if t0 < t1 then
			return false
		end
	end
	for _, round in grid.rounds do
		local len = dx * dx + dz * dz
		local t = if len > 0 then math.clamp(((round.x - ax) * dx + (round.z - az) * dz) / len, 0, 1) else 0
		local px, pz = ax + dx * t - round.x, az + dz * t - round.z
		if px * px + pz * pz < (round.r + r) * (round.r + r) then
			return false
		end
	end
	-- An L-shaped room's inner corner.
	local steps = math.ceil(math.sqrt(dx * dx + dz * dz) / 4)
	for i = 1, steps - 1 do
		if not grid.cells[cellKey(ax + dx * i / steps, az + dz * i / steps)] then
			return false
		end
	end
	return true
end

-- The way to walk from one point toward another, as a direction, or nil if
-- it is straight ahead (or there is no way at all).
function Ways.toward(grid: Grid, ax: number, az: number, bx: number, bz: number, r: number): (number?, number?)
	if Ways.straight(grid, ax, az, bx, bz, r) then
		return nil, nil
	end
	local to, from = Ways.nearest(grid, bx, bz), Ways.nearest(grid, ax, az)
	if not to or not from then
		return nil, nil
	end
	local field = Ways.field(grid, to)
	local here = field[from]
	if not here then
		return nil, nil
	end
	-- Look a few squares down the way and head for the farthest in sight.
	local node, aim = from, from
	for _ = 1, 6 do
		local d = field[node]
		if d == 0 then
			break
		end
		local best, bestD = nil, d
		for _, by in SLANT do
			local next = node + by[1] + by[2]
			local nd = field[next]
			if nd and nd < bestD and field[node + by[1]] and field[node + by[2]] then
				best, bestD = next, nd
			end
		end
		for _, by in STRAIGHT do
			local nd = field[node + by]
			if nd and nd < bestD then
				best, bestD = node + by, nd
			end
		end
		if not best then
			break
		end
		node = best
		local nx, nz = place(node)
		if Ways.straight(grid, ax, az, nx, nz, math.min(r, Ways.ROOM)) then
			aim = node
		end
	end
	local x, z = place(aim)
	local dx, dz = x - ax, z - az
	local len = math.sqrt(dx * dx + dz * dz)
	if len < 0.3 then
		return nil, nil
	end
	return dx / len, dz / len
end

-- Whether every open square can be reached from every other, but for a few
-- pockets nobody could stand in anyway.
function Ways.whole(grid: Grid, from: number): boolean
	local field = Ways.field(grid, from)
	local open, reached = 0, 0
	for node in grid.open do
		open += 1
		if field[node] then
			reached += 1
		end
	end
	return reached >= open * 0.97
end

return Ways
