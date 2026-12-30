--!nonstrict
-- What the bosses of the floors' second versions share (Others, Upper).

return function(Foes, Spells, _Party, WorldBuilder)
	local S = Foes.S
	local Common = {}

	function Common.flat(v: Vector3): Vector3
		return Vector3.new(v.X, 0, v.Z)
	end

	function Common.word(run, foe, text: string, color: Color3)
		table.insert(run.hitQueue, { p = Foes.center(foe) + Vector3.new(0, foe.height / 2 + 1, 0), r = text, c = color })
	end

	function Common.announce(run, title: string, line: string)
		run.Director.announce(run, title, line, Color3.fromHex("e0a18b"))
	end

	function Common.ring(run, foe, count: number, speed: number)
		for i = 0, count - 1 do
			local d = Spells.yaw(Vector3.new(1, 0, 0), math.pi * 2 * i / count + foe.age)
			Spells.hostile(run, Foes.center(foe) + d * (foe.radius + 1), d, speed)
		end
	end

	function Common.fan(run, foe, c, count: number, spread: number, speed: number?)
		if not c.to then
			return
		end
		local origin = Foes.center(foe) + c.dir * (foe.radius + 1)
		local aim = c.to + Vector3.new(0, 2.5, 0) - origin
		Spells.hostileFan(run, origin, if aim.Magnitude > 0.01 then aim.Unit else c.dir, count, spread, speed)
	end

	-- Comes to a middle distance and walks round its climber.
	function Common.circle(foe, c, far: number, near: number): Vector3
		if c.dist > far * S then
			return c.dir
		elseif c.dist < near * S then
			return -c.dir * 0.7
		end
		local side = if math.floor(foe.age / 5) % 2 == 0 then 1 else -1
		return c.dir:Cross(Vector3.yAxis) * side * 0.6
	end

	function Common.openTo(run, room, at: Vector3, margin: number): boolean
		return WorldBuilder.inside(run.world, room, at, margin) and not WorldBuilder.blocked(run.world, room, at, margin)
	end

	-- How far a line runs before it leaves the room.
	function Common.reachOf(run, room, from: Vector3, dir: Vector3, most: number): number
		local far = 0
		while far < most and WorldBuilder.inside(run.world, room, from + dir * (far + 2), 1) do
			far += 2
		end
		return far
	end

	-- Scenery shows its health too, once it is struck: it is there to be broken.
	function Common.showHealth(foe)
		if foe.healthGui then
			foe.healthGui.Enabled = true
			foe.healthFill.Size = UDim2.fromScale(math.clamp(foe.hp / foe.maxHp, 0, 1), 1)
		end
	end

	-- Dazed, a boss takes far more; but no more than a third of its health
	-- before it shakes it off, so that a strong party still gets a fight.
	local SHAKES_OFF = 0.34
	function Common.daze(foe, seconds: number)
		foe.dazed = seconds
		foe.dazedTo = foe.hp - foe.maxHp * SHAKES_OFF
		foe.windup, foe.onWindup = 0, nil
	end
	function Common.shaken(foe)
		if foe.dazed > 0.25 and foe.hp < foe.dazedTo then
			foe.dazed = 0.25
		end
	end

	return Common
end
