--!nonstrict
-- Foes on the server: bodies, movement, statuses, elites, damage, death and
-- encounters, ported from scripts/enemy.gd and scripts/foes/foes.gd. What
-- each kind does lives in Kinds/ (Classic, Theme, Bosses); this module gives
-- them the shared tools: targets, wind-ups, lobs, ground waves and lines.
--
-- Every foe is gelatin: a translucent body you can see the room through, a
-- glowing core and eyes hanging inside it.

local Debris = game:GetService("Debris")
local TweenService = game:GetService("TweenService")

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Climbs = require(Shared.Climbs)
local Config = require(Shared.Config)
local FoeKinds = require(Shared.Foes)
local FoeLooks = require(Shared.FoeLooks)
local Raids = require(Shared.Raids)
local Rng = require(Shared.Rng)
local Stats = require(Shared.Stats)
local Waking = require(Shared.Waking)
local Ways = require(Shared.Ways)

local Party = require(script.Parent.Party)
local Spells = require(script.Parent.Spells)
local Traits = require(script.Parent.Traits)
local WorldBuilder = require(script.Parent.WorldBuilder)

local Foes = {}

local S = Config.STUDS_PER_METRE
Foes.S = S
local SIZE = 1.25 -- foes read a little larger than in Godot's first person
local runState = game:GetService("ReplicatedStorage"):WaitForChild("RunState") :: Folder

local KINDS = {}
Foes.KINDS = KINDS

local function flat(v: Vector3): Vector3
	local f = Vector3.new(v.X, 0, v.Z)
	return if f.Magnitude > 1e-4 then f.Unit else Vector3.zero
end
Foes.flat = flat

local function dist2(a: Vector3, b: Vector3): number
	return Vector3.new(a.X - b.X, 0, a.Z - b.Z).Magnitude
end
Foes.dist2 = dist2

-- Bodies ---------------------------------------------------------------------

local function newPart(parent: Instance, name: string, size: Vector3, color: Color3, material: Enum.Material, transparency: number): Part
	local p = Instance.new("Part")
	p.Name = name
	p.Size = size
	p.Color = color
	p.Material = material
	p.Transparency = transparency
	p.Anchored = true
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.CastShadow = false
	p.Parent = parent
	return p
end
Foes.newPart = newPart

function Foes.center(foe): Vector3
	return foe.position + Vector3.new(0, foe.lift + foe.height / 2, 0)
end

-- Adds a piece to a foe's body that moves with it.
function Foes.addPiece(foe, name: string, size: Vector3, color: Color3, material: Enum.Material, transparency: number, offset: CFrame, opts)
	local p = newPart(foe.model, name, size, color, material, transparency)
	if opts and opts.shape then
		p.Shape = opts.shape
	end
	local entry = { part = p, offset = offset, base = transparency, spin = opts and opts.spin, wing = opts and opts.wing }
	table.insert(foe.parts, entry)
	return p, entry
end

local function buildBody(foe, def)
	local model = Instance.new("Model")
	model.Name = foe.kind
	foe.model = model
	foe.parts = {}
	local r = foe.radius
	local h = foe.height
	local shell: Part
	if def.shape == "block" then
		shell = newPart(model, "Body", Vector3.new(r * 1.9, h, r * 1.9), def.color, Enum.Material.Glass, 0.35)
	elseif def.shape == "tall" then
		shell = newPart(model, "Body", Vector3.new(r * 1.7, h, r * 1.7), def.color, Enum.Material.Glass, 0.35)
		shell.Shape = Enum.PartType.Cylinder
		shell.Size = Vector3.new(h, r * 1.8, r * 1.8)
	elseif def.shape == "flat" then
		-- Wider than it is tall: a Ball would only be as wide as its height.
		shell = newPart(model, "Body", Vector3.new(r * 2.2, h, r * 2.2), def.color, Enum.Material.Glass, 0.35)
		local dome = Instance.new("SpecialMesh")
		dome.MeshType = Enum.MeshType.Sphere
		dome.Parent = shell
	else
		shell = newPart(model, "Body", Vector3.one * r * 2, def.color, Enum.Material.Glass, 0.35)
		shell.Shape = Enum.PartType.Ball
	end
	if def.inert then
		shell.Material = Enum.Material.SmoothPlastic
		shell.Transparency = 0
	end
	shell.Reflectance = 0.08
	shell.CanQuery = true -- so the crosshair can find it
	model.PrimaryPart = shell
	local shellOffset = if def.shape == "tall" then CFrame.Angles(0, 0, math.rad(90)) else CFrame.identity
	table.insert(foe.parts, { part = shell, offset = shellOffset, base = shell.Transparency, body = true })
	if not def.inert then
		local core = newPart(model, "Core", Vector3.one * r * 0.9, def.color:Lerp(Color3.new(1, 1, 1), 0.35), Enum.Material.Neon, 0.25)
		core.Shape = Enum.PartType.Ball
		table.insert(foe.parts, { part = core, offset = CFrame.new(0, -h * 0.05, 0), base = 0.25 })
		for _, side in { -1, 1 } do
			local eye = newPart(model, "Eye", Vector3.one * r * 0.32, Color3.fromHex("161212"), Enum.Material.SmoothPlastic, 0)
			eye.Shape = Enum.PartType.Ball
			table.insert(foe.parts, { part = eye, offset = CFrame.new(side * r * 0.35, h * 0.12, -r * 0.62), base = 0 })
		end
	end
	local spec = KINDS[foe.kind]
	if spec and spec.body then
		spec.body(foe)
	end
	local attach = Instance.new("Attachment")
	attach.Name = "Center"
	attach.Parent = shell
	-- A small health bar shows for a few seconds after a hit.
	local gui = Instance.new("BillboardGui")
	gui.Name = "Health"
	gui.Size = UDim2.fromScale(math.max(3, r * 2), 0.35)
	gui.StudsOffset = Vector3.new(0, h / 2 + 1.2, 0)
	gui.AlwaysOnTop = true
	gui.Enabled = false
	gui.LightInfluence = 0
	gui.Adornee = shell
	local back = Instance.new("Frame")
	back.Size = UDim2.fromScale(1, 1)
	back.BackgroundColor3 = Color3.fromHex("1a1412")
	back.BorderSizePixel = 0
	back.Parent = gui
	local fill = Instance.new("Frame")
	fill.Name = "Fill"
	fill.Size = UDim2.fromScale(1, 1)
	fill.BackgroundColor3 = Color3.fromHex("e86a52")
	fill.BorderSizePixel = 0
	fill.Parent = back
	gui.Parent = shell
	foe.body = shell
	foe.healthFill = fill
	foe.healthGui = gui
end

local function place(foe)
	local face = if foe.facing.Magnitude > 0.01 then foe.facing else Vector3.new(0, 0, -1)
	local bob = if foe.def.inert then 0 else math.sin(foe.age * (if foe.boss then 4 else 7) + foe.id) * 0.15
	local wobble = 1 + math.sin(foe.age * 9 + foe.id) * 0.04
	-- Its own way of moving, about its feet (Shared/FoeLooks).
	local since = foe.age - foe.placedAge
	if since > 0 then
		local gone = dist2(foe.position, foe.placedAt) / since / math.max(1, foe.speed)
		foe.pace += (math.min(1.3, gone) - foe.pace) * math.min(1, since * 8)
		foe.placedAge, foe.placedAt = foe.age, foe.position
	end
	local up, lean = FoeLooks.posture(foe.kind, foe.age + foe.id, foe.pace, foe.radius, foe.windup > 0)
	lean = foe.tipped or lean -- fallen over, or bowing
	local at = foe.position + Vector3.new(0, foe.lift + foe.height / 2 + (up or bob), 0)
	local base = CFrame.lookAt(at, at + Vector3.new(face.X, 0, face.Z))
	if lean then
		local feet = CFrame.new(0, foe.height / 2, 0)
		base = base * feet:Inverse() * lean * feet
	end
	for _, entry in foe.parts do
		local cf = base * entry.offset
		if entry.wing then
			cf *= CFrame.Angles(0, 0, math.sin(foe.age * 30) * 0.55 * entry.wing)
		end
		if entry.spin then
			cf *= CFrame.Angles(0, foe.age * entry.spin, 0)
		end
		if entry.world then
			cf = entry.world
		end
		entry.part.CFrame = cf
	end
	if foe.body and foe.baseSize then
		local squash = if foe.windup > 0 then Vector3.new(1.12, 0.88 * wobble, 1.12) else Vector3.new(1, wobble, 1)
		if foe.def.shape == "tall" then
			squash = Vector3.new(squash.Y, squash.X, squash.Z)
		end
		foe.body.Size = foe.baseSize * squash * foe.scale
	end
end
Foes.place = place

-- 0 is fully seen, 1 is gone. Ghosts and things under water fade.
function Foes.setFade(foe, fade: number)
	if foe.fade == fade then
		return
	end
	foe.fade = fade
	for _, entry in foe.parts do
		entry.part.Transparency = entry.base + (1 - entry.base) * fade
	end
	if foe.body then
		foe.body.CanQuery = fade < 0.95
	end
end

-- Numbers ----------------------------------------------------------------

local function healthFor(run, def, kind: string): number
	local depth = run.depth
	local party = math.max(1, #run.climbersList)
	local partyScale = 1 + Config.PARTY_FOE_HEALTH * (party - 1)
	local relics = 0
	for _, climber in run.climbersList do
		relics += #climber.relics
	end
	local power = 1 + 0.5 * math.min(1, relics / party / 8)
	local tough = FoeKinds.TOUGHNESS[math.clamp(depth, 1, #FoeKinds.TOUGHNESS)]
	local heat = run.heatHealth or 1
	if def.boss then
		-- A raid's bosses are made for a party: twice the hands, twice the work.
		if run.raid then
			partyScale = Config.RAID_BOSS_HEALTH * Raids.hands(party, kind == "dawn" or kind == "dusk")
		end
		return def.health * (1 + 0.16 * (depth - 1)) * partyScale * power * tough * heat * (run.heatBoss or 1)
	end
	local swarm = if run.world.plan.twist == "swarming" then 0.8 else 1
	if def.inert and kind ~= "shackle_post" then
		return def.health
	end
	if run.raid then
		partyScale *= Config.RAID_FOE_HEALTH
	end
	return def.health * (1 + Config.FOE_FLOOR_HEALTH * (depth - 1)) * partyScale * power * tough * swarm * heat
end

-- How fast its clock runs: a Lampwright's light, a restless floor, depth.
function Foes.tempo(run, foe): number
	local t = 1.0 + 0.03 * (run.depth - 1)
	if foe.auraHaste > os.clock() then
		t *= 1.35
	end
	if run.world.plan.twist == "restless" then
		t *= 1.15
	end
	return t * (run.heatTempo or 1)
end

-- Spawning ---------------------------------------------------------------

-- Tells the clients how large it is: they dress it (Client/FoeBodies).
function Foes.sized(foe)
	foe.model:SetAttribute("R", foe.radius)
	foe.model:SetAttribute("H", foe.height)
end

function Foes.spawn(run, kind: string, room, position: Vector3, opts)
	local def = FoeKinds[kind]
	assert(def, `unknown foe {kind}`)
	run.nextFoeId += 1
	local radius = def.radius * S * SIZE
	local height = if def.height then def.height * S else radius * 2
	if def.shape == "flat" and not def.height then
		height = radius * 1.2
	end
	local hp = healthFor(run, def, kind)
	local restless = run.world.plan.twist == "restless"
	local foe = {
		id = run.nextFoeId,
		kind = kind,
		def = def,
		spec = KINDS[kind] or {},
		room = room,
		position = WorldBuilder.onFloor(run.world, position),
		below = if room then room.rise or 0 else 0, -- how much lower than the highest floor it may stand
		lift = if def.flying then 6 else 0,
		facing = Vector3.new(0, 0, -1),
		radius = radius,
		height = height,
		scale = 1,
		hp = hp,
		maxHp = hp,
		speed = def.speed * S * (1 + Config.FOE_FLOOR_SPEED * (run.depth - 1)) * (if restless then 1.15 else 1),
		alive = true,
		targetable = true,
		contact = def.contact,
		boss = def.boss == true,
		inert = def.inert == true,
		mark = def.mark == true,
		age = 0,
		pace = 0, -- how fast it has been going, of its own speed
		placedAge = 0,
		placedAt = position,
		timer = run.rng:float(0.6, 1.6),
		windup = 0,
		chargeTime = 0,
		chargeSpeed = 6 * S,
		chargeDir = Vector3.zero,
		knock = Vector3.zero,
		marks = {},
		markOwners = {},
		reactionWait = 0,
		burnUntil = 0,
		burnPower = 0,
		poisonUntil = 0,
		poisonPower = 0,
		chillUntil = 0,
		chillPower = 0,
		brittleUntil = 0,
		flareUntil = 0,
		frozenUntil = 0,
		heldUntil = 0,
		auraHaste = 0,
		dotTick = 0.4,
		dotOwner = nil,
		hurtAt = -100,
		lastHitBy = nil,
		state = "idle",
		exposed = false,
		exposedCheck = 0,
		sightCheck = 0,
		hasSight = true,
		fade = 0,
		elite = "",
		summoned = opts and opts.summoned or false,
		dashedBy = {},
		learned = opts and opts.learned or false, -- a boss that remembers being beaten
		bar = if opts and opts.second then "Boss2" else "Boss", -- which health bar is its
		rng = Rng.derive("foe", run.seed, run.floorNumber, run.nextFoeId),
	}
	buildBody(foe, def)
	foe.baseSize = foe.body.Size
	-- For the client's foe markers.
	foe.model:SetAttribute("Foe", true)
	foe.model:SetAttribute("Inert", foe.inert)
	Foes.sized(foe)
	foe.model.Parent = run.world.foes
	table.insert(run.foes, foe)
	if foe.spec.setup then
		foe.spec.setup(run, foe, opts)
	end
	if foe.boss then
		runState:SetAttribute(`{foe.bar}Name`, foe.spec.title or run.world.floor.boss.name)
		runState:SetAttribute(`{foe.bar}HP`, foe.hp)
		runState:SetAttribute(`{foe.bar}MaxHP`, foe.maxHp)
		run.boss = foe
	end
	-- A foe that has just appeared cannot hurt by touch for a moment.
	foe.graceUntil = os.clock() + Config.FOE_SPAWN_GRACE
	if room and not foe.inert then
		room.progressAt = math.max(room.progressAt or 0, os.clock())
	end
	if not foe.inert and not run.quiet then
		Spells.fx(run, { t = "burst", p = Foes.center(foe), c = def.color, n = 8 })
	end
	place(foe)
	return foe
end

-- Elites ----------------------------------------------------------------

function Foes.makeElite(run, foe, twist: string, partner)
	local trait = Traits.list[twist]
	if trait and trait.begin and trait.begin(run, foe) == false then
		twist = "volatile" -- nothing here to chain it to
	end
	foe.elite = twist
	local tint = FoeKinds.ELITE_COLOR[twist]
	local ring = Foes.addPiece(
		foe,
		"EliteRing",
		Vector3.new(0.3, foe.radius * 2.6, foe.radius * 2.6),
		tint,
		Enum.Material.Neon,
		0.3,
		CFrame.new(0, -foe.height / 2 + 0.2, 0) * CFrame.Angles(0, 0, math.rad(90)),
		{ shape = Enum.PartType.Cylinder }
	)
	ring.Name = "EliteRing"
	if foe.healthFill then
		foe.healthFill.BackgroundColor3 = tint
	end
	if twist == "warded" then
		foe.wardUp = true
		foe.ward = Foes.addPiece(
			foe,
			"Ward",
			Vector3.one * (foe.radius * 2 + 3),
			Color3.fromHex("a3e6d8"),
			Enum.Material.ForceField,
			0.2,
			CFrame.identity,
			{ shape = Enum.PartType.Ball }
		)
	elseif twist == "twinned" and partner then
		partner.elite = "twinned"
		local pool = { hp = foe.hp + partner.hp }
		foe.twin, partner.twin = partner, foe
		foe.pool, partner.pool = pool, pool
		foe.maxHp, partner.maxHp = pool.hp, pool.hp
		foe.hp, partner.hp = pool.hp, pool.hp
		Foes.addPiece(
			partner,
			"EliteRing",
			Vector3.new(0.3, partner.radius * 2.6, partner.radius * 2.6),
			tint,
			Enum.Material.Neon,
			0.3,
			CFrame.new(0, -partner.height / 2 + 0.2, 0) * CFrame.Angles(0, 0, math.rad(90)),
			{ shape = Enum.PartType.Cylinder }
		)
		local a0 = Instance.new("Attachment")
		a0.Parent = foe.body
		local a1 = Instance.new("Attachment")
		a1.Parent = partner.body
		local thread = Instance.new("Beam")
		thread.Attachment0 = a0
		thread.Attachment1 = a1
		thread.Color = ColorSequence.new(tint)
		thread.Width0 = 0.25
		thread.Width1 = 0.25
		thread.LightEmission = 1
		thread.FaceCamera = true
		thread.Parent = foe.body
	elseif twist == "gilded" then
		foe.gildedDrops = 0
		foe.body.Color = foe.def.color:Lerp(tint, 0.5)
	end
end

local function popWard(run, foe)
	foe.wardUp = false
	if foe.ward then
		foe.ward:Destroy()
		for i, entry in foe.parts do
			if entry.part == foe.ward then
				table.remove(foe.parts, i)
				break
			end
		end
		foe.ward = nil
	end
	Spells.fx(run, { t = "ring", p = Foes.center(foe), r = foe.radius + 4, c = Color3.fromHex("a3dacf") })
	table.insert(run.hitQueue, { p = Foes.center(foe) + Vector3.new(0, 3, 0), r = "Ward broken", c = Color3.fromHex("a3dacf") })
end

-- Targets --------------------------------------------------------------------

-- The nearest standing climber, preferring those in the foe's room.
function Foes.target(run, foe)
	local best, bestDist = nil, math.huge
	for _, climber in run.climbersList do
		-- The Pocket Dark, and a Shadow Cloak.
		local hidden = ((climber.hiddenUntil or 0) > os.clock() or climber.cloaked) and not foe.boss
		if not climber.downed and not climber.spectating and not hidden then
			local root = Party.root(climber)
			if root then
				local d = dist2(root.Position, foe.position)
				if not WorldBuilder.inside(run.world, foe.room, root.Position, 0) then
					d += 200
				end
				if d < bestDist then
					best, bestDist = climber, d
				end
			end
		end
	end
	return best
end

function Foes.groundOf(run, p: Vector3): Vector3
	return WorldBuilder.onFloor(run.world, p)
end

function Foes.targetPosition(run, foe): Vector3?
	local lured = run.Gifts and run.Gifts.lure(run, foe)
	if lured then
		return lured
	end
	local climber = foe.focus or Foes.target(run, foe)
	if not climber then
		return nil
	end
	local root = Party.root(climber)
	return if root then Foes.groundOf(run, root.Position) else nil
end

function Foes.latestNoise(run, maxAge: number): Vector3?
	local noise = run.noise
	if noise and os.clock() - noise.at < maxAge then
		return Foes.groundOf(run, noise.position)
	end
	return nil
end

-- Whether a foe can see a point (checked a few times a second).
function Foes.sight(run, foe, to: Vector3, dt: number): boolean
	foe.sightCheck -= dt
	if foe.sightCheck <= 0 then
		foe.sightCheck = 0.3
		foe.hasSight = Spells.wallHit(run, Foes.center(foe), to + Vector3.new(0, 3, 0), true) == nil
	end
	return foe.hasSight
end

-- Keeps a distance band from the target: closer than `near` backs off,
-- farther than `far` comes in (metres).
function Foes.keepAway(c, far: number, near: number, back: number?): Vector3
	if c.dist > far * S then
		return c.dir
	elseif c.dist < near * S then
		return -c.dir * (back or 0.6)
	end
	return Vector3.zero
end

-- Whether light reaches a point: a burning lantern's pool, a Lampwright's
-- lamp, or the glow a climber carries.
function Foes.litAt(run, room, p: Vector3, withPlayers: boolean?): boolean
	for _, lantern in room.lanterns do
		if lantern.burning and dist2(lantern.position, p) < Config.LANTERN_REACH then
			return true
		end
	end
	for _, other in run.foes do
		if other.alive and other.lightReach and other.room == room and dist2(other.position, p) < other.lightReach then
			return true
		end
	end
	if withPlayers then
		for _, climber in run.climbersList do
			local root = Party.root(climber)
			if root and not climber.downed and dist2(root.Position, p) < Party.lightRadius(climber) then
				return true
			end
		end
	end
	return false
end

-- Attacks --------------------------------------------------------------------

function Foes.windup(run, foe, length: number, radius: number, color: Color3, done)
	foe.windup = length
	foe.onWindup = done
	Spells.fx(run, { t = "warn", p = foe.position, r = radius, d = length, c = color })
end

-- A climber is low enough to be caught by something on the floor.
function Foes.onGround(run, root: BasePart, tolerance: number?): boolean
	return root.Position.Y - WorldBuilder.groundAt(run.world, root.Position) < (tolerance or 4.8)
end

function Foes.hurtNear(run, at: Vector3, radius: number, source: string, ground: boolean?)
	for _, climber in run.climbersList do
		local root = Party.root(climber)
		if root and not climber.downed and not climber.spectating then
			if dist2(root.Position, at) < radius and math.abs(root.Position.Y - at.Y) < 9 then
				if not ground or Foes.onGround(run, root) then
					run.Director.hurtClimber(run, climber, 1, source)
				end
			end
		end
	end
end

-- Climbers standing within `width` of the segment a-b.
function Foes.hurtLine(run, a: Vector3, b: Vector3, width: number, source: string, ground: boolean?): boolean
	local any = false
	for _, climber in run.climbersList do
		local root = Party.root(climber)
		if root and not climber.downed and not climber.spectating and (not ground or Foes.onGround(run, root)) then
			local p = Foes.groundOf(run, root.Position)
			local ab = b - a
			local t = math.clamp((p - a):Dot(ab) / math.max(ab:Dot(ab), 1e-4), 0, 1)
			if dist2(a + ab * t, p) < width then
				run.Director.hurtClimber(run, climber, 1, source)
				any = true
			end
		end
	end
	return any
end

-- Something thrown to land where a climber stood: a warning ring now, the
-- landing after `flight` seconds.
function Foes.lob(run, foe, at: Vector3, flight: number, radius: number, color: Color3, onLand)
	Spells.fx(run, { t = "warn", p = at, r = radius, d = flight, c = color })
	table.insert(run.lobs, { foe = foe, at = at, time = flight, land = onLand })
end

-- A ring spreading along the floor; jump it, dash it or slip through a gap.
-- `gaps` is a set of segment indices left open, out of `segments`.
function Foes.wave(run, foe, at: Vector3, speed: number, reach: number, source: string, color: Color3, gaps, segments: number?)
	local wave = {
		foe = foe,
		at = Foes.groundOf(run, at),
		radius = 0.6 * S,
		speed = speed,
		reach = reach,
		source = source,
		gaps = gaps,
		segments = segments or 28,
		hit = {},
	}
	table.insert(run.waves, wave)
	Spells.fx(run, {
		t = "wave",
		p = wave.at,
		s = speed,
		r = reach,
		c = color,
		g = gaps and table.concat(
			(function()
				local list = {}
				for i in gaps do
					table.insert(list, tostring(i))
				end
				return list
			end)(),
			","
		) or nil,
		n = wave.segments,
	})
	return wave
end

local function stepWaves(run, dt: number)
	for i = #run.waves, 1, -1 do
		local wave = run.waves[i]
		run.actor = wave.foe
		wave.radius += wave.speed * dt
		for _, climber in run.climbersList do
			if wave.hit[climber] or climber.downed or climber.spectating then
				continue
			end
			local root = Party.root(climber)
			if root and Foes.onGround(run, root) then
				local to = Vector3.new(root.Position.X - wave.at.X, 0, root.Position.Z - wave.at.Z)
				if math.abs(to.Magnitude - wave.radius) < 0.45 * S then
					local open = false
					if wave.gaps then
						local index = math.round(math.atan2(to.Z, to.X) / (2 * math.pi) * wave.segments) % wave.segments
						open = wave.gaps[index] == true
					end
					if not open then
						wave.hit[climber] = true
						run.Director.hurtClimber(run, climber, 1, wave.source)
					end
				end
			end
		end
		if wave.radius > wave.reach or (wave.foe and not wave.foe.alive) then
			table.remove(run.waves, i)
		end
	end
	for i = #run.lobs, 1, -1 do
		local lob = run.lobs[i]
		lob.time -= dt
		run.actor = lob.foe
		if lob.time <= 0 then
			table.remove(run.lobs, i)
			if not lob.foe or lob.foe.alive or lob.always then
				lob.land(lob.at)
			end
		end
	end
	run.actor = nil
end

-- Damage -----------------------------------------------------------------

function Foes.applyStatus(run, foe, stats, climber)
	if not foe.alive then
		return
	end
	local now = os.clock()
	local damage = if climber then climber.stats.damage else 1
	-- Cold Hearth burns nothing; a Single Flame knows only its own element.
	if climber and climber.book and ((climber.stats.single or 0) > 0 or (climber.stats.cold or 0) > 0) then
		local held = stats
		for _, status in { "burn", "chill", "poison" } do
			if (stats[status] or 0) > 0 and not Stats.lays(climber.stats, climber.book.element, status) then
				held = if held == stats then table.clone(stats) else held
				held[status] = 0
			end
		end
		stats = held
	end
	if (stats.burn or 0) > 0 then
		foe.burnUntil = now + (stats.burnTime or 3) * run.rules.burnTime
		foe.burnPower = math.max(foe.burnPower, stats.burn * 1.8 * damage)
		foe.dotOwner = climber or foe.dotOwner
		if not foe.fire and foe.body then
			local fire = Instance.new("Fire")
			fire.Size = math.max(3, foe.radius * 1.6)
			fire.Heat = 6
			fire.Color = Color3.fromHex("ff9a4a")
			fire.SecondaryColor = Color3.fromHex("ffd27a")
			fire.Parent = foe.body
			foe.fire = fire
		end
	end
	if (stats.chill or 0) > 0 then
		foe.chillUntil = now + 2.5
		foe.chillPower = math.max(foe.chillPower, stats.chill)
	end
	if (stats.poison or 0) > 0 then
		foe.poisonUntil = now + 4
		foe.poisonPower = math.max(foe.poisonPower, stats.poison * 2.1 * damage)
		foe.dotOwner = climber or foe.dotOwner
	end
	if foe.spec.onStatus then
		foe.spec.onStatus(run, foe, stats, climber)
	end
end

local function exposed(run, foe): boolean
	-- Foes standing in light take a quarter more damage.
	if foe.spec.exposed then
		return foe.spec.exposed(run, foe)
	end
	local now = os.clock()
	if now < foe.exposedCheck then
		return foe.exposed
	end
	foe.exposedCheck = now + 0.25
	foe.exposed = Foes.litAt(run, foe.room, foe.position, false)
	return foe.exposed
end
Foes.isExposed = exposed

local function setBossBar(run, foe)
	if not foe.boss then
		return
	end
	if foe.spec.bossFraction then
		runState:SetAttribute(`{foe.bar}HP`, foe.maxHp * foe.spec.bossFraction(run, foe))
	else
		runState:SetAttribute(`{foe.bar}HP`, math.max(0, foe.hp))
	end
end
Foes.setBossBar = setBossBar

function Foes.damage(run, foe, amount: number, info): number
	if not foe.alive or not foe.targetable or amount <= 0 then
		return 0
	end
	local now = os.clock()
	local cause = info.cause or "hit"
	local trait = Traits.list[foe.elite]
	if trait and trait.guard and trait.guard(run, foe, info) then
		if cause ~= "dot" then
			table.insert(
				run.hitQueue,
				{ p = Foes.center(foe) + Vector3.new(0, foe.height / 2, 0), d = 0, c = FoeKinds.ELITE_COLOR[foe.elite], g = true }
			)
		end
		return 0
	end
	if foe.wardUp then
		if cause == "blast" or cause == "reaction" or cause == "dash" then
			popWard(run, foe)
		else
			table.insert(
				run.hitQueue,
				{ p = Foes.center(foe) + Vector3.new(0, foe.height / 2, 0), d = 0, c = Color3.fromHex("a3dacf"), g = true }
			)
			return 0
		end
	end
	local scale = if foe.spec.damageScale then foe.spec.damageScale(run, foe, info) else 1
	if scale == 0 then
		-- Nothing gets through. (It does not count as progress, so a room of
		-- foes nobody can hurt still opens in the end.)
		if cause ~= "dot" then
			table.insert(
				run.hitQueue,
				{ p = Foes.center(foe) + Vector3.new(0, foe.height / 2, 0), d = 0, c = Color3.fromHex("a3a0ac"), g = true }
			)
		end
		return 0
	end
	local dealt = amount * scale
	if exposed(run, foe) then
		dealt *= Config.EXPOSED_DAMAGE * run.rules.exposed
	end
	if foe.brittleUntil > now then
		dealt *= 1.4
	end
	if foe.flareUntil > now then
		dealt *= 1.3
	end
	if foe.frozenUntil > now then
		dealt *= 1.5
	end
	if (foe.marks.tide or 0) > now and info.owner and (info.owner.stats.undertow or 0) > 0 then
		dealt *= 1 + info.owner.stats.undertow
	end
	if foe.unaware and cause ~= "dot" and info.owner then
		dealt *= run.Life.UNSEEN
		table.insert(
			run.hitQueue,
			{ p = Foes.center(foe) + Vector3.new(0, foe.height / 2 + 1.6, 0), r = "Unseen!", c = Color3.fromHex("ffd27a") }
		)
	end
	if info.owner and cause ~= "dot" then
		run.Life.notice(run, foe)
		foe.camp = nil -- whoever strikes it has its whole attention
	end
	if info.owner and info.owner.curseDamage then
		dealt *= info.owner.curseDamage
	end
	foe.hp -= dealt
	foe.hurtAt = now
	foe.lastCrit = info.crit == true
	-- Scenery that comes back (a Lensman's lenses) is no progress, or a fight
	-- where nothing else can be hurt would never end.
	if foe.room and (not foe.inert or foe.kind == "shackle_post") then
		foe.room.progressAt = now
	end
	if info.owner then
		foe.lastHitBy = info.owner
		-- The recap's biggest hit.
		local summary = info.owner.summary
		if dealt > (summary.bestHit or 0) then
			summary.bestHit = math.floor(dealt + 0.5)
		end
	end
	if foe.pool then
		foe.pool.hp -= dealt
		foe.hp = foe.pool.hp
		if foe.twin and foe.twin.alive then
			foe.twin.hp = foe.pool.hp
		end
	end
	if foe.elite == "gilded" and info.owner and foe.gildedDrops < 2 and not foe.summoned then
		foe.gildedDrops += 1
		for _, climber in run.climbersList do
			run.Loot.drop(run, climber, "coin", foe.position, 1)
		end
		if foe.gildedDrops >= 2 then
			foe.fleeing = now + 4
		end
	end
	if info.dir and not foe.boss and not foe.inert and (foe.def.speed or 0) > 0 then
		local push = flat(info.dir) * 9 * (info.knockback or 1) * (if foe.def.shape == "block" then 0.3 else 1)
		foe.knock += push
	end
	if foe.spec.onHit then
		foe.spec.onHit(run, foe, dealt, info)
	end
	if trait and trait.hit and foe.hp > 0 then
		trait.hit(run, foe, info)
	end
	local colour = if cause == "dot" then Color3.fromHex("ffb27a") elseif info.crit then Color3.fromHex("ffe27a") else Color3.new(1, 1, 1)
	table.insert(run.hitQueue, {
		p = Foes.center(foe) + Vector3.new(0, foe.height / 2, 0),
		d = math.floor(dealt + 0.5),
		c = colour,
		x = info.crit,
		g = scale < 0.5,
	})
	if foe.healthGui and not foe.inert then
		foe.healthGui.Enabled = true
		foe.healthFill.Size = UDim2.fromScale(math.clamp(foe.hp / foe.maxHp, 0, 1), 1)
	end
	if foe.body and cause ~= "dot" and not foe.inert then
		foe.flashUntil = now + 0.07
		foe.body.Color = Color3.new(1, 1, 1)
	end
	setBossBar(run, foe)
	if foe.hp <= 0 then
		Foes.kill(run, foe, info.owner)
	end
	-- Cinder Chain: the others feel it too.
	if info.owner and foe.chainedUntil and cause ~= "link" then
		run.Greats.share(run, foe, dealt, info.owner)
	end
	return dealt
end

-- Lightning reaching a foe through water, even one that cannot be struck.
function Foes.shocked(run, foe, damage: number, climber)
	if foe.spec.shocked then
		foe.spec.shocked(run, foe, damage, climber)
		return
	end
	if foe.targetable then
		Foes.damage(run, foe, damage, { owner = climber, cause = "chain" })
	end
end

-- Hits anything bodily; for kinds that answer a hit even untargetable.
function Foes.forceDamage(run, foe, damage: number, info)
	local was = foe.targetable
	foe.targetable = true
	Foes.damage(run, foe, damage, info)
	if foe.alive then
		foe.targetable = was
	end
end

function Foes.kill(run, foe, killer)
	if not foe.alive then
		return
	end
	if foe.spec.allowDeath and not foe.spec.allowDeath(run, foe, killer) then
		foe.hp = math.max(foe.hp, 1)
		return
	end
	foe.alive = false
	foe.targetable = false
	local at = Foes.center(foe)
	local credit = killer or foe.lastHitBy or foe.dotOwner
	if not foe.inert then
		-- k: who gets the kill, for their finisher.
		local by = if credit and credit.player then credit.player.UserId else nil
		Spells.fx(run, { t = "burst", p = at, c = foe.def.color, n = if foe.boss then 24 else 12, k = by, s = "kill" })
		Spells.makeNoise(run, at, 1.5)
	end
	if not foe.inert then
		if credit then
			credit.summary.kills += 1
			Party.stoke(credit)
			credit.killHasteUntil = os.clock() + 2
			if run.Relics and run.Relics.onKill then
				run.Relics.onKill(run, credit, foe)
			end
		end
		if not foe.summoned then
			run.Loot.foeDrops(run, foe)
		end
	end
	if foe.elite == "volatile" then
		local actor = run.actor
		run.actor = foe
		for i = 0, 9 do
			local d = Spells.yaw(Vector3.new(1, 0, 0), math.pi * 2 * i / 10 + foe.age)
			Spells.hostile(run, at + d * (foe.radius + 0.6), d, 4.5 * S)
		end
		run.actor = actor
	end
	local trait = Traits.list[foe.elite]
	if trait and trait.death then
		trait.death(run, foe)
	end
	run.Memory.defeated(run, foe)
	if foe.twin and foe.twin.alive then
		Foes.kill(run, foe.twin, killer)
	end
	if foe.spec.onDeath then
		foe.spec.onDeath(run, foe, credit)
	end
	if foe.lightReach then
		foe.lightReach = nil
	end
	local model = foe.model
	if model and foe.body then
		if foe.fell then
			local pit = WorldBuilder.pitNear(run.world, foe.position)
			local down = TweenInfo.new(0.5, Enum.EasingStyle.Quad, Enum.EasingDirection.In)
			TweenService:Create(foe.body, down, { CFrame = CFrame.new(pit - Vector3.new(0, 14, 0)), Size = foe.body.Size * 0.6 }):Play()
			Debris:AddItem(model, 0.5)
		else
			TweenService:Create(foe.body, TweenInfo.new(0.18), { Size = foe.body.Size * 0.2, Transparency = 1 }):Play()
			Debris:AddItem(model, 0.2)
		end
	end
	if foe.cleanup then
		for _, thing in foe.cleanup do
			if typeof(thing) == "Instance" then
				thing:Destroy()
			end
		end
		foe.cleanup = nil
	end
	if foe.boss then
		runState:SetAttribute(`{foe.bar}HP`, 0)
		run.boss = nil
		if not foe.quiet then
			run.Director.bossDefeated(run, foe)
		end
	end
end

-- Remembers an Instance to remove when the foe goes.
function Foes.own(foe, thing: Instance)
	foe.cleanup = foe.cleanup or {}
	table.insert(foe.cleanup, thing)
	return thing
end

-- The loop ---------------------------------------------------------------

-- Over the edge. Most foes are gone for good, and it counts for whoever
-- sent them; the great ones climb out again, the worse for it.
local FALL_SHARE = 0.25
local FALL_CREDIT = 5

local function fall(run, foe, edge: Vector3)
	local owner = if foe.lastHitBy and os.clock() - foe.hurtAt < FALL_CREDIT then foe.lastHitBy else nil
	foe.knock = Vector3.zero
	foe.chargeTime = 0
	Spells.fx(run, { t = "burst", p = Foes.center(foe), c = Color3.fromHex("8a8478"), n = 10 })
	table.insert(run.hitQueue, { p = Foes.center(foe) + Vector3.new(0, foe.height / 2 + 1, 0), r = "Fell", c = Color3.fromHex("c9c4b8") })
	foe.position = edge
	if foe.elite ~= "" or foe.grudges or foe.champion or foe.spec.keepsFooting then
		foe.dazedUntil = os.clock() + 1
		Foes.damage(run, foe, foe.maxHp * FALL_SHARE, { owner = owner, cause = "fall" })
	else
		foe.fell = true
		foe.elite = ""
		Foes.kill(run, foe, owner)
	end
	if owner then
		owner.summary.pushed = (owner.summary.pushed or 0) + 1
	end
end
Foes.fall = fall

-- Pushes a point out of a rect it is within `r` of (studs from the floor's
-- corner). Returns the point, and whether it had to be moved.
local function outOf(rect, x: number, z: number, r: number): (number, number, boolean)
	local cx, cz = math.clamp(x, rect.x0, rect.x1), math.clamp(z, rect.z0, rect.z1)
	local dx, dz = x - cx, z - cz
	local d2 = dx * dx + dz * dz
	if d2 >= r * r then
		return x, z, false
	end
	if d2 > 1e-6 then
		local k = r / math.sqrt(d2)
		return cx + dx * k, cz + dz * k, true
	end
	local left, right, near, far = x - rect.x0, rect.x1 - x, z - rect.z0, rect.z1 - z
	local least = math.min(left, right, near, far)
	if least == left then
		return rect.x0 - r, z, true
	elseif least == right then
		return rect.x1 + r, z, true
	elseif least == near then
		return x, rect.z0 - r, true
	end
	return x, rect.z1 + r, true
end

-- Furniture stops a foe, unless it charges through it; so does the edge of
-- a pit, unless something throws it over.
local BODY = Ways.ROOM - 0.1 -- wide foes squeeze through where the way leads

local function around(run, foe, next: Vector3): Vector3?
	local room = foe.room
	local origin = run.world.origin
	local x, z = next.X - origin.X, next.Z - origin.Z
	local r = math.min(foe.radius, BODY)
	local charging = foe.chargeTime > 0
	for i = #room.blocks, 1, -1 do
		local block = room.blocks[i]
		if not Ways.touches(block.rect, x, z, r) then
			continue
		end
		if charging and block.prop then
			run.Loot.breakProp(run, block.prop, nil)
			continue
		elseif charging and block.smash then
			block.smash() -- a pane of glass
			continue
		end
		local moved
		x, z, moved = outOf(block.rect, x, z, r)
		if moved and charging then
			foe.chargeTime = 0
			charging = false
			Spells.fx(run, { t = "burst", p = Foes.center(foe), c = Color3.fromHex("a08462"), n = 6 })
			if foe.spec.hitWall then
				foe.spec.hitWall(run, foe)
			end
		end
	end
	for _, pit in room.pits do
		if x > pit.x0 and x < pit.x1 and z > pit.z0 and z < pit.z1 then
			if charging or foe.knock.Magnitude > 4 then
				fall(run, foe, foe.position)
				return nil
			end
		end
		x, z = outOf(pit, x, z, 0.4)
	end
	return Vector3.new(origin.X + x, next.Y, origin.Z + z)
end

local function moveFoe(run, foe, velocity: Vector3, dt: number)
	local next = foe.position + velocity * dt
	local margin = foe.radius + 0.5
	local room = foe.room
	if not WorldBuilder.inside(run.world, room, next, margin) then
		local alongX = Vector3.new(next.X, foe.position.Y, foe.position.Z)
		local alongZ = Vector3.new(foe.position.X, foe.position.Y, next.Z)
		if WorldBuilder.inside(run.world, room, alongX, margin) then
			next = alongX
		elseif WorldBuilder.inside(run.world, room, alongZ, margin) then
			next = alongZ
		else
			next = foe.position
		end
		if foe.chargeTime > 0 then
			foe.chargeTime = 0
			Spells.fx(run, { t = "burst", p = Foes.center(foe), c = Color3.fromHex("a08462"), n = 6 })
			if foe.spec.hitWall then
				foe.spec.hitWall(run, foe)
			end
		end
	end
	if not foe.def.flying and not foe.def.ghost then
		for _, pillar in room.pillars do
			local away = Vector3.new(next.X - pillar.position.X, 0, next.Z - pillar.position.Z)
			local need = pillar.radius + foe.radius
			if away.Magnitude < need and away.Magnitude > 0.01 then
				next = Vector3.new(pillar.position.X, next.Y, pillar.position.Z) + away.Unit * need
			end
		end
		for _, block in run.blockers do
			local away = Vector3.new(next.X - block.position.X, 0, next.Z - block.position.Z)
			local need = block.radius + foe.radius
			if away.Magnitude < need and away.Magnitude > 0.01 then
				next = Vector3.new(block.position.X, next.Y, block.position.Z) + away.Unit * need
			end
		end
		if #room.blocks + #room.pits > 0 then
			local clear = around(run, foe, next)
			if not clear then
				return -- it fell
			end
			next = clear
		end
	end
	foe.position = Vector3.new(next.X, foe.position.Y, next.Z)
end

-- Where a foe has to head to get somewhere, when something stands between:
-- worked out a few times a second (Shared/Ways).
local function steer(run, foe, move: Vector3, to: Vector3): Vector3
	local room = foe.room
	if foe.def.flying or foe.def.ghost or #room.blocks + #room.pits == 0 then
		return move
	end
	local now = os.clock()
	if now >= (foe.wayUntil or 0) then
		foe.wayUntil = now + 0.2
		local o = run.world.origin
		local x, z = Ways.toward(
			WorldBuilder.gridOf(run.world, room),
			foe.position.X - o.X,
			foe.position.Z - o.Z,
			to.X - o.X,
			to.Z - o.Z,
			math.min(foe.radius, BODY)
		)
		foe.way = if x and z then Vector3.new(x, 0, z) else nil
	end
	return if foe.way then foe.way * move.Magnitude else move
end
Foes.steer = steer
Foes.move = moveFoe

-- Feet on the floor: up a ledge, down again, and out of a pit it leapt into.
local HOP = 16 -- studs a second
local function stand(run, foe, dt: number)
	local room = foe.room
	if not room or foe.thrown then
		return
	end
	if #room.pits > 0 and not foe.def.flying and not foe.def.ghost and foe.lift < 1 and WorldBuilder.pitAt(run.world, foe.position) then
		foe.position = WorldBuilder.clearNear(run.world, room, foe.position, 1)
	end
	if room.rise > 0 then
		local floor = WorldBuilder.groundAt(run.world, foe.position)
		local y = foe.position.Y + math.clamp(floor - foe.position.Y, -HOP * dt, HOP * dt)
		foe.position = Vector3.new(foe.position.X, y, foe.position.Z)
		foe.below = run.world.origin.Y + room.rise - y
	end
end
Foes.stand = stand

local function dashThrough(run, foe)
	if not foe.targetable or foe.inert then
		return
	end
	local now = os.clock()
	for _, climber in run.climbersList do
		if now < climber.dashUntil and not foe.dashedBy[climber] then
			local root = Party.root(climber)
			if root and dist2(root.Position, foe.position) < foe.radius + 3 then
				foe.dashedBy[climber] = climber.dashUntil
				if foe.wardUp then
					popWard(run, foe)
				end
				if foe.spec.dashed then
					foe.spec.dashed(run, foe, climber)
				end
				if run.Relics and run.Relics.onDashThrough then
					run.Relics.onDashThrough(run, climber, foe)
				end
			end
		elseif foe.dashedBy[climber] and now > foe.dashedBy[climber] then
			foe.dashedBy[climber] = nil
		end
	end
end

-- Safety nets against a room that can never be cleared. A foe out of reach
-- for too long comes back into the fight; one pushed out of its room returns
-- to it; and a fight where no foe has been hurt for a long while ends, so a
-- climb can never be soft-locked by a foe nobody can touch.
local OUT_OF_REACH = 12
local OUTSIDE = 2
local STALL = 75

local function unstick(run, dt: number, now: number)
	local stalled = {}
	local bossIn = {}
	for _, foe in run.foes do
		if not foe.alive or foe.inert or not foe.room then
			continue
		end
		if foe.boss then
			bossIn[foe.room] = true
			continue
		end
		if foe.targetable then
			foe.hiddenFor = 0
		else
			foe.hiddenFor = (foe.hiddenFor or 0) + dt
			if foe.hiddenFor > OUT_OF_REACH then
				foe.hiddenFor = 0
				foe.targetable = true
				foe.contact = foe.def.contact
				foe.thrown = nil
				foe.lift = if foe.def.flying then 6 else 0
				Foes.setFade(foe, 0)
			end
		end
		if WorldBuilder.inside(run.world, foe.room, foe.position, 0) then
			foe.outsideFor = 0
		else
			foe.outsideFor = (foe.outsideFor or 0) + dt
			if foe.outsideFor > OUTSIDE then
				foe.outsideFor = 0
				local back = WorldBuilder.randomPoint(run.world, foe.room, foe.rng, foe.radius + 2)
				foe.position = Vector3.new(back.X, foe.position.Y, back.Z)
				Spells.fx(run, { t = "burst", p = Foes.center(foe), c = foe.def.color, n = 8 })
			end
		end
		if now - (foe.room.progressAt or now) > STALL then
			stalled[foe.room] = true
		end
	end
	for room in stalled do
		room.progressAt = now
		if bossIn[room] then
			continue
		end
		for _, foe in table.clone(run.foes) do
			if foe.alive and foe.room == room and not foe.inert and not foe.boss then
				foe.targetable = true
				Foes.kill(run, foe, nil)
			end
		end
	end
end
Foes.unstick = unstick

function Foes.step(run, dt: number)
	local now = os.clock()
	stepWaves(run, dt)
	for _, foe in table.clone(run.foes) do
		run.actor = nil
		if not foe.alive then
			continue
		end
		foe.age += dt
		local tempo = Foes.tempo(run, foe)
		foe.timer -= dt * tempo
		-- Burn and poison tick every 0.4 seconds.
		if foe.burnUntil > now or foe.poisonUntil > now then
			foe.dotTick -= dt
			if foe.dotTick <= 0 then
				foe.dotTick = 0.4
				local dot = (if foe.burnUntil > now then foe.burnPower else 0) + (if foe.poisonUntil > now then foe.poisonPower else 0)
				local scale = if foe.spec.dotScale then foe.spec.dotScale(run, foe) else 1
				if foe.targetable and dot > 0 then
					Foes.damage(run, foe, dot * 0.4 * scale, { owner = foe.dotOwner, cause = "dot" })
				end
				if not foe.alive then
					continue
				end
			end
		else
			foe.burnPower, foe.poisonPower = 0, 0
		end
		if foe.fire and foe.burnUntil <= now then
			foe.fire:Destroy()
			foe.fire = nil
		end
		if foe.healthGui and foe.healthGui.Enabled and now - foe.hurtAt > 3 and not foe.boss then
			foe.healthGui.Enabled = false
		end
		local slow = if foe.chillUntil > now then math.clamp(1 - 0.22 * foe.chillPower, 0.3, 1) else 1
		if (foe.slowUntil or 0) > now then
			slow *= 1 - (foe.slowFactor or 0) -- the Winter Globe
		end
		if run.residue and not foe.def.flying then
			slow *= math.min(1, run.residue:slowAt(foe.position) + (if foe.spec.wades then 1 else 0))
		end
		if foe.body and not foe.inert then
			local tint = foe.tint or foe.def.color
			if foe.elite == "gilded" then
				tint = tint:Lerp(FoeKinds.ELITE_COLOR.gilded, 0.5)
			end
			if foe.frozenUntil > now then
				tint = Color3.fromHex("d8f4ff")
			elseif foe.chillUntil > now then
				tint = tint:Lerp(Color3.fromHex("a8e4ff"), 0.5)
			elseif foe.poisonUntil > now then
				tint = tint:Lerp(Color3.fromHex("9fdb8a"), 0.45)
			end
			if not foe.flashUntil or now > foe.flashUntil then
				foe.body.Color = tint
			end
		end
		dashThrough(run, foe)
		if not foe.alive then
			continue
		end
		if foe.unaware and run.Life.unaware(run, foe, dt) then
			continue
		end
		-- From here on, whatever hurts a climber is this foe's doing.
		run.actor = foe
		if foe.ghostly then
			Traits.stepGhost(run, foe)
			if not foe.alive then
				continue
			end
		end
		local move = Vector3.zero
		local frozen = foe.frozenUntil > now or (foe.dazedUntil or 0) > now
		local trait = Traits.list[foe.elite]
		if trait and trait.step and not frozen then
			trait.step(run, foe, dt)
		end
		if foe.grudges and not frozen then
			run.Memory.step(run, foe, dt)
		end
		if frozen then
			move = Vector3.zero -- frozen solid: no movement or attacks
		elseif foe.windup > 0 then
			foe.windup -= dt * tempo
			if foe.windup <= 0 then
				local fn = foe.onWindup
				foe.onWindup = nil
				if fn then
					fn()
				elseif foe.spec.windupDone then
					foe.spec.windupDone(run, foe)
				else
					foe.chargeTime = foe.chargeLength or 0.55
				end
			end
		else
			local climber = foe.focus or Foes.target(run, foe)
			local c = { climber = climber, to = nil, dir = Vector3.zero, dist = math.huge }
			local root = climber and Party.root(climber)
			if root then
				c.to = run.Gifts.lure(run, foe) or Foes.groundOf(run, root.Position)
				c.dir = flat(c.to - foe.position)
				c.dist = dist2(c.to, foe.position)
			end
			local behave = foe.spec.behave
			-- Things on its mind other than climbers: a rival, a lantern to
			-- put out, or getting away with the prize.
			local other = nil
			if foe.quarry then
				other = run.Fights.flee(run, foe)
			elseif foe.camp then
				other = run.Life.feuding(run, foe, dt)
			elseif foe.errand then
				other = run.Fights.errand(run, foe)
			end
			if other then
				move = other
				c.to = nil
			elseif behave then
				move = behave(run, foe, dt, c) or Vector3.zero
				local shelter = foe.shelter
				if shelter and shelter.untilAt > now and foe.windup <= 0 then
					local way = shelter.at - foe.position
					way = Vector3.new(way.X, 0, way.Z)
					move = if way.Magnitude > 1.5 then flat(way) * math.min(1, way.Magnitude / 5) else Vector3.zero
				end
			elseif c.to then
				move = c.dir
			end
			if foe.fleeing and now < foe.fleeing and c.to then
				move = -c.dir * 1.3
			end
			if c.to and move:Dot(c.dir) > 0.35 * move.Magnitude then
				move = steer(run, foe, move, c.to)
			end
		end
		if foe.heldUntil > now then
			move = Vector3.zero
		end
		local velocity = if foe.spec.moves == false or frozen then Vector3.zero else move * foe.speed * slow
		if foe.chargeTime > 0 and not frozen then
			foe.chargeTime -= dt
			velocity = foe.chargeDir * foe.chargeSpeed
			if foe.chargeTime <= 0 and foe.spec.chargeEnded then
				foe.spec.chargeEnded(run, foe)
			end
		end
		if run.wind and foe.def.flying then
			velocity += run.wind * 0.3
		end
		velocity += foe.knock
		foe.knock = foe.knock * math.max(0, 1 - dt * 8)
		if velocity.Magnitude > 0.01 and foe.spec.moves ~= false then
			moveFoe(run, foe, velocity, dt)
			if not foe.alive then
				continue
			end
		end
		stand(run, foe, dt)
		if move.Magnitude > 0.01 and foe.spec.turns ~= false then
			foe.facing = foe.facing:Lerp(flat(move), math.min(1, dt * 8))
		elseif foe.chargeTime > 0 then
			foe.facing = foe.chargeDir
		end
		-- Touch damage.
		if foe.contact and (foe.targetable or foe.ghostly) and now > foe.graceUntil and not frozen then
			for _, climber in run.climbersList do
				local root = Party.root(climber)
				if root and not climber.downed and not climber.spectating then
					local d = dist2(root.Position, foe.position)
					if d < foe.radius + 1.4 and math.abs(root.Position.Y - Foes.center(foe).Y) < foe.height / 2 + 3 then
						run.Director.hurtClimber(run, climber, 1, foe.harmName or foe.kind)
						if foe.spec.touched then
							foe.spec.touched(run, foe, climber)
						end
					end
				end
			end
		end
		if foe.spec.after then
			foe.spec.after(run, foe, dt)
		end
		if foe.alive then
			place(foe)
			-- What the foe markers need, sent only when it changes.
			local striking = foe.windup > 0 or foe.chargeTime > 0
			if striking ~= foe.markStriking then
				foe.markStriking = striking
				foe.model:SetAttribute("Striking", striking)
			end
			if foe.targetable ~= foe.markReach then
				foe.markReach = foe.targetable
				foe.model:SetAttribute("Hidden", not foe.targetable)
			end
		end
	end
	run.actor = nil
	-- Keep foes from stacking into one blob.
	local list = run.foes
	for i = 1, #list do
		local a = list[i]
		if a.alive and not a.inert and not a.boss and a.spec.moves ~= false then
			for j = i + 1, #list do
				local b = list[j]
				if b.alive and not b.inert and not b.boss and b.spec.moves ~= false then
					local d = Vector3.new(a.position.X - b.position.X, 0, a.position.Z - b.position.Z)
					local need = (a.radius + b.radius) * 0.9
					if d.Magnitude < need and d.Magnitude > 0.01 then
						local push = d.Unit * (need - d.Magnitude) * 0.5
						a.position += push
						b.position -= push
					end
				end
			end
		end
	end
	unstick(run, dt, now)
	local kept = {}
	for _, foe in run.foes do
		if foe.alive then
			table.insert(kept, foe)
		end
	end
	run.foes = kept
end

-- Encounters -----------------------------------------------------------------

-- [kind, weight, most per room] for a floor: its own roster, then the
-- signature foes of the floors below it in this run's climb, then a few of
-- those the party has woken.
function Foes.rosterFor(run): { { kind: string, weight: number, cap: number } }
	local floors = require(Shared.Floors)
	local climb = floors.climb(run.seed)
	local list = {}
	local have = {}
	for _, e in run.world.floor.roster do
		table.insert(list, { kind = e.kind, weight = e.weight, cap = e.cap })
		have[e.kind] = true
	end
	for i = 1, if run.raid then 0 else math.min(run.floorNumber - 1, #climb.themes) do
		for _, e in floors.byId[climb.themes[i]].roster do
			if not have[e.kind] and not table.find(FoeKinds.CLASSICS, e.kind) then
				have[e.kind] = true
				table.insert(list, { kind = e.kind, weight = e.weight * FoeKinds.EARLIER_WEIGHT, cap = math.min(e.cap, 1) })
			end
		end
	end
	if run.remembers then
		for _, guest in Waking.guests(run.tower, run.seed, run.floorNumber, run.world.floor.id) do
			table.insert(list, guest)
		end
	end
	return list
end

function Foes.eliteChance(run): number
	local depth = math.clamp(run.depth, 1, #FoeKinds.ELITE_CHANCE)
	local chance = FoeKinds.ELITE_CHANCE[depth] + (if depth == 1 then 0.04 else 0.07)
	if run.world.plan.twist == "gilded" then
		chance += 0.2
	end
	if depth == 1 then
		chance = 0
	end
	return math.min(0.55, chance + (run.heatElites or 0))
end

-- An encounter's foes: { kind, elite, partner, twin }, from the room's own
-- seeded stream so the same seed always brings the same fight.
-- `traits` is what an elite can be here (Memory.traits); without it, the
-- four every tower has.
function Foes.compose(roster, chance: number, count: number, rng, traits: { string }?)
	local plan = {}
	local taken = {}
	while #plan < count do
		local entry = rng:weighted(roster, function(e)
			if (taken[e.kind] or 0) >= e.cap then
				return 0
			end
			if e.kind == "rootling" and count - #plan < 2 then
				return 0
			end
			return e.weight
		end)
		local kind = if entry then entry.kind else "mote"
		taken[kind] = (taken[kind] or 0) + 1
		if kind == "rootling" then
			table.insert(plan, { kind = kind, elite = "", partner = #plan + 2 })
			table.insert(plan, { kind = kind, elite = "", partner = #plan })
		else
			table.insert(plan, { kind = kind, elite = "" })
		end
	end
	for i, entry in plan do
		local def = FoeKinds[entry.kind]
		if def.noElite or entry.elite ~= "" or rng:next() >= chance then
			continue
		end
		local twist = rng:pick(traits or FoeKinds.ELITES)
		if twist == "twinned" then
			local mate = nil
			for j = i + 1, #plan do
				if not FoeKinds[plan[j].kind].noElite and plan[j].elite == "" then
					mate = j
					break
				end
			end
			if mate then
				plan[mate].elite = "twinned-mate"
				entry.twin = mate
			else
				twist = "volatile"
			end
		end
		entry.elite = twist
	end
	return plan
end

function Foes.encounterCount(run, room): number
	local cells = #room.plan.cells
	local depth = run.depth
	local base = math.floor((3 + math.min(depth, 4) + math.min(math.floor(room.plan.depth / 3), 2)) * (1 + 0.45 * (cells - 1)) + 0.5)
	local count = math.clamp(math.floor(base * 0.75 + 0.5), 3, 12)
	count = math.clamp(count + (if depth <= 2 then 1 else 2), 4, 16)
	if run.world.plan.twist == "swarming" then
		count = math.floor(count * 1.35 + 0.5)
	end
	local party = math.max(1, #run.climbersList)
	-- A new player's first climbs (Climbs.gentle): fewer foes a room.
	local gentle = if run.gentle then Climbs.GENTLE_CROWD else 1
	return math.max(3, math.floor(count * (1 + Config.PARTY_FOE_COUNT * (party - 1)) * (run.heatCrowd or 1) * gentle + 0.5))
end

function Foes.spot(run, room, rng, avoid: { Vector3 })
	local spot = room.anchor
	for _ = 1, 14 do
		spot = WorldBuilder.randomPoint(run.world, room, rng, 6)
		local clear = true
		for _, climber in run.climbersList do
			local root = Party.root(climber)
			if root and dist2(root.Position, spot) < 20 then
				clear = false
			end
		end
		for _, other in avoid do
			if (other - spot).Magnitude < 5 then
				clear = false
			end
		end
		if clear then
			break
		end
	end
	return spot
end

function Foes.spawnEncounter(run, room, opts)
	local rng = Rng.derive("encounter", run.seed, run.floorNumber, room.id, opts and opts.wave or 0)
	if room.plan.type == "boss" and not (opts and opts.kinds) then
		Foes.spawn(run, run.world.floor.boss.kind, room, room.center, { learned = run.Memory.learned(run) })
		return
	end
	local plan
	if room.plan.foes and not opts then
		-- A raid's lesson: these foes and no others.
		plan = {}
		for _, lesson in room.plan.foes do
			for _ = 1, lesson.count + lesson.each * math.max(0, #run.climbersList - 2) do
				table.insert(plan, { kind = lesson.kind, elite = "" })
			end
		end
	elseif opts and opts.kinds then
		plan = {}
		for _, kind in opts.kinds do
			table.insert(plan, { kind = kind, elite = opts.elite or "" })
		end
	else
		local roster = Foes.rosterFor(run)
		plan = Foes.compose(
			roster,
			opts and opts.chance or Foes.eliteChance(run),
			opts and opts.count or Foes.encounterCount(run, room),
			rng,
			run.Memory.traits(run)
		)
		if not opts then
			-- What has woken, and whoever holds a grudge.
			plan = run.Memory.reshape(run, room, plan, function(count)
				return Foes.compose(roster, 0, count, rng)
			end)
		end
	end
	local spawned = {}
	local positions = {}
	local function somewhere(): Vector3
		return if opts and opts.spot then opts.spot(rng, positions) else Foes.spot(run, room, rng, positions)
	end
	for i, entry in plan do
		local spot
		if entry.kind == "rootling" and entry.partner and entry.partner < i and spawned[entry.partner] then
			local partner = spawned[entry.partner]
			spot = partner.position + Spells.yaw(Vector3.new(3.5 * S, 0, 0), rng:float(0, math.pi * 2))
			if not WorldBuilder.inside(run.world, room, spot, 4) then
				spot = somewhere()
			end
		else
			spot = somewhere()
		end
		table.insert(positions, spot)
		spawned[i] = Foes.spawn(run, entry.kind, room, spot, { summoned = opts and opts.summoned, wave = opts and opts.wave })
	end
	for i, entry in plan do
		local foe = spawned[i]
		if entry.kind == "rootling" and entry.partner and entry.partner > i and spawned[entry.partner] then
			foe.spec.bind(run, foe, spawned[entry.partner])
		end
		if entry.elite == "twinned" and entry.twin and spawned[entry.twin] then
			Foes.makeElite(run, foe, "twinned", spawned[entry.twin])
		elseif entry.elite ~= "" and entry.elite ~= "twinned-mate" and entry.elite ~= "twinned" then
			Foes.makeElite(run, foe, entry.elite, nil)
		end
	end
	return spawned
end

function Foes.clearAll(run)
	for _, foe in run.foes do
		foe.alive = false
		if foe.model then
			foe.model:Destroy()
		end
		if foe.cleanup then
			for _, thing in foe.cleanup do
				if typeof(thing) == "Instance" then
					thing:Destroy()
				end
			end
		end
	end
	run.foes = {}
	run.waves = {}
	run.lobs = {}
	run.boss = nil
end

-- Sent back into the dark: gone without a death, a drop or a credit.
function Foes.banish(run, foe)
	if not foe.alive then
		return
	end
	foe.alive = false
	foe.targetable = false
	Spells.fx(run, { t = "burst", p = Foes.center(foe), c = Color3.fromHex("cdb6ef"), n = 8 })
	if foe.model then
		foe.model:Destroy()
	end
	if foe.cleanup then
		for _, thing in foe.cleanup do
			if typeof(thing) == "Instance" then
				thing:Destroy()
			end
		end
	end
end

-- Foes still holding a room shut (scenery does not).
function Foes.aliveIn(run, room): number
	local count = 0
	for _, foe in run.foes do
		if foe.alive and foe.room == room and not foe.inert then
			count += 1
		end
	end
	return count
end

-- The fight is over: scenery goes too.
function Foes.clearScenery(run, room)
	for _, foe in table.clone(run.foes) do
		if foe.alive and foe.room == room and foe.inert then
			foe.alive = false
			if foe.model then
				foe.model:Destroy()
			end
		end
	end
end

-- Kinds ----------------------------------------------------------------------

function Foes.register(map)
	for kind, spec in map do
		KINDS[kind] = spec
	end
end

for _, name in { "Classic", "Theme", "Bosses", "Raid", "Yard", "Champions", "Woken", "Others", "Upper", "Stage", "Sky" } do
	Foes.register(require(script.Parent.Kinds[name])(Foes, Spells, Party, WorldBuilder))
end

return Foes
