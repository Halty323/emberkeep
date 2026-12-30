--!nonstrict
-- Spells on the server: casting, flying spells, rays, the foes' embers,
-- and what a hit does (crits, statuses, chains, bursts, splits, reactions).
--
-- The server decides every hit. Clients get a message per cast and draw the
-- same flight themselves, so spells feel instant; the server says when a
-- spell ends and what it struck.

local Workspace = game:GetService("Workspace")

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Bends = require(Shared.Bends)
local Config = require(Shared.Config)
local Dashes = require(Shared.Dashes)
local Flight = require(Shared.Flight)
local Forge = require(Shared.Forge)
local Net = require(Shared.Net)
local Reactions = require(Shared.Reactions)
local Stats = require(Shared.Stats)

local Above = require(script.Parent.Above)
local Party = require(script.Parent.Party)
local WorldBuilder = require(script.Parent.WorldBuilder)

-- server/Run/Weaving, which casts living spellbooks, puts itself here.
local Spells = { weaving = nil :: any }

local S = Config.STUDS_PER_METRE
local spellEvent = Net.event("Spell")

local FRIENDLY_RADIUS = 0.7
local HOSTILE_RADIUS = 0.9

local function flat(v: Vector3): Vector3
	local f = Vector3.new(v.X, 0, v.Z)
	return if f.Magnitude > 1e-4 then f.Unit else Vector3.new(0, 0, -1)
end

-- Turns a direction around the vertical axis, keeping its pitch.
local function yaw(dir: Vector3, angle: number): Vector3
	local c, s = math.cos(angle), math.sin(angle)
	return Vector3.new(dir.X * c - dir.Z * s, dir.Y, dir.X * s + dir.Z * c)
end
Spells.yaw = yaw

local function geometryParams(run): RaycastParams
	if not run.rayParams then
		local params = RaycastParams.new()
		params.FilterType = Enum.RaycastFilterType.Include
		params.FilterDescendantsInstances = { run.world.geometry }
		run.rayParams = params
	end
	return run.rayParams
end

-- Where a Doorkeeper's door stops the way from one point to another. Only
-- its face does: from behind, the door is no use to anyone.
local function doorHit(foe, from: Vector3, delta: Vector3)
	local door = foe.bigDoor
	local face = foe.facing
	local plane = foe.position + face * door.ahead
	local was = (from - plane):Dot(face)
	local toward = -delta:Dot(face)
	if was <= 0 or toward < was then
		return nil
	end
	local at = from + delta * (was / toward)
	local across = (at - plane):Dot(face:Cross(Vector3.yAxis))
	if math.abs(across) > door.w / 2 or at.Y > plane.Y + door.h + 0.4 or at.Y < plane.Y - 1 then
		return nil
	end
	return { Position = at + face * 0.35, Normal = face, Distance = (at - from).Magnitude, door = foe }
end

-- Whether a foe's own door keeps a spell off it on the way from a to b: a
-- wide one would reach round the wood otherwise.
function Spells.doored(foe, a: Vector3, b: Vector3): boolean
	local door = foe.bigDoor
	if not door or door.downUntil then
		return false
	end
	local plane = foe.position + foe.facing * door.ahead
	if (a - plane):Dot(foe.facing) <= 0 or a.Y > plane.Y + door.h + 1 then
		return false
	end
	return (b - plane):Dot(foe.facing) >= 0 or doorHit(foe, a, b - a) ~= nil
end

-- The first wall between two points, or the first raised door: those stop
-- what climbers cast. `open` is for what goes through doors: a foe's own
-- shots, and its eyes.
function Spells.wallHit(run, from: Vector3, to: Vector3, open: boolean?): any
	local delta = to - from
	if delta.Magnitude < 1e-4 then
		return nil
	end
	local wall: any = Workspace:Raycast(from, delta, geometryParams(run))
	if open or not run.shields then
		return wall
	end
	for i = #run.shields, 1, -1 do
		local foe = run.shields[i]
		if not foe.alive then
			table.remove(run.shields, i)
		elseif not foe.bigDoor.downUntil then
			local hit = doorHit(foe, from, delta)
			if hit and (not wall or hit.Distance < wall.Distance) then
				wall = hit
			end
		end
	end
	return wall
end

-- Where along a segment a sphere at `center` (radius r, a standing body of
-- `height`) is touched first: the fraction 0..1, or nil.
local function touch(a: Vector3, b: Vector3, center: Vector3, r: number, bottom: number, top: number): number?
	local ab = b - a
	local len2 = ab:Dot(ab)
	local t = if len2 > 0 then math.clamp((center - a):Dot(ab) / len2, 0, 1) else 0
	local q = a + ab * t
	local dx, dz = q.X - center.X, q.Z - center.Z
	if dx * dx + dz * dz > r * r then
		return nil
	end
	if q.Y < bottom - r * 0.5 or q.Y > top + r * 0.5 then
		return nil
	end
	return t
end

Spells.touch = touch

-- The lowest a spell can pass and still strike a foe. Foes in the air can
-- be struck from the floor up: many books cast level with the ground, and
-- every book has to be able to bring down a moth.
function Spells.low(foe): number
	return foe.position.Y
end

-- And the highest. A book that casts level from the hand has to be able to
-- reach what crawls, so nothing counts as lower than that; and one cast from
-- a ledge what stands below it.
function Spells.top(foe): number
	return foe.position.Y + math.max(foe.lift + foe.height, 4.6) + foe.below
end

Spells.flat = flat

function Spells.makeNoise(run, at: Vector3, loudness: number)
	run.noise = { position = at, at = os.clock(), loudness = loudness }
end

function Spells.fx(run, entry)
	table.insert(run.fxQueue, entry)
end

-- Bends an aim a few degrees onto a visible foe (touch and gamepad only).
local function assist(run, origin: Vector3, dir: Vector3): Vector3
	local best, bestDot = nil, math.cos(math.rad(Config.AIM_ASSIST_DEGREES))
	local function consider(foes)
		for _, foe in foes do
			if foe.alive and foe.targetable then
				local to = run.Foes.center(foe) - origin
				if to.Magnitude < 120 then
					local d = to.Unit:Dot(dir)
					if d > bestDot then
						best, bestDot = to.Unit, d
					end
				end
			end
		end
	end
	consider(run.foes)
	if not run.activeRoom then
		for _, foes in run.calm do
			consider(foes) -- what has not noticed anyone yet
		end
	end
	return if best then dir:Lerp(best, 0.75).Unit else dir
end

local function newShot(
	run,
	owner,
	friendly: boolean,
	pos: Vector3,
	dir: Vector3,
	speed: number,
	life: number,
	radius: number,
	damage: number,
	stats,
	elements,
	color: Color3
)
	run.nextShotId += 1
	local shot = {
		id = run.nextShotId,
		owner = owner,
		friendly = friendly,
		pos = pos,
		dir = dir.Unit,
		speed = speed,
		age = 0,
		life = life,
		radius = radius,
		damage = damage,
		stats = stats,
		elements = elements,
		pierce = if stats then math.floor(stats.pierce or 0) else 0,
		bounce = if stats then math.floor(stats.bounce or 0) else 0,
		homing = if stats then stats.homing or 0 else 0,
		returning = stats ~= nil and (stats.returning or 0) > 0,
		accel = stats ~= nil and (stats.accel or 0) > 0,
		linger = stats ~= nil and (stats.linger or 0) > 0,
		grow = stats ~= nil and ((stats.grow or 0) > 0 or (stats.swell or 0) > 0),
		fork = stats ~= nil and (stats.fork or 0) > 0,
		baseSpeed = speed,
		baseRadius = radius,
		hit = {},
		color = color,
		alive = true,
	}
	table.insert(run.shots, shot)
	return shot
end

Spells.newShot = newShot

local function broadcastShots(kind: string, shots, extra)
	if #shots == 0 then
		return
	end
	local list = table.create(#shots)
	for _, shot in shots do
		table.insert(list, { shot.id, shot.pos, shot.dir })
	end
	local first = shots[1]
	local message = {
		k = kind,
		o = if first.owner then first.owner.player.UserId else 0,
		c = first.color,
		sp = first.speed,
		l = first.life,
		r = first.radius,
		h = first.homing,
		b = first.bounce,
		rt = first.returning,
		ac = first.accel or nil,
		lg = first.linger or nil,
		gr = first.grow or nil,
		shots = list,
	}
	if extra then
		for k, v in extra do
			message[k] = v
		end
	end
	spellEvent:FireAllClients(message)
end

Spells.broadcast = broadcastShots

-- Damage a climber's spell deals before the foe's own modifiers.
local function spellDamage(climber, book, stats): number
	local damage = book.damage * stats.damage * (stats.power or 1) * Party.kindleDamage(climber)
	if (stats.kindled or 0) > 0 then
		damage *= 1 + 0.12 * Party.kindleLevel(climber) * stats.kindled
	end
	if climber.hp <= climber.stats.max_hp / 2 and (stats.low_hp or 0) > 0 then
		damage *= 1 + stats.low_hp
	end
	-- Moon Shard's weave strikes harder; the grail's hunger and the magpie's
	-- shine come and go.
	return damage * (climber.powerDamage or 1) * Bends.passing(climber.stats, climber.coins, climber.hp)
end

Spells.damageOf = spellDamage

-- What one plain spell of a climber's book deals right now. A living book
-- may throw nine small ones, so what follows from a cast (falling stars,
-- shards) goes by what one bolt of its pace would deal.
function Spells.baseDamage(climber): number
	local book = climber.book
	if not book then
		return 10 * climber.stats.damage
	end
	if book.lines then
		local bolt = math.clamp(Forge.BUDGET * 0.6 * book.cooldown, 7, 22) * (1 + (book.boost or 0) / 100)
		return spellDamage(climber, { damage = bolt }, Stats.forSpell(climber.stats, book.effects))
	end
	return spellDamage(climber, book, Stats.forSpell(climber.stats, book.effects))
end

-- The directions of one volley.
local function volley(book, stats, climber, dir: Vector3): { { dir: Vector3, offset: Vector3 } }
	local out = {}
	local count = book.count + math.floor(stats.shots or 0)
	if book.radial then
		for i = 0, count - 1 do
			table.insert(out, { dir = yaw(flat(dir), climber.spiral + i * math.pi * 2 / count), offset = Vector3.zero })
		end
		climber.spiral += book.spin * book.cooldown
	elseif book.twin > 0 then
		local side = flat(dir):Cross(Vector3.yAxis)
		local width = book.twin * S
		table.insert(out, { dir = dir, offset = side * width })
		table.insert(out, { dir = dir, offset = -side * width })
		for i = 3, count do
			local angle = (if i % 2 == 0 then 1 else -1) * 0.12 * math.floor((i - 1) / 2)
			table.insert(out, { dir = yaw(dir, angle), offset = Vector3.zero })
		end
	else
		local spread = math.max(book.spread, if count > 1 then 0.12 * (count - 1) else 0)
		for i = 0, count - 1 do
			local t = if count > 1 then i / (count - 1) - 0.5 else 0
			table.insert(out, { dir = yaw(dir, t * spread), offset = Vector3.zero })
		end
	end
	if (stats.backshot or 0) > 0 then
		table.insert(out, { dir = yaw(dir, math.pi), offset = Vector3.zero, rear = true })
	end
	if (stats.side_shot or 0) > 0 then
		table.insert(out, { dir = yaw(dir, math.pi / 2), offset = Vector3.zero, rear = true })
		table.insert(out, { dir = yaw(dir, -math.pi / 2), offset = Vector3.zero, rear = true })
	end
	return out
end

-- One volley of a climber's book. opts: scale (damage), size (added),
-- tint (lighter colour, for echoes and phantoms).
function Spells.fireProjectiles(run, climber, origin: Vector3, dir: Vector3, opts)
	local book = climber.book
	local stats = Stats.forSpell(climber.stats, book.effects)
	if opts and opts.size and opts.size > 0 then
		stats.size = math.clamp(stats.size + opts.size, 0.5, 3.5)
	end
	-- Last Stand: below half health spells pierce.
	if climber.pairings.last_stand and climber.hp <= climber.stats.max_hp / 2 then
		stats.pierce = (stats.pierce or 0) + 1
	end
	-- Candlemaker and Molten: spells leave wax where they fly.
	if climber.pairings.candlemaker or (book.element == "wax" and (climber.resonance or 0) > 0) or (stats.wax_trail or 0) > 0 then
		stats.candle = 1
	end
	local speed = book.speed * S * stats.shot_speed
	local life = Config.SHOT_LIFETIME * stats.range * (if book.pattern == "lob" then 1.6 else 1)
	local radius = FRIENDLY_RADIUS * stats.size
	local damage = spellDamage(climber, book, stats) * (if opts and opts.scale then opts.scale else 1)
	local color = book.color
	if opts and opts.tint then
		color = color:Lerp(Color3.new(1, 1, 1), opts.tint)
	end
	local weave = if (stats.wave or 0) > 0 then 1 else nil
	local shots, rear = {}, {}
	for _, v in volley(book, stats, climber, dir) do
		if #run.shots >= Config.MAX_FRIENDLY_SHOTS then
			break
		end
		local shot = newShot(run, climber, true, origin + v.offset, v.dir, speed, life, radius, damage, stats, climber.elements, color)
		shot.weave = weave
		shot.baseDir = shot.dir
		shot.trail = book.trail
		-- Crossfire: spells cast behind and beside you curve to foes and pierce one.
		if v.rear and climber.pairings.crossfire then
			shot.homing = math.max(shot.homing, 2)
			shot.pierce += 1
			table.insert(rear, shot)
		else
			table.insert(shots, shot)
		end
	end
	broadcastShots("p", shots, { f = book.form, wv = weave, e = book.element })
	broadcastShots("p", rear, { f = book.form, wv = weave })
end

-- A ring of sparks from a point (Snowglobe, Bramble Ward).
function Spells.nova(run, climber, at: Vector3, count: number, damage: number, extra)
	local stats = Stats.forSpell(climber.stats, extra or {})
	for _, k in { "split", "chain", "explosion", "pierce", "bounce", "returning", "homing" } do
		stats[k] = 0
	end
	local list = {}
	local start = run.rng:float(0, math.pi * 2)
	local color = if (stats.chill or 0) > 0 then Color3.fromHex("cfefff") else Color3.fromHex("b0d080")
	for i = 0, count - 1 do
		local d = yaw(Vector3.new(0, 0, -1), start + i * math.pi * 2 / count)
		table.insert(list, newShot(run, climber, true, at + d * 2, d, 12 * S, 0.45, FRIENDLY_RADIUS * 0.8, damage, stats, {}, color))
	end
	broadcastShots("p", list, { f = "shard" })
end

-- A small seeking spell (Constellation's lights).
function Spells.mote(run, climber, at: Vector3, dir: Vector3, damage: number)
	local stats = Stats.forSpell(climber.stats, {})
	for _, k in { "split", "chain", "explosion", "pierce", "bounce", "returning" } do
		stats[k] = 0
	end
	stats.homing = 3
	local shot =
		newShot(run, climber, true, at, dir, 13 * S, 0.8, FRIENDLY_RADIUS * 0.6, damage, stats, climber.elements, Color3.fromHex("fff3c4"))
	shot.child = true
	broadcastShots("p", { shot }, { f = "mote" })
end

-- Caught sparks fly out with the next cast as seeking embers.
local function releaseSparks(run, climber, origin: Vector3, dir: Vector3)
	if climber.sparks <= 0 then
		return
	end
	local stats = Stats.forSpell(climber.stats, { homing = 4 })
	local shots = {}
	for i = 1, climber.sparks do
		local angle = (i - (climber.sparks + 1) / 2) * 0.35
		table.insert(
			shots,
			newShot(
				run,
				climber,
				true,
				origin,
				yaw(dir, angle),
				14 * S,
				1.6,
				0.8,
				6 * climber.stats.damage,
				stats,
				climber.elements,
				Color3.fromHex("fff3c4")
			)
		)
	end
	climber.sparks = 0
	Party.publish(climber)
	broadcastShots("p", shots, { f = "comet" })
end

-- `letGo`: the hand has opened, and what a Charged Wick gathered leaves it.
function Spells.cast(run, climber, aim: Vector3, assisted: boolean, letGo: boolean?)
	local now = os.clock()
	local book = climber.book
	if not book or climber.downed or run.phase ~= "play" then
		return
	end
	local gathers = (climber.stats.charged_wick or 0) > 0
	if letGo then
		if not gathers or (climber.charge or 0) <= 0 then
			return
		end
	elseif now + 0.05 < climber.nextCastAt then
		return
	end
	local root = Party.root(climber)
	if not root then
		return
	end
	if typeof(aim) ~= "Vector3" or aim.Magnitude < 0.5 or aim.Magnitude ~= aim.Magnitude then
		return
	end
	local dir = aim.Unit
	dir = Vector3.new(dir.X, math.clamp(dir.Y, -0.4, 0.4), dir.Z).Unit
	climber.nextCastAt = now + Party.cooldown(climber)
	climber.aim = dir
	local gathered = 1
	if gathers then
		if not letGo then
			run.Greats.gather(run, climber, dir, assisted, now)
			return
		end
		gathered = run.Greats.letGo(climber)
	end
	climber.casts += 1
	run.Memory.casts(climber)
	local origin = root.Position + Vector3.new(0, 1.4, 0) + flat(dir) * 2
	-- A Blindfold leans toward nobody.
	if assisted and (climber.stats.blind or 0) <= 0 then
		dir = assist(run, origin, dir)
	end
	-- A Waxwright casts from the golem's hands.
	origin, dir = run.Called.castFrom(run, climber, origin, dir)
	Spells.makeNoise(run, origin, 1)
	releaseSparks(run, climber, origin, dir)
	local opts = run.Powers.castOptions(run, climber, gathered)
	book = opts.book or book
	if run.Keepsakes.breathes(run, climber, origin, dir, opts.scale) then
		run.Powers.afterCast(run, climber, origin, dir, opts)
		return
	end
	if book.lines then
		Spells.weaving.cast(run, climber, origin, dir, opts, now)
		run.Powers.afterCast(run, climber, origin, dir, opts)
		return
	end
	Spells.release(run, climber, origin, dir, opts)
	if book.kind ~= "ray" then
		for b = 2, book.burst do
			task.delay(book.burstGap * (b - 1), function()
				local r = Party.root(climber)
				if r and not climber.downed and run.phase == "play" then
					local o, way = run.Called.again(run, climber, r.Position + Vector3.new(0, 1.4, 0), dir)
					Spells.fireProjectiles(run, climber, o, way, opts)
				end
			end)
		end
	end
	run.Powers.afterCast(run, climber, origin, dir, opts)
end

-- One cast's spells from a point: rays or a volley, whichever the book is.
function Spells.release(run, climber, origin: Vector3, dir: Vector3, opts)
	local book = opts and opts.book or climber.book
	if book.lines then
		Spells.weaving.release(run, climber, origin, dir, opts)
		return
	end
	if book.kind == "lightning" or book.kind == "eruption" then
		local stats = Stats.forSpell(climber.stats, book.effects)
		local damage = spellDamage(climber, book, stats) * (if opts and opts.scale then opts.scale else 1)
		local color = book.color
		if opts and opts.tint then
			color = color:Lerp(Color3.new(1, 1, 1), opts.tint)
		end
		local count = book.count + math.floor(stats.shots or 0)
		for i = 0, count - 1 do
			local t = if count > 1 then i / (count - 1) - 0.5 else 0
			local d = yaw(dir, t * 0.35 * (count - 1))
			if book.kind == "lightning" then
				Spells.lightning(run, climber, origin, d, damage, stats, color)
			else
				Spells.eruption(run, climber, origin, d, damage, stats, color)
			end
		end
		return
	end
	if book.kind == "ray" then
		local stats = Stats.forSpell(climber.stats, book.effects)
		local damage = spellDamage(climber, book, stats) * (if opts and opts.scale then opts.scale else 1)
		local count = book.count + math.floor(stats.shots or 0)
		local dirs = {}
		for i = 0, count - 1 do
			local t = if count > 1 then i / (count - 1) - 0.5 else 0
			table.insert(dirs, yaw(dir, t * 0.12 * (count - 1)))
		end
		if (stats.backshot or 0) > 0 then
			table.insert(dirs, yaw(dir, math.pi))
		end
		if (stats.side_shot or 0) > 0 then
			table.insert(dirs, yaw(dir, math.pi / 2))
			table.insert(dirs, yaw(dir, -math.pi / 2))
		end
		local color = book.color
		if opts and opts.tint then
			color = color:Lerp(Color3.new(1, 1, 1), opts.tint)
		end
		for _, d in dirs do
			Spells.ray(run, climber, origin, d, damage, stats, color)
		end
		return
	end
	Spells.fireProjectiles(run, climber, origin, dir, opts)
end

-- Lightning: strikes the nearest foe ahead at once.
function Spells.lightning(run, climber, origin: Vector3, dir: Vector3, damage: number, stats, color: Color3)
	local reach = 13 * S * stats.range
	local best, bestScore = nil, math.huge
	for _, foe in run.foes do
		if foe.alive and foe.targetable and (not foe.inert or foe.mark) then
			local to = run.Foes.center(foe) - origin
			local d = to.Magnitude
			if d < reach and d > 0.1 then
				local ahead = to.Unit:Dot(dir)
				if ahead > math.cos(math.rad(40)) and not Spells.wallHit(run, origin, run.Foes.center(foe)) then
					local score = d * (2 - ahead)
					if score < bestScore then
						best, bestScore = foe, score
					end
				end
			end
		end
	end
	Spells.makeNoise(run, origin, 1.2)
	local segs
	if best then
		local at = run.Foes.center(best)
		segs = { { origin, at } }
		Spells.strike(run, climber, best, damage, stats, climber.elements, (at - origin).Unit, at, "lightning", color)
		if run.residue then
			run.residue:shock(best.position, damage * 0.6, { [best.id] = true }, climber)
		end
	else
		-- Nothing ahead: the bolt cracks into the floor where you aim.
		local stop = origin + dir * reach * 0.5
		local wall = Spells.wallHit(run, origin, stop)
		if wall then
			stop = wall.Position
		end
		segs = { { origin, stop } }
	end
	spellEvent:FireAllClients({
		k = "ray",
		o = climber.player.UserId,
		c = color,
		w = 0.35 * stats.size,
		segs = segs,
		z = true,
		e = climber.book.element,
	})
end

-- The floor bursts at a spot: everything standing there is struck. `kind`
-- is how it looks: "rise" from below or "land" from above.
function Spells.rise(run, climber, at: Vector3, radius: number, damage: number, stats, color: Color3, kind: string, ctx: any?)
	if not run.alive or run.phase ~= "play" then
		return
	end
	local book = if ctx then ctx.book else climber.book
	local elements = if ctx then ctx.elements else climber.elements
	Spells.fx(run, { t = kind, p = at, r = radius, c = color, e = book and book.element, u = climber.player.UserId })
	Spells.makeNoise(run, at, 1.5)
	for _, foe in table.clone(run.foes) do
		if foe.alive and foe.targetable then
			if Vector3.new(foe.position.X - at.X, 0, foe.position.Z - at.Z).Magnitude < radius + foe.radius then
				local center = run.Foes.center(foe)
				Spells.strike(run, climber, foe, damage, stats, elements, Vector3.yAxis, center, "eruption", color)
			end
		end
	end
	if run.residue then
		run.lastIgniter = climber
		run.residue:react(at, radius, stats)
		local trail = book and (book.trail or ({ wax = "wax", tide = "water" })[book.element])
		if trail == "ice" and book.lines then
			run.residue:freeze(at, radius * 0.7)
		elseif trail then
			run.residue:add(trail, at, radius * 0.7)
		end
	end
	if book and book.lines then
		-- Living eruptions meet the room as spells do.
		Spells.touchWorld(run, climber, at + Vector3.new(0, 0.5, 0), at + Vector3.new(0, 10, 0))
	end
end

-- An eruption: the floor bursts where you aim (beneath the nearest foe,
-- seeking), and again a moment later, lingering.
function Spells.eruption(run, climber, origin: Vector3, dir: Vector3, damage: number, stats, color: Color3)
	local reach = 10 * S * stats.range
	local flatDir = flat(dir)
	local stop = origin + flatDir * reach
	local wall = Spells.wallHit(run, origin, stop)
	local at = if wall then wall.Position - flatDir * 2 else stop
	-- Aim lower: an eruption rises where the aim meets the floor.
	if dir.Y < -0.05 then
		local down = (origin.Y - run.world.origin.Y) / -dir.Y
		if down < (at - origin).Magnitude then
			at = origin + dir * down
		end
	end
	if (stats.homing or 0) > 0 then
		local target = Spells.nearestFoe(run, at, 6 * S, {})
		if target then
			at = target.position
		end
	end
	at = run.Foes.groundOf(run, at)
	local radius = 1.4 * S * math.sqrt(stats.size or 1) * (if (stats.grow or 0) > 0 then 1.35 else 1)
	local function rise()
		Spells.rise(run, climber, at, radius, damage, stats, color, "rise")
	end
	Spells.fx(run, { t = "warn", p = at, r = radius, d = 0.3, c = color, s = "conjure" })
	task.delay(0.3, rise)
	if (stats.linger or 0) > 0 then
		task.delay(0.95, rise)
	end
end

-- A ray: instant, stops at walls, pierces, glances off walls with ricochet.
function Spells.ray(run, climber, origin: Vector3, dir: Vector3, damage: number, stats, color: Color3)
	local reach = Config.RAY_REACH * stats.range
	local pierce = math.floor(stats.pierce or 0)
	local bounces = math.floor(stats.bounce or 0)
	local segments = {}
	local hitIds = {}
	local p = origin
	local d = dir
	local safety = 0
	while reach > 1 and safety < 8 do
		safety += 1
		local target = p + d * reach
		local wall = Spells.wallHit(run, p, target)
		local stop = if wall then wall.Position else target
		local hits = {}
		for _, foe in run.foes do
			if foe.alive and foe.targetable and not hitIds[foe.id] and not Spells.doored(foe, p, stop) then
				local t = touch(p, stop, run.Foes.center(foe), foe.radius + 0.9 * stats.size, Spells.low(foe), Spells.top(foe))
				if t then
					table.insert(hits, { t = t, foe = foe })
				end
			end
		end
		table.sort(hits, function(a, b)
			return a.t < b.t
		end)
		local ended = false
		for _, h in hits do
			hitIds[h.foe.id] = true
			local at = p:Lerp(stop, h.t)
			Spells.strike(run, climber, h.foe, damage, stats, climber.elements, d, at, "ray", color)
			if pierce > 0 then
				pierce -= 1
			else
				stop = at
				ended = true
				break
			end
		end
		Spells.touchWorld(run, climber, p, stop)
		Spells.rayThroughGlass(run, climber, p, stop, damage, climber.elements, color)
		table.insert(segments, { p, stop })
		reach -= (stop - p).Magnitude
		if ended or not wall or bounces <= 0 then
			if wall and not ended and (stats.explosion or 0) > 0 then
				Spells.blast(run, climber, stop, math.min(3.5, stats.explosion) * S, damage * 0.5, nil)
			end
			break
		end
		bounces -= 1
		local n = wall.Normal
		d = (d - 2 * d:Dot(n) * n)
		d = Vector3.new(d.X, d.Y * 0.5, d.Z).Unit
		p = wall.Position + n * 0.3
	end
	Spells.makeNoise(run, origin, 1.2)
	spellEvent:FireAllClients({
		k = "ray",
		o = climber.player.UserId,
		c = color,
		w = 0.5 * stats.size,
		segs = segments,
		e = climber.book.element,
	})
end

-- Dead lanterns relit and crates broken along a spell's path.
function Spells.touchWorld(run, climber, a: Vector3, b: Vector3)
	run.Life.touched(run, climber, a, b)
	local room = run.world.rooms[run.activeRoom or ""] or run.world.rooms[WorldBuilder.roomAt(run.world, a) or ""]
	if not room then
		return
	end
	for _, lantern in room.lanterns do
		local at = lantern.position + Vector3.new(0, 8.2, 0)
		-- Its whole post counts: a book that casts level lights it too.
		if (not lantern.burning or lantern.glow) and touch(a, b, at, 2.6, lantern.position.Y, at.Y + 1) then
			if lantern.burning then
				Above.feed(run, lantern)
			else
				run.Director.relight(run, room, lantern, climber)
			end
		end
	end
	for _, prop in room.props do
		if prop.hp <= 0 then
			continue
		end
		local met = if prop.rect
			then WorldBuilder.meetsProp(run.world, prop, a, b, 0.6)
			else touch(a, b, prop.position, prop.radius, prop.position.Y - 2, prop.position.Y + 2) ~= nil
		if met then
			run.Loot.hitProp(run, prop, climber)
		end
	end
end

-- An area burst from a climber's spell.
function Spells.blast(run, climber, at: Vector3, radius: number, damage: number, excluded)
	Spells.fx(run, { t = "ring", p = at, r = radius, c = Color3.fromHex("edbd7b") })
	Spells.makeNoise(run, at, 2.5)
	if run.residue and climber then
		run.lastIgniter = climber
		run.residue:ignite(at, radius * 0.6, true)
	end
	for _, foe in table.clone(run.foes) do
		if foe ~= excluded and foe.alive and foe.targetable then
			local c = run.Foes.center(foe)
			if (c - at).Magnitude < radius + foe.radius then
				run.Foes.damage(run, foe, damage, { owner = climber, cause = "blast", dir = (c - at).Unit })
			end
		end
	end
end

local function nearestFoe(run, from: Vector3, range: number, skip)
	local best, bestDist = nil, range
	for _, foe in run.foes do
		if foe.alive and foe.targetable and not skip[foe.id] then
			local dist = (run.Foes.center(foe) - from).Magnitude
			if dist < bestDist then
				best, bestDist = foe, dist
			end
		end
	end
	return best
end
Spells.nearestFoe = nearestFoe

-- What an element puts on a spell that carries it on (shards, beams).
local ELEMENT_STATUS = { ember = { burn = 1 }, frost = { chill = 1 }, venom = { poison = 1 } }

local function shardStats(climber, element: string?, homing: number)
	local stats = Stats.forSpell(climber.stats, ELEMENT_STATUS[element or ""] or {})
	for _, k in { "split", "chain", "explosion", "pierce", "bounce", "returning", "backshot", "side_shot" } do
		stats[k] = 0
	end
	stats.homing = homing
	-- What a shard sets off throws no more shards: two that each throw two
	-- would never end (Kaleidoscope, Splinters).
	stats.shard = 1
	return stats
end

-- Shards burst outward from a foe, carrying an element on.
local function shards(run, foe, climber, count: number, element: string?, damage: number, step: number, homing: number, color: Color3)
	local stats = shardStats(climber, element, homing)
	local elements = if element then { element } else {}
	local start = run.rng:float(0, math.pi * 2)
	local center = run.Foes.center(foe)
	local list = {}
	for i = 0, count - 1 do
		local d = yaw(Vector3.new(0, 0, -1), start + i * step)
		local shot = newShot(
			run,
			climber,
			true,
			center + d * (foe.radius + 1),
			d,
			13 * S,
			0.8,
			FRIENDLY_RADIUS * 0.8,
			damage,
			stats,
			elements,
			color
		)
		shot.hit[foe.id] = true
		shot.child = true
		table.insert(list, shot)
	end
	broadcastShots("p", list, { f = "shard" })
end

Spells.shards = shards

-- Foes within `metres` of a foe (and the foe itself, if asked).
local function nearby(run, foe, metres: number, includeSelf: boolean?)
	local out = {}
	for _, other in run.foes do
		if other.alive and other.targetable and (other ~= foe or includeSelf) then
			if
				Vector3.new(other.position.X - foe.position.X, 0, other.position.Z - foe.position.Z).Magnitude
				<= metres * S + other.radius
			then
				table.insert(out, other)
			end
		end
	end
	return out
end

-- Two elements meeting on a foe (scripts/enemy.gd react()). `blow` is the
-- strike that set it off, with a floor-scaled minimum.
function Spells.react(run, foe, reaction, climber, holder, arriving: string?, strikeDamage: number?, again: boolean?)
	local now = os.clock()
	local Foes = run.Foes
	foe.reactionWait = now + (if foe.boss then Config.BOSS_REACTION_COOLDOWN else Config.REACTION_COOLDOWN)
	local blow = math.max(strikeDamage or 10 * climber.stats.damage, 6 + 3 * run.depth) * run.rules.reaction
	local at = Foes.center(foe)
	local cross = holder ~= nil and holder ~= climber
	table.insert(run.hitQueue, { p = at + Vector3.new(0, 3, 0), r = reaction.name .. (if cross then "!" else ""), c = reaction.color })
	Spells.fx(run, { t = "ring", p = foe.position, r = 1.5 * S, c = reaction.color })
	Spells.fx(run, { t = "burst", p = at, c = reaction.color, n = 12 })
	climber.summary.reactions += 1
	-- The recap's longest chain: reactions each within 2.5 seconds of the last.
	climber.chainCount = if now - (climber.chainAt or 0) <= 2.5 then (climber.chainCount or 0) + 1 else 1
	climber.chainAt = now
	climber.summary.bestChain = math.max(climber.summary.bestChain or 0, climber.chainCount)
	climber.summary.reactionsSeen = climber.summary.reactionsSeen or {}
	climber.summary.reactionsSeen[reaction.id] = true
	if cross then
		climber.summary.crossReactions += 1
		holder.summary.crossReactions += 1
	end
	if foe.spec.onReaction then
		foe.spec.onReaction(run, foe, climber, cross)
	end
	local function hit(target, amount: number)
		Foes.damage(run, target, amount, { owner = climber, cause = "reaction", dir = (Foes.center(target) - at).Unit })
	end
	local id = reaction.id
	if id == "shatter" then
		for _, other in nearby(run, foe, 2) do
			hit(other, blow)
		end
		hit(foe, blow * 3)
	elseif id == "steam" then
		if run.residue then
			run.residue:addCloud(foe.position, 1.8 * S, "steam", true)
		end
		for _, other in nearby(run, foe, 2.6, true) do
			other.chillUntil = math.max(other.chillUntil, now + 2)
			other.chillPower = math.max(other.chillPower, 2.2)
			hit(other, blow * 1.5)
		end
	elseif id == "blight" then
		for _, other in nearby(run, foe, 3.2, true) do
			Foes.applyStatus(run, other, { burn = 1.4, poison = 1.2 }, climber)
			hit(other, blow * 1.2)
			if other ~= foe then
				Spells.fx(run, { t = "beam", a = at, b = Foes.center(other), c = reaction.color })
			end
		end
	elseif id == "overload" then
		Spells.blast(run, climber, at, 2.8 * S, blow * 2.4, nil)
	elseif id == "wildfire" then
		Foes.applyStatus(run, foe, { burn = 2, burnTime = 6 }, climber)
		foe.burnPower = math.max(foe.burnPower * 2, 4 * climber.stats.damage * 1.8)
		if run.residue then
			run.residue:add("wax", foe.position, 1.3 * S)
			run.lastIgniter = climber
			run.residue:ignite(foe.position, 1.3 * S, true)
		end
		hit(foe, blow)
	elseif id == "freeze" then
		Spells.freeze(run, foe, 2.6)
	elseif id == "brittle" then
		foe.brittleUntil = now + 5
		hit(foe, blow * 0.5)
	elseif id == "set" then
		if foe.boss then
			foe.chillUntil = math.max(foe.chillUntil, now + 2.2)
			foe.chillPower = math.max(foe.chillPower, 2)
		else
			foe.heldUntil = now + 2.2
		end
	elseif id == "surge" then
		local struck = 0
		for _, other in table.clone(run.foes) do
			if other ~= foe and other.alive and other.targetable then
				local soaked = (other.marks.tide or 0) > now or (run.residue and run.residue:kindAt(other.position) == "water")
				if soaked then
					struck += 1
					Spells.fx(run, { t = "beam", a = at, b = Foes.center(other), c = Color3.fromHex("c4c2ff") })
					hit(other, blow * 1.8)
				end
			end
		end
		hit(foe, blow * (1.8 + 0.2 * struck))
	elseif id == "flare" then
		foe.flareUntil = now + 5
		hit(foe, blow * 0.6)
	elseif id == "refract" then
		shards(run, foe, climber, 4, arriving, blow * 0.7, 0.55, 0, reaction.color)
	elseif id == "prism" then
		shards(run, foe, climber, 6, "radiance", blow * 0.8, math.pi * 2 / 6, 4, reaction.color)
	end
	if (climber.stats.northern or 0) > 0 and (id == "surge" or id == "overload") then
		Spells.freeze(run, foe, 1.2)
	end
	-- Alchemist's Spoon: every third happens twice.
	if (climber.stats.alchemists_spoon or 0) > 0 and not again then
		climber.stirred = (climber.stirred or 0) + 1
		if climber.stirred % 3 == 0 then
			task.delay(0.3, function()
				if run.alive and run.phase == "play" and climber.player.Parent then
					Spells.react(run, foe, reaction, climber, holder, arriving, strikeDamage, true)
				end
			end)
		end
	end
end

-- Frozen solid: no movement or attacks, more damage taken. Bosses thaw fast.
function Spells.freeze(run, foe, seconds: number)
	if not foe.alive then
		return
	end
	local length = seconds * (if foe.boss then 0.3 else 1)
	foe.frozenUntil = math.max(foe.frozenUntil, os.clock() + length)
	foe.windup = 0
	foe.onWindup = nil
	foe.chargeTime = 0
	Spells.fx(run, { t = "ring", p = foe.position, r = foe.radius * 1.6, c = Color3.fromHex("bff0ff") })
end

-- A shove on a climber's character. Characters move on their own client,
-- so the client applies it.
-- `up`, when given, is how fast it goes up, whatever it did before.
function Spells.push(run, climber, velocity: Vector3, up: number?)
	Spells.fx(run, { t = "push", u = climber.player.UserId, v = velocity, y = up })
end

-- One spell hit on a foe, with everything that answers a hit.
function Spells.strike(
	run,
	climber,
	foe,
	base: number,
	stats,
	elements,
	dir: Vector3,
	at: Vector3,
	cause: string,
	color: Color3,
	isChild: boolean?
)
	local scale, forcedCrit, critBonus = run.Powers.beforeHit(run, climber, foe, stats)
	-- A book of many small hits counts each for less where hits are counted.
	climber.hitWeight = stats.weight or 1
	local damage = base * scale
	-- The Copper Kettle's boil: harder hits, and every hit soaks.
	if (climber.kettleUntil or 0) > os.clock() then
		damage *= 1.35
		if not table.find(elements, "tide") then
			elements = table.clone(elements)
			table.insert(elements, "tide")
		end
	end
	-- Sea Glass: every hit soaks.
	if (stats.soak or 0) > 0 and not table.find(elements, "tide") then
		elements = table.clone(elements)
		table.insert(elements, "tide")
	end
	elements = run.Keepsakes.stained(run, climber, elements, at)
	-- Hollow Crown: a coin for every hit, and tails is nothing at all.
	if (stats.hollow or 0) > 0 then
		if run.rng:next() < 0.5 then
			local top = run.Foes.center(foe) + Vector3.new(0, foe.height / 2, 0)
			table.insert(run.hitQueue, { p = top, d = 0, c = Color3.fromHex("8f8578"), g = true })
			return
		end
		forcedCrit = true
	end
	local crit = false
	if forcedCrit or run.rng:next() < (stats.crit or 0) + critBonus then
		damage *= stats.crit_damage or 2
		crit = true
	end
	if (stats.execute or 0) > 0 and foe.hp < foe.maxHp * 0.5 then
		damage *= 1 + stats.execute
	end
	-- Icicle: piercing spells shatter chilled foes as they pass through.
	if climber.pairings.icicle and (stats.pierce or 0) > 0 and foe.chillUntil > os.clock() and not foe.boss then
		damage *= 1.6
	end
	-- Statuses and reactions land before the blow, so a reaction's burst can kill.
	run.Foes.applyStatus(run, foe, stats, climber)
	if os.clock() >= (foe.reactionWait or 0) then
		local reaction, used, arriving = Reactions.find(foe.marks, os.clock(), elements)
		if reaction and used then
			local holder = foe.markOwners[used]
			foe.marks[used] = nil
			Spells.react(run, foe, reaction, climber, holder, arriving, damage)
		end
	end
	if foe.alive then
		for _, element in elements do
			foe.marks[element] = os.clock() + Config.REACTION_MEMORY
			foe.markOwners[element] = climber
		end
	end
	if foe.alive then
		run.Foes.damage(run, foe, damage, { owner = climber, cause = cause, crit = crit, dir = dir, knockback = stats.knockback or 1 })
	end
	if run.rng:next() < math.min(0.25, stats.lifesteal or 0) * (stats.weight or 1) then
		Party.heal(climber, 1)
	end
	if (stats.burn or 0) > 0 then
		run.lastIgniter = climber
	end
	run.Powers.afterHit(run, climber, foe, damage, stats, at, crit, elements)
	-- Fractal Seed: shards split again (one generation further with Infinite Regress).
	if isChild then
		if (stats.splitGen or 0) > 0 and (stats.splitGen or 0) <= (stats.splitGens or 0) and cause == "shot" then
			Spells.splitShot(run, climber, foe, base, stats, elements, dir, at, color)
		end
		return
	end
	-- Lightning runs through any pool the foe stands in.
	if run.residue and ((stats.chain or 0) > 0 or table.find(elements, "storm")) then
		run.residue:shock(foe.position, damage * 0.6, { [foe.id] = true }, climber)
	end
	-- Chains leap from foe to foe.
	local chain = math.min(8, math.floor(stats.chain or 0) + (if (stats.chain or 0) > 0 then run.Powers.extraChains(climber) else 0))
	if chain > 0 then
		local skip = { [foe.id] = true }
		local from = run.Foes.center(foe)
		for _ = 1, chain do
			local target = nearestFoe(run, from, 4.5 * S * 1.4, skip)
			if not target then
				break
			end
			skip[target.id] = true
			local to = run.Foes.center(target)
			Spells.fx(run, { t = "beam", a = from, b = to, c = Color3.fromHex("c4c2ff") })
			run.Foes.applyStatus(run, target, stats, climber)
			run.Foes.damage(run, target, damage * 0.6, { owner = climber, cause = "chain" })
			-- Northern Lights: lightning freezes the foes it leaps to.
			if climber.pairings.northern_lights then
				Spells.freeze(run, target, 1.2)
			end
			from = to
		end
	end
	if (stats.explosion or 0) > 0 then
		Spells.blast(run, climber, at, math.min(3.5, stats.explosion) * S, damage * 0.5, foe)
	end
	if (stats.split or 0) > 0 and cause == "shot" then
		Spells.splitShot(run, climber, foe, base, stats, elements, dir, at, color)
	end
end

-- A spell splits into shards where it strikes. Facets adds shards; Fractal
-- Seed lets shards split again.
function Spells.splitShot(run, climber, foe, base: number, stats, elements, dir: Vector3, at: Vector3, color: Color3)
	local extra, strength = run.Powers.facets(climber)
	local child = table.clone(stats)
	child.chain = 0
	child.size = (child.size or 1) * 0.65
	local gen = (stats.splitGen or 0) + 1
	child.splitGen = gen
	if (stats.fractal or 0) > 0 then
		child.splitGens = if climber.pairings.infinite_regress then 2 else 1
		child.split = 2
		if climber.pairings.infinite_regress then
			child.pierce = math.max(child.pierce or 0, 2)
		end
	else
		child.split = 0
		child.splitGens = 0
	end
	local shots = {}
	local n = math.max(2, math.floor(stats.split)) + (if gen == 1 then extra else 0)
	for i = 1, n do
		local angle = (i - (n + 1) / 2) * 0.65 * (if n > 2 then 0.8 else 1)
		local shot = newShot(
			run,
			climber,
			true,
			at,
			yaw(dir, angle),
			14 * S * 0.85,
			0.7,
			FRIENDLY_RADIUS * child.size,
			base * 0.45 * strength,
			child,
			elements,
			color
		)
		if foe then
			shot.hit[foe.id] = true
		end
		shot.child = true
		table.insert(shots, shot)
	end
	broadcastShots("p", shots, { f = "shard" })
end

-- Foes' embers, always crimson with a dark rim.
function Spells.hostile(run, origin: Vector3, dir: Vector3, speed: number?)
	local shot = newShot(
		run,
		nil,
		false,
		origin,
		dir,
		(speed or Config.HOSTILE_SHOT_SPEED) * (run.heatShots or 1),
		4.0,
		HOSTILE_RADIUS,
		1,
		nil,
		{},
		Color3.fromHex("f29d8c")
	)
	shot.from = run.actor
	if run.Tricks.blotted(run, run.actor) then
		shot.alive = false -- it never left
		return shot
	end
	broadcastShots("h", { shot }, nil)
	return shot
end

function Spells.hostileFan(run, origin: Vector3, dir: Vector3, count: number, spread: number, speed: number?)
	if run.Tricks.blotted(run, run.actor) then
		return
	end
	local shots = {}
	for i = 0, count - 1 do
		local angle = (if count > 1 then i / (count - 1) - 0.5 else 0) * spread
		table.insert(
			shots,
			newShot(
				run,
				nil,
				false,
				origin,
				yaw(dir, angle),
				(speed or Config.HOSTILE_SHOT_SPEED) * (run.heatShots or 1),
				4.0,
				HOSTILE_RADIUS,
				1,
				nil,
				{},
				Color3.fromHex("f29d8c")
			)
		)
	end
	for _, shot in shots do
		shot.from = run.actor -- whose ember it is, for whoever it fells
	end
	broadcastShots("h", shots, nil)
end

-- Holds embers where they hang for a while.
function Spells.hold(_run, shots, seconds: number)
	local ids = {}
	for _, shot in shots do
		shot.heldUntil = os.clock() + seconds
		table.insert(ids, shot.id)
	end
	if #ids > 0 then
		spellEvent:FireAllClients({ k = "hold", ids = ids, d = seconds })
	end
end

local function endShot(run, shot)
	if shot.alive then
		shot.alive = false
		table.insert(run.endedShots, shot.id)
	end
end
Spells.endShot = endShot

-- Where a spell ends, its element meets what lies on the floor; a miss in
-- the Mosskeeper's room grows moss.
local function landed(run, shot, at: Vector3, missed: boolean)
	local ground = run.Foes.groundOf(run, at)
	if run.residue and shot.stats and at.Y - run.world.origin.Y < 9 then
		if (shot.stats.burn or 0) > 0 or (shot.stats.explosion or 0) > 0 then
			run.lastIgniter = shot.owner
		end
		run.residue:react(ground, 0.8 * S, shot.stats)
	end
	-- Starfall: every shard bursts where it lands.
	if shot.child and shot.owner and shot.owner.pairings and shot.owner.pairings.starfall then
		Spells.blast(run, shot.owner, at, 1 * S, shot.damage * 0.6, nil)
	end
	if missed and run.boss and run.boss.alive and run.boss.spec.missed then
		run.boss.spec.missed(run, run.boss, ground)
	end
end

Spells.landed = landed

-- Wax, tide and frost books leave their residue along the flight, and
-- Candlemaker drips wax.
local function leaveTrail(run, shot, dt: number)
	if not run.residue then
		return
	end
	local ground = run.Foes.groundOf(run, shot.pos)
	if shot.trail and not shot.child then
		shot.trailTick = (shot.trailTick or 0) - dt
		if shot.trailTick <= 0 then
			shot.trailTick = 0.15
			if shot.trail == "ice" then
				run.residue:freeze(ground, 0.4 * S)
			else
				run.residue:add(shot.trail, ground, 0.35 * S)
			end
		end
	end
	if shot.stats.candle then
		shot.drip = (shot.drip or 0) - dt
		if shot.drip <= 0 then
			shot.drip = 0.12
			run.residue:add("wax", ground, 0.3 * S)
		end
	end
end
Spells.leaveTrail = leaveTrail

-- A ricochet, for the pairings that answer one. Ricochet Arc: it throws
-- lightning at the nearest foe. Mirror Maze: the spell grows 30% stronger.
local function ricochet(run, shot)
	if shot.owner.pairings.mirror_maze then
		shot.damage *= 1.3
	end
	if shot.owner.pairings.ricochet_arc then
		local target = nearestFoe(run, shot.pos, 30, {})
		if target then
			Spells.fx(run, { t = "beam", a = shot.pos, b = run.Foes.center(target), c = Color3.fromHex("c4c2ff") })
			run.Foes.damage(run, target, shot.damage * 0.6, { owner = shot.owner, cause = "chain" })
		end
	end
end
Spells.ricochet = ricochet

-- The Warden's swinging lantern can be shot apart.
local function hitsLantern(run, shot, from: Vector3, to: Vector3): boolean
	if not run.boss or not run.boss.lanternShootable then
		return false
	end
	local lantern = run.boss.lanternPosition
	if touch(from, to, lantern, 2.4 + shot.radius, lantern.Y - 2, lantern.Y + 2) then
		run.Foes.hitBossLantern(run, run.boss, shot.damage)
		return true
	end
	return false
end
Spells.hitsLantern = hitsLantern

-- A spell crossing glass splits in three.
local function splitOnGlass(run, shot, at: Vector3)
	local list = {}
	for _, angle in { -0.35, 0.35 } do
		local child = newShot(
			run,
			shot.owner,
			true,
			at,
			yaw(shot.dir, angle),
			shot.speed,
			math.max(0.3, shot.life - shot.age) * 0.7,
			shot.radius * 0.8,
			shot.damage * 0.6,
			shot.stats,
			shot.elements,
			shot.color
		)
		child.child = true
		child.glassed = true
		child.hit = table.clone(shot.hit)
		table.insert(list, child)
	end
	broadcastShots("p", list, { f = "shard" })
	Spells.fx(run, { t = "burst", p = at, c = Color3.fromHex("d8f2ff"), n = 4 })
end

Spells.splitOnGlass = splitOnGlass

-- Glass on the floor or a pane that stands, on a spell's way: once for each
-- spell.
function Spells.meetsGlass(run, shot, from: Vector3, to: Vector3)
	if shot.glassed then
		return
	end
	local at, pane = Above.through(run, from, to)
	if pane then
		Above.wear(run, pane)
	elseif run.residue and run.residue:crossesGlass(from, to) then
		at = to
	end
	if at then
		shot.glassed = true
		splitOnGlass(run, shot, at)
	end
end

-- A handful of splinters flying one way.
function Spells.splinters(run, climber, at: Vector3, dir: Vector3, count: number, spread: number, damage: number, elements, color: Color3?)
	local stats = shardStats(climber, nil, 0)
	local list = {}
	for i = 0, count - 1 do
		local d = yaw(dir, (if count > 1 then i / (count - 1) - 0.5 else 0) * spread)
		local shot = newShot(
			run,
			climber,
			true,
			at,
			d,
			14 * S,
			0.7,
			FRIENDLY_RADIUS * 0.8,
			damage,
			stats,
			elements or {},
			color or Color3.fromHex("ffe4d2")
		)
		shot.child = true
		shot.glassed = true
		table.insert(list, shot)
	end
	broadcastShots("p", list, { f = "shard" })
end

-- A ray does not split as it flies: two splinters leave it at the pane.
function Spells.rayThroughGlass(run, climber, a: Vector3, b: Vector3, damage: number, elements, color: Color3)
	local at, pane = Above.through(run, a, b)
	if at then
		Above.wear(run, pane)
		Spells.splinters(run, climber, at, (b - a).Unit, 2, 0.7, damage * 0.6, elements, color)
	end
end

local function stepFriendly(run, shot, dt: number)
	-- Returning spells turn home halfway through their flight.
	if shot.returning and shot.age > shot.life * 0.48 then
		local root = Party.root(shot.owner)
		if root then
			local to = root.Position + Vector3.new(0, 1.4, 0) - shot.pos
			if to.Magnitude < 3 and shot.age > shot.life * 0.6 then
				endShot(run, shot)
				return
			end
			shot.dir = shot.dir:Lerp(to.Unit, math.min(0.85, dt * 8)).Unit
		end
		-- Homecoming: returning spells strike twice as hard on the way home.
		if not shot.homeward and shot.owner.pairings.homecoming then
			shot.homeward = true
			shot.damage *= 2
		end
	elseif shot.homing > 0 then
		local target = nearestFoe(run, shot.pos, 45, shot.hit)
		if target then
			local desired = run.Foes.center(target) - shot.pos
			shot.dir = shot.dir:Lerp(desired.Unit, math.min(0.5, dt * shot.homing * 1.6)).Unit
		end
	elseif shot.weave then
		-- Moon Shard: spells weave from side to side as they fly.
		shot.dir = yaw(shot.baseDir, math.sin(shot.age * 9) * 0.45)
	end
	-- Accelerating spells gather speed; growing ones swell.
	if shot.accel then
		shot.speed = math.min(shot.baseSpeed * 2, shot.speed * (1 + 1.2 * dt))
	end
	if shot.grow then
		shot.radius = shot.baseRadius * (1 + math.min(1, shot.age / shot.life))
	end
	if (shot.stats.lens or 0) > 0 and not shot.bright and Spells.weaving.lit(run, shot.pos) then
		shot.bright = true
		shot.damage *= Spells.weaving.LENS
	end
	leaveTrail(run, shot, dt)
	local from = shot.pos
	local to = from + shot.dir * shot.speed * dt
	if run.wind and not shot.lingering then
		to += run.wind * dt
	end
	local wall = Spells.wallHit(run, from, to)
	local stop = if wall then wall.Position else to
	local hits = {}
	for _, foe in run.foes do
		if foe.alive and foe.targetable and not shot.hit[foe.id] and not Spells.doored(foe, from, stop) then
			local t = touch(from, stop, run.Foes.center(foe), foe.radius + shot.radius, Spells.low(foe), Spells.top(foe))
			if t then
				table.insert(hits, { t = t, foe = foe })
			end
		end
	end
	table.sort(hits, function(a, b)
		return a.t < b.t
	end)
	for _, h in hits do
		shot.hit[h.foe.id] = true
		local at = from:Lerp(stop, h.t)
		-- Some foes catch or turn a spell instead of taking it.
		local catch = h.foe.spec.catchShot
		if catch and catch(run, h.foe, shot, at) then
			shot.pos = at
			endShot(run, shot)
			return
		end
		Spells.strike(run, shot.owner, h.foe, shot.damage, shot.stats, shot.elements, shot.dir, at, "shot", shot.color, shot.child)
		if shot.pierce > 0 then
			shot.pierce -= 1
		else
			shot.pos = at
			endShot(run, shot)
			Spells.touchWorld(run, shot.owner, from, at)
			landed(run, shot, at, false)
			return
		end
	end
	if not shot.child then
		Spells.meetsGlass(run, shot, from, stop)
	end
	if hitsLantern(run, shot, from, stop) then
		endShot(run, shot)
		return
	end
	Spells.touchWorld(run, shot.owner, from, stop)
	shot.pos = stop
	if wall then
		if shot.bounce > 0 and math.abs(wall.Normal.Y) < 0.7 then
			shot.bounce -= 1
			local n = wall.Normal
			local d = shot.dir - 2 * shot.dir:Dot(n) * n
			shot.dir = Vector3.new(d.X, d.Y * 0.5, d.Z).Unit
			shot.pos = wall.Position + n * 0.3
			ricochet(run, shot)
		else
			if (shot.stats.explosion or 0) > 0 then
				Spells.blast(run, shot.owner, stop, math.min(3.5, shot.stats.explosion) * S, shot.damage * 0.5, nil)
			end
			landed(run, shot, stop, true)
			endShot(run, shot)
			return
		end
	end
	shot.age += dt
	if shot.age >= shot.life * (if shot.returning then 1.8 else 1) then
		-- Lingering spells stop and hang in the air as mines.
		if shot.linger and not shot.lingering then
			shot.lingering = true
			shot.speed = 0
			shot.life = shot.age + 2.5
			return
		end
		-- Forking spells split in two at the end of their flight.
		if shot.fork and not shot.child then
			local list = {}
			for _, angle in { -0.5, 0.5 } do
				local child = newShot(
					run,
					shot.owner,
					true,
					shot.pos,
					yaw(shot.dir, angle),
					shot.baseSpeed,
					0.45,
					shot.radius * 0.8,
					shot.damage * 0.6,
					shot.stats,
					shot.elements,
					shot.color
				)
				child.child = true
				child.hit = table.clone(shot.hit)
				table.insert(list, child)
			end
			broadcastShots("p", list, { f = "shard" })
		end
		if (shot.stats.explosion or 0) > 0 and not shot.returning then
			Spells.blast(run, shot.owner, shot.pos, math.min(3.5, shot.stats.explosion) * S, shot.damage * 0.5, nil)
		end
		landed(run, shot, shot.pos, true)
		endShot(run, shot)
	end
end

local function stepHostile(run, shot, dt: number)
	local now = os.clock()
	if shot.heldUntil then
		if now < shot.heldUntil then
			return
		end
		shot.heldUntil = nil
	end
	if shot.wait then
		shot.wait -= dt
		if shot.wait <= 0 then
			shot.wait = nil
		end
		return
	end
	local from = shot.pos
	local to
	if shot.path then
		-- A climber's own book, cast at them (Weaving.hostile).
		to = Flight.fly(shot, dt, shot.home, nil, 0)
	else
		to = from + shot.dir * shot.speed * dt
		shot.age += dt
	end
	if run.wind then
		to += run.wind * dt
	end
	local wall = Spells.wallHit(run, from, to, true)
	local stop = if wall then wall.Position else to
	if run.panes and not shot.glassed then
		-- A pane parts an ember in two, and both go wide.
		local at, pane = Above.through(run, from, stop)
		if at then
			Above.wear(run, pane)
			endShot(run, shot)
			local actor = run.actor
			run.actor = shot.from
			for _, turn in { -0.45, 0.45 } do
				local part = Spells.hostile(run, at, yaw(shot.dir, turn), shot.speed / (run.heatShots or 1))
				part.glassed = true
				part.source = shot.source
			end
			run.actor = actor
			return
		end
	end
	for _, climber in run.climbersList do
		if not climber.downed then
			local root = Party.root(climber)
			if root then
				local p = root.Position
				-- A dash that grazes an ember catches it as a spark.
				local returns = (climber.stats.return_to_sender or 0) > 0
				local gust = (climber.stats.gust or 0) > 0 -- Second Wind: the dash is back at once
				if now < climber.dashUntil and (returns or gust or climber.sparks < Party.mostSparks(climber)) then
					local q = touch(from, stop, p, Config.SPARK_CATCH_RANGE, p.Y - 3, p.Y + 3)
					if q then
						climber.sparks = math.min(Party.mostSparks(climber), climber.sparks + 1)
						Party.publish(climber)
						if gust then
							Dashes.give(climber.dashes)
							Spells.fx(run, { t = "dash", u = climber.player.UserId })
						end
						if returns then
							run.Gifts.sendBack(run, climber, shot, from:Lerp(stop, q))
						end
						Spells.fx(run, { t = "burst", p = from:Lerp(stop, q), c = Color3.fromHex("fff3c4"), n = 6 })
						table.insert(run.hitQueue, { p = p + Vector3.new(0, 4, 0), r = "Spark!", c = Color3.fromHex("fff3c4") })
						endShot(run, shot)
						return
					end
				end
				if touch(from, stop, p, 1.6 + shot.radius, p.Y - 3, p.Y + 2.5) then
					if now >= climber.graceUntil and now >= climber.dashUntil and run.Tricks.juggles(run, climber, p) then
						endShot(run, shot)
						return
					end
					local actor = run.actor
					run.actor, run.touching = shot.from, shot
					run.Director.hurtClimber(run, climber, 1, shot.source or "an ember")
					run.actor, run.touching = actor, nil
					endShot(run, shot)
					return
				end
			end
		end
	end
	local twin = run.Greats.twinHit(run, from, stop, shot.radius)
	if twin then
		run.Greats.strikeTwin(run, twin)
		endShot(run, shot)
		return
	end
	local molded = run.Called.golemHit(run, from, stop, shot.radius)
	if molded then
		run.Called.strikeGolem(run, molded)
		endShot(run, shot)
		return
	end
	shot.pos = stop
	local home = shot.turned and shot.home and (shot.home - stop).Magnitude < 2
	if wall or home or shot.age >= shot.life then
		endShot(run, shot)
	end
end

function Spells.step(run, dt: number)
	local now = os.clock()
	for _, shot in run.shots do
		if shot.alive then
			if shot.friendly then
				-- A spell held in the air goes nowhere and gets no older, but
				-- whoever walks into it is struck.
				local held = shot.heldUntil ~= nil and now < shot.heldUntil
				if shot.owner and shot.owner.player.Parent then
					if shot.woven then
						Spells.weaving.step(run, shot, if held then 0 else dt)
					else
						stepFriendly(run, shot, if held then 0 else dt)
					end
				else
					endShot(run, shot)
				end
			else
				stepHostile(run, shot, dt)
			end
		end
	end
	-- Drop finished shots.
	local kept = {}
	for _, shot in run.shots do
		if shot.alive then
			table.insert(kept, shot)
		end
	end
	run.shots = kept
	Spells.weaving.stepGround(run, dt)
end

function Spells.clearAll(run)
	for _, shot in run.shots do
		endShot(run, shot)
	end
	run.shots = {}
	Spells.weaving.clear(run)
end

return Spells
