--!nonstrict
-- The foes each floor theme brings (scripts/foes/*.gd): the Cistern's
-- lurkers and bailers, the Halls' sporecaps, rootlings and lichens, the
-- Crypt's mourners, tallows and lampwrights, the Archive's pages,
-- scriveners and prisms, the Kiln's clinkers, bellows and cinderlings, the
-- Belfry's cogs and chimes, and two things bosses call up: effigies and
-- bulbs.

return function(Foes, Spells, Party, WorldBuilder)
	local S = Foes.S
	local flat = Foes.flat
	local dist2 = Foes.dist2
	local kinds = {}

	local function muzzle(foe, c): (Vector3, Vector3)
		local origin = Foes.center(foe) + c.dir * (foe.radius + 0.6)
		local aim = (c.to + Vector3.new(0, 2.5, 0) - origin)
		return origin, if aim.Magnitude > 0.01 then aim.Unit else c.dir
	end

	local function residue(run)
		return run.residue
	end

	local function burning(foe): boolean
		return foe.burnUntil > os.clock()
	end

	local function within(foe, other, metres: number): boolean
		return dist2(foe.position, other.position) < metres * S
	end

	-- The Drowned Cistern -------------------------------------------------------

	-- Lurkers hide under water, out of reach, and lunge when a climber wades
	-- close. Lightning still finds them through the pool.
	kinds.lurker = {
		wades = true,
		setup = function(_run, foe)
			foe.surfacedUntil = 0
		end,
		behave = function(run, foe, _dt, c)
			local now = os.clock()
			local wet = residue(run) and residue(run):kindAt(foe.position) == "water"
			local busy = foe.windup > 0 or foe.chargeTime > 0 or foe.surfacedUntil > now
			local under = wet and not busy
			if under ~= foe.submerged then
				foe.submerged = under
				foe.targetable = not under
				foe.contact = not under
				Foes.setFade(foe, if under then 0.8 else 0)
			end
			if not c.to then
				return Vector3.zero
			end
			if c.dist < 2.8 * S + foe.radius and foe.timer <= 0 then
				foe.timer = 2.6
				foe.chargeDir = c.dir
				foe.chargeSpeed = 8 * S
				foe.chargeLength = 0.35
				foe.targetable = true
				Foes.setFade(foe, 0)
				Foes.windup(run, foe, 0.45, 1.4 * S, Color3.fromHex("8fd3d0"), nil)
				return Vector3.zero
			end
			return c.dir * (if wet then 1 else 0.7)
		end,
		chargeEnded = function(_run, foe)
			foe.surfacedUntil = os.clock() + 1.8
		end,
		shocked = function(run, foe, damage, climber)
			Foes.forceDamage(run, foe, damage, { owner = climber, cause = "chain" })
		end,
	}

	-- Bailers keep their distance and throw buckets of water: a splash that
	-- hurts, a pool left behind, and any lantern near it doused.
	kinds.bailer = {
		behave = function(run, foe, dt, c)
			if not c.to then
				return Vector3.zero
			end
			local move = Foes.keepAway(c, 6, 4)
			if foe.timer <= 0 and Foes.sight(run, foe, c.to, dt) then
				foe.timer = 3.6
				local room = foe.room
				Foes.lob(run, foe, c.to, 0.9, 1.1 * S, Color3.fromHex("7fb6d6"), function(at)
					Spells.fx(run, { t = "ring", p = at, r = 1.1 * S, c = Color3.fromHex("9fd0ea") })
					Foes.hurtNear(run, at, 1.1 * S + 1, "a bailer's bucket", true)
					if residue(run) then
						residue(run):add("water", at, 1.4 * S)
					end
					for _, lantern in room.lanterns do
						if lantern.burning and dist2(lantern.position, at) < 1.9 * S then
							run.Director.snuff(run, room, lantern)
						end
					end
				end)
			end
			return move
		end,
	}

	-- The Mosslit Halls ---------------------------------------------------------

	-- Sporecaps lob clouds of spores that slow and, set alight, burst.
	kinds.sporecap = {
		behave = function(run, foe, dt, c)
			if not c.to then
				return Vector3.zero
			end
			local move = Foes.keepAway(c, 6, 3.5)
			if foe.timer <= 0 and Foes.sight(run, foe, c.to, dt) then
				foe.timer = 4.2
				Foes.lob(run, foe, c.to, 0.8, 1.9 * S, Color3.fromHex("c9d47a"), function(at)
					if residue(run) then
						residue(run):addCloud(at, 1.9 * S, "spores")
					end
				end)
			end
			return move
		end,
		onDeath = function(run, foe)
			if residue(run) then
				residue(run):addCloud(foe.position, 2 * S, "spores")
			end
		end,
	}

	-- Rootlings grow in pairs joined by a thorny vine. Kill both within two
	-- seconds of each other and the roots give up a silver coin.
	kinds.rootling = {
		moves = false,
		bind = function(_run, a, b)
			a.partner, b.partner = b, a
			local a0 = a.body:FindFirstChild("Center")
			local a1 = b.body:FindFirstChild("Center")
			local vine = Instance.new("Beam")
			vine.Attachment0 = a0
			vine.Attachment1 = a1
			vine.Color = ColorSequence.new(Color3.fromHex("5d7a3a"))
			vine.Width0 = 0.7
			vine.Width1 = 0.7
			vine.Segments = 10
			vine.CurveSize0 = 1.5
			vine.CurveSize1 = -1.5
			vine.FaceCamera = true
			vine.Parent = a.body
			a.vine = vine
			b.vine = vine
			a.vineOwner = true
		end,
		behave = function(run, foe, dt, c)
			if not c.to then
				return Vector3.zero
			end
			local enraged = foe.partner ~= nil and not foe.partner.alive
			if foe.timer <= 0 and Foes.sight(run, foe, c.to, dt) then
				local origin, aim = muzzle(foe, c)
				if enraged then
					Spells.hostileFan(run, origin, aim, 3, 0.5)
					foe.timer = 1.5
				else
					Spells.hostile(run, origin, aim)
					foe.timer = 2.6
				end
			end
			return Vector3.zero
		end,
		after = function(run, foe)
			local partner = foe.partner
			if foe.vineOwner and partner and partner.alive then
				Foes.hurtLine(run, foe.position, partner.position, 0.5 * S + 1, "a rootling's vine", true)
			end
		end,
		onDeath = function(run, foe)
			foe.diedAt = os.clock()
			if foe.vine then
				foe.vine:Destroy()
			end
			local partner = foe.partner
			if partner and not partner.alive and partner.diedAt and foe.diedAt - partner.diedAt < 2 and not foe.summoned then
				for _, climber in run.climbersList do
					run.Loot.drop(run, climber, "coin", foe.position, 5)
				end
				table.insert(run.hitQueue, { p = foe.position + Vector3.new(0, 4, 0), r = "Silver!", c = Color3.fromHex("dfe6ee") })
			end
		end,
	}

	-- Lichens turn a hard, mirror-bright face towards you: spells striking it
	-- fly back. Get round it, or catch it while it charges.
	local REFLECT = math.rad(65)
	kinds.lichen = {
		body = function(foe)
			local r = foe.radius
			Foes.addPiece(
				foe,
				"Face",
				Vector3.new(r * 1.8, foe.height * 1.4, 0.4),
				Color3.fromHex("d8efe0"),
				Enum.Material.Glass,
				0.15,
				CFrame.new(0, 0, -r * 1.05)
			)
		end,
		turns = false,
		setup = function(_run, foe)
			foe.timer = 3
		end,
		behave = function(run, foe, dt, c)
			if not c.to then
				return Vector3.zero
			end
			-- The face turns slowly; circling it works.
			local want = math.atan2(c.dir.X, c.dir.Z)
			local have = math.atan2(foe.facing.X, foe.facing.Z)
			local delta = (want - have + math.pi) % (2 * math.pi) - math.pi
			local step = math.clamp(delta, -1.1 * dt, 1.1 * dt)
			foe.facing = Vector3.new(math.sin(have + step), 0, math.cos(have + step))
			if foe.timer <= 0 and c.dist < 9 * S then
				foe.timer = 5
				foe.chargeDir = c.dir
				foe.chargeSpeed = 6.5 * S
				foe.chargeLength = 0.6
				foe.facing = c.dir
				Foes.windup(run, foe, 0.9, 1.2 * S, Color3.fromHex("cfe8d8"), nil)
				return Vector3.zero
			end
			return c.dir * 0.8
		end,
		catchShot = function(run, foe, shot, at)
			if foe.windup > 0 or foe.chargeTime > 0 or foe.frozenUntil > os.clock() then
				return false
			end
			local from = flat(shot.pos - foe.position)
			if math.acos(math.clamp(from:Dot(foe.facing), -1, 1)) > REFLECT then
				return false
			end
			local back = Vector3.new(-shot.dir.X, 0, -shot.dir.Z)
			if shot.owner then
				local root = Party.root(shot.owner)
				if root then
					back = flat(root.Position - at)
				end
			end
			Spells.hostile(run, at + back * 1.5, back)
			Spells.fx(run, { t = "burst", p = at, c = Color3.fromHex("d8efe0"), n = 5 })
			table.insert(run.hitQueue, { p = at + Vector3.new(0, 2, 0), r = "Reflected", c = Color3.fromHex("d8efe0") })
			return true
		end,
	}

	-- The Candle Crypt ------------------------------------------------------------

	-- Mourners drift through the furniture and can only be struck in light:
	-- a lantern's pool or the glow a climber carries. Their touch takes a
	-- whole heart and puts out your kindle.
	kinds.mourner = {
		setup = function(_run, foe)
			foe.litCheck = 0
			foe.touchWait = 0
		end,
		behave = function(_run, _foe, _dt, c)
			return c.dir
		end,
		after = function(run, foe, dt)
			foe.litCheck -= dt
			if foe.litCheck <= 0 then
				foe.litCheck = 0.2
				local lit = Foes.litAt(run, foe.room, foe.position, true)
				if lit ~= foe.targetable then
					foe.targetable = lit
					Foes.setFade(foe, if lit then 0.1 else 0.75)
				end
			end
			foe.touchWait -= dt
			if foe.touchWait > 0 or os.clock() < foe.graceUntil then
				return
			end
			for _, climber in run.climbersList do
				local root = Party.root(climber)
				if root and not climber.downed and not climber.spectating and dist2(root.Position, foe.position) < foe.radius + 1.4 then
					foe.touchWait = 1.2
					run.Director.hurtClimber(run, climber, 2, "a mourner's touch")
					Party.gutter(climber)
				end
			end
		end,
	}

	-- Tallows are slabs of candle wax. Set alight they melt, run faster and
	-- leave wax behind; cold only hardens them.
	kinds.tallow = {
		setup = function(_run, foe)
			foe.shed = 0
		end,
		behave = function(run, foe, _dt, c)
			if not c.to then
				return Vector3.zero
			end
			if c.dist < 1.8 * S + foe.radius and foe.timer <= 0 then
				foe.timer = 2.4
				Foes.windup(run, foe, 0.75, 1.8 * S + foe.radius, Color3.fromHex("e8d6a8"), function()
					Spells.fx(run, { t = "ring", p = foe.position, r = 1.8 * S + foe.radius, c = Color3.fromHex("e8d6a8") })
					Foes.hurtNear(run, foe.position, 1.8 * S + foe.radius + 1, "a tallow's slam", true)
				end)
				return Vector3.zero
			end
			return c.dir * (if burning(foe) then 1.6 else 1)
		end,
		after = function(run, foe, dt)
			if burning(foe) and residue(run) then
				foe.shed -= dt
				if foe.shed <= 0 then
					foe.shed = 0.5
					residue(run):add("wax", foe.position, 0.6 * S)
				end
			end
		end,
		damageScale = function(_run, foe)
			return if foe.chillUntil > os.clock() then 0.5 else 1
		end,
		onDeath = function(run, foe)
			if residue(run) then
				residue(run):add("wax", foe.position, 2.2 * S)
			end
		end,
	}

	-- Lampwrights carry a lamp: their light quickens the foes around them and
	-- lays bare anything hiding in the dark. They drop it when they fall.
	kinds.lampwright = {
		setup = function(_run, foe)
			foe.lightReach = 3.2 * S
			local lamp = Foes.addPiece(
				foe,
				"Lamp",
				Vector3.one * foe.radius * 0.7,
				Color3.fromHex("ffcf86"),
				Enum.Material.Neon,
				0,
				CFrame.new(foe.radius * 0.9, foe.height * 0.25, -foe.radius * 0.4),
				{ shape = Enum.PartType.Ball }
			)
			local light = Instance.new("PointLight")
			light.Color = Color3.fromHex("ffc27a")
			light.Range = 3.5 * S * 1.6
			light.Brightness = 1.4
			light.Parent = lamp
		end,
		behave = function(run, foe, dt, c)
			if not c.to then
				return Vector3.zero
			end
			if foe.timer <= 0 and Foes.sight(run, foe, c.to, dt) then
				foe.timer = 3
				local origin, aim = muzzle(foe, c)
				Spells.hostile(run, origin, aim)
			end
			if c.dist > 6.5 * S then
				return c.dir
			elseif c.dist < 4.5 * S then
				return -c.dir * 0.8
			end
			local side = if foe.id % 2 == 0 then 1 else -1
			return c.dir:Cross(Vector3.yAxis) * side * 0.8
		end,
		after = function(run, foe)
			local until_ = os.clock() + 0.3
			for _, other in run.foes do
				if other ~= foe and other.alive and other.room == foe.room and within(foe, other, 3.5) then
					other.auraHaste = until_
				end
			end
		end,
		onDeath = function(run, foe)
			Foes.spawn(run, "dropped_lantern", foe.room, foe.position, { summoned = true })
		end,
	}

	-- The Frostbound Archive ----------------------------------------------------

	-- Pages come as a flock of five that wheels round a climber and dives in
	-- turn. Fire leaps from page to page.
	kinds.pages = {
		setup = function(run, foe, opts)
			local flock = opts and opts.flock
			if not flock then
				flock = { members = {} }
				foe.flock = flock
				table.insert(flock.members, foe)
				for _ = 1, 4 do
					local at = foe.position + Spells.yaw(Vector3.new(1.2 * S, 0, 0), foe.rng:float(0, math.pi * 2))
					if not WorldBuilder.inside(run.world, foe.room, at, 3) then
						at = foe.position
					end
					Foes.spawn(run, "pages", foe.room, at, { flock = flock, summoned = opts and opts.summoned })
				end
			else
				foe.flock = flock
				table.insert(flock.members, foe)
			end
			foe.orbit = #flock.members * math.pi * 2 / 5
			foe.timer = 2 + foe.rng:float(0, 3)
		end,
		behave = function(run, foe, _dt, c)
			if not c.to or foe.chargeTime > 0 then
				return Vector3.zero
			end
			if foe.timer <= 0 and c.dist < 7 * S then
				foe.timer = 3 + foe.rng:float(0, 2)
				foe.chargeDir = c.dir
				foe.chargeSpeed = 7 * S
				foe.chargeLength = 0.4
				Foes.windup(run, foe, 0.4, 0.8 * S, Color3.fromHex("e8e4d8"), nil)
				return Vector3.zero
			end
			local angle = foe.orbit + foe.age * 1.2
			local goal = c.to + Vector3.new(math.cos(angle), 0, math.sin(angle)) * 3.2 * S
			local to = flat(goal - foe.position)
			return if dist2(goal, foe.position) > 1 then to else Vector3.zero
		end,
		onStatus = function(run, foe, stats, climber)
			if (stats.burn or 0) <= 0 or foe.spreading or not foe.flock then
				return
			end
			for _, other in foe.flock.members do
				if other ~= foe and other.alive and not other.spreading and other.burnUntil < os.clock() and within(foe, other, 1.5) then
					other.spreading = true
					Foes.applyStatus(run, other, { burn = stats.burn, burnTime = stats.burnTime }, climber)
					other.spreading = false
				end
			end
		end,
	}

	-- Scriveners write glyphs beneath you that flare a moment later and leave
	-- ink that drags at your feet.
	kinds.scrivener = {
		setup = function(_run, foe)
			foe.glyphs = 0
		end,
		behave = function(run, foe, dt, c)
			if not c.to then
				return Vector3.zero
			end
			local move = Foes.keepAway(c, 7, 4)
			if foe.timer <= 0 and foe.glyphs < 2 and Foes.sight(run, foe, c.to, dt) then
				foe.timer = 2.6
				foe.glyphs += 1
				Foes.lob(run, foe, c.to, 1.1, 1 * S, Color3.fromHex("8a8fd8"), function(at)
					foe.glyphs = math.max(0, foe.glyphs - 1)
					Spells.fx(run, { t = "ring", p = at, r = 1 * S, c = Color3.fromHex("9aa0ff") })
					Foes.hurtNear(run, at, 1 * S + 1, "a scrivener's glyph", true)
					if residue(run) then
						residue(run):add("ink", at, 1.3 * S)
					end
				end)
			end
			return move
		end,
	}

	-- Prisms drink in spells and pour them back as a fan of embers. A dash
	-- straight through one cracks it open.
	kinds.prism = {
		setup = function(_run, foe)
			foe.stored = 0
			foe.releaseAt = 0
			foe.crackedUntil = 0
		end,
		behave = function(run, foe, _dt, c)
			if not c.to then
				return Vector3.zero
			end
			if foe.stored > 0 and os.clock() >= foe.releaseAt then
				local origin, aim = muzzle(foe, c)
				Spells.hostileFan(run, origin, aim, foe.stored, 0.18 * foe.stored)
				Spells.fx(run, { t = "burst", p = origin, c = Color3.fromHex("bfe6ff"), n = 8 })
				foe.stored = 0
			end
			return Foes.keepAway(c, 6, 3.5)
		end,
		catchShot = function(run, foe, _shot, at)
			if foe.crackedUntil > os.clock() or foe.stored >= 6 then
				return false
			end
			-- Its glass tires: every sixth spell goes through, however slowly
			-- they come. A slow book could never hurt it otherwise.
			foe.caught = (foe.caught or 0) + 1
			if foe.caught >= 6 then
				foe.caught = 0
				return false
			end
			foe.stored += 1
			foe.releaseAt = os.clock() + 0.9
			Spells.fx(run, { t = "burst", p = at, c = Color3.fromHex("e8f6ff"), n = 3 })
			return true
		end,
		dashed = function(run, foe, climber)
			if foe.crackedUntil > os.clock() then
				return
			end
			foe.crackedUntil = os.clock() + 4
			foe.stored = 0
			table.insert(run.hitQueue, { p = Foes.center(foe) + Vector3.new(0, 3, 0), r = "Cracked", c = Color3.fromHex("e8f6ff") })
			if residue(run) then
				residue(run):add("glass", foe.position, 1 * S)
			end
			Foes.forceDamage(run, foe, foe.maxHp * 0.5, { owner = climber, cause = "dash" })
		end,
		onDeath = function(run, foe)
			if residue(run) then
				residue(run):add("glass", foe.position, 1.2 * S)
			end
		end,
	}

	-- The Ashen Kiln --------------------------------------------------------------

	-- Clinkers are lumps of cold slag that shrug off spells until set
	-- burning; hot, they scorch at a touch and burst when they break.
	kinds.clinker = {
		behave = function(run, foe, _dt, c)
			if not c.to or foe.chargeTime > 0 then
				return Vector3.zero
			end
			if foe.timer <= 0 and c.dist < 9 * S then
				foe.timer = 4
				foe.chargeDir = c.dir
				foe.chargeSpeed = 7 * S
				foe.chargeLength = 0.6
				Foes.windup(run, foe, 0.6, 1 * S, Color3.fromHex("ff8a4a"), nil)
				return Vector3.zero
			end
			return c.dir
		end,
		damageScale = function(_run, foe)
			return if burning(foe) then 1.25 else 0.3
		end,
		touched = function(run, foe, climber)
			if burning(foe) and residue(run) then
				local root = Party.root(climber)
				if root then
					residue(run):ignite(root.Position, 0.6 * S)
				end
			end
		end,
		onDeath = function(run, foe)
			if burning(foe) then
				Spells.fx(run, { t = "ring", p = foe.position, r = 1.6 * S, c = Color3.fromHex("ff8a4a") })
				Foes.hurtNear(run, foe.position, 1.6 * S + 1, "a bursting clinker")
				if residue(run) then
					residue(run):ignite(foe.position, 1.6 * S)
				end
			end
		end,
	}

	-- Bellows draw breath, pulling you in, then blow: a gust that shoves you
	-- away, snuffs the spells in its path and fans any fire it crosses.
	local GUST_ANGLE = math.rad(32)
	local GUST_REACH = 6 * S
	local function inGust(foe, p: Vector3): boolean
		local to = Vector3.new(p.X - foe.position.X, 0, p.Z - foe.position.Z)
		if to.Magnitude > GUST_REACH or to.Magnitude < 0.01 then
			return to.Magnitude <= 0.01
		end
		return math.acos(math.clamp(to.Unit:Dot(foe.gustDir), -1, 1)) < GUST_ANGLE
	end
	kinds.bellows = {
		behave = function(run, foe, _dt, c)
			if not c.to then
				return Vector3.zero
			end
			if foe.timer <= 0 and c.dist < GUST_REACH then
				foe.timer = 4.2
				foe.gustDir = c.dir
				foe.facing = c.dir
				Spells.fx(
					run,
					{ t = "cone", p = foe.position, d = c.dir, r = GUST_REACH, a = GUST_ANGLE, w = 1, c = Color3.fromHex("d8c8b0") }
				)
				for _, climber in run.climbersList do
					local root = Party.root(climber)
					if root and inGust(foe, root.Position) then
						Spells.push(run, climber, -c.dir * 4 * S)
					end
				end
				Foes.windup(run, foe, 1.0, 1 * S, Color3.fromHex("d8c8b0"), function()
					Spells.fx(run, { t = "gust", p = foe.position, d = foe.gustDir, r = GUST_REACH, c = Color3.fromHex("efe4d2") })
					for _, climber in run.climbersList do
						local root = Party.root(climber)
						if root and not climber.downed and inGust(foe, root.Position) then
							Spells.push(run, climber, foe.gustDir * 9 * S)
						end
					end
					for _, shot in run.shots do
						if shot.alive and shot.friendly and inGust(foe, shot.pos) then
							Spells.endShot(run, shot)
						end
					end
					local r = residue(run)
					if r then
						for step = 1, 5 do
							local p = foe.position + foe.gustDir * step * 1.2 * S
							if r:kindAt(p) == "fire" then
								r:ignite(p + foe.gustDir * 1.5 * S, 0.9 * S, r:tameAt(p))
							end
						end
					end
				end)
				return Vector3.zero
			end
			return Foes.keepAway(c, 5, 3)
		end,
	}

	-- Cinderlings dart in weaving lines. One that falls leaves an ember that
	-- kindles a new one unless it is stamped out.
	kinds.cinderling = {
		behave = function(_run, foe, _dt, c)
			if not c.to then
				return Vector3.zero
			end
			local side = c.dir:Cross(Vector3.yAxis)
			return (c.dir + side * math.sin(foe.age * 4 + foe.id) * 0.7).Unit
		end,
		onDeath = function(run, foe)
			if residue(run) then
				residue(run):ignite(foe.position, 0.8 * S)
			end
			local generation = foe.generation or 1
			if generation < 2 then
				local ember = Foes.spawn(run, "ember", foe.room, foe.position, { summoned = foe.summoned })
				ember.generation = generation + 1
			end
		end,
	}

	-- The Clockwork Belfry --------------------------------------------------------

	-- Cogs lunge on the tick of a clock. Strike one while it stands and its
	-- next tick comes early.
	kinds.cog = {
		setup = function(_run, foe)
			foe.tick = 0.85
		end,
		behave = function(run, foe, dt, c)
			if not c.to then
				return Vector3.zero
			end
			foe.tick -= dt * Foes.tempo(run, foe)
			if foe.tick <= 0 and foe.chargeTime <= 0 then
				foe.tick = 0.85
				foe.chargeDir = c.dir
				foe.chargeSpeed = 9 * S
				foe.chargeTime = 0.22
			end
			return c.dir * 0.25
		end,
		onHit = function(_run, foe)
			if foe.chargeTime <= 0 then
				foe.tick = math.min(foe.tick, 0.35)
			end
		end,
	}

	-- Chimes ring out a wave along the floor with a few gaps in it. Jump it,
	-- dash through it or find a gap.
	kinds.chime = {
		behave = function(run, foe, _dt, c)
			if not c.to then
				return Vector3.zero
			end
			if foe.timer <= 0 then
				foe.timer = 3.4
				Foes.windup(run, foe, 0.5, foe.radius + 1, Color3.fromHex("ffe08a"), function()
					local gaps = {}
					for _ = 1, 3 do
						local start = foe.rng:int(0, 27)
						gaps[start] = true
						gaps[(start + 1) % 28] = true
					end
					Foes.wave(run, foe, foe.position, 4.2 * S, 9 * S, "a chime's ring", Color3.fromHex("ffe08a"), gaps, 28)
					Spells.makeNoise(run, foe.position, 2)
				end)
				return Vector3.zero
			end
			return Foes.keepAway(c, 7, 4)
		end,
	}

	-- Summoned ----------------------------------------------------------------

	-- The Chandler's effigies stand mirrored across her from the climber they
	-- copy and cast that climber's own spellbook back. Fire and blasts melt
	-- them fast.
	kinds.effigy = {
		setup = function(_run, foe, opts)
			foe.keeper = opts and opts.keeper
			foe.timer = 1.5
		end,
		behave = function(run, foe, dt, c)
			if not c.to then
				return Vector3.zero
			end
			local keeper = foe.keeper
			local goal = c.to
			if keeper and keeper.alive then
				goal = keeper.position * 2 - c.to
				if not WorldBuilder.inside(run.world, foe.room, goal, foe.radius + 2) then
					goal = keeper.position + flat(goal - keeper.position) * 4 * S
				end
			end
			if foe.timer <= 0 and Foes.sight(run, foe, c.to, dt) then
				foe.timer = 2.2
				local book = c.climber and c.climber.book
				local count = if book then math.clamp(book.count, 1, 5) else 1
				local spread = if book then math.max(book.spread, 0.12 * (count - 1)) else 0
				local origin, aim = muzzle(foe, c)
				Spells.hostileFan(run, origin, aim, count, spread, if book then math.min(book.speed * S, 16 * S) else nil)
			end
			return if dist2(goal, foe.position) > 2 then flat(goal - foe.position) else Vector3.zero
		end,
		damageScale = function(_run, _foe, info)
			return if info.cause == "dot" or info.cause == "blast" then 3 else 1
		end,
	}

	-- The Mosskeeper's bulbs: struck down they wilt, and regrow at half
	-- strength three seconds later unless all three are down together.
	kinds.bulb = {
		moves = false,
		setup = function(_run, foe, opts)
			foe.keeper = opts and opts.keeper
			foe.wilted = false
			foe.timer = 1.5 + foe.rng:float(0, 1)
		end,
		onHit = function(run, foe)
			if foe.keeper then
				Foes.setBossBar(run, foe.keeper)
			end
		end,
		allowDeath = function(run, foe)
			if foe.forceDie then
				return true
			end
			foe.wilted = true
			foe.targetable = false
			-- Each time it stays shut longer, so that the slowest book, which
			-- casts once in the three seconds of the first, can wilt all
			-- three together in the end.
			foe.wiltUntil = os.clock() + math.min(15, 3 + 2 * (foe.opened or 0))
			Foes.setFade(foe, 0.65)
			Spells.fx(run, { t = "burst", p = Foes.center(foe), c = Color3.fromHex("6a7a4a"), n = 8 })
			if foe.keeper and foe.keeper.spec.bulbWilted then
				foe.keeper.spec.bulbWilted(run, foe.keeper)
			end
			return false
		end,
		behave = function(run, foe, _dt, c)
			if foe.wilted then
				if os.clock() >= foe.wiltUntil then
					foe.wilted = false
					foe.targetable = true
					foe.opened = (foe.opened or 0) + 1
					foe.hp = foe.maxHp * 0.5
					Foes.setFade(foe, 0)
					if foe.keeper then
						Foes.setBossBar(run, foe.keeper)
					end
					Spells.fx(run, { t = "ring", p = foe.position, r = 1.4 * S, c = Color3.fromHex("9bc46a") })
				end
				return Vector3.zero
			end
			if c.to and foe.timer <= 0 then
				foe.timer = 2.2
				local origin, aim = muzzle(foe, c)
				Spells.hostileFan(run, origin, aim, 3, 0.6)
			end
			return Vector3.zero
		end,
	}

	return kinds
end
