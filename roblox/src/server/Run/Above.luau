--!nonstrict
-- What the second versions of the upper floors do to their rooms (the lower
-- four are in Versions, which calls in here):
--
--   ink      ink wells up through the boards while a fight is on, spreads
--            and dries again. Tall shelves stand about, and fall away from
--            whoever strikes them, onto whoever is there
--   panes    standing panes of hot glass. A spell through one becomes three,
--            an ember two that both miss. They wear out, and a dash breaks
--            one into splinters
--   stopped  the clock sticks: every spell and ember in the air hangs there,
--            and so do the pendulums, until the bell strikes
--   dying    each lantern's light draws in as it burns down, and the dark
--            outside it bites. A spell through a lantern feeds it

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local TweenService = game:GetService("TweenService")

local Config = require(Shared.Config)
local Rng = require(Shared.Rng)

local Decor = require(script.Parent.Decor)
local Party = require(script.Parent.Party)
local WorldBuilder = require(script.Parent.WorldBuilder)

local Above = {}

local S = Config.STUDS_PER_METRE
local WAYS = { Vector3.new(1, 0, 0), Vector3.new(-1, 0, 0), Vector3.new(0, 0, 1), Vector3.new(0, 0, -1) }

local function flat(v: Vector3): Vector3
	return Vector3.new(v.X, 0, v.Z)
end

local function word(run, at: Vector3, text: string, color: Color3)
	table.insert(run.hitQueue, { p = at + Vector3.new(0, 4, 0), r = text, c = color })
end

local function hazard(run): string
	return run.world.floor.hazard
end

-- The room being fought in.
local function active(run)
	return run.world.rooms[run.activeRoom or ""]
end

-- Somewhere in a cell for a thing `long` studs wide (`along`, a way along
-- the walls) with room to walk all round it.
local function place(run, room, cell, along: Vector3, long: number, rng): Vector3?
	local centre = WorldBuilder.cellCenter(run.world.origin, cell.x, cell.z)
	for _ = 1, 40 do
		local at = centre + Vector3.new(rng:float(-17, 17), 0, rng:float(-17, 17))
		local clear = flat(at - room.anchor).Magnitude > 7 and flat(at - room.center).Magnitude > 7
		for step = -1, 1 do
			local p = at + along * step * long / 2
			clear = clear and WorldBuilder.inside(run.world, room, p, 3.6) and not WorldBuilder.blocked(run.world, room, p, 3.4)
		end
		for _, prop in room.props do
			clear = clear and flat(prop.position - at).Magnitude > prop.radius + long / 2 + 1.5
		end
		for _, lantern in room.lanterns do
			clear = clear and flat(lantern.position - at).Magnitude > long / 2 + 3
		end
		if clear and WorldBuilder.groundAt(run.world, at) - run.world.origin.Y < 0.5 then
			return WorldBuilder.onFloor(run.world, at)
		end
	end
	return nil
end

-- What a thing takes up of the floor, in studs from the floor's corner.
local function rectOf(run, at: Vector3, along: Vector3, long: number, thick: number)
	local x, z = at.X - run.world.origin.X, at.Z - run.world.origin.Z
	local w = if along.X ~= 0 then long / 2 else thick / 2
	local d = if along.X ~= 0 then thick / 2 else long / 2
	return { x0 = x - w, x1 = x + w, z0 = z - d, z1 = z + d }
end

local function stands(room, block)
	table.insert(room.blocks, block)
	room.grid = nil
end

local function goes(room, block)
	local index = table.find(room.blocks, block)
	if index then
		table.remove(room.blocks, index)
		room.grid = nil
	end
end

-- For whatever else comes and goes in the middle of a fight (Stages).
Above.place, Above.rectOf, Above.stands, Above.goes = place, rectOf, stands, goes

-- Ink ------------------------------------------------------------------------------

local INK = Color3.fromHex("8f78c8")
local WOOD = Color3.fromHex("4e3c30")
local SPINES = {
	Color3.fromHex("7a3b3b"),
	Color3.fromHex("3f5a52"),
	Color3.fromHex("8a7040"),
	Color3.fromHex("4b4470"),
	Color3.fromHex("6b4a5e"),
}
Above.CASE = { long = 8, tall = 11, thick = 2, fall = 0.6, damage = 38 }
Above.WELL = { first = 2.5, every = 4.5, warn = 1.1, dry = 13, reach = 2 * S }

local function buildCase(run, room, at: Vector3, along: Vector3, rng)
	local case = Above.CASE
	local turn = CFrame.new(at) * CFrame.Angles(0, if along.X ~= 0 then 0 else math.rad(90), 0)
	local body = Decor.bit(
		run.world.geometry,
		"TallShelf",
		Vector3.new(case.long, case.tall, case.thick),
		turn * CFrame.new(0, case.tall / 2, 0),
		WOOD,
		Enum.Material.WoodPlanks
	)
	body.CanCollide = true
	body.CanQuery = true
	-- Books on both sides of its back, in three rows.
	for _, face in { -1, 1 } do
		for level = 0, 2 do
			local x = -case.long / 2 + 0.5
			while x < case.long / 2 - 1 do
				local w = rng:float(1.1, 2)
				w = math.min(w, case.long / 2 - 0.4 - x)
				local h = rng:float(2, 2.8)
				Decor.bit(
					body,
					"Bit",
					Vector3.new(w - 0.12, h, 0.5),
					turn * CFrame.new(x + w / 2, 0.6 + level * 3.4 + h / 2, face * (case.thick / 2 + 0.12)),
					rng:pick(SPINES),
					Enum.Material.Fabric
				)
				x += w
			end
		end
	end
	local prop: any = {
		id = 0,
		part = body,
		position = at + Vector3.new(0, case.tall / 2, 0),
		radius = 3.5,
		hp = 1,
		room = room.id,
		kind = "case",
		loot = false,
		rect = rectOf(run, at, along, case.long, case.thick),
		along = along,
		at = at,
	}
	local block: any = { kind = "case", rect = prop.rect, height = case.tall, prop = prop }
	prop.block = block
	stands(room, block)
	WorldBuilder.addProp(run.world, room, prop)
end

-- Struck: it falls away from whoever did it.
function Above.topple(run, prop, climber)
	local case = Above.CASE
	local across = Vector3.new(prop.along.Z, 0, prop.along.X)
	local root = climber and Party.root(climber)
	local side = if root then flat(prop.at - root.Position):Dot(across) else run.rng:float(-1, 1)
	local dir = if side >= 0 then across else -across
	local at = prop.at
	local far = at + dir * case.tall
	run.Spells.fx(run, { t = "line", a = at, b = far, w = case.long, d = case.fall, c = INK })
	-- What is seen of it: a plain one that turns over its own foot.
	local up = CFrame.lookAt(at, at + dir)
	local fallen = Decor.bit(
		run.hazardFolder,
		"FallenShelf",
		Vector3.new(case.long, case.tall, 1.2),
		up * CFrame.new(0, case.tall / 2, 0),
		WOOD,
		Enum.Material.WoodPlanks
	)
	local down = up * CFrame.Angles(math.rad(-90), 0, 0) * CFrame.new(0, case.tall / 2, 0.6)
	TweenService:Create(fallen, TweenInfo.new(case.fall, Enum.EasingStyle.Quad, Enum.EasingDirection.In), { CFrame = down }):Play()
	table.insert(run.lobs, {
		at = far,
		time = case.fall,
		always = true,
		land = function()
			local middle = at:Lerp(far, 0.55)
			run.Spells.fx(run, { t = "burst", p = middle + Vector3.new(0, 1, 0), c = WOOD, n = 20, s = "break_wood" })
			run.Spells.fx(run, { t = "shake", m = 0.3, p = middle })
			run.Spells.makeNoise(run, middle, 2)
			for _, foe in table.clone(run.foes) do
				local to = flat(foe.position - at)
				local ahead, beside = to:Dot(dir), math.abs(to:Dot(prop.along))
				if
					foe.alive
					and foe.targetable
					and not foe.inert
					and ahead > -foe.radius
					and ahead < case.tall + foe.radius
					and beside < case.long / 2 + foe.radius
				then
					run.Foes.damage(run, foe, case.damage * (1 + 0.35 * (run.depth - 1)), { owner = climber, cause = "blast", dir = dir })
				end
			end
			run.actor = nil
			run.Foes.hurtLine(run, at, far, case.long / 2, "a falling shelf")
			if run.residue then
				for i = 1, 3 do
					run.residue:add("ink", at + dir * (i * 3.4 - 1) + prop.along * run.rng:float(-2.5, 2.5), 1.1 * S)
				end
			end
		end,
	})
end

-- What was laid somewhere for a while soaks away again.
function Above.dry(run, at: Vector3, reach: number, kind: string)
	for _, t in run.residue:tilesIn(at, reach) do
		if run.residue:kindAt(run.residue:center(t[1], t[2])) == kind then
			run.residue:setTile(t[1], t[2], "")
		end
	end
end

local function stepInk(run, dt: number)
	local room = active(run)
	local ink = run.inkwells
	if not room or not run.residue then
		run.inkwells = nil
		return
	end
	if not ink or ink.room ~= room then
		ink = { room = room, left = Above.WELL.first, list = {}, rng = Rng.derive("wells", run.seed, run.floorNumber, room.id) }
		run.inkwells = ink
	end
	ink.left -= dt
	if ink.left <= 0 then
		ink.left = Above.WELL.every * (if run.boss then 1.6 else 1)
		local at = run.Foes.groundOf(run, WorldBuilder.randomPoint(run.world, room, ink.rng, 5))
		run.Spells.fx(run, { t = "warn", p = at, r = Above.WELL.reach, d = Above.WELL.warn, c = INK })
		table.insert(ink.list, { at = at, age = -Above.WELL.warn, size = 0 })
	end
	for i = #ink.list, 1, -1 do
		local well = ink.list[i]
		well.age += dt
		if well.age >= 0 and well.size < 3 and well.age > well.size * 0.5 then
			well.size += 1
			run.residue:add("ink", well.at, Above.WELL.reach * well.size / 3)
			run.Spells.fx(run, { t = "burst", p = well.at + Vector3.new(0, 1, 0), c = INK, n = 5 })
		elseif well.age > Above.WELL.dry then
			Above.dry(run, well.at, Above.WELL.reach, "ink")
			table.remove(ink.list, i)
		end
	end
end

-- Panes ------------------------------------------------------------------------------

local GLOW = Color3.fromHex("ffb890")
local GLASS = Color3.fromHex("ffe4d2")
Above.PANE = { long = 8.5, tall = 9.5, wear = 8, most = 6 }

-- Stands a pane up across `along`. One a boss blows grows out of the floor.
function Above.raisePane(run, room, at: Vector3, along: Vector3, grows: boolean?)
	local size = Above.PANE
	run.panes = run.panes or {}
	local standing = {}
	for _, pane in run.panes do
		if pane.room == room then
			table.insert(standing, pane)
		end
	end
	if grows and #standing >= size.most then
		Above.shatter(run, standing[1])
	end
	local turn = CFrame.new(at) * CFrame.Angles(0, if along.X ~= 0 then 0 else math.rad(90), 0)
	local part = Decor.bit(
		run.hazardFolder,
		"Pane",
		Vector3.new(size.long, size.tall, 0.4),
		turn * CFrame.new(0, size.tall / 2, 0),
		GLASS,
		Enum.Material.Glass
	)
	part.Transparency = 0.5
	part.Reflectance = 0.1
	part.CastShadow = false
	part.CanCollide = true
	for _, bar in { { -1, 0 }, { 1, 0 }, { 0, 1 }, { 0, -1 } } do
		local upright = bar[1] ~= 0
		local edge = Decor.bit(
			part,
			"Bit",
			if upright then Vector3.new(0.45, size.tall + 0.4, 0.7) else Vector3.new(size.long, 0.45, 0.7),
			turn * CFrame.new(bar[1] * size.long / 2, size.tall / 2 + bar[2] * size.tall / 2, 0),
			GLOW,
			Enum.Material.Neon
		)
		edge.CastShadow = false
		edge.Transparency = 0.15
	end
	local pane: any = {
		room = room,
		at = at,
		along = along,
		across = Vector3.new(along.Z, 0, along.X),
		part = part,
		left = size.wear,
	}
	pane.block = {
		kind = "pane",
		rect = rectOf(run, at, along, size.long, 1),
		height = size.tall,
		smash = function()
			Above.shatter(run, pane)
		end,
	}
	stands(room, pane.block)
	table.insert(run.panes, pane)
	if grows then
		run.Spells.fx(run, { t = "burst", p = at + Vector3.new(0, 3, 0), c = GLOW, n = 12, s = "rise_glass" })
	end
	return pane
end

-- Broken, it lies on the floor, where it still splits a spell or two.
function Above.shatter(run, pane)
	local index = run.panes and table.find(run.panes, pane)
	if not index then
		return
	end
	table.remove(run.panes, index)
	goes(pane.room, pane.block)
	pane.part:Destroy()
	run.Spells.fx(run, { t = "burst", p = pane.at + Vector3.new(0, 4, 0), c = GLASS, n = 22, s = "rise_glass" })
	if run.residue then
		for _, side in { -1, 1 } do
			run.residue:add("glass", pane.at + pane.along * side * 2.2, 0.75 * S)
		end
	end
end

-- Where a line first goes through a pane, and which.
function Above.through(run, a: Vector3, b: Vector3): (Vector3?, any)
	local best, which, first = nil, nil, 2
	for _, pane in run.panes or {} do
		local from, to = (a - pane.at):Dot(pane.across), (b - pane.at):Dot(pane.across)
		if (from > 0) ~= (to > 0) then
			local t = from / (from - to)
			local at = a:Lerp(b, t)
			local up = at.Y - pane.at.Y
			if t < first and up > -1 and up < Above.PANE.tall and math.abs((at - pane.at):Dot(pane.along)) < Above.PANE.long / 2 then
				best, which, first = at, pane, t
			end
		end
	end
	return best, which
end

-- A spell went through: the pane wears. However many a cast has, it counts
-- about once.
function Above.wear(run, pane)
	local now = os.clock()
	if now - (pane.hitAt or 0) < 0.15 then
		return
	end
	pane.hitAt = now
	pane.left -= 1
	pane.part.Transparency = 0.5 - 0.3 * (1 - pane.left / Above.PANE.wear) -- it clouds over as it cracks
	if pane.left <= 0 then
		Above.shatter(run, pane)
	end
end

local SPLINTERS = 5
local SPLINTER_DAMAGE = 0.8 -- of a cast

local function stepPanes(run)
	local now = os.clock()
	if not run.panes or #run.panes == 0 then
		return
	end
	for _, climber in run.climbersList do
		local root = Party.root(climber)
		if root and not climber.downed and now < climber.dashUntil then
			for _, pane in table.clone(run.panes) do
				local to = root.Position - pane.at
				if math.abs(to:Dot(pane.across)) < 3.2 and math.abs(to:Dot(pane.along)) < Above.PANE.long / 2 + 1 then
					-- Out the far side, the way they were going.
					local way = climber.dashDir or root.CFrame.LookVector
					local side = if way:Dot(pane.across) >= 0 then pane.across else -pane.across
					Above.shatter(run, pane)
					word(run, pane.at, "Smash!", GLOW)
					run.Spells.splinters(
						run,
						climber,
						pane.at + Vector3.new(0, 3.5, 0) + side * 1.5,
						side,
						SPLINTERS,
						1.1,
						run.Spells.baseDamage(climber) * SPLINTER_DAMAGE
					)
				end
			end
		end
	end
end

-- The stopped clock ---------------------------------------------------------------------

local BELL = Color3.fromHex("ffe2a0")
Above.STOP = { flow = 4.4, still = 2.4 }
local OUT = 0.28 -- how long a spell flies before it notices

function Above.still(run): boolean
	return run.stopped ~= nil and run.stopped.still
end

local function strike(run, clock)
	clock.still = false
	clock.left = Above.STOP.flow
	run.Spells.fx(run, { t = "ring", p = clock.room.center, r = 8 * S, c = BELL, s = "lantern" })
	run.Spells.fx(run, { t = "shake", m = 0.12, p = clock.room.center })
	run.Spells.fx(run, { t = "still", d = 0 })
end

local function stepStopped(run, dt: number)
	local room = active(run)
	local clock = run.stopped
	if not room then
		if clock and clock.still then
			run.Spells.fx(run, { t = "still", d = 0 })
		end
		run.stopped = nil
		return
	end
	if not clock or clock.room ~= room then
		clock = { room = room, still = false, left = Above.STOP.flow * 0.8, turn = 0 }
		run.stopped = clock
	end
	clock.left -= dt
	if clock.left <= 0 then
		if clock.still then
			strike(run, clock)
		else
			clock.still = true
			clock.left = Above.STOP.still
			clock.turn += 1
			run.Spells.fx(run, { t = "still", d = Above.STOP.still, p = room.center, s = "door_lock_1" })
		end
	end
	if not clock.still then
		return
	end
	-- Whatever is in the air hangs there until the bell.
	local caught = {}
	for _, shot in run.shots do
		if shot.alive and not shot.wait and shot.stoppedIn ~= clock.turn then
			shot.sinceStop = (shot.sinceStop or if shot.age > OUT then OUT else 0) + dt
			if shot.sinceStop >= OUT then
				shot.sinceStop = nil
				shot.stoppedIn = clock.turn
				table.insert(caught, shot)
			end
		end
	end
	run.Spells.hold(run, caught, clock.left)
end

-- The dying light -------------------------------------------------------------------------

local WARM = Color3.fromHex("ffb46a")
local DARK = Color3.fromHex("8a86b8")
Above.GLOW = { lasts = 17, least = 6, most = 25, fed = 0.75 }
Above.DARK = { grace = 2.6, every = 2.8 } -- seconds out of the light before it bites, and between bites

function Above.reach(lantern): number
	return Above.GLOW.least + (Above.GLOW.most - Above.GLOW.least) * (lantern.glow or 1)
end

-- Whether a point is in the light, on the floor where it matters.
function Above.lit(room, at: Vector3): boolean
	for _, lantern in room.lanterns do
		if lantern.burning and flat(lantern.position - at).Magnitude < Above.reach(lantern) then
			return true
		end
	end
	return false
end

-- A spell through a lantern that still burns.
function Above.feed(run, lantern)
	if hazard(run) == "dying" and lantern.burning and lantern.glow and lantern.glow < Above.GLOW.fed then
		lantern.glow = 1
		run.Spells.fx(run, { t = "ring", p = lantern.position + Vector3.new(0, 8, 0), r = 4, c = WARM, s = "lantern" })
	end
end

local function pool(run, lantern)
	local part = lantern.pool
	if not part or not part.Parent then
		part = Decor.bit(
			run.hazardFolder,
			"LightPool",
			Vector3.new(0.12, 1, 1),
			CFrame.new(lantern.position + Vector3.new(0, 0.1, 0)) * CFrame.Angles(0, 0, math.rad(90)),
			WARM,
			Enum.Material.Neon
		)
		part.Shape = Enum.PartType.Cylinder
		part.CastShadow = false
		part.Transparency = 0.86
		lantern.pool = part
	end
	return part
end

local function dropPools(run)
	for _, room in run.world.rooms do
		for _, lantern in room.lanterns do
			if lantern.pool then
				lantern.pool:Destroy()
				lantern.pool, lantern.glow = nil, nil
			end
		end
	end
end

local function stepDying(run, dt: number)
	local room = active(run)
	local fading = run.fading
	if not room then
		if fading then
			run.fading = nil
			dropPools(run)
		end
		return
	end
	if not fading or fading.room ~= room then
		dropPools(run)
		fading = { room = room, dark = {}, wait = 0, rng = Rng.derive("fading", run.seed, run.floorNumber, room.id) }
		run.fading = fading
		for _, lantern in room.lanterns do
			-- They do not all go at once.
			lantern.glow = fading.rng:float(0.75, 1)
		end
	end
	fading.wait -= dt
	local draw = fading.wait <= 0
	if draw then
		fading.wait = 0.25
	end
	for _, lantern in room.lanterns do
		if lantern.burning then
			if lantern.wasOut then
				lantern.wasOut = nil
				lantern.glow = 1
			end
			lantern.glow = (lantern.glow or 1) - dt / Above.GLOW.lasts
			if lantern.glow <= 0 then
				run.Director.snuff(run, room, lantern)
			end
		end
		if not lantern.burning then
			lantern.wasOut = true
			lantern.glow = 0
		end
		if draw then
			local part = pool(run, lantern)
			local wide = if lantern.burning then Above.reach(lantern) * 2 else 0.2
			part.Size = Vector3.new(0.12, wide, wide)
			part.Transparency = if lantern.burning then 0.86 else 1
		end
	end
	for _, climber in run.climbersList do
		local root = Party.root(climber)
		local safe = not root or climber.downed or climber.spectating or Above.lit(room, root.Position)
		if safe then
			fading.dark[climber] = 0
			continue
		end
		local before = fading.dark[climber] or 0
		local after = before + dt
		if before < 0.6 and after >= 0.6 then
			word(run, root.Position, "Out of the light!", DARK)
		end
		if after >= Above.DARK.grace then
			after = Above.DARK.grace - Above.DARK.every
			run.actor = nil
			run.Director.hurtClimber(run, climber, 1, "the dark")
		end
		fading.dark[climber] = after
	end
end

-- For Versions ---------------------------------------------------------------------------------

function Above.layRoom(run, room, rng)
	local kind = hazard(run)
	if kind ~= "ink" and kind ~= "panes" then
		return
	end
	for _, cell in room.plan.cells do
		local boss = room.plan.type == "boss"
		for _ = 1, if boss then 1 else 2 do
			local way = rng:pick(WAYS)
			local along = Vector3.new(math.abs(way.X), 0, math.abs(way.Z))
			local long = if kind == "ink" then Above.CASE.long else Above.PANE.long
			local at = place(run, room, cell, along, long, rng)
			if not at then
				-- No room for it that way round.
				along = Vector3.new(along.Z, 0, along.X)
				at = place(run, room, cell, along, long, rng)
			end
			if at and kind == "ink" then
				buildCase(run, room, at, along, rng)
			elseif at then
				Above.raisePane(run, room, at, along)
			end
		end
	end
end

function Above.newFloor(run)
	run.inkwells = nil
	run.panes = nil
	run.stopped = nil
	run.fading = nil
end

Above.STEPS = { ink = stepInk, panes = stepPanes, stopped = stepStopped, dying = stepDying }

return Above
