--!nonstrict
-- What bosses learn from being beaten (Shared/Waking.learnedOf): one new
-- move each, on top of the fight you know. Each has a tell, and each one
-- bends the fight's own rule instead of adding damage:
--
--   Hearth Warden     throws his lantern, so the only light moves
--   Sluice Mother     drags one lantern's island under during the flood
--   Mosskeeper        grows false hearts that burst into spores
--   Chandler          fire runs through her wax from both ends
--   Archivist         freezes your spells in the air, then sends them back
--   Kilnmother        throws half-fired Clinkers out of her open door
--   Hour Keeper       stops the hands dead, then sweeps the other way
--   Last Light        casts your own spellbook, exactly as you do
--
-- Bosses.luau calls this with its kinds; a boss that has not learned
-- fights as it always did.

return function(Foes, Spells, Party, WorldBuilder, kinds)
	local S = Foes.S
	local dist2 = Foes.dist2

	local function word(run, foe, text: string, color: Color3)
		table.insert(run.hitQueue, { p = Foes.center(foe) + Vector3.new(0, foe.height / 2 + 1, 0), r = text, c = color })
	end

	-- Adds `step` before a boss's own thinking. When it answers with a
	-- movement, the boss is busy with the new move and does nothing else.
	local function teach(kind: string, setup, step)
		local spec = kinds[kind]
		local behave, begin = spec.behave, spec.setup
		spec.setup = function(run, foe, opts)
			begin(run, foe, opts)
			if foe.learned then
				setup(run, foe)
			end
		end
		spec.behave = function(run, foe, dt, c)
			local busy = if foe.learned then step(run, foe, dt, c) else nil
			return busy or behave(run, foe, dt, c)
		end
	end

	-- The Hearth Warden: the lantern flies ------------------------------------------

	local LIGHT = Color3.fromHex("ffcb7d")
	Foes.THROWN_POOL = 3.4 * S -- how far the thrown lantern's light reaches

	teach("warden", function(_run, foe)
		foe.throwTimer = 7
	end, function(run, foe, dt, c)
		if foe.lanternBroken then
			foe.lanternThrow, foe.thrownAt = nil, nil
			return nil
		end
		local thrown = foe.lanternThrow
		if thrown then
			thrown.age += dt
			if thrown.age < thrown.flight then
				local t = thrown.age / thrown.flight
				foe.lanternPosition = thrown.from:Lerp(thrown.to, t) + Vector3.new(0, math.sin(t * math.pi) * 9, 0)
			elseif not foe.thrownAt then
				foe.thrownAt = Foes.groundOf(run, thrown.to)
				foe.lanternPosition = thrown.to
				Spells.fx(run, { t = "ring", p = foe.thrownAt, r = Foes.THROWN_POOL, c = LIGHT })
				Foes.hurtNear(run, foe.thrownAt, 1.2 * S, "the Warden's thrown lantern", true)
			elseif thrown.age > thrown.flight + 5 then
				foe.lanternThrow, foe.thrownAt = nil, nil
				foe.throwTimer = 9
				word(run, foe, "It flies back to his hand", LIGHT)
			end
			return nil
		end
		foe.throwTimer -= dt
		if foe.throwTimer > 0 or foe.stunned > 0 or not c.to then
			return nil
		end
		-- To the far side of the climber from him: the light leaves with it.
		local to = c.to + c.dir * 2 * S
		if not WorldBuilder.inside(run.world, foe.room, to, 5) then
			to = c.to
		end
		foe.throwTimer = 9
		Spells.fx(run, { t = "warn", p = to, r = Foes.THROWN_POOL, d = 1.5, c = LIGHT })
		word(run, foe, "Catch!", LIGHT)
		Foes.windup(run, foe, 0.8, foe.radius + 1.5, LIGHT, function()
			foe.lanternThrow = { from = foe.lanternPosition, to = to + Vector3.new(0, 2, 0), age = 0, flight = 0.7 }
		end)
		return Vector3.zero
	end)

	-- The Sluice Mother: an island goes under ------------------------------------------

	local WATER = Color3.fromHex("7fb6d6")

	teach("sluice", function(_run, _foe) end, function(run, foe, _dt, c)
		local r = run.residue
		if foe.phase ~= "flood" or not r or not foe.flooded then
			foe.sank = false
			return nil
		end
		if foe.sank or foe.phaseLeft > 6.6 or not c.to then
			return nil
		end
		foe.sank = true
		-- The island its climber stands on, or the nearest: never the last one.
		local best, near, count = nil, math.huge, 0
		for _, lantern in foe.room.lanterns do
			count += 1
			local d = dist2(lantern.position, c.to)
			if d < near then
				best, near = lantern, d
			end
		end
		if not best or count < 2 then
			return nil
		end
		Spells.fx(run, { t = "shake", m = 0.25, p = best.position })
		table.insert(run.hitQueue, { p = best.position + Vector3.new(0, 7, 0), r = "Going under!", c = WATER })
		Foes.lob(run, foe, best.position, 1.8, 2 * S, WATER, function()
			if foe.phase ~= "flood" or not foe.flooded then
				return
			end
			run.Director.snuff(run, foe.room, best)
			Spells.fx(run, { t = "ring", p = best.position, r = 2.4 * S, c = WATER })
			for _, t in r:tilesIn(best.position, 2.2 * S) do
				local at = r:center(t[1], t[2])
				if r:kindAt(at) == "" and WorldBuilder.inside(run.world, foe.room, at, 0) then
					r:setTile(t[1], t[2], "water", true)
					table.insert(foe.flooded, t)
				end
			end
		end)
		return nil
	end)

	-- The Mosskeeper: false hearts ----------------------------------------------------------

	local SPORE = Color3.fromHex("d07a8a")

	teach("mosskeeper", function(_run, foe)
		foe.heartTimer = 5
	end, function(run, foe, dt, c)
		if foe.phase ~= 1 or not c.to then
			return nil
		end
		foe.heartTimer -= dt
		if foe.heartTimer > 0 then
			return nil
		end
		foe.heartTimer = 11
		local standing = 0
		for _, other in run.foes do
			if other.alive and other.kind == "false_heart" and other.room == foe.room then
				standing += 1
			end
		end
		for i = 1, math.min(2, 4 - standing) do
			local side = Spells.yaw(c.dir, if i == 1 then 1.2 else -1.2)
			local at = c.to + side * 2.4 * S
			if not WorldBuilder.inside(run.world, foe.room, at, 4) then
				at = WorldBuilder.randomPoint(run.world, foe.room, foe.rng, 6)
			end
			Foes.lob(run, foe, at, 0.9, 0.9 * S, SPORE, function(p)
				Foes.spawn(run, "false_heart", foe.room, p, { summoned = true, keeper = foe })
			end)
		end
		word(run, foe, "Which one beats?", SPORE)
		return nil
	end)

	-- The Chandler: fire from both ends ------------------------------------------------------

	local FLAME = Color3.fromHex("ffb070")
	local RUN_SECONDS = 2.4

	teach("chandler", function(_run, foe)
		foe.endsTimer = 7
	end, function(run, foe, dt, c)
		local r = run.residue
		if not r then
			return nil
		end
		local fuse = foe.fuse
		if fuse then
			fuse.age += dt
			while fuse.tiles[1] and fuse.tiles[1].at <= fuse.age do
				local t = table.remove(fuse.tiles, 1).tile
				if r:kindAt(r:center(t[1], t[2])) == "wax" then
					r:setTile(t[1], t[2], "fire")
				end
			end
			if #fuse.tiles == 0 then
				foe.fuse = nil
			end
			return nil
		end
		foe.endsTimer -= dt
		-- Well before her wick catches, so the two never fall together.
		if foe.endsTimer > 0 or foe.wickTimer < 4.5 then
			return nil
		end
		if not c.to then
			return nil
		end
		foe.endsTimer = 12
		-- One long line of wax through her climber, from wall to wall.
		local across = c.dir:Cross(Vector3.yAxis)
		local a, b = c.to, c.to
		for _, side in { -1, 1 } do
			for step = 0, 9 do
				local p = c.to + across * side * step * 4.4
				if not WorldBuilder.inside(run.world, foe.room, p, 2) then
					break
				end
				r:add("wax", p, 3)
				if side < 0 then
					a = p
				else
					b = p
				end
			end
		end
		local wax = {}
		for _, t in r:roomTiles(foe.room) do
			local at = r:center(t[1], t[2])
			if r:kindAt(at) == "wax" then
				table.insert(wax, { tile = t, p = at })
			end
		end
		local most = 0.1
		for _, w in wax do
			w.d = math.min(dist2(w.p, a), dist2(w.p, b))
			most = math.max(most, w.d)
		end
		local tiles = {}
		for _, w in wax do
			table.insert(tiles, { tile = w.tile, at = 1.1 + w.d / most * RUN_SECONDS })
		end
		table.sort(tiles, function(x, y)
			return x.at < y.at
		end)
		foe.fuse = { age = 0, tiles = tiles }
		for _, p in { a, b } do
			Spells.fx(run, { t = "warn", p = p, r = 1.4 * S, d = 1.1, c = FLAME })
		end
		word(run, foe, "Both ends!", FLAME)
		return nil
	end)

	-- The Hoarfrost Archivist: your words, returned ---------------------------------------------

	local FROST = Color3.fromHex("bfe6ff")
	local CATCH = 6.5 * S
	local MOST_CAUGHT = 12

	teach("archivist", function(_run, foe)
		foe.catchTimer = 6
	end, function(run, foe, dt, _c)
		local now = os.clock()
		if foe.catching then
			-- While the cold holds, spells that come near stop in the air.
			for _, shot in table.clone(run.shots) do
				if shot.alive and shot.friendly and #foe.caught < MOST_CAUGHT and dist2(shot.pos, foe.position) < CATCH then
					local owner = shot.owner
					Spells.endShot(run, shot)
					local root = owner and Party.root(owner)
					local to = if root then root.Position - shot.pos else -shot.dir
					local back = Spells.hostile(run, shot.pos, if to.Magnitude > 0.1 then to.Unit else foe.facing)
					back.source = "your own spell, returned"
					table.insert(foe.caught, back)
					Spells.hold(run, { back }, math.max(0.4, foe.catching - now + 0.5))
				end
			end
			if now >= foe.catching then
				if #foe.caught > 0 then
					word(run, foe, "Returned to sender", FROST)
				end
				foe.catching, foe.caught = nil, nil
			end
			return Vector3.zero
		end
		foe.catchTimer -= dt
		if foe.catchTimer > 0 then
			return nil
		end
		foe.catchTimer = 10
		word(run, foe, "Silence.", FROST)
		Foes.windup(run, foe, 0.7, CATCH, FROST, function()
			foe.catching = os.clock() + 1.8
			foe.caught = {}
			Spells.fx(run, { t = "ring", p = foe.position, r = CATCH, c = FROST })
			Spells.fx(run, { t = "warn", p = foe.position, r = CATCH, d = 1.8, c = FROST })
		end)
		return Vector3.zero
	end)

	-- The Kilnmother: half-fired ------------------------------------------------------------------

	local COAL = Color3.fromHex("ff8a4a")

	teach("kilnmother", function(_run, foe)
		foe.threw = false
	end, function(run, foe, _dt, c)
		if not foe.doorOpen then
			foe.threw = false
			return nil
		end
		if foe.threw or not c.to then
			return nil
		end
		foe.threw = true
		local standing = 0
		for _, other in run.foes do
			if other.alive and other.kind == "clinker" and other.room == foe.room then
				standing += 1
			end
		end
		for i = 1, math.min(2, 3 - standing) do
			local at = c.to + Spells.yaw(c.dir, if i == 1 then 1.3 else -1.3) * 2 * S
			if not WorldBuilder.inside(run.world, foe.room, at, 4) then
				at = c.to
			end
			Foes.lob(run, foe, at, 1.2, 1.2 * S, COAL, function(p)
				Foes.hurtNear(run, p, 1.2 * S, "a half-fired Clinker", true)
				local clinker = Foes.spawn(run, "clinker", foe.room, p, { summoned = true })
				-- Still soft from the kiln: half the life, and burning, which is
				-- when a Clinker can be hurt.
				clinker.maxHp *= 0.5
				clinker.hp = clinker.maxHp
				clinker.burnUntil = os.clock() + 6
				clinker.burnPower = 0.5
			end)
		end
		word(run, foe, "Not done yet", COAL)
		return nil
	end)

	-- The Hour Keeper: the hands stop --------------------------------------------------------------

	local BRASS = Color3.fromHex("ffe08a")

	teach("hourkeeper", function(_run, foe)
		foe.stopTimer = 8
	end, function(run, foe, dt, _c)
		-- foe.handPace is read by his own clockwork (Bosses.luau).
		local stop = foe.stopping
		if stop then
			stop.age += dt
			foe.handPace = if stop.age < 1.1 then 0 elseif stop.age < 2.7 then -2 else 1
			if stop.age >= 1.1 and not stop.swept then
				stop.swept = true
				Spells.fx(run, { t = "shake", m = 0.3, p = foe.position })
				word(run, foe, "Tock!", BRASS)
			end
			if stop.age >= 2.7 then
				foe.stopping = nil
			end
			return nil
		end
		foe.handPace = 1
		foe.stopTimer -= dt
		if foe.stopTimer <= 0 and foe.reverseLeft <= 0 then
			foe.stopTimer = 9
			foe.reverseTimer = math.max(foe.reverseTimer, 4) -- never both at once
			foe.stopping = { age = 0 }
			word(run, foe, "Tick...", BRASS)
			Spells.fx(run, { t = "warn", p = foe.position, r = foe.radius + 2, d = 1.1, c = BRASS })
		end
		return nil
	end)

	-- The Last Light: your own book ------------------------------------------------------------------

	local VIOLET = Color3.fromHex("b9a0ff")

	teach("last_light", function(_run, foe)
		foe.bookTimer = 5
	end, function(run, foe, dt, c)
		foe.bookTimer -= dt
		if foe.bookTimer > 0 or foe.channel or not foe.targetable or not c.climber then
			return nil
		end
		local book = c.climber.book
		if not book then
			return nil
		end
		foe.bookTimer = 5.5
		foe.volleyTimer = math.max(foe.volleyTimer, 1.4) -- in place of a volley
		word(run, foe, book.name, book.color)
		Foes.windup(run, foe, 0.6, foe.radius + 2, VIOLET, function()
			local at = Foes.targetPosition(run, foe)
			if at then
				run.Weaving.hostile(run, foe, book, at, "your own spellbook")
			end
		end)
		return Vector3.zero
	end)
end
