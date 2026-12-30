--!strict
--!native
-- The proving ground: a small flat arena where a woven spellbook is really
-- cast, at one large foe and at a pack of six.
--
-- The forge uses it to set a book's damage from what lands, and to throw
-- back books that would be weak or no fun (Shared/Forge). The spellbook
-- cards use it to show a book casting (client/BookPreview): with `show` on
-- it also keeps the marks, trails and bursts there are to draw.
--
-- Metres and seconds, seen from above. The caster stands at 0,0 and foes
-- come from +z. It follows server/Run/Weaving rule for rule, with the
-- walls eleven metres off: change one and change the other.

local Bends = require(script.Parent.Bends)
local Flight = require(script.Parent.Flight)
local Rng = require(script.Parent.Rng)
local Stats = require(script.Parent.Stats)
local Woven = require(script.Parent.Woven)

local Proving = {}

local TAU = math.pi * 2
local WALL = 11
local STEP = 1 / 30
Proving.STEP = STEP

export type Foe = {
	x: number,
	z: number,
	r: number,
	phase: number,
	flash: number,
	pullX: number,
	pullZ: number,
}
export type Shot = {
	x: number,
	z: number,
	a: number, -- heading, 0 is +z
	t: number,
	wait: number,
	life: number,
	speed: number,
	size: number,
	base: number, -- its size as it left the hand
	damage: number,
	mirror: number,
	pierce: number,
	bounce: number,
	hit: { [Foe]: boolean },
	again: { [Foe]: number },
	body: string,
	simple: boolean, -- flies straight, whatever the path says
	child: boolean,
	side: number,
	orbit: number?,
	alive: boolean,
	turned: boolean,
	ended: boolean,
	walled: boolean,
	hanging: boolean,
	trail: { { number } }?,
}
-- Something to draw: where, how long it has been there and how long it stays.
export type Mark = {
	k: string,
	x: number,
	z: number,
	x2: number?,
	z2: number?,
	points: { { number } }?,
	t: number,
	life: number,
	size: number,
}
export type Ground = {
	mine: boolean,
	x: number,
	z: number,
	r: number,
	t: number,
	life: number,
	damage: number,
	tick: number,
}
type Timer = { at: number, run: () -> () }
export type World = {
	book: any,
	lines: Woven.Lines,
	path: Flight.Path,
	home: boolean,
	boss: boolean,
	lone: boolean?,
	show: boolean,
	rng: Rng.Rng,
	s: { [string]: number },
	t: number,
	next: number,
	casts: number,
	held: number,
	shots: { Shot },
	timers: { Timer },
	ground: { Ground },
	marks: { Mark },
	foes: { Foe },
	dealt: number,
	hits: number,
	most: number,
	first: number?,
	aimX: number,
	aimZ: number,
}

local function gap(dx: number, dz: number): number
	return math.sqrt(dx * dx + dz * dz)
end

-- How far a point is from the segment a to b.
local function segment(ax: number, az: number, bx: number, bz: number, px: number, pz: number): number
	local dx, dz = bx - ax, bz - az
	local long = dx * dx + dz * dz
	local t = if long > 0 then math.clamp(((px - ax) * dx + (pz - az) * dz) / long, 0, 1) else 0
	return gap(ax + dx * t - px, az + dz * t - pz)
end

-- The numbers of a climber's stats the arena knows, with the book's own.
local KEYS = {
	"shots",
	"pierce",
	"bounce",
	"homing",
	"returning",
	"explosion",
	"split",
	"chain",
	"linger",
	"grow",
	"fork",
	"wave",
	"accel",
	"backshot",
	"side_shot",
	-- Rules from Shared/Bends.
	"melt",
	"swell",
	"backwards",
	"orbit_heart",
}
local SCALES = { "damage", "rate", "size", "range", "shot_speed" }

-- What critical strikes are worth on average. Hollow Crown: half are, and
-- the other half do nothing.
local function critical(stats: { [string]: number }): number
	local harder = stats.crit_damage or 2
	if (stats.hollow or 0) > 0 then
		return 0.5 * harder
	end
	return 1 + math.clamp(stats.crit or 0, 0, 1) * (harder - 1)
end

-- `scene` is "boss", "pack" or "lone"; `stats` are a climber's, or nil for none.
function Proving.new(book: any, scene: string, stats: { [string]: number }?, seed: number?, show: boolean?): World
	local rng = Rng.new(seed or 5)
	local s: { [string]: number } = {}
	local worn = if stats then Stats.forSpell(stats, book.effects) else book.effects
	for _, key in KEYS do
		s[key] = worn[key] or 0
	end
	for _, key in SCALES do
		s[key] = (stats and worn[key]) or 1
	end
	if stats then
		s.damage *= (stats.power or 1) * critical(stats)
	end
	local lines: Woven.Lines = Bends.lines(book.lines, s)
	local path = Flight.with(lines.path, s.wave > 0, s.accel > 0, s.returning > 0)
	local world: World = {
		book = book,
		lines = lines,
		path = path,
		home = Flight.goesHome(path),
		boss = scene == "boss",
		show = show == true,
		rng = rng,
		s = s,
		t = 0,
		next = 0.3,
		casts = 0,
		held = 0,
		shots = {},
		timers = {},
		ground = {},
		marks = {},
		foes = {},
		dealt = 0,
		hits = 0,
		most = 0,
		first = nil,
		aimX = 0,
		aimZ = 6,
	}
	local function foe(x: number, z: number, r: number)
		table.insert(world.foes, { x = x, z = z, r = r, phase = rng:float(0, TAU), flash = 0, pullX = 0, pullZ = 0 })
	end
	if world.boss then
		foe(0, 7, 1.1)
	elseif scene == "lone" then
		foe(0, 5, 0.35)
		world.lone = true
	else
		for _ = 1, 6 do
			foe(rng:float(-4, 4), rng:float(5, 9), 0.5)
		end
	end
	return world
end

local function foeStep(w: World, dt: number)
	if w.boss then
		local f = w.foes[1]
		f.flash = math.max(0, f.flash - dt * 5)
		f.x = math.sin(w.t * 1.4) * 2.4
		f.z = 7 + math.sin(w.t * 0.6) * 1.2
		return
	end
	if w.lone then
		-- One small foe, straight ahead, coming and going.
		local f = w.foes[1]
		f.flash = math.max(0, f.flash - dt * 5)
		f.x = math.sin(w.t * 0.9) * 0.5
		f.z = 5 + math.sin(w.t * 0.75) * 2.2
		return
	end
	-- The pack walks in, circles, then falls back and comes again.
	for _, f in w.foes do
		f.flash = math.max(0, f.flash - dt * 5)
		local d = math.max(0.01, gap(f.x, f.z))
		local cycle = (w.t * 0.22 + f.phase / TAU) % 1
		local want = if cycle < 0.7 then 2.6 else 7.5
		local pace = if cycle < 0.7 then 1.9 else 2.6
		local k = math.clamp(want - d, -1, 1) * pace
		local a = math.atan2(f.x, f.z)
		local seat = math.sin(f.phase) * 0.9
		f.x += f.x / d * k * dt + math.cos(a) * (seat - a) * 1.6 * dt + f.pullX * dt
		f.z += f.z / d * k * dt - math.sin(a) * (seat - a) * 1.6 * dt + f.pullZ * dt
		f.pullX *= 1 - 4 * dt
		f.pullZ *= 1 - 4 * dt
	end
end

local function nearest(w: World, x: number, z: number, range: number, skip: { [Foe]: any }?): Foe?
	local best: Foe? = nil
	local close = range
	for _, f in w.foes do
		if not (skip and skip[f]) then
			local d = gap(f.x - x, f.z - z)
			if d < close then
				best, close = f, d
			end
		end
	end
	return best
end

local function mark(w: World, m: Mark)
	if w.show then
		table.insert(w.marks, m)
	end
end

local function hit(w: World, f: Foe, damage: number, x: number, z: number, main: boolean)
	w.dealt += damage * w.s.damage
	w.hits += 1
	f.flash = 1
	w.first = w.first or w.t
	mark(w, { k = "hit", x = x, z = z, t = 0, life = 0.35, size = 0.5 })
	if not main then
		return
	end
	local chain = math.floor(w.s.chain)
	if chain > 0 then
		local skip = { [f] = true }
		local from = f
		for _ = 1, chain do
			local to = nearest(w, from.x, from.z, 6.3, skip)
			if not to then
				break
			end
			skip[to] = true
			mark(w, { k = "arc", x = from.x, z = from.z, x2 = to.x, z2 = to.z, t = 0, life = 0.18, size = 0.1 })
			hit(w, to, damage * 0.6, to.x, to.z, false)
			from = to
		end
	end
end

local function area(w: World, x: number, z: number, r: number, damage: number, skip: Foe?, main: boolean)
	for _, f in w.foes do
		if f ~= skip and gap(f.x - x, f.z - z) < r + f.r then
			hit(w, f, damage, f.x, f.z, main)
		end
	end
end

local function after(w: World, seconds: number, run: () -> ())
	table.insert(w.timers, { at = w.t + seconds, run = run })
end

local function traveller(w: World, x: number, z: number, a: number, damage: number, size: number, mirror: number): Shot
	local s, body = w.s, w.lines.body
	local slow = body.id == "orb"
	local long = if slow then 1 + 0.12 * s.pierce else 1
	local wide = body.size * s.size * size * (if slow or body.id == "beam" then 1 + 0.08 * s.pierce else 1)
	return {
		x = x,
		z = z,
		a = a,
		t = 0,
		wait = 0,
		life = Woven.life(w.lines) * long * s.range / s.shot_speed,
		speed = body.speed * s.shot_speed,
		size = wide,
		base = wide,
		damage = damage,
		mirror = mirror,
		pierce = math.floor(s.pierce),
		bounce = math.floor(s.bounce),
		hit = {},
		again = {},
		body = body.id,
		simple = false,
		child = false,
		side = 0,
		orbit = nil,
		alive = true,
		turned = false,
		ended = false,
		walled = false,
		hanging = false,
		trail = if w.show then {} else nil,
	}
end

-- Backwards Ink: the spell starts where it would have ended, coming home.
-- (Spells that close in from around a foe already come from out there.)
local function turnRound(w: World, s: Shot)
	if w.lines.hand.id == "surround" and w.s.melt <= 0 then
		return
	end
	local far = Bends.far(w.path, w.s)
	local sin, cos = math.sin(s.a), math.cos(s.a)
	local x, z = math.clamp(s.x + sin * far, -WALL, WALL), math.clamp(s.z + cos * far, -WALL, WALL)
	local gone = gap(x - s.x, z - s.z)
	s.a = if gone > 0.1 then math.atan2(s.x - x, s.z - z) else s.a + math.pi
	s.x, s.z = x, z
	s.life *= math.clamp(gone / far, 0.3, 1)
end

local function move(w: World, s: Shot, dt: number)
	if s.wait > 0 then
		s.wait -= dt
		if s.orbit then
			s.orbit += dt * 7
			s.x = math.cos(s.orbit) * 1.7
			s.z = math.sin(s.orbit) * 1.7
			if s.wait <= 0 then
				s.a = math.atan2(w.aimX - s.x, w.aimZ - s.z)
				table.clear(s.hit)
				if w.s.backwards > 0 then
					turnRound(w, s)
				end
			end
		end
		return
	end
	s.t += dt
	if s.hanging then
		return
	end
	local u = math.min(1, s.t / s.life)
	if not s.child then
		s.size = s.base * Bends.swell(w.s, u)
	end
	local pace, side, turn = 1, 0, 0
	if not s.simple then
		pace, side, turn = Flight.at(w.path, u, s.mirror)
	end
	local homeward = not s.simple and w.home and u > 0.5
	if homeward then
		if not s.turned then
			s.turned = true
			if w.path.hard then
				s.damage *= 1.4
			end
			table.clear(s.hit)
		end
		s.a += Flight.turnBack(Flight.between(s.a, math.atan2(-s.x, -s.z)), dt)
		side = 0
		if gap(s.x, s.z) < 0.7 then
			s.t = s.life
		end
	elseif w.s.homing > 0 then
		local f = nearest(w, s.x, s.z, 9, s.hit)
		if f then
			s.a += Flight.steer(Flight.between(s.a, math.atan2(f.x - s.x, f.z - s.z)), w.s.homing, dt)
		end
	end
	s.a += turn * dt / s.life
	local lean = side - s.side
	s.side = side
	local sin, cos = math.sin(s.a), math.cos(s.a)
	local go = s.speed * pace * dt
	s.x += sin * go + cos * lean
	s.z += cos * go - sin * lean
	if math.abs(s.x) > WALL or math.abs(s.z) > WALL then
		if s.bounce > 0 then
			s.bounce -= 1
			if math.abs(s.x) > WALL then
				s.a = -s.a
			else
				s.a = math.pi - s.a
			end
			s.x = math.clamp(s.x, -WALL, WALL)
			s.z = math.clamp(s.z, -WALL, WALL)
			s.t *= 0.55
			table.clear(s.hit)
		else
			s.walled = true
			s.t = s.life
		end
	end
end

-- A spell with a skip left turns to the nearest foe where it would end.
local function skipOn(w: World, s: Shot): boolean
	if s.bounce <= 0 or s.child or s.walled then
		return false
	end
	s.bounce = 0
	local f = nearest(w, s.x, s.z, 9)
	if not f then
		return false
	end
	s.a = math.atan2(f.x - s.x, f.z - s.z)
	s.t = 0
	s.side = 0
	s.life *= 0.5
	s.simple = true
	table.clear(s.hit)
	return true
end

-- The whole path at once, as points.
local function trace(w: World, s: Shot): { { number } }
	local points = { { s.x, s.z } }
	local dt = s.life / 40
	local left = 120
	while left > 0 do
		left -= 1
		move(w, s, dt)
		table.insert(points, { s.x, s.z })
		if s.t >= s.life then
			if skipOn(w, s) then
				dt = s.life / 20
			else
				break
			end
		end
	end
	return points
end

local function sparks(w: World, x: number, z: number, a: number, n: number, around: boolean, damage: number, size: number, struck: Foe?)
	for i = 0, n - 1 do
		local angle = if around then a + i / n * TAU else a + (i - (n - 1) / 2) * 0.65
		local c = traveller(w, x, z, angle, damage, 1, 1)
		c.body = "spark"
		c.child = true
		c.simple = true
		c.size = 0.2 * size
		c.speed = 13
		c.life = 0.34
		c.pierce = 0
		c.bounce = 0
		if struck then
			c.hit[struck] = true
		end
		table.insert(w.shots, c)
	end
end

local function finishAs(w: World, id: string, s: Shot, x: number, z: number, struck: Foe?, n: number, size: number, damage: number)
	if id == "none" then
		return
	elseif id == "burst" then
		area(w, x, z, size, damage * 0.5, struck, false)
		mark(w, { k = "burst", x = x, z = z, t = 0, life = 0.35, size = size })
	elseif id == "split" then
		sparks(w, x, z, s.a, n, false, damage * 0.4, w.s.size, struck)
	elseif id == "bloom" then
		after(w, 0.3, function()
			sparks(w, x, z, s.a, 5, true, damage * 0.4, w.s.size, nil)
		end)
	elseif id == "mine" or id == "pool" then
		local mine = id == "mine"
		if #w.ground >= 40 then
			table.remove(w.ground, 1)
		end
		table.insert(w.ground, {
			mine = mine,
			x = x,
			z = z,
			r = if mine then size else size * 0.95,
			t = 0,
			life = if mine then 3 else 2,
			damage = damage * (if mine then 0.9 else 0.16),
			tick = 0,
		})
	elseif id == "hop" then
		local skip: { [Foe]: boolean } = {}
		if struck then
			skip[struck] = true
		end
		local fx, fz = x, z
		for i = 1, n - 1 do
			local f = nearest(w, fx, fz, 6, skip)
			if not f then
				break
			end
			skip[f] = true
			local ax, az = fx, fz
			after(w, 0.1 * i, function()
				mark(w, { k = "arc", x = ax, z = az, x2 = f.x, z2 = f.z, t = 0, life = 0.2, size = 0.1 })
				hit(w, f, damage * 0.55, f.x, f.z, false)
			end)
			fx, fz = f.x, f.z
		end
	elseif id == "pull" then
		mark(w, { k = "pull", x = x, z = z, t = 0, life = 0.4, size = 3 })
		if not w.boss then
			for _, f in w.foes do
				local d = gap(f.x - x, f.z - z)
				if d < 3.6 and d > 0.2 then
					f.pullX = (x - f.x) * 3
					f.pullZ = (z - f.z) * 3
				end
			end
		end
	end
end

-- Where a spell ends: its book's ending, then what relics and glass add.
local function finish(w: World, s: Shot, x: number, z: number, struck: Foe?)
	if s.child then
		return
	end
	local ending = w.lines.ending
	local damage = s.damage * (if s.body == "strike" then 0.6 else 1)
	local size = ending.size * w.s.size
	finishAs(w, ending.id, s, x, z, struck, ending.n, size, damage)
	if w.s.explosion > 0 then
		finishAs(w, "burst", s, x, z, struck, 1, math.min(3.5, w.s.explosion), damage)
	end
	if w.s.split > 0 then
		finishAs(w, "split", s, x, z, struck, math.max(2, math.floor(w.s.split)), 1, damage * 1.1)
	end
	if w.s.fork > 0 then
		finishAs(w, "split", s, x, z, struck, 2, 1, damage * 1.4)
	end
end

-- Blades and orbs pass through foes, so their ending comes at the first.
local function finishOnce(w: World, s: Shot, f: Foe)
	if not s.ended and not s.child then
		s.ended = true
		finish(w, s, f.x, f.z, f)
	end
end

local function erupt(w: World, x: number, z: number, r: number, damage: number)
	mark(w, { k = "strike", x = x, z = z, t = 0, life = 0.4, size = r })
	area(w, x, z, r, damage, nil, true)
end

local function release(w: World, s: Shot)
	if w.s.backwards > 0 and s.wait <= 0 then
		turnRound(w, s)
	end
	if s.body == "beam" then
		local points = trace(w, s)
		local left = 2 + s.pierce
		s.size = s.base * Bends.burst(w.s)
		local struck: Foe? = nil
		local last = #points
		table.clear(s.hit)
		for i = 2, #points do
			local a, b = points[i - 1], points[i]
			for _, f in w.foes do
				if left > 0 and not s.hit[f] and segment(a[1], a[2], b[1], b[2], f.x, f.z) < f.r + s.size then
					s.hit[f] = true
					hit(w, f, s.damage, b[1], b[2], true)
					struck = f
					left -= 1
				end
			end
			if left <= 0 then
				last = i
				break
			end
		end
		if w.show then
			local seen = table.move(points, 1, last, 1, {})
			table.insert(w.marks, { k = "beam", x = s.x, z = s.z, points = seen, t = 0, life = 0.28, size = s.size })
		end
		finish(w, s, points[last][1], points[last][2], struck)
		if w.s.linger > 0 then
			finishAs(w, "mine", s, points[last][1], points[last][2], struck, 1, 1, s.damage * 0.6)
		end
		return
	end
	if s.body == "strike" then
		local points = trace(w, s)
		local steps = w.lines.body.steps + 1
		local n = steps + math.ceil(math.floor(w.s.pierce) / 2) + (if w.s.bounce > 0 then 1 else 0)
		-- The last step lands where you aim, or at the path's end.
		local far, close = #points, math.huge
		for i, p in points do
			local d = gap(p[1] - w.aimX, p[2] - w.aimZ)
			if d < close - 0.05 then
				far, close = i, d
			end
		end
		if close > 2.5 or w.s.backwards > 0 then
			far = #points
		end
		local grow = Bends.burst(w.s)
		for i = 1, n do
			local at = points[math.clamp(math.floor((far - 1) * i / steps + 1.5), 2, #points)]
			local wait = 0.22 / w.s.shot_speed + (i - 1) * 0.11
			mark(w, { k = "warn", x = at[1], z = at[2], t = 0, life = wait, size = s.size * grow })
			after(w, wait, function()
				erupt(w, at[1], at[2], s.size * grow, s.damage)
				if i == n then
					finish(w, s, at[1], at[2], nil)
				end
			end)
			if i == n and w.s.linger > 0 then
				after(w, wait + 0.65, function()
					erupt(w, at[1], at[2], s.size * grow, s.damage * 0.6)
				end)
			end
		end
		return
	end
	table.insert(w.shots, s)
end

-- How wide a falling spell lands, by what falls.
Proving.FALL = { spark = 0.55, blade = 0.9, orb = 1, beam = 0.6 }
function Proving.fallSize(body: Woven.Body): number
	return if body.id == "strike" then body.size elseif body.id == "blade" then body.size else (Proving.FALL :: any)[body.id]
end

Proving.SWING = 0.45 -- metres to the side

-- Where the spells of a falling cast land: metres ahead of the aim and to
-- its side, along the path at half its size, with the aim in the middle.
function Proving.falls(path: Flight.Path, count: number, mirror: number): { { number } }
	local reach = path.reach * 0.42
	local home = Flight.goesHome(path)
	local x, z, a, last = 0, 0, 0, 0
	local steps = 40
	local points = {}
	for i = 1, steps do
		local u = i / steps
		local pace, side, turn = Flight.at(path, u, mirror)
		if home and u > 0.5 then
			a = math.pi -- out, and back again a little to the side
			side = path.side * mirror * 1.1
		end
		a += turn / steps
		local lean = (side - last) * (if home and u > 0.5 then -1 else 1)
		last = side
		local go = reach * pace / steps * (if home then 2 else 1)
		z += math.cos(a) * go - math.sin(a) * lean
		x += math.sin(a) * go + math.cos(a) * lean
		points[i] = { z, x }
	end
	local out = {}
	local midZ, midX = 0, 0
	for i = 1, count do
		local p = points[math.clamp(math.floor((i - 0.5) / count * steps + 0.5), 1, steps)]
		out[i] = { p[1], p[2] }
		midZ += p[1] / count
		midX += p[2] / count
	end
	for _, p in out do
		p[1] -= midZ
		p[2] -= midX
	end
	return out
end

local function volley(w: World, damage: number, size: number, mirror: number)
	local hand = w.lines.hand
	local n, id, melted, grown = Bends.count(w.lines, w.s)
	damage *= melted
	size *= grown
	local a = math.atan2(w.aimX, w.aimZ)
	local fx, fz = math.sin(a), math.cos(a)
	local sx, sz = math.cos(a), -math.sin(a)
	if id == "sky" then
		-- Falling spells land along the path's own shape, laid over the aim.
		-- What would carry a flying spell further makes one more fall.
		local count = n + (if w.s.pierce > 0 then 1 else 0) + (if w.s.bounce > 0 then 1 else 0)
		local r = Proving.fallSize(w.lines.body) * w.s.size * size * Bends.burst(w.s)
		for i, at in Proving.falls(w.path, count, mirror) do
			local x, z = w.aimX + fx * at[1] + sx * at[2], w.aimZ + fz * at[1] + sz * at[2]
			if w.s.homing > 0 then
				local f = nearest(w, x, z, 3)
				if f then
					x += (f.x - x) * 0.7
					z += (f.z - z) * 0.7
				end
			end
			local wait = 0.32 / w.s.shot_speed + (i - 1) * (hand.stagger + 0.07)
			mark(w, { k = "fall", x = x, z = z, t = 0, life = wait, size = r })
			after(w, wait, function()
				local s = traveller(w, x, z, a, damage, size, mirror)
				s.body = "strike"
				erupt(w, x, z, r, damage)
				finish(w, s, x, z, nil)
			end)
		end
		return
	end
	-- A swinging rhythm casts from one side, then the other.
	local swing = if w.lines.rhythm.id == "swing" then mirror * Proving.SWING else 0
	fx, fz = fx + sx * swing / 0.6, fz + sz * swing / 0.6
	local function go(x: number, z: number, angle: number, lean: number, delay: number, change: ((Shot) -> ())?)
		local s = traveller(w, x, z, angle, damage, size, lean)
		if change then
			change(s)
		end
		if delay > 0 then
			after(w, delay, function()
				release(w, s)
			end)
		else
			release(w, s)
		end
	end
	for i = 0, n - 1 do
		local c = i - (n - 1) / 2
		local delay = i * hand.stagger
		local lean = mirror * (if n > 1 and c < 0 then -1 else 1)
		if id == "palm" or id == "fan" then
			local spread = if id == "fan" then hand.spread else 0.16 * (n - 1)
			go(fx * 0.6, fz * 0.6, a + (if n > 1 then c / (n - 1) * spread else 0), lean, delay)
		elseif id == "pair" or id == "abreast" then
			go(fx * 0.6 + sx * c * hand.width, fz * 0.6 + sz * c * hand.width, a, lean, delay)
		elseif id == "ring" then
			go(0, 0, a + i / n * TAU + hand.turn * w.casts, mirror, delay)
		elseif id == "halo" then
			local wait = hand.wait + delay
			local start = i / n * TAU + w.t * 3
			if w.lines.body.id == "beam" or w.lines.body.id == "strike" then
				-- Lights circle first; what they cast leaves from where they are.
				after(w, wait, function()
					local k = start + wait * 7
					local x, z = math.cos(k) * 1.7, math.sin(k) * 1.7
					release(w, traveller(w, x, z, math.atan2(w.aimX - x, w.aimZ - z), damage, size, lean))
				end)
			else
				go(0, 0, a, lean, 0, function(s)
					s.wait = wait
					s.orbit = start
				end)
			end
		else
			local k = i / n * TAU + hand.turn * w.casts
			local x, z = w.aimX + math.cos(k) * hand.radius, w.aimZ + math.sin(k) * hand.radius
			go(x, z, math.atan2(w.aimX - x, w.aimZ - z), mirror, delay + 0.12, function(s)
				s.life *= math.min(1, hand.radius * 1.9 / w.lines.path.reach)
			end)
		end
	end
	if w.s.backshot > 0 then
		go(-fx * 0.6, -fz * 0.6, a + math.pi, mirror, 0)
	end
	if w.s.side_shot > 0 then
		go(0, 0, a + math.pi / 2, mirror, 0)
		go(0, 0, a - math.pi / 2, mirror, 0)
	end
end

local function cast(w: World)
	local rhythm = w.lines.rhythm
	w.casts += 1
	local damage, size, mirror = Woven.beat(rhythm, w.casts)
	volley(w, damage, size, mirror)
	if rhythm.id == "flurry" then
		for i = 2, rhythm.n do
			after(w, rhythm.gap * (i - 1), function()
				volley(w, damage, size, mirror)
			end)
		end
	end
	w.next = w.t + w.book.cooldown * Woven.build(rhythm, w.held) / w.s.rate
	w.held += 1
end

local function strikes(w: World, s: Shot, px: number, pz: number)
	local waiting = s.wait > 0
	local slow = s.body == "orb"
	for _, f in w.foes do
		if slow then
			if (s.again[f] or 0) > w.t then
				continue
			end
		elseif s.hit[f] then
			continue
		end
		local near
		if s.body == "blade" then
			local half = s.size * (1 + 0.12 * w.s.pierce)
			local cx, cz = math.cos(s.a) * half, -math.sin(s.a) * half
			near = segment(s.x - cx, s.z - cz, s.x + cx, s.z + cz, f.x, f.z) < f.r + 0.3 or segment(px, pz, s.x, s.z, f.x, f.z) < f.r + 0.3
		else
			near = segment(px, pz, s.x, s.z, f.x, f.z) < f.r + s.size
		end
		if not near then
			continue
		end
		s.hit[f] = true
		hit(w, f, s.damage * (if waiting then (if w.s.orbit_heart > 0 then Bends.SEAR_HEART else Bends.SEAR) else 1), f.x, f.z, true)
		if slow then
			s.again[f] = w.t + 0.32
			finishOnce(w, s, f)
		elseif s.body == "blade" or waiting then
			if not waiting then
				finishOnce(w, s, f)
			end
		elseif s.pierce > 0 then
			s.pierce -= 1
		else
			s.alive = false
			finish(w, s, s.x, s.z, f)
			return
		end
	end
end

function Proving.step(w: World, dt: number)
	w.t += dt
	foeStep(w, dt)
	local target = nearest(w, 0, 0, 99)
	if target then
		local k = math.min(1, dt * 9)
		w.aimX += (target.x - w.aimX) * k
		w.aimZ += (target.z - w.aimZ) * k
	end
	if w.t >= w.next then
		cast(w)
	end
	local waiting: { Timer } = {}
	local due = w.timers
	w.timers = waiting
	for _, timer in due do
		if timer.at <= w.t then
			timer.run()
		else
			table.insert(w.timers, timer)
		end
	end
	local flying = w.shots
	w.shots = {}
	for _, s in flying do
		local px, pz = s.x, s.z
		move(w, s, dt)
		local trail = s.trail
		if trail then
			table.insert(trail, { s.x, s.z })
			if #trail > 12 then
				table.remove(trail, 1)
			end
		end
		strikes(w, s, px, pz)
		if s.alive and s.t >= s.life and not skipOn(w, s) then
			if w.s.linger > 0 and not s.child and not s.hanging then
				s.hanging = true
				s.life = s.t + 1.6
				table.clear(s.hit)
			else
				s.alive = false
				if not s.child and not s.ended then
					finish(w, s, s.x, s.z, nil)
				end
			end
		end
		if s.alive then
			table.insert(w.shots, s)
		end
	end
	w.most = math.max(w.most, #w.shots)
	for i = #w.ground, 1, -1 do
		local g = w.ground[i]
		g.t += dt
		if g.mine then
			if g.t > 0.25 and nearest(w, g.x, g.z, g.r * 0.7 + 0.5) then
				area(w, g.x, g.z, g.r, g.damage, nil, false)
				mark(w, { k = "burst", x = g.x, z = g.z, t = 0, life = 0.35, size = g.r })
				g.t = g.life
			end
		else
			g.tick -= dt
			if g.tick <= 0 then
				g.tick = 0.4
				area(w, g.x, g.z, g.r, g.damage, nil, false)
			end
		end
		if g.t >= g.life then
			table.remove(w.ground, i)
		end
	end
	if w.show then
		for i = #w.marks, 1, -1 do
			local m = w.marks[i]
			m.t += dt
			if m.t >= m.life then
				table.remove(w.marks, i)
			end
		end
	end
end

export type Result = { damage: number, hits: number, first: number, most: number }

-- What a book deals a second in one scene, at the damage it carries.
function Proving.measure(book: any, scene: string, stats: { [string]: number }?, seconds: number, seed: number?): Result
	local w = Proving.new(book, scene, stats, seed)
	for _ = 1, math.floor(seconds / STEP) do
		Proving.step(w, STEP)
	end
	return { damage = w.dealt * book.damage / seconds, hits = w.hits / seconds, first = w.first or 99, most = w.most }
end

return Proving
