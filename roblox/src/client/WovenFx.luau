--!nonstrict
-- Draws living spellbooks in the world: every book's own heart, moons,
-- trail and impact (Shared/Woven's look line), flown along the same path
-- the server flies it (Shared/Flight). Like SpellFx, it only shows what
-- the server says happened.
--
-- The more spells are in the air the fewer parts each is made of, so four
-- climbers in one room stay smooth on a phone.

local Debris = game:GetService("Debris")
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Config = require(Shared.Config)
local Flight = require(Shared.Flight)
local Forge = require(Shared.Forge)
local Net = require(Shared.Net)

local Sounds = require(script.Parent.Sounds)
local SpellFx = require(script.Parent.SpellFx)

local WovenFx = {}

local player = Players.LocalPlayer
local runState = game:GetService("ReplicatedStorage"):WaitForChild("RunState")

local S = Config.STUDS_PER_METRE
local TAU = math.pi * 2
local WHITE = Color3.new(1, 1, 1)
local HAND = Vector3.new(0, 1.4, 0)
-- As in server/Run/Weaving.
local ORBIT = 1.7 * S
local ORBIT_SPEED = 7
local SEEK = 9 * S
local BIG = 1.3 -- studs

local shots = {} -- id -> visual
WovenFx.shots = shots
local flying = 0
local circles = {} -- halos of beams and eruptions, waiting to fly
local grounds = {} -- id -> { part, ... }

local part = SpellFx.part

-- Books by id: rebuilding one is quick, but not once a shot.
local books: { [string]: any } = {}
local known = 0
local function bookOf(id: any): any
	if type(id) ~= "string" or id == "" then
		return nil
	end
	local book = books[id]
	if book == nil then
		if known > 60 then
			books, known = {}, 0
		end
		book = Forge.lookup(id) or false
		books[id] = book
		known += 1
	end
	return book or nil
end

local function bookHeldBy(userId: number?): any
	local owner = userId and Players:GetPlayerByUserId(userId)
	local book = owner and bookOf(owner:GetAttribute("Book"))
	return if book and book.lines then book else nil
end

local function handOf(userId: number?): Vector3?
	local owner = userId and Players:GetPlayerByUserId(userId)
	local root = owner and owner.Character and owner.Character:FindFirstChild("HumanoidRootPart")
	return if root then root.Position + HAND else nil
end

-- 3: everything. 2: no moons. 1: the heart alone.
local function detail(): number
	local many = flying * (if UserInputService.TouchEnabled then 2 else 1)
	return if many < 16 then 3 elseif many < 44 then 2 else 1
end

-- Hearts --------------------------------------------------------------------------

local function ball(size: number, color: Color3): BasePart
	local p = part("Spell", Vector3.one * size, color)
	p.Shape = Enum.PartType.Ball
	return p
end

-- A part of a visual and where it sits: `turn` spins it about the flight.
local function piece(v, p: BasePart, at: CFrame, turns: boolean?)
	table.insert(v.pieces, { part = p, at = at, turns = turns })
	return p
end

local CORES = {}
function CORES.ball(v, r: number, color: Color3)
	piece(v, ball(r * 1.9, color), CFrame.identity)
end
function CORES.diamond(v, r: number, color: Color3)
	local tilt = CFrame.Angles(math.rad(45), 0, math.rad(35))
	piece(v, part("Spell", Vector3.one * r * 1.45, color), tilt, true)
end
function CORES.needle(v, r: number, color: Color3)
	piece(v, part("Spell", Vector3.new(r * 0.75, r * 0.75, r * 1.2 + math.min(r * 2.4, 2)), color), CFrame.identity, true)
end
function CORES.disc(v, r: number, color: Color3)
	local p = part("Spell", Vector3.new(r * 0.45, r * 2.5, r * 2.5), color)
	p.Shape = Enum.PartType.Cylinder
	piece(v, p, CFrame.Angles(0, 0, math.rad(90)))
end
function CORES.star(v, r: number, color: Color3, level: number)
	piece(v, part("Spell", Vector3.new(r * 0.5, r * 2.9, r * 0.5), color), CFrame.identity, true)
	if level > 1 then
		piece(v, part("Spell", Vector3.new(r * 2.9, r * 0.5, r * 0.5), color), CFrame.identity, true)
	end
end
function CORES.crescent(v, r: number, color: Color3, level: number)
	piece(v, part("Spell", Vector3.new(r * 1.6, r * 0.5, r * 0.7), color), CFrame.new(0, 0, -r * 0.5))
	if level > 1 then
		for _, side in { -1, 1 } do
			local at = CFrame.new(side * r * 1.15, 0, r * 0.1) * CFrame.Angles(0, -side * math.rad(52), 0)
			piece(v, part("Spell", Vector3.new(r * 1.2, r * 0.4, r * 0.5), color), at)
		end
	end
end

-- A blade is a wide bent edge across its flight, whatever its heart.
local function edge(v, half: number, color: Color3, level: number)
	piece(v, part("Spell", Vector3.new(half * 0.9, 0.35, 1), color), CFrame.new(0, 0, -0.6))
	for _, side in { -1, 1 } do
		local at = CFrame.new(side * half * 0.68, 0, 0.1) * CFrame.Angles(0, -side * math.rad(30), 0)
		piece(v, part("Spell", Vector3.new(half * 0.72, 0.28, 0.7), color), at)
	end
	if level > 1 then
		piece(v, part("Spell", Vector3.new(half * 0.7, 0.2, 0.3), WHITE), CFrame.new(0, 0.1, -1.1))
	end
end

local function motes(p: BasePart, color: Color3, props: { [string]: any })
	local e = Instance.new("ParticleEmitter")
	e.Color = ColorSequence.new(color)
	e.LightEmission = 1
	e.LockedToPart = false
	for k, value in props do
		e[k] = value
	end
	e.Parent = p
end

local function streak(p: BasePart, wide: number, time: number, color: Color3, level: boolean?): Trail
	local a0, a1 = Instance.new("Attachment"), Instance.new("Attachment")
	local across = if level then Vector3.xAxis else Vector3.yAxis
	a0.Position = across * wide / 2
	a1.Position = across * -wide / 2
	a0.Parent, a1.Parent = p, p
	local trail = Instance.new("Trail")
	trail.Attachment0 = a0
	trail.Attachment1 = a1
	trail.Color = ColorSequence.new(color)
	trail.LightEmission = 1
	trail.Lifetime = time
	trail.Transparency = NumberSequence.new(0.25, 1)
	trail.WidthScale = NumberSequence.new(1, 0)
	trail.FaceCamera = not level
	trail.Parent = p
	return trail
end

local TRAILS = {}
function TRAILS.ribbon(p, r: number, color: Color3)
	streak(p, r * 1.7, 0.4, color)
end
function TRAILS.thread(p, r: number, color: Color3)
	streak(p, math.max(0.12, r * 0.35), 0.75, color:Lerp(WHITE, 0.35))
end
function TRAILS.beads(p, r: number, color: Color3)
	motes(p, color, {
		Rate = 16,
		Speed = NumberRange.new(0, 0),
		Lifetime = NumberRange.new(0.45, 0.5),
		Size = NumberSequence.new(r * 0.9, 0),
	})
end
function TRAILS.wisps(p, r: number, color: Color3)
	motes(p, color:Lerp(WHITE, 0.2), {
		Rate = 22,
		Speed = NumberRange.new(1, 3),
		SpreadAngle = Vector2.new(180, 180),
		Lifetime = NumberRange.new(0.3, 0.6),
		Size = NumberSequence.new(r * 0.6, 0),
		Transparency = NumberSequence.new(0.1, 1),
	})
end
function TRAILS.smoke(p, r: number, color: Color3)
	motes(p, color, {
		Rate = 14,
		Speed = NumberRange.new(0.3, 1),
		SpreadAngle = Vector2.new(180, 180),
		Lifetime = NumberRange.new(0.4, 0.7),
		LightEmission = 0.3,
		Size = NumberSequence.new(r * 1.1, r * 2),
		Transparency = NumberSequence.new(0.55, 1),
	})
end

-- One spell of a book, at a place. `half` is a blade's half width.
local function build(book, color: Color3, r: number, half: number?, owner: number?): any
	local look, level = book.lines.look, detail()
	local v = { pieces = {}, look = look, r = r, age = 0, color = color, turn = math.random() * TAU }
	if half then
		edge(v, half, color, level)
	elseif r > BIG then
		-- A heavy orb is a shell around a small light, so it never hides the
		-- room, or its caster, behind it.
		piece(v, ball(r * 0.8, color:Lerp(WHITE, 0.4)), CFrame.identity)
		CORES[look.core](v, r * 0.85, color, level)
		for i = 2, #v.pieces do
			v.pieces[i].part.Transparency = 0.6
		end
	else
		CORES[look.core](v, r, color, level)
	end
	local heart = v.pieces[1].part
	if level > 1 and look.ring and not half then
		local ring = part("Halo", Vector3.new(0.12, r * 4.2, r * 4.2), color)
		ring.Shape = Enum.PartType.Cylinder
		ring.Transparency = 0.72
		piece(v, ring, CFrame.Angles(0, 0, math.rad(90)) * CFrame.Angles(0, math.rad(18), 0))
	end
	if level > 2 then
		v.moons = {}
		for _ = 1, look.moons do
			table.insert(v.moons, ball(math.max(0.25, r * 0.55), color:Lerp(WHITE, 0.45)))
		end
	end
	v.skin = SpellFx.wornLook(owner, "skin")
	if v.skin then
		-- What a player wears comes before what their book would do.
		SpellFx.dressShot(heart, streak(heart, r, 0.2, color), color, v.skin, r)
	elseif level > 1 then
		TRAILS[look.trail](heart, if half then half * 0.5 else r, color)
	else
		streak(heart, r, 0.16, color)
	end
	v.lit = SpellFx.light(heart, color, 9)
	flying += 1
	return v
end

local moving, places = {}, {}
local function place(v, pos: Vector3, dir: Vector3)
	v.pos = pos
	local base = CFrame.lookAt(pos, pos + (if dir.Magnitude > 0.01 then dir else Vector3.zAxis))
	local roll = v.turn + v.age * v.look.spin
	for _, one in v.pieces do
		table.insert(moving, one.part)
		table.insert(places, if one.turns then base * CFrame.Angles(0, 0, roll) * one.at else base * one.at)
	end
	if v.moons then
		local far = v.look.moonRadius * v.r * 1.6 * (1 + v.look.pulse * math.sin(v.age * 9))
		for i, moon in v.moons do
			local a = roll + i / #v.moons * TAU
			table.insert(moving, moon)
			table.insert(places, base * CFrame.new(math.cos(a) * far, math.sin(a) * far, 0))
		end
	end
end

local function settle()
	if #moving > 0 then
		Workspace:BulkMoveTo(moving, places, Enum.BulkMoveMode.FireCFrameChanged)
		table.clear(moving)
		table.clear(places)
	end
end

local function drop(v)
	if v.gone then
		return
	end
	v.gone = true
	flying -= 1
	SpellFx.unlight(v.lit)
	for _, one in v.pieces do
		one.part:Destroy()
	end
	for _, moon in v.moons or {} do
		moon:Destroy()
	end
end

-- Impacts --------------------------------------------------------------------------

local function flyOut(p: BasePart, from: CFrame, to: CFrame, time: number, goal: { [string]: any }?)
	p.CFrame = from
	local all = goal or {}
	all.CFrame = to
	all.Transparency = 1
	TweenService:Create(p, TweenInfo.new(time, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), all):Play()
	Debris:AddItem(p, time + 0.05)
end

local IMPACTS = {}
function IMPACTS.ring(at: Vector3, size: number, color: Color3)
	SpellFx.ring(at - Vector3.new(0, 0.4, 0), size * 1.5, color, 0.28)
end
function IMPACTS.rays(at: Vector3, size: number, color: Color3)
	local start = math.random() * TAU
	for i = 1, 5 do
		local a = start + i / 5 * TAU
		local d = Vector3.new(math.cos(a), 0.35, math.sin(a)).Unit
		local ray = part("Ray", Vector3.new(0.16, 0.16, size * 0.7), color)
		flyOut(ray, CFrame.lookAt(at + d * size * 0.4, at + d * 9), CFrame.lookAt(at + d * size * 1.5, at + d * 9), 0.24, {
			Size = Vector3.new(0.05, 0.05, size * 1.2),
		})
	end
end
function IMPACTS.petals(at: Vector3, size: number, color: Color3)
	for i = 1, 5 do
		local a = i / 5 * TAU
		local petal = part("Petal", Vector3.new(0.14, size * 0.4, size * 0.4), color)
		petal.Shape = Enum.PartType.Cylinder
		local lie = CFrame.Angles(0, -a, math.rad(70))
		local d = Vector3.new(math.cos(a), 0.1, math.sin(a))
		flyOut(petal, CFrame.new(at + d * size * 0.3) * lie, CFrame.new(at + d * size) * lie, 0.4, {
			Size = Vector3.new(0.14, size, size),
		})
	end
end
function IMPACTS.shards(at: Vector3, size: number, color: Color3)
	for i = 1, 5 do
		local a = i / 5 * TAU + 0.4
		local d = Vector3.new(math.cos(a), 0.5 + (i % 3) * 0.3, math.sin(a))
		local shard = part("Shard", Vector3.new(0.18, size * 0.45, 0.3), color:Lerp(WHITE, (i % 3) * 0.25))
		flyOut(
			shard,
			CFrame.new(at) * CFrame.Angles(a, a * 2, 0),
			CFrame.new(at + d * size * 1.2 - Vector3.new(0, 0.8, 0)) * CFrame.Angles(a + 3, a * 2 + 2, 1),
			0.4
		)
	end
end

local impactAt = 0
local function impact(look, at: Vector3, size: number, color: Color3, skin)
	SpellFx.burst(at, color, 3, 0.45)
	if skin then
		SpellFx.impact(at, color, skin)
		return
	end
	-- A great many end at once: the burst is enough for most of them.
	if detail() < 3 and os.clock() - impactAt < 0.05 then
		return
	end
	impactAt = os.clock()
	IMPACTS[look.impact](at, math.clamp(size, 1.4, 6), color)
end

-- Shots -----------------------------------------------------------------------------

local function castSound(name: string, owner: number?, at: Vector3)
	local pitch = 0.95 + math.random() * 0.12
	if owner == player.UserId then
		Sounds.play(name, 1, pitch)
	else
		Sounds.at(name, at, 0.8, pitch)
	end
end

local function addShots(message)
	local book = bookOf(message.id)
	if not book or not book.lines then
		return
	end
	local bends = message.pt
	local path = Flight.with(book.lines.path, bends[1], bends[2], bends[3])
	for _, entry in message.shots do
		local id, pos, dir, mirror, wait, orbit = entry[1], entry[2], entry[3], entry[4], entry[5], entry[6]
		shots[id] = {
			id = id,
			book = book,
			owner = message.o,
			color = message.c,
			radius = message.r,
			homing = message.h or 0,
			bounce = message.b or 0,
			linger = message.lg,
			swell = message.sw,
			wait = if wait > 0 then wait else nil,
			orbit = orbit or nil,
			-- What Flight flies.
			pos = pos,
			dir = dir,
			age = 0,
			life = message.l,
			speed = message.sp,
			path = path,
			mirror = mirror,
			side = 0,
			low = message.y,
			-- A foe casting a climber's book: where it came from.
			foe = message.foe,
			home = message.hm,
		}
	end
	castSound(`cast_{message.e}`, message.o, message.shots[1][2])
end

-- Every foe's ember has the same dark rim, so a book turned against its
-- owner never looks like one of the party's.
local function rim(v, r: number)
	local dark = ball(r * 2.3, Color3.fromHex("2a0d0a"))
	dark.Material = Enum.Material.SmoothPlastic
	dark.Transparency = 0.45
	piece(v, dark, CFrame.identity)
end

local function endShot(shot, burst: boolean)
	shots[shot.id] = nil
	if shot.visual then
		if burst then
			impact(shot.book.lines.look, shot.pos, shot.radius * 2.4, shot.color, shot.visual.skin)
		end
		drop(shot.visual)
		shot.visual = nil
	end
end

-- A spell that swells as it flies, a step at a time.
local function grow(v, scale: number)
	if v.scale == scale then
		return
	end
	v.scale = scale
	for _, one in v.pieces do
		one.size = one.size or one.part.Size
		one.away = one.away or one.at.Position
		one.part.Size = one.size * scale
		one.at = one.at.Rotation + one.away * scale
	end
end

-- A spell that has flown through lantern light and carries some with it.
local LIT = Color3.fromHex("ffe6a8")
local function brighten(v)
	for _, one in v.pieces do
		one.part.Color = LIT
	end
end

local function show(shot)
	local v = shot.visual
	if not v then
		local half = if shot.book.lines.body.id == "blade" then shot.radius else nil
		v = build(shot.book, shot.color, if half then 0.5 else math.max(shot.radius * 1.1, 0.7), half, shot.owner)
		shot.visual = v
		if shot.foe then
			rim(v, math.max(shot.radius, 0.7))
		end
		if shot.bright then
			brighten(v)
		end
	end
	if shot.swell and not shot.wait then
		grow(v, 1 + (shot.swell - 1) * math.floor(math.min(1, shot.age / shot.life) * 6) / 6)
	end
	place(v, shot.pos, shot.dir)
end

local function nearestFoe(at: Vector3, bodies: { BasePart }): Vector3?
	local best, near = nil, SEEK
	for _, body in bodies do
		local d = (body.Position - at).Magnitude
		if d < near then
			best, near = body.Position, d
		end
	end
	return best
end

local function stepShot(shot, dt: number, cast, wind: Vector3?, bodies: () -> { BasePart })
	if shot.visual then
		shot.visual.age += dt
	end
	if shot.held then
		shot.held -= dt
		if shot.held <= 0 then
			shot.held = nil
		end
		if shot.visual then
			show(shot)
		end
		return
	end
	if shot.wait then
		shot.wait -= dt
		if shot.orbit then
			-- Circling its caster until the server lets it go.
			local at = handOf(shot.owner)
			if at then
				shot.orbit += dt * ORBIT_SPEED
				local d = Vector3.new(math.cos(shot.orbit), 0, math.sin(shot.orbit))
				shot.pos = at + d * ORBIT
				shot.dir = Vector3.new(-d.Z, 0, d.X)
				show(shot)
			end
			if shot.wait < -1 then
				endShot(shot, false)
			end
		elseif shot.wait <= 0 then
			shot.wait = nil
		end
		return
	end
	if shot.over then
		-- It is done here; the server says so any moment.
		shot.over += dt
		if shot.over > 0.35 then
			endShot(shot, false)
		elseif shot.visual then
			show(shot)
		end
		return
	end
	if shot.hanging then
		shot.hanging -= dt
		if shot.hanging <= 0 then
			shot.over = 0
		end
		show(shot)
		return
	end
	local home = if Flight.goesHome(shot.path) and not shot.straight then shot.home or handOf(shot.owner) else nil
	local target = if shot.homing > 0 then nearestFoe(shot.pos, bodies()) else nil
	local from = shot.pos
	local to = Flight.fly(shot, dt, home, target, shot.homing)
	if wind then
		to += wind * dt
	end
	local wall = cast(from, to)
	if wall then
		if shot.bounce > 0 and math.abs(wall.Normal.Y) < 0.7 then
			shot.bounce -= 1
			local n = wall.Normal
			local d = shot.dir - 2 * shot.dir:Dot(n) * n
			shot.dir = Vector3.new(d.X, d.Y * 0.5, d.Z).Unit
			shot.age *= 0.55
			to = wall.Position + n * 0.3
		else
			shot.pos = wall.Position
			endShot(shot, true)
			return
		end
	end
	shot.pos = to
	show(shot)
	if shot.age >= shot.life then
		if shot.linger then
			shot.hanging = 1.7
		else
			shot.over = 0
		end
	end
end

-- Beams -----------------------------------------------------------------------------

local beamAt = 0
local function drawBeam(message)
	local points = message.pts
	if #points < 2 then
		return
	end
	local book = if message.b then bookOf(message.b) else bookHeldBy(message.o)
	local look = if book then book.lines.look else nil
	local style = if look then look.trail else "ribbon"
	local color, wide = message.c, message.w * 1.1
	-- A bent beam comes as many points: a dozen straight pieces are enough.
	local pick = math.max(1, math.ceil((#points - 1) / (if detail() > 1 then 12 else 7)))
	local kept = { points[1] }
	for i = 1 + pick, #points - 1, pick do
		table.insert(kept, points[i])
	end
	table.insert(kept, points[#points])
	local fade = if style == "smoke" then 0.34 elseif style == "thread" then 0.24 else 0.18
	for i = 2, #kept do
		local a, b = kept[i - 1], kept[i]
		local long = (b - a).Magnitude
		if long < 0.05 then
			continue
		end
		local size, thin
		if style == "thread" then
			size, thin = Vector3.new(wide * 0.4, wide * 0.4, long), Vector3.new(0.04, 0.04, long)
		elseif style == "ribbon" then
			size, thin = Vector3.new(wide * 1.5, wide * 0.3, long), Vector3.new(wide * 0.2, 0.04, long)
		else
			size, thin = Vector3.new(wide, wide, long), Vector3.new(wide * 0.15, wide * 0.15, long)
		end
		local at = CFrame.lookAt((a + b) / 2, b)
		local ray = part("Beam", size, color)
		if style == "smoke" then
			ray.Transparency = 0.35
			thin = Vector3.new(wide * 1.3, wide * 1.3, long)
		end
		flyOut(ray, at, at, fade, { Size = thin })
		if style == "wisps" or style == "thread" then
			local core = part("BeamCore", Vector3.new(wide * 0.3, wide * 0.3, long), WHITE)
			flyOut(core, at, at, fade * 0.8)
		end
	end
	if style == "beads" then
		-- Beads strung along it.
		local total = 0
		for i = 2, #kept do
			total += (kept[i] - kept[i - 1]).Magnitude
		end
		local step, left = math.max(2.4, total / 12), 0
		for i = 2, #kept do
			local long = (kept[i] - kept[i - 1]).Magnitude
			while left < long do
				local bead = ball(wide * 1.9, color:Lerp(WHITE, 0.3))
				local at = CFrame.new(kept[i - 1]:Lerp(kept[i], left / long))
				flyOut(bead, at, at, 0.26, { Size = Vector3.one * wide * 0.4 })
				left += step
			end
			left -= long
		end
	end
	local skin = SpellFx.wornLook(message.o, "skin")
	if look then
		impact(look, kept[#kept], message.w * 3, color, skin)
	else
		SpellFx.burst(kept[#kept], color, 3, 0.45)
	end
	if os.clock() - beamAt > 0.03 then
		beamAt = os.clock()
		castSound("ray", message.o, kept[1])
	end
end

-- Eruptions, falls, mines and pools ----------------------------------------------------

local function flatDisc(at: Vector3, radius: number, color: Color3, transparency: number): BasePart
	local p = part("Mark", Vector3.new(0.12, radius * 2, radius * 2), color)
	p.Shape = Enum.PartType.Cylinder
	p.Transparency = transparency
	p.CFrame = CFrame.new(at + Vector3.new(0, 0.12, 0)) * CFrame.Angles(0, 0, math.rad(90))
	return p
end

-- An eruption in the shape of its book's heart. False if there is none.
function WovenFx.rise(fx): boolean
	local book = bookHeldBy(fx.u)
	if not book then
		return false
	end
	local core, r, at, color = book.lines.look.core, fx.r, fx.p, fx.c
	local up = Vector3.yAxis
	if core == "needle" or core == "star" then
		-- Spikes, straight up or fanned.
		for i = 1, 5 do
			local a = i / 5 * TAU
			local out = Vector3.new(math.cos(a), 0, math.sin(a))
			local lean = (up + out * (if core == "star" then 0.8 else 0.12)).Unit
			local foot = at + out * r * 0.45
			local spike = part("Rise", Vector3.new(r * 0.22, r * 0.22, r), color)
			flyOut(spike, CFrame.lookAt(foot, foot + lean), CFrame.lookAt(foot + lean * r * 1.6, foot + lean * r * 4), 0.36, {
				Size = Vector3.new(0.1, 0.1, r * 2.6),
			})
		end
	elseif core == "disc" then
		for i = 0, 2 do
			local ring = flatDisc(at, r * (1 - i * 0.22), color, 0.25 + i * 0.1)
			flyOut(ring, ring.CFrame, ring.CFrame + up * (2.5 + i * 2.6), 0.34 + i * 0.06)
		end
	elseif core == "diamond" then
		local tilt = CFrame.Angles(math.rad(45), 0, math.rad(35))
		local stone = part("Rise", Vector3.one * r * 0.9, color)
		flyOut(stone, CFrame.new(at) * tilt, CFrame.new(at + up * r * 1.6) * CFrame.Angles(0, 1.6, 0) * tilt, 0.4, {
			Size = Vector3.one * r * 1.3,
		})
		SpellFx.ring(at, r, color, 0.3)
	elseif core == "crescent" then
		for i = 1, 3 do
			local a = i / 3 * TAU
			local d = Vector3.new(math.cos(a), 0, math.sin(a))
			local fin = part("Rise", Vector3.new(r * 0.12, r * 1.1, r * 0.45), color)
			local from = CFrame.lookAt(at + d * r * 0.4, at + d * r)
			flyOut(fin, from, from * CFrame.Angles(0, 1.8, 0) + up * r * 1.3, 0.38, { Size = Vector3.new(0.06, r * 2, r * 0.3) })
		end
	else
		local column = part("Rise", Vector3.new(1, r * 2, r * 2), color)
		column.Shape = Enum.PartType.Cylinder
		column.Transparency = 0.25
		local lie = CFrame.Angles(0, 0, math.rad(90))
		flyOut(column, CFrame.new(at + up * 0.5) * lie, CFrame.new(at + up * 7) * lie, 0.35, { Size = Vector3.new(14, r * 1.4, r * 1.4) })
	end
	return true
end

-- A spell on its way down onto its mark.
local falling = {}
local FALL_TIME = 0.42
local FALL_FROM = 19

local function fall(fx)
	local mark = flatDisc(fx.p, fx.r, fx.c, 0.78)
	Debris:AddItem(mark, fx.d + 0.05)
	local middle = flatDisc(fx.p, fx.r * 0.2, fx.c, 0.5)
	TweenService:Create(middle, TweenInfo.new(fx.d, Enum.EasingStyle.Linear), { Size = Vector3.new(0.13, fx.r * 2, fx.r * 2) }):Play()
	Debris:AddItem(middle, fx.d + 0.05)
	local book = bookHeldBy(fx.u)
	if book then
		table.insert(falling, { book = book, at = fx.p, left = fx.d, color = fx.c, r = math.clamp(fx.r * 0.32, 0.5, 2), owner = fx.u })
	end
end

local function land(fx)
	local book = bookHeldBy(fx.u)
	SpellFx.ring(fx.p, fx.r, fx.c, 0.3)
	if book then
		impact(book.lines.look, fx.p + Vector3.new(0, 0.6, 0), fx.r, fx.c, SpellFx.wornLook(fx.u, "skin"))
	else
		SpellFx.burst(fx.p + Vector3.new(0, 1, 0), fx.c, 8)
	end
	if fx.e then
		Sounds.at(`rise_{fx.e}`, fx.p, 0.8, 1.05 + math.random() * 0.12)
	end
end

local function lay(fx)
	local mine = fx.t == "mine"
	local disc = flatDisc(fx.p, fx.r * (if mine then 0.7 else 1), fx.c, if mine then 0.82 else 0.6)
	local parts = { disc }
	if mine then
		local stone = part("Mine", Vector3.one * 0.8, fx.c)
		stone.CFrame = CFrame.new(fx.p + Vector3.new(0, 0.6, 0)) * CFrame.Angles(math.rad(45), 0, math.rad(35))
		TweenService
			:Create(stone, TweenInfo.new(0.45, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut, -1, true), { Size = Vector3.one * 1.1 })
			:Play()
		table.insert(parts, stone)
	else
		TweenService:Create(disc, TweenInfo.new(fx.d, Enum.EasingStyle.Quad, Enum.EasingDirection.In), { Transparency = 0.95 }):Play()
	end
	grounds[fx.n] = parts
	for _, p in parts do
		Debris:AddItem(p, fx.d + 0.3)
	end
	task.delay(fx.d + 0.3, function()
		if grounds[fx.n] == parts then
			grounds[fx.n] = nil
		end
	end)
end

local function gone(fx)
	for _, p in grounds[fx.n] or {} do
		p:Destroy()
	end
	grounds[fx.n] = nil
end

local function pull(fx)
	local disc = flatDisc(fx.p, fx.r, fx.c, 0.75)
	flyOut(disc, disc.CFrame, disc.CFrame, 0.35, { Size = Vector3.new(0.12, 0.6, 0.6) })
	disc.Transparency = 0.5
	for i = 1, 4 do
		local a = i / 4 * TAU
		local d = Vector3.new(math.cos(a), 0, math.sin(a))
		local from = fx.p + d * fx.r + Vector3.new(0, 1.4, 0)
		local bit = part("Pull", Vector3.new(0.18, 0.18, fx.r * 0.4), fx.c)
		flyOut(bit, CFrame.lookAt(from, fx.p), CFrame.lookAt(fx.p + d * 0.6 + Vector3.new(0, 1.4, 0), fx.p), 0.3)
	end
end

local FX = { fall = fall, land = land, mine = lay, pool = lay, gone = gone, pull = pull }
function FX.circle(fx)
	local book = bookHeldBy(fx.u)
	if book then
		table.insert(circles, { book = book, owner = fx.u, a = fx.a, left = fx.d, r = fx.r, color = fx.c })
	end
end

local rayParams = RaycastParams.new()
rayParams.FilterType = Enum.RaycastFilterType.Include

function WovenFx.step(dt: number)
	if next(shots) ~= nil then
		local wind = runState:GetAttribute("Wind")
		if typeof(wind) ~= "Vector3" or wind.Magnitude < 0.01 then
			wind = nil
		end
		local run = Workspace:FindFirstChild("Run")
		local geometry = run and run:FindFirstChild("Geometry")
		if geometry then
			rayParams.FilterDescendantsInstances = { geometry }
		end
		local function cast(from: Vector3, to: Vector3)
			return if geometry then Workspace:Raycast(from, to - from, rayParams) else nil
		end
		local found
		local function bodies()
			found = found or SpellFx.foeBodies()
			return found
		end
		for _, shot in table.clone(shots) do
			stepShot(shot, dt, cast, wind, bodies)
		end
	end
	for i = #circles, 1, -1 do
		local c = circles[i]
		c.left -= dt
		c.a += dt * ORBIT_SPEED
		local at = handOf(c.owner)
		if c.left <= 0 or not at then
			if c.visual then
				drop(c.visual)
			end
			table.remove(circles, i)
		else
			c.visual = c.visual or build(c.book, c.color, 0.6, nil, c.owner)
			c.visual.age += dt
			local d = Vector3.new(math.cos(c.a), 0, math.sin(c.a))
			place(c.visual, at + d * c.r, Vector3.new(-d.Z, 0, d.X))
		end
	end
	for i = #falling, 1, -1 do
		local f = falling[i]
		f.left -= dt
		if f.left <= 0 then
			if f.visual then
				drop(f.visual)
			end
			table.remove(falling, i)
		elseif f.left < FALL_TIME then
			f.visual = f.visual or build(f.book, f.color, f.r, nil, f.owner)
			f.visual.age += dt
			local u = f.left / FALL_TIME
			-- From behind and above, slanting in.
			place(f.visual, f.at + Vector3.new(u * 3, 0.4 + u * FALL_FROM, u * 3), Vector3.new(-3, -FALL_FROM, -3))
		end
	end
	settle()
end

function WovenFx.onSpell(message)
	if message.k == "w" then
		addShots(message)
	elseif message.k == "beam" then
		drawBeam(message)
	elseif message.k == "go" then
		local shot = shots[message.id]
		if shot then
			shot.pos = message.p
			shot.dir = message.d
			shot.wait, shot.orbit, shot.over = nil, nil, nil
			shot.age = 0
			shot.side = 0
			if message.s then
				shot.life = message.s
				shot.straight = true
			end
			shot.life = message.l or shot.life
		end
	elseif message.k == "bright" then
		for _, id in message.ids do
			local shot = shots[id]
			if shot then
				shot.bright = true
				if shot.visual then
					brighten(shot.visual)
				end
			end
		end
	elseif message.k == "hold" then
		for _, id in message.ids do
			if shots[id] then
				shots[id].held = message.d
			end
		end
	end
end

function WovenFx.onFx(fx)
	local draw = FX[fx.t]
	if draw then
		draw(fx)
	end
end

function WovenFx.onEnd(ids: { number })
	for _, id in ids do
		if shots[id] then
			endShot(shots[id], true)
		end
	end
end

function WovenFx.start()
	SpellFx.setRise(WovenFx.rise)
	Net.event("Spell").OnClientEvent:Connect(WovenFx.onSpell)
	Net.event("ShotEnd").OnClientEvent:Connect(WovenFx.onEnd)
	Net.event("Fx").OnClientEvent:Connect(function(list)
		for _, fx in list do
			WovenFx.onFx(fx)
		end
	end)
	RunService.RenderStepped:Connect(WovenFx.step)
end

return WovenFx
