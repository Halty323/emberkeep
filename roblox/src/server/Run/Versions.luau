--!nonstrict
-- What a floor's second version does to its rooms (Shared/Floors.versions):
--
--   jars     shelves of jarred sparks. Break one and the sparks fly out:
--            whoever touches them first has them, and foes only get faster
--   tide     the water comes and goes while a fight is on. High, it covers
--            everything but the ledges round the lanterns
--   cinders  a line of fire crosses the room, with a gap or two in it. Water
--            and ice put it out, and it burns foes as well
--   blind    no lamps. Each climber carries a light of their own, and a
--            lantern lit in there does not burn for long
--
-- and the upper floors' four, which are in Above.luau: ink, panes, stopped
-- and dying. What the two floors that open by a deed do is in Stages.luau.
--
-- Run/Hazards calls in as a floor is built and on every step.

local TweenService = game:GetService("TweenService")

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Config = require(Shared.Config)
local Rng = require(Shared.Rng)

local Above = require(script.Parent.Above)
local Decor = require(script.Parent.Decor)
local Party = require(script.Parent.Party)
local Stages = require(script.Parent.Stages)
local WorldBuilder = require(script.Parent.WorldBuilder)

local Versions = {}

local S = Config.STUDS_PER_METRE
local CELL = Config.CELL

local function flat(v: Vector3): Vector3
	return Vector3.new(v.X, 0, v.Z)
end

local function word(run, at: Vector3, text: string, color: Color3)
	table.insert(run.hitQueue, { p = at + Vector3.new(0, 4, 0), r = text, c = color })
end

local function hazard(run): string
	return run.world.floor.hazard
end

-- Jars of sparks ------------------------------------------------------------------

local SPARK = Color3.fromHex("fff0b8")
local JARS = { Color3.fromHex("ffd98a"), Color3.fromHex("c9b0ff"), Color3.fromHex("ffe9c0"), Color3.fromHex("9fd8ff") }
Versions.SPARKS = 3 -- in a shelf
Versions.SPARK_LIFE = 12
Versions.HASTE = 3 -- seconds a foe is faster for one
local SHELVES = 2 -- in a cell

local function buildShelf(run, room, at: Vector3, alongX: boolean, rng)
	local turn = CFrame.new(at) * CFrame.Angles(0, if alongX then 0 else math.rad(90), 0)
	local shelf = Decor.bit(
		run.world.geometry,
		"SparkShelf",
		Vector3.new(6, 5, 1.6),
		turn * CFrame.new(0, 2.5, 0),
		Color3.fromHex("4a3a34"),
		Enum.Material.WoodPlanks
	)
	shelf.CanCollide = true
	shelf.CanQuery = true
	shelf.Transparency = 1 -- the box that spells and feet meet
	for _, side in { -1, 1 } do
		Decor.bit(
			shelf,
			"Bit",
			Vector3.new(0.35, 5, 1.6),
			turn * CFrame.new(side * 2.85, 2.5, 0),
			Color3.fromHex("4a3a34"),
			Enum.Material.Wood
		)
	end
	for level = 0, 2 do
		Decor.bit(
			shelf,
			"Bit",
			Vector3.new(6, 0.3, 1.6),
			turn * CFrame.new(0, 0.3 + level * 2.2, 0),
			Color3.fromHex("5c4a3e"),
			Enum.Material.WoodPlanks
		)
	end
	for i = 1, 5 do
		local high = i > 3
		local x = if high then -1.2 + (i - 4) * 2.4 else -1.9 + (i - 1) * 1.9
		local jar = Decor.bit(
			shelf,
			"Jar",
			Vector3.new(1.1, 1.3, 1.1),
			turn * CFrame.new(x + rng:float(-0.2, 0.2), if high then 3.3 else 1.1, 0),
			rng:pick(JARS),
			Enum.Material.Neon
		)
		jar.Transparency = 0.25
		jar.CastShadow = false
	end
	WorldBuilder.addProp(run.world, room, {
		id = 0,
		part = shelf,
		position = at + Vector3.new(0, 2.5, 0),
		radius = 2.8,
		hp = 1,
		room = room.id,
		kind = "sparks",
		loot = false,
	})
end

local function layShelves(run, room, rng)
	for _, cell in room.plan.cells do
		local centre = WorldBuilder.cellCenter(run.world.origin, cell.x, cell.z)
		local put = 0
		for _ = 1, 14 do
			if put >= SHELVES then
				break
			end
			-- Against a wall, clear of the doorways and the corner lanterns.
			local along = rng:pick({ -1, 1 }) * rng:float(9.5, 13.5)
			local side = rng:pick({ -1, 1 }) * (CELL / 2 - 3.4)
			local alongX = rng:chance(0.5)
			local at = centre + (if alongX then Vector3.new(along, 0, side) else Vector3.new(side, 0, along))
			local edge = centre + (if alongX then Vector3.new(along, 0, side * 1.25) else Vector3.new(side * 1.25, 0, along))
			local clear = not WorldBuilder.inside(run.world, room, edge, 0) -- there is a wall behind it
				and WorldBuilder.inside(run.world, room, at, 1)
				and not WorldBuilder.blocked(run.world, room, at, 3.4)
			for _, prop in room.props do
				clear = clear and flat(prop.position - at).Magnitude > prop.radius + 3.6
			end
			if clear then
				put += 1
				buildShelf(run, room, WorldBuilder.onFloor(run.world, at), alongX, rng)
			end
		end
	end
end

-- Loose sparks: they leap out, hang a while and go out.
function Versions.spill(run, at: Vector3, count: number, room)
	run.loose = run.loose or {}
	local rng = run.rng
	local turn = rng:float(0, math.pi * 2)
	for i = 1, count do
		local a = turn + i / count * math.pi * 2 + rng:float(-0.4, 0.4)
		local to = at + Vector3.new(math.cos(a), 0, math.sin(a)) * rng:float(3.5, 6.5)
		if room then
			to = WorldBuilder.clearNear(run.world, room, to, 1.5)
		end
		to = WorldBuilder.onFloor(run.world, to) + Vector3.new(0, 2.2, 0)
		local part =
			Decor.bit(run.world.folder, "LooseSpark", Vector3.one * 0.9, CFrame.new(at + Vector3.new(0, 3, 0)), SPARK, Enum.Material.Neon)
		part.Shape = Enum.PartType.Ball
		part.CastShadow = false
		if i == 1 then
			local light = Instance.new("PointLight")
			light.Color = SPARK
			light.Range = 9
			light.Brightness = 1.2
			light.Parent = part
		end
		TweenService:Create(part, TweenInfo.new(0.45, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), { Position = to }):Play()
		table.insert(run.loose, { part = part, at = to, age = 0 })
	end
end

function Versions.shelfBroken(run, prop)
	run.Spells.fx(run, { t = "burst", p = prop.position, c = SPARK, n = 14 })
	Versions.spill(run, WorldBuilder.onFloor(run.world, prop.position), Versions.SPARKS, run.world.rooms[prop.room])
end

local CATCH = 4.4

local function stepSparks(run, dt: number)
	local loose = run.loose
	if not loose then
		return
	end
	local now = os.clock()
	for i = #loose, 1, -1 do
		local spark = loose[i]
		spark.age += dt
		local gone = spark.age > Versions.SPARK_LIFE
		if spark.age > Versions.SPARK_LIFE - 2 then
			spark.part.Transparency = 0.7
		end
		if not gone and spark.age > 0.3 then
			for _, climber in run.climbersList do
				local root = Party.root(climber)
				if
					root
					and not climber.downed
					and climber.sparks < Party.mostSparks(climber)
					and flat(root.Position - spark.at).Magnitude < CATCH
					and math.abs(root.Position.Y - spark.at.Y) < 7
				then
					climber.sparks += 1
					Party.publish(climber)
					word(run, root.Position, "Spark!", SPARK)
					gone = true
					break
				end
			end
		end
		if not gone and spark.age > 0.3 then
			for _, foe in run.foes do
				if foe.alive and foe.targetable and not foe.inert and flat(foe.position - spark.at).Magnitude < foe.radius + 1.6 then
					if foe.spec.swallows then
						foe.spec.swallows(run, foe)
					elseif foe.boss then
						continue
					else
						foe.auraHaste = math.max(foe.auraHaste, now + Versions.HASTE)
						word(run, foe.position, "Quick!", SPARK)
					end
					gone = true
					break
				end
			end
		end
		if gone then
			run.Spells.fx(run, { t = "burst", p = spark.at, c = SPARK, n = 5 })
			spark.part:Destroy()
			table.remove(loose, i)
		end
	end
end

-- The tide -------------------------------------------------------------------------------

local WATER = Color3.fromHex("5fa9b0")
Versions.TIDE = { low = 7, warn = 1.8, high = 6 }
Versions.LEVEL = 2.5 -- how high it comes, in studs; ledges stand at three (WorldBuilder puts one in each corner)
Versions.BREATH = 3 -- seconds in the high water before it hurts
Versions.DROWN = 2.5 -- and between one hurt and the next

local function sheetsFor(run, room)
	local sheets = {}
	for _, c in room.plan.cells do
		local at = WorldBuilder.cellCenter(run.world.origin, c.x, c.z)
		local sheet = Decor.bit(
			run.hazardFolder,
			"Tide",
			Vector3.new(CELL, 0.4, CELL),
			CFrame.new(at - Vector3.new(0, 1.5, 0)),
			WATER,
			Enum.Material.Glass
		)
		sheet.Transparency = 0.4
		sheet.Reflectance = 0.15
		sheet.CastShadow = false
		table.insert(sheets, { part = sheet, at = at })
	end
	return sheets
end

local function lift(tide, up: number, seconds: number)
	for _, sheet in tide.sheets do
		TweenService:Create(sheet.part, TweenInfo.new(seconds, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut), {
			CFrame = CFrame.new(sheet.at + Vector3.new(0, up - 0.2, 0)),
		}):Play()
	end
end

local function tideTo(run, tide, state: string)
	tide.state = state
	tide.left = Versions.TIDE[state]
	local room = tide.room
	if state == "warn" then
		for _, sheet in tide.sheets do
			run.Spells.fx(run, { t = "ring", p = sheet.at, r = 5 * S, c = WATER })
		end
		lift(tide, 0.5, Versions.TIDE.warn)
		if not tide.told then
			tide.told = true
			run.Director.announce(run, "The tide is coming in", "Get onto a ledge.", WATER)
		end
	elseif state == "high" then
		lift(tide, Versions.LEVEL, 0.7)
		run.Spells.fx(run, { t = "shake", m = 0.15, p = room.center })
		run.residue:flood(room, Versions.LEVEL)
	else
		lift(tide, -1.5, 1.1)
		run.residue:flood(nil)
	end
end

local function endTide(run)
	local tide = run.tide
	if tide then
		run.tide = nil
		if run.residue then
			run.residue:flood(nil)
		end
		for _, sheet in tide.sheets do
			sheet.part:Destroy()
		end
	end
end

local function stepTide(run, dt: number)
	local room = run.world.rooms[run.activeRoom or ""]
	local tide = run.tide
	if tide and tide.room ~= room then
		endTide(run)
		tide = nil
	end
	if not room or not run.residue then
		return
	end
	if not tide then
		tide = { room = room, sheets = sheetsFor(run, room), breath = {} }
		run.tide = tide
		tideTo(run, tide, "low")
		tide.left = 5
	end
	tide.left -= dt
	if tide.left <= 0 then
		tideTo(run, tide, if tide.state == "low" then "warn" elseif tide.state == "warn" then "high" else "low")
	end
	for _, climber in run.climbersList do
		local root = Party.root(climber)
		local under = tide.state == "high"
			and root ~= nil
			and not climber.downed
			and (climber.stats.leaky_boots or 0) <= 0
			and root.Position.Y - 3 < run.world.origin.Y + Versions.LEVEL - 0.6
			and run.residue:kindAt(root.Position) == "water"
		if not under then
			tide.breath[climber] = math.max(0, (tide.breath[climber] or 0) - dt * 2)
			continue
		end
		local before = tide.breath[climber] or 0
		tide.breath[climber] = before + dt
		if before <= 0 then
			word(run, root.Position, "Deep water!", WATER)
		elseif tide.breath[climber] >= Versions.BREATH then
			tide.breath[climber] = Versions.BREATH - Versions.DROWN
			run.actor = nil
			run.Director.hurtClimber(run, climber, 1, "the tide")
		end
	end
end

-- Running fire --------------------------------------------------------------------------------

local FIRE = Color3.fromHex("ff8a3a")
Versions.FRONT = { first = 4, every = 8.5, warn = 1.7, speed = 15, lane = 6 }
local FRONT_HIGH = 7
local FRONT_DAMAGE = 12

-- A line of fire from one side of a room to the other. `dir` is one of the
-- four ways along the walls; `gaps` how many lanes in a row stay open.
function Versions.front(run, room, rng, dir: Vector3?)
	local lane = Versions.FRONT.lane
	local ways = { Vector3.new(1, 0, 0), Vector3.new(-1, 0, 0), Vector3.new(0, 0, 1), Vector3.new(0, 0, -1) }
	local ahead = dir or rng:pick(ways)
	local across = Vector3.new(math.abs(ahead.Z), 0, math.abs(ahead.X))
	local low, high = Vector3.one * math.huge, -Vector3.one * math.huge
	for _, c in room.plan.cells do
		local at = WorldBuilder.cellCenter(run.world.origin, c.x, c.z)
		low = low:Min(at - Vector3.new(CELL / 2, 0, CELL / 2))
		high = high:Max(at + Vector3.new(CELL / 2, 0, CELL / 2))
	end
	local size = high - low
	local reach = math.abs(size:Dot(ahead))
	local corner = Vector3.new(if ahead.X < 0 then high.X else low.X, run.world.origin.Y, if ahead.Z < 0 then high.Z else low.Z)
	local count = math.floor(size:Dot(across) / lane + 0.5)
	-- Two lanes open for every eight: one gap in each cell's width.
	local open: { [number]: boolean } = {}
	for first = 0, count - 1, 8 do
		local gap = first + rng:int(1, 5)
		open[gap], open[gap + 1] = true, true
	end
	local front = {
		room = room,
		corner = corner,
		ahead = ahead,
		across = across,
		at = -Versions.FRONT.warn * Versions.FRONT.speed,
		reach = reach,
		lanes = {},
		hit = {},
	}
	local lanes, gaps = {}, {}
	for i = 0, count - 1 do
		local side = (i + 0.5) * lane
		-- Where along its way the lane is in the room.
		local from, to = nil, 0
		for step = 1, reach, 3 do
			if WorldBuilder.inside(run.world, room, corner + across * side + ahead * step, 0) then
				from = from or step
				to = step
			end
		end
		if from then
			table.insert(if open[i] then gaps else lanes, `{i}:{math.floor(from)}:{math.floor(to + 2)}`)
			if not open[i] then
				front.lanes[i] = { side = side, from = from, to = to + 2 }
			end
		end
	end
	run.fronts = run.fronts or {}
	run.frontId = (run.frontId or 0) + 1
	front.id = run.frontId
	table.insert(run.fronts, front)
	run.Spells.fx(run, {
		t = "front",
		p = corner,
		d = ahead,
		s = Versions.FRONT.speed,
		k = Versions.FRONT.warn,
		w = lane,
		l = table.concat(lanes, ","),
		g = table.concat(gaps, ","),
		i = front.id,
		c = FIRE,
	})
	return front
end

local function stepFront(run, front, dt: number): boolean
	front.at += Versions.FRONT.speed * dt
	if front.at < 0 then
		return true
	end
	if front.at > front.reach then
		return false
	end
	local lane = Versions.FRONT.lane
	local residue = run.residue
	for i, one in front.lanes do
		if front.at < one.from or front.at > one.to then
			continue
		end
		local at = front.corner + front.across * one.side + front.ahead * front.at
		local kind = if residue then residue:kindAt(at) else ""
		if kind == "water" or kind == "ice" then
			front.lanes[i] = nil
			run.Spells.fx(run, { t = "frontout", i = front.id, n = i })
			continue
		end
		if kind == "moss" or kind == "wax" then
			residue:ignite(at, lane * 0.4, false)
		end
	end
	local function caught(p: Vector3, r: number): boolean
		local to = p - front.corner
		if math.abs(to:Dot(front.ahead) - front.at) > r + 0.8 then
			return false
		end
		local one = front.lanes[math.floor(to:Dot(front.across) / lane)]
		return one ~= nil and front.at >= one.from and front.at <= one.to
	end
	for _, climber in run.climbersList do
		local root = Party.root(climber)
		if root and not climber.downed and not climber.spectating and not front.hit[climber] and caught(root.Position, 0.8) then
			local up = root.Position.Y - 3 - WorldBuilder.groundAt(run.world, root.Position)
			if up < FRONT_HIGH then
				front.hit[climber] = true
				run.actor = nil
				run.Director.hurtClimber(run, climber, 1, "running fire")
			end
		end
	end
	for _, foe in table.clone(run.foes) do
		if
			foe.alive
			and foe.targetable
			and not foe.boss
			and not foe.def.flying
			and not front.hit[foe]
			and caught(foe.position, foe.radius * 0.5)
		then
			front.hit[foe] = true
			run.Foes.applyStatus(run, foe, { burn = 1.5 }, nil)
			run.Foes.damage(run, foe, FRONT_DAMAGE * (1 + 0.3 * (run.depth - 1)), { cause = "blast" })
		end
	end
	return true
end

local function stepFire(run, dt: number)
	local room = run.world.rooms[run.activeRoom or ""]
	local fire = run.wildfire
	if not room then
		run.wildfire = nil
		if run.fronts and #run.fronts > 0 then
			run.fronts = {}
			run.Spells.fx(run, { t = "frontout" })
		end
		return
	end
	if not fire or fire.room ~= room then
		fire = { room = room, left = Versions.FRONT.first, rng = Rng.derive("wildfire", run.seed, run.floorNumber, room.id) }
		run.wildfire = fire
	end
	fire.left -= dt
	if fire.left <= 0 then
		-- A boss is enough to watch: half as often with one.
		fire.left = Versions.FRONT.every * (if run.boss then 2 else 1)
		Versions.front(run, room, fire.rng)
	end
	local fronts = run.fronts or {}
	for i = #fronts, 1, -1 do
		if not stepFront(run, fronts[i], dt) then
			table.remove(fronts, i)
		end
	end
end

-- The light you carry ----------------------------------------------------------------------------

Versions.LANTERN_BURNS = 9 -- seconds, in the Blind Crypt
local CARRIED = "CarriedLight"

local function stepBlind(run, dt: number)
	run.blindWait = (run.blindWait or 0) - dt
	if run.blindWait > 0 then
		return
	end
	run.blindWait = 0.25
	for _, climber in run.climbersList do
		local root = Party.root(climber)
		if root then
			local light = root:FindFirstChild(CARRIED)
			if not light then
				light = Instance.new("PointLight")
				light.Name = CARRIED
				light.Color = Color3.fromHex("ffcf90")
				light.Brightness = 1.6
				light.Shadows = true
				light.Parent = root
			end
			light.Range = 24 + 4 * Party.kindleLevel(climber)
			light.Enabled = not climber.downed
		end
	end
	local room = run.world.rooms[run.activeRoom or ""]
	if not room then
		return
	end
	for _, lantern in room.lanterns do
		if lantern.burning and os.clock() - (lantern.litAt or 0) > Versions.LANTERN_BURNS then
			run.Director.snuff(run, room, lantern)
		end
	end
end

local function dropLights(run)
	for _, climber in run.climbersList or {} do
		local root = Party.root(climber)
		local light = root and root:FindFirstChild(CARRIED)
		if light then
			light:Destroy()
		end
	end
end

-- For Hazards --------------------------------------------------------------------------------------

function Versions.layRoom(run, room, rng)
	if hazard(run) == "jars" and (room.plan.type == "combat" or room.plan.type == "boss") then
		layShelves(run, room, rng)
	end
	Above.layRoom(run, room, rng)
	Stages.layRoom(run, room, rng)
end

-- The floor is left, or the climb over.
function Versions.clear(run)
	Stages.clear(run)
	dropLights(run)
end

function Versions.newFloor(run)
	for _, spark in run.loose or {} do
		spark.part:Destroy()
	end
	run.loose = nil
	run.tide = nil
	run.fronts = nil
	run.wildfire = nil
	run.laid = nil
	Above.newFloor(run)
	Stages.newFloor(run)
	if hazard(run) ~= "blind" then
		dropLights(run)
	end
end

local STEPS = { tide = stepTide, cinders = stepFire, blind = stepBlind }

function Versions.step(run, dt: number)
	stepSparks(run, dt)
	local step = STEPS[hazard(run)] or Above.STEPS[hazard(run)] or Stages.STEPS[hazard(run)]
	if step then
		step(run, dt)
	end
end

return Versions
