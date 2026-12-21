--!nonstrict
-- The Hollow Crown's bosses, and the lesser foes that teach their tricks
-- one room earlier. Every trick needs a second climber and gives way when
-- only one is left standing, so a friend's fall is never the end of a raid.
--
--   Dawn and Dusk (dawnling, duskling): two lives on one thread. The one a
--     tenth behind can't be hurt, and at nothing it only kneels, for a while.
--   The Lantern Choir (chorister): hurt only while its lanterns burn
--     together. Run/Raid keeps the lanterns.
--   The Hollow Crown (courtier): a shield that two climbers' elements break.

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Config = require(Shared.Config)
local Net = require(Shared.Net)
local Raids = require(Shared.Raids)

local runState = game:GetService("ReplicatedStorage"):WaitForChild("RunState") :: Folder
local notify = Net.event("Notify")

return function(Foes, Spells, Party, WorldBuilder)
	local S = Foes.S
	local dist2 = Foes.dist2
	local kinds = {}

	local WARM = Color3.fromHex("e0a18b")
	local DAWN = Color3.fromHex("ffc27a")
	local DUSK = Color3.fromHex("a08cf0")
	local SONG = Color3.fromHex("b8b0ff")
	local CROWN = Color3.fromHex("f0dca0")
	local GREY = Color3.fromHex("5a5560")

	local function announce(run, title: string, line: string)
		run.Director.announce(run, title, line, WARM)
	end

	local function word(run, foe, text: string, color: Color3)
		table.insert(run.hitQueue, { p = Foes.center(foe) + Vector3.new(0, foe.height / 2 + 2, 0), r = text, c = color })
	end

	-- The line under the boss's name: what the fight asks for now.
	local function note(text: string)
		if runState:GetAttribute("BossNote") ~= text then
			runState:SetAttribute("BossNote", text)
		end
	end

	local function standing(run): number
		local n = 0
		for _, climber in run.climbersList do
			if not climber.downed then
				n += 1
			end
		end
		return n
	end

	local function aimAt(foe, to: Vector3): (Vector3, Vector3)
		local dir = Foes.flat(to - foe.position)
		local origin = Foes.center(foe) + dir * (foe.radius + 1)
		local aim = to + Vector3.new(0, 2.5, 0) - origin
		return origin, if aim.Magnitude > 0.01 then aim.Unit else dir
	end

	local function ring(run, foe, count: number, speed: number, offset: number)
		for i = 0, count - 1 do
			local d = Spells.yaw(Vector3.new(1, 0, 0), math.pi * 2 * i / count + offset)
			Spells.hostile(run, Foes.center(foe) + d * (foe.radius + 1), d, speed)
		end
	end

	-- Openings in a wave of 28 segments: `count` of them, `wide` segments each.
	local function openings(foe, count: number, wide: number): { [number]: boolean }
		local gaps = {}
		local first = foe.rng:int(0, 27)
		for i = 0, count - 1 do
			for j = 0, wide - 1 do
				gaps[(first + math.floor(i * 28 / count) + j) % 28] = true
			end
		end
		return gaps
	end

	-- Two lives on one thread ---------------------------------------------------

	local function bind(foe, mate, gap: number, kneels: number, rises: number, color: Color3)
		foe.mate, mate.mate = mate, foe
		for _, f in { foe, mate } do
			f.gap, f.kneels, f.rises = gap, kneels, rises
		end
		local a0 = Instance.new("Attachment")
		a0.Parent = foe.body
		local a1 = Instance.new("Attachment")
		a1.Parent = mate.body
		local thread = Instance.new("Beam")
		thread.Attachment0 = a0
		thread.Attachment1 = a1
		thread.Color = ColorSequence.new(color)
		thread.Width0 = 0.3
		thread.Width1 = 0.3
		thread.LightEmission = 1
		thread.FaceCamera = true
		thread.Parent = foe.body
	end

	local function life(foe): number
		return if foe.kneelsUntil then 0 else foe.hp / foe.maxHp
	end

	-- Whether it has fallen too far behind its other half to be hurt.
	local function behind(foe): boolean
		local mate = foe.mate
		return mate ~= nil and mate.alive and Raids.lagging(life(foe), life(mate), foe.gap) == 1
	end

	local function boundScale(_run, foe): number
		return if foe.kneelsUntil or behind(foe) then 0 elseif foe.stunned and foe.stunned > 0 then 1.5 else 1
	end

	local function boundDeath(run, foe): boolean
		local mate = foe.mate
		if not mate or not mate.alive or mate.kneelsUntil then
			return true
		end
		foe.kneelsUntil = os.clock() + foe.kneels
		foe.contact = false
		foe.windup, foe.onWindup, foe.chargeTime = 0, nil, 0
		Foes.setFade(foe, 0.5)
		Spells.fx(run, { t = "ring", p = foe.position, r = foe.radius + 5, c = foe.def.color })
		word(run, foe, "Kneels", foe.def.color)
		return false
	end

	-- One falls for good, and the thread takes the other along.
	local function boundEnd(run, foe, credit)
		local mate = foe.mate
		if mate and mate.alive then
			foe.quiet = true -- one victory, not two
			Foes.kill(run, mate, credit)
		end
	end

	local function boundTick(run, foe)
		if foe.kneelsUntil and os.clock() >= foe.kneelsUntil then
			foe.kneelsUntil = nil
			foe.hp = foe.maxHp * foe.rises
			foe.contact = foe.def.contact
			Foes.setFade(foe, 0)
			Foes.setBossBar(run, foe)
			Spells.fx(run, { t = "ring", p = foe.position, r = foe.radius + 5, c = foe.def.color })
			word(run, foe, "Rises", foe.def.color)
		end
		foe.tint = if behind(foe) then GREY else nil
	end

	-- Dawn and Dusk ----------------------------------------------------------------
	-- Each keeps to its own side of the wall and mends if nobody stands there
	-- with it. Dawn charges and slams; into a wall, it is stunned and open.
	-- Dusk keeps its distance, throws fans of embers and opens the ground.

	local SLAM = 2.6 * S
	local ALONE = 4 -- seconds before a warden with nobody to fight mends
	local MENDS = 0.02 -- of its health, each second

	local function sideOf(foe, p: Vector3): boolean
		return (p.X - foe.room.center.X) * foe.side > 0
	end

	-- The nearest climber on this warden's side, if any.
	local function lookAround(run, foe, dt: number)
		local best, bestDist = nil, math.huge
		for _, climber in run.climbersList do
			local root = Party.root(climber)
			if root and not climber.downed and sideOf(foe, root.Position) then
				local d = dist2(root.Position, foe.position)
				if d < bestDist then
					best, bestDist = climber, d
				end
			end
		end
		foe.focus = best
		if best or standing(run) < 2 or foe.wait > 0 then
			foe.aloneFor = 0
		else
			foe.aloneFor += dt
		end
		foe.mending = foe.aloneFor > ALONE and foe.hp < foe.maxHp and not foe.kneelsUntil
		if foe.mending then
			foe.hp = math.min(foe.maxHp, foe.hp + foe.maxHp * MENDS * dt)
			Foes.setBossBar(run, foe)
			foe.mendFx = (foe.mendFx or 0) - dt
			if foe.mendFx <= 0 then
				foe.mendFx = 1
				Spells.fx(run, { t = "burst", p = Foes.center(foe), c = foe.def.color, n = 5 })
			end
		end
	end

	-- Holds a warden to its side of the wall.
	local function holdSide(run, foe)
		local limit = foe.room.center.X + foe.side * (foe.radius + 2.5)
		if (foe.position.X - limit) * foe.side < 0 then
			foe.position = Vector3.new(limit, foe.position.Y, foe.position.Z)
			if foe.chargeTime > 0 then
				foe.chargeTime = 0
				if foe.spec.hitWall then
					foe.spec.hitWall(run, foe)
				end
			end
		end
	end

	local function wardenNote(run, foe)
		local dawn, dusk = foe, foe.mate
		for _, pair in { { dawn, dusk }, { dusk, dawn } } do
			local one, other = pair[1], pair[2]
			if one.kneelsUntil then
				local left = math.ceil(one.kneelsUntil - os.clock())
				note(`{one.spec.name} kneels. Bring {other.spec.name} down before it rises: {left}`)
				return
			end
		end
		for _, one in { dawn, dusk } do
			if one.mending then
				note(`{one.spec.name} is mending. Someone must stand on its side of the wall.`)
				return
			end
		end
		for _, pair in { { dawn, dusk }, { dusk, dawn } } do
			if behind(pair[1]) then
				note(`{pair[1].spec.name} has fallen behind and can't be hurt. Wear {pair[2].spec.name} down.`)
				return
			end
		end
		note(if standing(run) > 1 then "Fight both at once: keep them within a tenth of each other." else "Wear them down evenly.")
	end

	local function warden(foe, side: number)
		foe.side = side
		foe.wait = 3 -- they let the party find its places
		foe.aloneFor = 0
		foe.stunned = 0
	end

	kinds.dawn = {
		name = "Dawn",
		title = "DAWN",
		setup = function(run, foe)
			warden(foe, -1)
			foe.slamWait, foe.chargeWait, foe.sunWait = 1.5, 5, 2
			foe.chargeSpeed = 11 * S
			local center = foe.room.center
			foe.position = Vector3.new(center.X - 26, foe.position.Y, center.Z)
			local dusk = Foes.spawn(run, "dusk", foe.room, center + Vector3.new(26, 0, 0), { second = true })
			bind(foe, dusk, Raids.TWIN_GAP, 12, 0.15, CROWN)
		end,
		behave = function(run, foe, dt, c)
			foe.wait -= dt
			if foe.stunned > 0 then
				foe.stunned -= dt
				return Vector3.zero
			end
			if foe.wait > 0 or foe.kneelsUntil or not c.to then
				return Vector3.zero
			end
			local low = foe.hp < foe.maxHp * 0.5
			if not foe.focus then
				-- Nobody on its side: it throws suns over the wall.
				foe.sunWait -= dt
				if foe.sunWait <= 0 then
					foe.sunWait = 2.2
					Foes.lob(run, foe, c.to, 1.2, 1.9 * S, DAWN, function(at)
						Spells.fx(run, { t = "ring", p = at, r = 1.9 * S, c = DAWN })
						Foes.hurtNear(run, at, 1.9 * S, "a falling sun", true)
					end)
				end
				local home = foe.room.center + Vector3.new(-26, 0, 0) - foe.position
				return if home.Magnitude > 3 then Foes.flat(home) * 0.6 else Vector3.zero
			end
			foe.slamWait -= dt
			foe.chargeWait -= dt
			if foe.slamWait <= 0 and c.dist < SLAM + foe.radius then
				foe.slamWait = if low then 2.2 else 3
				Foes.windup(run, foe, 0.85, SLAM + foe.radius, DAWN, function()
					Spells.fx(run, { t = "ring", p = foe.position, r = SLAM + foe.radius, c = DAWN })
					Spells.fx(run, { t = "shake", m = 0.5, p = foe.position })
					Foes.hurtNear(run, foe.position, SLAM + foe.radius + 1, "Dawn")
					ring(run, foe, if low then 12 else 8, 4.5 * S, foe.age)
				end)
			elseif foe.chargeWait <= 0 and c.dist > 3 * S then
				foe.chargeWait = if low then 5 else 7
				local dir = c.dir
				local from = foe.position
				Spells.fx(run, { t = "line", a = from, b = from + dir * 11 * S, w = foe.radius * 2, d = 0.9, c = DAWN })
				Foes.windup(run, foe, 0.9, foe.radius + 1, DAWN, function()
					foe.chargeDir = dir
					foe.chargeTime = 1
				end)
			end
			return c.dir
		end,
		hitWall = function(run, foe)
			foe.stunned = 2
			word(run, foe, "Stunned", DAWN)
			Spells.fx(run, { t = "shake", m = 0.5, p = foe.position })
			Foes.wave(run, foe, foe.position, 5 * S, 7 * S, "Dawn's light", DAWN, openings(foe, 3, 3))
		end,
		after = function(run, foe, dt)
			boundTick(run, foe)
			lookAround(run, foe, dt)
			holdSide(run, foe)
			wardenNote(run, foe)
		end,
		damageScale = boundScale,
		allowDeath = boundDeath,
		onDeath = boundEnd,
	}

	kinds.dusk = {
		name = "Dusk",
		title = "DUSK",
		setup = function(_run, foe)
			warden(foe, 1)
			foe.fanWait, foe.wellWait, foe.ringWait = 1.5, 5, 6
		end,
		behave = function(run, foe, dt, c)
			foe.wait -= dt
			if foe.wait > 0 or foe.kneelsUntil or not c.to then
				return Vector3.zero
			end
			local low = foe.hp < foe.maxHp * 0.5
			foe.fanWait -= dt
			if foe.fanWait <= 0 and foe.focus then
				foe.fanWait = 2.4
				local origin, aim = aimAt(foe, c.to)
				Spells.hostileFan(run, origin, aim, if low then 7 else 5, if low then 0.9 else 0.7)
			end
			foe.wellWait -= dt
			if foe.wellWait <= 0 then
				foe.wellWait = if low then 5 else 7
				for _, climber in run.climbersList do
					local root = Party.root(climber)
					-- With nobody on its side, it reaches over the wall.
					if root and not climber.downed and (not foe.focus or sideOf(foe, root.Position)) then
						Foes.lob(run, foe, Foes.groundOf(run, root.Position), 1.2, 1.8 * S, DUSK, function(at)
							Spells.fx(run, { t = "ring", p = at, r = 1.8 * S, c = DUSK })
							Foes.hurtNear(run, at, 1.8 * S, "Dusk's wells", true)
						end)
					end
				end
			end
			if low then
				foe.ringWait -= dt
				if foe.ringWait <= 0 then
					foe.ringWait = 6
					Foes.windup(run, foe, 0.7, foe.radius + 3, DUSK, function()
						ring(run, foe, 14, 4 * S, foe.age)
					end)
				end
			end
			if not foe.focus then
				return Vector3.zero
			end
			return Foes.keepAway(c, 9, 5, 0.9) + c.dir:Cross(Vector3.yAxis) * (if math.floor(foe.age / 3) % 2 == 0 then 0.6 else -0.6)
		end,
		after = function(run, foe, dt)
			boundTick(run, foe)
			lookAround(run, foe, dt)
			holdSide(run, foe)
		end,
		damageScale = boundScale,
		allowDeath = boundDeath,
		onDeath = boundEnd,
	}

	-- A small pair: one runs in, one stands off, and neither falls alone.
	kinds.dawnling = {
		setup = function(run, foe)
			local at = Foes.spot(run, foe.room, foe.rng, { foe.position })
			local mate = Foes.spawn(run, "duskling", foe.room, at, nil)
			bind(foe, mate, 0.3, 6, 0.4, CROWN)
		end,
		behave = function(run, foe, dt, c)
			if foe.kneelsUntil or not c.to then
				return Vector3.zero
			end
			foe.hop = (foe.hop or 3) - dt
			if foe.hop <= 0 and c.dist < 6 * S then
				foe.hop = 3.4
				local dir = c.dir
				Foes.windup(run, foe, 0.6, foe.radius + 2, DAWN, function()
					foe.chargeDir = dir
					foe.chargeTime = 0.45
				end)
			end
			return c.dir
		end,
		after = boundTick,
		damageScale = boundScale,
		allowDeath = boundDeath,
		onDeath = boundEnd,
	}

	kinds.duskling = {
		behave = function(run, foe, dt, c)
			if foe.kneelsUntil or not c.to then
				return Vector3.zero
			end
			foe.spit = (foe.spit or 1.6) - dt
			if foe.spit <= 0 and Foes.sight(run, foe, c.to, 1) then
				foe.spit = 2.6
				local origin, aim = aimAt(foe, c.to)
				Spells.hostileFan(run, origin, aim, 2, 0.24)
			end
			return Foes.keepAway(c, 7, 4)
		end,
		after = boundTick,
		damageScale = boundScale,
		allowDeath = boundDeath,
		onDeath = boundEnd,
	}

	-- The Lantern Choir ---------------------------------------------------------------
	-- It stands in the middle and sings. Waves with openings, notes thrown at
	-- the nearest climbers, more voices as it weakens, and one long shout
	-- when a verse goes wrong.

	local function sung(foe): boolean
		return (foe.room.sungUntil or 0) > os.clock()
	end

	local function songScale(_run, foe): number
		return if sung(foe) then 1 else 0
	end

	local function songTint(_run, foe)
		foe.tint = if sung(foe) then nil else GREY
	end

	kinds.choir = {
		moves = false,
		setup = function(_run, foe)
			foe.waveWait, foe.noteWait = 6, 3
			foe.calls = 0
			foe.lostSeen = 0
		end,
		behave = function(run, foe, dt, c)
			local share = foe.hp / foe.maxHp
			if foe.calls < 2 and share < 0.67 - 0.33 * foe.calls then
				foe.calls += 1
				announce(run, "More voices join the song", "The choristers can be hurt when the choir can.")
				for _ = 1, 2 do
					local at = Foes.spot(run, foe.room, foe.rng, {})
					Foes.spawn(run, "chorister", foe.room, at, { summoned = true })
				end
			end
			-- A verse lost: a shout with no way through but over it.
			local lost = foe.room.lostAt or 0
			if lost > foe.lostSeen then
				foe.lostSeen = lost
				Foes.windup(run, foe, 0.8, foe.radius + 3, SONG, function()
					Foes.wave(run, foe, foe.position, 6 * S, 14 * S, "a lost verse", SONG, nil)
				end)
				return Vector3.zero
			end
			if not c.to then
				return Vector3.zero
			end
			local pace = if sung(foe) then 0.6 else 1
			foe.waveWait -= dt * pace
			if foe.waveWait <= 0 then
				foe.waveWait = if share < 0.5 then 4.5 else 5.5
				Foes.windup(run, foe, 0.7, foe.radius + 2, SONG, function()
					Foes.wave(run, foe, foe.position, 4.5 * S, 14 * S, "the choir's song", SONG, openings(foe, 3, 4))
				end)
			end
			foe.noteWait -= dt * pace
			if foe.noteWait <= 0 then
				foe.noteWait = 2.8
				local heard = {}
				for _, climber in run.climbersList do
					local root = Party.root(climber)
					if root and not climber.downed then
						table.insert(heard, Foes.groundOf(run, root.Position))
					end
				end
				for i = 1, math.min(2, #heard) do
					local to = table.remove(heard, foe.rng:int(1, #heard)) :: Vector3
					local origin, aim = aimAt(foe, to)
					Spells.hostileFan(run, origin, aim, if i == 1 then 3 else 2, 0.4)
				end
			end
			return Vector3.zero
		end,
		after = songTint,
		damageScale = songScale,
	}

	kinds.chorister = {
		behave = function(run, foe, dt, c)
			if not c.to then
				return Vector3.zero
			end
			foe.hum = (foe.hum or 2.5) - dt
			if foe.hum <= 0 then
				foe.hum = 3.6
				Foes.windup(run, foe, 0.6, foe.radius + 1.5, SONG, function()
					ring(run, foe, 6, 3.8 * S, foe.age)
				end)
			end
			return c.dir * 0.8
		end,
		after = songTint,
		damageScale = songScale,
	}

	-- The Hollow Crown -------------------------------------------------------------------
	-- Two climbers' elements reacting on it break its shield for a while.
	-- It looks for the brightest climber and drinks their kindle, throws as
	-- many more embers as it drank, calls its court, and near the end lets
	-- the floor go.

	local OPEN = 12 -- seconds its shield stays broken
	local GAZE = 13 * S
	local FALLS = 3 -- seconds of warning before a ring of the floor goes

	-- Whether a reaction counts: between two climbers, or anyone's when only
	-- one is left standing.
	local function counts(run, cross: boolean): boolean
		return cross or standing(run) < 2
	end

	local function shield(foe, size: number)
		foe.shell = Foes.addPiece(
			foe,
			"Shield",
			Vector3.one * size,
			CROWN,
			Enum.Material.ForceField,
			0.1,
			CFrame.identity,
			{ shape = Enum.PartType.Ball }
		)
	end

	local function setShell(foe, up: boolean)
		foe.shell.Transparency = if up then 0.1 else 1
	end

	kinds.hollow_crown = {
		body = function(foe)
			-- Nobody wears it: a tall shape, and a ring of points above.
			for i = 0, 6 do
				local turn = CFrame.Angles(0, math.pi * 2 * i / 7, 0)
				Foes.addPiece(
					foe,
					"Point",
					Vector3.new(0.7, 2.6, 0.5),
					CROWN,
					Enum.Material.Neon,
					0,
					turn * CFrame.new(0, foe.height / 2 + 1.4, -foe.radius * 0.8)
				)
			end
			shield(foe, foe.height + 4)
		end,
		setup = function(_run, foe)
			foe.openUntil = 0
			foe.volleyWait, foe.gazeWait, foe.decreeWait = 2.5, 7, 11
			foe.drunk = 0
			foe.calls = 0
			foe.rings = 0
		end,
		behave = function(run, foe, dt, c)
			local now = os.clock()
			local share = foe.hp / foe.maxHp
			if foe.calls < 2 and share < 0.72 - 0.27 * foe.calls then
				foe.calls += 1
				announce(run, "The Crown calls its court", "Their wards break as its shield does.")
				for _ = 1, math.max(2, #run.climbersList - 1) do
					Foes.spawn(run, "courtier", foe.room, Foes.spot(run, foe.room, foe.rng, {}), { summoned = true })
				end
			end
			if not c.to then
				return Vector3.zero
			end
			local open = foe.openUntil > now
			foe.volleyWait -= dt
			if foe.volleyWait <= 0 then
				foe.volleyWait = 2.3
				local origin, aim = aimAt(foe, c.to)
				local count = 4 + math.min(4, foe.drunk)
				Spells.hostileFan(run, origin, aim, count, 0.17 * (count - 1))
			end
			foe.decreeWait -= dt
			if foe.decreeWait <= 0 then
				foe.decreeWait = 12
				for _, climber in run.climbersList do
					local root = Party.root(climber)
					if root and not climber.downed then
						Foes.lob(run, foe, Foes.groundOf(run, root.Position), 1.3, 2 * S, CROWN, function(at)
							Spells.fx(run, { t = "ring", p = at, r = 2 * S, c = CROWN })
							Foes.hurtNear(run, at, 2 * S, "the Crown's decree", true)
						end)
					end
				end
			end
			foe.gazeWait -= dt
			if foe.gazeWait <= 0 and not open then
				foe.gazeWait = 9
				local brightest, heat = c.climber, -1
				for _, climber in run.climbersList do
					if not climber.downed and Party.root(climber) and climber.kindleHeat > heat then
						brightest, heat = climber, climber.kindleHeat
					end
				end
				local root = Party.root(brightest)
				local from = foe.position
				local to = from + Foes.flat(Foes.groundOf(run, root.Position) - from) * GAZE
				Spells.fx(run, { t = "line", a = from, b = to, w = 5, d = 1.3, c = CROWN })
				Foes.windup(run, foe, 1.3, foe.radius + 2, CROWN, function()
					Spells.fx(run, { t = "beam", a = Foes.center(foe), b = to + Vector3.new(0, 3, 0), c = CROWN })
					foe.spec.gaze(run, foe, from, to)
				end)
				return Vector3.zero
			end
			local side = if math.floor(foe.age / 5) % 2 == 0 then 1 else -1
			return Foes.keepAway(c, 8, 4) + c.dir:Cross(Vector3.yAxis) * side * 0.6
		end,
		-- What its look does to the climbers standing in it.
		gaze = function(run, foe, from: Vector3, to: Vector3)
			local now = os.clock()
			local ab = to - from
			for _, climber in run.climbersList do
				local root = Party.root(climber)
				if not root or climber.downed or now < climber.dashUntil then
					continue
				end
				local p = Foes.groundOf(run, root.Position)
				local t = math.clamp((p - from):Dot(ab) / ab:Dot(ab), 0, 1)
				if dist2(from + ab * t, p) < 4 then
					local level = Party.kindleLevel(climber)
					if climber.kindleHeat > 0 then
						Party.gutter(climber)
						notify:FireClient(
							climber.player,
							{ title = "The Crown drinks your kindle", line = "", color = CROWN, kind = "small" }
						)
					end
					if level > 0 then
						foe.drunk += level
						word(run, foe, "Drinks", CROWN)
					end
					run.Director.hurtClimber(run, climber, 1, "the Crown's gaze")
				end
			end
		end,
		onReaction = function(run, foe, _climber, cross: boolean)
			if foe.openUntil > os.clock() or not counts(run, cross) then
				return
			end
			foe.openUntil = os.clock() + OPEN
			foe.drunk = 0
			setShell(foe, false)
			Spells.fx(run, { t = "ring", p = foe.position, r = foe.radius + 8, c = CROWN })
			Spells.fx(run, { t = "burst", p = Foes.center(foe), c = CROWN, n = 24 })
			Spells.fx(run, { t = "shake", m = 0.4, p = foe.position })
			word(run, foe, "Shield broken", CROWN)
		end,
		after = function(run, foe)
			local now = os.clock()
			local room = foe.room
			local open = foe.openUntil > now
			if open ~= foe.wasOpen then
				foe.wasOpen = open
				if not open then
					setShell(foe, true)
					Spells.fx(run, { t = "ring", p = foe.position, r = foe.radius + 5, c = CROWN })
				end
			end
			if open then
				note(`Its shield is broken: {math.ceil(foe.openUntil - now)}`)
			elseif standing(run) > 1 then
				note("Two climbers' elements must react on it to break its shield.")
			else
				note("Any reaction breaks its shield.")
			end
			-- The floor, ring by ring.
			if foe.fallsAt then
				if now >= foe.fallsAt then
					foe.fallsAt = nil
					foe.rings += 1
					Spells.fx(run, { t = "shake", m = 0.8, p = room.center })
					run.Raid.dropRing(run, room, foe.rings)
				end
			elseif Raids.ringsDown(foe.hp / foe.maxHp) > foe.rings then
				foe.fallsAt = now + FALLS
				WorldBuilder.warnRing(room, foe.rings + 1)
				announce(run, "The floor lets go", "Come away from the edge.")
			end
			-- It never follows a climber over the edge.
			local reach = Config.CELL - room.shrink - foe.radius - 2
			local from = foe.position - room.center
			foe.position = Vector3.new(
				room.center.X + math.clamp(from.X, -reach, reach),
				foe.position.Y,
				room.center.Z + math.clamp(from.Z, -reach, reach)
			)
		end,
		damageScale = function(_run, foe): number
			return if foe.openUntil > os.clock() then 1 else 0
		end,
		onDeath = function(run, foe)
			WorldBuilder.raiseTiles(foe.room)
			for _, other in table.clone(run.foes) do
				if other.alive and other.kind == "courtier" then
					Foes.kill(run, other, nil)
				end
			end
		end,
	}

	kinds.courtier = {
		setup = function(_run, foe)
			shield(foe, foe.height + 1.5)
			foe.shielded = true
		end,
		behave = function(run, foe, dt, c)
			if not c.to then
				return Vector3.zero
			end
			foe.lunge = (foe.lunge or 2.4) - dt
			if foe.lunge <= 0 and c.dist < 7 * S then
				foe.lunge = 4
				local dir = c.dir
				Spells.fx(run, { t = "line", a = foe.position, b = foe.position + dir * 4 * S, w = 3, d = 0.7, c = CROWN })
				Foes.windup(run, foe, 0.7, foe.radius + 1.5, CROWN, function()
					foe.chargeDir = dir
					foe.chargeTime = 0.6
				end)
			end
			return c.dir
		end,
		onReaction = function(run, foe, _climber, cross: boolean)
			if foe.shielded and counts(run, cross) then
				foe.shielded = false
				setShell(foe, false)
				Spells.fx(run, { t = "ring", p = foe.position, r = foe.radius + 3, c = CROWN })
				word(run, foe, "Ward broken", CROWN)
			end
		end,
		damageScale = function(_run, foe): number
			return if foe.shielded then 0 else 1
		end,
	}

	return kinds
end
