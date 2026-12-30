--!nonstrict
-- The bosses of the upper floors' second versions (the lower four are in
-- Others), and what each has learned once it has been beaten:
--
--   The Misprint      writes orders on the floor. Do as they say and he has
--                     to strike them out. Learned: some are struck out
--                     already, and those mean the opposite
--   The Glassblower   blows bubbles that hold whoever they touch, and hides
--                     among her reflections. Learned: bubbles burst into
--                     splinters
--   The Cuckoo        bursts out of whichever wall clock was ticking, and is
--                     winded after. Learned: a second bird answers
--   The First Keeper  dashes, casts and uses held items as climbers do, and
--                     starts by taking a relic. Learned: a dash at you after
--                     each cast

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Config = require(Shared.Config)
local Relics = require(Shared.Relics)

return function(Foes, Spells, Party, WorldBuilder)
	local S = Foes.S
	local dist2 = Foes.dist2
	local Above = require(script.Parent.Parent.Above)
	local Decor = require(script.Parent.Parent.Decor)
	local kinds = {}

	local Common = require(script.Parent.Common)(Foes, Spells, Party, WorldBuilder)
	local flat = Common.flat
	local word = Common.word
	local announce = Common.announce
	local ring = Common.ring
	local fan = Common.fan
	local circle = Common.circle
	local openTo = Common.openTo
	local reachOf = Common.reachOf
	local daze = Common.daze
	local shaken = Common.shaken

	local GOLD = Color3.fromHex("ffd27a")

	-- Every climber on their feet, with where they are.
	local function standing(run): { any }
		local list = {}
		for _, climber in run.climbersList do
			local root = Party.root(climber)
			if root and not climber.downed and not climber.spectating then
				table.insert(list, { climber = climber, root = root })
			end
		end
		return list
	end

	-- The Misprint ----------------------------------------------------------------------
	-- An order appears in front of every climber. There is a moment to read
	-- it, and then he looks.

	local INK = Color3.fromHex("b49ae0")
	local READ = 1.25 -- seconds before he looks
	local LOOK = 1.15 -- and how long he looks for
	local LOOKED = 2.8 -- dazed, when it was done as written
	local PAGE = Vector3.new(15, 5, 0.12)
	-- `act` is what is watched for; `no` that it must not happen.
	local ORDERS = {
		{ text = "JUMP", act = "jump" },
		{ text = "DO NOT RUN", act = "run", no = true },
		{ text = "DASH", act = "dash" },
		{ text = "DO NOT CAST", act = "cast", no = true },
	}

	local function write(run, foe, at: Vector3, ahead: Vector3, order): BasePart
		local page = Decor.bit(
			run.hazardFolder,
			"Order",
			PAGE,
			-- On its back, to be read by whoever it lies in front of.
			CFrame.lookAt(at + Vector3.new(0, 0.35, 0), at + Vector3.new(0, 1.35, 0), ahead),
			Color3.fromHex("efe4c8"),
			Enum.Material.SmoothPlastic
		)
		page.CastShadow = false
		local gui = Instance.new("SurfaceGui")
		gui.Face = Enum.NormalId.Front
		gui.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
		gui.PixelsPerStud = 40
		gui.LightInfluence = 0
		gui.Parent = page
		local label = Instance.new("TextLabel")
		label.BackgroundTransparency = 1
		label.Size = UDim2.fromScale(0.94, 0.8)
		label.Position = UDim2.fromScale(0.03, 0.1)
		label.Font = Enum.Font.Merriweather
		label.TextScaled = true
		label.Text = order.text
		label.TextColor3 = if order.struck then Color3.fromHex("8c7a86") else Color3.fromHex("2a1f3a")
		label.Parent = gui
		if order.struck then
			local bar = Instance.new("Frame")
			bar.BorderSizePixel = 0
			bar.BackgroundColor3 = Color3.fromHex("c0392f")
			bar.AnchorPoint = Vector2.new(0.5, 0.5)
			bar.Position = UDim2.fromScale(0.5, 0.5)
			bar.Size = UDim2.fromScale(0.96, 0.13)
			bar.Rotation = -3
			bar.ZIndex = 2
			bar.Parent = gui
		end
		foe.pages = foe.pages or {}
		table.insert(foe.pages, page)
		return page
	end

	local function clearPages(foe)
		for _, page in foe.pages or {} do
			page:Destroy()
		end
		foe.pages = {}
	end

	local function giveOrder(run, foe)
		foe.orders += 1
		-- Each of the four once before any comes again.
		if #foe.deck == 0 then
			foe.deck = table.clone(ORDERS)
		end
		local card = table.remove(foe.deck, foe.rng:int(1, #foe.deck))
		local struck = foe.learned and foe.orders % 2 == 0
		foe.struck = foe.struck or struck
		local order = {
			text = card.text,
			act = card.act,
			struck = struck,
			no = (card.no == true) ~= struck,
			age = 0,
			seen = {},
			from = {},
		}
		foe.order = order
		for _, one in standing(run) do
			local to = flat(foe.position - one.root.Position)
			local ahead = if to.Magnitude > 1 then to.Unit else Vector3.new(0, 0, -1)
			local at = one.root.Position + ahead * 8
			if not WorldBuilder.inside(run.world, foe.room, at, 1) then
				at = one.root.Position
			end
			write(run, foe, Foes.groundOf(run, at), ahead, order)
			table.insert(run.hitQueue, {
				p = one.root.Position + Vector3.new(0, 5, 0),
				r = if struck then `"{card.text}", struck out` else card.text,
				c = if struck then Color3.fromHex("ff9a8a") else INK,
			})
			order.from[one.climber] = { at = one.root.Position, casts = one.climber.casts }
		end
		Spells.fx(run, { t = "ring", p = foe.position, r = 3 * S, c = INK, s = "curse" })
	end

	-- What a climber did just now, of the thing an order is about.
	local function does(run, order, climber, root, from): boolean
		local now = os.clock()
		if order.act == "jump" then
			return not Foes.onGround(run, root)
		elseif order.act == "dash" then
			return now < climber.dashUntil
		elseif order.act == "cast" then
			-- A slow book still reloading has only just been cast.
			return climber.casts > from.casts or (not order.no and (climber.nextCastAt or 0) > now)
		end
		return dist2(root.Position, from.at) > (if order.no then 5 else 9)
	end

	local function stepOrder(run, foe, dt: number)
		local order = foe.order
		local was = order.age
		order.age += dt
		local looks = order.age >= READ
		for _, one in standing(run) do
			local climber = one.climber
			local from = order.from[climber]
			if not from or (order.no and looks and was < READ) then
				-- Before he looks, nothing forbidden counts.
				from = { at = one.root.Position, casts = climber.casts }
				order.from[climber] = from
			end
			if (looks or (not order.no and order.age > 0.3)) and does(run, order, climber, one.root, from) then
				order.seen[climber] = true
			end
		end
		if looks and was < READ then
			for _, page in foe.pages do
				page.Color = Color3.fromHex("ffd9a0")
				page.Material = Enum.Material.Neon
			end
		end
		if order.age < READ + LOOK then
			return
		end
		foe.order = nil
		clearPages(foe)
		local kept, broken = 0, 0
		for _, one in standing(run) do
			if (order.seen[one.climber] == true) ~= order.no then
				kept += 1
				table.insert(run.hitQueue, { p = one.root.Position + Vector3.new(0, 5, 0), r = "Done as written", c = GOLD })
			else
				broken += 1
				local at = Foes.groundOf(run, one.root.Position)
				Spells.fx(run, { t = "rise", p = at, r = 1.2 * S, c = INK })
				run.Director.hurtClimber(run, one.climber, 1, "a broken order")
				if run.residue then
					run.residue:add("ink", at, 1.2 * S)
				end
			end
		end
		if kept > 0 and kept >= broken then
			foe.obeyed = (foe.obeyed or 0) + 1
			daze(foe, LOOKED)
			word(run, foe, "He strikes it out", GOLD)
			Spells.fx(run, { t = "burst", p = Foes.center(foe), c = INK, n = 20, s = "reaction" })
		end
	end

	kinds.misprint = {
		wades = true,
		setup = function(_run, foe)
			foe.dazed, foe.orders, foe.deck, foe.pages = 0, 0, {}, {}
			foe.orderTimer, foe.letters, foe.stamp = 3, 1.8, 5
		end,
		behave = function(run, foe, dt, c)
			if foe.dazed > 0 then
				foe.dazed -= dt
				return Vector3.zero
			end
			if foe.order then
				return Vector3.zero -- he waits to see
			end
			if not c.to then
				return Vector3.zero
			end
			local hurt = foe.hp < foe.maxHp * 0.5
			foe.orderTimer -= dt
			foe.letters -= dt
			foe.stamp -= dt
			if foe.orderTimer <= 0 then
				foe.orderTimer = if hurt then 4.6 else 5.6
				foe.letters = math.max(foe.letters, 0.6)
				Foes.windup(run, foe, 0.35, foe.radius + 2, INK, function()
					giveOrder(run, foe)
				end)
				return Vector3.zero
			end
			if foe.stamp <= 0 then
				-- A line of type comes down across where you stand.
				foe.stamp = 6.5
				local across = c.dir:Cross(Vector3.yAxis)
				for i = -1, 1 do
					local at = c.to + across * i * 2.6 * S
					if WorldBuilder.inside(run.world, foe.room, at, 1) then
						at = Foes.groundOf(run, at)
						Foes.lob(run, foe, at, 1 + math.abs(i) * 0.25, 1.25 * S, INK, function(p)
							Spells.fx(run, { t = "land", p = p, r = 1.25 * S, c = INK, s = "blast" })
							Foes.hurtNear(run, p, 1.25 * S, "the Misprint's type", true)
							if run.residue then
								run.residue:add("ink", p, 1 * S)
							end
						end)
					end
				end
			end
			if foe.letters <= 0 then
				foe.letters = if hurt then 2 else 2.6
				Foes.windup(run, foe, 0.5, foe.radius + 1, INK, function()
					local count = if hurt then 7 else 5
					fan(run, foe, c, count, 0.17 * (count - 1))
				end)
				return Vector3.zero
			end
			return circle(foe, c, 5.5, 3)
		end,
		-- He watches whatever else is going on: a windup, a freeze.
		after = function(run, foe, dt)
			if foe.order then
				stepOrder(run, foe, dt)
			end
		end,
		damageScale = function(_run, foe)
			return if foe.dazed > 0 then 1.7 else 0.5
		end,
		onHit = function(_run, foe)
			shaken(foe)
		end,
		onDeath = function(_run, foe)
			clearPages(foe)
		end,
	}

	-- The Glassblower -------------------------------------------------------------------------
	-- Her bubbles drift after people and hold whoever they reach; a dash gets
	-- out. Now and then she steps in among her own reflections. Strike one of
	-- those and it flies to pieces: strike her and she is yours.

	local GLASS = Color3.fromHex("ffd8c4")
	local BUBBLES = 4
	local TRAPPED = 2.4
	local HALL = 6.5 -- seconds among her reflections
	local FOUND = 3.6

	local function ofKind(run, foe, kind: string): { any }
		local list = {}
		for _, other in run.foes do
			if other.alive and other.kind == kind and other.room == foe.room then
				table.insert(list, other)
			end
		end
		return list
	end

	local function splinters(run, foe, count: number)
		local actor = run.actor
		run.actor = foe
		ring(run, foe, count, 4.4 * S)
		run.actor = actor
	end

	kinds.bubble = {
		setup = function(_run, foe)
			foe.lift = 1.2 * S
			foe.left = 8
		end,
		behave = function(run, foe, dt, c)
			foe.left -= dt
			if foe.left <= 0 then
				Foes.banish(run, foe)
				return Vector3.zero
			end
			if c.climber and c.dist < foe.radius + 2 and foe.age > 0.6 and Party.trap(c.climber, TRAPPED, run.world.folder) then
				Spells.fx(run, { t = "burst", p = c.to + Vector3.new(0, 3, 0), c = GLASS, n = 10, s = "rise_glass" })
				table.insert(run.hitQueue, { p = c.to + Vector3.new(0, 7, 0), r = "Trapped! Dash out", c = GLASS })
				Foes.banish(run, foe)
				return Vector3.zero
			end
			return c.dir
		end,
		onDeath = function(run, foe)
			if foe.sharp then
				run.boss.splintered = true
				splinters(run, foe, 4)
			end
		end,
	}

	kinds.reflection = {
		moves = false,
		setup = function(_run, foe)
			foe.spit = foe.rng:float(1.2, 2.6)
		end,
		behave = function(run, foe, dt, c)
			foe.spit -= dt
			if foe.spit <= 0 and c.to then
				foe.spit = 2.6
				Foes.windup(run, foe, 0.5, foe.radius, GLASS, function()
					fan(run, foe, c, 1, 0)
				end)
			end
			return Vector3.zero
		end,
		onDeath = function(run, foe)
			Spells.fx(run, { t = "burst", p = Foes.center(foe), c = GLASS, n = 18, s = "rise_glass" })
			splinters(run, foe, 6)
		end,
	}

	local function leaveHall(run, foe, found: boolean)
		foe.hall = nil
		for _, other in ofKind(run, foe, "reflection") do
			Spells.fx(run, { t = "burst", p = Foes.center(other), c = GLASS, n = 12 })
			Foes.banish(run, other)
		end
		if found then
			foe.found = (foe.found or 0) + 1
			daze(foe, FOUND)
			word(run, foe, "Found her!", GOLD)
			Spells.fx(run, { t = "ring", p = foe.position, r = 3 * S, c = GOLD, s = "reaction" })
		else
			splinters(run, foe, 10)
		end
	end

	local function enterHall(run, foe, c)
		foe.hall = HALL
		-- Four places round whoever she watches, and she takes one of them.
		local mine = foe.rng:int(0, 3)
		local start = foe.rng:float(0, math.pi * 2)
		Spells.fx(run, { t = "burst", p = Foes.center(foe), c = GLASS, n = 20, s = "rise_glass" })
		for i = 0, 3 do
			local at = c.to + Spells.yaw(Vector3.new(4.6 * S, 0, 0), start + i * math.pi / 2)
			at = WorldBuilder.clearNear(run.world, foe.room, at, 3)
			local face = flat(c.to - at)
			if i == mine then
				foe.position = at
				foe.graceUntil = os.clock() + 0.8
				foe.facing = if face.Magnitude > 0.1 then face.Unit else foe.facing
			else
				local other = Foes.spawn(run, "reflection", foe.room, at, { summoned = true })
				other.facing = if face.Magnitude > 0.1 then face.Unit else other.facing
			end
		end
		foe.spit = 1.8
		if not foe.toldHall then
			foe.toldHall = true
			announce(run, "Which one is she?", "She holds the pipe in her right hand. They hold it in their left.")
		end
	end

	kinds.glassblower = {
		setup = function(_run, foe)
			foe.dazed = 0
			foe.blow, foe.spit, foe.vanish, foe.pane = 2.2, 1.6, 9, 5
		end,
		behave = function(run, foe, dt, c)
			if foe.dazed > 0 then
				foe.dazed -= dt
				return Vector3.zero
			end
			if foe.hall then
				foe.hall -= dt
				foe.spit -= dt
				if foe.hall <= 0 or #ofKind(run, foe, "reflection") == 0 then
					leaveHall(run, foe, false)
				elseif foe.spit <= 0 and c.to then
					foe.spit = 2.6
					Foes.windup(run, foe, 0.5, foe.radius, GLASS, function()
						fan(run, foe, c, 1, 0)
					end)
				end
				return Vector3.zero
			end
			if not c.to then
				return Vector3.zero
			end
			local hurt = foe.hp < foe.maxHp * 0.5
			foe.blow -= dt
			foe.spit -= dt
			foe.vanish -= dt
			foe.pane -= dt
			if foe.vanish <= 0 then
				foe.vanish = if hurt then 10 else 12
				Foes.windup(run, foe, 0.6, foe.radius + 2, GLASS, function()
					local to = Foes.targetPosition(run, foe)
					if to then
						enterHall(run, foe, { to = to })
					end
				end)
				return Vector3.zero
			end
			if foe.blow <= 0 then
				foe.blow = if hurt then 4.2 else 5.4
				Foes.windup(run, foe, 0.7, foe.radius + 1.5, GLASS, function()
					local many = #ofKind(run, foe, "bubble")
					for i = 1, math.min(if hurt then 3 else 2, BUBBLES - many) do
						local at = foe.position + Spells.yaw(c.dir, (i - 2) * 0.9) * (foe.radius + 3)
						if WorldBuilder.inside(run.world, foe.room, at, 1) then
							local bubble = Foes.spawn(run, "bubble", foe.room, at, { summoned = true })
							bubble.sharp = foe.learned
						end
					end
				end)
				return Vector3.zero
			end
			if foe.pane <= 0 and c.dist > 4 * S then
				-- A new pane between them, for either side to use.
				foe.pane = 9
				local along = if math.abs(c.dir.X) > math.abs(c.dir.Z) then Vector3.new(0, 0, 1) else Vector3.new(1, 0, 0)
				local at = foe.position:Lerp(c.to, 0.45)
				if
					openTo(run, foe.room, at, 3)
					and openTo(run, foe.room, at + along * 4, 2)
					and openTo(run, foe.room, at - along * 4, 2)
				then
					Above.raisePane(run, foe.room, WorldBuilder.onFloor(run.world, at), along, true)
				end
			end
			if foe.spit <= 0 then
				foe.spit = if hurt then 2 else 2.5
				Foes.windup(run, foe, 0.5, foe.radius + 1, GLASS, function()
					fan(run, foe, c, 4, 0.5)
				end)
				return Vector3.zero
			end
			return circle(foe, c, 6, 3.4)
		end,
		damageScale = function(_run, foe)
			return if foe.dazed > 0 then 1.8 else 0.55
		end,
		onHit = function(run, foe, dealt, info)
			if foe.hall and dealt > 0 and info.cause ~= "dot" then
				leaveHall(run, foe, true)
				return
			end
			shaken(foe)
		end,
		onDeath = function(run, foe)
			for _, kind in { "bubble", "reflection" } do
				for _, other in ofKind(run, foe, kind) do
					Foes.banish(run, other)
				end
			end
		end,
	}

	-- The Cuckoo ----------------------------------------------------------------------------------
	-- Four clocks on the walls, and it is in one of them. The one that ticks
	-- is the one it comes out of, straight across the room.

	local BRASS = Color3.fromHex("ffe2a0")
	local TICK = 1.25
	local HOME = 3.4 -- seconds it takes at most to get back into a clock
	local DIVE = 17 * S
	local WINDED = 3
	local ACROSS = 64 -- studs

	kinds.wall_clock = { moves = false, turns = false }

	local function hang(run, foe)
		foe.clocks = {}
		local middle = WorldBuilder.clearNear(run.world, foe.room, foe.room.center, 2)
		for _, way in { Vector3.new(1, 0, 0), Vector3.new(0, 0, 1), Vector3.new(-1, 0, 0), Vector3.new(0, 0, -1) } do
			local at = middle + way * math.max(4, reachOf(run, foe.room, middle, way, 80) - 2.5)
			local clock = Foes.spawn(run, "wall_clock", foe.room, at, { summoned = true })
			clock.targetable = false
			clock.facing = -way
			table.insert(foe.clocks, clock)
		end
	end

	local function goIn(run, foe, clock)
		foe.mode = "in"
		foe.clock = clock
		foe.rest = if foe.hp < foe.maxHp * 0.5 then 0.5 else 0.9
		foe.targetable, foe.contact = false, false
		foe.chargeTime = 0
		foe.knock = Vector3.zero
		foe.position = clock.position
		Foes.setFade(foe, 1)
		Spells.fx(run, { t = "burst", p = Foes.center(clock), c = BRASS, n = 10, s = "door" })
	end

	-- From a clock to wherever its climber stands, and on across the room.
	local function lineFrom(run, foe, clock, to: Vector3): (Vector3, Vector3)
		local way = flat(to - clock.position)
		way = if way.Magnitude > 1 then way.Unit else clock.facing
		return way, clock.position + way * reachOf(run, foe.room, clock.position + way * 2, way, ACROSS)
	end

	local function tick(run, foe, to: Vector3)
		local choice = {}
		for _, clock in foe.clocks do
			-- Any but the one it just went into, and none too close to step aside from.
			if clock ~= foe.clock and dist2(clock.position, to) > 12 then
				table.insert(choice, clock)
			end
		end
		local clock = if #choice > 0 then foe.rng:pick(choice) else foe.rng:pick(foe.clocks)
		foe.mode = "tick"
		foe.clock = clock
		foe.rest = if foe.hp < foe.maxHp * 0.5 then TICK * 0.8 else TICK
		foe.position = clock.position
		local way, far = lineFrom(run, foe, clock, to)
		foe.way, foe.far = way, far
		clock.windup = foe.rest -- it shakes on its nail
		clock.body.Color = Color3.fromHex("ffe9b8")
		word(run, clock, "Tick! Tock!", BRASS)
		Spells.fx(run, { t = "line", a = clock.position, b = far, w = foe.radius * 2, d = foe.rest, c = BRASS, s = "door_lock_1" })
	end

	local function burstOut(run, foe)
		foe.mode = "out"
		foe.position = foe.clock.position + foe.way * 2.5
		foe.facing = foe.way
		foe.targetable = true
		foe.contact = true
		foe.graceUntil = 0
		Foes.setFade(foe, 0)
		foe.chargeDir = foe.way
		foe.chargeSpeed = DIVE
		foe.chargeTime = math.max(0.25, dist2(foe.far, foe.position) / DIVE)
		word(run, foe, "Cuckoo!", BRASS)
		Spells.fx(run, { t = "burst", p = Foes.center(foe), c = BRASS, n = 16, s = "boss" })
		if not foe.learned then
			return
		end
		-- Learned: the clock across the room has a bird as well.
		local other, most = nil, -1
		for _, clock in foe.clocks do
			local d = dist2(clock.position, foe.clock.position)
			if clock ~= foe.clock and d > most then
				other, most = clock, d
			end
		end
		local to = Foes.targetPosition(run, foe)
		if not other or not to then
			return
		end
		foe.answered = true
		local _, far = lineFrom(run, foe, other, to)
		local a = other.position
		other.windup = 0.95
		Spells.fx(run, { t = "line", a = a, b = far, w = 1.5 * S, d = 0.95, c = Color3.fromHex("9fe0e6") })
		table.insert(run.lobs, {
			foe = foe,
			at = far,
			time = 0.95,
			land = function()
				Spells.fx(run, { t = "beam", a = a + Vector3.new(0, 3, 0), b = far + Vector3.new(0, 3, 0), c = Color3.fromHex("9fe0e6") })
				Spells.fx(run, { t = "burst", p = far + Vector3.new(0, 3, 0), c = Color3.fromHex("9fe0e6"), n = 14 })
				Foes.hurtLine(run, a, far, 0.75 * S + 1, "the second bird")
			end,
		})
	end

	-- However its flight ended: at a wall or in the open.
	local function comeDown(run, foe)
		if foe.mode ~= "out" then
			return
		end
		foe.contact = false
		foe.dives = (foe.dives or 0) + 1
		if foe.hp < foe.maxHp * 0.5 and foe.dives % 2 == 1 then
			-- Hurt, it goes straight back in and comes again before it rests.
			local best, near = foe.clocks[1], math.huge
			for _, clock in foe.clocks do
				local d = dist2(clock.position, foe.position)
				if d < near then
					best, near = clock, d
				end
			end
			if near < 20 then
				goIn(run, foe, best)
				return
			end
		end
		foe.mode = "winded"
		daze(foe, WINDED)
		word(run, foe, "Winded", GOLD)
		Spells.fx(run, { t = "ring", p = foe.position, r = 2.5 * S, c = BRASS })
	end

	kinds.cuckoo = {
		keepsFooting = true,
		setup = function(run, foe)
			foe.dazed = 0
			foe.spit = 1
			hang(run, foe)
			goIn(run, foe, foe.clocks[foe.rng:int(1, 4)])
			foe.rest = 2.2 -- long enough to look round
		end,
		behave = function(run, foe, dt, c)
			if foe.dazed > 0 then
				foe.dazed -= dt
				if foe.dazed <= 0 then
					foe.mode = "home"
					foe.home = HOME
					foe.spit = 0.4
				end
				return Vector3.zero
			end
			if foe.mode == "in" then
				foe.rest -= dt
				if foe.rest <= 0 and c.to then
					tick(run, foe, c.to)
				end
				return Vector3.zero
			elseif foe.mode == "tick" then
				foe.rest -= dt
				foe.clock.windup = math.max(foe.rest, 0)
				if foe.rest <= 0 then
					burstOut(run, foe)
				end
				return Vector3.zero
			elseif foe.mode == "out" then
				return Vector3.zero
			end
			-- Home, over everybody's heads, dropping what it carries.
			foe.home -= dt
			foe.spit -= dt
			local best, near = nil, math.huge
			for _, clock in foe.clocks do
				local d = dist2(clock.position, foe.position)
				if clock ~= foe.clock and d < near then
					best, near = clock, d
				end
			end
			if foe.spit <= 0 and c.to then
				foe.spit = 1.5
				if foe.hp < foe.maxHp * 0.5 then
					ring(run, foe, 10, 4.2 * S)
				else
					fan(run, foe, c, 5, 0.8)
				end
			end
			if foe.home <= 0 or near < 5 then
				goIn(run, foe, best)
				return Vector3.zero
			end
			return flat(best.position - foe.position).Unit * 2.6
		end,
		chargeEnded = function(run, foe)
			comeDown(run, foe)
		end,
		hitWall = function(run, foe)
			Spells.fx(run, { t = "shake", m = 0.4, p = foe.position })
			comeDown(run, foe)
		end,
		damageScale = function(_run, foe)
			return if foe.dazed > 0 then 1.7 else 0.7
		end,
		onHit = function(_run, foe)
			shaken(foe)
		end,
		onDeath = function(run, foe)
			for _, clock in foe.clocks do
				Foes.banish(run, clock)
			end
		end,
	}

	-- The First Keeper ---------------------------------------------------------------------------------
	-- One of you, long ago. They dash out of the way of spells and are winded
	-- after, cast the climbers' own books, and use held items. The light of a
	-- lantern strips them bare; the dark covers them.

	local EMBER = Color3.fromHex("ff9a6a")
	local SHADOW = Color3.fromHex("8a86b8")
	local SEES = 5 * S
	local DODGE_EVERY = 3.6
	local OUT_OF_BREATH = 1.5
	local ITEM_EVERY = 6.5
	local WATCH = 1.6

	-- A relic of somebody's that leaves nothing half done when it goes.
	local function pocket(run, foe)
		local list = {}
		for _, one in standing(run) do
			for i, id in one.climber.relics do
				local relic = Relics.byId[id]
				if relic and (relic.rarity == "common" or relic.rarity == "uncommon" or relic.rarity == "rare") then
					table.insert(list, { climber = one.climber, index = i, relic = relic })
				end
			end
		end
		if #list == 0 then
			return
		end
		local pick = foe.rng:pick(list)
		table.remove(pick.climber.relics, pick.index)
		pick.climber.lent = pick.relic.id
		Party.rebuild(pick.climber)
		foe.pocket = { climber = pick.climber, id = pick.relic.id }
		run.Director.feed(run, pick.climber, `lent {pick.relic.name} to the First Keeper`, EMBER)
		announce(run, `They have taken {pick.climber.player.DisplayName}'s {pick.relic.name}`, "Beat them and it comes back.")
	end

	local function giveBack(run, foe)
		local held = foe.pocket
		foe.pocket = nil
		if held and held.climber.lent and run.climbers[held.climber.player] == held.climber then
			held.climber.lent = nil
			table.insert(held.climber.relics, held.id)
			Party.rebuild(held.climber)
			run.Director.feed(run, held.climber, `has {Relics.byId[held.id].name} back`, GOLD)
		end
	end

	-- The books of everyone here, by turns.
	local function nextBook(run, foe)
		local books = {}
		for _, one in standing(run) do
			if one.climber.book then
				table.insert(books, one.climber.book)
			end
		end
		foe.page = (foe.page or 0) + 1
		return books[(foe.page - 1) % math.max(1, #books) + 1]
	end

	local items = {
		function(run, foe, c)
			word(run, foe, "Bombs!", EMBER)
			for i = 0, 2 do
				local at = if i == 0 then c.to else c.to + Spells.yaw(Vector3.new(3 * S, 0, 0), foe.age + i * 2.4)
				if WorldBuilder.inside(run.world, foe.room, at, 1) then
					Foes.lob(run, foe, Foes.groundOf(run, at), 1.2 + i * 0.2, 1.8 * S, EMBER, function(p)
						Spells.fx(run, { t = "burst", p = p + Vector3.new(0, 2, 0), c = Color3.fromHex("ffb070"), n = 20, s = "blast" })
						Spells.fx(run, { t = "ring", p = p, r = 1.8 * S, c = EMBER })
						Foes.hurtNear(run, p, 1.8 * S, "the First Keeper's bombs")
					end)
				end
			end
		end,
		function(run, foe)
			word(run, foe, "A Stopped Watch!", BRASS)
			foe.watch = os.clock() + WATCH
			Spells.fx(run, { t = "ring", p = foe.position, r = 7 * S, c = BRASS, s = "door_lock_1" })
		end,
		function(run, foe, c)
			word(run, foe, "A Pocket Dark!", SHADOW)
			local best, near = nil, math.huge
			for _, lantern in foe.room.lanterns do
				local d = dist2(lantern.position, c.to)
				if lantern.burning and d < near then
					best, near = lantern, d
				end
			end
			if best then
				Spells.fx(run, { t = "beam", a = Foes.center(foe), b = best.position + Vector3.new(0, 8, 0), c = SHADOW })
				run.Director.snuff(run, foe.room, best)
			end
		end,
	}

	kinds.first_keeper = {
		keepsFooting = true,
		setup = function(run, foe)
			foe.castTimer, foe.item, foe.dodge = 2.4, 5, 2
			foe.items = foe.rng:int(0, 2)
			foe.shaded, foe.litCheck = false, 0
			pocket(run, foe)
		end,
		behave = function(run, foe, dt, c)
			local now = os.clock()
			if foe.watch then
				-- What is cast into a stopped moment hangs in it.
				local caught = {}
				for _, shot in run.shots do
					if shot.alive and shot.friendly and not shot.wait and (shot.heldUntil or 0) < now and shot.watched ~= foe.watch then
						shot.watched = foe.watch
						table.insert(caught, shot)
					end
				end
				if now >= foe.watch then
					foe.watch = nil
				else
					Spells.hold(run, caught, foe.watch - now)
				end
			end
			foe.litCheck -= dt
			if foe.litCheck <= 0 then
				foe.litCheck = 0.2
				local shaded = not Above.lit(foe.room, foe.position)
				if shaded ~= foe.shaded then
					foe.shaded = shaded
					Foes.setFade(foe, if shaded then 0.45 else 0)
				end
			end
			if not foe.last and foe.hp < foe.maxHp * 0.35 then
				foe.last = true
				local kept, near = nil, math.huge
				for _, lantern in foe.room.lanterns do
					local d = if c.to then dist2(lantern.position, c.to) else 0
					if lantern.burning and d < near then
						kept, near = lantern, d
					end
				end
				for _, lantern in foe.room.lanterns do
					if lantern ~= kept then
						run.Director.snuff(run, foe.room, lantern)
					end
				end
				foe.speed *= 1.2
				announce(run, "One light left", "Light the others again. In the dark hardly anything reaches the First Keeper.")
			end
			local winded = (foe.windedUntil or 0) > now
			if not c.to or foe.chargeTime > 0 or winded then
				return Vector3.zero
			end
			foe.dodge -= dt
			foe.castTimer -= dt * (if foe.pocket then 1.12 else 1)
			foe.item -= dt
			if foe.lunge then
				-- Learned: right after a cast, straight at you.
				foe.lunge = nil
				foe.lunged = true
				local dir = c.dir
				local from = foe.position
				local far = math.min(c.dist + 10, reachOf(run, foe.room, from, dir, 40))
				Spells.fx(run, { t = "line", a = from, b = from + dir * far, w = foe.radius * 2 + 1, d = 0.6, c = EMBER })
				foe.chargeDir, foe.chargeSpeed, foe.chargeLength = dir, 15 * S, math.max(0.15, far / (15 * S))
				Foes.windup(run, foe, 0.6, foe.radius + 1, EMBER, function()
					foe.contact = true
					foe.lunging = true
					foe.chargeTime = foe.chargeLength
				end)
				return Vector3.zero
			end
			if foe.dodge <= 0 then
				for _, shot in run.shots do
					if shot.alive and shot.friendly and (shot.heldUntil or 0) < now then
						local to = Foes.center(foe) - shot.pos
						if to.Magnitude < SEES and to.Unit:Dot(shot.dir) > 0.6 then
							foe.dodge = DODGE_EVERY
							local side = flat(shot.dir):Cross(Vector3.yAxis) * (if foe.rng:chance(0.5) then 1 else -1)
							side = if side.Magnitude > 0.1 then side.Unit else c.dir:Cross(Vector3.yAxis)
							if not WorldBuilder.inside(run.world, foe.room, foe.position + side * 3 * S, foe.radius) then
								side = -side
							end
							foe.chargeDir, foe.chargeSpeed, foe.chargeTime = side, 13 * S, 0.24
							foe.targetable = false
							foe.dodging = true
							Spells.fx(run, { t = "burst", p = Foes.center(foe), c = EMBER, n = 8, s = "dash" })
							return Vector3.zero
						end
					end
				end
			end
			if foe.item <= 0 then
				foe.item = if foe.last then ITEM_EVERY * 0.75 else ITEM_EVERY
				foe.items += 1
				local use = items[foe.items % #items + 1]
				Foes.windup(run, foe, 0.45, foe.radius + 2, GOLD, function()
					use(run, foe, c)
				end)
				return Vector3.zero
			end
			if foe.castTimer <= 0 then
				local book = nextBook(run, foe)
				if book then
					foe.castTimer = if foe.last then 2.3 else 2.9
					word(run, foe, book.name, book.color)
					Foes.windup(run, foe, 0.55, foe.radius + 2, book.color, function()
						local at = Foes.targetPosition(run, foe)
						if at then
							run.Weaving.hostile(run, foe, book, at, "the First Keeper")
							foe.lunge = foe.learned
						end
					end)
					return Vector3.zero
				end
			end
			return circle(foe, c, 6, 3.4)
		end,
		after = function(run, foe)
			if foe.chargeTime > 0 then
				return
			end
			if foe.dodging or foe.lunging then
				foe.dodging, foe.lunging = false, false
				foe.targetable = true
				foe.contact = false
				foe.windedUntil = os.clock() + OUT_OF_BREATH
				word(run, foe, "Winded", GOLD)
			end
		end,
		damageScale = function(_run, foe)
			local scale = if (foe.windedUntil or 0) > os.clock() then 1.6 else 0.85
			return if foe.shaded then scale * 0.45 else scale
		end,
		onDeath = function(run, foe)
			giveBack(run, foe)
			for _, lantern in foe.room.lanterns do
				run.Director.relight(run, foe.room, lantern, nil)
			end
			for _, one in standing(run) do
				one.climber.kindleHeat = Config.KINDLE_MAX
				Party.publish(one.climber)
			end
		end,
	}

	return kinds
end
