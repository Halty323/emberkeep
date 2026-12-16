--!nonstrict
-- Foes on the server: bodies, movement, the Waking Cellar's kinds and its
-- boss, the Hearth Warden. Ported from scripts/enemy.gd and
-- scripts/foes/{snuffer,drip,shackled,warden}.gd.
--
-- Every foe is gelatin: a translucent body you can see the room through,
-- a glowing core and eyes hanging inside it.

local Debris = game:GetService("Debris")
local TweenService = game:GetService("TweenService")

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Config = require(Shared.Config)
local FoeKinds = require(Shared.Foes)
local Rng = require(Shared.Rng)

local Party = require(script.Parent.Party)
local Spells = require(script.Parent.Spells)
local WorldBuilder = require(script.Parent.WorldBuilder)

local Foes = {}

local S = Config.STUDS_PER_METRE
local SIZE = 1.25 -- foes read a little larger than in Godot's first person
local runState = game:GetService("ReplicatedStorage"):WaitForChild("RunState") :: Folder

local function flat(v: Vector3): Vector3
	local f = Vector3.new(v.X, 0, v.Z)
	return if f.Magnitude > 1e-4 then f.Unit else Vector3.zero
end

local function ball(parent: Instance, name: string, diameter: number, color: Color3, material: Enum.Material, transparency: number): Part
	local p = Instance.new("Part")
	p.Name = name
	p.Shape = Enum.PartType.Ball
	p.Size = Vector3.one * diameter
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

local function box(parent: Instance, name: string, size: Vector3, color: Color3, material: Enum.Material, transparency: number): Part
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
	p.Parent = parent
	return p
end

function Foes.center(foe): Vector3
	return foe.position + Vector3.new(0, foe.height / 2, 0)
end

-- Gelatin body: a see-through shell, a glowing core, eyes inside.
local function buildBody(foe, def)
	local model = Instance.new("Model")
	model.Name = foe.kind
	local r = foe.radius
	local shell: Part
	if foe.kind == "shackled" or foe.kind == "warden" or foe.kind == "shackle_post" then
		local size = if foe.kind == "shackle_post"
			then Vector3.new(r * 1.6, foe.height, r * 1.6)
			else Vector3.new(r * 1.9, foe.height, r * 1.9)
		shell = box(model, "Body", size, def.color, Enum.Material.Glass, if foe.kind == "shackle_post" then 0 else 0.35)
		if foe.kind == "shackle_post" then
			shell.Material = Enum.Material.Wood
		end
	else
		shell = ball(model, "Body", r * 2, def.color, Enum.Material.Glass, 0.35)
	end
	shell.Reflectance = 0.08
	shell.CanQuery = true -- so the crosshair can find it
	model.PrimaryPart = shell
	local parts = { { part = shell, offset = CFrame.identity } }
	if foe.kind ~= "shackle_post" then
		local core = ball(model, "Core", r * 0.9, def.color:Lerp(Color3.new(1, 1, 1), 0.35), Enum.Material.Neon, 0.25)
		table.insert(parts, { part = core, offset = CFrame.new(0, -r * 0.1, 0) })
		for _, side in { -1, 1 } do
			local eye = ball(model, "Eye", r * 0.32, Color3.fromHex("161212"), Enum.Material.SmoothPlastic, 0)
			table.insert(parts, { part = eye, offset = CFrame.new(side * r * 0.35, r * 0.25, -r * 0.62) })
		end
	end
	if foe.kind == "snuffer" then
		for _, side in { -1, 1 } do
			local wing = box(model, "Wing", Vector3.new(r * 1.6, 0.15, r * 1.1), Color3.fromHex("e8e0c8"), Enum.Material.SmoothPlastic, 0.2)
			table.insert(parts, { part = wing, offset = CFrame.new(side * r * 1.1, r * 0.2, 0), wing = side })
		end
	end
	if foe.kind == "shackled" then
		local collar = box(model, "Collar", Vector3.new(r * 2.1, 0.6, r * 2.1), Color3.fromHex("4f4a44"), Enum.Material.Metal, 0)
		table.insert(parts, { part = collar, offset = CFrame.new(0, foe.height * 0.35, 0) })
	end
	if foe.kind == "warden" then
		local band = box(model, "Band", Vector3.new(r * 1.6, 0.7, 0.3), Color3.fromHex("3a3028"), Enum.Material.Metal, 0)
		table.insert(parts, { part = band, offset = CFrame.new(0, foe.height * 0.15, -r * 0.96) })
		local hood = box(model, "Hood", Vector3.new(r * 1.3, 1.2, r * 1.3), Color3.fromHex("72624b"), Enum.Material.Fabric, 0)
		table.insert(parts, { part = hood, offset = CFrame.new(0, foe.height * 0.55, 0) })
	end
	local attach = Instance.new("Attachment")
	attach.Name = "Center"
	attach.Parent = shell
	-- A small health bar shows for a few seconds after a hit.
	local gui = Instance.new("BillboardGui")
	gui.Name = "Health"
	gui.Size = UDim2.fromScale(math.max(3, r * 2), 0.35)
	gui.StudsOffset = Vector3.new(0, foe.height / 2 + 1.2, 0)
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
	foe.model = model
	foe.body = shell
	foe.parts = parts
	foe.healthFill = fill
	foe.healthGui = gui
end

local function place(foe)
	local face = if foe.facing.Magnitude > 0.01 then foe.facing else Vector3.new(0, 0, -1)
	local bob = math.sin(foe.age * (if foe.boss then 4 else 7) + foe.id) * 0.15
	local wobble = 1 + math.sin(foe.age * 9 + foe.id) * 0.04
	local base =
		CFrame.lookAt(foe.position + Vector3.new(0, foe.height / 2 + bob, 0), foe.position + Vector3.new(0, foe.height / 2 + bob, 0) + face)
	for _, entry in foe.parts do
		local cf = base * entry.offset
		if entry.wing then
			cf *= CFrame.Angles(0, 0, math.sin(foe.age * 30) * 0.55 * entry.wing)
		end
		entry.part.CFrame = cf
	end
	if foe.windup > 0 and foe.body then
		foe.body.Size = foe.baseSize * Vector3.new(1.12, 0.88 * wobble, 1.12)
	elseif foe.body then
		foe.body.Size = foe.baseSize * Vector3.new(1, wobble, 1)
	end
end

local function setVisible(foe, visible: boolean)
	for _, entry in foe.parts do
		entry.part.LocalTransparencyModifier = if visible then 0 else 1
	end
	for _, entry in foe.parts do
		if entry.part.Name == "Body" then
			entry.part.Transparency = if visible then 0.35 else 1
			entry.part.CanQuery = visible
		elseif entry.part.Name == "Core" then
			entry.part.Transparency = if visible then 0.25 else 1
		else
			entry.part.Transparency = if visible then 0 else 1
		end
	end
end

-- Health grows with the floor, the party, and the party's power.
local function healthFor(run, def): number
	local floorScale = 1 + Config.FOE_FLOOR_HEALTH * (run.floorNumber - 1)
	local party = math.max(1, #run.climbersList)
	local partyScale = 1 + Config.PARTY_FOE_HEALTH * (party - 1)
	local relics = 0
	for _, climber in run.climbersList do
		relics += #climber.relics
	end
	local power = 1 + 0.5 * math.min(1, relics / party / 8)
	if def.boss then
		return def.health * (1 + 0.16 * (run.floorNumber - 1)) * partyScale * power
	end
	return def.health * floorScale * partyScale * power
end

function Foes.spawn(run, kind: string, room, position: Vector3, opts)
	local def = FoeKinds[kind]
	run.nextFoeId += 1
	local radius = def.radius * S * SIZE
	local height = if kind == "warden"
		then 2.4 * S
		else (if kind == "shackled" then radius * 2.3 else (if kind == "shackle_post" then 9 else radius * 2))
	local hp = healthFor(run, def)
	local foe = {
		id = run.nextFoeId,
		kind = kind,
		def = def,
		room = room,
		position = Vector3.new(position.X, run.world.origin.Y + (if def.flying then 6 else 0), position.Z),
		facing = Vector3.new(0, 0, -1),
		radius = radius,
		height = height,
		hp = hp,
		maxHp = hp,
		speed = def.speed * S * (1 + Config.FOE_FLOOR_SPEED * (run.floorNumber - 1)),
		alive = true,
		targetable = true,
		boss = def.boss == true,
		age = 0,
		timer = run.rng:float(0.6, 1.6),
		windup = 0,
		chargeTime = 0,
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
		dotTick = 0.4,
		dotOwner = nil,
		hurtAt = -100,
		lastHitBy = nil,
		state = "idle",
		exposed = false,
		exposedCheck = 0,
		sightCheck = 0,
		hasSight = false,
		summoned = opts and opts.summoned or false,
	}
	buildBody(foe, def)
	foe.baseSize = foe.body.Size
	foe.model.Parent = run.world.foes
	if kind == "drip" then
		foe.state = "ceiling"
		foe.targetable = false
		foe.timer = 2.4 + run.rng:next() * 1.2
		setVisible(foe, false)
		local shadow = box(
			run.world.foes,
			"DripShadow",
			Vector3.new(0.2, radius * 2.6, radius * 2.6),
			Color3.fromHex("1a1612"),
			Enum.Material.SmoothPlastic,
			0.3
		)
		shadow.Shape = Enum.PartType.Cylinder
		foe.shadow = shadow
	elseif kind == "shackled" then
		local post = Foes.spawn(run, "shackle_post", room, position + Vector3.new(0, 0, 0.1), nil)
		post.prisoner = foe
		foe.post = post
		foe.slamCooldown = 1.5
		local a0 = Instance.new("Attachment")
		a0.Parent = post.body
		a0.Position = Vector3.new(0, 1, 0)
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
		chain.Texture = "rbxasset://textures/particles/sparkles_main.dds"
		chain.TextureMode = Enum.TextureMode.Wrap
		chain.LightInfluence = 1
		chain.Parent = post.body
		foe.chain = chain
	elseif kind == "warden" then
		Foes.setupWarden(run, foe)
	end
	-- A foe that has just appeared cannot hurt by touch for a moment.
	foe.graceUntil = os.clock() + Config.FOE_SPAWN_GRACE
	Spells.fx(run, { t = "burst", p = Foes.center(foe), c = def.color, n = 8 })
	place(foe)
	table.insert(run.foes, foe)
	return foe
end

-- The nearest standing climber, preferring those in the foe's room.
local function target(run, foe)
	local best, bestDist = nil, math.huge
	for _, climber in run.climbersList do
		if not climber.downed then
			local root = Party.root(climber)
			if root then
				local d = (Vector3.new(root.Position.X, 0, root.Position.Z) - Vector3.new(foe.position.X, 0, foe.position.Z)).Magnitude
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

local function targetPosition(run, foe): Vector3?
	local climber = target(run, foe)
	if not climber then
		return nil
	end
	local root = Party.root(climber)
	return if root then Vector3.new(root.Position.X, run.world.origin.Y, root.Position.Z) else nil
end

local function latestNoise(run, maxAge: number): Vector3?
	local noise = run.noise
	if noise and os.clock() - noise.at < maxAge then
		return Vector3.new(noise.position.X, run.world.origin.Y, noise.position.Z)
	end
	return nil
end

local function windup(run, foe, length: number, radius: number, color: Color3)
	foe.windup = length
	Spells.fx(run, { t = "warn", p = foe.position, r = radius, d = length, c = color })
end

local function hurtNear(run, at: Vector3, radius: number, source: string)
	for _, climber in run.climbersList do
		local root = Party.root(climber)
		if root and not climber.downed then
			local d = Vector3.new(root.Position.X - at.X, 0, root.Position.Z - at.Z).Magnitude
			if d < radius and math.abs(root.Position.Y - at.Y) < 8 then
				run.Director.hurtClimber(run, climber, 1, source)
			end
		end
	end
end

-- What each kind wants this tick: a direction to walk in (or zero).
local behave = {}

function behave.mote(run, foe, _dt)
	local to = targetPosition(run, foe)
	return if to then flat(to - foe.position) else Vector3.zero
end

function behave.spitter(run, foe, dt)
	local to = targetPosition(run, foe)
	if not to then
		return Vector3.zero
	end
	local delta = to - foe.position
	local dist = flat(delta).Magnitude
	foe.sightCheck -= dt
	if foe.sightCheck <= 0 then
		foe.sightCheck = 0.3
		foe.hasSight = Spells.wallHit(run, Foes.center(foe), to + Vector3.new(0, 3, 0)) == nil
	end
	local move = Vector3.zero
	if foe.hasSight then
		if dist > 5.5 * S then
			move = flat(delta)
		elseif dist < 3.5 * S then
			move = -flat(delta) * 0.5
		end
		if foe.timer <= 0 then
			local origin = Foes.center(foe) + flat(delta) * (foe.radius + 0.6)
			local aim = (to + Vector3.new(0, 2.5, 0) - origin).Unit
			Spells.hostileFan(run, origin, aim, if run.floorNumber > 1 then 3 else 1, 0.32)
			Spells.makeNoise(run, origin, 0.5)
			foe.timer = 2.2
		end
	else
		move = flat(delta)
	end
	return move
end

function behave.charger(run, foe, _dt)
	local to = targetPosition(run, foe)
	if not to then
		return Vector3.zero
	end
	if foe.chargeTime > 0 then
		return Vector3.zero
	end
	if foe.timer <= 0 and foe.windup <= 0 then
		foe.chargeDir = flat(to - foe.position)
		foe.facing = foe.chargeDir
		windup(run, foe, 0.7, 0.75 * S * 2, Color3.fromHex("ed9b77"))
		foe.timer = 3.6
		foe.onWindup = function()
			foe.chargeTime = 0.55
		end
		return Vector3.zero
	end
	return flat(to - foe.position)
end

function behave.snuffer(run, foe, dt)
	-- A moth drawn to flame: it puts out lanterns, then comes for you.
	local burning = {}
	for _, lantern in foe.room.lanterns do
		if lantern.burning then
			table.insert(burning, lantern)
		end
	end
	if #burning == 0 then
		local to = targetPosition(run, foe)
		return if to then flat(to - foe.position) else Vector3.zero
	end
	if not foe.lantern or not foe.lantern.burning then
		local best, bestDist = nil, math.huge
		for _, lantern in burning do
			local dist = (Vector3.new(lantern.position.X, 0, lantern.position.Z) - Vector3.new(foe.position.X, 0, foe.position.Z)).Magnitude
			if dist < bestDist then
				best, bestDist = lantern, dist
			end
		end
		foe.lantern = best
		foe.hover = 0
	end
	local at = foe.lantern.position
	local d = Vector3.new(at.X - foe.position.X, 0, at.Z - foe.position.Z)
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
end

function behave.drip(run, foe, dt)
	if foe.state == "ceiling" then
		local to = latestNoise(run, 2.5) or targetPosition(run, foe)
		if foe.shadow then
			foe.shadow.CFrame = CFrame.new(Vector3.new(foe.position.X, run.world.origin.Y + 0.12, foe.position.Z))
				* CFrame.Angles(0, 0, math.rad(90))
		end
		if not to then
			return Vector3.zero
		end
		local d = flat(to - foe.position)
		local dist = Vector3.new(to.X - foe.position.X, 0, to.Z - foe.position.Z).Magnitude
		if (foe.timer <= 0 and dist < 2.2 * S) or foe.age > 7 then
			foe.state = "falling"
			foe.fall = 0.6
			Spells.fx(run, { t = "warn", p = foe.position, r = 2.2 * S, d = 0.6, c = Color3.fromHex("e8d6a8") })
			return Vector3.zero
		end
		return if dist > 1 then d else Vector3.zero
	elseif foe.state == "falling" then
		foe.fall -= dt
		if foe.shadow then
			foe.shadow.Size = Vector3.new(0.2, foe.radius * (1.6 + foe.fall * 1.6), foe.radius * (1.6 + foe.fall * 1.6))
		end
		if foe.fall <= 0 then
			foe.state = "ground"
			foe.targetable = true
			setVisible(foe, true)
			if foe.shadow then
				foe.shadow:Destroy()
				foe.shadow = nil
			end
			foe.speed *= 0.6
			Spells.fx(run, { t = "ring", p = foe.position, r = 2.2 * S, c = Color3.fromHex("e8d6a8") })
			hurtNear(run, foe.position, 2.2 * S, "a falling drip")
		end
		return Vector3.zero
	end
	return behave.mote(run, foe, dt)
end

function behave.shackled(run, foe, dt)
	foe.slamCooldown -= dt
	local to = targetPosition(run, foe)
	if not to or foe.windup > 0 then
		return Vector3.zero
	end
	local delta = to - foe.position
	if flat(delta).Magnitude < 2.3 * S + foe.radius and foe.slamCooldown <= 0 then
		windup(run, foe, 0.7, 1.7 * S + foe.radius, Color3.fromHex("ed9b77"))
		foe.slamCooldown = 2.6
		foe.onWindup = function()
			Spells.fx(run, { t = "ring", p = foe.position, r = 1.7 * S + foe.radius, c = Color3.fromHex("eaa16f") })
			hurtNear(run, foe.position, 1.7 * S + foe.radius + 1, "the Shackled")
			Spells.makeNoise(run, foe.position, 2)
		end
		return Vector3.zero
	end
	local goal = to
	if foe.post and foe.post.alive then
		local reach = Vector3.new(to.X - foe.post.position.X, 0, to.Z - foe.post.position.Z)
		local leash = 4.2 * S
		if reach.Magnitude > leash then
			goal = foe.post.position + reach.Unit * leash
		end
	end
	local d = Vector3.new(goal.X - foe.position.X, 0, goal.Z - foe.position.Z)
	return if d.Magnitude > 1 then d.Unit else Vector3.zero
end

function behave.shackle_post(_run, _foe, _dt)
	return Vector3.zero
end

-- The Hearth Warden: blind, it hunts by sound. Only a climber standing in
-- its swinging lantern's light can hurt it; elsewhere their spells glance off.
local CONE_ANGLE = math.rad(28)
local CONE_REACH = 8.5 * S
local SLAM_REACH = 2.4 * S

local function swingDir(foe): Vector3
	return Vector3.new(math.sin(foe.swing), 0, math.cos(foe.swing))
end

function Foes.inCone(foe, p: Vector3): boolean
	if foe.lanternBroken then
		return false
	end
	local to = Vector3.new(p.X - foe.position.X, 0, p.Z - foe.position.Z)
	if to.Magnitude > CONE_REACH then
		return false
	end
	if to.Magnitude < foe.radius + 1 then
		return true
	end
	return math.acos(math.clamp(to.Unit:Dot(swingDir(foe)), -1, 1)) < CONE_ANGLE
end

function Foes.setupWarden(run, foe)
	foe.swing = (foe.id % 6)
	foe.swingDirection = 1
	foe.swingFlip = 6
	foe.phase = 1
	foe.lanternHp = 45 * (1 + Config.PARTY_FOE_HEALTH * (#run.climbersList - 1))
	foe.lanternBroken = false
	foe.stunned = 0
	foe.slamCooldown = 2
	foe.summon = 12
	foe.goal = foe.position
	local lantern = ball(foe.model, "WardenLantern", 2.2, Color3.fromHex("ffcb7d"), Enum.Material.Neon, 0)
	local light = Instance.new("SpotLight")
	light.Color = Color3.fromHex("ffc27a")
	light.Brightness = 6
	light.Range = CONE_REACH + 6
	light.Angle = math.deg(CONE_ANGLE) * 2
	light.Face = Enum.NormalId.Front
	light.Shadows = true
	light.Parent = lantern
	local glow = Instance.new("PointLight")
	glow.Color = Color3.fromHex("ffcb7d")
	glow.Range = 10
	glow.Brightness = 1.5
	glow.Parent = lantern
	foe.lantern = lantern
	-- The cone of light drawn on the floor as a fan of faint rays.
	foe.rays = {}
	for i = -2, 2 do
		local ray = box(run.world.foes, "ConeRay", Vector3.new(0.5, 0.1, CONE_REACH), Color3.fromHex("ffcf86"), Enum.Material.Neon, 0.72)
		table.insert(foe.rays, { part = ray, angle = i / 2 * CONE_ANGLE })
	end
	runState:SetAttribute("BossName", "THE HEARTH WARDEN")
	runState:SetAttribute("BossHP", foe.hp)
	runState:SetAttribute("BossMaxHP", foe.maxHp)
end

local function wardenVisuals(run, foe)
	local dir = swingDir(foe)
	local lanternAt = foe.position + dir * 1.7 * S + Vector3.new(0, 1.4 * S, 0)
	foe.lanternPosition = lanternAt
	if foe.lantern then
		foe.lantern.CFrame = CFrame.lookAt(lanternAt, lanternAt + dir + Vector3.new(0, -0.18, 0))
	end
	for _, ray in foe.rays do
		local d = Spells.yaw(dir, ray.angle)
		local mid = foe.position + d * (CONE_REACH / 2) + Vector3.new(0, 0.12, 0)
		ray.part.CFrame = CFrame.lookAt(mid, mid + d)
	end
	run.boss = foe
	foe.lanternShootable = foe.phase == 2 and not foe.lanternBroken
end

function behave.warden(run, foe, dt)
	foe.swing += 0.85 * foe.swingDirection * dt * (if foe.phase == 2 then 1.4 else 1)
	foe.swingFlip -= dt
	if foe.swingFlip <= 0 then
		foe.swingFlip = 6
		foe.swingDirection = -foe.swingDirection
	end
	wardenVisuals(run, foe)
	if foe.phase == 1 and foe.hp <= foe.maxHp * 0.5 then
		foe.phase = 2
		for _, lantern in foe.room.lanterns do
			if lantern.burning then
				run.Director.snuff(run, foe.room, lantern)
			end
		end
		run.Director.announce(run, "The Warden puts out the lanterns", "Shoot the lantern it swings.", Color3.fromHex("e0a18b"))
	end
	if foe.stunned > 0 then
		foe.stunned -= dt
		return Vector3.zero
	end
	foe.slamCooldown -= dt
	foe.summon -= dt
	if foe.summon <= 0 then
		foe.summon = 12
		local count = 0
		for _, other in run.foes do
			if other.alive and other.room == foe.room then
				count += 1
			end
		end
		if count < 8 then
			local side = Spells.yaw(swingDir(foe), math.pi / 2)
			for _, s in { -1, 1 } do
				Foes.spawn(run, "mote", foe.room, foe.position + side * s * 6 + swingDir(foe) * 3, { summoned = true })
			end
		end
	end
	-- Its light shows it a climber; otherwise it follows sound.
	local seen = nil
	for _, climber in run.climbersList do
		local root = Party.root(climber)
		if root and not climber.downed and Foes.inCone(foe, root.Position) then
			seen = Vector3.new(root.Position.X, run.world.origin.Y, root.Position.Z)
			break
		end
	end
	if seen then
		foe.goal = seen
	else
		local noise = latestNoise(run, 3)
		if noise then
			foe.goal = noise
		end
	end
	if foe.windup > 0 then
		return Vector3.zero
	end
	local to = Vector3.new(foe.goal.X - foe.position.X, 0, foe.goal.Z - foe.position.Z)
	if to.Magnitude < SLAM_REACH + foe.radius and foe.slamCooldown <= 0 then
		foe.facing = if to.Magnitude > 0.1 then to.Unit else foe.facing
		windup(run, foe, 0.8, SLAM_REACH + foe.radius, Color3.fromHex("eaa16f"))
		foe.slamCooldown = if foe.lanternBroken then 1.6 else 2.6
		foe.onWindup = function()
			Spells.fx(run, { t = "ring", p = foe.position, r = SLAM_REACH + foe.radius, c = Color3.fromHex("eaa16f") })
			Spells.fx(run, { t = "shake", m = 0.5, p = foe.position })
			hurtNear(run, foe.position, SLAM_REACH + foe.radius + 1, "the Hearth Warden")
			local shots = {}
			for i = 0, 9 do
				table.insert(shots, Spells.yaw(Vector3.new(1, 0, 0), math.pi * 2 * i / 10 + foe.age * 0.3))
			end
			for _, d in shots do
				Spells.hostile(run, Foes.center(foe) + d * (foe.radius + 1), d, 4.5 * S)
			end
		end
		return Vector3.zero
	end
	if to.Magnitude < 2 then
		return Vector3.zero
	end
	return to.Unit
end

-- Only a climber in its light hurts it; stunned, it takes double.
local function damageScale(foe, info): number
	if foe.kind ~= "warden" then
		return 1
	end
	if foe.stunned > 0 then
		return 2
	end
	if foe.lanternBroken or info.cause == "dot" or info.cause == "blast" or info.cause == "reaction" then
		return 1
	end
	local owner = info.owner
	local root = owner and Party.root(owner)
	return if root and Foes.inCone(foe, root.Position) then 1 else 0.15
end

function Foes.hitBossLantern(run, foe, damage: number)
	if not foe.lanternShootable then
		return
	end
	foe.lanternHp -= damage
	Spells.fx(run, { t = "burst", p = foe.lanternPosition, c = Color3.fromHex("ffcb7d"), n = 4 })
	if foe.lanternHp <= 0 then
		foe.lanternBroken = true
		foe.lanternShootable = false
		foe.stunned = 3.5
		if foe.lantern then
			foe.lantern:Destroy()
			foe.lantern = nil
		end
		for _, ray in foe.rays do
			ray.part:Destroy()
		end
		foe.rays = {}
		Spells.fx(run, { t = "burst", p = foe.lanternPosition, c = Color3.fromHex("ffcb7d"), n = 24 })
		Spells.fx(run, { t = "shake", m = 0.6, p = foe.position })
		run.Director.announce(run, "Its lantern shatters", "Stunned for a moment, then blind with rage.", Color3.fromHex("e0a18b"))
	end
end

function Foes.applyStatus(_run, foe, stats, climber)
	if not foe.alive then
		return
	end
	local now = os.clock()
	if (stats.burn or 0) > 0 then
		foe.burnUntil = now + 3
		foe.burnPower = math.max(foe.burnPower, stats.burn * 1.8 * climber.stats.damage)
		foe.dotOwner = climber
		if not foe.fire then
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
		foe.poisonPower = math.max(foe.poisonPower, stats.poison * 2.1 * climber.stats.damage)
		foe.dotOwner = climber
	end
end

local function exposed(foe): boolean
	-- Foes standing in a burning lantern's pool take a quarter more damage.
	local now = os.clock()
	if now < foe.exposedCheck then
		return foe.exposed
	end
	foe.exposedCheck = now + 0.25
	foe.exposed = false
	for _, lantern in foe.room.lanterns do
		if
			lantern.burning
			and Vector3.new(lantern.position.X - foe.position.X, 0, lantern.position.Z - foe.position.Z).Magnitude
				< Config.LANTERN_REACH
		then
			foe.exposed = true
			break
		end
	end
	return foe.exposed
end

function Foes.damage(run, foe, amount: number, info): number
	if not foe.alive or not foe.targetable then
		return 0
	end
	local now = os.clock()
	local dealt = amount * damageScale(foe, info)
	if exposed(foe) then
		dealt *= Config.EXPOSED_DAMAGE
	end
	if foe.brittleUntil > now then
		dealt *= 1.4
	end
	foe.hp -= dealt
	foe.hurtAt = now
	if info.owner then
		foe.lastHitBy = info.owner
	end
	if info.dir and not foe.boss and foe.kind ~= "shackle_post" then
		local push = flat(info.dir) * 9 * (info.knockback or 1) * (if foe.kind == "shackled" then 0.3 else 1)
		foe.knock += push
	end
	local colour = if info.cause == "dot"
		then Color3.fromHex("ffb27a")
		elseif info.crit then Color3.fromHex("ffe27a")
		else Color3.new(1, 1, 1)
	local glancing = foe.kind == "warden" and damageScale(foe, info) < 0.5
	table.insert(
		run.hitQueue,
		{ p = Foes.center(foe) + Vector3.new(0, foe.height / 2, 0), d = math.floor(dealt + 0.5), c = colour, x = info.crit, g = glancing }
	)
	if foe.healthGui then
		foe.healthGui.Enabled = true
		foe.healthFill.Size = UDim2.fromScale(math.clamp(foe.hp / foe.maxHp, 0, 1), 1)
	end
	if foe.body and info.cause ~= "dot" then
		local original = foe.def.color
		foe.body.Color = Color3.new(1, 1, 1)
		task.delay(0.07, function()
			if foe.body and foe.body.Parent then
				foe.body.Color = original
			end
		end)
	end
	if foe.boss then
		runState:SetAttribute("BossHP", math.max(0, foe.hp))
	end
	if foe.hp <= 0 then
		Foes.kill(run, foe, info.owner)
	end
	return dealt
end

function Foes.kill(run, foe, killer)
	if not foe.alive then
		return
	end
	foe.alive = false
	foe.targetable = false
	local at = Foes.center(foe)
	Spells.fx(run, { t = "burst", p = at, c = foe.def.color, n = 12 })
	Spells.makeNoise(run, at, 1.5)
	local credit = killer or foe.lastHitBy
	if foe.kind ~= "shackle_post" and not foe.summoned then
		if credit then
			credit.summary.kills += 1
			Party.stoke(credit)
		end
		run.Loot.foeDrops(run, foe)
	elseif foe.summoned and credit then
		Party.stoke(credit)
	end
	-- Powder Keg: foes you set burning explode when they fall.
	if credit and credit.pairings.powder_keg and foe.burnUntil > os.clock() then
		Spells.blast(run, credit, at, 3 * S, 10 * credit.stats.damage, foe)
	end
	if foe.kind == "shackle_post" and foe.prisoner and foe.prisoner.alive then
		local prisoner = foe.prisoner
		prisoner.post = nil
		prisoner.speed *= 1.5
		if prisoner.chain then
			prisoner.chain:Destroy()
		end
		run.Director.announce(run, "The Shackled breaks free", "", Color3.fromHex("e0a18b"))
	end
	if foe.post and foe.post.alive then
		Foes.kill(run, foe.post, nil)
	end
	if foe.shadow then
		foe.shadow:Destroy()
	end
	if foe.rays then
		for _, ray in foe.rays do
			ray.part:Destroy()
		end
	end
	local model = foe.model
	if model and foe.body then
		TweenService:Create(foe.body, TweenInfo.new(0.18), { Size = foe.body.Size * 0.2, Transparency = 1 }):Play()
		Debris:AddItem(model, 0.2)
	end
	if foe.boss then
		runState:SetAttribute("BossHP", 0)
		run.boss = nil
		run.Director.bossDefeated(run, foe)
	end
end

function Foes.step(run, dt: number)
	local now = os.clock()
	for _, foe in run.foes do
		if not foe.alive then
			continue
		end
		foe.age += dt
		foe.timer -= dt
		-- Burn and poison tick every 0.4 seconds.
		if foe.burnUntil > now or foe.poisonUntil > now then
			foe.dotTick -= dt
			if foe.dotTick <= 0 then
				foe.dotTick = 0.4
				local dot = (if foe.burnUntil > now then foe.burnPower else 0) + (if foe.poisonUntil > now then foe.poisonPower else 0)
				Foes.damage(run, foe, dot * 0.4, { owner = foe.dotOwner, cause = "dot" })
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
		if foe.body then
			local tint = foe.def.color
			if foe.chillUntil > now then
				tint = tint:Lerp(Color3.fromHex("a8e4ff"), 0.5)
			elseif foe.poisonUntil > now then
				tint = tint:Lerp(Color3.fromHex("9fdb8a"), 0.45)
			end
			if foe.body.Color ~= Color3.new(1, 1, 1) then
				foe.body.Color = tint
			end
		end
		local move = Vector3.zero
		if foe.windup > 0 then
			foe.windup -= dt
			if foe.windup <= 0 and foe.onWindup then
				local fn = foe.onWindup
				foe.onWindup = nil
				fn()
			end
		else
			move = behave[foe.kind](run, foe, dt)
		end
		local velocity = move * foe.speed * slow
		if foe.chargeTime > 0 then
			foe.chargeTime -= dt
			velocity = foe.chargeDir * 6.5 * S
		end
		velocity += foe.knock
		foe.knock = foe.knock * math.max(0, 1 - dt * 8)
		if velocity.Magnitude > 0.01 then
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
				end
			end
			if not foe.def.flying then
				for _, pillar in room.pillars do
					local away = Vector3.new(next.X - pillar.position.X, 0, next.Z - pillar.position.Z)
					local need = pillar.radius + foe.radius
					if away.Magnitude < need and away.Magnitude > 0.01 then
						next = Vector3.new(pillar.position.X, next.Y, pillar.position.Z) + away.Unit * need
					end
				end
			end
			foe.position = Vector3.new(next.X, foe.position.Y, next.Z)
			if move.Magnitude > 0.01 and foe.kind ~= "warden" then
				foe.facing = foe.facing:Lerp(move, math.min(1, dt * 8))
			end
		end
		if foe.kind == "warden" then
			foe.facing = foe.facing:Lerp(swingDir(foe), math.min(1, dt * 3))
		end
		-- Touch damage.
		if foe.def.contact and foe.targetable and now > foe.graceUntil then
			for _, climber in run.climbersList do
				local root = Party.root(climber)
				if root and not climber.downed then
					local d = Vector3.new(root.Position.X - foe.position.X, 0, root.Position.Z - foe.position.Z).Magnitude
					if d < foe.radius + 1.4 and math.abs(root.Position.Y - Foes.center(foe).Y) < foe.height / 2 + 3 then
						run.Director.hurtClimber(run, climber, 1, foe.kind)
					end
				end
			end
		end
		place(foe)
	end
	-- Keep foes from stacking into one blob.
	local list = run.foes
	for i = 1, #list do
		local a = list[i]
		if a.alive and a.kind ~= "shackle_post" and not a.boss then
			for j = i + 1, #list do
				local b = list[j]
				if b.alive and b.kind ~= "shackle_post" and not b.boss then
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
	local kept = {}
	for _, foe in run.foes do
		if foe.alive then
			table.insert(kept, foe)
		end
	end
	run.foes = kept
end

-- Rolls an encounter for a room from the floor's roster.
function Foes.spawnEncounter(run, room)
	local floor = run.world.floor
	local rng = Rng.derive("encounter", run.seed, run.floorNumber, room.id)
	local party = math.max(1, #run.climbersList)
	if room.plan.type == "boss" then
		local at = room.center
		Foes.spawn(run, floor.boss.kind, room, at, nil)
		return
	end
	local count = math.floor((3 + 2.2 * #room.plan.cells) * (1 + Config.PARTY_FOE_COUNT * (party - 1)) + 0.5)
	local counts = {}
	local positions = {}
	for _ = 1, count do
		local entry = rng:weighted(floor.roster, function(e)
			return if (counts[e.kind] or 0) < e.cap then e.weight else 0
		end)
		if not entry then
			break
		end
		counts[entry.kind] = (counts[entry.kind] or 0) + 1
		-- Not right on top of anyone.
		local spot = room.anchor
		for _ = 1, 12 do
			spot = WorldBuilder.randomPoint(run.world, room, rng, 6)
			local clear = true
			for _, climber in run.climbersList do
				local root = Party.root(climber)
				if root and Vector3.new(root.Position.X - spot.X, 0, root.Position.Z - spot.Z).Magnitude < 20 then
					clear = false
				end
			end
			for _, other in positions do
				if (other - spot).Magnitude < 5 then
					clear = false
				end
			end
			if clear then
				break
			end
		end
		table.insert(positions, spot)
		Foes.spawn(run, entry.kind, room, spot, nil)
	end
end

function Foes.clearAll(run)
	for _, foe in run.foes do
		foe.alive = false
		if foe.model then
			foe.model:Destroy()
		end
		if foe.shadow then
			foe.shadow:Destroy()
		end
		if foe.rays then
			for _, ray in foe.rays do
				ray.part:Destroy()
			end
		end
	end
	run.foes = {}
	run.boss = nil
end

function Foes.aliveIn(run, room): number
	local count = 0
	for _, foe in run.foes do
		if foe.alive and foe.room == room then
			count += 1
		end
	end
	return count
end

return Foes
