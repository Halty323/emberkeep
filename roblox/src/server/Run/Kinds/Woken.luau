--!nonstrict
-- The ten ordinary foes that wake in the tower (Shared/Waking). Each asks
-- for something other than shooting at it:
--
--   Doorkeeper   a door for a shield: go round, over, or dash through it
--   Pilferer     takes coins and runs for a door: catch it
--   Mender       heals along a thread: walk through the thread
--   Kegling      a walking keg: pop it among its friends
--   Sighter      a long line of light, then a shot along it: hide
--   Mimic        a chest or a heart that blinks: strike it first
--   Angler       its lure floats over a pool: shoot the lure
--   Tocker       moves only while you move: stand still and aim
--   Shade        dashes and casts like a Keeper: strike after its dash
--   Sunspot      a burning patch that spreads: strike it early

return function(Foes, Spells, Party, WorldBuilder)
	local S = Foes.S
	local flat = Foes.flat
	local dist2 = Foes.dist2
	local kinds = {}

	local RED = Color3.fromHex("f06a52")
	local GOLD = Color3.fromHex("ffd27a")
	local FIRE = Color3.fromHex("ff8a3a")

	local function word(run, foe, text: string, color: Color3)
		table.insert(run.hitQueue, { p = Foes.center(foe) + Vector3.new(0, foe.height / 2 + 1, 0), r = text, c = color })
	end

	local function aimAt(foe, c): (Vector3, Vector3)
		local origin = Foes.center(foe) + c.dir * (foe.radius + 0.6)
		local aim = c.to + Vector3.new(0, 2.5, 0) - origin
		return origin, if aim.Magnitude > 0.01 then aim.Unit else c.dir
	end

	-- Everyone a foe could hurt.
	local function standing(run): { any }
		local out = {}
		for _, climber in run.climbersList do
			local root = Party.root(climber)
			if root and not climber.downed and not climber.spectating then
				table.insert(out, { climber = climber, root = root })
			end
		end
		return out
	end

	-- Others in its room that fight on.
	local function mates(run, foe): { any }
		local out = {}
		for _, other in run.foes do
			if other ~= foe and other.alive and not other.inert and other.room == foe.room then
				table.insert(out, other)
			end
		end
		return out
	end

	-- Doorkeeper --------------------------------------------------------------------

	local DOOR_AHEAD = 0.9 -- studs in front of its body
	local SHELTERS = {
		spitter = true,
		bailer = true,
		sporecap = true,
		scrivener = true,
		lampwright = true,
		bellows = true,
		prism = true,
		chime = true,
		mender = true,
		sighter = true,
	}

	kinds.doorkeeper = {
		turns = false,
		body = function(foe)
			local w, h = foe.radius * 3.5, foe.height * 1.08
			local ahead = -(foe.radius + DOOR_AHEAD)
			foe.doorPieces = {}
			local function piece(name: string, size: Vector3, color: string, material: Enum.Material, at: Vector3)
				local p, entry = Foes.addPiece(foe, name, size, Color3.fromHex(color), material, 0, CFrame.new(at))
				table.insert(foe.doorPieces, { entry = entry, up = entry.offset })
				return p
			end
			foe.door = piece("Door", Vector3.new(w, h, 0.6), "7a5230", Enum.Material.Wood, Vector3.new(0, 0, ahead))
			for _, y in { -0.3, 0.3 } do
				piece("Band", Vector3.new(w * 1.02, 0.5, 0.75), "4f4a48", Enum.Material.Metal, Vector3.new(0, y * h, ahead))
			end
			piece("Knocker", Vector3.new(0.9, 0.9, 0.5), "e0b050", Enum.Material.Metal, Vector3.new(w * 0.3, 0, ahead - 0.45))
			foe.bigDoor = { w = w, h = h, ahead = foe.radius + DOOR_AHEAD }
		end,
		setup = function(run, foe)
			foe.timer = 2.5
			run.shields = run.shields or {}
			table.insert(run.shields, foe)
		end,
		behave = function(run, foe, dt, c)
			if not c.to then
				return Vector3.zero
			end
			-- It turns slowly: a quick climber gets round it.
			local want = math.atan2(c.dir.X, c.dir.Z)
			local have = math.atan2(foe.facing.X, foe.facing.Z)
			local delta = (want - have + math.pi) % (2 * math.pi) - math.pi
			local step = math.clamp(delta, -1.25 * dt, 1.25 * dt)
			foe.facing = Vector3.new(math.sin(have + step), 0, math.cos(have + step))
			if foe.timer <= 0 and c.dist < 2.8 * S and math.abs(delta) < 0.7 then
				foe.timer = 3.4
				foe.chargeDir = foe.facing
				foe.chargeSpeed = 7.5 * S
				foe.chargeLength = 0.3
				Foes.windup(run, foe, 0.6, foe.radius + 3, RED, nil)
				return Vector3.zero
			end
			return if c.dist > 1.6 * S then c.dir * 0.85 else Vector3.zero
		end,
		-- A dash goes straight through, and the door with it.
		dashed = function(run, foe)
			if not foe.bigDoor or foe.bigDoor.downUntil then
				return
			end
			foe.bigDoor.downUntil = os.clock() + 4
			foe.dazedUntil = os.clock() + 1.4
			foe.windup, foe.onWindup, foe.chargeTime = 0, nil, 0
			for _, p in foe.doorPieces do
				p.entry.offset = CFrame.new(0, -foe.height / 2 + 0.4, -foe.height * 0.5) * CFrame.Angles(math.rad(90), 0, 0) * p.up
			end
			word(run, foe, "Knocked open", GOLD)
			Spells.fx(run, { t = "ring", p = foe.position, r = 2 * S, c = Color3.fromHex("a08462"), s = "break_wood" })
		end,
		after = function(run, foe, dt)
			if foe.bigDoor.downUntil and os.clock() > foe.bigDoor.downUntil then
				foe.bigDoor.downUntil = nil
				for _, p in foe.doorPieces do
					p.entry.offset = p.up
				end
			end
			-- Whoever fights from afar comes to stand behind it.
			foe.calls = (foe.calls or 0) - dt
			if foe.calls <= 0 then
				foe.calls = 0.4
				local slot = 0
				for _, other in mates(run, foe) do
					if SHELTERS[other.kind] and slot < 3 and dist2(other.position, foe.position) < 9 * S then
						local across = foe.facing:Cross(Vector3.yAxis) * ((slot % 3) - 1) * 1.1 * S
						other.shelter = {
							at = foe.position - foe.facing * (foe.radius + other.radius + 2) + across,
							untilAt = os.clock() + 0.7,
						}
						slot += 1
					end
				end
			end
		end,
	}

	-- Pilferer ----------------------------------------------------------------------

	local MOST_COINS = 15
	local SQUEEZE = 1.1 -- seconds under the door

	-- Just inside a door, the one it is least likely to be caught on the way to.
	local function wayOut(run, foe): Vector3
		local best, most = nil, -math.huge
		for _, id in foe.room.doors do
			local portal = run.world.plan.portals[id]
			if not portal.concealed then
				local edge = WorldBuilder.cellCenter(run.world.origin, portal.cell.x, portal.cell.z)
					+ Vector3.new(portal.dir.x, 0, portal.dir.z) * 24
				local at = WorldBuilder.wayIn(run.world, foe.room, edge)
				local near = math.huge
				for _, one in standing(run) do
					near = math.min(near, dist2(one.root.Position, at))
				end
				local score = near - 0.5 * dist2(at, foe.position)
				if score > most then
					best, most = at, score
				end
			end
		end
		return best or foe.room.anchor
	end

	kinds.pilferer = {
		setup = function(_run, foe)
			foe.contact = false
			foe.timer = 0.6
		end,
		body = function(foe)
			local r = foe.radius
			local sack = Foes.addPiece(
				foe,
				"Sack",
				Vector3.one * r * 1.5,
				Color3.fromHex("b08d57"),
				Enum.Material.Fabric,
				0,
				CFrame.new(0, r * 0.7, r * 1.0),
				{ shape = Enum.PartType.Ball }
			)
			foe.sack = sack
		end,
		behave = function(run, foe, dt, c)
			if foe.took then
				local d = Vector3.new(foe.exit.X - foe.position.X, 0, foe.exit.Z - foe.position.Z)
				if d.Magnitude > 2.5 then
					foe.squeeze = nil
					return Foes.steer(run, foe, d.Unit * 1.45, foe.exit)
				end
				-- Under the door, legs kicking.
				foe.squeeze = (foe.squeeze or SQUEEZE) - dt
				if foe.squeeze <= 0 then
					if foe.took > 0 and foe.victim then
						word(run, foe, "It got away", RED)
						run.Director.feed(run, foe.victim, `lost {foe.took} coins to a Pilferer`, Color3.fromHex("d0a060"))
					end
					Foes.banish(run, foe)
				end
				return Vector3.zero
			end
			if not c.to then
				return Vector3.zero
			end
			if c.dist < foe.radius + 2.2 and foe.timer <= 0 then
				local climber = c.climber
				local n = math.min(MOST_COINS, climber.coins, math.max(3, math.ceil(climber.coins * 0.35)))
				n = math.floor(n)
				if n <= 0 then
					-- Empty pockets: a kick in the shin, and off it goes.
					run.Director.hurtClimber(run, climber, 1, "a Pilferer")
					foe.took, foe.exit = 0, wayOut(run, foe)
					return Vector3.zero
				end
				climber.coins -= n
				Party.publish(climber)
				foe.took, foe.victim, foe.exit = n, climber, wayOut(run, foe)
				foe.sack.Size *= 1.5
				foe.model:SetAttribute("Quarry", true)
				word(run, foe, `-{n} coins`, RED)
				Spells.fx(run, { t = "burst", p = Foes.center(foe), c = GOLD, n = 10, s = "coin" })
				return Vector3.zero
			end
			return c.dir
		end,
		onDeath = function(run, foe)
			if (foe.took or 0) > 0 and foe.victim and run.climbers[foe.victim.player] then
				word(run, foe, `{foe.took * 2} coins back!`, GOLD)
				run.Loot.drop(run, foe.victim, "coin", foe.position, foe.took * 2)
			end
		end,
	}

	-- Mender --------------------------------------------------------------------------

	local HEALS = 0.09 -- of a foe's life a second
	local REACH = 10 * S

	local function drop(foe)
		foe.patient = nil
		if foe.thread then
			foe.thread:Destroy()
			foe.thread = nil
		end
	end

	kinds.mender = {
		setup = function(_run, foe)
			foe.contact = false
			foe.cutUntil = 0
		end,
		behave = function(run, foe, dt, c)
			if not c.to then
				return Vector3.zero
			end
			if foe.timer <= 0 and not foe.patient and Foes.sight(run, foe, c.to, dt) then
				foe.timer = 2.6
				local origin, aim = aimAt(foe, c)
				Spells.hostileFan(run, origin, aim, 2, 0.22)
			end
			if foe.patient and dist2(foe.patient.position, foe.position) > 5 * S then
				return flat(foe.patient.position - foe.position)
			end
			return Foes.keepAway(c, 7, 5)
		end,
		after = function(run, foe, dt)
			local now = os.clock()
			local patient = foe.patient
			if
				patient
				and (
					not patient.alive
					or patient.hp >= patient.maxHp
					or foe.frozenUntil > now
					or dist2(patient.position, foe.position) > REACH * 1.2
				)
			then
				drop(foe)
				patient = nil
			end
			if not patient and now > foe.cutUntil and foe.frozenUntil <= now and not foe.unaware then
				local worst = 0.92
				for _, other in mates(run, foe) do
					local share = other.hp / other.maxHp
					if
						share < worst
						and other.kind ~= "mender"
						and other.targetable
						and not other.boss
						and dist2(other.position, foe.position) < REACH
					then
						patient, worst = other, share
					end
				end
				if patient then
					foe.patient = patient
					local a0 = foe.body:FindFirstChild("Center")
					local a1 = patient.body:FindFirstChild("Center")
					local thread = Instance.new("Beam")
					thread.Attachment0, thread.Attachment1 = a0, a1
					thread.Color = ColorSequence.new(Color3.fromHex("ff9fb0"))
					thread.Width0, thread.Width1 = 0.35, 0.35
					thread.LightEmission = 1
					thread.FaceCamera = true
					thread.Parent = foe.body
					foe.thread = thread
				end
			end
			if not patient then
				return
			end
			patient.hp = math.min(patient.maxHp, patient.hp + patient.maxHp * HEALS * dt)
			if patient.pool then
				patient.pool.hp = patient.hp
			end
			if patient.healthFill then
				patient.healthFill.Size = UDim2.fromScale(math.clamp(patient.hp / patient.maxHp, 0, 1), 1)
			end
			-- A climber in between cuts it.
			local a, b = foe.position, patient.position
			local ab = Vector3.new(b.X - a.X, 0, b.Z - a.Z)
			for _, one in standing(run) do
				local p = one.root.Position
				local t = Vector3.new(p.X - a.X, 0, p.Z - a.Z):Dot(ab) / math.max(ab:Dot(ab), 1e-3)
				if t > 0.02 and t < 0.98 and dist2(a + ab * t, p) < 2.2 then
					drop(foe)
					foe.cutUntil = now + 5
					foe.dazedUntil = now + 1.6
					word(run, foe, "Cut!", GOLD)
					Spells.fx(run, { t = "burst", p = a + ab * t + Vector3.new(0, 3, 0), c = Color3.fromHex("ff9fb0"), n = 10 })
					return
				end
			end
		end,
		onDeath = function(_run, foe)
			drop(foe)
		end,
	}

	-- Kegling ---------------------------------------------------------------------------

	local KEG_REACH = 2.7 * S
	local KEG_DAMAGE = 38

	local function goOff(run, foe, owner)
		local at = foe.position
		Spells.fx(run, { t = "burst", p = at + Vector3.new(0, 2, 0), c = Color3.fromHex("ffb070"), n = 18, s = "blast" })
		Spells.fx(run, { t = "ring", p = at + Vector3.new(0, 1, 0), r = KEG_REACH, c = FIRE })
		Spells.fx(run, { t = "shake", m = 0.25, p = at })
		Spells.makeNoise(run, at, 2.5)
		for _, other in table.clone(run.foes) do
			if other ~= foe and other.alive and dist2(other.position, at) < KEG_REACH + other.radius then
				Foes.damage(run, other, KEG_DAMAGE * (1 + 0.35 * (run.depth - 1)), {
					owner = owner,
					cause = "blast",
					dir = flat(other.position - at),
					knockback = 2,
				})
			end
		end
		Foes.hurtNear(run, at, KEG_REACH, "a Kegling")
	end

	kinds.kegling = {
		setup = function(_run, foe)
			foe.contact = false
			foe.fuse = 10
		end,
		behave = function(run, foe, dt, c)
			foe.fuse -= dt
			if not c.to then
				return Vector3.zero
			end
			if c.dist < 1.9 * S or foe.fuse <= 0 then
				foe.gone = true
				Foes.windup(run, foe, 1.0, KEG_REACH, FIRE, function()
					foe.quietly = true
					goOff(run, foe, nil)
					Foes.banish(run, foe)
				end)
				return Vector3.zero
			end
			return c.dir
		end,
		-- Popped: a beat, and then everything near it feels it.
		onDeath = function(run, foe, credit)
			if foe.quietly then
				return
			end
			Spells.fx(run, { t = "warn", p = foe.position, r = KEG_REACH, d = 0.45, c = FIRE })
			table.insert(run.lobs, {
				at = foe.position,
				time = 0.45,
				always = true,
				land = function()
					goOff(run, foe, credit)
				end,
			})
		end,
	}

	-- Sighter -----------------------------------------------------------------------------

	local FAR = 26 * S -- the whole of a room
	local LINE = 0.55 * S

	local function sightLine(run, foe, dir: Vector3): (Vector3, Vector3)
		local eye = Foes.center(foe)
		local reach = eye + dir * FAR * 1.3
		local wall = Spells.wallHit(run, eye, reach, true)
		return eye, if wall then wall.Position else reach
	end

	kinds.sighter = {
		turns = false,
		behave = function(run, foe, dt, c)
			if not c.to then
				return Vector3.zero
			end
			foe.facing = foe.facing:Lerp(c.dir, math.min(1, dt * 5))
			if foe.timer <= 0 and Foes.sight(run, foe, c.to, dt) then
				foe.timer = 3.6
				-- First it follows you, then it holds still. Then it fires.
				local eye, stop = sightLine(run, foe, c.dir)
				Spells.fx(run, {
					t = "line",
					a = Foes.groundOf(run, eye),
					b = Foes.groundOf(run, stop),
					w = LINE * 0.6,
					d = 0.55,
					c = Color3.fromHex("ffd9c0"),
				})
				Foes.windup(run, foe, 0.55, foe.radius + 1, RED, function()
					local to = Foes.targetPosition(run, foe)
					local dir = if to then flat(to - foe.position) else foe.facing
					foe.facing = dir
					local from, far = sightLine(run, foe, dir)
					local a, b = Foes.groundOf(run, from), Foes.groundOf(run, far)
					Spells.fx(run, { t = "line", a = a, b = b, w = LINE, d = 0.7, c = RED })
					Foes.windup(run, foe, 0.7, foe.radius + 1, RED, function()
						Spells.fx(run, { t = "beam", a = from, b = far, c = Color3.fromHex("ffb09a") })
						Spells.fx(run, { t = "burst", p = far, c = RED, n = 8 })
						Spells.makeNoise(run, from, 1.5)
						Foes.hurtLine(run, a, b, LINE * 0.5 + 1.4, "a Sighter")
					end)
				end)
				return Vector3.zero
			end
			return Foes.keepAway(c, 9, 6)
		end,
	}

	-- Mimic -------------------------------------------------------------------------------

	local MIMIC_NEAR = 2.9 * S
	local BLINK_EVERY = 2.8

	local function disguise(run, foe)
		local out = {}
		local function part(name: string, size: Vector3, color: string, at: Vector3, material: Enum.Material?, shape: Enum.PartType?)
			local p = Foes.newPart(run.world.foes, name, size, Color3.fromHex(color), material or Enum.Material.Wood, 0)
			if shape then
				p.Shape = shape
			end
			p.CFrame = CFrame.new(foe.position + at) * CFrame.Angles(0, foe.turned, 0)
			table.insert(out, Foes.own(foe, p))
			return p
		end
		if foe.heart then
			local y = 2.4
			for _, side in { -0.42, 0.42 } do
				part("Heart", Vector3.one * 1.25, "e0566a", Vector3.new(side, y + 0.3, 0), Enum.Material.Neon, Enum.PartType.Ball)
			end
			part("Heart", Vector3.one * 1.15, "e0566a", Vector3.new(0, y - 0.3, 0), Enum.Material.Neon, Enum.PartType.Ball)
		else
			part("Chest", Vector3.new(4, 2.2, 2.8), "7a5230", Vector3.new(0, 1.1, 0))
			part("Lid", Vector3.new(4.2, 0.9, 3), "6b4522", Vector3.new(0, 2.6, 0))
			part("Lock", Vector3.new(0.8, 0.9, 3.2), "e0b050", Vector3.new(0, 2, 0), Enum.Material.Metal)
		end
		foe.eyes = {}
		for _, side in { -0.6, 0.6 } do
			local up = if foe.heart then 2.6 else 2.2
			local eye = part("Blink", Vector3.one * 0.45, "fff3c4", Vector3.zero, Enum.Material.Neon, Enum.PartType.Ball)
			local front = CFrame.new(foe.position)
				* CFrame.Angles(0, foe.turned, 0)
				* CFrame.new(side * (if foe.heart then 0.6 else 1), up, -1.6)
			eye.CFrame = front
			eye.Transparency = 1
			table.insert(foe.eyes, eye)
		end
		foe.disguise = out
	end

	local function unmask(run, foe, struck: boolean)
		foe.posing = false
		foe.contact = true
		for _, p in foe.disguise do
			p:Destroy()
		end
		foe.model:SetAttribute("Calm", nil)
		Foes.setFade(foe, 0)
		foe.graceUntil = os.clock() + 0.5
		foe.timer = 0.4
		Spells.fx(run, { t = "ring", p = foe.position, r = 2 * S, c = foe.def.color })
		if struck then
			foe.dazedUntil = os.clock() + 1.8
			word(run, foe, "Caught out!", GOLD)
		else
			word(run, foe, "It has teeth!", RED)
		end
	end

	kinds.mimic = {
		setup = function(run, foe)
			foe.posing = true
			foe.contact = false
			foe.heart = foe.id % 2 == 0
			foe.turned = foe.rng:float(0, math.pi * 2)
			foe.position = WorldBuilder.clearNear(run.world, foe.room, foe.position, 2)
			foe.blink = foe.rng:float(1, BLINK_EVERY)
			Foes.setFade(foe, 1)
			disguise(run, foe)
			foe.model:SetAttribute("Calm", true)
		end,
		behave = function(run, foe, dt, c)
			if foe.posing then
				foe.blink -= dt
				local open = foe.blink < 0.35
				for _, eye in foe.eyes do
					eye.Transparency = if open then 0 else 1
				end
				if foe.blink <= 0 then
					foe.blink = BLINK_EVERY
				end
				-- Alone, it gives up waiting.
				local others = false
				for _, other in mates(run, foe) do
					others = others or not other.posing
				end
				foe.alone = if others then 0 else (foe.alone or 0) + dt
				if c.dist < MIMIC_NEAR or foe.alone > 4 then
					unmask(run, foe, false)
				end
				return Vector3.zero
			end
			if not c.to then
				return Vector3.zero
			end
			if foe.timer <= 0 and c.dist < 5 * S then
				foe.timer = 2.4
				foe.chargeDir = c.dir
				foe.chargeSpeed = 8.5 * S
				foe.chargeLength = 0.32
				Foes.windup(run, foe, 0.45, foe.radius + 2, RED, nil)
				return Vector3.zero
			end
			return c.dir
		end,
		damageScale = function(_run, foe)
			return if foe.posing and not foe.unaware then 2 else 1
		end,
		onHit = function(run, foe)
			if foe.posing then
				unmask(run, foe, true)
			end
		end,
		onDeath = function(run, foe)
			if foe.posing then
				unmask(run, foe, true)
			end
			for _, climber in run.climbersList do
				run.Loot.drop(run, climber, "coin", foe.position, 4)
			end
		end,
	}

	-- Angler ------------------------------------------------------------------------------

	local POOL = 2.3 * S

	local function castLure(run, foe)
		local lure = Foes.spawn(run, "lure", foe.room, foe.position + foe.facing * 1.4 * S, { summoned = true })
		lure.keeper = foe
		foe.lure = lure
	end

	local function surface(foe, seconds: number, stunned: boolean)
		foe.surfacedUntil = os.clock() + seconds
		foe.stunned = stunned
		foe.targetable = true
		foe.contact = not stunned
		Foes.setFade(foe, 0)
		if stunned then
			foe.dazedUntil = foe.surfacedUntil
		end
	end

	kinds.angler = {
		wades = true,
		setup = function(run, foe)
			foe.surfacedUntil = 0
			foe.targetable = false
			foe.contact = false
			foe.wet = 0
			foe.timer = 1.5
			Foes.setFade(foe, 0.85)
			if run.residue then
				run.residue:add("water", foe.position, POOL)
			end
		end,
		behave = function(run, foe, _dt, c)
			local now = os.clock()
			if foe.surfacedUntil > now then
				return Vector3.zero
			end
			if foe.targetable then
				foe.targetable, foe.contact, foe.stunned = false, false, false
				Foes.setFade(foe, 0.85)
				foe.lureAt = now + 3
			end
			if not foe.lure and now > (foe.lureAt or 0) then
				castLure(run, foe)
			end
			if not c.to then
				return Vector3.zero
			end
			if foe.timer <= 0 and c.dist < 2.7 * S then
				foe.timer = 3.4
				Foes.windup(run, foe, 0.6, 2.1 * S, Color3.fromHex("8fd3d0"), function()
					Spells.fx(run, { t = "ring", p = foe.position, r = 2.1 * S, c = Color3.fromHex("8fd3d0") })
					Foes.hurtNear(run, foe.position, 2.1 * S + 1, "an Angler")
					if foe.lure and foe.lure.alive then
						foe.lure.quiet = true
						Foes.banish(run, foe.lure)
					end
					foe.lure = nil
					surface(foe, 1.8, false)
				end)
				return Vector3.zero
			end
			return c.dir * 0.8
		end,
		after = function(run, foe, dt)
			-- Its pool goes where it goes.
			foe.wet -= dt
			if foe.wet <= 0 and run.residue then
				foe.wet = 1.2
				run.residue:add("water", foe.position, POOL * 0.8)
			end
			local lure = foe.lure
			if lure and lure.alive then
				local to = foe.position + foe.facing * 1.5 * S
				if WorldBuilder.inside(run.world, foe.room, to, 1) then
					lure.position = Foes.groundOf(run, to)
				end
			end
		end,
		damageScale = function(_run, foe)
			return if foe.stunned then 1.6 else 1
		end,
		shocked = function(run, foe, damage, climber)
			Foes.forceDamage(run, foe, damage, { owner = climber, cause = "chain" })
		end,
		onDeath = function(run, foe)
			if foe.lure and foe.lure.alive then
				foe.lure.quiet = true
				Foes.banish(run, foe.lure)
			end
		end,
	}

	kinds.lure = {
		moves = false,
		turns = false,
		body = function(foe)
			foe.lift = 1.1 * S
			local glass = foe.model.PrimaryPart
			glass.Material = Enum.Material.Neon
			local light = Instance.new("PointLight")
			light.Color = Color3.fromHex("ffe08a")
			light.Range = 11
			light.Brightness = 1.6
			light.Parent = glass
		end,
		behave = function()
			return Vector3.zero
		end,
		onDeath = function(run, foe)
			local keeper = foe.keeper
			if foe.quiet or not keeper or not keeper.alive then
				return
			end
			keeper.lure = nil
			keeper.windup, keeper.onWindup = 0, nil
			surface(keeper, 3.2, true)
			keeper.lureAt = os.clock() + 7
			word(run, keeper, "Hooked!", GOLD)
			Spells.fx(run, { t = "ring", p = keeper.position, r = 2 * S, c = Color3.fromHex("8fd3d0") })
		end,
	}

	-- Tocker ---------------------------------------------------------------------------------

	local STILL = 4 -- studs a second: slower than this is standing still

	kinds.tocker = {
		behave = function(_run, foe, dt, c)
			if not c.to then
				return Vector3.zero
			end
			local was = foe.sawAt
			foe.sawAt = c.to
			local speed = if was and dt > 0 and foe.saw == c.climber then dist2(was, c.to) / dt else 0
			foe.saw = c.climber
			foe.stirred = (foe.stirred or 0) + (speed - (foe.stirred or 0)) * math.min(1, dt * 14)
			local going = foe.stirred > STILL
			if going ~= foe.going then
				foe.going = going
				foe.tint = if going then foe.def.color:Lerp(RED, 0.35) else nil
			end
			return if going then c.dir else Vector3.zero
		end,
	}

	-- Keeper's Shade ----------------------------------------------------------------------------

	local DODGE_EVERY = 3
	local WINDED = 1.3
	local SEES = 3.4 * S

	kinds.shade = {
		setup = function(run, foe)
			foe.contact = false
			foe.castWait = 1.6
			foe.dodgeWait = 1
			-- A book from the climbers' own shelf that nobody took.
			for _, climber in run.climbersList do
				for _, book in climber.books or {} do
					if not foe.book or (climber.book and book.id ~= climber.book.id) then
						foe.book = book
					end
				end
				foe.book = foe.book or climber.book
			end
			if foe.book then
				foe.model:SetAttribute("Ink", foe.book.color)
			end
		end,
		behave = function(run, foe, dt, c)
			if not c.to or foe.chargeTime > 0 then
				return Vector3.zero
			end
			local now = os.clock()
			local winded = (foe.windedUntil or 0) > now
			foe.dodgeWait -= dt
			foe.castWait -= dt
			if foe.dodgeWait <= 0 and not winded then
				for _, shot in run.shots do
					if shot.alive and shot.friendly then
						local to = Foes.center(foe) - shot.pos
						if to.Magnitude < SEES and to.Unit:Dot(shot.dir) > 0.6 then
							foe.dodgeWait = DODGE_EVERY
							local side = flat(shot.dir):Cross(Vector3.yAxis) * (if foe.rng:next() < 0.5 then 1 else -1)
							if not WorldBuilder.inside(run.world, foe.room, foe.position + side * 2.6 * S, foe.radius) then
								side = -side
							end
							foe.chargeDir = side
							foe.chargeSpeed = 11 * S
							foe.chargeTime = 0.24
							foe.targetable = false
							foe.dodging = true
							Spells.fx(run, { t = "burst", p = Foes.center(foe), c = Color3.fromHex("8f86c0"), n = 6 })
							return Vector3.zero
						end
					end
				end
			end
			if winded then
				return Vector3.zero
			end
			if foe.castWait <= 0 and foe.book and Foes.sight(run, foe, c.to, dt) then
				foe.castWait = 2.7
				Foes.windup(run, foe, 0.45, foe.radius + 2, foe.book.color, function()
					local at = Foes.targetPosition(run, foe)
					if at then
						run.Weaving.hostile(run, foe, foe.book, at, "a Keeper's Shade")
					end
				end)
				return Vector3.zero
			end
			if c.dist > 7 * S then
				return c.dir
			elseif c.dist < 4 * S then
				return -c.dir * 0.8
			end
			local side = if math.floor(foe.age / 2.5) % 2 == 0 then 1 else -1
			return c.dir:Cross(Vector3.yAxis) * side * 0.7
		end,
		-- However its dash ended, against a wall or on its feet.
		after = function(run, foe)
			if foe.dodging and foe.chargeTime <= 0 then
				foe.dodging = false
				foe.targetable = true
				foe.windedUntil = os.clock() + WINDED
				word(run, foe, "Winded", GOLD)
			end
		end,
		keepsFooting = true,
		damageScale = function(_run, foe)
			return if (foe.windedUntil or 0) > os.clock() then 1.6 else 1
		end,
	}

	-- Sunspot --------------------------------------------------------------------------------------

	local BEGINS, MOST, SPREADS = 1.1 * S, 5.2 * S, 0.3 * S

	kinds.sunspot = {
		moves = false,
		turns = false,
		setup = function(run, foe)
			foe.contact = false
			foe.reach = BEGINS
			foe.burns = 1
			local disc = Foes.newPart(
				run.world.foes,
				"SunspotGlow",
				Vector3.new(0.16, BEGINS * 2, BEGINS * 2),
				Color3.fromHex("ff9a3a"),
				Enum.Material.Neon,
				0.55
			)
			disc.Shape = Enum.PartType.Cylinder
			disc.CFrame = CFrame.new(foe.position + Vector3.new(0, 0.14, 0)) * CFrame.Angles(0, 0, math.rad(90))
			local light = Instance.new("PointLight")
			light.Color = Color3.fromHex("ffb060")
			light.Range = 14
			light.Brightness = 1.4
			light.Parent = disc
			foe.disc = Foes.own(foe, disc)
		end,
		behave = function(run, foe, dt)
			foe.reach = math.min(MOST, foe.reach + SPREADS * dt)
			local size = math.floor(foe.reach * 4) / 2
			if size ~= foe.shown then
				foe.shown = size
				foe.disc.Size = Vector3.new(0.16, size, size)
			end
			foe.burns -= dt
			if foe.burns <= 0 then
				foe.burns = 0.5
				Foes.hurtNear(run, foe.position, foe.reach - 0.5, "a Sunspot", true)
			end
			return Vector3.zero
		end,
		onHit = function(_run, foe, dealt)
			-- Every blow drives it back.
			foe.reach = math.max(BEGINS, foe.reach - (dealt / foe.maxHp) * 4 * S)
		end,
	}

	return kinds
end
