--!nonstrict
-- The eight bosses, one for each floor theme (scripts/foes/warden.gd,
-- sluice.gd, mosskeeper.gd, chandler.gd, archivist.gd, kilnmother.gd,
-- hourkeeper.gd and last_light.gd).

local Config = require(game:GetService("ReplicatedStorage"):WaitForChild("Shared").Config)

return function(Foes, Spells, Party, WorldBuilder)
	local S = Foes.S
	local dist2 = Foes.dist2
	local kinds = {}

	local function residue(run)
		return run.residue
	end

	local function partyScale(run): number
		return 1 + Config.PARTY_FOE_HEALTH * (math.max(1, #run.climbersList) - 1)
	end

	local function ring(run, foe, count: number, speed: number, offset: number)
		for i = 0, count - 1 do
			local d = Spells.yaw(Vector3.new(1, 0, 0), math.pi * 2 * i / count + offset)
			Spells.hostile(run, Foes.center(foe) + d * (foe.radius + 1), d, speed)
		end
	end

	local function aimAt(foe, c): (Vector3, Vector3)
		local origin = Foes.center(foe) + c.dir * (foe.radius + 1)
		local aim = c.to + Vector3.new(0, 2.5, 0) - origin
		return origin, if aim.Magnitude > 0.01 then aim.Unit else c.dir
	end

	local function strafe(foe, c, far: number, near: number): Vector3
		if c.dist > far * S then
			return c.dir
		elseif c.dist < near * S then
			return -c.dir * 0.8
		end
		local side = if math.floor(foe.age / 4) % 2 == 0 then 1 else -1
		return c.dir:Cross(Vector3.yAxis) * side * 0.7
	end

	local function countKind(run, room, kind: string): number
		local n = 0
		for _, other in run.foes do
			if other.alive and other.room == room and other.kind == kind then
				n += 1
			end
		end
		return n
	end

	-- A climber's spellbook turned against them: as many embers as the book
	-- throws, in the same spread.
	local function mirrorVolley(run, foe, c)
		local book = c.climber and c.climber.book
		local count = if book then math.clamp(book.count, 1, 6) else 3
		local spread = if book then math.max(book.spread, 0.14 * (count - 1)) else 0.4
		local origin, aim = aimAt(foe, c)
		Spells.hostileFan(run, origin, aim, count, spread)
	end

	local function announce(run, title: string, line: string)
		run.Director.announce(run, title, line, Color3.fromHex("e0a18b"))
	end

	-- The Hearth Warden -----------------------------------------------------------
	-- Blind, it hunts by sound. Only a climber standing in its swinging
	-- lantern's light can hurt it; elsewhere their spells glance off. At half
	-- health it puts out the room's lanterns and its own lantern can be shot.

	local CONE_ANGLE = math.rad(28)
	local CONE_REACH = 8.5 * S
	local SLAM_REACH = 2.4 * S

	local function swingDir(foe): Vector3
		return Vector3.new(math.sin(foe.swing), 0, math.cos(foe.swing))
	end

	function Foes.inCone(foe, p: Vector3): boolean
		if foe.lanternBroken or foe.kind ~= "warden" then
			return false
		end
		if foe.lanternThrow then
			-- Thrown (Lessons): the light is wherever the lantern lies.
			return foe.thrownAt ~= nil and dist2(p, foe.thrownAt) < Foes.THROWN_POOL
		end
		local to = Vector3.new(p.X - foe.position.X, 0, p.Z - foe.position.Z)
		if to.Magnitude > CONE_REACH then
			return false
		end
		if to.Magnitude < foe.radius + 1 then
			return true
		end
		return math.acos(math.clamp(to.Unit:Dot(swingDir(foe)), -1, 1)) < CONE_ANGLE
	end

	function Foes.hitBossLantern(run, foe, damage: number)
		if not foe.lanternShootable then
			return
		end
		foe.lanternHp -= damage
		Spells.fx(run, { t = "burst", p = foe.lanternPosition, c = Color3.fromHex("ffcb7d"), n = 4 })
		if foe.lanternHp <= 0 then
			foe.lanternBroken = true
			foe.lanternShootable = false
			foe.stunned = 3.5
			if foe.lanternPart then
				foe.lanternPart:Destroy()
				foe.lanternPart = nil
			end
			for _, ray in foe.rays do
				ray.part:Destroy()
			end
			foe.rays = {}
			Spells.fx(run, { t = "burst", p = foe.lanternPosition, c = Color3.fromHex("ffcb7d"), n = 24 })
			Spells.fx(run, { t = "shake", m = 0.6, p = foe.position })
			announce(run, "The lantern shatters", "The Warden staggers.")
		end
	end

	kinds.warden = {
		turns = false,
		setup = function(run, foe)
			foe.swing = foe.id % 6
			foe.swingDirection = 1
			foe.swingFlip = 6
			foe.phase = 1
			foe.lanternHp = 45 * partyScale(run)
			foe.lanternBroken = false
			foe.stunned = 0
			foe.slamCooldown = 2
			foe.summon = 12
			foe.goal = foe.position
			local lantern = Foes.newPart(foe.model, "WardenLantern", Vector3.one * 2.2, Color3.fromHex("ffcb7d"), Enum.Material.Neon, 0)
			lantern.Shape = Enum.PartType.Ball
			local light = Instance.new("SpotLight")
			light.Color = Color3.fromHex("ffc27a")
			light.Brightness = 6
			light.Range = CONE_REACH + 6
			light.Angle = math.deg(CONE_ANGLE) * 2
			light.Face = Enum.NormalId.Front
			light.Shadows = true
			light.Parent = lantern
			local glow = Instance.new("PointLight")
			glow.Color = Color3.fromHex("ffcb7d")
			glow.Range = 10
			glow.Brightness = 1.5
			glow.Parent = lantern
			foe.lanternPart = lantern
			foe.lanternPosition = foe.position
			foe.rays = {}
			for i = -2, 2 do
				local ray = Foes.newPart(
					run.world.foes,
					"ConeRay",
					Vector3.new(0.5, 0.1, CONE_REACH),
					Color3.fromHex("ffcf86"),
					Enum.Material.Neon,
					0.72
				)
				Foes.own(foe, ray)
				table.insert(foe.rays, { part = ray, angle = i / 2 * CONE_ANGLE })
			end
		end,
		behave = function(run, foe, dt, _c)
			foe.swing += 0.85 * foe.swingDirection * dt * (if foe.phase == 2 then 1.4 else 1)
			foe.swingFlip -= dt
			if foe.swingFlip <= 0 then
				foe.swingFlip = 6
				foe.swingDirection = -foe.swingDirection
			end
			if foe.phase == 1 and foe.hp <= foe.maxHp * 0.5 then
				foe.phase = 2
				for _, lantern in foe.room.lanterns do
					if lantern.burning then
						run.Director.snuff(run, foe.room, lantern)
					end
				end
				announce(run, "The Warden puts out the lanterns", "Shoot the lantern it swings.")
			end
			if foe.stunned > 0 then
				foe.stunned -= dt
				return Vector3.zero
			end
			foe.slamCooldown -= dt
			foe.summon -= dt
			if foe.summon <= 0 then
				foe.summon = 12
				if Foes.aliveIn(run, foe.room) < 8 then
					local side = Spells.yaw(swingDir(foe), math.pi / 2)
					for _, s in { -1, 1 } do
						Foes.spawn(run, "mote", foe.room, foe.position + side * s * 6 + swingDir(foe) * 3, { summoned = true })
					end
				end
			end
			-- Its light shows it a climber; otherwise it follows sound.
			local seen = nil
			for _, climber in run.climbersList do
				local root = Party.root(climber)
				if root and not climber.downed and Foes.inCone(foe, root.Position) then
					seen = Foes.groundOf(run, root.Position)
					break
				end
			end
			if seen then
				foe.goal = seen
			else
				foe.goal = Foes.latestNoise(run, 3) or foe.goal
			end
			local to = Vector3.new(foe.goal.X - foe.position.X, 0, foe.goal.Z - foe.position.Z)
			if to.Magnitude < SLAM_REACH + foe.radius and foe.slamCooldown <= 0 then
				foe.slamCooldown = if foe.lanternBroken then 1.6 else 2.6
				Foes.windup(run, foe, 0.8, SLAM_REACH + foe.radius, Color3.fromHex("eaa16f"), function()
					Spells.fx(run, { t = "ring", p = foe.position, r = SLAM_REACH + foe.radius, c = Color3.fromHex("eaa16f") })
					Spells.fx(run, { t = "shake", m = 0.5, p = foe.position })
					Foes.hurtNear(run, foe.position, SLAM_REACH + foe.radius + 1, "the Hearth Warden")
					ring(run, foe, 10, 4.5 * S, foe.age * 0.3)
				end)
				return Vector3.zero
			end
			return if to.Magnitude < 2 then Vector3.zero else to.Unit
		end,
		after = function(run, foe, dt)
			foe.facing = foe.facing:Lerp(swingDir(foe), math.min(1, dt * 3))
			local dir = swingDir(foe)
			local thrown = foe.lanternThrow ~= nil
			local at = if thrown then foe.lanternPosition else foe.position + dir * 1.7 * S + Vector3.new(0, 1.4 * S, 0)
			foe.lanternPosition = at
			if thrown ~= foe.wasThrown then
				foe.wasThrown = thrown
				if foe.lanternPart then
					foe.lanternPart.SpotLight.Enabled = not thrown
					foe.lanternPart.PointLight.Range = if thrown then Foes.THROWN_POOL + 5 else 10
				end
				for _, ray in foe.rays do
					ray.part.Size = Vector3.new(0.5, 0.1, if thrown then Foes.THROWN_POOL else CONE_REACH)
				end
			end
			if foe.lanternPart then
				foe.lanternPart.CFrame = CFrame.lookAt(at, at + dir + Vector3.new(0, -0.18, 0))
			end
			for i, ray in foe.rays do
				if thrown then
					-- A star of light around where it fell.
					local d = Spells.yaw(dir, i / #foe.rays * math.pi * 2)
					local from = Foes.groundOf(run, at) + Vector3.new(0, 0.12, 0)
					ray.part.CFrame = CFrame.lookAt(from + d * Foes.THROWN_POOL / 2, from + d * Foes.THROWN_POOL)
					continue
				end
				local d = Spells.yaw(dir, ray.angle)
				local mid = foe.position + d * (CONE_REACH / 2) + Vector3.new(0, 0.12, 0)
				ray.part.CFrame = CFrame.lookAt(mid, mid + d)
			end
			foe.lanternShootable = foe.phase == 2 and not foe.lanternBroken
			run.boss = foe
		end,
		damageScale = function(_run, foe, info)
			if foe.stunned > 0 then
				return 2
			end
			if foe.lanternBroken or info.cause == "dot" or info.cause == "blast" or info.cause == "reaction" then
				return 1
			end
			local root = info.owner and Party.root(info.owner)
			return if root and Foes.inCone(foe, root.Position) then 1 else 0.15
		end,
	}

	-- The Sluice Mother -----------------------------------------------------------
	-- She floods the room and swims unseen beneath it, leaving only islands
	-- around the lanterns; drained, she thrashes in the open. Ice pins her.

	local function floodRoom(run, foe)
		local r = residue(run)
		if not r then
			return
		end
		foe.flooded = {}
		for _, t in r:roomTiles(foe.room) do
			local c = r:center(t[1], t[2])
			local island = false
			for _, lantern in foe.room.lanterns do
				if dist2(lantern.position, c) < 2 * S then
					island = true
					break
				end
			end
			if not island and r:kindAt(c) == "" then
				r:setTile(t[1], t[2], "water", true)
				table.insert(foe.flooded, t)
			end
		end
	end

	local function drainRoom(run, foe)
		local r = residue(run)
		if not r or not foe.flooded then
			return
		end
		for _, t in foe.flooded do
			if r:kindAt(r:center(t[1], t[2])) == "water" then
				r:setTile(t[1], t[2], "")
			end
		end
		foe.flooded = nil
	end

	kinds.sluice = {
		wades = true,
		setup = function(_run, foe)
			foe.phase = "drained"
			foe.phaseLeft = 4
			foe.sweep = 2
			foe.ringTimer = 2.4
			foe.pinWait = 0
		end,
		behave = function(run, foe, dt, c)
			local now = os.clock()
			foe.phaseLeft -= dt
			if foe.phaseLeft <= 0 then
				if foe.phase == "drained" then
					foe.phase = "flood"
					foe.phaseLeft = 8.5
					floodRoom(run, foe)
					Spells.fx(run, { t = "ring", p = foe.position, r = 12 * S, c = Color3.fromHex("7fb6d6") })
					announce(run, "The water rises", "Keep to the lanterns.")
					local lurkers = countKind(run, foe.room, "lurker")
					for _ = 1, math.min(2, 3 - lurkers) do
						local at = WorldBuilder.randomPoint(run.world, foe.room, foe.rng, 6)
						Foes.spawn(run, "lurker", foe.room, at, { summoned = true })
					end
				else
					foe.phase = "drained"
					foe.phaseLeft = 6
					drainRoom(run, foe)
				end
			end
			local pinned = foe.frozenUntil > now
			local attacking = foe.windup > 0 or foe.chargeTime > 0
			local hidden = foe.phase == "flood" and not pinned and not attacking
			if hidden ~= foe.hidden then
				foe.hidden = hidden
				foe.targetable = not hidden
				Foes.setFade(foe, if hidden then 0.85 else 0)
			end
			if not c.to then
				return Vector3.zero
			end
			if foe.hp < foe.maxHp * 0.5 then
				foe.ringTimer -= dt
				if foe.ringTimer <= 0 then
					foe.ringTimer = 2.4
					ring(run, foe, 8, 4.5 * S, foe.age)
				end
			end
			if foe.phase == "flood" then
				local wading = residue(run) and residue(run):kindAt(c.to) == "water"
				if wading and c.dist < 3 * S + foe.radius and foe.timer <= 0 then
					foe.timer = 2
					foe.chargeDir = c.dir
					foe.chargeSpeed = 9 * S
					foe.chargeLength = 0.4
					Foes.windup(run, foe, 0.4, 1.6 * S, Color3.fromHex("8fd3d0"), nil)
					return Vector3.zero
				end
				return c.dir
			end
			foe.sweep -= dt
			if c.dist < 2.6 * S + foe.radius and foe.sweep <= 0 then
				foe.sweep = 2
				Foes.windup(run, foe, 0.6, 2.6 * S + foe.radius, Color3.fromHex("8fd3d0"), function()
					Spells.fx(run, { t = "ring", p = foe.position, r = 2.6 * S + foe.radius, c = Color3.fromHex("8fd3d0") })
					Foes.hurtNear(run, foe.position, 2.6 * S + foe.radius + 1, "the Sluice Mother's tail", true)
				end)
				return Vector3.zero
			end
			return c.dir * 0.6
		end,
		onStatus = function(run, foe, stats)
			local now = os.clock()
			if (stats.chill or 0) > 0 and now > foe.pinWait then
				foe.pinWait = now + 6
				foe.frozenUntil = now + 3
				table.insert(run.hitQueue, { p = Foes.center(foe) + Vector3.new(0, 4, 0), r = "Pinned!", c = Color3.fromHex("bfe6ff") })
			end
		end,
		shocked = function(run, foe, damage, climber)
			Foes.forceDamage(run, foe, damage * 1.5, { owner = climber, cause = "chain" })
		end,
		onDeath = function(run, foe)
			drainRoom(run, foe)
		end,
	}

	-- The Mosskeeper --------------------------------------------------------------
	-- Rooted in place, it heals from the moss it is joined to and grows more:
	-- along its root lines and wherever a spell misses. Burn its moss. Struck
	-- down, it puts out three bulbs; wilt all three at once to finish it.

	local function mossPhase2(run, foe)
		foe.phase = 2
		foe.targetable = false
		foe.hp = 1
		Foes.setFade(foe, 0.5)
		foe.bulbs = {}
		for i = 0, 2 do
			local angle = i * math.pi * 2 / 3 + foe.age
			local at = foe.position + Vector3.new(math.cos(angle), 0, math.sin(angle)) * 5.5 * S
			if not WorldBuilder.inside(run.world, foe.room, at, 4) then
				at = foe.position + Vector3.new(math.cos(angle), 0, math.sin(angle)) * 3 * S
			end
			table.insert(foe.bulbs, Foes.spawn(run, "bulb", foe.room, at, { summoned = true, keeper = foe }))
		end
		announce(run, "The Mosskeeper puts out bulbs", "Wilt all three together.")
		Foes.setBossBar(run, foe)
	end

	kinds.mosskeeper = {
		moves = false,
		setup = function(_run, foe)
			foe.phase = 1
			foe.healTick = 1
			foe.burnTick = 0.5
			foe.rootTimer = 2.4
			foe.sporeTimer = 6
			foe.sproutTimer = 8
		end,
		behave = function(run, foe, dt, c)
			if foe.phase ~= 1 then
				return Vector3.zero
			end
			local r = residue(run)
			foe.healTick -= dt
			if foe.healTick <= 0 and r then
				foe.healTick = 1
				local linked = r:linked(foe.position, foe.radius + 4.8, { "moss" })
				local heal = math.min(4, 0.2 * #linked)
				if heal > 0 and foe.hp < foe.maxHp then
					foe.hp = math.min(foe.maxHp, foe.hp + heal)
					Foes.setBossBar(run, foe)
					Spells.fx(run, { t = "burst", p = Foes.center(foe), c = Color3.fromHex("9bc46a"), n = 3 })
				end
			end
			foe.burnTick -= dt
			if foe.burnTick <= 0 and r then
				foe.burnTick = 0.5
				local fires = 0
				for _, t in r:tilesIn(foe.position, foe.radius + 2.5 * S) do
					if r:kindAt(r:center(t[1], t[2])) == "fire" then
						fires += 1
					end
				end
				if fires > 0 then
					Foes.damage(run, foe, 9 * math.min(3, fires), { owner = run.lastIgniter, cause = "dot" })
				end
			end
			if not c.to then
				return Vector3.zero
			end
			foe.rootTimer -= dt
			if foe.rootTimer <= 0 then
				foe.rootTimer = 2.4
				local from = foe.position
				local to = from + c.dir * 12 * S
				Spells.fx(run, { t = "line", a = from, b = to, w = 0.6 * S * 2, d = 0.75, c = Color3.fromHex("8fb86a") })
				Foes.lob(run, foe, to, 0.75, 0.1, Color3.fromHex("8fb86a"), function()
					Foes.hurtLine(run, from, to, 0.6 * S + 1, "the Mosskeeper's roots", true)
					if r then
						for i = 1, 10 do
							r:add("moss", from:Lerp(to, i / 10), 0.4 * S)
						end
					end
				end)
			end
			foe.sporeTimer -= dt
			if foe.sporeTimer <= 0 then
				foe.sporeTimer = 9
				Foes.lob(run, foe, c.to, 1, 1.9 * S, Color3.fromHex("c9d47a"), function(at)
					if r then
						r:addCloud(at, 1.9 * S, "spores")
					end
				end)
			end
			foe.sproutTimer -= dt
			if foe.sproutTimer <= 0 then
				foe.sproutTimer = 15
				if countKind(run, foe.room, "rootling") < 2 then
					local a = WorldBuilder.randomPoint(run.world, foe.room, foe.rng, 6)
					local b = a + Spells.yaw(Vector3.new(3.5 * S, 0, 0), foe.rng:float(0, math.pi * 2))
					if not WorldBuilder.inside(run.world, foe.room, b, 4) then
						b = WorldBuilder.randomPoint(run.world, foe.room, foe.rng, 6)
					end
					local first = Foes.spawn(run, "rootling", foe.room, a, { summoned = true })
					local second = Foes.spawn(run, "rootling", foe.room, b, { summoned = true })
					first.spec.bind(run, first, second)
				end
			end
			return Vector3.zero
		end,
		missed = function(run, _foe, at)
			if residue(run) then
				residue(run):add("moss", at, 0.5 * S)
			end
		end,
		allowDeath = function(run, foe)
			if foe.phase == 1 then
				mossPhase2(run, foe)
				return false
			end
			return foe.phase == 3
		end,
		bulbWilted = function(run, foe)
			for _, bulb in foe.bulbs do
				if bulb.alive and not bulb.wilted then
					Foes.setBossBar(run, foe)
					return
				end
			end
			foe.phase = 3
			for _, bulb in foe.bulbs do
				bulb.forceDie = true
				task.defer(Foes.kill, run, bulb, nil)
			end
			foe.targetable = true
			task.defer(Foes.kill, run, foe, run.lastIgniter)
		end,
		bossFraction = function(_run, foe)
			if foe.phase == 1 then
				return math.max(0, foe.hp) / foe.maxHp
			end
			local left = 0
			for _, bulb in foe.bulbs or {} do
				if bulb.alive and not bulb.wilted then
					left += bulb.hp / bulb.maxHp
				end
			end
			return 0.45 * left / 3
		end,
	}

	-- The Chandler ----------------------------------------------------------------
	-- She pours lines of wax across the floor, and every so often her wick
	-- catches and the wax goes up. At half and a quarter health she lights
	-- effigies of the climbers.

	local function wickCatches(run, foe)
		local r = residue(run)
		Spells.fx(run, { t = "shake", m = 0.35, p = foe.position })
		if not r then
			return
		end
		for _, t in r:roomTiles(foe.room) do
			local c = r:center(t[1], t[2])
			if r:kindAt(c) == "wax" then
				r:setTile(t[1], t[2], "fire")
			end
		end
	end

	kinds.chandler = {
		setup = function(_run, foe)
			foe.pourTimer = 2.6
			foe.wickTimer = 11
			foe.wickWarned = false
			foe.effigies = 0
		end,
		behave = function(run, foe, dt, c)
			if not c.to then
				return Vector3.zero
			end
			local half = foe.hp < foe.maxHp * 0.5
			foe.pourTimer -= dt
			if foe.pourTimer <= 0 then
				foe.pourTimer = 2.6
				local r = residue(run)
				if r then
					for i = 1, 9 do
						local p = foe.position + c.dir * i * 4.8
						if WorldBuilder.inside(run.world, foe.room, p, 2) then
							r:add("wax", p, 2.4)
						end
					end
				end
				local origin, aim = aimAt(foe, c)
				Spells.hostileFan(run, origin, aim, 3, 0.4)
			end
			foe.wickTimer -= dt
			if foe.wickTimer <= 2 and not foe.wickWarned then
				foe.wickWarned = true
				announce(run, "The wick catches", "Get off the wax.")
				Spells.fx(run, { t = "warn", p = foe.position, r = 3 * S, d = 2, c = Color3.fromHex("ffb070") })
			end
			if foe.wickTimer <= 0 then
				foe.wickTimer = 11 * (if half then 0.8 else 1)
				foe.wickWarned = false
				wickCatches(run, foe)
			end
			local wanted = if foe.hp < foe.maxHp * 0.25 then 2 elseif half then 1 else 0
			if foe.effigies < wanted then
				foe.effigies += 1
				local made = 0
				for _, climber in run.climbersList do
					local root = Party.root(climber)
					if root and not climber.downed and made < 2 then
						made += 1
						local at = foe.position * 2 - Foes.groundOf(run, root.Position)
						if not WorldBuilder.inside(run.world, foe.room, at, 4) then
							at = foe.position
						end
						local effigy = Foes.spawn(run, "effigy", foe.room, at, { summoned = true, keeper = foe })
						effigy.focus = climber
					end
				end
				announce(run, "The Chandler lights effigies", "Fire and blasts melt them.")
			end
			return strafe(foe, c, 8, 4.5)
		end,
		onDeath = function(run, foe)
			for _, other in table.clone(run.foes) do
				if other.alive and other.kind == "effigy" and other.room == foe.room then
					Foes.kill(run, other, nil)
				end
			end
		end,
	}

	-- The Hoarfrost Archivist ---------------------------------------------------
	-- Frost-bound pages shrug off spells unless they are burning. At half
	-- health the floor freezes over; now and then shelves rise to block the
	-- way and the shots.

	local function raiseShelves(run, foe)
		foe.shelves = foe.shelves or {}
		for _ = 1, 3 do
			local at = WorldBuilder.randomPoint(run.world, foe.room, foe.rng, 8)
			if dist2(at, foe.position) < 4 * S then
				continue
			end
			local yaw = foe.rng:float(0, math.pi)
			local shelf = Foes.newPart(
				run.world.geometry,
				"Shelf",
				Vector3.new(2.2 * S, 2.4 * S, 0.7 * S),
				Color3.fromHex("5a6878"),
				Enum.Material.Wood,
				0
			)
			shelf.CanCollide = true
			shelf.CanQuery = true
			shelf.CFrame = CFrame.new(at + Vector3.new(0, 1.2 * S, 0)) * CFrame.Angles(0, yaw, 0)
			Foes.own(foe, shelf)
			local block = { position = at, radius = 1.2 * S, part = shelf, untilAt = os.clock() + 7 }
			table.insert(run.blockers, block)
			table.insert(foe.shelves, block)
			Spells.fx(run, { t = "burst", p = at, c = Color3.fromHex("bfe6ff"), n = 8 })
		end
	end

	local function dropShelves(run, foe, all: boolean)
		if not foe.shelves then
			return
		end
		local now = os.clock()
		for i = #foe.shelves, 1, -1 do
			local block = foe.shelves[i]
			if all or now >= block.untilAt then
				block.part:Destroy()
				table.remove(foe.shelves, i)
				local at = table.find(run.blockers, block)
				if at then
					table.remove(run.blockers, at)
				end
			end
		end
	end

	kinds.archivist = {
		setup = function(_run, foe)
			foe.fanTimer = 3
			foe.shelfTimer = 8
			foe.frozenFloor = false
			foe.alternate = false
		end,
		behave = function(run, foe, dt, c)
			dropShelves(run, foe, false)
			if not c.to then
				return Vector3.zero
			end
			if not foe.frozenFloor and foe.hp < foe.maxHp * 0.5 then
				foe.frozenFloor = true
				announce(run, "The Archive freezes over", "Mind your footing.")
				local r = residue(run)
				if r then
					for _, t in r:roomTiles(foe.room) do
						if r:kindAt(r:center(t[1], t[2])) == "" then
							r:setTile(t[1], t[2], "ice", true)
						end
					end
				end
			end
			foe.fanTimer -= dt
			if foe.fanTimer <= 0 then
				foe.fanTimer = 3
				foe.alternate = not foe.alternate
				if foe.frozenFloor and foe.alternate then
					ring(run, foe, 12, 4 * S, foe.age * 0.7)
				else
					local origin, aim = aimAt(foe, c)
					Spells.hostileFan(run, origin, aim, 7, 1.1)
				end
			end
			foe.shelfTimer -= dt
			if foe.shelfTimer <= 0 then
				foe.shelfTimer = 11
				raiseShelves(run, foe)
			end
			return strafe(foe, c, 8, 4)
		end,
		damageScale = function(_run, foe)
			return if foe.burnUntil > os.clock() then 1.2 else 0.3
		end,
		onDeath = function(run, foe)
			dropShelves(run, foe, true)
		end,
	}

	-- The Kilnmother --------------------------------------------------------------
	-- A great kiln that opens its door to breathe. Shut, it is nearly
	-- untouchable; open, strike its heart. Cold keeps the door open longer.

	local function setDoor(run, foe, open: boolean)
		foe.doorOpen = open
		foe.phaseLeft = if open then 3.5 else 6
		foe.chilledOpen = false
		if foe.door then
			foe.door.Transparency = if open then 0.85 else 0
		end
		if foe.heart then
			foe.heart.Color = if open then Color3.fromHex("ffb070") else Color3.fromHex("7a3a22")
		end
		if open then
			Spells.fx(run, { t = "burst", p = Foes.center(foe), c = Color3.fromHex("ffb070"), n = 14 })
			if foe.hp < foe.maxHp * 0.5 then
				for i = -1, 1, 2 do
					local at = foe.position + foe.facing * (foe.radius + 3) + foe.facing:Cross(Vector3.yAxis) * i * 3
					Foes.spawn(run, "cinderling", foe.room, at, { summoned = true })
				end
			end
		end
	end

	kinds.kilnmother = {
		moves = false,
		body = function(foe)
			local r = foe.radius
			foe.heart = Foes.addPiece(
				foe,
				"Heart",
				Vector3.one * r * 0.9,
				Color3.fromHex("7a3a22"),
				Enum.Material.Neon,
				0,
				CFrame.new(0, 0, -r * 0.6),
				{ shape = Enum.PartType.Ball }
			)
			foe.door = Foes.addPiece(
				foe,
				"Door",
				Vector3.new(r * 1.4, foe.height * 0.6, 0.5),
				Color3.fromHex("3a2a22"),
				Enum.Material.Metal,
				0,
				CFrame.new(0, 0, -r * 1.0)
			)
		end,
		setup = function(run, foe)
			setDoor(run, foe, false)
			foe.lobTimer = 3
			foe.ringTimer = 6.5
		end,
		behave = function(run, foe, dt, c)
			foe.phaseLeft -= dt
			if foe.phaseLeft <= 0 then
				setDoor(run, foe, not foe.doorOpen)
			end
			if not c.to then
				return Vector3.zero
			end
			local half = foe.hp < foe.maxHp * 0.5
			foe.lobTimer -= dt
			if foe.lobTimer <= 0 then
				foe.lobTimer = if half then 2.4 else 3
				for i = 1, 3 do
					local at = c.to
					if i > 1 then
						at = c.to + Spells.yaw(Vector3.new(2.2 * S, 0, 0), foe.rng:float(0, math.pi * 2))
					end
					Foes.lob(run, foe, at, 1.0, 1 * S, Color3.fromHex("ff8a4a"), function(p)
						Spells.fx(run, { t = "ring", p = p, r = 1 * S, c = Color3.fromHex("ff8a4a") })
						Foes.hurtNear(run, p, 1 * S + 1, "the Kilnmother's coals", true)
						if residue(run) then
							residue(run):scorch(p, 1 * S)
						end
					end)
				end
			end
			foe.ringTimer -= dt
			if foe.ringTimer <= 0 then
				foe.ringTimer = 6.5
				Foes.wave(run, foe, foe.position, 4 * S, 9 * S, "the Kilnmother's fire ring", Color3.fromHex("ff8a4a"), nil, 28)
			end
			foe.facing = foe.facing:Lerp(c.dir, math.min(1, dt * 1.5))
			return Vector3.zero
		end,
		turns = false,
		damageScale = function(_run, foe)
			return if foe.doorOpen then 1.3 else 0.15
		end,
		dotScale = function()
			return 0.5
		end,
		onStatus = function(_run, foe, stats)
			if foe.doorOpen and (stats.chill or 0) > 0 and not foe.chilledOpen then
				foe.chilledOpen = true
				foe.phaseLeft += 1.5
			end
		end,
	}

	-- The Hour Keeper -------------------------------------------------------------
	-- Two great hands sweep the floor; jump them. Where they cross the hour
	-- strikes and a ring spreads out. Later it runs its clock backwards.

	local HOUR_REACH = 7.5 * S
	local MINUTE_REACH = 5 * S

	local function hand(run, foe, length: number, width: number, color: Color3)
		local part = Foes.newPart(run.world.foes, "Hand", Vector3.new(width, 0.8, length), color, Enum.Material.Metal, 0)
		part.CanQuery = false
		Foes.own(foe, part)
		return part
	end

	kinds.hourkeeper = {
		moves = false,
		setup = function(run, foe)
			foe.hour = 0
			foe.minute = math.pi
			foe.lastGap = math.pi
			foe.reverseTimer = 7
			foe.reverseLeft = 0
			foe.handWait = {}
			foe.hourHand = hand(run, foe, HOUR_REACH, 1.4, Color3.fromHex("8a6a3a"))
			foe.minuteHand = hand(run, foe, MINUTE_REACH, 1.0, Color3.fromHex("c9a860"))
			foe.shotTimer = 3
		end,
		behave = function(run, foe, dt, c)
			local now = os.clock()
			local speed = if foe.chillUntil > now then 0.5 else 1
			if foe.hp < foe.maxHp * 0.5 then
				foe.reverseTimer -= dt
				if foe.reverseTimer <= 0 then
					foe.reverseTimer = 7
					foe.reverseLeft = 1.6
					table.insert(
						run.hitQueue,
						{ p = Foes.center(foe) + Vector3.new(0, 5, 0), r = "Backwards!", c = Color3.fromHex("ffe08a") }
					)
				end
			end
			if foe.reverseLeft > 0 then
				foe.reverseLeft -= dt
				speed *= -1.4
			end
			speed *= foe.handPace or 1 -- he stops them dead (Lessons)
			foe.hour += 0.32 * speed * dt
			foe.minute += 1.05 * speed * dt
			local gap = (foe.minute - foe.hour) % (math.pi * 2)
			if math.abs(gap - foe.lastGap) > math.pi then
				-- The hands crossed: the hour strikes.
				Spells.fx(run, { t = "shake", m = 0.3, p = foe.position })
				Foes.wave(run, foe, foe.position, 5 * S, 11 * S, "the Hour Keeper's strike", Color3.fromHex("ffe08a"), nil, 28)
				if foe.hp < foe.maxHp * 0.5 and countKind(run, foe.room, "cog") < 4 then
					for i = -1, 1, 2 do
						local d = Vector3.new(math.sin(foe.hour), 0, math.cos(foe.hour))
						Foes.spawn(run, "cog", foe.room, foe.position + d * 4 * S + d:Cross(Vector3.yAxis) * i * 4, { summoned = true })
					end
				end
			end
			foe.lastGap = gap
			if c.to then
				foe.shotTimer -= dt
				if foe.shotTimer <= 0 then
					foe.shotTimer = 3
					local origin, aim = aimAt(foe, c)
					Spells.hostileFan(run, origin, aim, 3, 0.5)
				end
			end
			return Vector3.zero
		end,
		after = function(run, foe)
			local now = os.clock()
			local base = Foes.groundOf(run, foe.position) + Vector3.new(0, 1.2, 0)
			for _, h in { { foe.hourHand, foe.hour, HOUR_REACH }, { foe.minuteHand, foe.minute, MINUTE_REACH } } do
				local d = Vector3.new(math.sin(h[2]), 0, math.cos(h[2]))
				local mid = base + d * (h[3] / 2 + foe.radius * 0.5)
				h[1].CFrame = CFrame.lookAt(mid, mid + d)
				local a = base + d * foe.radius
				local b = base + d * (h[3] + foe.radius * 0.5)
				for _, climber in run.climbersList do
					local root = Party.root(climber)
					if root and not climber.downed and (foe.handWait[climber] or 0) < now and Foes.onGround(run, root) then
						local p = Foes.groundOf(run, root.Position) + Vector3.new(0, 1.2, 0)
						local ab = b - a
						local t = math.clamp((p - a):Dot(ab) / ab:Dot(ab), 0, 1)
						if dist2(a + ab * t, p) < 0.45 * S + 1.4 then
							foe.handWait[climber] = now + 0.8
							run.Director.hurtClimber(run, climber, 1, "the Hour Keeper's hand")
						end
					end
				end
			end
		end,
	}

	-- The Last Light --------------------------------------------------------------
	-- The tower's last flame drinks the lanterns to grow brighter; relight
	-- them to dim it. Low, it puts every lantern out and can only be struck
	-- in light.

	kinds.last_light = {
		setup = function(_run, foe)
			foe.radiance = 0
			foe.drainTimer = 7.5
			foe.channel = nil
			foe.volleyTimer = 2.2
			foe.dark = false
			local light = Instance.new("PointLight")
			light.Color = Color3.fromHex("b9a0ff")
			light.Range = 18
			light.Brightness = 1
			light.Parent = foe.body
			foe.glow = light
		end,
		behave = function(run, foe, dt, c)
			local now = os.clock()
			if not foe.dark and foe.hp < foe.maxHp * 0.35 then
				foe.dark = true
				foe.channel = nil
				for _, lantern in foe.room.lanterns do
					run.Director.snuff(run, foe.room, lantern)
				end
				foe.speed *= 1.3
				announce(run, "The Last Light swallows the lanterns", "Only light can touch it now.")
			end
			if foe.dark then
				foe.litCheck = (foe.litCheck or 0) - dt
				if foe.litCheck <= 0 then
					foe.litCheck = 0.2
					local lit = Foes.litAt(run, foe.room, foe.position, true)
					if lit ~= foe.targetable then
						foe.targetable = lit
						Foes.setFade(foe, if lit then 0 else 0.6)
					end
				end
			end
			if foe.channel then
				local lantern = foe.channel.lantern
				if not lantern.burning then
					foe.channel = nil
				elseif foe.channel.taken >= 30 then
					foe.channel = nil
					table.insert(
						run.hitQueue,
						{ p = Foes.center(foe) + Vector3.new(0, 4, 0), r = "Interrupted", c = Color3.fromHex("ffe0a0") }
					)
				elseif now >= foe.channel.doneAt then
					foe.channel = nil
					run.Director.snuff(run, foe.room, lantern)
					foe.radiance = math.min(4, foe.radiance + 1)
					Spells.fx(
						run,
						{ t = "beam", a = lantern.position + Vector3.new(0, 8, 0), b = Foes.center(foe), c = Color3.fromHex("b9a0ff") }
					)
				end
				return Vector3.zero
			end
			if not foe.dark then
				foe.drainTimer -= dt
				if foe.drainTimer <= 0 then
					foe.drainTimer = 7.5
					local best, bestDist = nil, math.huge
					for _, lantern in foe.room.lanterns do
						if lantern.burning then
							local d = dist2(lantern.position, foe.position)
							if d < bestDist then
								best, bestDist = lantern, d
							end
						end
					end
					if best then
						foe.channel = { lantern = best, doneAt = now + 1.2, taken = 0 }
						Spells.fx(run, { t = "warn", p = best.position, r = 2 * S, d = 1.2, c = Color3.fromHex("b9a0ff") })
						return Vector3.zero
					end
				end
			end
			if foe.glow then
				foe.glow.Brightness = 1 + foe.radiance * 0.6
			end
			if not c.to then
				return Vector3.zero
			end
			foe.volleyTimer -= dt * (1 + 0.15 * foe.radiance)
			if foe.volleyTimer <= 0 then
				foe.volleyTimer = 2.2
				mirrorVolley(run, foe, c)
			end
			return strafe(foe, c, 8, 5)
		end,
		onHit = function(_run, foe, dealt)
			if foe.channel then
				foe.channel.taken += dealt
			end
		end,
		damageScale = function(_run, foe)
			return 1 - 0.12 * foe.radiance
		end,
		onRelight = function(run, foe)
			if foe.radiance > 0 then
				foe.radiance -= 1
				table.insert(run.hitQueue, { p = Foes.center(foe) + Vector3.new(0, 4, 0), r = "Dimmed", c = Color3.fromHex("ffe0a0") })
			end
		end,
		onDeath = function(run, foe)
			for _, lantern in foe.room.lanterns do
				run.Director.relight(run, foe.room, lantern, nil)
			end
			for _, climber in run.climbersList do
				climber.kindleHeat = Config.KINDLE_MAX
				Party.publish(climber)
			end
		end,
	}

	require(script.Parent.Lessons)(Foes, Spells, Party, WorldBuilder, kinds)
	return kinds
end
