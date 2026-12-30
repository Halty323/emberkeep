--!nonstrict
-- Casts living spellbooks (Shared/Woven): one path, one body that travels
-- it, and a hand that says how a cast leaves you.
--
-- Every relic power works with every book, by one rule each:
--
--   another spell    one more in any hand
--   pierce           sparks go on; blades grow wider, orbs larger and
--                    longer; beams reach through more foes; one more
--                    eruption for each two, one more falling spell
--   ricochet         off a wall, or toward the nearest foe at the end of a
--                    flight that met none; one more eruption or fall
--   seeking          bends the path, a beam's too; falls land under foes
--   burst, shatter   where a spell ends; for blades and orbs, which pass
--                    through, at the first foe; a beam's end; the last
--                    eruption of a line
--   returning        the path turns home (harder, if it already did)
--   weaving, hanging, forking, behind you, beside you: the same for all
--
-- The relics that bend a whole cast (melted into one, flying backwards,
-- circling first, raining down) have their rules in Shared/Bends.
--
-- Shared/Proving plays the same rules in a flat arena to set each book's
-- damage: change one and change the other.

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Bends = require(Shared.Bends)
local Config = require(Shared.Config)
local Flight = require(Shared.Flight)
local Net = require(Shared.Net)
local Proving = require(Shared.Proving)
local Stats = require(Shared.Stats)
local Woven = require(Shared.Woven)

local Party = require(script.Parent.Party)
local Spells = require(script.Parent.Spells)
local WorldBuilder = require(script.Parent.WorldBuilder)

local Weaving = {}

local S = Config.STUDS_PER_METRE
local TAU = math.pi * 2
local spellEvent = Net.event("Spell")

local HAND = Vector3.new(0, 1.4, 0) -- above the middle of the body
local LOW = 1.6 -- spells skim the floor no lower than this
local ORBIT = 1.7 * S
local ORBIT_SPEED = 7
local GRIND = 0.32 -- seconds between an orb's touches of one foe
local TRACE_STEPS = 28
local MAX_GROUND = 40 -- mines and pools at once, for the whole party
local SEEK = 9 * S

local flat, yaw = Spells.flat, Spells.yaw

-- The elements a cast carries. Elemental Dice rolls one more for each.
function Weaving.elementsOf(run, climber, own: { string }?): { string }
	local mine = own or climber.elements
	if (climber.stats.elemental_dice or 0) <= 0 or (climber.stats.single or 0) > 0 or not climber.book then
		return mine
	end
	local others = {}
	for _, ink in Woven.INK_ORDER do
		if not table.find(mine, ink) then
			table.insert(others, ink)
		end
	end
	if #others == 0 then
		return mine
	end
	local elements = table.clone(mine)
	table.insert(elements, others[run.rng:int(1, #others)])
	return elements
end

-- What one cast is made of. Everything it throws points back at this.
local function context(run, climber, opts, beat)
	local book = opts and opts.book or climber.book
	local stats = Stats.forSpell(climber.stats, book.effects)
	if climber.pairings.last_stand and climber.hp <= climber.stats.max_hp / 2 then
		stats.pierce = (stats.pierce or 0) + 1
	end
	if climber.pairings.candlemaker or (book.element == "wax" and (climber.resonance or 0) > 0) or (stats.wax_trail or 0) > 0 then
		stats.candle = 1
	end
	local lines = Bends.lines(book.lines, stats, opts ~= nil and opts.airborne)
	local count, hand, melted, grown = Bends.count(lines, stats)
	stats.size = math.clamp((stats.size + (opts and opts.size or 0)) * beat.size * grown, 0.5, 5)
	-- Bursts and shatters come where a spell ends, which this module knows
	-- better than a strike does.
	local hit = table.clone(stats)
	hit.explosion = 0
	hit.split = 0
	-- Counted and lucky effects go by how hard the book hits: nine sparks a
	-- cast are nine small chances, not nine whole ones.
	hit.weight = math.clamp(book.damage * melted / (Weaving.BOLT * book.cooldown), 0.12, 1)
	if book.lines.body.id == "orb" then
		hit.knockback = (hit.knockback or 1) * 0.35 -- it grinds; it does not bat foes away
	end
	local color = book.color
	if opts and opts.tint then
		color = color:Lerp(Color3.new(1, 1, 1), opts.tint)
	end
	return {
		run = run,
		climber = climber,
		book = book,
		lines = lines,
		count = count,
		hand = hand,
		path = Flight.with(book.lines.path, (stats.wave or 0) > 0, (stats.accel or 0) > 0, (stats.returning or 0) > 0),
		stats = stats,
		hit = hit,
		elements = Weaving.elementsOf(run, climber, if book ~= climber.book then climber.secondElements else nil),
		damage = Spells.damageOf(climber, book, stats) * (opts and opts.scale or 1) * beat.damage * melted,
		color = color,
		mirror = beat.mirror,
		casts = beat.casts,
		low = run.world.origin.Y + LOW,
	}
end

-- What a plain bolt would deal for each second of cooldown.
Weaving.BOLT = 20

local function going(run): boolean
	return run.alive and run.phase == "play"
end

local function handOf(climber): Vector3?
	local root = Party.root(climber)
	return if root then root.Position + HAND else nil
end

-- Where a cast is aimed, on the floor: under the foe nearest the aim, or
-- where the aim meets the floor or a wall.
local function aimedAt(ctx, origin: Vector3, dir: Vector3): Vector3
	local run = ctx.run
	local reach = ctx.path.reach * S * ctx.stats.range
	local floor = run.world.origin.Y
	local ahead = flat(dir)
	local best, bestScore = nil, math.cos(math.rad(14))
	-- With a Blindfold on, only a foe that stands in the line of the aim
	-- counts, not one beside it.
	local blind = (ctx.stats.blind or 0) > 0
	for _, foe in run.foes do
		if foe.alive and foe.targetable and (not foe.inert or foe.mark) then
			local to = Vector3.new(foe.position.X - origin.X, 0, foe.position.Z - origin.Z)
			if to.Magnitude > 0.5 and to.Magnitude < reach + 2 * S then
				-- Between a foe and a thing to strike (a coupling, a keg) it takes
				-- the foe, unless the aim is clearly on the other.
				local score = to.Unit:Dot(ahead) - (if foe.inert then 0.004 else 0)
				if blind and (to - ahead * to:Dot(ahead)).Magnitude > foe.radius then
					continue
				end
				if score > bestScore and not Spells.wallHit(run, origin, run.Foes.center(foe)) then
					best, bestScore = foe, score
				end
			end
		end
	end
	if best then
		return best.position
	end
	local far = math.min(reach, 9 * S)
	if dir.Y < -0.05 then
		far = math.min(far, (origin.Y - floor) / -dir.Y)
	end
	local wall = Spells.wallHit(run, origin, origin + ahead * far)
	local at = if wall then wall.Position - ahead * 2 else origin + ahead * far
	return run.Foes.groundOf(run, at)
end

-- A spell of this cast at the hand, not yet let go.
local function traveller(ctx, pos: Vector3, dir: Vector3, mirror: number, share: number?)
	local stats, body = ctx.stats, ctx.lines.body
	local slow = body.id == "orb"
	local pierce = math.floor(stats.pierce or 0)
	local life = Woven.life(ctx.lines) * stats.range / stats.shot_speed * (share or 1)
	return {
		pos = pos,
		dir = dir.Unit,
		age = 0,
		life = life * (if slow then 1 + 0.12 * pierce else 1),
		speed = body.speed * S * stats.shot_speed,
		path = ctx.path,
		mirror = mirror,
		side = 0,
		low = ctx.low,
		radius = body.size * S * stats.size * (if slow or body.id == "beam" then 1 + 0.08 * pierce else 1),
		pierce = pierce,
		bounce = math.floor(stats.bounce or 0),
		damage = ctx.damage,
		hit = {},
	}
end

-- Backwards Ink: a spell starts where it would have ended, coming home.
-- (Spells that close in from around a foe already come from out there.)
local function turnRound(ctx, spell)
	if (ctx.stats.backwards or 0) <= 0 or ctx.hand == "surround" then
		return
	end
	local far = Bends.far(ctx.path, ctx.stats) * S
	local ahead = flat(spell.dir)
	local to = spell.pos + ahead * far
	local wall = Spells.wallHit(ctx.run, spell.pos, to)
	if wall then
		to = wall.Position - ahead * 0.6
	end
	local gone = (to - spell.pos).Magnitude
	spell.pos = to
	spell.dir = -ahead
	spell.life *= math.clamp(gone / far, 0.3, 1)
end

-- Brass Barrel: a spell that has flown through lantern light strikes harder.
local LENS = 1.5
Weaving.LENS = LENS
function Weaving.lit(run, at: Vector3): boolean
	local room = run.world.rooms[run.activeRoom or run.yardRoom or ""]
	return room ~= nil and run.Foes.litAt(run, room, at, false)
end
local function lensed(ctx, at: Vector3): boolean
	return (ctx.stats.lens or 0) > 0 and Weaving.lit(ctx.run, at)
end

-- Endings -----------------------------------------------------------------------

local function ground(ctx, kind: string, at: Vector3, radius: number, damage: number, life: number)
	local run = ctx.run
	run.wovenGround = run.wovenGround or {}
	run.nextGroundId = (run.nextGroundId or 0) + 1
	if #run.wovenGround >= MAX_GROUND then
		local old = table.remove(run.wovenGround, 1)
		Spells.fx(run, { t = "gone", n = old.id })
	end
	at = run.Foes.groundOf(run, at)
	local id = run.nextGroundId
	table.insert(run.wovenGround, {
		id = id,
		mine = kind == "mine",
		at = at,
		radius = radius,
		damage = damage,
		left = life,
		arm = 0.25,
		tick = 0,
		ctx = ctx,
	})
	Spells.fx(run, { t = kind, n = id, p = at, r = radius, d = life, c = ctx.color })
end

-- Small sparks from where a spell broke.
local function sparks(ctx, at: Vector3, dir: Vector3, count: number, around: boolean, damage: number, struck)
	local run = ctx.run
	local stats = table.clone(ctx.hit)
	for _, k in { "chain", "pierce", "bounce", "returning" } do
		stats[k] = 0
	end
	local ahead = Vector3.new(dir.X, 0, dir.Z)
	ahead = if ahead.Magnitude > 0.01 then ahead.Unit else Vector3.new(0, 0, -1)
	at = Vector3.new(at.X, math.max(at.Y, ctx.low + 1), at.Z)
	local list = {}
	for i = 0, count - 1 do
		if #run.shots >= Config.MAX_FRIENDLY_SHOTS then
			break
		end
		local d = yaw(ahead, if around then i / count * TAU else (i - (count - 1) / 2) * 0.65)
		local r = 0.2 * S * stats.size
		local shot = Spells.newShot(run, ctx.climber, true, at, d, 13 * S, 0.34, r, damage, stats, ctx.elements, ctx.color)
		shot.child = true
		if struck then
			shot.hit[struck.id] = true
		end
		table.insert(list, shot)
	end
	Spells.broadcast("p", list, { f = "shard" })
end

local ENDINGS = {}

function ENDINGS.burst(ctx, _spell, at, struck, damage)
	Spells.blast(ctx.run, ctx.climber, at, ctx.lines.ending.size * S * ctx.stats.size, damage * 0.5, struck)
end

function ENDINGS.split(ctx, spell, at, struck, damage)
	sparks(ctx, at, spell.dir, ctx.lines.ending.n, false, damage * 0.4, struck)
end

function ENDINGS.bloom(ctx, spell, at, _struck, damage)
	task.delay(0.3, function()
		if going(ctx.run) then
			sparks(ctx, at, spell.dir, 5, true, damage * 0.4, nil)
		end
	end)
end

function ENDINGS.mine(ctx, _spell, at, _struck, damage)
	ground(ctx, "mine", at, ctx.lines.ending.size * S * ctx.stats.size, damage * 0.9, 3)
end

function ENDINGS.pool(ctx, _spell, at, _struck, damage)
	ground(ctx, "pool", at, ctx.lines.ending.size * 0.95 * S * ctx.stats.size, damage * 0.16, 2)
end

function ENDINGS.hop(ctx, _spell, at, struck, damage)
	local run = ctx.run
	local skip = {}
	if struck then
		skip[struck.id] = true
	end
	local from = at
	for i = 1, ctx.lines.ending.n - 1 do
		local foe = Spells.nearestFoe(run, from, 6 * S, skip)
		if not foe then
			break
		end
		skip[foe.id] = true
		local a = from
		from = run.Foes.center(foe)
		task.delay(0.1 * i, function()
			if going(run) and foe.alive then
				Spells.fx(run, { t = "beam", a = a, b = run.Foes.center(foe), c = ctx.color })
				run.Foes.applyStatus(run, foe, ctx.hit, ctx.climber)
				run.Foes.damage(run, foe, damage * 0.55, { owner = ctx.climber, cause = "chain" })
			end
		end)
	end
end

function ENDINGS.pull(ctx, _spell, at)
	local run = ctx.run
	Spells.fx(run, { t = "pull", p = run.Foes.groundOf(run, at), r = 3 * S, c = ctx.color })
	for _, foe in run.foes do
		if foe.alive and not foe.boss and not foe.inert then
			local gap = Vector3.new(at.X - foe.position.X, 0, at.Z - foe.position.Z)
			if gap.Magnitude < 3.6 * S and gap.Magnitude > 1 then
				foe.knock += gap.Unit * math.min(7 * S, gap.Magnitude * 3)
			end
		end
	end
end

-- Where a spell ends: its book's own ending, then what relics add.
local function finish(ctx, spell, at: Vector3, struck)
	local run, climber, stats = ctx.run, ctx.climber, ctx.stats
	local damage = spell.damage * (if ctx.lines.body.id == "strike" or spell.fell then 0.6 else 1)
	local ending = ENDINGS[ctx.lines.ending.id]
	if ending then
		ending(ctx, spell, at, struck, damage)
	end
	if (stats.explosion or 0) > 0 then
		Spells.blast(run, climber, at, math.min(3.5, stats.explosion) * S, damage * 0.5, struck)
	end
	if (stats.split or 0) > 0 then
		local from = Vector3.new(at.X, math.max(at.Y, ctx.low + 1), at.Z)
		Spells.splitShot(run, climber, struck, damage, ctx.stats, ctx.elements, flat(spell.dir), from, ctx.color)
	end
	if (stats.fork or 0) > 0 then
		sparks(ctx, at, spell.dir, 2, false, damage * 0.6, struck)
	end
	Spells.landed(run, { stats = stats, owner = climber, damage = damage }, at, struck == nil)
end

-- Bodies --------------------------------------------------------------------------

-- At the end of a flight a spell with a skip left turns to the nearest foe
-- and flies on, straight, for half as long again.
local function skipOn(ctx, spell): boolean
	if spell.bounce <= 0 or spell.child or spell.walled then
		return false
	end
	spell.bounce = 0
	local foe = Spells.nearestFoe(ctx.run, spell.pos, SEEK, {})
	if not foe then
		return false
	end
	spell.dir = (ctx.run.Foes.center(foe) - spell.pos).Unit
	spell.age = 0
	spell.side = 0
	spell.life *= 0.5
	spell.straight = true
	table.clear(spell.hit)
	return true
end

-- Off a wall. Answers false when it has no ricochet left.
local function turnAtWall(ctx, spell, wall: RaycastResult): boolean
	if spell.bounce <= 0 or math.abs(wall.Normal.Y) >= 0.7 then
		return false
	end
	spell.bounce -= 1
	local n = wall.Normal
	local d = spell.dir - 2 * spell.dir:Dot(n) * n
	spell.dir = Vector3.new(d.X, d.Y * 0.5, d.Z).Unit
	spell.pos = wall.Position + n * 0.3
	spell.age *= 0.55
	spell.owner = ctx.climber
	table.clear(spell.hit)
	Spells.ricochet(ctx.run, spell)
	return true
end

-- What a spell steers by this step: its caster's hand and a foe to seek.
local function bearings(ctx, spell): (Vector3?, Vector3?)
	local home = if Flight.goesHome(spell.path) and not spell.straight then handOf(ctx.climber) else nil
	local target = nil
	if (ctx.stats.homing or 0) > 0 then
		local foe = Spells.nearestFoe(ctx.run, spell.pos, SEEK, spell.hit)
		target = if foe then ctx.run.Foes.center(foe) else nil
	end
	return home, target
end

-- Coming home a spell may strike the same foes again; Homecoming and a
-- second returning power make it hit harder.
local function onTurned(ctx, spell)
	table.clear(spell.hit)
	if spell.path.hard then
		spell.damage *= 1.4
	end
	if ctx.climber.pairings.homecoming then
		spell.damage *= 2
	end
end

-- The whole path at once, as points in the world.
local function trace(ctx, spell): { Vector3 }
	local run = ctx.run
	local points = { spell.pos }
	local plain = spell.path.ids[1] == "straight" and #spell.path.ids == 1 and not spell.path.sway and (ctx.stats.homing or 0) <= 0
	local dt = spell.life / (if plain then 2 else TRACE_STEPS)
	for _ = 1, 90 do
		local was = spell.turned
		local home, target = bearings(ctx, spell)
		local from = spell.pos
		local to = Flight.fly(spell, dt, home, target, ctx.stats.homing or 0)
		if spell.turned and not was then
			onTurned(ctx, spell)
		end
		local wall = Spells.wallHit(run, from, to)
		if wall then
			table.insert(points, wall.Position)
			if not turnAtWall(ctx, spell, wall) then
				spell.walled = true
				break
			end
			continue
		end
		spell.pos = to
		table.insert(points, to)
		if home and spell.turned and (to - home).Magnitude < 0.7 * S then
			break
		end
		if spell.age >= spell.life then
			if not skipOn(ctx, spell) then
				break
			end
			dt = spell.life / 6
		end
	end
	return points
end

-- Drops the points in the middle of straight stretches before sending.
local function thinned(points: { Vector3 }): { Vector3 }
	local out = { points[1] }
	for i = 2, #points - 1 do
		local a, b = points[i] - out[#out], points[i + 1] - points[i]
		if a.Magnitude > 0.05 and b.Magnitude > 0.05 and a.Unit:Dot(b.Unit) < 0.995 then
			table.insert(out, points[i])
		end
	end
	table.insert(out, points[#points])
	return out
end

local function beam(ctx, spell)
	local run, climber = ctx.run, ctx.climber
	local start = spell.pos
	local points = trace(ctx, spell)
	table.clear(spell.hit)
	local left = 2 + math.floor(ctx.stats.pierce or 0)
	local struck, stop = nil, #points
	local bright = false
	spell.radius *= Bends.burst(ctx.stats)
	for i = 2, #points do
		local a, b = points[i - 1], points[i]
		if not bright and (lensed(ctx, a) or lensed(ctx, a:Lerp(b, 0.5)) or lensed(ctx, b)) then
			bright = true
			spell.damage *= LENS
		end
		local found = {}
		for _, foe in run.foes do
			if foe.alive and foe.targetable and not spell.hit[foe.id] and not Spells.doored(foe, a, b) then
				local low, top = Spells.low(foe), Spells.top(foe)
				local t = Spells.touch(a, b, run.Foes.center(foe), foe.radius + spell.radius, low, top)
				if t then
					table.insert(found, { t = t, foe = foe })
				end
			end
		end
		table.sort(found, function(x, y)
			return x.t < y.t
		end)
		for _, f in found do
			spell.hit[f.foe.id] = true
			struck = f.foe
			local at = a:Lerp(b, f.t)
			Spells.strike(run, climber, f.foe, spell.damage, ctx.hit, ctx.elements, (b - a).Unit, at, "ray", ctx.color)
			left -= 1
			if left <= 0 then
				points[i] = at
				stop = i
				break
			end
		end
		Spells.touchWorld(run, climber, a, points[i])
		Spells.rayThroughGlass(run, climber, a, points[i], spell.damage, ctx.elements, ctx.color)
		if left <= 0 then
			break
		end
	end
	local seen = table.move(points, 1, stop, 1, {})
	spellEvent:FireAllClients({
		k = "beam",
		o = climber.player.UserId,
		c = ctx.color,
		w = spell.radius,
		b = if ctx.book ~= climber.book then ctx.book.id else nil,
		pts = thinned(seen),
		e = ctx.book.element,
	})
	Spells.makeNoise(run, start, 1.2)
	finish(ctx, spell, points[stop], struck)
	if (ctx.stats.linger or 0) > 0 then
		ground(ctx, "mine", points[stop], S, spell.damage * 0.6, 3)
	end
end

-- Eruptions walk the path. The last of a line lands where you aim, or at
-- the path's end if it goes elsewhere.
local function strikes(ctx, spell, aim: Vector3)
	local run = ctx.run
	local points = trace(ctx, spell)
	local stats = ctx.stats
	local steps = ctx.lines.body.steps + 1
	local count = steps + math.ceil(math.floor(stats.pierce or 0) / 2) + (if (stats.bounce or 0) > 0 then 1 else 0)
	-- Few points when the path is plain: walk it by length instead.
	local lengths, total = { 0 }, 0
	for i = 2, #points do
		total += (points[i] - points[i - 1]).Magnitude
		lengths[i] = total
	end
	local function along(want: number): Vector3
		for i = 2, #points do
			if lengths[i] >= want then
				local part = lengths[i] - lengths[i - 1]
				return points[i - 1]:Lerp(points[i], if part > 0 then (want - lengths[i - 1]) / part else 0)
			end
		end
		return points[#points]
	end
	local far, close = total, math.huge
	for k = 1, 24 do
		local p = along(total * k / 24)
		local d = Vector3.new(p.X - aim.X, 0, p.Z - aim.Z).Magnitude
		if d < close - 0.1 then
			far, close = total * k / 24, d
		end
	end
	if close > 2.5 * S or (stats.backwards or 0) > 0 then
		far = total
	end
	local radius = spell.radius * Bends.burst(stats)
	for i = 1, count do
		local at = run.Foes.groundOf(run, along(math.min(total, far * i / steps)))
		local wait = 0.22 / stats.shot_speed + (i - 1) * 0.11
		Spells.fx(run, { t = "warn", p = at, r = radius, d = wait, c = ctx.color, s = if i == 1 then "conjure" else nil })
		task.delay(wait, function()
			local damage = spell.damage * (if lensed(ctx, at) then LENS else 1)
			Spells.rise(run, ctx.climber, at, radius, damage, ctx.hit, ctx.color, "rise", ctx)
			if i == count and going(run) then
				finish(ctx, spell, at, nil)
			end
		end)
		if i == count and (stats.linger or 0) > 0 then
			task.delay(wait + 0.65, function()
				Spells.rise(run, ctx.climber, at, radius, spell.damage * 0.6, ctx.hit, ctx.color, "rise", ctx)
			end)
		end
	end
end

-- Spells down from above, landing along the path's shape laid over the aim.
local function sky(ctx, dir: Vector3, aim: Vector3, count: number)
	local run, stats = ctx.run, ctx.stats
	local ahead = flat(dir)
	local side = Vector3.new(ahead.Z, 0, -ahead.X)
	count += (if (stats.pierce or 0) >= 1 then 1 else 0) + (if (stats.bounce or 0) > 0 then 1 else 0)
	local radius = Proving.fallSize(ctx.lines.body) * S * stats.size * Bends.burst(stats)
	for i, spot in Proving.falls(ctx.path, count, ctx.mirror) do
		local at = aim + (ahead * spot[1] + side * spot[2]) * S
		if (stats.homing or 0) > 0 then
			local foe = Spells.nearestFoe(run, at + Vector3.new(0, 3, 0), 3 * S, {})
			if foe then
				at += (run.Foes.groundOf(run, foe.position) - at) * 0.7
			end
		end
		local wall = Spells.wallHit(run, aim + Vector3.new(0, 3, 0), at + Vector3.new(0, 3, 0))
		if wall then
			at = run.Foes.groundOf(run, wall.Position)
		end
		local wait = 0.32 / stats.shot_speed + (i - 1) * (ctx.lines.hand.stagger + 0.07)
		Spells.fx(run, {
			t = "fall",
			p = at,
			r = radius,
			d = wait,
			c = ctx.color,
			u = ctx.climber.player.UserId,
			s = if i == 1 then "conjure" else nil,
		})
		task.delay(wait, function()
			local damage = ctx.damage * (if lensed(ctx, at) then LENS else 1)
			Spells.rise(run, ctx.climber, at, radius, damage, ctx.hit, ctx.color, "land", ctx)
			if going(run) then
				finish(ctx, { dir = ahead, damage = damage, fell = true }, at, nil)
				if (stats.linger or 0) > 0 and i == 1 then
					ground(ctx, "mine", at, S, ctx.damage * 0.6, 3)
				end
			end
		end)
	end
end

-- Casting ---------------------------------------------------------------------------

-- Lets a cast's flying spells go together, in one message.
local function launch(ctx, list)
	local run, climber = ctx.run, ctx.climber
	local shots, sent = {}, {}
	for _, entry in list do
		if #run.shots >= Config.MAX_FRIENDLY_SHOTS then
			break
		end
		local spell = entry.spell
		local shot = Spells.newShot(
			run,
			climber,
			true,
			spell.pos,
			spell.dir,
			spell.speed,
			spell.life,
			spell.radius,
			spell.damage,
			ctx.hit,
			ctx.elements,
			ctx.color
		)
		for k, v in spell do
			shot[k] = v
		end
		shot.woven = ctx
		shot.trail = ctx.book.trail
		shot.wait = entry.wait
		shot.orbit = entry.orbit
		shot.again = {}
		shot.half = spell.radius * (1 + 0.12 * spell.pierce)
		if entry.beside and climber.pairings.crossfire then
			shot.seeks = 2
			shot.pierce += 1
		end
		table.insert(shots, shot)
		table.insert(sent, { shot.id, spell.pos, spell.dir, spell.mirror, entry.wait or 0, entry.orbit or false })
	end
	if #shots == 0 then
		return
	end
	local first = shots[1]
	spellEvent:FireAllClients({
		k = "w",
		o = climber.player.UserId,
		id = ctx.book.id,
		c = ctx.color,
		sp = first.speed,
		l = first.life,
		r = first.radius,
		h = ctx.stats.homing or 0,
		b = first.bounce,
		pt = { ctx.path.sway == true, ctx.path.gather == true, (ctx.stats.returning or 0) > 0 },
		y = ctx.low,
		e = ctx.book.element,
		lg = (ctx.stats.linger or 0) > 0 or nil,
		sw = if Bends.swell(ctx.stats, 1) > 1 then Bends.swell(ctx.stats, 1) else nil,
		shots = sent,
	})
end

-- One volley of the book from a point.
local function volley(ctx, origin: Vector3, dir: Vector3)
	local run, climber = ctx.run, ctx.climber
	local hand, body, stats = ctx.lines.hand, ctx.lines.body, ctx.stats
	local n, id = ctx.count, ctx.hand
	local ahead = flat(dir)
	local across = Vector3.new(ahead.Z, 0, -ahead.X) -- the side a mirror of 1 leans to
	local aim = aimedAt(ctx, origin, dir)
	if id == "sky" then
		sky(ctx, dir, aim, n)
		return
	end
	if ctx.lines.rhythm.id == "swing" then
		origin += across * ctx.mirror * Proving.SWING * S
	end
	local flying = {}
	local function go(at: Vector3, d: Vector3, mirror: number, delay: number, share: number?, beside: boolean?)
		-- No spell starts on the far side of a wall.
		local wall = Spells.wallHit(run, origin, at)
		if wall then
			at = wall.Position - (at - origin).Unit * 0.5
		end
		local spell = traveller(ctx, at, d, mirror, share)
		turnRound(ctx, spell)
		if body.id == "beam" or body.id == "strike" then
			local function let()
				if going(run) then
					if body.id == "beam" then
						beam(ctx, spell)
					else
						strikes(ctx, spell, aim)
					end
				end
			end
			if delay > 0 then
				task.delay(delay, let)
			else
				let()
			end
		else
			table.insert(flying, { spell = spell, wait = if delay > 0 then delay else nil, beside = beside })
		end
	end
	local centre = origin - ahead * 2 -- the climber
	for i = 0, n - 1 do
		local c = i - (n - 1) / 2
		local delay = i * hand.stagger
		local lean = ctx.mirror * (if n > 1 and c < 0 then -1 else 1)
		if id == "palm" or id == "fan" then
			local spread = if id == "fan" then hand.spread else 0.16 * (n - 1)
			go(origin, if n > 1 then yaw(dir, -c / (n - 1) * spread) else dir, lean, delay)
		elseif id == "pair" or id == "abreast" then
			go(origin + across * c * hand.width * S, dir, lean, delay)
		elseif id == "ring" then
			local d = yaw(ahead, i / n * TAU + hand.turn * ctx.casts)
			go(centre + d * 2, d, ctx.mirror, delay)
		elseif id == "halo" then
			local wait = hand.wait + delay
			local start = i / n * TAU + ctx.casts
			if body.id == "beam" or body.id == "strike" then
				Spells.fx(run, {
					t = "circle",
					u = climber.player.UserId,
					a = start,
					d = wait,
					r = ORBIT,
					c = ctx.color,
				})
				task.delay(wait, function()
					local at = handOf(climber)
					if not at or climber.downed or not going(run) then
						return
					end
					local k = start + wait * ORBIT_SPEED
					local from = at + Vector3.new(math.cos(k), 0, math.sin(k)) * ORBIT
					local target = aimedAt(ctx, at, climber.aim or dir)
					local to = Vector3.new(target.X, math.max(target.Y + 3, 0), target.Z) - from
					local spell = traveller(ctx, from, if to.Magnitude > 1 then to else dir, lean)
					turnRound(ctx, spell)
					if body.id == "beam" then
						beam(ctx, spell)
					else
						strikes(ctx, spell, target)
					end
				end)
			else
				local spell = traveller(ctx, centre, dir, lean)
				table.insert(flying, { spell = spell, wait = wait, orbit = start })
			end
		else -- surround
			local k = i / n * TAU + hand.turn * ctx.casts
			local from = Vector3.new(aim.X, origin.Y, aim.Z) + Vector3.new(math.cos(k), 0, math.sin(k)) * hand.radius * S
			local to = Vector3.new(aim.X, origin.Y, aim.Z) - from
			go(from, to, ctx.mirror, delay + 0.12, math.min(1, hand.radius * 1.9 / ctx.path.reach))
		end
	end
	if (stats.backshot or 0) > 0 then
		go(centre - ahead * 2, yaw(dir, math.pi), ctx.mirror, 0, nil, true)
	end
	if (stats.side_shot or 0) > 0 then
		go(centre, yaw(dir, math.pi / 2), ctx.mirror, 0, nil, true)
		go(centre, yaw(dir, -math.pi / 2), ctx.mirror, 0, nil, true)
	end
	launch(ctx, flying)
end

-- One cast from a point, for echoes and phantoms as well.
function Weaving.release(run, climber, origin: Vector3, dir: Vector3, opts)
	local beat = opts and opts.beat or { damage = 1, size = 1, mirror = 1, casts = climber.casts }
	volley(context(run, climber, opts, beat), origin, dir)
end

-- A climber's own cast: the rhythm decides what this one is.
function Weaving.cast(run, climber, origin: Vector3, dir: Vector3, opts, now: number)
	local book = opts.book or climber.book
	local rhythm = book.lines.rhythm
	-- Two books take turns: each keeps its own count.
	local casts = if climber.second then climber.casts // 2 else climber.casts
	local damage, size, mirror = Woven.beat(rhythm, casts)
	opts.beat = { damage = damage, size = size, mirror = mirror, casts = casts }
	Weaving.release(run, climber, origin, dir, opts)
	if rhythm.id == "flurry" then
		for i = 2, rhythm.n do
			task.delay(rhythm.gap * (i - 1), function()
				local at = handOf(climber)
				if at and not climber.downed and going(run) and (climber.book == book or climber.second == book) then
					local from, way = run.Called.again(run, climber, at, dir)
					Weaving.release(run, climber, from, way, opts)
				end
			end)
		end
	elseif rhythm.id == "build" then
		-- Faster the longer you cast. The next wait is told ahead of time, so
		-- the caster's own screen keeps the same beat.
		local paused = now - (climber.castAt or 0) > Party.cooldown(climber) + 0.6
		climber.held = if paused then 1 else (climber.held or 0) + 1
		climber.beatPace = Woven.build(rhythm, climber.held)
		climber.player:SetAttribute("BookCooldown", Party.cooldown(climber))
	end
	climber.castAt = now
end

-- A climber's book in a foe's hands ---------------------------------------------------

-- A grudge, or a boss that has learned, casts a climber's own book at them:
-- the same hand, body and path, slowed down enough to dodge. Its spells are
-- embers like any other foe's: they cost half a heart, walls stop them and
-- a dash catches them.
Weaving.FOE_SPEED = 0.55
Weaving.FOE_SHOTS = 7
local FOE_COLOR = Color3.fromHex("f0806c")

function Weaving.hostile(run, foe, book, target: Vector3, name: string?)
	if run.Tricks.blotted(run, foe) then
		return
	end
	local centre = run.Foes.center(foe)
	local dir = Vector3.new(target.X - centre.X, 0, target.Z - centre.Z)
	dir = if dir.Magnitude > 0.1 then dir.Unit else foe.facing
	local origin = centre + dir * (foe.radius + 1)
	local lines = book.lines
	if not lines then
		-- A book from before the living ones: as many embers, spread as wide.
		local count = math.clamp(book.count, 1, Weaving.FOE_SHOTS)
		Spells.hostileFan(run, origin, dir, count, math.max(math.min(book.spread, 1.6), 0.14 * (count - 1)))
		return
	end
	local source = name or foe.harmName or foe.kind
	local floor = run.Foes.groundOf(run, target)
	local hand, body = lines.hand, lines.body
	local n = math.clamp(hand.n, 1, Weaving.FOE_SHOTS)
	local color = book.color:Lerp(FOE_COLOR, 0.6)
	local across = Vector3.new(dir.Z, 0, -dir.X)
	local casts = foe.bookCasts or 0
	foe.bookCasts = casts + 1

	local function burstAt(at: Vector3, flight: number)
		run.Foes.lob(run, foe, at, flight, 1.1 * S, FOE_COLOR, function(p)
			Spells.fx(run, { t = "rise", p = p, r = 1.1 * S, c = color, e = book.element })
			run.Foes.hurtNear(run, p, 1.1 * S + 1, source, true)
		end)
	end
	if hand.id == "sky" then
		for i = 0, n - 1 do
			local off = if i == 0 then Vector3.zero else yaw(Vector3.new(2.4 * S, 0, 0), i / (n - 1) * TAU + casts)
			burstAt(floor + off, 0.9 + i * 0.12)
		end
		return
	end

	-- Where each spell starts and which way it goes.
	local flying = {}
	local function go(at: Vector3, d: Vector3, mirror: number, wait: number)
		if body.id == "beam" then
			local far = at + d * lines.path.reach * S
			local wall = Spells.wallHit(run, at, far, true)
			local stop = if wall then wall.Position else far
			local a, b = run.Foes.groundOf(run, at), run.Foes.groundOf(run, stop)
			Spells.fx(run, { t = "line", a = a, b = b, w = 0.9 * S, d = 0.8 + wait, c = FOE_COLOR })
			run.Foes.lob(run, foe, b, 0.8 + wait, 0.1, FOE_COLOR, function()
				Spells.fx(run, { t = "beam", a = at, b = stop, c = color })
				run.Foes.hurtLine(run, a, b, 0.45 * S + 1, source)
			end)
		elseif body.id == "strike" then
			for step = 1, math.max(2, body.steps) do
				burstAt(run.Foes.groundOf(run, at + d * step * 2.6 * S), 0.6 + wait + step * 0.22)
			end
		elseif #flying < Weaving.FOE_SHOTS then
			local wall = Spells.wallHit(run, centre, at, true)
			if wall then
				at = wall.Position - (at - centre).Unit * 0.5
			end
			table.insert(flying, { at, d, mirror, wait })
		end
	end
	local swing = if casts % 2 == 1 then -1 else 1
	for i = 0, n - 1 do
		local c = i - (n - 1) / 2
		local lean = swing * (if c < 0 then -1 else 1)
		local wait = i * hand.stagger
		if hand.id == "ring" then
			local d = yaw(dir, i / n * TAU + hand.turn * casts)
			go(centre + d * (foe.radius + 1), d, swing, wait)
		elseif hand.id == "surround" then
			-- Closing in from around the climber, farther out than their own.
			local d = yaw(dir, i / n * TAU + hand.turn * casts)
			local from = Vector3.new(target.X, origin.Y, target.Z) + d * 4.6 * S
			if WorldBuilder.inside(run.world, foe.room, from, 1) then
				go(from, -d, swing, 0.6 + wait)
			end
		elseif hand.id == "pair" or hand.id == "abreast" then
			go(origin + across * c * math.max(hand.width, 0.8) * S, dir, lean, wait)
		else
			local spread = if hand.id == "fan" then hand.spread else 0.2 * (n - 1)
			go(origin, if n > 1 then yaw(dir, -c / (n - 1) * spread) else dir, lean, wait)
		end
	end
	if #flying == 0 then
		return
	end
	local speed = math.clamp(body.speed * Weaving.FOE_SPEED, 4.5, 9) * S * (run.heatShots or 1)
	local life = math.min(5, lines.path.reach * 1.2 * S / speed)
	local radius = if body.id == "orb" then 1.4 elseif body.id == "blade" then 1.1 else 0.7
	local sent = {}
	for _, f in flying do
		local shot = Spells.newShot(run, nil, false, f[1], f[2], speed, life, radius, 1, nil, {}, color)
		shot.path = lines.path
		shot.mirror = f[3]
		shot.side = 0
		shot.low = run.world.origin.Y + LOW
		shot.home = centre
		shot.wait = if f[4] > 0 then f[4] else nil
		shot.from = foe
		shot.source = source
		table.insert(sent, { shot.id, f[1], shot.dir, f[3], f[4], false })
	end
	spellEvent:FireAllClients({
		k = "w",
		o = 0,
		foe = true,
		id = book.id,
		c = color,
		sp = speed,
		l = life,
		r = radius,
		pt = { false, false, false },
		y = run.world.origin.Y + LOW,
		hm = centre,
		e = book.element,
		shots = sent,
	})
end

-- Flying ----------------------------------------------------------------------------

local function near(run, shot, from: Vector3, to: Vector3, foe): number?
	local center = run.Foes.center(foe)
	local low, top = Spells.low(foe), Spells.top(foe)
	if shot.woven.lines.body.id ~= "blade" then
		return Spells.touch(from, to, center, foe.radius + shot.radius, low, top)
	end
	-- A blade is a wide edge across its flight.
	local ahead = flat(shot.dir)
	local across = Vector3.new(ahead.Z, 0, -ahead.X) * shot.half
	local reach = foe.radius + 0.3 * S
	return Spells.touch(from, to, center, reach, low, top) or Spells.touch(to - across, to + across, center, reach, low, top)
end

function Weaving.step(run, shot, dt: number)
	local ctx = shot.woven
	local climber = shot.owner
	local body = ctx.lines.body.id
	if shot.wait then
		shot.wait -= dt
		if shot.orbit then
			local at = handOf(climber)
			if not at then
				Spells.endShot(run, shot)
				return
			end
			shot.orbit += dt * ORBIT_SPEED
			shot.pos = at + Vector3.new(math.cos(shot.orbit), 0, math.sin(shot.orbit)) * ORBIT
			local sear = if (ctx.stats.orbit_heart or 0) > 0 then Bends.SEAR_HEART else Bends.SEAR
			for _, foe in run.foes do
				if foe.alive and foe.targetable and not shot.hit[foe.id] and near(run, shot, shot.pos, shot.pos, foe) then
					shot.hit[foe.id] = true
					local dir = flat(run.Foes.center(foe) - at)
					Spells.strike(run, climber, foe, shot.damage * sear, ctx.hit, shot.elements, dir, shot.pos, "shot", shot.color, true)
				end
			end
		end
		if shot.wait <= 0 then
			shot.wait = nil
			if shot.orbit then
				-- It leaves the circle for where its caster aims now.
				local at = handOf(climber) or shot.pos
				local aim = climber.aim or shot.dir
				local target = aimedAt(ctx, at, aim)
				local to = Vector3.new(target.X, math.max(target.Y + 3, at.Y + aim.Y * 10), target.Z) - shot.pos
				shot.dir = if to.Magnitude > 1 then to.Unit else flat(aim)
				shot.orbit = nil
				table.clear(shot.hit)
				turnRound(ctx, shot)
				spellEvent:FireAllClients({ k = "go", id = shot.id, p = shot.pos, d = shot.dir, l = shot.life })
			end
		end
		return
	end
	if shot.hanging then
		shot.age += dt
	end
	local was = shot.turned
	local from = shot.pos
	local to = from
	local home
	if not shot.hanging then
		local target
		home, target = bearings(ctx, shot)
		local homing = math.max(ctx.stats.homing or 0, shot.seeks or 0)
		if shot.seeks and not target then
			local foe = Spells.nearestFoe(run, from, SEEK, shot.hit)
			target = if foe then run.Foes.center(foe) else nil
		end
		to = Flight.fly(shot, dt, home, target, homing)
		if run.wind then
			to += run.wind * dt
		end
		if shot.turned and not was then
			onTurned(ctx, shot)
		end
		local swell = Bends.swell(ctx.stats, shot.age / shot.life)
		if swell > 1 then
			shot.radius = shot.baseRadius * swell
			shot.half = shot.radius * (1 + 0.12 * math.floor(ctx.stats.pierce or 0))
		end
		if not shot.bright and lensed(ctx, shot.pos) then
			shot.bright = true
			shot.damage *= LENS
			table.insert(run.brightened, shot.id)
		end
		Spells.leaveTrail(run, shot, dt)
	end
	local wall = Spells.wallHit(run, from, to)
	local stop = if wall then wall.Position else to
	local now = os.clock()
	local found = {}
	for _, foe in run.foes do
		if foe.alive and foe.targetable then
			local free
			if body == "orb" then
				free = (shot.again[foe.id] or 0) <= now
			else
				free = not shot.hit[foe.id]
			end
			local t = free and not Spells.doored(foe, from, stop) and near(run, shot, from, stop, foe)
			if t then
				table.insert(found, { t = t, foe = foe })
			end
		end
	end
	table.sort(found, function(a, b)
		return a.t < b.t
	end)
	for _, f in found do
		local foe = f.foe
		local fresh = not shot.hit[foe.id]
		shot.hit[foe.id] = true
		local at = from:Lerp(stop, f.t)
		local catch = foe.spec.catchShot
		if catch and fresh and catch(run, foe, shot, at) then
			shot.pos = at
			Spells.endShot(run, shot)
			return
		end
		Spells.strike(run, climber, foe, shot.damage, ctx.hit, shot.elements, shot.dir, at, "shot", shot.color)
		if body == "orb" or body == "blade" then
			shot.again[foe.id] = now + GRIND
			if not shot.finished then
				shot.finished = true
				finish(ctx, shot, at, foe)
			end
		elseif shot.pierce > 0 then
			shot.pierce -= 1
		else
			shot.pos = at
			Spells.endShot(run, shot)
			Spells.touchWorld(run, climber, from, at)
			finish(ctx, shot, at, foe)
			return
		end
	end
	Spells.meetsGlass(run, shot, from, stop)
	if Spells.hitsLantern(run, shot, from, stop) then
		Spells.endShot(run, shot)
		return
	end
	if not shot.hanging then
		Spells.touchWorld(run, climber, from, stop)
	end
	shot.pos = stop
	local over = shot.age >= shot.life
	if wall then
		if turnAtWall(ctx, shot, wall) then
			return
		end
		shot.walled = true
		over = true
	elseif home and shot.turned and (home - stop).Magnitude < 0.7 * S then
		over = true
	end
	if not over then
		return
	end
	if skipOn(ctx, shot) then
		spellEvent:FireAllClients({ k = "go", id = shot.id, p = shot.pos, d = shot.dir, s = shot.life })
		return
	end
	if (ctx.stats.linger or 0) > 0 and not shot.hanging and not shot.walled then
		shot.hanging = true
		shot.age = 0
		shot.life = 1.6
		table.clear(shot.hit)
		return
	end
	Spells.endShot(run, shot)
	if not shot.finished then
		finish(ctx, shot, stop, nil)
	end
end

-- Mines and pools on the floor.
function Weaving.stepGround(run, dt: number)
	local list = run.wovenGround
	if not list then
		return
	end
	for i = #list, 1, -1 do
		local g = list[i]
		local ctx = g.ctx
		g.left -= dt
		g.arm -= dt
		g.tick -= dt
		local function within(reach: number)
			local out = {}
			for _, foe in run.foes do
				if foe.alive and foe.targetable and (not foe.inert or foe.mark) then
					if Vector3.new(foe.position.X - g.at.X, 0, foe.position.Z - g.at.Z).Magnitude < reach + foe.radius then
						table.insert(out, foe)
					end
				end
			end
			return out
		end
		local done = g.left <= 0 or not ctx.climber.player.Parent
		if not done and g.mine then
			if g.arm <= 0 and #within(g.radius * 0.7) > 0 then
				Spells.fx(run, { t = "ring", p = g.at, r = g.radius, c = ctx.color })
				Spells.fx(run, { t = "burst", p = g.at + Vector3.new(0, 1.5, 0), c = ctx.color, n = 8 })
				for _, foe in within(g.radius) do
					local at = run.Foes.center(foe)
					Spells.strike(run, ctx.climber, foe, g.damage, ctx.hit, ctx.elements, flat(at - g.at), at, "ground", ctx.color, true)
				end
				done = true
			end
		elseif not done and g.tick <= 0 then
			g.tick = 0.4
			for _, foe in within(g.radius) do
				run.Foes.applyStatus(run, foe, ctx.hit, ctx.climber)
				run.Foes.damage(run, foe, g.damage, { owner = ctx.climber, cause = "ground", knockback = 0 })
			end
		end
		if done then
			table.remove(list, i)
			if g.left > 0 then
				Spells.fx(run, { t = "gone", n = g.id })
			end
		end
	end
end

function Weaving.clear(run)
	for _, g in run.wovenGround or {} do
		Spells.fx(run, { t = "gone", n = g.id })
	end
	run.wovenGround = {}
end

Spells.weaving = Weaving

return Weaving
