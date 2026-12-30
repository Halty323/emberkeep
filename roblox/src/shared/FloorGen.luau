--!strict
-- Seeded floor layouts, ported from scripts/dungeon/floor_generator.gd.
-- Rooms of one to four cells grow out from the start room; rooms join only
-- through explicit doorways (portals), a few extra doorways make loops, and
-- the boss waits in the deepest dead end that can hold it.
--
-- Pure data: no Instances. The server's WorldBuilder turns it into parts.

local Floors = require(script.Parent.Floors)
local Rng = require(script.Parent.Rng)

export type Cell = { x: number, z: number }
export type Portal = { id: string, cell: Cell, dir: Cell, a: string, b: string, concealed: boolean? }
export type Chest = { id: string, table: string, locked: boolean }
export type Room = {
	id: string,
	template: string,
	name: string,
	cells: { Cell },
	type: string, -- start, combat, treasure, shop, rest, boss, secret, dark, folk
	depth: number,
	portals: { string },
	awardsRelic: boolean,
	seed: number,
	variant: string?, -- a secret room's: cache or gallery
	chest: Chest?,
	-- A raid's rooms (Shared/RaidWings) say more. Places are studs from the
	-- middle of the room.
	foes: { Lesson }?, -- its own fight, in place of the floor's roster
	lanterns: { { x: number, z: number, lit: boolean } }?,
	pillars: { { x: number, z: number } }?,
	hint: { string }?, -- a title and a line as its fight begins
	verse: number?, -- how many lanterns must burn together
	divided: boolean?, -- a low wall across the middle, with two gaps
	tiles: number?, -- a floor of this many tiles a side, which can fall
	layout: any?, -- what stands in it (Shared/Layouts)
	bell: boolean?, -- a cursed bell hangs there
	fight: string?, -- the kind of fight, if not the usual one (Shared/Fights)
	folk: string?, -- who lives there (Shared/Folk)
	cage: string?, -- who is locked up there
}
export type Lesson = { kind: string, count: number, each: number } -- `each` more for every climber past two
export type FloorPlan = {
	seed: number,
	number: number,
	floorId: string,
	rooms: { [string]: Room },
	order: { string },
	portals: { [string]: Portal },
	owners: { [string]: string },
	twist: string?,
	fallback: boolean,
}

local FloorGen = {}

FloorGen.VERSION = 1
FloorGen.BOUNDS = 5
FloorGen.MAX_ATTEMPTS = 20
FloorGen.EXTRA_PORTAL_CHANCE = 0.3

local DIRS: { Cell } = { { x = 1, z = 0 }, { x = -1, z = 0 }, { x = 0, z = 1 }, { x = 0, z = -1 } }

-- Negating zero gives -0, which prints as "-0"; adding 0 turns it back
-- into 0 so the same cell or doorway always gets the same id.
local function n(value: number): number
	return value + 0
end

local function key(x: number, z: number): string
	return `{n(x)},{n(z)}`
end
FloorGen.key = key

-- Template cells turned by quarter turns, then moved so the smallest x and z are 0.
function FloorGen.rotateCells(cells: { { number } }, quarterTurns: number): { Cell }
	local out: { Cell } = {}
	local minX, minZ = math.huge, math.huge
	for _, c in cells do
		local x, z = c[1], c[2]
		for _ = 1, quarterTurns % 4 do
			x, z = -z, x
		end
		table.insert(out, { x = x, z = z })
		minX, minZ = math.min(minX, x), math.min(minZ, z)
	end
	for _, c in out do
		c.x = n(c.x - minX)
		c.z = n(c.z - minZ)
	end
	return out
end

-- The id of the doorway across one cell edge, the same from either side.
function FloorGen.portalId(cell: Cell, dir: Cell): string
	if dir.x < 0 or dir.z < 0 then
		return `{n(cell.x + dir.x)},{n(cell.z + dir.z)}>{n(-dir.x)},{n(-dir.z)}`
	end
	return `{n(cell.x)},{n(cell.z)}>{n(dir.x)},{n(dir.z)}`
end

local function newPlan(seed: number, number: number): FloorPlan
	return {
		seed = seed,
		number = number,
		floorId = Floors.forNumber(number, seed).id,
		rooms = {},
		order = {},
		portals = {},
		owners = {},
		twist = nil,
		fallback = false,
	}
end

local function fits(plan: FloorPlan, shape: { Cell }, anchor: Cell): boolean
	for _, c in shape do
		local x, z = anchor.x + c.x, anchor.z + c.z
		if math.abs(x) > FloorGen.BOUNDS or math.abs(z) > FloorGen.BOUNDS then
			return false
		end
		if plan.owners[key(x, z)] then
			return false
		end
	end
	return true
end

local function placeRoom(plan: FloorPlan, template: Floors.RoomTemplate, shape: { Cell }, anchor: Cell): Room
	local cells: { Cell } = {}
	for _, c in shape do
		table.insert(cells, { x = anchor.x + c.x, z = anchor.z + c.z })
	end
	local id = key(cells[1].x, cells[1].z)
	local room: Room = {
		id = id,
		template = template.id,
		name = template.name,
		cells = cells,
		type = "combat",
		depth = 0,
		portals = {},
		awardsRelic = false,
		seed = Rng.hash(`room:{plan.seed}:{plan.number}:{id}`),
	}
	plan.rooms[id] = room
	table.insert(plan.order, id)
	for _, c in cells do
		plan.owners[key(c.x, c.z)] = id
	end
	return room
end

local function addPortal(plan: FloorPlan, cell: Cell, dir: Cell, concealed: boolean?): boolean
	local a = plan.owners[key(cell.x, cell.z)]
	local b = plan.owners[key(cell.x + dir.x, cell.z + dir.z)]
	if not a or not b or a == b then
		return false
	end
	local id = FloorGen.portalId(cell, dir)
	if plan.portals[id] then
		return false
	end
	plan.portals[id] = {
		id = id,
		cell = { x = cell.x, z = cell.z },
		dir = { x = dir.x, z = dir.z },
		a = a,
		b = b,
		concealed = if concealed then true else nil,
	}
	table.insert(plan.rooms[a].portals, id)
	table.insert(plan.rooms[b].portals, id)
	return true
end

-- Every (cell, dir) on a room's outline.
local function outline(room: Room): { { cell: Cell, dir: Cell } }
	local own: { [string]: boolean } = {}
	for _, c in room.cells do
		own[key(c.x, c.z)] = true
	end
	local edges = {}
	for _, c in room.cells do
		for _, d in DIRS do
			if not own[key(c.x + d.x, c.z + d.z)] then
				table.insert(edges, { cell = c, dir = d })
			end
		end
	end
	return edges
end

local function connected(plan: FloorPlan, a: string, b: string): boolean
	for _, id in plan.rooms[a].portals do
		local p = plan.portals[id]
		if p.a == b or p.b == b then
			return true
		end
	end
	return false
end

local function other(portal: Portal, roomId: string): string
	return if portal.a == roomId then portal.b else portal.a
end
FloorGen.other = other

-- Doorway steps from the start room to every room.
function FloorGen.distances(plan: FloorPlan, from: string?): { [string]: number }
	local start = from or key(0, 0)
	local depth = { [start] = 0 }
	local queue = { start }
	local head = 1
	while head <= #queue do
		local id = queue[head]
		head += 1
		for _, pid in plan.rooms[id].portals do
			local next = other(plan.portals[pid], id)
			if depth[next] == nil then
				depth[next] = depth[id] + 1
				table.insert(queue, next)
			end
		end
	end
	return depth
end

local function canHold(room: Room, role: string): boolean
	local template = Floors.roomById[room.template]
	return template ~= nil and template.roles[role] == true
end

local function sortedRooms(plan: FloorPlan): { Room }
	local list = {}
	for _, id in plan.order do
		table.insert(list, plan.rooms[id])
	end
	return list
end

local function assignRoles(plan: FloorPlan, rng: Rng.Rng): boolean
	local depth = FloorGen.distances(plan)
	for id, room in plan.rooms do
		if depth[id] == nil then
			return false
		end
		room.depth = depth[id]
	end
	local start = plan.rooms[key(0, 0)]
	start.type = "start"
	local rooms = sortedRooms(plan)
	local function deepestFirst(a: Room, b: Room): boolean
		if a.depth ~= b.depth then
			return a.depth > b.depth
		end
		return a.id < b.id
	end
	table.sort(rooms, deepestFirst)
	-- The boss: the deepest dead end that can hold it, one doorway in.
	local boss: Room? = nil
	for _, room in rooms do
		if room ~= start and #room.portals == 1 and canHold(room, "boss") and room.depth >= 2 then
			boss = room
			break
		end
	end
	if not boss then
		return false
	end
	boss.type = "boss"
	-- The rest hearth: the deepest room left that can hold it.
	local rest: Room? = nil
	for _, room in rooms do
		if room.type == "combat" and room.depth >= 1 and canHold(room, "rest") then
			rest = room
			break
		end
	end
	if not rest then
		return false
	end
	rest.type = "rest"
	-- The reliquary and the merchant each turn up on most floors, never
	-- both on the boss's doorstep (Godot's expedition roles: 70% each).
	local roleRng = Rng.derive("expedition-roles", plan.seed, plan.number)
	if roleRng:chance(0.7) then
		local treasure: Room? = nil
		for _, room in rooms do
			if room.type == "combat" and #room.portals == 1 and canHold(room, "treasure") then
				treasure = room
				break
			end
		end
		if not treasure then
			for _, room in rooms do
				if room.type == "combat" and room.depth >= 1 and canHold(room, "treasure") then
					treasure = room
					break
				end
			end
		end
		if treasure then
			treasure.type = "treasure"
		end
	end
	if roleRng:chance(0.7) then
		local shops: { Room } = {}
		for _, room in rooms do
			if room.type == "combat" and room.depth >= 1 and canHold(room, "shop") and not connected(plan, room.id, boss.id) then
				table.insert(shops, room)
			end
		end
		if #shops > 0 then
			table.sort(shops, function(a: Room, b: Room)
				return a.id < b.id
			end)
			roleRng:pick(shops).type = "shop"
		end
	end
	-- From the second floor up, Death keeps an altar a third of the time,
	-- in the deepest room left that can hold it.
	if plan.number > 1 and roleRng:chance(0.35) then
		for _, room in rooms do
			if room.type == "combat" and canHold(room, "dark") then
				room.type = "dark"
				break
			end
		end
	end
	-- One ordinary fight per floor also awards a relic (expedition balance).
	local fights: { Room } = {}
	for _, room in rooms do
		if room.type == "combat" then
			table.insert(fights, room)
		end
	end
	if #fights < 2 then
		return false
	end
	table.sort(fights, function(a: Room, b: Room)
		return a.id < b.id
	end)
	rng:pick(fights).awardsRelic = true
	return true
end

local function attempt(seed: number, number: number, try: number): FloorPlan?
	local rng = Rng.derive("topology", FloorGen.VERSION, seed, number, try)
	local plan = newPlan(seed, number)
	placeRoom(plan, Floors.roomById.hearth_1x1, { { x = 0, z = 0 } }, { x = 0, z = 0 })
	local target = 7 + (if number >= 3 then 1 else 0)
	local budget = target * 2 + 3
	local used = 1
	local templates: { Floors.RoomTemplate } = {}
	for _, t in Floors.rooms do
		if t.roles.combat then
			table.insert(templates, t)
		end
	end
	local guard = 0
	while #plan.order < target and guard < 600 do
		guard += 1
		local parent = plan.rooms[rng:pick(plan.order)]
		local free: { { cell: Cell, dir: Cell } } = {}
		for _, edge in outline(parent) do
			if not plan.owners[key(edge.cell.x + edge.dir.x, edge.cell.z + edge.dir.z)] then
				table.insert(free, edge)
			end
		end
		if #free == 0 then
			continue
		end
		local edge = rng:pick(free)
		local left = budget - used
		local template = rng:weighted(templates, function(t: Floors.RoomTemplate)
			return if #t.cells <= left then t.weight else 0
		end)
		if not template then
			continue
		end
		local shape = FloorGen.rotateCells(template.cells, rng:pick(template.rotations))
		local target_cell = { x = edge.cell.x + edge.dir.x, z = edge.cell.z + edge.dir.z }
		local anchors: { Cell } = {}
		for _, local_cell in shape do
			local anchor = { x = target_cell.x - local_cell.x, z = target_cell.z - local_cell.z }
			if fits(plan, shape, anchor) then
				table.insert(anchors, anchor)
			end
		end
		if #anchors == 0 then
			continue
		end
		placeRoom(plan, template, shape, rng:pick(anchors))
		addPortal(plan, edge.cell, edge.dir)
		used += #shape
	end
	if #plan.order < target then
		return nil
	end
	-- A few extra doorways make loops; sharing a wall alone never does.
	for _, room in sortedRooms(plan) do
		for _, edge in outline(room) do
			local neighbour = plan.owners[key(edge.cell.x + edge.dir.x, edge.cell.z + edge.dir.z)]
			if neighbour and neighbour ~= room.id and not connected(plan, room.id, neighbour) then
				if rng:chance(FloorGen.EXTRA_PORTAL_CHANCE) then
					addPortal(plan, edge.cell, edge.dir)
				end
			end
		end
	end
	local multi = false
	for _, room in plan.rooms do
		if #room.cells > 1 then
			multi = true
		end
	end
	if not multi then
		return nil
	end
	if not assignRoles(plan, rng) then
		return nil
	end
	return plan
end

-- A small layout that is always valid, for the unlucky seed.
local function fallback(seed: number, number: number): FloorPlan
	local plan = newPlan(seed, number)
	local single = Floors.roomById.hearth_1x1
	local specs: { { any } } = {
		{ 0, 0, "start" },
		{ 1, 0, "combat" },
		{ 0, 1, "combat" },
		{ -1, 0, "rest" },
		{ 1, 1, "shop" },
		{ 2, 0, "combat" },
		{ 3, 0, "boss" },
	}
	for _, s in specs do
		placeRoom(plan, single, { { x = 0, z = 0 } }, { x = s[1] :: number, z = s[2] :: number }).type = s[3] :: string
	end
	addPortal(plan, { x = 0, z = 0 }, { x = 1, z = 0 })
	addPortal(plan, { x = 0, z = 0 }, { x = 0, z = 1 })
	addPortal(plan, { x = 0, z = 0 }, { x = -1, z = 0 })
	addPortal(plan, { x = 1, z = 0 }, { x = 0, z = 1 })
	addPortal(plan, { x = 1, z = 0 }, { x = 1, z = 0 })
	addPortal(plan, { x = 2, z = 0 }, { x = 1, z = 0 })
	local depth = FloorGen.distances(plan)
	for id, room in plan.rooms do
		room.depth = depth[id] or 0
	end
	plan.rooms[key(1, 0)].awardsRelic = true
	plan.fallback = true
	return plan
end

-- One hidden room per floor, behind a cracked wall a bomb opens: a single
-- cell off any room but the start or the boss's (floor_generator.gd
-- add_secret_room). Half hold a cache, half a gallery of paintings.
local function addSecretRoom(plan: FloorPlan)
	local rng = Rng.derive("secret", plan.seed, plan.number)
	local candidates: { { cell: Cell, dir: Cell } } = {}
	for _, room in sortedRooms(plan) do
		if room.type == "boss" or room.type == "start" then
			continue
		end
		for _, edge in outline(room) do
			local x, z = edge.cell.x + edge.dir.x, edge.cell.z + edge.dir.z
			if math.abs(x) <= FloorGen.BOUNDS and math.abs(z) <= FloorGen.BOUNDS and not plan.owners[key(x, z)] then
				table.insert(candidates, edge)
			end
		end
	end
	if #candidates == 0 then
		return
	end
	local edge = rng:pick(candidates)
	local host = plan.rooms[plan.owners[key(edge.cell.x, edge.cell.z)]]
	local secret = placeRoom(
		plan,
		Floors.roomById.hearth_1x1,
		{ { x = 0, z = 0 } },
		{ x = edge.cell.x + edge.dir.x, z = edge.cell.z + edge.dir.z }
	)
	secret.type = "secret"
	secret.variant = if rng:next() < 0.5 then "cache" else "gallery"
	secret.depth = host.depth + 1
	addPortal(plan, edge.cell, edge.dir, true)
end

FloorGen.CHEST_CHANCE = { treasure = 0.6, combat = 0.22 } :: { [string]: number }

-- Chests: the cache's open one, and now and then a locked one that needs a key.
local function addChests(plan: FloorPlan)
	for _, room in sortedRooms(plan) do
		local rng = Rng.derive("chest", plan.seed, plan.number, room.id)
		if room.type == "secret" and room.variant == "cache" then
			room.chest = { id = `{room.id}:c0`, table = "secret_cache", locked = false }
		elseif rng:next() < (FloorGen.CHEST_CHANCE[room.type] or 0) then
			room.chest = { id = `{room.id}:c0`, table = "locked_chest", locked = true }
		end
	end
end

-- One more room, behind an open doorway of its own, for whoever lives
-- there (Shared/Folk): a single cell off any room but the boss's. Made
-- after everything else, so that nothing else on the floor moves.
local function addFolkRoom(plan: FloorPlan, who: string)
	local rng = Rng.derive("folk-spot", plan.seed, plan.number)
	local candidates: { { cell: Cell, dir: Cell } } = {}
	for _, room in sortedRooms(plan) do
		if room.type == "boss" or room.type == "secret" then
			continue
		end
		for _, edge in outline(room) do
			local x, z = edge.cell.x + edge.dir.x, edge.cell.z + edge.dir.z
			if math.abs(x) <= FloorGen.BOUNDS and math.abs(z) <= FloorGen.BOUNDS and not plan.owners[key(x, z)] then
				table.insert(candidates, edge)
			end
		end
	end
	if #candidates == 0 then
		return
	end
	local edge = rng:pick(candidates)
	local host = plan.rooms[plan.owners[key(edge.cell.x, edge.cell.z)]]
	local room = placeRoom(
		plan,
		Floors.roomById.hearth_1x1,
		{ { x = 0, z = 0 } },
		{ x = edge.cell.x + edge.dir.x, z = edge.cell.z + edge.dir.z }
	)
	room.type = "folk"
	room.folk = who
	room.depth = host.depth + 1
	addPortal(plan, edge.cell, edge.dir)
end

-- What a climb bends about a floor: another stair's theme and twist, and
-- whose room is on it.
export type Bent = { floor: string?, twist: string?, folk: string? }

function FloorGen.generate(seed: number, number: number, bent: Bent?): FloorPlan
	local plan: FloorPlan? = nil
	for try = 0, FloorGen.MAX_ATTEMPTS - 1 do
		plan = attempt(seed, number, try)
		if plan then
			break
		end
	end
	local result = plan or fallback(seed, number)
	addSecretRoom(result)
	addChests(result)
	if bent and bent.folk and bent.folk ~= "" then
		addFolkRoom(result, bent.folk)
	end
	if bent and bent.floor then
		result.floorId = bent.floor
	end
	local twist = Floors.twistOn(result.floorId, if bent and bent.twist then bent.twist else Floors.climb(seed).twists[number])
	result.twist = if twist and twist ~= "" then twist else nil
	return result
end

-- The Training Yard (Shared/Climbs "yard"): the start room, and one great
-- hall of dummies through its east door. No chests, no secrets, no twist.
function FloorGen.yard(seed: number): FloorPlan
	local plan = newPlan(seed, 1)
	plan.floorId = "cellar"
	placeRoom(plan, Floors.roomById.hearth_1x1, { { x = 0, z = 0 } }, { x = 0, z = 0 }).type = "start"
	local hall = Floors.roomById.great_2x2
	local shape = FloorGen.rotateCells(hall.cells, 0)
	local yard = placeRoom(plan, hall, shape, { x = 1, z = 0 })
	yard.type = "yard"
	addPortal(plan, { x = 0, z = 0 }, { x = 1, z = 0 })
	local depth = FloorGen.distances(plan)
	for id, room in plan.rooms do
		room.depth = depth[id] or 0
	end
	return plan
end

export type RoomSpec = {
	cells: { { number } },
	type: string,
	more: { [string]: any }?, -- anything else the room says
}

-- A floor laid out by hand: its rooms, then its doorways as { cell x, cell
-- z, and the step through the door }. The first room holds cell 0,0.
function FloorGen.compose(seed: number, number: number, floorId: string, rooms: { RoomSpec }, doors: { { number } }): FloorPlan
	local plan = newPlan(seed, number)
	plan.floorId = floorId
	local shapes = { "hearth_1x1", "hall_2x1", "bend_l3", "great_2x2" }
	for _, spec in rooms do
		local cells = {}
		for _, c in spec.cells do
			table.insert(cells, { x = c[1], z = c[2] })
		end
		local shape = if #cells == 2 and cells[1].x == cells[2].x then "hall_1x2" else shapes[#cells]
		local room = placeRoom(plan, Floors.roomById[shape], cells, { x = 0, z = 0 })
		room.type = spec.type
		for k, v in spec.more or {} do
			(room :: any)[k] = v
		end
	end
	for _, d in doors do
		assert(addPortal(plan, { x = d[1], z = d[2] }, { x = d[3], z = d[4] }), `no doorway fits at {d[1]},{d[2]}`)
	end
	local depth = FloorGen.distances(plan)
	for id, room in plan.rooms do
		room.depth = depth[id] or 0
	end
	return plan
end

-- Problems with a plan, empty when it is valid. Used by the tests.
function FloorGen.validate(plan: FloorPlan): { string }
	local problems = {}
	local depth = FloorGen.distances(plan)
	local counts: { [string]: number } = {}
	for id, room in plan.rooms do
		counts[room.type] = (counts[room.type] or 0) + 1
		if depth[id] == nil then
			table.insert(problems, `room {id} cannot be reached`)
		end
		for _, c in room.cells do
			if plan.owners[key(c.x, c.z)] ~= id then
				table.insert(problems, `cell {c.x},{c.z} of {id} is owned by another room`)
			end
		end
	end
	if counts.start ~= 1 then
		table.insert(problems, "there must be one start room")
	end
	if counts.boss ~= 1 then
		table.insert(problems, "there must be one boss room")
	end
	if (counts.treasure or 0) > 1 then
		table.insert(problems, "there can be at most one reliquary")
	end
	if (counts.shop or 0) > 1 then
		table.insert(problems, "there can be at most one merchant")
	end
	if counts.rest ~= 1 then
		table.insert(problems, "there must be one rest hearth")
	end
	if (counts.dark or 0) > 1 then
		table.insert(problems, "there can be at most one altar")
	end
	if (counts.folk or 0) > 1 then
		table.insert(problems, "only one of the tower's people keeps a room on a floor")
	end
	if (counts.secret or 0) > 1 then
		table.insert(problems, "there can be at most one secret room")
	end
	for _, room in plan.rooms do
		if room.type == "boss" and #room.portals ~= 1 then
			table.insert(problems, "the boss room must have one doorway")
		end
		if room.type == "secret" then
			local way = plan.portals[room.portals[1]]
			if #room.portals ~= 1 or not way.concealed then
				table.insert(problems, "the secret room must have one hidden doorway")
			elseif plan.rooms[other(way, room.id)].type == "start" or plan.rooms[other(way, room.id)].type == "boss" then
				table.insert(problems, "the secret room must not open off the start or the boss")
			end
		end
	end
	for id, portal in plan.portals do
		if portal.concealed and plan.rooms[portal.a].type ~= "secret" and plan.rooms[portal.b].type ~= "secret" then
			table.insert(problems, `hidden doorway {id} leads to no secret`)
		end
	end
	for id, portal in plan.portals do
		local a = plan.owners[key(portal.cell.x, portal.cell.z)]
		local b = plan.owners[key(portal.cell.x + portal.dir.x, portal.cell.z + portal.dir.z)]
		if a ~= portal.a or b ~= portal.b then
			table.insert(problems, `portal {id} does not join its rooms`)
		end
	end
	return problems
end

return FloorGen
