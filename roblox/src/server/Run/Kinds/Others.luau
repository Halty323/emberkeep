--!nonstrict
-- The bosses of the floors' second versions (Shared/Floors.versions), and
-- what each has learned once it has been beaten (as in Lessons.luau):
--
--   The Collector     swallows spells into the jar on his back. Fill it and
--                     it bursts. Learned: throws the jar before it is full
--   The Old Diver     his suit turns spells while his air line holds. Break
--                     its coupling. Learned: mines in the high water
--   The Stag of Ash   charges through pillars, and only a wall stops it.
--                     Learned: its ashes charge back along the line
--   The Gravedigger   goes down one grave and comes up another. Fill them
--                     in. Learned: open graves wake the dead

return function(Foes, Spells, Party, WorldBuilder)
	local S = Foes.S
	local dist2 = Foes.dist2
	local Versions = require(script.Parent.Parent.Versions)
	local kinds = {}

	local function flat(v: Vector3): Vector3
		return Vector3.new(v.X, 0, v.Z)
	end

	local function word(run, foe, text: string, color: Color3)
		table.insert(run.hitQueue, { p = Foes.center(foe) + Vector3.new(0, foe.height / 2 + 1, 0), r = text, c = color })
	end

	local function announce(run, title: string, line: string)
		run.Director.announce(run, title, line, Color3.fromHex("e0a18b"))
	end

	local function ring(run, foe, count: number, speed: number)
		for i = 0, count - 1 do
			local d = Spells.yaw(Vector3.new(1, 0, 0), math.pi * 2 * i / count + foe.age)
			Spells.hostile(run, Foes.center(foe) + d * (foe.radius + 1), d, speed)
		end
	end

	local function fan(run, foe, c, count: number, spread: number, speed: number?)
		if not c.to then
			return
		end
		local origin = Foes.center(foe) + c.dir * (foe.radius + 1)
		local aim = c.to + Vector3.new(0, 2.5, 0) - origin
		Spells.hostileFan(run, origin, if aim.Magnitude > 0.01 then aim.Unit else c.dir, count, spread, speed)
	end

	-- Comes to a middle distance and walks round its climber.
	local function circle(foe, c, far: number, near: number): Vector3
		if c.dist > far * S then
			return c.dir
		elseif c.dist < near * S then
			return -c.dir * 0.7
		end
		local side = if math.floor(foe.age / 5) % 2 == 0 then 1 else -1
		return c.dir:Cross(Vector3.yAxis) * side * 0.6
	end

	local function openTo(run, room, at: Vector3, margin: number): boolean
		return WorldBuilder.inside(run.world, room, at, margin) and not WorldBuilder.blocked(run.world, room, at, margin)
	end

	-- How far a line runs before it leaves the room.
	local function reachOf(run, room, from: Vector3, dir: Vector3, most: number): number
		local far = 0
		while far < most and WorldBuilder.inside(run.world, room, from + dir * (far + 2), 1) do
			far += 2
		end
		return far
	end

	-- Scenery shows its health too, once it is struck: it is there to be broken.
	local function showHealth(foe)
		if foe.healthGui then
			foe.healthGui.Enabled = true
			foe.healthFill.Size = UDim2.fromScale(math.clamp(foe.hp / foe.maxHp, 0, 1), 1)
		end
	end

	-- Dazed, a boss takes far more; but no more than a third of its health
	-- before it shakes it off, so that a strong party still gets a fight.
	local SHAKES_OFF = 0.34
	local function daze(foe, seconds: number)
		foe.dazed = seconds
		foe.dazedTo = foe.hp - foe.maxHp * SHAKES_OFF
		foe.windup, foe.onWindup = 0, nil
	end
	local function shaken(foe)
		if foe.dazed > 0.25 and foe.hp < foe.dazedTo then
			foe.dazed = 0.25
		end
	end

	-- The Collector -----------------------------------------------------------------
	-- Most of a spell goes into the jar, and little into him. Full, the jar
	-- bursts and he stands dazed among his own sparks. When he breathes in he
	-- drags everyone closer and swallows twice as much.

	local GLASS = Color3.fromHex("c9b0ff")
	local JAR_HOLDS = 0.4 -- of his health, in spells swallowed
	local DAZED = 4.2
	local JARLESS = 5

	local function jarSeen(foe, seen: boolean)
		for _, entry in { foe.jar, foe.jarFill } do
			entry.base = if not seen then 1 elseif entry == foe.jar then 0.55 else 0.1
			entry.part.Transparency = entry.base + (1 - entry.base) * foe.fade
		end
	end

	local function setFill(run, foe, fill: number)
		foe.fill = math.clamp(fill, 0, 1)
		local tall = foe.jarTall
		foe.jarFill.part.Size = Vector3.new(tall * 0.62, math.max(0.1, tall * 0.92 * foe.fill), tall * 0.62)
		foe.jarFill.offset = foe.jarAt * CFrame.new(0, -tall * 0.46 * (1 - foe.fill), 0)
		if foe.fill < 1 or foe.dazed > 0 or foe.jarless > 0 then
			return
		end
		-- It bursts.
		daze(foe, DAZED)
		foe.inhale = 0
		jarSeen(foe, false)
		Spells.fx(run, { t = "burst", p = Foes.center(foe) + Vector3.new(0, 2, 0), c = GLASS, n = 26, s = "blast" })
		Spells.fx(run, { t = "ring", p = foe.position, r = 4 * S, c = GLASS })
		Spells.fx(run, { t = "shake", m = 0.5, p = foe.position })
		word(run, foe, "The jar bursts!", GLASS)
		Versions.spill(run, foe.position, 4, foe.room)
	end

	kinds.collector = {
		body = function(foe)
			local r, h = foe.radius, foe.height
			foe.jarTall = r * 1.7
			foe.jarAt = CFrame.new(0, h * 0.32, r * 1.35)
			local _, jar = Foes.addPiece(
				foe,
				"Jar",
				Vector3.new(foe.jarTall * 0.8, foe.jarTall, foe.jarTall * 0.8),
				Color3.fromHex("dfe8f4"),
				Enum.Material.Glass,
				0.55,
				foe.jarAt
			)
			local _, fill = Foes.addPiece(
				foe,
				"JarFill",
				Vector3.new(foe.jarTall * 0.62, 0.1, foe.jarTall * 0.62),
				Color3.fromHex("ffe3a0"),
				Enum.Material.Neon,
				0.1,
				foe.jarAt
			)
			foe.jar, foe.jarFill = jar, fill
		end,
		setup = function(run, foe)
			foe.dazed, foe.jarless, foe.inhale = 0, 0, 0
			foe.spit, foe.breath, foe.throwTimer = 2.5, 7, 9
			setFill(run, foe, 0)
		end,
		behave = function(run, foe, dt, c)
			if foe.dazed > 0 then
				foe.dazed -= dt
				if foe.dazed <= 0 then
					jarSeen(foe, true)
					setFill(run, foe, 0)
					word(run, foe, "Another jar", GLASS)
				end
				return Vector3.zero
			end
			if foe.jarless > 0 then
				foe.jarless -= dt
				if foe.jarless <= 0 then
					jarSeen(foe, true)
					setFill(run, foe, 0)
				end
			end
			if not c.to then
				return Vector3.zero
			end
			if foe.inhale > 0 then
				foe.inhale -= dt
				foe.tug = (foe.tug or 0) - dt
				if foe.tug <= 0 then
					foe.tug = 0.35
					Spells.fx(run, { t = "ring", p = foe.position, r = 3 * S, c = GLASS })
					for _, climber in run.climbersList do
						local root = Party.root(climber)
						if root and not climber.downed then
							local to = flat(foe.position - root.Position)
							if to.Magnitude > foe.radius + 5 and to.Magnitude < 14 * S then
								Spells.push(run, climber, to.Unit * 5.5 * S)
							end
						end
					end
				end
				return Vector3.zero
			end
			foe.spit -= dt
			foe.breath -= dt
			foe.throwTimer -= dt
			if foe.learned and foe.throwTimer <= 0 and foe.jarless <= 0 and foe.fill > 0 then
				-- Learned: over it goes, with whatever is in it.
				foe.throwTimer = 13
				foe.jarless = JARLESS
				foe.threw = true
				jarSeen(foe, false)
				local at = c.to
				local count = 2 + math.floor(foe.fill * 4)
				setFill(run, foe, 0)
				word(run, foe, "Mine to throw!", GLASS)
				Foes.lob(run, foe, at, 1.1, 2 * S, GLASS, function(p)
					Spells.fx(run, { t = "burst", p = p + Vector3.new(0, 2, 0), c = GLASS, n = 20, s = "blast" })
					Spells.fx(run, { t = "ring", p = p, r = 2 * S, c = GLASS })
					Foes.hurtNear(run, p, 2 * S, "the Collector's jar")
					Versions.spill(run, p, count, foe.room)
				end)
				return Vector3.zero
			end
			if foe.breath <= 0 and foe.jarless <= 0 then
				foe.breath = 10
				word(run, foe, "He breathes in", GLASS)
				Foes.windup(run, foe, 0.8, 4 * S, GLASS, function()
					foe.inhale = 2.2
				end)
				return Vector3.zero
			end
			if foe.spit <= 0 then
				foe.spit = if foe.hp < foe.maxHp * 0.5 then 2.3 else 3
				Foes.windup(run, foe, 0.55, foe.radius + 1.5, Color3.fromHex("f29d8c"), function()
					-- What he swallowed comes out again.
					local count = 3 + math.floor(foe.fill * 5)
					fan(run, foe, c, count, 0.16 * (count - 1))
				end)
				return Vector3.zero
			end
			return circle(foe, c, 5, 2.6)
		end,
		damageScale = function(_run, foe)
			if foe.dazed > 0 then
				return 1.7
			end
			return if foe.jarless > 0 then 0.8 else 0.35
		end,
		onHit = function(run, foe, dealt, info)
			if foe.dazed > 0 or foe.jarless > 0 then
				shaken(foe)
				return
			end
			local swallowed = dealt / 0.35 * (if foe.inhale > 0 then 2 else 1)
			if info.cause ~= "dot" then
				Spells.fx(run, { t = "burst", p = Foes.center(foe) + Vector3.new(0, 1.5, 0), c = GLASS, n = 3 })
			end
			setFill(run, foe, foe.fill + swallowed / (foe.maxHp * JAR_HOLDS))
		end,
		-- A loose spark goes the same way.
		swallows = function(run, foe)
			setFill(run, foe, foe.fill + 0.08)
		end,
	}

	-- The Old Diver --------------------------------------------------------------------
	-- Brass all over. The air line runs from his helmet to a coupling at the
	-- wall: strike the coupling, or dash through the line to kink it.

	local BRASS = Color3.fromHex("e0b860")
	local COUPLING = 0.13 -- of his own health
	local CHOKED = 5
	local MINE = Color3.fromHex("9fe8d8")

	-- Somewhere by a wall, far from him.
	local function couple(run, foe)
		local best, far = nil, -1
		for _ = 1, 10 do
			local at = WorldBuilder.randomPoint(run.world, foe.room, foe.rng, 5)
			-- Walked to the wall along one of the four ways.
			local way = foe.rng:pick({ Vector3.new(1, 0, 0), Vector3.new(-1, 0, 0), Vector3.new(0, 0, 1), Vector3.new(0, 0, -1) })
			at += way * math.max(0, reachOf(run, foe.room, at, way, 60) - 3)
			local d = dist2(at, foe.position)
			if d > far and d < 34 and openTo(run, foe.room, at, 2) then
				best, far = at, d
			end
		end
		local coupling = Foes.spawn(run, "coupling", foe.room, best or WorldBuilder.clearNear(run.world, foe.room, foe.room.anchor, 3), {
			summoned = true,
		})
		coupling.hp = foe.maxHp * COUPLING
		coupling.maxHp = coupling.hp
		coupling.diver = foe
		foe.coupling = coupling
		local a, b = Instance.new("Attachment"), Instance.new("Attachment")
		a.Parent, b.Parent = foe.body, coupling.body
		a.Position = Vector3.zero
		local hose = Instance.new("Beam")
		hose.Attachment0, hose.Attachment1 = a, b
		hose.Color = ColorSequence.new(Color3.fromHex("d8a24a"))
		hose.Width0, hose.Width1 = 0.7, 0.7
		hose.LightEmission = 0.5
		hose.Transparency = NumberSequence.new(0.05)
		hose.FaceCamera = true
		hose.Parent = coupling.body
	end

	kinds.coupling = {
		moves = false,
		turns = false,
		onHit = function(_run, foe)
			showHealth(foe)
		end,
		onDeath = function(run, foe)
			local diver = foe.diver
			if not diver or not diver.alive then
				return
			end
			daze(diver, CHOKED)
			Spells.fx(run, { t = "burst", p = Foes.center(foe), c = Color3.fromHex("e8f4f4"), n = 22, s = "blast" })
			Spells.fx(run, { t = "ring", p = foe.position, r = 2.5 * S, c = BRASS })
			word(run, diver, "No air!", BRASS)
		end,
	}

	kinds.diver = {
		wades = true,
		setup = function(run, foe)
			foe.dazed = 0
			foe.harpoon, foe.anchor, foe.mines = 3, 6, 2
			foe.kinked = {}
			couple(run, foe)
		end,
		behave = function(run, foe, dt, c)
			local coupling = foe.coupling
			if foe.dazed > 0 then
				foe.dazed -= dt
				if foe.dazed <= 0 then
					couple(run, foe)
					word(run, foe, "He couples the line again", BRASS)
				end
				return Vector3.zero
			end
			if coupling and not coupling.alive then
				couple(run, foe) -- swept away with other scenery
			end
			-- A dash through the line.
			local now = os.clock()
			for _, climber in run.climbersList do
				local root = Party.root(climber)
				if root and now < climber.dashUntil and (foe.kinked[climber] or 0) < now and coupling and coupling.alive then
					local a, b = foe.position, coupling.position
					local ab = flat(b - a)
					local t = math.clamp(flat(root.Position - a):Dot(ab) / math.max(1, ab:Dot(ab)), 0, 1)
					if t > 0.05 and t < 0.97 and dist2(a + ab * t, root.Position) < 3.2 then
						foe.kinked[climber] = now + 0.8
						word(run, coupling, "Kinked!", BRASS)
						Spells.fx(run, { t = "burst", p = a + ab * t + Vector3.new(0, 3, 0), c = Color3.fromHex("e8f4f4"), n = 10 })
						Foes.damage(run, coupling, coupling.maxHp * 0.22, { owner = climber, cause = "dash" })
					end
				end
			end
			if not c.to then
				return Vector3.zero
			end
			local high = run.tide ~= nil and run.tide.state == "high"
			foe.harpoon -= dt
			foe.anchor -= dt
			if foe.learned and high then
				foe.mines -= dt
				if foe.mines <= 0 then
					-- Learned: bubbles, and then the mine under them.
					foe.mines = 3
					foe.mined = true
					for i = 1, 4 do
						local at = if i == 1 then c.to else WorldBuilder.randomPoint(run.world, foe.room, foe.rng, 5)
						at = Foes.groundOf(run, at)
						Foes.lob(run, foe, at, 1.5, 1.6 * S, MINE, function(p)
							Spells.fx(run, { t = "burst", p = p + Vector3.new(0, 3, 0), c = MINE, n = 16, s = "blast" })
							Spells.fx(run, { t = "ring", p = p, r = 1.6 * S, c = MINE })
							Foes.hurtNear(run, p, 1.6 * S, "the Diver's mines")
						end)
					end
				end
			end
			if foe.harpoon <= 0 and c.dist < 13 * S then
				foe.harpoon = if foe.hp < foe.maxHp * 0.5 then 3.6 else 4.8
				local from = foe.position
				local dir = c.dir
				local to = from + dir * reachOf(run, foe.room, from, dir, 13 * S)
				Spells.fx(run, { t = "line", a = from, b = to, w = 1.1 * S, d = 0.95, c = BRASS })
				Foes.windup(run, foe, 0.95, foe.radius + 1, BRASS, function()
					Spells.fx(run, { t = "beam", a = Foes.center(foe), b = to + Vector3.new(0, 3, 0), c = BRASS })
					for _, climber in run.climbersList do
						local root = Party.root(climber)
						if root and not climber.downed then
							local ab = to - from
							local t = math.clamp(flat(root.Position - from):Dot(ab) / math.max(1, ab:Dot(ab)), 0, 1)
							if dist2(from + ab * t, root.Position) < 0.55 * S + 1 and os.clock() >= climber.dashUntil then
								run.Director.hurtClimber(run, climber, 1, "the Diver's harpoon")
								Spells.push(run, climber, -dir * 11 * S)
							end
						end
					end
				end)
				return Vector3.zero
			end
			if foe.anchor <= 0 and c.dist < 7 * S then
				foe.anchor = 7.5
				Foes.windup(run, foe, 0.9, 2.4 * S, BRASS, function()
					Spells.fx(run, { t = "shake", m = 0.5, p = foe.position })
					Foes.hurtNear(run, foe.position, 2.4 * S, "the Diver's anchor", true)
					Foes.wave(run, foe, foe.position, 6 * S, 11 * S, "the Diver's anchor", Color3.fromHex("8fd3d0"))
				end)
				return Vector3.zero
			end
			return circle(foe, c, 4.5, 1.8) * (if high then 1.5 else 1)
		end,
		damageScale = function(_run, foe)
			if foe.dazed > 0 then
				return 1.6
			end
			return if foe.coupling and foe.coupling.alive then 0.2 else 1
		end,
		onHit = function(_run, foe)
			shaken(foe)
		end,
		-- The sea he stands in carries lightning past the brass.
		shocked = function(run, foe, damage, climber)
			Foes.forceDamage(run, foe, damage * 2, { owner = climber, cause = "chain" })
		end,
		onDeath = function(run, foe)
			if foe.coupling and foe.coupling.alive then
				Foes.banish(run, foe.coupling)
			end
		end,
	}

	-- The Stag of Ash ------------------------------------------------------------------------
	-- It charges in long straight lines, leaves fire behind it and breaks the
	-- pillars it meets. Only a wall stops it, and then it is yours.

	local ASH = Color3.fromHex("ff9f5e")
	local GREY = Color3.fromHex("b8aca0")
	local CHARGE = 32 -- studs
	local CHARGE_SPEED = 15 * S

	local function beginCharge(run, foe, c)
		local dir = c.dir
		local from = foe.position
		foe.chargeFrom = from
		foe.chargeDir = dir
		foe.chargeSpeed = CHARGE_SPEED
		foe.chargeLength = CHARGE / CHARGE_SPEED
		foe.trail = nil
		local to = from + dir * math.min(CHARGE, reachOf(run, foe.room, from, dir, CHARGE))
		Spells.fx(run, { t = "line", a = from, b = to, w = foe.radius * 2, d = 0.85, c = ASH })
		Foes.windup(run, foe, 0.85, foe.radius + 1, ASH, nil)
	end

	local function endCharge(run, foe)
		if not foe.chargeFrom then
			return
		end
		local a, b = foe.position, foe.chargeFrom
		foe.chargeFrom = nil
		if not foe.learned or dist2(a, b) < 8 then
			return
		end
		-- Learned: what it left behind runs the same line back.
		foe.returned = true
		Spells.fx(run, { t = "line", a = a, b = b, w = foe.radius * 1.8, d = 1.1, c = GREY })
		table.insert(run.lobs, {
			foe = foe,
			at = b,
			time = 1.1,
			land = function()
				local way = b - a
				for i = 0, 4 do
					Spells.fx(run, { t = "burst", p = a + way * (i / 4) + Vector3.new(0, 3, 0), c = GREY, n = 10 })
				end
				Spells.fx(run, { t = "beam", a = a + Vector3.new(0, 3, 0), b = b + Vector3.new(0, 3, 0), c = GREY })
				Foes.hurtLine(run, a, b, foe.radius * 0.9 + 1, "the Stag's ashes")
			end,
		})
	end

	kinds.stag = {
		setup = function(_run, foe)
			foe.dazed = 0
			foe.charge, foe.sweep, foe.again = 2.5, 2, false
		end,
		behave = function(run, foe, dt, c)
			if foe.dazed > 0 then
				foe.dazed -= dt
				return Vector3.zero
			end
			if not c.to then
				return Vector3.zero
			end
			foe.charge -= dt
			foe.sweep -= dt
			if foe.sweep <= 0 and c.dist < 2.4 * S + foe.radius then
				foe.sweep = 3
				local reach = 2.5 * S + foe.radius
				Foes.windup(run, foe, 0.65, reach, ASH, function()
					Spells.fx(run, { t = "ring", p = foe.position, r = reach, c = ASH })
					Foes.hurtNear(run, foe.position, reach + 0.5, "the Stag's antlers")
				end)
				return Vector3.zero
			end
			if foe.charge <= 0 then
				-- Hurt, it goes twice before it rests.
				foe.again = foe.hp < foe.maxHp * 0.5 and not foe.again
				foe.charge = if foe.again then 0.35 else 3.2
				beginCharge(run, foe, c)
				return Vector3.zero
			end
			return circle(foe, c, 7, 3.5)
		end,
		after = function(run, foe)
			if foe.chargeTime <= 0 then
				return
			end
			local ahead = foe.position + foe.chargeDir * (foe.radius + 1.5)
			for i = #foe.room.pillars, 1, -1 do
				local pillar = foe.room.pillars[i]
				if dist2(pillar.position, ahead) < pillar.radius + foe.radius + 1 then
					if WorldBuilder.fellPillar(run.world, foe.room, pillar) then
						Spells.fx(run, { t = "burst", p = pillar.position + Vector3.new(0, 5, 0), c = GREY, n = 26, s = "blast" })
						Spells.fx(run, { t = "shake", m = 0.4, p = pillar.position })
					end
				end
			end
			if run.residue and (not foe.trail or dist2(foe.trail, foe.position) > 3.5) then
				foe.trail = foe.position
				run.residue:scorch(foe.position, 0.8 * S)
			end
		end,
		chargeEnded = function(run, foe)
			endCharge(run, foe)
		end,
		hitWall = function(run, foe)
			daze(foe, 3.3)
			foe.charge = 2.2
			foe.again = true
			Spells.fx(run, { t = "ring", p = foe.position, r = 3 * S, c = ASH })
			Spells.fx(run, { t = "shake", m = 0.6, p = foe.position })
			word(run, foe, "Head first!", ASH)
			if foe.hp < foe.maxHp * 0.5 then
				ring(run, foe, 8, 4.2 * S)
			end
			endCharge(run, foe)
		end,
		damageScale = function(_run, foe)
			return if foe.dazed > 0 then 1.8 else 0.42
		end,
		onHit = function(_run, foe)
			shaken(foe)
		end,
	}

	-- The Gravedigger -----------------------------------------------------------------------------
	-- He opens graves under people's feet, goes down one and comes up another.
	-- Spells fill a grave in. With none left open he has to dig himself out.

	local EARTH = Color3.fromHex("9a8a70")
	local COLD = Color3.fromHex("a6acd8")
	local GRAVES = 3
	local GRAVE = 0.024 -- of his own health
	local BELOW = 5

	local function gravesOf(run, foe)
		local list = {}
		for _, other in run.foes do
			if other.alive and other.kind == "grave" and other.room == foe.room then
				table.insert(list, other)
			end
		end
		return list
	end

	local function dig(run, foe, at: Vector3)
		at = WorldBuilder.clearNear(run.world, foe.room, at, 3)
		for _, other in gravesOf(run, foe) do
			if dist2(other.position, at) < 8 then
				return
			end
		end
		Foes.lob(run, foe, at, 1.2, 1.4 * S, EARTH, function(p)
			if foe.under or #gravesOf(run, foe) >= GRAVES then
				return
			end
			Foes.hurtNear(run, p, 1.4 * S, "an open grave", true)
			Spells.fx(run, { t = "burst", p = p + Vector3.new(0, 1, 0), c = EARTH, n = 14, s = "break_wood" })
			local grave = Foes.spawn(run, "grave", foe.room, p, { summoned = true })
			grave.hp = foe.maxHp * GRAVE
			grave.maxHp = grave.hp
			grave.facing = Spells.yaw(Vector3.new(0, 0, -1), foe.rng:float(0, math.pi * 2))
		end)
	end

	local function goBelow(run, foe)
		foe.under = BELOW
		foe.targetable = false
		foe.contact = false
		Foes.setFade(foe, 1)
		Spells.fx(run, { t = "burst", p = foe.position + Vector3.new(0, 1, 0), c = EARTH, n = 18, s = "break_wood" })
		if not foe.toldGraves then
			foe.toldGraves = true
			announce(run, "He is under the floor", "Fill in every grave before he comes up.")
		end
	end

	local function comeUp(run, foe, at: Vector3, buried: boolean)
		foe.under = nil
		foe.rising = nil
		foe.position = WorldBuilder.clearNear(run.world, foe.room, at, 3)
		foe.targetable = true
		foe.contact = foe.def.contact
		foe.graceUntil = os.clock() + 0.6
		Foes.setFade(foe, 0)
		Spells.fx(run, { t = "burst", p = foe.position + Vector3.new(0, 2, 0), c = EARTH, n = 24, s = "blast" })
		if buried then
			daze(foe, 4.6)
			Spells.fx(run, { t = "shake", m = 0.5, p = foe.position })
			word(run, foe, "Nowhere to go!", COLD)
			return
		end
		Spells.fx(run, { t = "ring", p = foe.position, r = 2 * S, c = EARTH })
		Foes.hurtNear(run, foe.position, 2 * S, "the Gravedigger's spade")
		ring(run, foe, if foe.hp < foe.maxHp * 0.5 then 12 else 8, 4.5 * S)
	end

	kinds.grave = {
		moves = false,
		turns = false,
		onHit = function(_run, foe)
			showHealth(foe)
		end,
		onDeath = function(run, foe)
			Spells.fx(run, { t = "burst", p = foe.position + Vector3.new(0, 1, 0), c = EARTH, n = 12, s = "break_wood" })
			word(run, foe, "Filled in", EARTH)
		end,
	}

	kinds.gravedigger = {
		setup = function(_run, foe)
			foe.dazed = 0
			foe.digTimer, foe.dive, foe.swing, foe.wake = 1, 9, 2, 5
		end,
		behave = function(run, foe, dt, c)
			local graves = gravesOf(run, foe)
			if foe.dazed > 0 then
				foe.dazed -= dt
				return Vector3.zero
			end
			if foe.under then
				foe.under -= dt
				if #graves == 0 then
					comeUp(run, foe, foe.position, true)
				elseif foe.under <= 1.1 and not foe.rising then
					-- The open grave nearest a climber: earth jumps there first.
					local best, near = graves[1], math.huge
					for _, grave in graves do
						local d = if c.to then dist2(grave.position, c.to) else 0
						if d < near then
							best, near = grave, d
						end
					end
					foe.rising = best
					Spells.fx(run, { t = "warn", p = best.position, r = 2 * S, d = 1.1, c = EARTH })
				elseif foe.rising and not foe.rising.alive then
					foe.rising = nil
					foe.under = math.max(foe.under, 1.2) -- that way is shut: another
				elseif foe.under <= 0 and foe.rising then
					comeUp(run, foe, foe.rising.position, false)
				end
				return Vector3.zero
			end
			if not c.to then
				return Vector3.zero
			end
			foe.digTimer -= dt
			foe.dive -= dt
			foe.swing -= dt
			if foe.learned then
				foe.wake -= dt
				if foe.wake <= 0 and #graves > 0 then
					-- Learned: an open grave does not stay empty.
					foe.wake = 7
					for i = 1, math.min(3, #graves) do
						if Foes.aliveIn(run, foe.room) < 7 then
							foe.woke = true
							Spells.fx(run, { t = "ring", p = graves[i].position, r = 1.4 * S, c = COLD })
							Foes.spawn(run, "wisp", foe.room, graves[i].position, { summoned = true })
						end
					end
				end
			end
			if foe.dive <= 0 and #graves >= 2 then
				foe.dive = if foe.hp < foe.maxHp * 0.5 then 8 else 10
				Foes.windup(run, foe, 0.7, foe.radius + 2, EARTH, function()
					goBelow(run, foe)
				end)
				return Vector3.zero
			end
			if foe.digTimer <= 0 and #graves < GRAVES then
				foe.digTimer = 2.6
				local at = c.to
				if #graves > 0 and foe.rng:chance(0.4) then
					at = WorldBuilder.randomPoint(run.world, foe.room, foe.rng, 6)
				end
				dig(run, foe, at)
			end
			if foe.swing <= 0 then
				if c.dist < 2.3 * S + foe.radius then
					foe.swing = 2.6
					local reach = 2.3 * S + foe.radius
					Foes.windup(run, foe, 0.6, reach, COLD, function()
						Spells.fx(run, { t = "ring", p = foe.position, r = reach, c = COLD })
						Foes.hurtNear(run, foe.position, reach + 0.5, "the Gravedigger's spade")
					end)
					return Vector3.zero
				elseif c.dist < 11 * S then
					foe.swing = 2.8
					Foes.windup(run, foe, 0.5, foe.radius + 1, EARTH, function()
						fan(run, foe, c, 4, 0.5)
					end)
					return Vector3.zero
				end
			end
			return if c.dist > 1.8 * S + foe.radius then c.dir * 0.8 else Vector3.zero
		end,
		damageScale = function(_run, foe)
			return if foe.dazed > 0 then 2 else 0.75
		end,
		onHit = function(_run, foe)
			shaken(foe)
		end,
		onDeath = function(run, foe)
			for _, grave in gravesOf(run, foe) do
				Foes.banish(run, grave)
			end
		end,
	}

	return kinds
end
