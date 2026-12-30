--!nonstrict
-- What foes do when nobody is looking. The rooms next to the party fill
-- before anyone walks in, and what lives there is busy: polishing a
-- lantern, scraping at a wall, dozing, chasing its friends. Now and then
-- two kinds are already fighting each other.
--
-- A foe that has not noticed you takes double from the first hit.
--
-- Until a fight begins these foes wait in `run.calm`, by room, so nothing
-- that seeks foes by itself (a moth, a mote, a homing spell) picks a fight
-- through a doorway. A spell aimed at one does.

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Rng = require(Shared.Rng)

local Foes = require(script.Parent.Foes)
local Party = require(script.Parent.Party)
local WorldBuilder = require(script.Parent.WorldBuilder)

local Life = {}

Life.UNSEEN = 2 -- what the first hit on an unaware foe counts for
local NEAR = 15 -- studs: closer than this, it hears you
local FEUD_CHANCE = 0.13
local FEUD_TIME = 12 -- how long rivals go on once climbers are in the room
local FEUD_BLOW = 0.05 -- of the rival's whole life
local FEUD_FLOOR = 0.3 -- they never finish each other off
local HEARD = 70 -- studs: signs of life farther off are not sent

-- What each kind does with its evening.
local HABITS = {
	mote = "play",
	wisp = "play",
	cinderling = "play",
	pages = "play",
	charger = "scrape",
	clinker = "scrape",
	brute = "doze",
	shackled = "doze",
	sporecap = "doze",
	spitter = "wander",
	splitter = "wander",
	bailer = "wander",
	lichen = "wander",
	mourner = "wander",
	snuffer = "lamp",
	lampwright = "lamp",
	tallow = "warm",
	bellows = "warm",
	cog = "pace",
	scrivener = "write",
	prism = "still",
	chime = "still",
	rootling = "still",
	doorkeeper = "pace",
	pilferer = "wander",
	mender = "wander",
	kegling = "play",
	sighter = "still",
	tocker = "still",
	shade = "write",
	sunspot = "still",
	marionette = "still",
	prompter = "write",
	stagehand = "doze",
	star_moth = "play",
	lensman = "wander",
	orrery = "still",
	mimic = "hidden",
	angler = "hidden",
	drip = "hidden",
	lurker = "hidden",
}
Life.HABITS = HABITS

local function flatTo(foe, at: Vector3): (Vector3, number)
	local d = Vector3.new(at.X - foe.position.X, 0, at.Z - foe.position.Z)
	local m = d.Magnitude
	return if m > 0.05 then d.Unit else Vector3.zero, m
end

local function heard(run, at: Vector3): boolean
	for _, climber in run.climbersList do
		local root = Party.root(climber)
		if root and Foes.dist2(root.Position, at) < HEARD then
			return true
		end
	end
	return false
end

-- A small sign of life over a foe's head.
local function word(run, foe, text: string, color: string)
	if heard(run, foe.position) then
		table.insert(run.hitQueue, { p = Foes.center(foe) + Vector3.new(0, foe.height / 2 + 0.6, 0), r = text, c = Color3.fromHex(color) })
	end
end

local function sparks(run, at: Vector3, color: string, n: number)
	if heard(run, at) then
		run.Spells.fx(run, { t = "burst", p = at, c = Color3.fromHex(color), n = n })
	end
end

-- Habits. Each gives the way to walk (its length is the pace, 1 at most) --------

local habits = {}

-- To a spot of its own, a pause, and on to the next.
local function stroll(run, foe, reach: number): Vector3
	if not foe.spot or foe.rest then
		if foe.rest and foe.rest > foe.age then
			return Vector3.zero
		end
		foe.rest = nil
		for _ = 1, 8 do
			local a = foe.rng:float(0, math.pi * 2)
			local at = foe.position + Vector3.new(math.cos(a), 0, math.sin(a)) * foe.rng:float(5, reach)
			if
				WorldBuilder.inside(run.world, foe.room, at, foe.radius + 1.5)
				and not WorldBuilder.blocked(run.world, foe.room, at, foe.radius + 0.5)
			then
				foe.spot = at
				foe.spotBy = foe.age + 6
				break
			end
		end
	end
	if not foe.spot then
		return Vector3.zero
	end
	local way, far = flatTo(foe, foe.spot)
	if far < 1.5 or foe.age > foe.spotBy then
		foe.spot = nil
		foe.rest = foe.age + foe.rng:float(1, 3.5)
		return Vector3.zero
	end
	return Foes.steer(run, foe, way * 0.45, foe.spot)
end

function habits.wander(run, foe)
	return stroll(run, foe, 16)
end

function habits.doze(run, foe)
	if foe.age > (foe.sign or foe.rng:float(0, 2)) then
		foe.sign = foe.age + foe.rng:float(2.4, 3.6)
		word(run, foe, "z", "a9b8d8")
	end
	return Vector3.zero
end

function habits.still()
	return Vector3.zero
end
habits.hidden = habits.still

-- Round and round after the nearest of its own kind.
function habits.play(run, foe, mates)
	local friend, best = nil, math.huge
	for _, other in mates do
		if other ~= foe and other.alive and HABITS[other.kind] == "play" then
			local d = Foes.dist2(other.position, foe.position)
			if d < best then
				friend, best = other, d
			end
		end
	end
	if not friend then
		return stroll(run, foe, 12)
	end
	if foe.id < friend.id then
		-- It runs, the other chases.
		if not foe.home then
			foe.home = foe.position
		end
		local a = foe.age * 1.1 + foe.id
		local way, far = flatTo(foe, foe.home + Vector3.new(math.cos(a), 0, math.sin(a)) * 6)
		return if far > 0.6 then way * 0.8 else Vector3.zero
	end
	local way, far = flatTo(foe, friend.position)
	return if far > foe.radius + friend.radius + 1.5 then way * 0.85 else Vector3.zero
end

-- To the wall, and a shove at it, and another.
function habits.scrape(run, foe)
	if not foe.wall then
		local best, reach = nil, math.huge
		for i = 0, 3 do
			local d = Vector3.new(math.cos(i * math.pi / 2), 0, math.sin(i * math.pi / 2))
			local hit = run.Spells.wallHit(run, Foes.center(foe), Foes.center(foe) + d * 60, true)
			if hit and hit.Distance < reach then
				best, reach = d, hit.Distance
			end
		end
		foe.wall = best or Vector3.new(1, 0, 0)
		foe.wallAt = foe.position + foe.wall * math.max(0, reach - foe.radius - 0.8)
	end
	local _, far = flatTo(foe, foe.wallAt)
	if far > 2.5 and foe.age < 14 then
		return Foes.steer(run, foe, flatTo(foe, foe.wallAt) * 0.5, foe.wallAt)
	end
	foe.facing = foe.wall
	local beat = (foe.age + foe.id * 0.37) % 1.7
	if beat > 1.4 then
		foe.shoved = false
		return foe.wall * 0.9
	elseif beat < 0.25 then
		return -foe.wall * 0.7
	elseif not foe.shoved then
		foe.shoved = true
		sparks(run, Foes.center(foe) + foe.wall * foe.radius, "a08462", 4)
	end
	return Vector3.zero
end

-- From one lantern to the next: a Lampwright polishes them, a Snuffer
-- only looks. For now.
function habits.lamp(run, foe)
	local lanterns = foe.room.lanterns
	if #lanterns == 0 then
		return stroll(run, foe, 14)
	end
	if not foe.lamp or (foe.leave and foe.age > foe.leave) then
		foe.lamp = lanterns[foe.rng:int(1, #lanterns)]
		foe.leave = nil
	end
	local way, far = flatTo(foe, foe.lamp.position)
	if far > foe.radius + 2.6 then
		foe.leave = foe.leave or foe.age + 14
		return Foes.steer(run, foe, way * 0.55, foe.lamp.position)
	end
	foe.facing = way
	if not foe.busy then
		foe.busy = true
		foe.leave = foe.age + foe.rng:float(4, 7)
	end
	if foe.kind == "lampwright" and foe.age > (foe.sign or 0) then
		foe.sign = foe.age + 0.7
		sparks(run, foe.lamp.position + Vector3.new(0, 7.4, 0), "ffd9a0", 3)
	end
	if foe.leave - foe.age < 0.1 then
		foe.busy = false
	end
	return Vector3.zero
end

-- By the nearest burning lantern.
function habits.warm(run, foe)
	if not foe.fireside then
		local best = math.huge
		for _, lantern in foe.room.lanterns do
			local d = Foes.dist2(lantern.position, foe.position)
			if lantern.burning and d < best then
				foe.fireside, best = lantern.position, d
			end
		end
		foe.fireside = foe.fireside or foe.position
	end
	local way, far = flatTo(foe, foe.fireside)
	if far > foe.radius + 4 and foe.age < 20 then
		return Foes.steer(run, foe, way * 0.4, foe.fireside)
	end
	if way.Magnitude > 0 then
		foe.facing = way
	end
	return habits.doze(run, foe)
end

-- A guard: there and back.
function habits.pace(run, foe)
	if not foe.beat then
		local a = foe.rng:int(0, 3) * math.pi / 2
		foe.beat = Vector3.new(math.cos(a), 0, math.sin(a))
	end
	local ahead = foe.position + foe.beat * (foe.radius + 2.5)
	if not WorldBuilder.inside(run.world, foe.room, ahead, 1) or WorldBuilder.blocked(run.world, foe.room, ahead, foe.radius) then
		foe.beat = -foe.beat
	end
	return foe.beat * 0.5
end

function habits.write(run, foe)
	if foe.age > (foe.sign or 1) then
		foe.sign = foe.age + foe.rng:float(1.6, 2.6)
		sparks(run, foe.position + foe.facing * (foe.radius + 1) + Vector3.new(0, 0.4, 0), "6b6f88", 3)
	end
	return stroll(run, foe, 9) * 0.6
end

-- Feuds --------------------------------------------------------------------------

local function rivalOf(foe, foes)
	local best, bestDist = nil, math.huge
	for _, other in foes do
		if other.alive and other.camp and other.camp ~= foe.camp and other.room == foe.room and other.targetable then
			local d = Foes.dist2(other.position, foe.position)
			if d < bestDist then
				best, bestDist = other, d
			end
		end
	end
	return best
end

-- One step of a quarrel; nil once there is nobody to quarrel with.
local function quarrel(run, foe, foes, dt: number): Vector3?
	local rival = rivalOf(foe, foes)
	if not rival then
		foe.camp = nil
		return nil
	end
	foe.blow = (foe.blow or foe.rng:float(0.3, 1.2)) - dt
	local way, far = flatTo(foe, rival.position)
	if way.Magnitude > 0 then
		foe.facing = way
	end
	if far < foe.radius + rival.radius + 2.2 then
		if foe.blow <= 0 then
			foe.blow = foe.rng:float(0.8, 1.2)
			rival.hp = math.max(rival.hp - rival.maxHp * FEUD_BLOW, math.min(rival.hp, rival.maxHp * FEUD_FLOOR))
			rival.hurtAt = os.clock()
			if rival.healthGui then
				rival.healthGui.Enabled = true
				rival.healthFill.Size = UDim2.fromScale(math.clamp(rival.hp / rival.maxHp, 0, 1), 1)
			end
			sparks(run, Foes.center(rival), "ffe0b0", 5)
			return way * 0.9
		end
		return Vector3.zero
	end
	return Foes.steer(run, foe, way * 0.8, rival.position)
end

-- Two camps, by kind: the two kinds there are most of.
local function setFeud(room, foes)
	local count, kinds = {}, {}
	for _, foe in foes do
		if not foe.inert and foe.targetable and foe.spec.moves ~= false and not foe.posing and foe.elite ~= "twinned" and not foe.pool then
			if not count[foe.kind] then
				table.insert(kinds, foe.kind)
			end
			count[foe.kind] = (count[foe.kind] or 0) + 1
		end
	end
	if #kinds < 2 then
		return
	end
	table.sort(kinds, function(a, b)
		return if count[a] ~= count[b] then count[a] > count[b] else a < b
	end)
	room.feud = true
	for _, foe in foes do
		foe.camp = if not foe.targetable then nil elseif foe.kind == kinds[1] then 1 elseif foe.kind == kinds[2] then 2 else nil
	end
end

-- A foe in a fight that is still at another's throat. Returns its way, or
-- nil once it has turned to the climbers.
function Life.feuding(run, foe, dt: number): Vector3?
	if os.clock() > (foe.room.feudUntil or 0) then
		foe.camp = nil
		return nil
	end
	return quarrel(run, foe, run.foes, dt)
end

-- Rooms --------------------------------------------------------------------------

-- Whether a room can fill before the party walks in: not a boss's or a
-- champion's, and not one where somebody waits for one of them.
local function canFill(run, room): boolean
	if room.plan.type ~= "combat" or run.roomState[room.id] or run.calm[room.id] or run.raid or room.plan.foes then
		return false
	end
	local placed = run.placed
	if placed and (placed.champion and placed.champion.room == room.id or placed.grudges[room.id]) then
		return false
	end
	return room.plan.fight == nil or room.plan.fight == "hunt"
end

function Life.fill(run, room)
	local before = run.foes
	run.foes = {}
	run.quiet = true
	Foes.spawnEncounter(run, room)
	run.quiet = false
	local foes = run.foes
	run.foes = before
	run.calm[room.id] = foes
	local rng = Rng.derive("life", run.seed, run.floorNumber, room.id)
	if run.floorNumber >= 2 and #foes >= 4 and rng:chance(FEUD_CHANCE) then
		setFeud(room, foes)
	end
	for _, foe in foes do
		foe.unaware = not foe.inert
		foe.age = rng:float(0, 4)
		foe.model:SetAttribute("Calm", true)
	end
end

-- Fills the rooms next to wherever a climber stands, one at a time.
function Life.look(run)
	for _, climber in run.climbersList do
		local root = Party.root(climber)
		local here = root and run.world.rooms[WorldBuilder.roomAt(run.world, root.Position) or ""]
		if not here then
			continue
		end
		if canFill(run, here) then
			return Life.fill(run, here)
		end
		for _, id in here.doors do
			local portal = run.world.plan.portals[id]
			local next = run.world.rooms[if portal.a == here.id then portal.b else portal.a]
			if next and not portal.concealed and canFill(run, next) then
				return Life.fill(run, next)
			end
		end
	end
	return
end

-- The fight begins: what lives in the room joins it, most of it not yet
-- aware of anyone. False if nobody was home.
function Life.wake(run, room): boolean
	local foes = run.calm[room.id]
	if not foes then
		return false
	end
	run.calm[room.id] = nil
	local now = os.clock()
	room.progressAt = now
	if room.feud then
		room.feudUntil = now + FEUD_TIME
	end
	for _, foe in foes do
		if foe.alive then
			foe.noticeAt = now + foe.rng:float(0.7, 1.8)
			table.insert(run.foes, foe)
			foe.model:SetAttribute("Calm", nil)
		end
	end
	return true
end

-- It has seen you.
function Life.notice(run, foe)
	if not foe.unaware then
		return
	end
	foe.unaware = false
	foe.wayUntil = 0
	if HABITS[foe.kind] == "hidden" then
		return
	end
	foe.timer = math.max(foe.timer, foe.rng:float(0.5, 1.2))
	foe.graceUntil = math.max(foe.graceUntil, os.clock() + 0.4)
	word(run, foe, "!", "ffd27a")
end

-- A step of a foe in a fight that has not noticed anyone yet. True while
-- it goes on with its evening.
function Life.unaware(run, foe, dt: number): boolean
	local now = os.clock()
	local seen = now >= (foe.noticeAt or 0) and not (foe.camp and foe.room.feud)
	for _, climber in run.climbersList do
		local root = Party.root(climber)
		if root and not climber.downed and Foes.dist2(root.Position, foe.position) < NEAR + foe.radius then
			seen = true
		end
	end
	if seen or (foe.camp and now > (foe.room.feudUntil or 0)) then
		Life.notice(run, foe)
		return false
	end
	Life.idle(run, foe, run.foes, dt)
	return true
end

-- One step of an ordinary evening.
function Life.idle(run, foe, mates, dt: number)
	foe.age += dt
	local way = foe.camp and quarrel(run, foe, mates, dt)
	if not way then
		local habit = habits[HABITS[foe.kind] or "wander"]
		way = habit(run, foe, mates)
	end
	if way.Magnitude > 0.01 and foe.spec.moves ~= false then
		Foes.move(run, foe, way * foe.speed, dt)
		foe.facing = foe.facing:Lerp(way.Unit, math.min(1, dt * 6))
	end
	Foes.stand(run, foe, dt)
	Foes.place(foe)
end

-- Every room that waits.
function Life.step(run, dt: number)
	for _, foes in run.calm do
		for _, foe in foes do
			if foe.alive and not foe.inert then
				Life.idle(run, foe, foes, dt)
				if foe.healthGui and foe.healthGui.Enabled and os.clock() - foe.hurtAt > 3 then
					foe.healthGui.Enabled = false
				end
			end
		end
	end
end

-- A spell flying through a doorway: the first foe it meets starts the
-- fight, and takes it hard.
function Life.touched(run, climber, a: Vector3, b: Vector3)
	if run.activeRoom or run.startled or not climber or run.phase ~= "play" then
		return
	end
	for id, foes in run.calm do
		for _, foe in foes do
			if foe.alive and foe.targetable and not foe.inert then
				local t = run.Spells.touch(a, b, Foes.center(foe), foe.radius + 0.8, run.Spells.low(foe), run.Spells.top(foe))
				if t then
					run.startled = { room = id, climber = climber, foe = foe }
					return
				end
			end
		end
	end
end

function Life.clearFloor(run)
	for _, foes in run.calm or {} do
		for _, foe in foes do
			foe.alive = false
			for _, thing in foe.cleanup or {} do
				if typeof(thing) == "Instance" then
					thing:Destroy()
				end
			end
			if foe.model then
				foe.model:Destroy()
			end
		end
	end
	run.calm = {}
	run.startled = nil
end

return Life
