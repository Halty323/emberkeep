--!nonstrict
-- Who lives under the Observatory's dome, where everyone jumps high and
-- falls slowly (Run/Stages):
--
--   Star Moth       a swarm that hangs in figures overhead, and falls out of
--                   them all at once. Down, it needs a moment to get up
--   Lensman         burns a line of light from lens to lens. Jump it, or
--                   break a lens while it burns: then it turns on him
--   Orrery          its planets stop whatever comes from their side. Shoot
--                   between them, crack them, or strike from above
--   The Astronomer  draws a figure of stars on the floor and joins them with
--                   light. Break her stars first, or be in the air. Near the
--                   end she pulls down the moon. Learned: a second figure
--                   over the first

return function(Foes, Spells, Party, WorldBuilder)
	local S = Foes.S
	local dist2 = Foes.dist2
	local Decor = require(script.Parent.Parent.Decor)
	local kinds = {}

	local Common = require(script.Parent.Common)(Foes, Spells, Party, WorldBuilder)
	local flat = Common.flat
	local word = Common.word
	local announce = Common.announce
	local fan = Common.fan
	local circle = Common.circle
	local openTo = Common.openTo
	local reachOf = Common.reachOf
	local showHealth = Common.showHealth
	local daze = Common.daze
	local shaken = Common.shaken

	local GOLD = Color3.fromHex("ffd27a")
	local STAR = Color3.fromHex("cfe0ff")
	local LIGHT = Color3.fromHex("ffe9b0")
	local MOON = Color3.fromHex("e8ecf8")

	-- A strip of light just over the floor. It is a part, as it lasts.
	local function strip(run, a: Vector3, b: Vector3, wide: number, color: Color3, clear: number): BasePart
		local long = (b - a).Magnitude
		local mid = (a + b) / 2 + Vector3.new(0, 0.5, 0)
		local p = Decor.bit(
			run.hazardFolder,
			"Starlight",
			Vector3.new(wide, 0.25, math.max(0.5, long)),
			CFrame.lookAt(mid, mid + (if long > 0.1 then b - a else Vector3.new(0, 0, 1))),
			color,
			Enum.Material.Neon
		)
		p.Transparency = clear
		p.CastShadow = false
		return p
	end

	-- Star Moth ----------------------------------------------------------------------
	-- The eldest of a room's moths chooses the figure; every moth has a place
	-- in it.

	local HIGH, FALLS, WARNED, RESTS = 11, 0.22, 0.85, 1.9
	local FIGURES = {
		function(i: number, n: number, aim: Vector3): Vector3 -- a line across the way
			return aim:Cross(Vector3.yAxis) * (i - (n + 1) / 2) * 2.3 * S
		end,
		function(i: number, n: number, aim: Vector3): Vector3 -- a ring, and one in the middle
			return if i == 1 then Vector3.zero else Spells.yaw(aim, (i - 2) * math.pi * 2 / math.max(1, n - 1)) * 2.9 * S
		end,
		function(i: number, _n: number, aim: Vector3): Vector3 -- an arrow
			local row = math.floor(i / 2)
			local side = if i % 2 == 0 then 1 else -1
			return -aim * row * 1.7 * S + aim:Cross(Vector3.yAxis) * side * row * 1.6 * S
		end,
	}

	kinds.star_moth = {
		setup = function(_run, foe)
			foe.lift = 7
			foe.contact = false
			foe.mode = "hover"
			foe.timer = foe.rng:float(1.4, 2.4)
		end,
		behave = function(run, foe, dt, c)
			if foe.mode == "rest" then
				foe.wait -= dt
				if foe.wait <= 0 then
					foe.mode = "hover"
				end
				return Vector3.zero
			elseif foe.mode == "fall" then
				foe.wait -= dt
				foe.lift = math.max(0, HIGH * foe.wait / FALLS)
				if foe.wait <= 0 then
					foe.lift = 0
					foe.mode, foe.wait = "rest", RESTS
					Spells.fx(run, { t = "land", p = foe.position, r = 1.15 * S, c = STAR })
					Spells.fx(run, { t = "burst", p = foe.position + Vector3.new(0, 1, 0), c = STAR, n = 8 })
					Foes.hurtNear(run, foe.position, 1.15 * S, "a Star Moth")
				end
				return Vector3.zero
			elseif foe.mode == "form" then
				foe.lift = math.min(HIGH, foe.lift + dt * 9)
				foe.wait -= dt
				local to = flat(foe.slot - foe.position)
				if to.Magnitude < 1.2 or foe.wait <= 0 then
					foe.mode, foe.wait = "fall", FALLS
					foe.position = Foes.groundOf(run, foe.position)
					Foes.windup(run, foe, WARNED, 1.15 * S, STAR, function() end)
					return Vector3.zero
				end
				return to.Unit * 2
			end
			foe.lift += math.clamp(6.5 - foe.lift, -6 * dt, 6 * dt)
			if not c.to then
				return Vector3.zero
			end
			if foe.timer <= 0 then
				-- Whoever is first calls all the others in.
				local swarm = { foe }
				for _, other in run.foes do
					if other ~= foe and other.alive and other.kind == "star_moth" and other.room == foe.room and other.mode == "hover" then
						table.insert(swarm, other)
					end
				end
				foe.room.figure = (foe.room.figure or foe.rng:int(0, 2)) + 1
				local shape = FIGURES[foe.room.figure % #FIGURES + 1]
				for i, moth in swarm do
					local slot = c.to + shape(i, #swarm, c.dir)
					moth.slot = if WorldBuilder.inside(run.world, foe.room, slot, 1.5) then slot else c.to
					moth.mode, moth.wait = "form", 1.5
					moth.timer = 4.2 + 0.4 * i
				end
			end
			local side = if foe.id % 2 == 0 then 1 else -1
			local out = if c.dist > 4 * S then c.dir * 0.8 elseif c.dist < 2.6 * S then -c.dir * 0.6 else Vector3.zero
			return out + c.dir:Cross(Vector3.yAxis) * side * 0.7
		end,
		damageScale = function(_run, foe)
			return if foe.mode == "rest" then 1.5 else 1
		end,
	}

	-- Lensman ------------------------------------------------------------------------------

	local AIMS, BURNS = 1.15, 1.3
	local LENSES = 2

	local function lensesOf(foe): { any }
		local list = {}
		for _, lens in foe.lenses do
			if lens.alive then
				table.insert(list, lens)
			end
		end
		return list
	end

	local function plant(run, foe, near: Vector3)
		local start = foe.rng:float(0, math.pi * 2)
		for i = 0, 7 do
			local at = near + Spells.yaw(Vector3.new(4.2 * S, 0, 0), start + i * math.pi / 4)
			local free = openTo(run, foe.room, at, 2.5)
			for _, lens in lensesOf(foe) do
				free = free and dist2(lens.position, at) > 4 * S
			end
			if free then
				local lens = Foes.spawn(run, "lens", foe.room, at, { summoned = true })
				lens.keeper = foe
				table.insert(foe.lenses, lens)
				Spells.fx(run, { t = "ring", p = lens.position, r = 1 * S, c = LIGHT, s = "rise_glass" })
				return
			end
		end
	end

	-- From him to each lens in turn, and on to the wall.
	local function path(run, foe, aim: Vector3): { Vector3 }
		local points = { foe.position }
		for _, lens in lensesOf(foe) do
			table.insert(points, lens.position)
		end
		local from = points[#points]
		local to = flat(aim - from)
		local dir = if to.Magnitude > 0.5 then to.Unit else foe.facing
		table.insert(points, from + dir * reachOf(run, foe.room, from, dir, 13 * S))
		return points
	end

	local function douse(foe)
		foe.beam = nil
		for _, p in foe.strips or {} do
			p:Destroy()
		end
		foe.strips = nil
	end

	local function backfire(run, foe)
		douse(foe)
		foe.dazedUntil = os.clock() + 2.2
		foe.windup, foe.onWindup = 0, nil
		word(run, foe, "It turned on him!", GOLD)
		Spells.fx(run, { t = "burst", p = Foes.center(foe), c = LIGHT, n = 18, s = "reaction" })
		Foes.damage(run, foe, foe.maxHp * 0.35, { owner = foe.lastHitBy, cause = "reaction" })
	end

	kinds.lensman = {
		setup = function(_run, foe)
			foe.lenses = {}
			foe.timer = 1.8
			foe.sets = 0.2
		end,
		behave = function(run, foe, dt, c)
			if not c.to then
				return Vector3.zero
			end
			foe.sets -= dt
			if foe.sets <= 0 and not foe.beam and #lensesOf(foe) < LENSES then
				foe.sets = if #foe.lenses < LENSES then 0.6 else 5
				plant(run, foe, c.to)
			end
			if foe.beam then
				return Vector3.zero
			end
			if foe.timer <= 0 and #lensesOf(foe) > 0 then
				foe.timer = 5.2
				foe.beam = { age = 0, points = path(run, foe, c.to), lit = false }
				foe.strips = {}
				for i = 1, #foe.beam.points - 1 do
					table.insert(foe.strips, strip(run, foe.beam.points[i], foe.beam.points[i + 1], 0.5, LIGHT, 0.55))
				end
				Foes.windup(run, foe, AIMS, foe.radius + 1, LIGHT, function() end)
				return Vector3.zero
			end
			return Foes.keepAway(c, 7, 4.5, 0.7)
		end,
		after = function(run, foe, dt)
			local beam = foe.beam
			if not beam then
				return
			end
			if foe.frozenUntil > os.clock() then
				douse(foe)
				return
			end
			beam.age += dt
			if beam.age < AIMS then
				return
			end
			if not beam.lit then
				beam.lit = true
				for _, p in foe.strips do
					p.Size = Vector3.new(1.5, 1, p.Size.Z)
					p.Transparency = 0.1
				end
				Spells.fx(run, { t = "ring", p = foe.position, r = 1.5 * S, c = LIGHT, s = "ember" })
			end
			for i = 1, #beam.points - 1 do
				Foes.hurtLine(run, beam.points[i], beam.points[i + 1], 1.7, "a Lensman's light", true)
			end
			if beam.age > AIMS + BURNS then
				douse(foe)
			end
		end,
		onDeath = function(run, foe)
			douse(foe)
			for _, lens in lensesOf(foe) do
				lens.keeper = nil
				Foes.banish(run, lens)
			end
		end,
	}

	kinds.lens = {
		moves = false,
		turns = false,
		onHit = function(_run, foe)
			showHealth(foe)
		end,
		onDeath = function(run, foe)
			Spells.fx(run, { t = "burst", p = Foes.center(foe), c = LIGHT, n = 14, s = "rise_glass" })
			local keeper = foe.keeper
			if keeper and keeper.alive and keeper.beam then
				keeper.lastHitBy = foe.lastHitBy
				backfire(run, keeper)
			end
		end,
	}

	-- Orrery ----------------------------------------------------------------------------------

	local PLANETS = { "d8905a", "8ab8d8", "b8d88a" }
	local COVERS = math.rad(34) -- each planet, to either side
	local CRACKS = 2 -- hits
	local NEAR, WIDE = 1.35, 3.1 -- in studs, times its radius

	local function planetAngle(foe, i: number): number
		return foe.spun + (i - 1) * math.pi * 2 / #PLANETS
	end

	kinds.orrery = {
		turns = false,
		body = function(foe)
			foe.planets = {}
			for i, hex in PLANETS do
				local size = foe.radius * (0.75 + 0.1 * i)
				local part, entry = Foes.addPiece(
					foe,
					"Planet",
					Vector3.one * size,
					Color3.fromHex(hex),
					Enum.Material.Marble,
					0,
					CFrame.identity,
					{ shape = Enum.PartType.Ball }
				)
				foe.planets[i] = { part = part, entry = entry, hits = CRACKS, color = Color3.fromHex(hex) }
			end
			foe.spun = 0
			foe.wide = foe.radius * NEAR + 0.6
			-- Until it notices anyone they stand still about it.
			for i, planet in foe.planets do
				local a = planetAngle(foe, i)
				planet.entry.offset = CFrame.new(math.cos(a) * foe.wide, 0, math.sin(a) * foe.wide)
			end
		end,
		setup = function(_run, foe)
			foe.lift = 1
			foe.timer = foe.rng:float(2, 3)
			foe.mends = 7
		end,
		behave = function(run, foe, _dt, c)
			if not c.to then
				return Vector3.zero
			end
			if foe.timer <= 0 and c.dist < 5 * S then
				foe.timer = 4.4
				Foes.windup(run, foe, 0.75, foe.radius * WIDE + 2.5, STAR, function()
					foe.opens = 1.5
				end)
				return Vector3.zero
			end
			return if c.dist > 1.8 * S then c.dir * 0.9 else Vector3.zero
		end,
		after = function(run, foe, dt)
			local flung = foe.opens and foe.opens > 0
			if flung then
				foe.opens -= dt
			end
			foe.spun += dt * (if flung then 4.6 else 1.5)
			local want = foe.radius * (if flung then WIDE else NEAR) + 0.6
			foe.wide += math.clamp(want - foe.wide, -9 * dt, 9 * dt)
			local whole = 0
			for i, planet in foe.planets do
				if planet.hits > 0 then
					whole += 1
					local a = planetAngle(foe, i)
					local off = Vector3.new(math.cos(a), 0, math.sin(a)) * foe.wide
					-- Its pieces turn with the body: this one goes its own way.
					planet.entry.world = CFrame.new(Foes.center(foe) + off + Vector3.new(0, math.sin(a * 2) * 0.5, 0))
					if foe.wide > foe.radius * 1.9 then
						Foes.hurtNear(run, foe.position + off, 1.9, "an Orrery's planet")
					end
				end
			end
			if whole < #foe.planets then
				foe.mends -= dt
				if foe.mends <= 0 then
					foe.mends = 7
					for _, planet in foe.planets do
						if planet.hits <= 0 then
							planet.hits = CRACKS
							planet.entry.base = 0
							planet.part.Transparency = 0
							break
						end
					end
				end
			end
		end,
		damageScale = function(run, foe, info)
			if not info.dir or info.cause == "dot" or info.cause == "blast" or info.dir.Y < -0.55 then
				return 1
			end
			local from = -flat(info.dir)
			if from.Magnitude < 0.05 then
				return 1
			end
			local came = math.atan2(from.Z, from.X)
			for i, planet in foe.planets do
				if planet.hits > 0 then
					local off = (came - planetAngle(foe, i) + math.pi) % (2 * math.pi) - math.pi
					if math.abs(off) < COVERS then
						planet.hits -= 1
						if planet.hits <= 0 then
							planet.entry.base = 1
							planet.part.Transparency = 1
							foe.mends = 7
							local at = planet.part.CFrame.Position
							Spells.fx(run, { t = "burst", p = at, c = planet.color, n = 12, s = "crack" })
						end
						return 0
					end
				end
			end
			return 1
		end,
	}

	-- The Astronomer ------------------------------------------------------------------------------

	-- Points of a figure (in steps of its size) and which are joined.
	local CONSTELLATIONS = {
		{
			name = "The Lantern",
			points = { { 0, -1 }, { 0.75, -0.3 }, { 0.55, 0.8 }, { -0.55, 0.8 }, { -0.75, -0.3 } },
			joins = { { 1, 2 }, { 2, 3 }, { 3, 4 }, { 4, 5 }, { 5, 1 } },
		},
		{
			name = "The Key",
			points = { { -1, 0 }, { -0.35, 0.55 }, { -0.35, -0.55 }, { 0.2, 0 }, { 1.1, 0 }, { 0.8, 0.65 } },
			joins = { { 1, 2 }, { 1, 3 }, { 2, 4 }, { 3, 4 }, { 4, 5 }, { 5, 6 } },
		},
		{
			name = "The Moth",
			points = { { 0, 0 }, { 0.95, -0.7 }, { 0.8, 0.6 }, { -0.95, -0.7 }, { -0.8, 0.6 } },
			joins = { { 1, 2 }, { 2, 3 }, { 3, 1 }, { 1, 4 }, { 4, 5 }, { 5, 1 } },
		},
		{
			name = "The Crown",
			points = { { -1, 0.6 }, { -0.8, -0.6 }, { -0.25, 0.1 }, { 0.25, -0.8 }, { 0.7, 0.1 }, { 1.05, -0.5 } },
			joins = { { 1, 2 }, { 2, 3 }, { 3, 4 }, { 4, 5 }, { 5, 6 }, { 6, 1 } },
		},
	}
	local SPAN = 4.4 * S
	local DRAWN, BURN = 2.7, 1.2 -- seconds to break it, and seconds of light
	local BREAKS = 3 -- stars broken, and she loses her place
	local MOON_REACH = 3.4 * S

	local function wipe(run, foe, figure)
		for _, line in figure.lines do
			line.part:Destroy()
		end
		for _, star in figure.stars do
			if star.alive then
				star.keeper = nil
				Foes.banish(run, star)
			end
		end
		local index = table.find(foe.figures, figure)
		if index then
			table.remove(foe.figures, index)
		end
	end

	local function draw(run, foe, at: Vector3)
		foe.turn += 1
		local shape = CONSTELLATIONS[(foe.turn + foe.first) % #CONSTELLATIONS + 1]
		local turn = foe.rng:float(0, math.pi * 2)
		local figure = { age = 0, stars = {}, lines = {}, lit = false }
		for i, p in shape.points do
			local spot = at + Spells.yaw(Vector3.new(p[1], 0, p[2]) * SPAN, turn)
			spot = WorldBuilder.clearNear(run.world, foe.room, spot, 1.5)
			local star = Foes.spawn(run, "star_point", foe.room, spot, { summoned = true })
			star.keeper = foe
			figure.stars[i] = star
		end
		for _, join in shape.joins do
			local a, b = figure.stars[join[1]], figure.stars[join[2]]
			table.insert(figure.lines, { a = a, b = b, part = strip(run, a.position, b.position, 0.4, STAR, 0.6) })
		end
		table.insert(foe.figures, figure)
		word(run, foe, shape.name, STAR)
		Spells.fx(run, { t = "ring", p = foe.position, r = 3 * S, c = STAR, s = "conjure" })
	end

	local function stepFigures(run, foe, dt: number)
		for _, figure in table.clone(foe.figures) do
			figure.age += dt
			for i = #figure.lines, 1, -1 do
				local line = figure.lines[i]
				if not line.a.alive or not line.b.alive then
					line.part:Destroy()
					table.remove(figure.lines, i)
				end
			end
			if #figure.lines == 0 then
				wipe(run, foe, figure)
				continue
			end
			if figure.age >= DRAWN then
				if not figure.lit then
					figure.lit = true
					for _, line in figure.lines do
						line.part.Size = Vector3.new(1.6, 1.1, line.part.Size.Z)
						line.part.Transparency = 0.05
						line.part.Color = LIGHT
					end
					Spells.fx(run, { t = "shake", m = 0.15, p = foe.position })
				end
				for _, line in figure.lines do
					Foes.hurtLine(run, line.a.position, line.b.position, 1.8, "the Astronomer's figure", true)
				end
			elseif figure.age > DRAWN - 0.8 and not figure.warned then
				figure.warned = true
				for _, line in figure.lines do
					line.part.Transparency = 0.25
					line.part.Size = Vector3.new(0.9, 0.3, line.part.Size.Z)
				end
			end
			if figure.age > DRAWN + BURN then
				wipe(run, foe, figure)
			end
		end
	end

	local function moonfall(run, foe, c)
		foe.moons = (foe.moons or 0) + 1
		local at = Foes.groundOf(run, c.to)
		local time = 2.3
		announce(run, "She pulls down the moon", "Get out from under it, then jump what comes after.")
		local moon = Decor.bit(
			run.hazardFolder,
			"Moon",
			Vector3.one * MOON_REACH * 1.5,
			CFrame.new(at + Vector3.new(0, 34, 0)),
			MOON,
			Enum.Material.Slate
		)
		moon.Shape = Enum.PartType.Ball
		moon.Transparency = 0
		foe.moon = { part = moon, at = at, age = 0, time = time }
		Foes.lob(run, foe, at, time, MOON_REACH, MOON, function(p)
			Spells.fx(run, { t = "land", p = p, r = MOON_REACH, c = MOON, s = "blast" })
			Spells.fx(run, { t = "shake", m = 0.6, p = p })
			Foes.hurtNear(run, p, MOON_REACH, "the moon")
			Foes.wave(run, foe, p, 5.5 * S, 14 * S, "the moon", MOON)
		end)
	end

	kinds.astronomer = {
		setup = function(_run, foe)
			foe.dazed, foe.turn, foe.first, foe.broken = 0, 0, foe.rng:int(0, 3), 0
			foe.figures = {}
			foe.draws, foe.shoot, foe.moonAt = 1.4, 2.6, 4
		end,
		behave = function(run, foe, dt, c)
			if foe.dazed > 0 then
				foe.dazed -= dt
				return Vector3.zero
			end
			if not c.to then
				return Vector3.zero
			end
			local low = foe.hp < foe.maxHp * 0.4
			foe.draws -= dt
			foe.shoot -= dt
			if low then
				foe.moonAt -= dt
				if foe.moonAt <= 0 then
					foe.moonAt = 11
					foe.draws = math.max(foe.draws, 2.6)
					Foes.windup(run, foe, 0.5, foe.radius + 2, MOON, function()
						if c.to then
							moonfall(run, foe, c)
						end
					end)
					return Vector3.zero
				end
			end
			if foe.draws <= 0 and #foe.figures == 0 then
				foe.draws = 5.2
				Foes.windup(run, foe, 0.45, foe.radius + 2, STAR, function()
					draw(run, foe, c.to)
					if foe.learned and foe.turn >= 2 then
						foe.again = 1.1
					end
				end)
				return Vector3.zero
			end
			if foe.shoot <= 0 then
				-- Falling stars, or a handful thrown.
				foe.shoot = if low then 2 else 2.6
				foe.odd = not foe.odd
				if foe.odd then
					local start = foe.rng:float(0, math.pi * 2)
					for i = 0, 2 do
						local at = if i == 0 then c.to else c.to + Spells.yaw(Vector3.new(2.6 * S, 0, 0), start + i * math.pi)
						if WorldBuilder.inside(run.world, foe.room, at, 1) then
							Foes.lob(run, foe, Foes.groundOf(run, at), 1 + i * 0.25, 1.1 * S, STAR, function(p)
								Spells.fx(run, { t = "land", p = p, r = 1.1 * S, c = STAR, s = "blast" })
								Foes.hurtNear(run, p, 1.1 * S, "a falling star")
							end)
						end
					end
				else
					Foes.windup(run, foe, 0.5, foe.radius + 1, STAR, function()
						fan(run, foe, c, 5, 0.9)
					end)
					return Vector3.zero
				end
			end
			return circle(foe, c, 6, 3.4)
		end,
		after = function(run, foe, dt)
			if foe.again then
				foe.again -= dt
				if foe.again <= 0 then
					foe.again = nil
					local to = Foes.targetPosition(run, foe)
					if to and foe.dazed <= 0 then
						foe.second = (foe.second or 0) + 1
						draw(run, foe, to)
					end
				end
			end
			stepFigures(run, foe, dt)
			local moon = foe.moon
			if moon then
				moon.age += dt
				local t = moon.age / moon.time
				-- Slowly at first, as everything falls here.
				local up = MOON_REACH * 0.35 + 34 * math.max(0, 1 - t * t)
				moon.part.CFrame = CFrame.new(moon.at + Vector3.new(0, up, 0)) * CFrame.Angles(moon.age, moon.age * 0.6, 0)
				if t > 1 then
					moon.part.Transparency = math.min(1, (moon.age - moon.time) / 0.8)
					if moon.age > moon.time + 0.8 then
						moon.part:Destroy()
						foe.moon = nil
					end
				end
			end
		end,
		damageScale = function(_run, foe)
			return if foe.dazed > 0 then 1.7 else 0.6
		end,
		onHit = function(_run, foe)
			shaken(foe)
		end,
		onDeath = function(run, foe)
			for _, figure in table.clone(foe.figures) do
				wipe(run, foe, figure)
			end
			if foe.moon then
				foe.moon.part:Destroy()
				foe.moon = nil
			end
		end,
	}

	kinds.star_point = {
		moves = false,
		turns = false,
		onHit = function(_run, foe)
			showHealth(foe)
		end,
		onDeath = function(run, foe)
			Spells.fx(run, { t = "burst", p = Foes.center(foe), c = STAR, n = 12, s = "crack" })
			local her = foe.keeper
			if not her or not her.alive then
				return
			end
			her.broken += 1
			if her.broken >= BREAKS then
				her.broken = 0
				her.lost = (her.lost or 0) + 1
				her.again = nil
				for _, figure in table.clone(her.figures) do
					wipe(run, her, figure)
				end
				daze(her, 3)
				her.draws = 1
				word(run, her, "She has lost her place", GOLD)
				Spells.fx(run, { t = "burst", p = Foes.center(her), c = GOLD, n = 20, s = "reaction" })
			end
		end,
	}

	return kinds
end
