--!nonstrict
-- The kinds every floor shares (scripts/enemy.gd), the Waking Cellar's own
-- (scripts/foes/{snuffer,drip,shackled}.gd) and the scenery of a fight
-- (scripts/foes/fixture.gd): shackle posts, dropped lanterns and embers.

return function(Foes, Spells, Party, WorldBuilder)
	local S = Foes.S
	local flat = Foes.flat
	local dist2 = Foes.dist2
	local kinds = {}

	kinds.mote = {}

	kinds.spitter = {
		behave = function(run, foe, dt, c)
			if not c.to then
				return Vector3.zero
			end
			if not Foes.sight(run, foe, c.to, dt) then
				return c.dir
			end
			local move = Foes.keepAway(c, 5.5, 3.5, 0.5)
			if foe.timer <= 0 then
				local origin = Foes.center(foe) + c.dir * (foe.radius + 0.6)
				local aim = (c.to + Vector3.new(0, 2.5, 0) - origin).Unit
				Spells.hostileFan(run, origin, aim, if run.floorNumber > 1 then 3 else 1, 0.32)
				Spells.makeNoise(run, origin, 0.5)
				foe.timer = 2.2
			end
			return move
		end,
	}

	local function charge(run, foe, dir: Vector3, length: number, ring: number)
		foe.chargeDir = dir
		foe.facing = dir
		Foes.windup(run, foe, length, ring, Color3.fromHex("ed9b77"), function()
			foe.chargeTime = foe.chargeLength or 0.55
		end)
	end

	kinds.charger = {
		setup = function(_run, foe)
			foe.chargeSpeed = 6.5 * S
		end,
		behave = function(run, foe, _dt, c)
			if not c.to or foe.chargeTime > 0 then
				return Vector3.zero
			end
			if foe.timer <= 0 then
				charge(run, foe, c.dir, 0.7, 0.75 * S * 2)
				-- High in the tower a charger rebounds off walls twice more.
				foe.chargesLeft = if run.floorNumber >= 3 then 2 else 0
				foe.timer = 3.6
				return Vector3.zero
			end
			return c.dir
		end,
		hitWall = function(run, foe)
			if (foe.chargesLeft or 0) > 0 then
				foe.chargesLeft -= 1
				local to = Foes.targetPosition(run, foe)
				if to then
					charge(run, foe, flat(to - foe.position), 0.25, 0.6 * S * 2)
				end
			end
		end,
	}

	kinds.splitter = {
		onDeath = function(run, foe)
			local wisps = {}
			for slot = 0, 1 do
				local at = foe.position + Vector3.new((slot * 2 - 1) * 0.45 * S, 0, 0)
				local wisp = Foes.spawn(run, "wisp", foe.room, at, { summoned = foe.summoned })
				wisp.canMerge = (foe.canMerge ~= false) and run.floorNumber >= 2
				table.insert(wisps, wisp)
			end
			wisps[1].sibling, wisps[2].sibling = wisps[2], wisps[1]
		end,
	}

	-- Splitter children that both survive reach for each other and fuse
	-- back into a splitter (once).
	kinds.wisp = {
		behave = function(run, foe, dt, c)
			local sibling = foe.sibling
			if not foe.canMerge or not sibling or not sibling.alive then
				return c.dir
			end
			foe.mergeTime = (foe.mergeTime or 0) + dt
			if foe.mergeTime < 4 then
				return c.dir
			end
			local to = sibling.position - foe.position
			if dist2(sibling.position, foe.position) < 0.6 * S + foe.radius and foe.id < sibling.id then
				local fused = Foes.spawn(run, "splitter", foe.room, (foe.position + sibling.position) / 2, { summoned = foe.summoned })
				fused.hp = fused.maxHp * 0.7
				fused.canMerge = false
				Spells.fx(run, { t = "ring", p = fused.position, r = 1.2 * S, c = fused.def.color })
				for _, wisp in { foe, sibling } do
					wisp.alive = false
					wisp.targetable = false
					if wisp.model then
						wisp.model:Destroy()
					end
				end
				return Vector3.zero
			end
			return flat(to) * 1.6
		end,
	}

	-- A brute on floor 2 and above picks up a nearby mote and hurls it to
	-- land beside the climber.
	kinds.brute = {
		behave = function(run, foe, _dt, c)
			if not c.to then
				return Vector3.zero
			end
			if foe.throwing then
				return Vector3.zero
			end
			if run.floorNumber >= 2 and foe.timer <= 0 and c.dist > 3.5 * S and c.dist < 10 * S then
				for _, other in run.foes do
					if other.alive and other.kind == "mote" and not other.thrown and dist2(other.position, foe.position) < 3 * S then
						foe.timer = 5.5
						local land = c.to - c.dir * math.min(1.2 * S, c.dist * 0.2)
						if not WorldBuilder.inside(run.world, foe.room, land, 2) then
							land = c.to
						end
						other.thrown = { from = other.position, to = land, time = 0, length = 0.9 }
						other.targetable = false
						Spells.fx(run, { t = "warn", p = land, r = 1.1 * S, d = 0.9, c = Color3.fromHex("ed9b77") })
						return Vector3.zero
					end
				end
				foe.timer = 1.5
			end
			return c.dir
		end,
	}
	-- A thrown mote flies along an arc.
	kinds.mote.behave = function(run, foe, dt, c)
		local thrown = foe.thrown
		if thrown then
			thrown.time += dt
			local t = math.clamp(thrown.time / thrown.length, 0, 1)
			foe.position = thrown.from:Lerp(thrown.to, t)
			foe.lift = math.sin(t * math.pi) * 2.6 * S
			if t >= 1 then
				foe.thrown = nil
				foe.lift = 0
				foe.targetable = true
				Spells.fx(run, { t = "ring", p = foe.position, r = 1.1 * S, c = Color3.fromHex("d2a58a") })
				Foes.hurtNear(run, foe.position, 1.1 * S + 1, "a thrown mote")
			end
			return Vector3.zero
		end
		return c.dir
	end

	-- A moth drawn to flame: it puts out lanterns, then comes for you.
	kinds.snuffer = {
		body = function(foe)
			local r = foe.radius
			for _, side in { -1, 1 } do
				Foes.addPiece(
					foe,
					"Wing",
					Vector3.new(r * 1.6, 0.15, r * 1.1),
					Color3.fromHex("e8e0c8"),
					Enum.Material.SmoothPlastic,
					0.2,
					CFrame.new(side * r * 1.1, r * 0.2, 0),
					{ wing = side }
				)
			end
		end,
		behave = function(run, foe, dt, c)
			local burning = {}
			for _, lantern in foe.room.lanterns do
				if lantern.burning then
					table.insert(burning, lantern)
				end
			end
			if #burning == 0 then
				return c.dir
			end
			if not foe.lantern or not foe.lantern.burning then
				local best, bestDist = nil, math.huge
				for _, lantern in burning do
					local d = dist2(lantern.position, foe.position)
					if d < bestDist then
						best, bestDist = lantern, d
					end
				end
				foe.lantern = best
				foe.hover = 0
			end
			local d = Vector3.new(foe.lantern.position.X - foe.position.X, 0, foe.lantern.position.Z - foe.position.Z)
			if d.Magnitude < 4 then
				foe.hover = (foe.hover or 0) + dt
				if foe.hover >= 1 then
					run.Director.snuff(run, foe.room, foe.lantern)
					foe.lantern = nil
					foe.hover = 0
				end
				return Vector3.zero
			end
			return d.Unit
		end,
	}

	-- A drip clings to the ceiling as a shadow, following the last noise,
	-- then drops in a splash of wax.
	kinds.drip = {
		setup = function(run, foe)
			foe.state = "ceiling"
			foe.targetable = false
			foe.contact = false
			foe.timer = 2.4 + foe.rng:next() * 1.2
			Foes.setFade(foe, 1)
			local shadow = Foes.newPart(
				run.world.foes,
				"DripShadow",
				Vector3.new(0.2, foe.radius * 2.6, foe.radius * 2.6),
				Color3.fromHex("1a1612"),
				Enum.Material.SmoothPlastic,
				0.3
			)
			shadow.Shape = Enum.PartType.Cylinder
			foe.shadow = Foes.own(foe, shadow)
		end,
		behave = function(run, foe, dt, c)
			if foe.state == "ceiling" then
				local to = Foes.latestNoise(run, 2.5) or c.to
				if foe.shadow then
					foe.shadow.CFrame = CFrame.new(Vector3.new(foe.position.X, run.world.origin.Y + 0.12, foe.position.Z))
						* CFrame.Angles(0, 0, math.rad(90))
				end
				if not to then
					return Vector3.zero
				end
				local d = dist2(to, foe.position)
				if (foe.timer <= 0 and d < 2.2 * S) or foe.age > 7 then
					foe.state = "falling"
					foe.fall = 0.6
					Spells.fx(run, { t = "warn", p = foe.position, r = 2.2 * S, d = 0.6, c = Color3.fromHex("e8d6a8") })
					return Vector3.zero
				end
				return if d > 1 then flat(to - foe.position) else Vector3.zero
			elseif foe.state == "falling" then
				foe.fall -= dt
				if foe.shadow then
					local s = foe.radius * (1.6 + foe.fall * 1.6)
					foe.shadow.Size = Vector3.new(0.2, s, s)
				end
				if foe.fall <= 0 then
					foe.state = "ground"
					foe.targetable = true
					foe.contact = true
					Foes.setFade(foe, 0)
					if foe.shadow then
						foe.shadow:Destroy()
						foe.shadow = nil
					end
					foe.speed *= 0.6
					Spells.fx(run, { t = "ring", p = foe.position, r = 2.2 * S, c = Color3.fromHex("e8d6a8") })
					Foes.hurtNear(run, foe.position, 2.2 * S, "a falling drip")
					if run.residue then
						run.residue:add("wax", foe.position, 1.0 * S)
					end
				end
				return Vector3.zero
			end
			return c.dir
		end,
	}

	-- Chained to a post until the post is shot down.
	kinds.shackled = {
		body = function(foe)
			local r = foe.radius
			Foes.addPiece(
				foe,
				"Collar",
				Vector3.new(r * 2.1, 0.6, r * 2.1),
				Color3.fromHex("4f4a44"),
				Enum.Material.Metal,
				0,
				CFrame.new(0, foe.height * 0.35, 0)
			)
		end,
		setup = function(run, foe)
			local post = Foes.spawn(run, "shackle_post", foe.room, foe.position + Vector3.new(0, 0, 0.1), nil)
			post.prisoner = foe
			foe.post = post
			foe.slamCooldown = 1.5
			local a0 = Instance.new("Attachment")
			a0.Parent = post.body
			a0.Position = Vector3.new(1, 0, 0)
			local a1 = foe.body:FindFirstChild("Center")
			local chain = Instance.new("Beam")
			chain.Attachment0 = a0
			chain.Attachment1 = a1
			chain.Color = ColorSequence.new(Color3.fromHex("9a8466"))
			chain.Width0 = 0.5
			chain.Width1 = 0.5
			chain.Segments = 6
			chain.CurveSize0 = -2
			chain.CurveSize1 = 2
			chain.FaceCamera = true
			chain.Parent = post.body
			foe.chain = chain
		end,
		behave = function(run, foe, dt, c)
			foe.slamCooldown -= dt
			if not c.to then
				return Vector3.zero
			end
			if c.dist < 2.3 * S + foe.radius and foe.slamCooldown <= 0 then
				foe.slamCooldown = 2.6
				Foes.windup(run, foe, 0.7, 1.7 * S + foe.radius, Color3.fromHex("ed9b77"), function()
					Spells.fx(run, { t = "ring", p = foe.position, r = 1.7 * S + foe.radius, c = Color3.fromHex("eaa16f") })
					Foes.hurtNear(run, foe.position, 1.7 * S + foe.radius + 1, "the Shackled")
					Spells.makeNoise(run, foe.position, 2)
				end)
				return Vector3.zero
			end
			local goal = c.to
			if foe.post and foe.post.alive then
				local reach = Vector3.new(c.to.X - foe.post.position.X, 0, c.to.Z - foe.post.position.Z)
				local leash = 4.2 * S
				if reach.Magnitude > leash then
					goal = foe.post.position + reach.Unit * leash
				end
			end
			local d = Vector3.new(goal.X - foe.position.X, 0, goal.Z - foe.position.Z)
			return if d.Magnitude > 1 then d.Unit else Vector3.zero
		end,
		onDeath = function(run, foe)
			if foe.post and foe.post.alive then
				Foes.kill(run, foe.post, nil)
			end
		end,
	}

	kinds.shackle_post = {
		moves = false,
		turns = false,
		behave = function()
			return Vector3.zero
		end,
		onDeath = function(run, foe)
			local prisoner = foe.prisoner
			if prisoner and prisoner.alive then
				prisoner.post = nil
				prisoner.speed *= 1.5
				if prisoner.chain then
					prisoner.chain:Destroy()
				end
				run.Director.announce(run, "The Shackled breaks free", "", Color3.fromHex("e0a18b"))
			end
		end,
	}

	-- A lantern on the floor where its Lampwright fell. It keeps burning,
	-- and bursts at the first hit.
	kinds.dropped_lantern = {
		moves = false,
		turns = false,
		setup = function(_run, foe)
			foe.lightReach = 3.2 * S
			local light = Instance.new("PointLight")
			light.Color = Color3.fromHex("ffc27a")
			light.Range = 3.2 * S * 1.6
			light.Brightness = 1.6
			light.Parent = foe.body
			foe.body.Material = Enum.Material.Neon
		end,
		behave = function()
			return Vector3.zero
		end,
		onDeath = function(run, foe)
			Spells.blast(run, foe.lastHitBy, foe.position, 2.6 * S, 25, foe)
		end,
	}

	-- A cinder ember: a new Cinderling kindles from it three seconds after
	-- one falls, unless a climber steps on it first.
	kinds.ember = {
		moves = false,
		turns = false,
		setup = function(_run, foe)
			foe.targetable = false
			foe.timer = 3
			foe.body.Material = Enum.Material.Neon
		end,
		behave = function(run, foe, _dt, _c)
			for _, climber in run.climbersList do
				local root = Party.root(climber)
				if root and not climber.downed and dist2(root.Position, foe.position) < 0.8 * S + 1.5 then
					foe.targetable = true
					Foes.kill(run, foe, climber)
					table.insert(run.hitQueue, { p = foe.position + Vector3.new(0, 3, 0), r = "Stamped out", c = Color3.fromHex("ffb070") })
					return Vector3.zero
				end
			end
			if foe.timer <= 0 then
				foe.alive = false
				foe.model:Destroy()
				local flame = Foes.spawn(run, "cinderling", foe.room, foe.position, { summoned = foe.summoned })
				flame.generation = foe.generation or 1
				flame.hp = flame.maxHp * 0.6
			end
			return Vector3.zero
		end,
	}

	return kinds
end
