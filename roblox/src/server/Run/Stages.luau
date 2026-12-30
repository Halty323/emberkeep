--!nonstrict
-- What the two floors that open by a deed do to their rooms (Versions calls
-- in here, as it does for the second versions of the others):
--
--   scenery  the Theatre. Marks appear on the boards, and painted flats come
--            down on them: trees, house fronts, a row of waves. They crush
--            whoever stands there, stop spells and embers, and are pulled up
--            again before the next scene. A struck flat falls over
--   stars    the Observatory. Everyone in it jumps high and falls slowly
--            under a dome full of stars

local TweenService = game:GetService("TweenService")

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Config = require(Shared.Config)
local Rng = require(Shared.Rng)

local Above = require(script.Parent.Above)
local Decor = require(script.Parent.Decor)
local Party = require(script.Parent.Party)
local WorldBuilder = require(script.Parent.WorldBuilder)

local Stages = {}

local CELL = Config.CELL
local HEIGHT = 18 -- studs from the floor to the ceiling

local function hazard(run): string
	return run.world.floor.hazard
end

local function active(run)
	return run.world.rooms[run.activeRoom or ""]
end

-- Scenery ------------------------------------------------------------------------------

local PAINT = Color3.fromHex("ffd9a0")
local BOARD = Color3.fromHex("6f5236")

Stages.SCENE = { first = 5, rest = 3.5, warn = 1.45, stay = 9, damage = 34, hits = 3 }
-- What a scene is made of: how many flats, how wide and how tall. Waves are
-- low enough to jump, and to cast over.
Stages.SETS = {
	{ id = "wood", count = 3, long = 5, tall = 12 },
	{ id = "street", count = 2, long = 9, tall = 11 },
	{ id = "sea", count = 2, long = 11, tall = 3.2 },
}
Stages.setById = {}
for _, set in Stages.SETS do
	Stages.setById[set.id] = set
end
local THICK = 1.2

local PAINTERS = {
	wood = function(bit, set, rng)
		bit(Vector3.new(1.5, set.tall * 0.55, 0.3), Vector3.new(0, -set.tall * 0.22, 0), Color3.fromHex("5a3d28"))
		for i, y in { 0.02, 0.2, 0.36 } do
			local w = set.long * (1.05 - i * 0.2)
			bit(
				Vector3.new(w, set.tall * 0.24, 0.4 + i * 0.05),
				Vector3.new(0, y * set.tall, 0),
				Color3.fromHex(rng:pick({ "4f7a4a", "5c8a50", "456e4c" }))
			)
		end
	end,
	street = function(bit, set, rng)
		local wall = Color3.fromHex(rng:pick({ "a8685a", "8a7a9a", "b08a5a" }))
		bit(Vector3.new(set.long * 0.96, set.tall * 0.74, 0.3), Vector3.new(0, -set.tall * 0.11, 0), wall)
		bit(Vector3.new(set.long, set.tall * 0.2, 0.4), Vector3.new(0, set.tall * 0.38, 0), Color3.fromHex("5a3a3a"))
		bit(Vector3.new(2, set.tall * 0.36, 0.45), Vector3.new(-set.long * 0.22, -set.tall * 0.3, 0), Color3.fromHex("4a3226"))
		for _, at in { { 0.22, -0.18 }, { 0.22, 0.12 }, { -0.22, 0.12 } } do
			bit(Vector3.new(1.7, 1.9, 0.45), Vector3.new(at[1] * set.long, at[2] * set.tall, 0), Color3.fromHex("ffd88a"), true)
		end
	end,
	sea = function(bit, set)
		bit(Vector3.new(set.long, set.tall * 0.7, 0.3), Vector3.new(0, -set.tall * 0.14, 0), Color3.fromHex("3f6f9a"))
		for i = -2, 2 do
			bit(
				Vector3.new(set.long / 5.4, set.tall * 0.34, 0.45),
				Vector3.new(i * set.long / 5, set.tall * 0.3, 0),
				Color3.fromHex("bfe0f0")
			)
		end
	end,
}

local function forget(run, prop)
	Above.goes(prop.home, prop.block)
	for _, list in { prop.home.props, run.world.props } do
		local index = table.find(list, prop)
		if index then
			table.remove(list, index)
		end
	end
	local scene = run.scene
	local index = scene and table.find(scene.flats, prop)
	if index then
		table.remove(scene.flats, index)
	end
end

-- Paints a flat of a set, standing at `at`.
local function paint(run, room, set, at: Vector3, along: Vector3, rng)
	local turn = CFrame.new(at) * CFrame.Angles(0, if along.X ~= 0 then 0 else math.rad(90), 0)
	local middle = turn * CFrame.new(0, set.tall / 2, 0)
	local body = Decor.bit(run.world.geometry, "Flat", Vector3.new(set.long, set.tall, THICK), middle, BOARD, Enum.Material.WoodPlanks)
	body.CanCollide = true
	body.CanQuery = true
	body.Transparency = if set.id == "wood" then 1 else 0
	for _, face in { -1, 1 } do
		PAINTERS[set.id](function(size: Vector3, off: Vector3, color: Color3, glows: boolean?)
			local where = middle * CFrame.new(off + Vector3.new(0, 0, face * (THICK / 2 + size.Z / 2 - 0.1)))
			Decor.bit(body, "Bit", size, where, color, if glows then Enum.Material.Neon else Enum.Material.Fabric)
		end, set, rng)
	end
	for _, side in { -1, 1 } do
		local long = HEIGHT - set.tall
		Decor.bit(
			body,
			"Rope",
			Vector3.new(0.16, long, 0.16),
			middle * CFrame.new(side * set.long * 0.4, set.tall / 2 + long / 2, 0),
			Color3.fromHex("c8b48a"),
			Enum.Material.Fabric
		)
	end
	local prop: any = {
		id = 0,
		part = body,
		position = at + Vector3.new(0, set.tall / 2, 0),
		radius = set.long / 2,
		hp = Stages.SCENE.hits,
		room = room.id,
		home = room,
		kind = "flat",
		loot = false,
		rect = Above.rectOf(run, at, along, set.long, THICK),
		along = along,
		at = at,
		set = set,
	}
	prop.block = { kind = "flat", rect = prop.rect, height = set.tall, prop = prop }
	return prop
end

-- Everything of a flat, `up` studs above where it stands.
local function hoist(prop, up: number, time: number?)
	local parts = prop.part:GetDescendants()
	table.insert(parts, prop.part)
	for _, p in parts do
		if p:IsA("BasePart") then
			local stands = prop.stood and prop.stood[p] or p.CFrame
			prop.stood = prop.stood or {}
			prop.stood[p] = stands
			local to = stands + Vector3.new(0, up, 0)
			if time then
				local style = if up > 0 then Enum.EasingDirection.In else Enum.EasingDirection.Out
				TweenService:Create(p, TweenInfo.new(time, Enum.EasingStyle.Quad, style), { CFrame = to }):Play()
			else
				p.CFrame = to
			end
		end
	end
end

-- It is down: whoever stood there is under it or beside it now.
local function landed(run, room, prop)
	local across = Vector3.new(prop.along.Z, 0, prop.along.X)
	local long = prop.set.long
	local a, b = prop.at - prop.along * long / 2, prop.at + prop.along * long / 2
	Above.stands(room, prop.block)
	WorldBuilder.addProp(run.world, room, prop)
	run.Spells.fx(run, { t = "burst", p = prop.at + Vector3.new(0, 1, 0), c = PAINT, n = 14, s = "break_wood" })
	run.Spells.fx(run, { t = "shake", m = 0.2, p = prop.at })
	run.Spells.makeNoise(run, prop.at, 1.5)
	run.actor = nil
	run.Foes.hurtLine(run, a, b, THICK / 2 + 1.6, "falling scenery")
	for _, climber in run.climbersList do
		local root = Party.root(climber)
		if root then
			local to = root.Position - prop.at
			local side = to:Dot(across)
			if math.abs(side) < THICK / 2 + 1.6 and math.abs(to:Dot(prop.along)) < long / 2 + 1 then
				run.Spells.push(run, climber, across * (if side >= 0 then 34 else -34))
			end
		end
	end
	for _, foe in table.clone(run.foes) do
		local to = foe.position - prop.at
		local side = to:Dot(across)
		local reach = THICK / 2 + foe.radius
		if foe.alive and math.abs(side) < reach and math.abs(to:Dot(prop.along)) < long / 2 + foe.radius then
			if foe.spec.moves ~= false then
				local out = across * ((if side >= 0 then reach + 0.4 else -reach - 0.4) - side)
				if WorldBuilder.inside(run.world, room, foe.position + out, foe.radius) then
					foe.position += out
				end
			end
			if foe.targetable and not foe.inert then
				run.Foes.damage(run, foe, Stages.SCENE.damage * (1 + 0.35 * (run.depth - 1)), { cause = "blast", dir = across })
			end
		end
	end
end

-- Lets one flat down on a marked spot.
function Stages.drop(run, room, set, at: Vector3, along: Vector3, rng)
	local warn = Stages.SCENE.warn
	local half = along * set.long / 2
	run.Spells.fx(run, { t = "line", a = at - half, b = at + half, w = THICK + 3.2, d = warn, c = PAINT })
	table.insert(run.lobs, {
		at = at,
		time = warn,
		always = true,
		land = function()
			if run.scene == nil or run.scene.room ~= room or not run.world.geometry.Parent then
				return
			end
			local prop = paint(run, room, set, at, along, rng)
			hoist(prop, HEIGHT)
			hoist(prop, 0, 0.12)
			table.insert(run.scene.flats, prop)
			landed(run, room, prop)
		end,
	})
end

-- Pulls a flat up into the dark over the stage.
function Stages.pull(run, prop)
	forget(run, prop)
	prop.hp = 0
	prop.part.CanCollide = false
	prop.part.CanQuery = false
	hoist(prop, HEIGHT, 0.5)
	task.delay(0.55, function()
		prop.part:Destroy()
	end)
end

-- Struck often enough, it falls away from whoever did it.
function Stages.topple(run, prop, climber)
	forget(run, prop)
	local across = Vector3.new(prop.along.Z, 0, prop.along.X)
	local root = climber and Party.root(climber)
	local side = if root then (prop.at - root.Position):Dot(across) else 1
	local dir = if side >= 0 then across else -across
	local at, set = prop.at, prop.set
	local far = at + dir * set.tall
	local time = 0.5
	run.Spells.fx(run, { t = "line", a = at, b = far, w = set.long, d = time, c = PAINT })
	local up = CFrame.lookAt(at, at + dir)
	local board = Decor.bit(
		run.hazardFolder,
		"FallenFlat",
		Vector3.new(set.long, set.tall, 0.5),
		up * CFrame.new(0, set.tall / 2, 0),
		BOARD,
		Enum.Material.WoodPlanks
	)
	local down = up * CFrame.Angles(math.rad(-90), 0, 0) * CFrame.new(0, set.tall / 2, 0.3)
	TweenService:Create(board, TweenInfo.new(time, Enum.EasingStyle.Quad, Enum.EasingDirection.In), { CFrame = down }):Play()
	task.delay(6, function()
		board:Destroy()
	end)
	table.insert(run.lobs, {
		at = far,
		time = time,
		always = true,
		land = function()
			run.Spells.fx(run, { t = "burst", p = at:Lerp(far, 0.55) + Vector3.new(0, 1, 0), c = PAINT, n = 14, s = "break_wood" })
			for _, foe in table.clone(run.foes) do
				local to = foe.position - at
				local ahead = to:Dot(dir)
				if
					foe.alive
					and foe.targetable
					and not foe.inert
					and ahead > -foe.radius
					and ahead < set.tall + foe.radius
					and math.abs(to:Dot(prop.along)) < set.long / 2 + foe.radius
				then
					run.Foes.damage(
						run,
						foe,
						Stages.SCENE.damage * (1 + 0.35 * (run.depth - 1)),
						{ owner = climber, cause = "blast", dir = dir }
					)
				end
			end
		end,
	})
end

-- Where the next scene is played: round a climber.
local function setScene(run, room, scene)
	local standing = {}
	for _, climber in run.climbersList do
		local root = Party.root(climber)
		if root and not climber.downed and not climber.spectating then
			table.insert(standing, root.Position)
		end
	end
	if #standing == 0 then
		return
	end
	local near = scene.rng:pick(standing)
	local cell, close = nil, math.huge
	for _, each in room.plan.cells do
		local d = run.Foes.dist2(WorldBuilder.cellCenter(run.world.origin, each.x, each.z), near)
		if d < close then
			cell, close = each, d
		end
	end
	scene.turn += 1
	local set = Stages.SETS[(scene.turn + scene.start) % #Stages.SETS + 1]
	local spots = {}
	for _ = 1, if run.boss then math.max(1, set.count - 1) else set.count do
		local along = if scene.rng:chance(0.5) then Vector3.new(1, 0, 0) else Vector3.new(0, 0, 1)
		local at = Above.place(run, room, cell, along, set.long, scene.rng)
		local free = at ~= nil
		for _, other in spots do
			free = free and run.Foes.dist2(other, at) > set.long + 3
		end
		if at and free then
			table.insert(spots, at)
			Stages.drop(run, room, set, at, along, scene.rng)
		end
	end
end

local function strikeSet(run, now: boolean?)
	local scene = run.scene
	if scene then
		for _, prop in table.clone(scene.flats) do
			if now then
				forget(run, prop)
				prop.part:Destroy()
			else
				Stages.pull(run, prop)
			end
		end
	end
end

local function stepScenery(run, dt: number)
	local room = active(run)
	local scene = run.scene
	if not room then
		if scene then
			strikeSet(run)
			run.scene = nil
		end
		return
	end
	if not scene or scene.room ~= room then
		strikeSet(run)
		local rng = Rng.derive("scenery", run.seed, run.floorNumber, room.id)
		scene = { room = room, flats = {}, left = Stages.SCENE.first, up = false, turn = 0, start = rng:int(0, 2), rng = rng }
		run.scene = scene
	end
	scene.left -= dt
	if scene.left > 0 then
		return
	end
	scene.up = not scene.up
	if scene.up then
		scene.left = Stages.SCENE.warn + Stages.SCENE.stay
		setScene(run, room, scene)
	else
		scene.left = Stages.SCENE.rest * (if run.boss then 1.8 else 1)
		strikeSet(run)
	end
end

-- The dome -------------------------------------------------------------------------------

Stages.WEIGHT = 0.27 -- of the usual pull downward
local STARS = { Color3.fromHex("ffffff"), Color3.fromHex("cfe0ff"), Color3.fromHex("ffe9c0"), Color3.fromHex("b8c8ff") }

-- Told to each climber's own client, which is what moves them.
local function weigh(climber, weight: number?)
	if climber.player:GetAttribute("Weight") ~= weight then
		climber.player:SetAttribute("Weight", weight)
	end
end

local function stepStars(run)
	for _, climber in run.climbersList do
		weigh(climber, Stages.WEIGHT)
	end
end

local function layStars(run, room, rng)
	for _, cell in room.plan.cells do
		local centre = WorldBuilder.cellCenter(run.world.origin, cell.x, cell.z)
		for _ = 1, 14 do
			local at = centre + Vector3.new(rng:float(-CELL / 2 + 2, CELL / 2 - 2), HEIGHT - 0.12, rng:float(-CELL / 2 + 2, CELL / 2 - 2))
			local wide = rng:float(0.2, 0.6)
			local star = Decor.bit(
				run.hazardFolder,
				"Star",
				Vector3.new(wide, 0.1, wide),
				CFrame.new(at) * CFrame.Angles(0, rng:float(0, 1.5), 0),
				rng:pick(STARS),
				Enum.Material.Neon
			)
			star.CastShadow = false
		end
	end
end

-- For Versions -----------------------------------------------------------------------------

function Stages.layRoom(run, room, rng)
	if hazard(run) == "stars" then
		layStars(run, room, rng)
	end
end

function Stages.newFloor(run)
	run.scene = nil
	if hazard(run) ~= "stars" then
		Stages.clear(run)
	end
end

function Stages.clear(run)
	for _, climber in run.climbersList or {} do
		weigh(climber, nil)
	end
end

Stages.STEPS = { scenery = stepScenery, stars = stepStars }

return Stages
