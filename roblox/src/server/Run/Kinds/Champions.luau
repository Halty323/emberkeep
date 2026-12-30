--!nonstrict
-- The six champions that wake in the tower (Shared/Waking). One stands in
-- for a whole fight, in a room marked on the map, and each asks for
-- something no ordinary foe does:
--
--   The Grand Mimic      a chest until you come close; wait out its bite
--   The Kegmaster        shoot his kegs and they roll back at him
--   The Lamp Thief King  relight what he stole and his armour comes off
--   The Swarm Mother     clear her brood, or lead it away from her
--   The Duelist          red means dash; blue means hold your fire
--   The Bellringer       four tolls, always in the same order

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Config = require(Shared.Config)

return function(Foes, Spells, Party, WorldBuilder)
	local S = Foes.S
	local dist2 = Foes.dist2
	local kinds = {}

	local RED = Color3.fromHex("f06a52")
	local BLUE = Color3.fromHex("8fc4ff")

	local function word(run, foe, text: string, color: Color3)
		table.insert(run.hitQueue, { p = Foes.center(foe) + Vector3.new(0, foe.height / 2 + 1, 0), r = text, c = color })
	end

	local function aimAt(foe, c): (Vector3, Vector3)
		local origin = Foes.center(foe) + c.dir * (foe.radius + 1)
		local aim = c.to + Vector3.new(0, 2.5, 0) - origin
		return origin, if aim.Magnitude > 0.01 then aim.Unit else c.dir
	end

	local function around(foe, c, far: number, near: number): Vector3
		if c.dist > far * S then
			return c.dir
		elseif c.dist < near * S then
			return -c.dir * 0.8
		end
		local side = if math.floor(foe.age / 3) % 2 == 0 then 1 else -1
		return c.dir:Cross(Vector3.yAxis) * side * 0.6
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

	-- The Grand Mimic ----------------------------------------------------------------

	local function bite(run, foe, dir: Vector3)
		foe.chargeDir = dir
		foe.chargeSpeed = 8 * S
		foe.chargeLength = 0.45
		Foes.windup(run, foe, 0.75, foe.radius + 3, RED, function()
			foe.chargeTime = foe.chargeLength
		end)
	end

	kinds.grand_mimic = {
		body = function(foe)
			local r, h = foe.radius, foe.height
			local gold = Color3.fromHex("e0b050")
			local lid = Foes.addPiece(
				foe,
				"Lid",
				Vector3.new(r * 2.1, h * 0.28, r * 2.1),
				Color3.fromHex("6b4522"),
				Enum.Material.Wood,
				0,
				CFrame.new(0, h * 0.55, 0)
			)
			foe.lid = lid
			for _, x in { -0.7, 0.7 } do
				Foes.addPiece(foe, "Band", Vector3.new(0.35, h * 1.05, r * 2.05), gold, Enum.Material.Metal, 0, CFrame.new(x * r, 0, 0))
			end
			for i = -2, 2 do
				Foes.addPiece(
					foe,
					"Tooth",
					Vector3.new(r * 0.24, r * 0.4, r * 0.2),
					Color3.fromHex("f4ead2"),
					Enum.Material.SmoothPlastic,
					0,
					CFrame.new(i * r * 0.36, h * 0.34, -r * 0.98) * CFrame.Angles(0, 0, math.rad(45))
				)
			end
		end,
		setup = function(run, foe)
			foe.asleep = true
			foe.contact = false
			foe.throwTimer = 1.6
			foe.biteTimer = 3.5
			foe.sleepLeft = 9
			foe.position = Foes.groundOf(run, foe.room.anchor)
		end,
		behave = function(run, foe, dt, c)
			if foe.asleep then
				foe.sleepLeft -= dt
				if c.dist < 4.2 * S or foe.sleepLeft <= 0 or foe.hp < foe.maxHp then
					foe.asleep = false
					foe.contact = true
					foe.graceUntil = os.clock() + 0.7
					word(run, foe, "It has teeth!", RED)
					Spells.fx(run, { t = "shake", m = 0.35, p = foe.position })
					Spells.fx(run, { t = "ring", p = foe.position, r = 3 * S, c = foe.def.color })
				end
				return Vector3.zero
			end
			if not c.to then
				return Vector3.zero
			end
			foe.throwTimer -= dt
			foe.biteTimer -= dt
			if foe.biteTimer <= 0 and c.dist < 6 * S then
				foe.biteTimer = 4.2
				bite(run, foe, c.dir)
				return Vector3.zero
			end
			if foe.throwTimer <= 0 then
				foe.throwTimer = 2.8
				-- Its own treasure: a scatter to weave through, then one more coin
				-- where you are going to be.
				local origin, aim = aimAt(foe, c)
				Spells.hostileFan(run, origin, aim, 5, 0.95)
				Foes.lob(run, foe, c.to, 1.1, 1 * S, Color3.fromHex("e0b050"), function(at)
					Spells.fx(run, { t = "ring", p = at, r = 1 * S, c = Color3.fromHex("e0b050"), s = "coin" })
					Foes.hurtNear(run, at, 1 * S + 1, "the Grand Mimic's treasure", true)
				end)
			end
			return c.dir
		end,
		chargeEnded = function(_run, foe)
			-- It bit nothing: its jaw hangs open.
			foe.openUntil = os.clock() + 1.3
			foe.dazedUntil = os.clock() + 1.3
		end,
		hitWall = function(run, foe)
			foe.openUntil = os.clock() + 1.8
			foe.dazedUntil = os.clock() + 1.8
			word(run, foe, "Stuck!", Color3.fromHex("ffe0a0"))
		end,
		damageScale = function(_run, foe)
			return if (foe.openUntil or 0) > os.clock() then 1.7 else 1
		end,
	}

	-- The Kegmaster ------------------------------------------------------------------

	kinds.kegmaster = {
		body = function(foe)
			local r, h = foe.radius, foe.height
			Foes.addPiece(
				foe,
				"KegOnBack",
				Vector3.new(r * 1.5, r * 1.2, r * 1.2),
				Color3.fromHex("9a6a3a"),
				Enum.Material.WoodPlanks,
				0,
				CFrame.new(0, h * 0.2, r * 1.2),
				{ shape = Enum.PartType.Cylinder }
			)
		end,
		setup = function(_run, foe)
			foe.kegTimer = 1.4
		end,
		behave = function(run, foe, dt, c)
			if not c.to then
				return Vector3.zero
			end
			foe.kegTimer -= dt
			if foe.kegTimer <= 0 and countKind(run, foe.room, "keg") < 4 then
				local half = foe.hp < foe.maxHp * 0.5
				foe.kegTimer = if half then 2.3 else 3
				local dir = c.dir
				Spells.fx(run, {
					t = "line",
					a = foe.position,
					b = foe.position + dir * 12 * S,
					w = 1 * S,
					d = 0.7,
					c = RED,
				})
				Foes.windup(run, foe, 0.7, foe.radius + 1.5, RED, function()
					for _, turn in if half then { -0.22, 0.22 } else { 0 } do
						local d = Spells.yaw(dir, turn)
						local keg =
							Foes.spawn(run, "keg", foe.room, foe.position + d * (foe.radius + 2.4), { summoned = true, keeper = foe })
						keg.roll = d
						keg.keeper = foe
						keg.harmName = "a rolling keg"
					end
				end)
				return Vector3.zero
			end
			return around(foe, c, 9, 5)
		end,
		onDeath = function(run, foe)
			for _, other in table.clone(run.foes) do
				if other.alive and other.kind == "keg" and other.room == foe.room then
					other.burst = true
					Foes.kill(run, other, nil)
				end
			end
		end,
	}

	local function burstKeg(run, keg)
		if not keg.alive then
			return
		end
		keg.burst = true
		local at = keg.position
		Spells.fx(run, { t = "burst", p = Foes.center(keg), c = Color3.fromHex("ffb070"), n = 16, s = "blast" })
		Spells.fx(run, { t = "ring", p = at, r = 1.7 * S, c = RED })
		if not keg.sentBack then
			Foes.hurtNear(run, at, 1.7 * S, "a rolling keg")
		end
		Foes.kill(run, keg, nil)
	end

	kinds.keg = {
		turns = false,
		body = function(foe)
			local barrel = foe.parts[1].part
			barrel.Shape = Enum.PartType.Cylinder
			barrel.Material = Enum.Material.WoodPlanks
			barrel.Size = Vector3.new(foe.height * 1.3, foe.height, foe.height)
			foe.parts[1].offset = CFrame.identity
		end,
		behave = function(run, foe, dt)
			if not foe.roll then
				return Vector3.zero
			end
			local speed = (if foe.sentBack then 11 else 6.5) * S
			local to = foe.position + foe.roll * speed * dt
			foe.rolled = (foe.rolled or 0) + speed * dt
			foe.facing = foe.roll:Cross(Vector3.yAxis)
			local wall = Spells.wallHit(run, Foes.center(foe), Foes.center(foe) + foe.roll * (speed * dt + foe.radius), true)
			if wall or foe.rolled > 34 * S or not WorldBuilder.inside(run.world, foe.room, to, 1) then
				burstKeg(run, foe)
				return Vector3.zero
			end
			foe.position = Vector3.new(to.X, foe.position.Y, to.Z)
			if foe.sentBack then
				for _, other in run.foes do
					if other ~= foe and other.alive and other.targetable and not other.inert then
						if dist2(other.position, foe.position) < other.radius + foe.radius + 0.8 then
							local owner = foe.sentBy
							if other.kind == "kegmaster" then
								word(run, other, "Right back!", Color3.fromHex("ffe0a0"))
								run.Gifts.daze(other, 1.4)
							end
							Foes.damage(
								run,
								other,
								30 + other.maxHp * 0.12,
								{ owner = owner, cause = "blast", dir = foe.roll, knockback = 2 }
							)
							burstKeg(run, foe)
							return Vector3.zero
						end
					end
				end
			else
				for _, climber in run.climbersList do
					local root = Party.root(climber)
					if
						root
						and not climber.downed
						and dist2(root.Position, foe.position) < foe.radius + 1.8
						and Foes.onGround(run, root, 6)
					then
						burstKeg(run, foe)
						return Vector3.zero
					end
				end
			end
			return Vector3.zero
		end,
		onHit = function(run, foe, _dealt, info)
			if foe.sentBack or foe.burst or not info.owner then
				return
			end
			foe.sentBack = true
			foe.sentBy = info.owner
			foe.rolled = 0
			local keeper = foe.keeper
			local dir = if keeper and keeper.alive then keeper.position - foe.position else -(foe.roll or Vector3.new(0, 0, 1))
			foe.roll = Foes.flat(dir)
			Spells.fx(run, { t = "ring", p = foe.position, r = 1 * S, c = Color3.fromHex("ffe0a0") })
		end,
		-- A hit sends it rolling; only its own burst breaks it.
		allowDeath = function(_run, foe)
			return foe.burst == true
		end,
	}

	-- The Lamp Thief King ----------------------------------------------------------------

	local MOST_LAMPS = 3

	local function wearLamps(foe)
		for i, lamp in foe.lamps do
			lamp.part.Transparency = if i <= foe.stolen then 0 else 1
			lamp.base = lamp.part.Transparency
		end
		foe.glow.Brightness = 0.4 + 1.1 * foe.stolen
		foe.lightReach = nil
	end

	kinds.lamp_thief = {
		body = function(foe)
			local r, h = foe.radius, foe.height
			foe.lamps = {}
			for i = 1, MOST_LAMPS do
				local a = (i - 2) * 1.1
				local _, entry = Foes.addPiece(
					foe,
					"StolenLamp",
					Vector3.one * r * 0.75,
					Color3.fromHex("ffcf6a"),
					Enum.Material.Neon,
					1,
					CFrame.new(math.sin(a) * r * 1.5, h * 0.25, -math.cos(a) * r * 0.6),
					{ shape = Enum.PartType.Ball }
				)
				table.insert(foe.lamps, entry)
			end
			for i = -1, 1 do
				Foes.addPiece(
					foe,
					"Crown",
					Vector3.new(r * 0.3, r * 0.6, r * 0.2),
					Color3.fromHex("d9b45a"),
					Enum.Material.Metal,
					0,
					CFrame.new(i * r * 0.5, h * 0.58, 0)
				)
			end
			local glow = Instance.new("PointLight")
			glow.Color = Color3.fromHex("ffcf6a")
			glow.Range = 16
			glow.Brightness = 0.4
			glow.Parent = foe.body
			foe.glow = glow
		end,
		setup = function(_run, foe)
			foe.stolen = 0
			foe.stealTimer = 1.2
			foe.throwTimer = 2.2
			foe.flashTimer = 5
		end,
		behave = function(run, foe, dt, c)
			foe.stealTimer -= dt
			-- He runs for the nearest burning lantern and takes its light.
			if foe.stolen < MOST_LAMPS and foe.stealTimer <= 0 then
				local best, near = nil, math.huge
				for _, lantern in foe.room.lanterns do
					local d = dist2(lantern.position, foe.position)
					if lantern.burning and d < near then
						best, near = lantern, d
					end
				end
				if best then
					if near < foe.radius + 3.5 then
						foe.stealTimer = 3.5
						Foes.windup(run, foe, 0.6, foe.radius + 1.5, Color3.fromHex("ffcf6a"), function()
							if best.burning then
								run.Director.snuff(run, foe.room, best)
								best.stolenBy = foe
								foe.stolen += 1
								wearLamps(foe)
								word(run, foe, "Stolen!", Color3.fromHex("ffcf6a"))
							end
						end)
						return Vector3.zero
					end
					return Foes.flat(best.position - foe.position) * 1.25
				end
			end
			if not c.to then
				return Vector3.zero
			end
			foe.throwTimer -= dt
			if foe.throwTimer <= 0 then
				foe.throwTimer = 2.4
				local origin, aim = aimAt(foe, c)
				Spells.hostileFan(run, origin, aim, 2 + foe.stolen, 0.25 * (1 + foe.stolen))
			end
			foe.flashTimer -= dt
			if foe.stolen >= 2 and foe.flashTimer <= 0 then
				foe.flashTimer = 6
				Foes.windup(run, foe, 0.9, 4 * S, Color3.fromHex("ffcf6a"), function()
					Spells.fx(run, { t = "ring", p = foe.position, r = 4 * S, c = Color3.fromHex("ffcf6a") })
					Foes.hurtNear(run, foe.position, 4 * S, "the Lamp Thief King's light")
				end)
				return Vector3.zero
			end
			return around(foe, c, 7, 4)
		end,
		damageScale = function(_run, foe)
			return 1 - 0.27 * foe.stolen
		end,
		onRelight = function(run, foe, lantern)
			if lantern and lantern.stolenBy == foe and foe.stolen > 0 then
				lantern.stolenBy = nil
				foe.stolen -= 1
				foe.stealTimer = 4
				wearLamps(foe)
				run.Gifts.daze(foe, 1)
				word(run, foe, "Taken back!", Color3.fromHex("ffe0a0"))
			end
		end,
		onDeath = function(run, foe)
			for _, lantern in foe.room.lanterns do
				if lantern.stolenBy == foe then
					lantern.stolenBy = nil
					run.Director.relight(run, foe.room, lantern, nil)
				end
			end
		end,
	}

	-- The Swarm Mother -------------------------------------------------------------------

	local MOST_BROOD = 8
	local SHIELD = 3.6 * S

	local function hatch(run, foe, count: number)
		for i = 1, math.min(count, MOST_BROOD - countKind(run, foe.room, "brood")) do
			local a = i / count * math.pi * 2 + foe.age
			local child = Foes.spawn(
				run,
				"brood",
				foe.room,
				foe.position + Vector3.new(math.cos(a), 0, math.sin(a)) * 2 * S,
				{ summoned = true, keeper = foe }
			)
			child.keeper = foe
			child.place = a
		end
	end

	kinds.swarm_mother = {
		setup = function(run, foe)
			foe.hatchTimer = 7
			foe.spitTimer = 2.5
			hatch(run, foe, 6)
			foe.shieldCheck = 0
			foe.shield = 1
		end,
		behave = function(run, foe, dt, c)
			foe.shieldCheck -= dt
			if foe.shieldCheck <= 0 then
				foe.shieldCheck = 0.2
				local close = 0
				for _, other in run.foes do
					if other.alive and other.kind == "brood" and other.keeper == foe and dist2(other.position, foe.position) < SHIELD then
						close += 1
					end
				end
				foe.shield = if close >= 3 then 0.15 elseif close >= 1 then 0.6 else 1.35
			end
			foe.hatchTimer -= dt
			if foe.hatchTimer <= 0 then
				foe.hatchTimer = 8
				Foes.windup(run, foe, 0.8, foe.radius + 2, foe.def.color, function()
					hatch(run, foe, 4)
				end)
				return Vector3.zero
			end
			if not c.to then
				return Vector3.zero
			end
			foe.spitTimer -= dt
			if foe.spitTimer <= 0 then
				foe.spitTimer = 3.2
				local origin, aim = aimAt(foe, c)
				Spells.hostileFan(run, origin, aim, 3, 0.5)
			end
			return around(foe, c, 8, 5)
		end,
		damageScale = function(_run, foe)
			return foe.shield or 1
		end,
		onDeath = function(run, foe)
			for _, other in table.clone(run.foes) do
				if other.alive and other.kind == "brood" and other.keeper == foe then
					Foes.kill(run, other, nil)
				end
			end
		end,
	}

	kinds.brood = {
		-- It leaves its mother for anyone who comes near: that is how to lead
		-- it away.
		behave = function(_run, foe, _dt, c)
			local mother = foe.keeper
			if not mother or not mother.alive then
				return c.dir
			end
			local home = dist2(mother.position, foe.position)
			if c.to and dist2(c.to, mother.position) < 5.5 * S and home < 9 * S then
				foe.chasing = os.clock() + 2.5
			end
			if c.to and (foe.chasing or 0) > os.clock() then
				return c.dir
			end
			local a = (foe.place or 0) + foe.age * 1.6
			local spot = mother.position + Vector3.new(math.cos(a), 0, math.sin(a)) * 2.2 * S
			local to = spot - foe.position
			return if Vector3.new(to.X, 0, to.Z).Magnitude > 1.5 then Foes.flat(to) else Vector3.zero
		end,
	}

	-- The Duelist -------------------------------------------------------------------------

	kinds.duelist = {
		body = function(foe)
			local r, h = foe.radius, foe.height
			foe.blade = Foes.addPiece(
				foe,
				"Blade",
				Vector3.new(0.3, 0.3, h * 0.95),
				Color3.fromHex("f0e0d0"),
				Enum.Material.Neon,
				0,
				CFrame.new(r * 1.3, h * 0.05, -h * 0.4)
			)
		end,
		setup = function(_run, foe)
			foe.nextMove = 1.2
			foe.moves = 0
		end,
		behave = function(run, foe, dt, c)
			local now = os.clock()
			if (foe.guardUntil or 0) > now then
				return Vector3.zero -- blade up: hold your fire
			end
			if not c.to then
				return Vector3.zero
			end
			foe.nextMove -= dt
			if foe.nextMove <= 0 and c.dist < 9 * S then
				foe.moves += 1
				if foe.moves % 3 == 0 then
					-- The guard: blue. Whatever hits it now comes back.
					foe.nextMove = 1.6
					foe.guardUntil = now + 1.2
					foe.blade.Color = BLUE
					word(run, foe, "En garde", BLUE)
					Spells.fx(run, { t = "warn", p = foe.position, r = foe.radius + 2, d = 1.2, c = BLUE })
					return Vector3.zero
				end
				-- The lunge: red. Dash through it or step aside, then answer.
				local double = foe.hp < foe.maxHp * 0.5
				foe.nextMove = 2.6
				local function lunge(dir: Vector3, warning: number, again: boolean)
					local from = foe.position
					local reach = 0
					for step = 1, 12 do
						if not WorldBuilder.inside(run.world, foe.room, from + dir * step * 0.6 * S, foe.radius + 1) then
							break
						end
						reach = step * 0.6 * S
					end
					local to = from + dir * reach
					foe.facing = dir
					Spells.fx(run, { t = "line", a = from, b = to, w = 1 * S, d = warning, c = RED })
					Foes.windup(run, foe, warning, foe.radius + 1, RED, function()
						Spells.fx(run, { t = "beam", a = from + Vector3.new(0, 3, 0), b = to + Vector3.new(0, 3, 0), c = RED })
						Foes.hurtLine(run, from, to, 0.5 * S + 1.2, "the Duelist's lunge")
						foe.position = Vector3.new(to.X, foe.position.Y, to.Z)
						local at = Foes.targetPosition(run, foe)
						if again and at then
							lunge(Foes.flat(at - foe.position), 0.42, false)
						else
							foe.openUntil = os.clock() + 1.2
							foe.dazedUntil = os.clock() + 1.2
							word(run, foe, "Open!", Color3.fromHex("ffe0a0"))
						end
					end)
				end
				lunge(c.dir, 0.62, double)
				return Vector3.zero
			end
			return around(foe, c, 5.5, 3.5)
		end,
		after = function(_run, foe)
			if foe.guardUntil and foe.guardUntil <= os.clock() then
				foe.guardUntil = nil
				foe.blade.Color = Color3.fromHex("f0e0d0")
			end
		end,
		damageScale = function(run, foe, info)
			if (foe.guardUntil or 0) > os.clock() then
				if info.owner and info.cause ~= "dot" and (foe.riposteAt or 0) < os.clock() then
					foe.riposteAt = os.clock() + 0.3
					local root = Party.root(info.owner)
					if root then
						local from = Foes.center(foe)
						local to = root.Position - from
						if to.Magnitude > 0.1 then
							local actor = run.actor
							run.actor = foe
							Spells.hostile(run, from + to.Unit * (foe.radius + 1), to.Unit, Config.HOSTILE_SHOT_SPEED * 1.2)
							run.actor = actor
						end
					end
				end
				return 0
			end
			return if (foe.openUntil or 0) > os.clock() then 1.6 else 0.8
		end,
	}

	-- The Bellringer ------------------------------------------------------------------------

	local GOLD = Color3.fromHex("d8c07a")
	local TOLLS = {
		{
			name = "Haste",
			ring = function(run, foe)
				for _, other in run.foes do
					if other.alive and other.room == foe.room and not other.inert then
						other.auraHaste = os.clock() + 4
					end
				end
			end,
		},
		{
			name = "Echo",
			ring = function(run, foe)
				Foes.wave(run, foe, foe.position, 5 * S, 12 * S, "the Bellringer's toll", GOLD, nil, 28)
			end,
		},
		{
			name = "Hail",
			ring = function(_run, foe)
				-- On the beat: one, two, three, each where you stand as it rings.
				foe.beats = 3
				foe.beatWait = 0
			end,
		},
		{
			name = "Hush",
			ring = function(run, foe)
				for _, shot in run.shots do
					if shot.alive and not shot.friendly then
						Spells.endShot(run, shot)
					end
				end
				foe.openUntil = os.clock() + 3
				foe.dazedUntil = os.clock() + 3
			end,
		},
	}

	kinds.bellringer = {
		body = function(foe)
			local r, h = foe.radius, foe.height
			foe.bell = Foes.addPiece(
				foe,
				"Bell",
				Vector3.new(r * 1.5, r * 1.6, r * 1.5),
				Color3.fromHex("c9a045"),
				Enum.Material.Metal,
				0,
				CFrame.new(0, h * 0.72, 0),
				{ shape = Enum.PartType.Ball }
			)
		end,
		setup = function(_run, foe)
			foe.tollTimer = 2
			foe.toll = 0
		end,
		behave = function(run, foe, dt, c)
			if (foe.beats or 0) > 0 then
				foe.beatWait -= dt
				if foe.beatWait <= 0 then
					foe.beatWait = 0.55
					foe.beats -= 1
					for _, climber in run.climbersList do
						local root = Party.root(climber)
						if root and not climber.downed then
							Foes.lob(run, foe, Foes.groundOf(run, root.Position), 0.8, 1.2 * S, GOLD, function(at)
								Spells.fx(run, { t = "ring", p = at, r = 1.2 * S, c = GOLD })
								Foes.hurtNear(run, at, 1.2 * S, "the Bellringer's toll", true)
							end)
						end
					end
				end
			end
			foe.tollTimer -= dt
			if foe.tollTimer <= 0 then
				foe.tollTimer = 5
				foe.toll = foe.toll % #TOLLS + 1
				local toll = TOLLS[foe.toll]
				Foes.windup(run, foe, 0.8, foe.radius + 2, GOLD, function()
					word(run, foe, toll.name, GOLD)
					Spells.fx(run, { t = "ring", p = foe.position, r = 7 * S, c = GOLD, s = "stair" })
					Spells.fx(run, { t = "shake", m = 0.2, p = foe.position })
					toll.ring(run, foe)
				end)
				return Vector3.zero
			end
			return if c.to then around(foe, c, 7, 4) else Vector3.zero
		end,
		damageScale = function(_run, foe)
			return if (foe.openUntil or 0) > os.clock() then 1.6 else 0.85
		end,
	}

	-- A Mosskeeper that remembers grows hearts that are not its own.
	kinds.false_heart = {
		body = function(foe)
			local heart = foe.parts[1]
			heart.part.Material = Enum.Material.Neon
			heart.part.Transparency = 0.15
			heart.base = 0.15
		end,
		-- It beats until someone comes near, or until it is ripe.
		behave = function(run, foe, _dt, c)
			if c.dist < 1.5 * S or foe.age > 9 then
				Foes.windup(run, foe, 0.55, 1.6 * S, Color3.fromHex("c9d47a"), function()
					Foes.kill(run, foe, nil)
				end)
			end
			return Vector3.zero
		end,
		onDeath = function(run, foe)
			Spells.fx(run, { t = "ring", p = foe.position, r = 1.6 * S, c = Color3.fromHex("c9d47a") })
			if run.residue then
				run.residue:addCloud(foe.position, 1.6 * S, "spores")
			end
		end,
	}

	return kinds
end
