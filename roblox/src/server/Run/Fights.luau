--!nonstrict
-- Plays the fights with a twist (Shared/Fights): three waves, a lantern to
-- keep burning, a foe that runs, a room gone dark, and the bell that brings
-- a won fight back. The doors shut and open as they do for any fight; this
-- says when it is won.

local Lighting = game:GetService("Lighting")
local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Config = require(Shared.Config)
local FightKinds = require(Shared.Fights)
local Rng = require(Shared.Rng)

local Decor = require(script.Parent.Decor)
local Foes = require(script.Parent.Foes)
local Life = require(script.Parent.Life)
local Loot = require(script.Parent.Loot)
local Party = require(script.Parent.Party)
local WorldBuilder = require(script.Parent.WorldBuilder)

local Fights = {}

local S = Config.STUDS_PER_METRE
local runState = game:GetService("ReplicatedStorage"):WaitForChild("RunState") :: Folder

local HOLD = 40 -- seconds the lantern has to burn
local HOLD_LIMIT = 95 -- and when they give up, however it went
local SNUFF_REACH = 4.5
local TIRES = 40 -- seconds until the quarry slows down
local WAVE_WAIT = 24 -- the next wave comes by then, ready or not

local function task_(text: string?)
	if runState:GetAttribute("Task") ~= text then
		runState:SetAttribute("Task", text)
	end
end

local function say(run, kind: string)
	local fight = FightKinds.byId[kind]
	run.Director.announce(run, fight.name, fight.line, fight.color)
end

local function share(run, fn: (any) -> ())
	for _, climber in run.climbersList do
		fn(climber)
	end
end

-- Kinds ----------------------------------------------------------------------------

local kinds = {}

-- Three smaller waves, each from another side of the room.
local SIDES = { Vector3.new(1, 0, 0), Vector3.new(-1, 0, 0), Vector3.new(0, 0, 1), Vector3.new(0, 0, -1) }

local function wave(run, fight)
	fight.wave += 1
	fight.wavedAt = os.clock()
	local room = fight.room
	local side = fight.sides[fight.wave]
	local middle = room.middle
	Foes.spawnEncounter(run, room, {
		wave = fight.wave,
		count = math.max(2, math.floor(Foes.encounterCount(run, room) * 0.48 + 0.5)),
		spot = function(rng, taken)
			-- The outermost of a few tries on that side.
			local best, most = nil, -math.huge
			for _ = 1, 8 do
				local at = Foes.spot(run, room, rng, taken)
				local out = (at - middle):Dot(side)
				if out > most then
					best, most = at, out
				end
			end
			return best
		end,
	})
end

kinds.waves = {
	begin = function(run, fight)
		fight.wave = 0
		fight.sides = Rng.derive("sides", run.seed, run.floorNumber, fight.room.id):shuffle(table.clone(SIDES))
		wave(run, fight)
	end,
	step = function(run, fight)
		local left = Foes.aliveIn(run, fight.room)
		task_(`Wave {fight.wave} of 3  ·  {left} left`)
		if fight.wave < 3 and (left == 0 or (left <= 1 or os.clock() - fight.wavedAt > WAVE_WAIT) and os.clock() - fight.wavedAt > 3) then
			wave(run, fight)
			return false
		end
		return fight.wave == 3 and left == 0
	end,
	prize = function(run, fight)
		share(run, function(climber)
			Loot.drop(run, climber, "coin", fight.room.center, 9 + 2 * run.depth)
		end)
	end,
}

-- One lantern has to burn for forty seconds in all.
local function errands(foes)
	for i, foe in foes do
		if i % 2 == 1 and foe.contact and foe.targetable and not foe.inert and foe.spec.moves ~= false and foe.def.speed > 0 then
			foe.errand = true
		end
	end
end

kinds.lantern = {
	fits = function(run, room)
		return #room.lanterns > 0 and run.world.floor.hazard ~= "blind" -- none burns that long there
	end,
	begin = function(run, fight)
		local room = fight.room
		local best = math.huge
		for _, lantern in room.lanterns do
			local d = Foes.dist2(lantern.position, room.middle)
			if d < best then
				fight.lantern, best = lantern, d
			end
		end
		run.Director.relight(run, room, fight.lantern, nil)
		fight.held = 0
		fight.wave = 0
		fight.next = os.clock() + 7
		local ring = Instance.new("Part")
		ring.Name = "HoldRing"
		ring.Shape = Enum.PartType.Cylinder
		ring.Size = Vector3.new(0.12, SNUFF_REACH * 2, SNUFF_REACH * 2)
		ring.CFrame = CFrame.new(fight.lantern.position + Vector3.new(0, 0.12, 0)) * CFrame.Angles(0, 0, math.rad(90))
		ring.Anchored = true
		ring.CanCollide = false
		ring.CanQuery = false
		ring.CastShadow = false
		ring.Color = FightKinds.byId.lantern.color
		ring.Material = Enum.Material.Neon
		ring.Transparency = 0.55
		ring.Parent = run.world.interact
		fight.ring = ring
		errands(Foes.spawnEncounter(run, room, { wave = 0, count = math.max(3, math.floor(Foes.encounterCount(run, room) * 0.6 + 0.5)) }))
	end,
	step = function(run, fight, dt)
		local now = os.clock()
		if fight.lantern.burning then
			fight.held += dt
		end
		fight.ring.Transparency = if fight.lantern.burning then 0.55 else 0.85
		local left = math.max(0, math.ceil(HOLD - fight.held))
		task_(if fight.lantern.burning then `Hold the lantern  ·  {left}` else `It is out! Light it again  ·  {left}`)
		if fight.held >= HOLD then
			fight.won = true
			-- The light flares, and what is left of them cannot bear it.
			run.Spells.fx(
				run,
				{ t = "ring", p = fight.lantern.position + Vector3.new(0, 1, 0), r = 30, c = FightKinds.byId.lantern.color, s = "lantern" }
			)
			for _, foe in table.clone(run.foes) do
				if foe.alive and foe.room == fight.room and not foe.inert then
					Foes.banish(run, foe)
				end
			end
			return true
		end
		if now - fight.began > HOLD_LIMIT then
			return Foes.aliveIn(run, fight.room) == 0
		end
		local most = math.max(3, math.floor(Foes.encounterCount(run, fight.room) * 0.6 + 0.5))
		if now >= fight.next and Foes.aliveIn(run, fight.room) < most then
			fight.next = now + 5.5
			fight.wave += 1
			-- These bring nothing: holding on is the point, not farming.
			errands(Foes.spawnEncounter(run, fight.room, { wave = fight.wave, count = 2, chance = 0, summoned = true }))
		end
		return false
	end,
	prize = function(run, fight)
		if fight.won then
			share(run, function(climber)
				Loot.drop(run, climber, "heart", fight.lantern.position + Vector3.new(4, 0, 0), 2)
			end)
		end
	end,
	over = function(_run, fight)
		if fight.ring then
			fight.ring:Destroy()
		end
	end,
}

-- A foe on its way to put the lantern out. Its way, or nil when it has
-- better things to do.
function Fights.errand(run, foe): Vector3?
	local fight = run.fight
	if not fight or fight.kind ~= "lantern" or not fight.lantern.burning then
		return nil
	end
	local at = fight.lantern.position
	local d = Vector3.new(at.X - foe.position.X, 0, at.Z - foe.position.Z)
	if d.Magnitude > SNUFF_REACH + foe.radius * 0.5 then
		return Foes.steer(run, foe, d.Unit, at)
	end
	if foe.windup <= 0 then
		Foes.windup(run, foe, 1.4, SNUFF_REACH, Color3.fromHex("6a5a78"), function()
			if run.fight == fight and Foes.dist2(foe.position, at) < SNUFF_REACH + foe.radius + 1 then
				run.Director.snuff(run, fight.room, fight.lantern)
			end
		end)
	end
	return Vector3.zero
end

-- One foe runs with the prize; the rest are in the way, and scatter once
-- it is caught.
kinds.hunt = {
	begin = function(run, fight)
		local room = fight.room
		if not Life.wake(run, room) then
			Foes.spawnEncounter(run, room, { wave = 0, count = math.max(2, Foes.encounterCount(run, room) - 1) })
		end
		local quarry = Foes.spawn(run, "mote", room, Foes.spot(run, room, run.rng, {}), {})
		quarry.quarry = true
		quarry.contact = false
		quarry.maxHp = quarry.maxHp * 3.2
		quarry.hp = quarry.maxHp
		quarry.speed = Config.WALK_SPEED * 0.8
		quarry.tint = Color3.fromHex("ffd36b")
		quarry.model:SetAttribute("Quarry", true)
		Foes.addPiece(
			quarry,
			"Sack",
			Vector3.new(1.3, 1.5, 1.3),
			Color3.fromHex("8a6a42"),
			Enum.Material.Fabric,
			0,
			CFrame.new(0, quarry.height * 0.3, quarry.radius * 0.9)
		)
		fight.quarry = quarry
	end,
	step = function(_run, fight)
		task_("Catch the runner")
		return not fight.quarry.alive
	end,
	prize = function(run, fight)
		for _, foe in table.clone(run.foes) do
			if foe.alive and foe.room == fight.room and not foe.inert then
				Foes.banish(run, foe)
			end
		end
		local at = Loot.lie(run, fight.quarry.position)
		share(run, function(climber)
			Loot.place(run, climber, if run.rng:chance(0.5) then "key" else "bomb", at, 1)
			Loot.drop(run, climber, "coin", at, 3)
		end)
	end,
}

-- The runner looks for wherever nobody is.
function Fights.flee(run, foe): Vector3
	local now = os.clock()
	if not foe.away or now > (foe.awayUntil or 0) or Foes.dist2(foe.away, foe.position) < 3 then
		foe.awayUntil = now + 1.2
		local best, most = foe.position, -math.huge
		for _ = 1, 8 do
			local at = WorldBuilder.randomPoint(run.world, foe.room, foe.rng, foe.radius + 2)
			local near = math.huge
			for _, climber in run.climbersList do
				local root = Party.root(climber)
				if root and not climber.downed then
					near = math.min(near, Foes.dist2(root.Position, at))
				end
			end
			-- Far from everyone, and not through them.
			local score = near - 0.35 * Foes.dist2(at, foe.position)
			if score > most then
				best, most = at, score
			end
		end
		foe.away = best
	end
	local d = Vector3.new(foe.away.X - foe.position.X, 0, foe.away.Z - foe.position.Z)
	local tired = run.fight and now - run.fight.began > TIRES
	return if d.Magnitude < 1 then Vector3.zero else Foes.steer(run, foe, d.Unit * (if tired then 0.45 else 1), foe.away)
end

-- Every light out. What hunts you is seen only near a lantern, or near you.
local SEEN = 3.4 * S
local SHOWS = { drip = true, lurker = true, mourner = true } -- these hide in their own ways

local function dark(run, fight, on: boolean)
	local room = fight.room
	fight.lamps = fight.lamps or {}
	if on then
		for _, thing in run.world.geometry:GetDescendants() do
			if thing:IsA("PointLight") and thing.Enabled then
				local holder = thing.Parent
				local at = holder:IsA("BasePart") and holder.Name ~= "LanternFlame" and holder.CFrame.Position
				if at and room.cells[WorldBuilder.keyAt(run.world, at)] then
					thing.Enabled = false
					table.insert(fight.lamps, thing)
				end
			end
		end
		Lighting.Ambient = run.world.floor.look.ambient:Lerp(Color3.new(0, 0, 0), 0.72)
		Lighting.OutdoorAmbient = Color3.new(0, 0, 0)
	else
		for _, light in fight.lamps do
			light.Enabled = true
		end
		fight.lamps = {}
		Decor.applyLighting(run.world.floor.look)
	end
end

kinds.blackout = {
	fits = function(run, room)
		return #room.lanterns >= 3 and run.world.floor.hazard ~= "blind" -- it is dark as it is
	end,
	begin = function(run, fight)
		local room = fight.room
		for _, lantern in room.lanterns do
			run.Director.snuff(run, room, lantern)
		end
		dark(run, fight, true)
		for _, foe in
			Foes.spawnEncounter(run, room, { wave = 0, count = math.max(3, math.floor(Foes.encounterCount(run, room) * 0.85 + 0.5)) }) or {}
		do
			foe.shrouded = not SHOWS[foe.kind]
		end
	end,
	step = function(run, fight)
		local lit = 0
		for _, lantern in fight.room.lanterns do
			lit += if lantern.burning then 1 else 0
		end
		task_(`Lanterns lit {lit} of {#fight.room.lanterns}  ·  {Foes.aliveIn(run, fight.room)} in the dark`)
		for _, foe in run.foes do
			if foe.alive and foe.shrouded then
				local near = false
				for _, climber in run.climbersList do
					local root = Party.root(climber)
					near = near or (root ~= nil and Foes.dist2(root.Position, foe.position) < SEEN + foe.radius)
				end
				local seen = near or foe.burnUntil > os.clock() or Foes.litAt(run, foe.room, foe.position, false)
				Foes.setFade(foe, if seen then 0 else 0.93)
			end
		end
		return Foes.aliveIn(run, fight.room) == 0
	end,
	prize = function(run, fight)
		share(run, function(climber)
			climber.sparks = Party.mostSparks(climber)
			Party.publish(climber)
			Loot.drop(run, climber, "coin", fight.room.center, 7 + run.depth)
		end)
	end,
	over = function(run, fight)
		dark(run, fight, false)
		for _, lantern in fight.room.lanterns do
			if not lantern.burning then
				run.Director.relight(run, fight.room, lantern, nil)
			end
		end
	end,
}

-- The bell: the usual fight again, more of them and more elites among them.
kinds.bell = {
	begin = function(run, fight)
		Foes.spawnEncounter(run, fight.room, {
			wave = 13,
			count = math.floor(Foes.encounterCount(run, fight.room) * 1.15 + 0.5),
			chance = math.min(0.75, Foes.eliteChance(run) + 0.35),
		})
	end,
	step = function(run, fight)
		return Foes.aliveIn(run, fight.room) == 0
	end,
	prize = function(run, fight)
		Loot.reliquary(run, fight.room.center, 3, 1.5, `bell:{run.floorNumber}`)
	end,
}

-- The fight ------------------------------------------------------------------------------

-- Begins a room's own kind of fight. False when it has none, or it does
-- not fit after all: then the usual one begins.
function Fights.begin(run, room, kind: string?): boolean
	local def = kind and kinds[kind]
	if not def or (def.fits and not def.fits(run, room)) then
		return false
	end
	local fight = { kind = kind, room = room, began = os.clock() }
	run.fight = fight
	def.begin(run, fight)
	task.delay(0.3, function()
		if run.fight == fight then
			say(run, kind :: string)
		end
	end)
	return true
end

-- Whether the fight still goes on; nil when it is of the usual kind.
function Fights.goesOn(run, dt: number): boolean?
	local fight = run.fight
	if not fight then
		return nil
	end
	return not kinds[fight.kind].step(run, fight, dt)
end

local function finish(run)
	local fight = run.fight
	run.fight = nil
	task_(nil)
	if fight and kinds[fight.kind].over then
		kinds[fight.kind].over(run, fight)
	end
	return fight
end

-- Won: its prize.
function Fights.won(run)
	local fight = finish(run)
	if not fight then
		return
	end
	kinds[fight.kind].prize(run, fight)
	local def = FightKinds.byId[fight.kind]
	if fight.kind ~= "lantern" or fight.won then
		run.Director.announce(run, "Won", def.prize, def.color)
	end
	for _, climber in run.climbersList do
		climber.summary.twists = (climber.summary.twists or 0) + 1
	end
end

function Fights.clearFloor(run)
	finish(run)
	run.bells = {}
end

-- The bell itself --------------------------------------------------------------------------

local function part(parent: Instance, size: Vector3, at: CFrame, color: string, material: Enum.Material, shape: Enum.PartType?): Part
	local p = Decor.bit(parent, "BellPart", size, at, Color3.fromHex(color), material)
	if shape then
		p.Shape = shape
	end
	return p
end

function Fights.hang(run, room)
	local at = WorldBuilder.clearNear(run.world, room, room.center + Vector3.new(-10, 0, 8), 3)
	local folder = Instance.new("Model")
	folder.Name = "CursedBell"
	for _, x in { -2.6, 2.6 } do
		part(folder, Vector3.new(0.6, 8, 0.6), CFrame.new(at + Vector3.new(x, 4, 0)), "4a3624", Enum.Material.Wood)
	end
	part(folder, Vector3.new(6.4, 0.7, 0.8), CFrame.new(at + Vector3.new(0, 8, 0)), "4a3624", Enum.Material.Wood)
	local up = CFrame.Angles(0, 0, math.rad(90))
	part(
		folder,
		Vector3.new(2.2, 2.3, 2.3),
		CFrame.new(at + Vector3.new(0, 6.2, 0)) * up,
		"5a4a78",
		Enum.Material.Metal,
		Enum.PartType.Cylinder
	)
	local lip = part(
		folder,
		Vector3.new(0.5, 3, 3),
		CFrame.new(at + Vector3.new(0, 5.1, 0)) * up,
		"7a64a8",
		Enum.Material.Metal,
		Enum.PartType.Cylinder
	)
	local clapper =
		part(folder, Vector3.one * 0.9, CFrame.new(at + Vector3.new(0, 4.7, 0)), "c9a4ff", Enum.Material.Neon, Enum.PartType.Ball)
	folder.PrimaryPart = lip
	folder.Parent = run.world.interact
	local light = Instance.new("PointLight")
	light.Color = FightKinds.bell.color
	light.Range = 14
	light.Brightness = 1.2
	light.Parent = clapper
	local reach = Instance.new("Attachment")
	reach.Name = "PromptPoint"
	reach.Parent = lip
	reach.WorldPosition = at + Vector3.new(0, 3, 0)
	local prompt = Instance.new("ProximityPrompt")
	prompt.ActionText = "Ring it"
	prompt.ObjectText = "A harder fight, for a relic"
	prompt.HoldDuration = 0.8
	prompt.MaxActivationDistance = 10
	prompt.RequiresLineOfSight = false
	prompt.Enabled = false
	prompt.Parent = reach
	run.bells[room.id] = { prompt = prompt, model = folder, at = at }
	prompt.Triggered:Connect(function(player)
		local climber = run.climbers[player]
		if not climber or climber.downed or run.activeRoom or run.phase ~= "play" or not prompt.Enabled then
			return
		end
		prompt.Enabled = false
		run.Spells.fx(run, { t = "ring", p = at + Vector3.new(0, 4, 0), r = 24, c = FightKinds.bell.color, s = "reaction" })
		run.Director.fight(run, room, climber, "bell")
	end)
end

-- A won room's bell can be rung, once.
function Fights.roomCleared(run, room, kind: string?)
	local bell = run.bells[room.id]
	if not bell then
		return
	end
	if kind == "bell" then
		run.bells[room.id] = nil
		bell.model:Destroy()
	else
		bell.prompt.Enabled = true
		run.Director.announce(
			run,
			FightKinds.bell.name,
			"Ring it to fight again, harder, for a relic. Or leave it be.",
			FightKinds.bell.color
		)
	end
end

return Fights
