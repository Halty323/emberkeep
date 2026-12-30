--!nonstrict
-- The cast of the Keepers' Theatre:
--
--   Marionette      hangs from strings, and swings at people. Cut the
--                   strings (a dash through it, or anything that explodes)
--                   and it lies in a heap for a while, wide open
--   Prompter        whispers the next foes on to the stage. Two hits while
--                   it whispers and it loses its place
--   Stagehand       pushes a painted wall down a marked lane, and is out of
--                   breath behind it
--   The Understudy  plays one move from each boss beaten in this climb, and
--                   bows between his scenes: that is when he is open.
--                   Learned: two parts at once

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Floors = require(Shared.Floors)
local FoeKinds = require(Shared.Foes)

return function(Foes, Spells, Party, WorldBuilder)
	local S = Foes.S
	local kinds = {}

	local Common = require(script.Parent.Common)(Foes, Spells, Party, WorldBuilder)
	local flat = Common.flat
	local word = Common.word
	local announce = Common.announce
	local ring = Common.ring
	local fan = Common.fan
	local openTo = Common.openTo
	local reachOf = Common.reachOf
	local daze = Common.daze
	local shaken = Common.shaken

	local GOLD = Color3.fromHex("ffd27a")
	local CURTAIN = Color3.fromHex("d85a5a")
	local PAPER = Color3.fromHex("f0e4c8")

	-- Marionette --------------------------------------------------------------------

	local CEILING = 18
	local HEAP = 4 -- seconds it lies there
	local HANGS = 1.4 -- studs its feet are off the boards

	local function cut(run, foe)
		if not foe.strung then
			return
		end
		foe.strung = false
		foe.heap = HEAP
		foe.tipped = CFrame.Angles(math.rad(82), 0, math.rad(12))
		foe.lift = 0
		foe.contact = false
		foe.windup, foe.onWindup, foe.chargeTime = 0, nil, 0
		for i = #foe.parts, 1, -1 do
			if foe.parts[i].string then
				foe.parts[i].part:Destroy()
				table.remove(foe.parts, i)
			end
		end
		word(run, foe, "Strings cut!", GOLD)
		Spells.fx(run, { t = "burst", p = Foes.center(foe) + Vector3.new(0, foe.height / 2, 0), c = PAPER, n = 12, s = "break_wood" })
	end

	kinds.marionette = {
		body = function(foe)
			local long = CEILING - HANGS - foe.height
			for _, side in { -1, 1 } do
				local _, entry = Foes.addPiece(
					foe,
					"String",
					Vector3.new(0.12, long, 0.12),
					Color3.fromHex("ffe9c0"),
					Enum.Material.Neon,
					0.25,
					CFrame.new(side * foe.radius * 1.1, foe.height / 2 + long / 2, 0)
				)
				entry.string = true
			end
		end,
		setup = function(_run, foe)
			foe.strung = true
			foe.lift = HANGS
			foe.timer = foe.rng:float(1.2, 2.6)
			foe.tug = 0
		end,
		behave = function(run, foe, dt, c)
			if foe.heap then
				foe.heap -= dt
				if foe.heap > 0 then
					return Vector3.zero
				end
				foe.heap = nil
				foe.tipped = nil
				foe.contact = true
				foe.graceUntil = os.clock() + 0.5
			end
			if not c.to then
				return Vector3.zero
			end
			if not foe.strung then
				-- On its own feet, for the first time in its life.
				return c.dir * (0.55 + 0.3 * math.sin(foe.age * 5))
			end
			if foe.timer <= 0 and c.dist < 4.2 * S then
				foe.timer = foe.rng:float(2.6, 3.6)
				foe.chargeDir = c.dir
				foe.chargeSpeed = 9 * S
				foe.chargeLength = 0.42
				Spells.fx(run, {
					t = "line",
					a = foe.position,
					b = foe.position + c.dir * 3.8 * S,
					w = foe.radius * 2.2,
					d = 0.6,
					c = CURTAIN,
				})
				Foes.windup(run, foe, 0.6, foe.radius + 1.5, CURTAIN, nil)
				return Vector3.zero
			end
			-- Somebody up there pulls: it comes on in tugs.
			local pull = math.max(0, math.sin(foe.age * 4.2 + foe.id)) ^ 2 * 2
			local side = c.dir:Cross(Vector3.yAxis) * math.sin(foe.age * 1.3 + foe.id)
			return if c.dist > 2.2 * S then (c.dir + side * 0.6) * pull else side * pull
		end,
		dashed = function(run, foe)
			cut(run, foe)
		end,
		damageScale = function(_run, foe, info)
			if foe.heap then
				return 2
			elseif foe.strung then
				return if info.cause == "blast" or info.cause == "dash" then 1 else 0.6
			end
			return 1
		end,
		onHit = function(run, foe, _dealt, info)
			if info.cause == "blast" or info.cause == "dash" then
				cut(run, foe)
			end
		end,
	}

	-- Prompter -----------------------------------------------------------------------

	local WHISPER = 2.6
	local LOST = 8 -- seconds before it finds the line again
	local CALLS = 3 -- times it can call in one fight
	local ON_STAGE = 4 -- of its callings alive at once
	local CAST = { "mote", "marionette", "mote", "charger" }

	kinds.prompter = {
		setup = function(_run, foe)
			foe.contact = false
			foe.timer = foe.rng:float(1.5, 2.5)
			foe.calls, foe.called = CALLS, {}
			foe.note = 3
		end,
		behave = function(run, foe, dt, c)
			if foe.whisper then
				foe.whisper -= dt
				if foe.whisper > 0 then
					return Vector3.zero
				end
				foe.whisper = nil
				foe.calls -= 1
				foe.timer = 6
				local kind = CAST[(CALLS - foe.calls - 1 + foe.id) % #CAST + 1]
				for _, at in foe.spots do
					local new = Foes.spawn(run, kind, foe.room, at, { summoned = true })
					table.insert(foe.called, new)
				end
				Spells.fx(run, { t = "ring", p = foe.position, r = 2 * S, c = CURTAIN, s = "conjure" })
				return Vector3.zero
			end
			if not c.to then
				return Vector3.zero
			end
			local living = 0
			for _, other in foe.called do
				living += if other.alive then 1 else 0
			end
			if foe.timer <= 0 and foe.calls > 0 and living <= ON_STAGE - 2 then
				foe.whisper, foe.heard = WHISPER, 0
				foe.spots = {}
				for i = 0, 1 do
					local at = WorldBuilder.clearNear(
						run.world,
						foe.room,
						foe.position + Spells.yaw(c.dir * 3 * S, if i == 0 then 0.9 else -0.9),
						2
					)
					table.insert(foe.spots, at)
					Spells.fx(run, { t = "warn", p = at, r = 1 * S, d = WHISPER, c = CURTAIN })
				end
				word(run, foe, "“Psst! You're on!”", PAPER)
				return Vector3.zero
			end
			foe.note -= dt
			if foe.note <= 0 and c.dist < 9 * S and (foe.quietUntil or 0) < os.clock() then
				foe.note = 3.6
				Foes.windup(run, foe, 0.55, foe.radius + 1, PAPER, function()
					fan(run, foe, c, 1, 0)
				end)
				return Vector3.zero
			end
			return Foes.keepAway(c, 7, 4.5, 0.8)
		end,
		onHit = function(run, foe, dealt, info)
			if not foe.whisper or info.cause == "dot" then
				return
			end
			-- One heavy blow does as well as two light ones.
			foe.heard += if dealt > foe.maxHp * 0.3 then 2 else 1
			if foe.heard >= 2 then
				foe.whisper = nil
				foe.timer = LOST
				foe.quietUntil = os.clock() + LOST
				word(run, foe, "Lost its place", GOLD)
				Spells.fx(run, { t = "burst", p = Foes.center(foe), c = PAPER, n = 14, s = "open" })
			end
		end,
	}

	-- Stagehand ------------------------------------------------------------------------

	local WALL = { w = 10, h = 8, ahead = 1.6 }
	local RUN = 1.05 -- seconds
	local BREATH = 2.6

	kinds.stagehand = {
		turns = false,
		body = function(foe)
			local ahead = -(foe.radius + WALL.ahead)
			foe.wallPieces = {}
			local function piece(name: string, size: Vector3, color: string, material: Enum.Material, at: Vector3)
				local _, entry = Foes.addPiece(foe, name, size, Color3.fromHex(color), material, 0, CFrame.new(at))
				table.insert(foe.wallPieces, { entry = entry, up = entry.offset })
			end
			local y = WALL.h / 2 - foe.height / 2 + 0.2
			piece("Canvas", Vector3.new(WALL.w, WALL.h, 0.5), "7a9ab0", Enum.Material.Fabric, Vector3.new(0, y, ahead))
			piece("Hills", Vector3.new(WALL.w, WALL.h * 0.4, 0.7), "5f8a5a", Enum.Material.Fabric, Vector3.new(0, y - WALL.h * 0.3, ahead))
			piece("Sun", Vector3.new(2, 2, 0.8), "ffd27a", Enum.Material.Neon, Vector3.new(WALL.w * 0.26, y + WALL.h * 0.22, ahead))
			piece("Brace", Vector3.new(0.4, 0.4, WALL.ahead), "6a4a2c", Enum.Material.Wood, Vector3.new(0, 0, ahead + WALL.ahead / 2))
			foe.bigDoor = { w = WALL.w, h = WALL.h, ahead = foe.radius + WALL.ahead }
		end,
		setup = function(run, foe)
			foe.timer = foe.rng:float(1.6, 2.6)
			foe.breath = 0
			run.shields = run.shields or {}
			table.insert(run.shields, foe)
		end,
		behave = function(run, foe, dt, c)
			if foe.breath > 0 then
				foe.breath -= dt
				return Vector3.zero
			end
			if not c.to then
				return Vector3.zero
			end
			local want = math.atan2(c.dir.X, c.dir.Z)
			local have = math.atan2(foe.facing.X, foe.facing.Z)
			local delta = (want - have + math.pi) % (2 * math.pi) - math.pi
			local step = math.clamp(delta, -1.5 * dt, 1.5 * dt)
			foe.facing = Vector3.new(math.sin(have + step), 0, math.cos(have + step))
			if foe.timer <= 0 and c.dist < 9 * S and math.abs(delta) < 0.35 then
				foe.timer = 4
				foe.chargeDir = foe.facing
				foe.chargeSpeed = 9.5 * S
				foe.chargeLength = RUN
				foe.pushed = {}
				local a = foe.position
				Spells.fx(run, {
					t = "line",
					a = a,
					b = a + foe.facing * reachOf(run, foe.room, a, foe.facing, foe.chargeSpeed * RUN + 2 * S),
					w = WALL.w,
					d = 0.95,
					c = CURTAIN,
				})
				Foes.windup(run, foe, 0.95, foe.radius + 1, CURTAIN, nil)
				return Vector3.zero
			end
			return if c.dist > 5 * S then foe.facing * 0.8 else Vector3.zero
		end,
		-- Anybody the wall meets goes along with it, once hurt.
		after = function(run, foe)
			local door = foe.bigDoor
			if door.downUntil and os.clock() > door.downUntil then
				door.downUntil = nil
				for _, p in foe.wallPieces do
					p.entry.offset = p.up
				end
			end
			if foe.chargeTime <= 0 or door.downUntil then
				return
			end
			for _, climber in run.climbersList do
				local root = Party.root(climber)
				if root and not climber.downed and not climber.spectating and os.clock() >= climber.dashUntil then
					local to = root.Position - foe.position
					local ahead = to:Dot(foe.facing) - door.ahead
					local aside = math.abs(to:Dot(foe.facing:Cross(Vector3.yAxis)))
					if ahead > -1.5 and ahead < 2.6 and aside < door.w / 2 + 0.6 and to.Y < door.h then
						local now = os.clock()
						if not foe.pushed[climber] then
							run.Director.hurtClimber(run, climber, 1, "a Stagehand's wall")
						end
						-- A shove adds to the last one: not on every step.
						if now >= (foe.pushed[climber] or 0) then
							foe.pushed[climber] = now + 0.25
							Spells.push(run, climber, foe.facing * foe.chargeSpeed)
						end
					end
				end
			end
		end,
		chargeEnded = function(run, foe)
			foe.breath = BREATH
			word(run, foe, "Out of breath", GOLD)
		end,
		hitWall = function(run, foe)
			foe.breath = BREATH
			Spells.fx(run, { t = "shake", m = 0.2, p = foe.position })
		end,
		dashed = function(run, foe)
			local door = foe.bigDoor
			if door.downUntil then
				return
			end
			door.downUntil = os.clock() + 5
			foe.windup, foe.onWindup, foe.chargeTime = 0, nil, 0
			foe.breath = math.max(foe.breath, 1.4)
			for _, p in foe.wallPieces do
				p.entry.offset = CFrame.new(0, -foe.height / 2 + 0.4, -WALL.h * 0.3) * CFrame.Angles(math.rad(90), 0, 0) * p.up
			end
			word(run, foe, "Knocked flat", GOLD)
			Spells.fx(run, { t = "ring", p = foe.position, r = 2 * S, c = PAPER, s = "break_wood" })
		end,
		damageScale = function(_run, foe)
			return if foe.breath > 0 then 1.6 else 1
		end,
	}

	-- The Understudy -----------------------------------------------------------------------
	-- Each part is one move of the boss of a floor, and answers how long it
	-- takes. `goes` marks those that move him about, as he can only be in one
	-- place at a time.

	-- Something of his that happens a little later, if he is still there.
	local function later(run, foe, time: number, fn)
		if time <= 0 then
			fn()
			return
		end
		table.insert(run.lobs, { foe = foe, at = foe.position, time = time, land = fn })
	end

	local function strikes(run, foe, at: Vector3, time: number, radius: number, color: Color3, residue: string?)
		if not WorldBuilder.inside(run.world, foe.room, at, 1) then
			return
		end
		Foes.lob(run, foe, Foes.groundOf(run, at), time, radius, color, function(p)
			Spells.fx(run, { t = "land", p = p, r = radius, c = color, s = "blast" })
			Foes.hurtNear(run, p, radius, "the Understudy", true)
			if residue and run.residue then
				run.residue:add(residue, p, radius * 0.8)
			end
		end)
	end

	-- A line that is marked first, and burns once.
	local function slash(run, a: Vector3, b: Vector3, wide: number, time: number, color: Color3, foe, ground: boolean?)
		Spells.fx(run, { t = "line", a = a, b = b, w = wide, d = time, c = color })
		later(run, foe, time, function()
			local up = Vector3.new(0, 1.2, 0)
			Spells.fx(run, { t = "beam", a = a + up, b = b + up, c = color, w = wide * 0.5, d = 0.3 })
			Foes.hurtLine(run, a, b, wide / 2 + 0.8, "the Understudy", ground)
		end)
	end

	local function rush(run, foe, dir: Vector3, time: number, speed: number, length: number, color: Color3)
		Spells.fx(run, {
			t = "line",
			a = foe.position,
			b = foe.position + dir * reachOf(run, foe.room, foe.position, dir, speed * length),
			w = foe.radius * 2.4,
			d = time,
			c = color,
		})
		later(run, foe, time, function()
			foe.chargeDir, foe.chargeSpeed, foe.chargeTime = dir, speed, length
		end)
	end

	local PARTS: { [string]: any } = {
		cellar = { -- the Warden's slam
			play = function(run, foe, _c, color)
				Spells.fx(run, { t = "warn", p = foe.position, r = 2.6 * S, d = 0.9, c = color })
				later(run, foe, 0.9, function()
					Spells.fx(run, { t = "land", p = foe.position, r = 2.6 * S, c = color, s = "blast" })
					Foes.hurtNear(run, foe.position, 2.6 * S, "the Understudy", true)
					Foes.wave(run, foe, foe.position, 6 * S, 12 * S, "the Understudy", color)
				end)
				return 2
			end,
		},
		stores = { -- the Collector breathes in, then lets go
			play = function(run, foe, _c, color)
				Spells.fx(run, { t = "warn", p = foe.position, r = 3 * S, d = 1.5, c = color })
				for i = 0, 5 do
					later(run, foe, i * 0.25, function()
						for _, climber in run.climbersList do
							local root = Party.root(climber)
							if root and not climber.downed then
								local to = flat(foe.position - root.Position)
								if to.Magnitude > foe.radius + 5 and to.Magnitude < 13 * S then
									Spells.push(run, climber, to.Unit * 5 * S)
								end
							end
						end
					end)
				end
				later(run, foe, 1.6, function()
					ring(run, foe, 14, 5 * S)
				end)
				return 2.2
			end,
		},
		cistern = { -- the Sluice Mother's jets
			play = function(run, foe, c, color)
				for i = 0, 3 do
					later(run, foe, i * 0.4, function()
						local root = c.climber and Party.root(c.climber)
						strikes(run, foe, if root then root.Position else c.to, 0.85, 1.3 * S, color, "water")
					end)
				end
				return 2.2
			end,
		},
		tidal = { -- the Diver's harpoon
			play = function(run, foe, c, color)
				for i = 0, 1 do
					later(run, foe, i * 0.7, function()
						local root = c.climber and Party.root(c.climber)
						local to = if root then flat(root.Position - foe.position) else c.dir
						local dir = if to.Magnitude > 0.1 then to.Unit else c.dir
						local a = foe.position
						slash(run, a, a + dir * reachOf(run, foe.room, a, dir, 14 * S), 2.4, 0.75, color, foe)
					end)
				end
				return 1.9
			end,
		},
		halls = { -- the Mosskeeper's roots
			play = function(run, foe, c, color)
				local start = foe.rng:float(0, math.pi * 2)
				strikes(run, foe, c.to, 1.05, 1.1 * S, color)
				for i = 0, 5 do
					strikes(run, foe, c.to + Spells.yaw(Vector3.new(2.7 * S, 0, 0), start + i * math.pi / 3), 1.4, 1 * S, color, "moss")
				end
				return 1.9
			end,
		},
		burnt = { -- the Stag's charge
			goes = true,
			play = function(run, foe, c, color)
				rush(run, foe, c.dir, 0.8, 13 * S, 0.75, color)
				return 2
			end,
		},
		crypt = { -- the Chandler's fire
			play = function(run, foe, c, color)
				Spells.fx(run, { t = "warn", p = foe.position, r = foe.radius + 3, d = 0.5, c = color })
				for i = 0, 2 do
					later(run, foe, 0.5 + i * 0.4, function()
						fan(run, foe, c, 5 - i % 2, 0.9)
					end)
				end
				return 1.8
			end,
		},
		blind = { -- the Gravedigger, down one hole and up another
			goes = true,
			play = function(run, foe, c, color)
				Spells.fx(run, { t = "burst", p = foe.position, c = color, n = 16, s = "break_wood" })
				foe.targetable, foe.contact = false, false
				Foes.setFade(foe, 1)
				later(run, foe, 0.5, function()
					local root = c.climber and Party.root(c.climber)
					local at = WorldBuilder.clearNear(run.world, foe.room, if root then root.Position else c.to, foe.radius + 1)
					Spells.fx(run, { t = "warn", p = at, r = 1.8 * S, d = 0.9, c = color })
					later(run, foe, 0.9, function()
						foe.position = at
						foe.targetable, foe.contact = true, true
						Foes.setFade(foe, 0)
						Spells.fx(run, { t = "land", p = at, r = 1.8 * S, c = color, s = "blast" })
						Foes.hurtNear(run, at, 1.8 * S, "the Understudy", true)
					end)
				end)
				return 2
			end,
		},
		archive = { -- the Archivist casts what you cast
			play = function(run, foe, c, color)
				local book = c.climber and c.climber.book
				local count = if book then math.clamp(book.count, 2, 6) else 3
				for i = 0, 1 do
					later(run, foe, 0.55 + i * 0.6, function()
						fan(run, foe, c, count, 0.16 * (count - 1))
					end)
				end
				Spells.fx(run, { t = "warn", p = foe.position, r = foe.radius + 3, d = 0.55, c = color })
				return 1.7
			end,
		},
		inked = { -- the Misprint's line of type
			play = function(run, foe, c, color)
				local across = c.dir:Cross(Vector3.yAxis)
				for i = -2, 2 do
					strikes(run, foe, c.to + across * i * 2.3 * S, 0.9 + (i + 2) * 0.12, 1.1 * S, color, "ink")
				end
				return 1.9
			end,
		},
		kiln = { -- the Kilnmother's vents
			play = function(run, foe, c, color)
				for i = 0, 2 do
					strikes(run, foe, foe.position + c.dir * (2.4 + i * 2.2) * S, 0.8 + i * 0.25, 1.35 * S, color, "fire")
					local side = c.dir:Cross(Vector3.yAxis) * (if i % 2 == 0 then 1 else -1)
					strikes(run, foe, c.to + side * 2.8 * S, 0.8 + i * 0.25, 1.1 * S, color)
				end
				return 2
			end,
		},
		glassworks = { -- the Glassblower's bubbles
			play = function(run, foe, c, color)
				Spells.fx(run, { t = "warn", p = foe.position, r = foe.radius + 3, d = 0.6, c = color })
				later(run, foe, 0.6, function()
					local out = 0
					for _, other in run.foes do
						out += if other.alive and other.kind == "bubble" then 1 else 0
					end
					for i = out, 1 do
						local at = foe.position + Spells.yaw(c.dir * 2.2 * S, if i == 0 then 0.8 else -0.8)
						if openTo(run, foe.room, at, 2) then
							Foes.spawn(run, "bubble", foe.room, at, { summoned = true })
						end
					end
					fan(run, foe, c, 3, 0.4)
				end)
				return 1.6
			end,
		},
		belfry = { -- the Hour Keeper's hand goes round
			play = function(run, foe, c, color)
				local side = if foe.rng:chance(0.5) then 1 else -1
				for i = 0, 5 do
					later(run, foe, i * 0.24, function()
						local dir = Spells.yaw(c.dir, side * (i - 2) * 0.42)
						local a = foe.position
						slash(run, a, a + dir * reachOf(run, foe.room, a, dir, 12 * S), 2, 0.7, color, foe, true)
					end)
				end
				return 2.3
			end,
		},
		stopped = { -- the Cuckoo, out of the wall and back
			goes = true,
			play = function(run, foe, c, color)
				rush(run, foe, c.dir, 0.65, 12 * S, 0.6, color)
				later(run, foe, 1.5, function()
					local root = c.climber and Party.root(c.climber)
					local to = if root then flat(root.Position - foe.position) else -foe.chargeDir
					rush(run, foe, if to.Magnitude > 0.1 then to.Unit else foe.facing, 0.6, 12 * S, 0.6, color)
				end)
				return 3
			end,
		},
		observatory = { -- the Astronomer's star
			play = function(run, foe, c, color)
				local at, points = c.to, {}
				local start = foe.rng:float(0, math.pi * 2)
				for i = 0, 4 do
					table.insert(points, at + Spells.yaw(Vector3.new(3.4 * S, 0, 0), start + i * math.pi * 2 / 5))
				end
				for i = 0, 4 do
					slash(run, points[i + 1], points[(i + 2) % 5 + 1], 1.6, 1.2, color, foe, true)
				end
				return 1.9
			end,
		},
	}
	-- What he falls back on: two old favourites, for a climb that begins here.
	local STANDARDS = { "cellar", "cistern" }

	local function repertoire(run): { any }
		local parts, have = {}, {}
		local function learn(id: string)
			local part = PARTS[id]
			if part and not have[id] then
				have[id] = true
				local boss = Floors.byId[id].boss
				local def = FoeKinds[boss.kind]
				table.insert(
					parts,
					{ id = id, name = boss.name, color = def.color:Lerp(Color3.new(1, 1, 1), 0.25), goes = part.goes, play = part.play }
				)
			end
		end
		for _, id in run.bossesBeaten or {} do
			learn(id)
		end
		for _, id in STANDARDS do
			if #parts < 2 then
				learn(id)
			end
		end
		return parts
	end

	local SCENES = 2 -- parts before a bow
	local BOW = 3

	local function perform(run, foe, c)
		foe.turn += 1
		local part = foe.scenes[(foe.turn - 1) % #foe.scenes + 1]
		foe.played += 1
		foe.tint = part.color
		word(run, foe, `as {part.name}`, part.color)
		foe.acting = part.play(run, foe, c, part.color)
		Spells.fx(run, { t = "burst", p = Foes.center(foe), c = part.color, n = 12, s = "open" })
		if foe.learned and foe.turn % 2 == 0 then
			-- Whatever comes next, on top of it: but he can only be in one place.
			local other = foe.scenes[foe.turn % #foe.scenes + 1]
			if other ~= part and not (other.goes and part.goes) then
				foe.doubled = (foe.doubled or 0) + 1
				later(run, foe, 0.5, function()
					word(run, foe, `and {other.name}`, other.color)
					other.play(run, foe, c, other.color)
				end)
				foe.acting += 0.6
			end
		end
	end

	kinds.understudy = {
		setup = function(run, foe)
			foe.dazed, foe.turn, foe.played, foe.acting = 0, 0, 0, 1.6
			foe.scenes = repertoire(run)
		end,
		behave = function(run, foe, dt, c)
			if foe.dazed > 0 then
				foe.dazed -= dt
				if foe.dazed <= 0 then
					foe.acting = 0.5
					foe.tipped = nil
				end
				return Vector3.zero
			end
			foe.acting -= dt
			if foe.acting > 0 or not c.to then
				return Vector3.zero
			end
			if foe.played >= SCENES then
				foe.played = 0
				foe.bows = (foe.bows or 0) + 1
				foe.tint = nil
				foe.tipped = CFrame.Angles(math.rad(-34), 0, 0)
				daze(foe, BOW)
				word(run, foe, "He takes a bow", GOLD)
				Spells.fx(run, { t = "burst", p = Foes.center(foe) + Vector3.new(0, 3, 0), c = CURTAIN, n = 24, s = "reaction" })
				if not foe.told then
					foe.told = true
					announce(run, "He takes a bow", "Strike him now, before the next scene.")
				end
				return Vector3.zero
			end
			-- He steps up to his mark before each part.
			if c.dist > 7.5 * S and (foe.walked or 0) < 1.6 then
				foe.walked = (foe.walked or 0) + dt
				return c.dir * 1.3
			end
			foe.walked = 0
			perform(run, foe, c)
			return Vector3.zero
		end,
		damageScale = function(_run, foe)
			return if foe.dazed > 0 then 1.7 else 0.55
		end,
		onHit = function(_run, foe)
			shaken(foe)
		end,
	}

	-- For the tests: what he can play here.
	Foes.understudyParts = PARTS
	Foes.repertoire = repertoire

	return kinds
end
