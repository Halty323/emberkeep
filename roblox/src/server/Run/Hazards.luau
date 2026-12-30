--!nonstrict
-- What a floor theme or twist builds into its rooms (scripts/combat/
-- floor_hazards.gd): lasting pools of water, wax, frost or moss laid into the
-- residue, fire vents that breathe on a rhythm, and pendulum blades that
-- swing across the floor. Everything is laid from the room's own seeded
-- stream, so a room always looks the same and neither fights nor loot
-- shift. Vents and pendulums run only while the room's fight is on.

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Config = require(Shared.Config)
local Rng = require(Shared.Rng)

local Above = require(script.Parent.Above)
local Versions = require(script.Parent.Versions)
local WorldBuilder = require(script.Parent.WorldBuilder)

local Hazards = {}

local S = Config.STUDS_PER_METRE
local CELL = Config.CELL

-- kind, fewest and most per cell, smallest and largest radius (metres)
local PATCHES = {
	water = { "water", 2, 3, 1.3, 2.2 },
	flooded = { "water", 1, 2, 1.5, 2.6 },
	wax = { "wax", 2, 3, 1.2, 2.0 },
	frost = { "ice", 2, 3, 1.2, 2.0 },
	overgrown = { "moss", 2, 3, 1.0, 1.8 },
	ink = { "ink", 1, 2, 1.0, 1.7 },
	cinders = { "moss", 2, 3, 1.0, 1.8 }, -- dead and dry
}
Hazards.PATCHES = PATCHES

local VENT_REACH = 1.15 * S
local VENT_WARNING = 1.0
local VENT_REST = { 3.6, 5.6 }
local VENT_DAMAGE = 8
local PENDULUM_SWING = 2.9 * S
local PENDULUM_PERIOD = 3.4
local PENDULUM_BLADE = 0.75 * S
local PENDULUM_DAMAGE = 18
local CLEAR_OF = 2.4 * S

local function part(parent: Instance, name: string, size: Vector3, color: Color3, material: Enum.Material, transparency: number): Part
	local p = Instance.new("Part")
	p.Name = name
	p.Anchored = true
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.CastShadow = false
	p.Size = size
	p.Color = color
	p.Material = material
	p.Transparency = transparency
	p.Parent = parent
	return p
end

-- A floor point in a cell, clear of the room's anchor and centre (where
-- reliquaries and the stair stand).
local function spot(world, room, cell, rng, margin: number)
	local centre = WorldBuilder.cellCenter(world.origin, cell.x, cell.z)
	for _ = 1, 12 do
		local at = centre + Vector3.new(rng:float(-0.4, 0.4) * CELL, 0, rng:float(-0.3, 0.3) * CELL)
		if not WorldBuilder.inside(world, room, at, margin) then
			continue
		end
		local clear = true
		for _, keep in { room.center, room.anchor } do
			if Vector3.new(keep.X - at.X, 0, keep.Z - at.Z).Magnitude < CLEAR_OF then
				clear = false
			end
		end
		for _, pillar in room.pillars do
			if Vector3.new(pillar.position.X - at.X, 0, pillar.position.Z - at.Z).Magnitude < pillar.radius + margin then
				clear = false
			end
		end
		if clear then
			return at
		end
	end
	return nil
end

local function layPatches(run, room, spec, rng)
	local residue = run.residue
	for _, cell in room.plan.cells do
		for _ = 1, rng:int(spec[2], spec[3]) do
			local at = spot(run.world, room, cell, rng, 1.4 * S)
			if not at then
				continue
			end
			local radius = rng:float(spec[4], spec[5]) * S
			-- Two or three overlapping rounds make a pool look poured.
			for _ = 1, rng:int(2, 3) do
				local offset = Vector3.new(1, 0, 0) * radius * rng:float(0.2, 0.6)
				local angle = rng:float(0, math.pi * 2)
				offset = Vector3.new(offset.X * math.cos(angle), 0, offset.X * math.sin(angle))
				residue:add(spec[1], at + offset, radius * rng:float(0.55, 0.8), true)
			end
		end
	end
end

local function addVent(run, room, at: Vector3, rng)
	local folder = run.hazardFolder
	local base = part(folder, "Vent", Vector3.new(1.35 * S, 0.25, 1.35 * S), Color3.fromHex("2a2522"), Enum.Material.Slate, 0)
	base.CFrame = CFrame.new(at + Vector3.new(0, 0.12, 0))
	local slits = {}
	for i = 0, 3 do
		local slit = part(folder, "Slit", Vector3.new(0.25, 0.1, 0.9 * S), Color3.fromHex("b74716"), Enum.Material.Neon, 0.4)
		slit.CFrame = CFrame.new(at + Vector3.new((-0.36 + i * 0.24) * S, 0.3, 0))
		table.insert(slits, slit)
	end
	local warning =
		part(folder, "VentWarning", Vector3.new(0.2, VENT_REACH * 2, VENT_REACH * 2), Color3.fromHex("ff8a4a"), Enum.Material.Neon, 1)
	warning.Shape = Enum.PartType.Cylinder
	warning.CFrame = CFrame.new(at + Vector3.new(0, 0.2, 0)) * CFrame.Angles(0, 0, math.rad(90))
	local rest = rng:float(VENT_REST[1], VENT_REST[2])
	table.insert(run.vents, {
		room = room,
		at = at,
		slits = slits,
		warning = warning,
		state = "rest",
		timer = rest * 0.6,
		rest = rest,
	})
end

local function addPendulum(run, room, at: Vector3, rng)
	local folder = run.hazardFolder
	local angle = ({ 0, math.pi / 2, math.pi / 4, -math.pi / 4 })[rng:int(1, 4)]
	local axis = Vector3.new(math.cos(angle), 0, math.sin(angle))
	local groove = part(folder, "Groove", Vector3.new(PENDULUM_SWING * 2.2, 0.1, 0.5), Color3.fromHex("2a241c"), Enum.Material.Slate, 0)
	groove.CFrame = CFrame.lookAt(at + Vector3.new(0, 0.06, 0), at + Vector3.new(0, 0.06, 0) + axis:Cross(Vector3.yAxis))
	local rod = part(folder, "Rod", Vector3.new(0.3, 1, 0.3), Color3.fromHex("8a7550"), Enum.Material.Metal, 0)
	local blade = part(folder, "Blade", Vector3.new(0.6, 1.6, PENDULUM_BLADE * 2), Color3.fromHex("c9b48a"), Enum.Material.Metal, 0)
	blade.Reflectance = 0.2
	table.insert(run.pendulums, {
		room = room,
		at = at,
		axis = axis,
		rod = rod,
		blade = blade,
		phase = rng:float(0, math.pi * 2),
		struck = {},
	})
end

-- Lays one room's hazards when the floor is built.
function Hazards.layRoom(run, room)
	local rng = Rng.derive("hazards", run.seed, run.floorNumber, room.id)
	local floor = run.world.floor
	local fight = room.plan.type == "combat" or room.plan.type == "boss"
	local layers = { floor.hazard, run.world.plan.twist or "" }
	-- A climb's twists lay their own, on every floor or on some.
	for _, layer in run.rules.layers do
		if not table.find(layers, layer.patch) and (not layer.floors or table.find(layer.floors, floor.id)) then
			table.insert(layers, layer.patch)
		end
	end
	for _, layer in layers do
		local spec = PATCHES[layer]
		if spec and run.residue then
			layPatches(run, room, spec, rng)
		end
	end
	if not fight then
		return
	end
	Versions.layRoom(run, room, rng)
	if floor.hazard == "vents" then
		for _, cell in room.plan.cells do
			for _ = 1, 2 do
				local at = spot(run.world, room, cell, rng, 1.4 * S)
				if at then
					addVent(run, room, at, rng)
				end
			end
		end
	elseif (floor.hazard == "pendulums" or floor.hazard == "stopped") and room.plan.type == "combat" then
		for _, cell in room.plan.cells do
			local at = spot(run.world, room, cell, rng, 3.2 * S)
			if at then
				addPendulum(run, room, at, rng)
			end
		end
	end
end

function Hazards.build(run)
	if run.hazardFolder then
		run.hazardFolder:Destroy()
	end
	local folder = Instance.new("Folder")
	folder.Name = "Hazards"
	folder.Parent = run.world.folder
	run.hazardFolder = folder
	run.vents = {}
	run.pendulums = {}
	run.hazardTime = 0
	Versions.newFloor(run)
	for _, id in run.world.plan.order do
		Hazards.layRoom(run, run.world.rooms[id])
	end
end

local function running(run, room): boolean
	return run.activeRoom == room.id
end

local function erupt(run, vent)
	vent.state = "rest"
	vent.timer = vent.rest
	vent.warning.Transparency = 1
	local at = vent.at
	if run.residue then
		run.residue:scorch(at, VENT_REACH)
	end
	run.Spells.fx(run, { t = "burst", p = at + Vector3.new(0, 1.4, 0), c = Color3.fromHex("ff9a4a"), n = 14 })
	run.Spells.fx(run, { t = "ring", p = at, r = VENT_REACH, c = Color3.fromHex("ff8a4a") })
	run.Spells.makeNoise(run, at, 1.5)
	run.Foes.hurtNear(run, at, VENT_REACH + 1, "a fire vent", true)
	for _, foe in table.clone(run.foes) do
		if foe.alive and foe.targetable and not foe.def.flying then
			if Vector3.new(foe.position.X - at.X, 0, foe.position.Z - at.Z).Magnitude < VENT_REACH + foe.radius then
				run.Foes.applyStatus(run, foe, { burn = 1.5 }, nil)
				run.Foes.damage(run, foe, VENT_DAMAGE, { cause = "blast" })
			end
		end
	end
end

local function stepVent(run, vent, dt: number)
	if not running(run, vent.room) then
		vent.warning.Transparency = 1
		return
	end
	vent.timer -= dt
	local glow = 0
	if vent.state == "rest" then
		if vent.timer <= 0 then
			vent.state = "warn"
			vent.timer = VENT_WARNING
			vent.warning.Transparency = 0.6
		end
	else
		glow = 1 - vent.timer / VENT_WARNING
		if vent.timer <= 0 then
			erupt(run, vent)
		end
	end
	local t = 0.6 - glow * 0.55
	for _, slit in vent.slits do
		slit.Transparency = t
	end
end

-- The blade is low, and dangerous, through the middle of its swing; at
-- either end it rises over everyone's head.
local function stepPendulum(run, pendulum)
	local live = running(run, pendulum.room)
	local wave = run.hazardTime * math.pi * 2 / PENDULUM_PERIOD + pendulum.phase
	local s = if live then math.sin(wave) else 0
	local height = (0.45 + 1.25 * s * s) * S
	local bob = pendulum.axis * PENDULUM_SWING * s
	local origin = run.world.origin
	local bladeAt = Vector3.new(pendulum.at.X, origin.Y, pendulum.at.Z) + bob + Vector3.new(0, height, 0)
	pendulum.blade.CFrame = CFrame.lookAt(bladeAt, bladeAt + pendulum.axis:Cross(Vector3.yAxis))
	local top = Vector3.new(pendulum.at.X, origin.Y + Config.WALL_HEIGHT, pendulum.at.Z)
	local length = (top - bladeAt).Magnitude
	pendulum.rod.Size = Vector3.new(0.3, length, 0.3)
	pendulum.rod.CFrame = CFrame.lookAt((top + bladeAt) / 2, bladeAt) * CFrame.Angles(math.rad(90), 0, 0)
	if not live or height > 1.1 * S then
		return
	end
	local center = Vector3.new(bladeAt.X, origin.Y, bladeAt.Z)
	local across = pendulum.axis:Cross(Vector3.yAxis)
	local a = center - across * PENDULUM_BLADE
	local b = center + across * PENDULUM_BLADE
	run.Foes.hurtLine(run, a, b, 0.45 * S + 1.4, "a swinging blade", true)
	local swingDir = pendulum.axis * (if math.cos(wave) >= 0 then 1 else -1)
	local now = run.hazardTime
	for _, foe in table.clone(run.foes) do
		if not foe.alive or not foe.targetable or foe.boss or foe.def.flying then
			continue
		end
		local ab = b - a
		local p = foe.position
		local t = math.clamp((p - a):Dot(ab) / ab:Dot(ab), 0, 1)
		if ((a + ab * t) - p).Magnitude > 0.4 * S + foe.radius then
			continue
		end
		if (pendulum.struck[foe.id] or -9) > now - 1 then
			continue
		end
		pendulum.struck[foe.id] = now
		foe.knock += swingDir * 6 * S
		run.Foes.damage(run, foe, PENDULUM_DAMAGE, { cause = "blast" })
	end
end

function Hazards.step(run, dt: number)
	if not run.vents then
		return
	end
	if not Above.still(run) then
		run.hazardTime += dt -- pendulums hang where a stopped clock leaves them
	end
	Versions.step(run, dt)
	for _, vent in run.vents do
		stepVent(run, vent, dt)
	end
	for _, pendulum in run.pendulums do
		stepPendulum(run, pendulum)
	end
end

return Hazards
