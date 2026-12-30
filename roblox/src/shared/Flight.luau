--!strict
-- How a woven spell travels: the path line of a spellbook, as pure numbers.
--
-- A path answers three questions for any moment of a flight (u runs from 0
-- at the hand to 1 at the end): how fast it goes, how far to the side of
-- its heading it sits, and how hard it turns. The server flies spells with
-- it, clients draw them with it, and the forge test-fires books with it, so
-- all three always agree.

local Flight = {}

export type Path = {
	ids: { string }, -- one or two of Flight.IDS
	amp: number, -- how far it sways, in metres
	cycles: number, -- how often it sways
	loopAt: number,
	stallAt: number,
	hops: number,
	side: number, -- 1 or -1: which way it bends first
	reach: number, -- metres
	sway: boolean?, -- Moon Shard's weave on top
	gather: boolean?, -- gathers speed on top
	hard: boolean?, -- turns home twice over: strikes harder on the way back
}

Flight.IDS = { "straight", "weave", "swerve", "loop", "stall", "rush", "drift", "home", "skip" }

local TAU = math.pi * 2
local LOOP = 0.3 -- the share of a flight a loop takes

-- Pace (times the spell's speed), offset to the side (metres) and turn
-- (radians for a whole flight) at u. `mirror` is 1 or -1.
function Flight.at(path: Path, u: number, mirror: number): (number, number, number)
	local pace, side, turn = 1, 0, 0
	local lean = path.side * mirror
	for _, id in path.ids do
		if id == "weave" then
			side += path.amp * math.sin(TAU * path.cycles * u) * math.min(1, u * 4) * lean
		elseif id == "swerve" then
			side += path.amp * 1.5 * math.sin(math.pi * math.min(1, u * 1.15)) * lean
		elseif id == "loop" then
			if u > path.loopAt and u < path.loopAt + LOOP then
				turn += TAU / LOOP * lean
			end
		elseif id == "stall" then
			pace *= if u < path.stallAt then 1.1 elseif u < path.stallAt + 0.3 then 0.04 else 2.5
		elseif id == "rush" then
			pace *= 0.3 + 1.7 * u * u + 0.3 * u
		elseif id == "drift" then
			pace *= 1.9 * (1 - u) ^ 1.3 + 0.15
		elseif id == "skip" then
			pace *= if (u * path.hops) % 1 > 0.72 then 3.3 else 0.1
		end
	end
	if path.sway then
		side += 0.9 * math.sin(TAU * 1.7 * u) * math.min(1, u * 4) * lean
	end
	if path.gather then
		pace *= 0.75 + 0.9 * u
	end
	return pace, side, turn
end

function Flight.goesHome(path: Path): boolean
	return table.find(path.ids, "home") ~= nil
end

-- A path as a climber's relics bend it. The same table comes back when
-- they change nothing.
function Flight.with(path: Path, sway: boolean, gather: boolean, returning: boolean): Path
	if not (sway or gather or returning) then
		return path
	end
	local out = table.clone(path)
	if returning then
		if Flight.goesHome(path) then
			out.hard = true
		else
			out.ids = table.clone(path.ids)
			table.insert(out.ids, "home")
		end
	end
	out.sway = sway or nil
	out.gather = gather or nil
	return out
end

-- The shortest way round from one heading to another, in radians.
function Flight.between(from: number, to: number): number
	return (to - from + math.pi) % TAU - math.pi
end

-- How much of a turn toward a foe a seeking spell makes this step.
function Flight.steer(gap: number, homing: number, dt: number): number
	if math.abs(gap) > 1.7 then
		return 0 -- behind it: a spell does not turn right round
	end
	return gap * math.min(1, dt * homing * 1.5)
end

-- How much of a turn toward its caster a returning spell makes this step.
function Flight.turnBack(gap: number, dt: number): number
	return gap * math.min(1, dt * 9)
end

-- In the world ----------------------------------------------------------------

-- A spell in flight, as the server and every client keep it.
export type Flyer = {
	pos: Vector3,
	dir: Vector3,
	age: number,
	life: number,
	speed: number, -- studs a second
	path: Path,
	mirror: number,
	side: number, -- how far off its heading it was a step ago, in studs
	straight: boolean?, -- flies straight, whatever the path says
	turned: boolean?, -- on the way home
	low: number, -- it skims along no lower than this
}

Flight.HAND = 3.4 -- studs in a metre

local function headed(angle: number, pitch: number): Vector3
	local flat = math.sqrt(math.max(0, 1 - pitch * pitch))
	return Vector3.new(math.sin(angle) * flat, pitch, math.cos(angle) * flat)
end

-- One step. Turns the flyer (home toward `home`, or `homing` toward
-- `target`), ages it, and answers where it would be with nothing in the way.
function Flight.fly(f: Flyer, dt: number, home: Vector3?, target: Vector3?, homing: number): Vector3
	f.age += dt
	local u = math.min(1, f.age / f.life)
	local pace, side, turn = 1, 0, 0
	if not f.straight then
		pace, side, turn = Flight.at(f.path, u, f.mirror)
	end
	side *= Flight.HAND
	local angle = math.atan2(f.dir.X, f.dir.Z)
	local pitch = math.clamp(f.dir.Y, -0.9, 0.9)
	if home and not f.straight and u > 0.5 and Flight.goesHome(f.path) then
		f.turned = true
		local to = home - f.pos
		angle += Flight.turnBack(Flight.between(angle, math.atan2(to.X, to.Z)), dt)
		pitch += (math.clamp(to.Y / math.max(1, to.Magnitude), -0.9, 0.9) - pitch) * math.min(1, dt * 9)
		side = 0
	elseif target and homing > 0 then
		local to = target - f.pos
		local gap = Flight.between(angle, math.atan2(to.X, to.Z))
		local bend = Flight.steer(gap, homing, dt)
		if bend ~= 0 then
			angle += bend
			pitch += (math.clamp(to.Y / math.max(1, to.Magnitude), -0.9, 0.9) - pitch) * math.min(1, dt * homing * 1.5)
		end
	end
	angle += turn * dt / f.life
	local lean = side - f.side
	f.side = side
	f.dir = headed(angle, pitch)
	local to = f.pos + f.dir * (f.speed * pace * dt) + Vector3.new(math.cos(angle), 0, -math.sin(angle)) * lean
	-- A spell aimed at the floor skims along it instead of ending there.
	if to.Y < f.low and f.dir.Y < 0 then
		to = Vector3.new(to.X, math.min(f.pos.Y, f.low), to.Z)
		f.dir = headed(angle, 0)
	end
	return to
end

return Flight
