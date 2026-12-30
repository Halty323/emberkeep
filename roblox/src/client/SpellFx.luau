--!nonstrict
-- Draws what the server says happened: flying spells (simulated here for
-- instant feel), rays, foes' embers, hits and damage numbers, reaction
-- names, rings, bursts, chain beams, wind-up warnings and screen shake.
-- Nothing here changes the game; it only shows it.

local Debris = game:GetService("Debris")
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local Workspace = game:GetService("Workspace")

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Cosmetics = require(Shared.Cosmetics)
local Net = require(Shared.Net)

local CameraController = require(script.Parent.CameraController)
local Settings = require(script.Parent.Settings)
local Sounds = require(script.Parent.Sounds)

local SpellFx = {}

local player = Players.LocalPlayer
local folder = Instance.new("Folder")
folder.Name = "SpellFx"
folder.Parent = Workspace

local HOSTILE = Color3.fromHex("f29d8c")
local MAX_LIGHTS = 24

local shots = {} -- id -> visual
local lights = 0
local geometryParams = RaycastParams.new()
geometryParams.FilterType = Enum.RaycastFilterType.Include

local onHurt: (() -> ())? = nil
local onDashBack: (() -> ())? = nil

-- Called when a dash is given back early (Second Wind).
function SpellFx.onDashBack(fn: () -> ())
	onDashBack = fn
end

function SpellFx.setHurtHandler(fn: () -> ())
	onHurt = fn
end

local function basePart(name: string, size: Vector3, color: Color3, material: Enum.Material?): Part
	local p = Instance.new("Part")
	p.Name = name
	p.Anchored = true
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.CastShadow = false
	p.Size = size
	p.Color = color
	p.Material = material or Enum.Material.Neon
	p.Parent = folder
	return p
end
SpellFx.part = basePart

local function runGeometry(): Instance?
	local run = Workspace:FindFirstChild("Run")
	return run and run:FindFirstChild("Geometry")
end

local function foeBodies(): { BasePart }
	local list = {}
	local run = Workspace:FindFirstChild("Run")
	local foes = run and run:FindFirstChild("Foes")
	if foes then
		for _, model in foes:GetChildren() do
			if model:IsA("Model") and model.PrimaryPart and model.PrimaryPart.Transparency < 0.9 then
				table.insert(list, model.PrimaryPart)
			end
		end
	end
	return list
end
SpellFx.foeBodies = foeBodies

-- A light on a spell, while there are few enough. Give it back with unlight.
function SpellFx.light(p: Instance, color: Color3, range: number): PointLight?
	if lights >= MAX_LIGHTS then
		return nil
	end
	lights += 1
	local light = Instance.new("PointLight")
	light.Color = color
	light.Range = range
	light.Brightness = 1.2
	light.Parent = p
	return light
end

function SpellFx.unlight(light: PointLight?)
	if light then
		lights -= 1
	end
end

-- How a living spellbook's eruption looks (WovenFx). False: the plain one.
local drawRise: ((any) -> boolean)? = nil
function SpellFx.setRise(fn: (any) -> boolean)
	drawRise = fn
end

-- What a player wears in a slot (Cos_<slot> on their Player), as its recipe.
local function wornLook(userId: number?, slot: string)
	local owner = userId and Players:GetPlayerByUserId(userId)
	local id = owner and owner:GetAttribute(`Cos_{slot}`)
	local c = id and Cosmetics.byId[id]
	return if c and c.slot == slot then c.look else nil
end
SpellFx.wornLook = wornLook

-- A spell skin dresses the trail and the impact. The core keeps the
-- element's colour, so a skinned spell still reads as fire or frost.
local function dressShot(p: Part, trail: Trail, color: Color3, skin, r: number)
	local accent = Cosmetics.color(skin.accent, color)
	trail.Color = ColorSequence.new(color, accent)
	if skin.trail == "long" then
		trail.Lifetime *= 2.4
		trail.WidthScale = NumberSequence.new(1.2, 0)
	elseif skin.trail == "ribbon" then
		trail.Lifetime *= 1.8
		trail.WidthScale = NumberSequence.new(1.6, 0.4)
		trail.FaceCamera = false
	elseif skin.trail == "sparkle" or skin.trail == "smoke" then
		local smoke = skin.trail == "smoke"
		local motes = Instance.new("ParticleEmitter")
		motes.Color = ColorSequence.new(accent)
		motes.LightEmission = if smoke then 0.2 else 1
		motes.Transparency = NumberSequence.new(if smoke then 0.5 else 0, 1)
		motes.Size = NumberSequence.new(if smoke then r * 0.9 else r * 0.35, 0)
		motes.Lifetime = NumberRange.new(0.25, if smoke then 0.7 else 0.45)
		motes.Rate = if smoke then 18 else 30
		motes.Speed = NumberRange.new(0.5, 2)
		motes.SpreadAngle = Vector2.new(180, 180)
		motes.LockedToPart = false
		motes.Parent = p
	end
end
SpellFx.dressShot = dressShot

-- Where a skinned spell lands: its impact, in the skin's accent.
function SpellFx.impact(at: Vector3, color: Color3, skin)
	local accent = Cosmetics.color(skin.accent, color)
	local kind = skin.impact
	if kind == "ring" then
		SpellFx.ring(at - Vector3.new(0, 0.5, 0), 2.2, accent, 0.25)
	elseif kind == "stars" then
		SpellFx.burst(at, accent, 6, 0.35)
		SpellFx.burst(at, Color3.new(1, 1, 1), 3, 0.2)
	elseif kind == "flare" then
		local flash = basePart("Flare", Vector3.one * 1.2, accent)
		flash.Shape = Enum.PartType.Ball
		flash.CFrame = CFrame.new(at)
		flash.Transparency = 0.2
		TweenService:Create(flash, TweenInfo.new(0.2), { Size = Vector3.one * 3, Transparency = 1 }):Play()
		Debris:AddItem(flash, 0.25)
	elseif kind == "shards" or kind == "petals" then
		for i = 1, 5 do
			local bit = basePart("Shard", Vector3.new(0.15, 0.15, 0.5), accent)
			local dir = Vector3.new(math.cos(i * 1.256), 0.4, math.sin(i * 1.256)).Unit
			bit.CFrame = CFrame.lookAt(at, at + dir)
			TweenService:Create(bit, TweenInfo.new(0.3), { CFrame = CFrame.lookAt(at + dir * 2.5, at + dir * 4), Transparency = 1 }):Play()
			Debris:AddItem(bit, 0.35)
		end
	end
end

-- A spell's heart: a shape for its form, a trail, and a little light.
local function makeShotVisual(message, hostile: boolean)
	local color = message.c
	local r = message.r or 0.7
	local form = message.f or "orb"
	local p: Part
	if hostile then
		p = basePart("Ember", Vector3.one * r * 1.6, HOSTILE)
		p.Shape = Enum.PartType.Ball
		local rim = basePart("Rim", Vector3.one * r * 2.3, Color3.fromHex("2a0d0a"), Enum.Material.SmoothPlastic)
		rim.Shape = Enum.PartType.Ball
		rim.Transparency = 0.45
		rim.Parent = p
	elseif form == "needle" then
		p = basePart("Spell", Vector3.new(r * 0.7, r * 0.7, r * 3.2), color)
	elseif form == "shard" then
		p = basePart("Spell", Vector3.new(r * 1.1, r * 1.1, r * 2.2), color)
	elseif form == "comet" then
		p = basePart("Spell", Vector3.one * r * 2.4, color)
		p.Shape = Enum.PartType.Ball
	elseif form == "mote" then
		p = basePart("Spell", Vector3.one * r * 1.3, color)
		p.Shape = Enum.PartType.Ball
	else
		p = basePart("Spell", Vector3.one * r * 1.9, color)
		p.Shape = Enum.PartType.Ball
	end
	local a0 = Instance.new("Attachment")
	a0.Position = Vector3.new(0, r * 0.5, 0)
	a0.Parent = p
	local a1 = Instance.new("Attachment")
	a1.Position = Vector3.new(0, -r * 0.5, 0)
	a1.Parent = p
	local trail = Instance.new("Trail")
	trail.Attachment0 = a0
	trail.Attachment1 = a1
	trail.Color = ColorSequence.new(if hostile then HOSTILE else color)
	trail.LightEmission = 1
	trail.Lifetime = if form == "comet" or form == "needle" then 0.3 else 0.16
	trail.Transparency = NumberSequence.new(0.2, 1)
	trail.WidthScale = NumberSequence.new(1, 0)
	trail.FaceCamera = true
	trail.Parent = p
	local skin = if hostile then nil else wornLook(message.o, "skin")
	if skin then
		dressShot(p, trail, color, skin, r)
	end
	local light: PointLight? = nil
	if lights < MAX_LIGHTS then
		lights += 1
		light = Instance.new("PointLight")
		light.Color = if hostile then HOSTILE else color
		light.Range = if hostile then 6 else 9
		light.Brightness = 1.2
		light.Parent = p
	end
	return p, light, skin
end

local function removeVisual(v, burst: boolean)
	if v.removed then
		return
	end
	v.removed = true
	if v.light then
		lights -= 1
	end
	if burst then
		SpellFx.burst(v.pos, v.color, 3, 0.5)
		if v.skin then
			SpellFx.impact(v.pos, v.color, v.skin)
		end
	end
	v.part:Destroy()
end

-- Your own spells are heard close; everyone else's come from where they are.
-- (Shots that follow from another spell carry no element, and make no sound.)
local function castSound(message, hostile: boolean, mine: boolean)
	local first = message.shots[1]
	local pitch = 0.95 + math.random() * 0.12
	if hostile then
		Sounds.at("cast_wax", first[2], 1, pitch * 0.8)
	elseif not message.e then
		return
	elseif mine then
		Sounds.play(`cast_{message.e}`, 1, pitch)
	else
		Sounds.at(`cast_{message.e}`, first[2], 0.8, pitch)
	end
end

local function addShots(message)
	local hostile = message.k == "h"
	local mine = message.o == player.UserId
	for _, entry in message.shots do
		local id, pos, dir = entry[1], entry[2], entry[3]
		local part, light, skin = makeShotVisual(message, hostile)
		local v = {
			id = id,
			part = part,
			light = light,
			skin = skin,
			pos = pos,
			dir = dir,
			speed = message.sp,
			life = message.l,
			age = 0,
			homing = message.h or 0,
			bounce = message.b or 0,
			returning = message.rt,
			weave = message.wv,
			accel = message.ac,
			linger = message.lg,
			grow = message.gr,
			baseSpeed = message.sp,
			baseSize = part.Size,
			baseDir = dir,
			owner = message.o,
			color = if hostile then HOSTILE else message.c,
		}
		part.CFrame = CFrame.lookAt(pos, pos + dir)
		shots[id] = v
	end
	castSound(message, hostile, mine)
end

local runState = game:GetService("ReplicatedStorage"):WaitForChild("RunState")

local function step(dt: number)
	local wind = runState:GetAttribute("Wind")
	if typeof(wind) ~= "Vector3" or wind.Magnitude < 0.01 then
		wind = nil
	end
	local geometry = runGeometry()
	if geometry then
		geometryParams.FilterDescendantsInstances = { geometry }
	end
	local bodies = nil
	for id, v in shots do
		if v.removed then
			shots[id] = nil
			continue
		end
		if v.held then
			-- A Stopped Watch has it: it hangs where it is.
			v.held -= dt
			if v.held <= 0 then
				v.held = nil
			end
			continue
		end
		v.age += dt
		if v.returning and v.age > v.life * 0.48 then
			local owner = Players:GetPlayerByUserId(v.owner)
			local root = owner and owner.Character and owner.Character:FindFirstChild("HumanoidRootPart")
			if root then
				local to = root.Position + Vector3.new(0, 1.4, 0) - v.pos
				v.dir = v.dir:Lerp(to.Unit, math.min(0.85, dt * 8)).Unit
			end
		elseif v.homing > 0 then
			bodies = bodies or foeBodies()
			local best, bestDist = nil, 45
			for _, body in bodies do
				local d = (body.Position - v.pos).Magnitude
				if d < bestDist then
					best, bestDist = body, d
				end
			end
			if best then
				v.dir = v.dir:Lerp((best.Position - v.pos).Unit, math.min(0.5, dt * v.homing * 1.6)).Unit
			end
		elseif v.weave then
			local a = math.sin(v.age * 9) * 0.45
			local c, s = math.cos(a), math.sin(a)
			local b = v.baseDir
			v.dir = Vector3.new(b.X * c - b.Z * s, b.Y, b.X * s + b.Z * c)
		end
		if v.accel then
			v.speed = math.min(v.baseSpeed * 2, v.speed * (1 + 1.2 * dt))
		end
		if v.grow then
			v.part.Size = v.baseSize * (1 + math.min(1, v.age / v.life))
		end
		if v.linger and not v.lingering and v.age >= v.life then
			v.lingering = true
			v.speed = 0
			v.life = v.age + 2.5
		end
		local to = v.pos + v.dir * v.speed * dt
		if wind and not v.lingering then
			to += wind * dt
		end
		if geometry then
			local hit = Workspace:Raycast(v.pos, to - v.pos, geometryParams)
			if hit then
				if v.bounce > 0 and math.abs(hit.Normal.Y) < 0.7 then
					v.bounce -= 1
					local d = v.dir - 2 * v.dir:Dot(hit.Normal) * hit.Normal
					v.dir = Vector3.new(d.X, d.Y * 0.5, d.Z).Unit
					to = hit.Position + hit.Normal * 0.3
				else
					v.pos = hit.Position
					removeVisual(v, true)
					shots[id] = nil
					continue
				end
			end
		end
		v.pos = to
		v.part.CFrame = CFrame.lookAt(to, to + v.dir)
		if v.age > v.life * (if v.returning then 1.9 else 1.05) + 0.3 then
			removeVisual(v, false)
			shots[id] = nil
		end
	end
end

function SpellFx.burst(at: Vector3, color: Color3, count: number, size: number?)
	local holder = basePart("Burst", Vector3.one * 0.2, color)
	holder.Transparency = 1
	holder.CFrame = CFrame.new(at)
	local emitter = Instance.new("ParticleEmitter")
	emitter.Color = ColorSequence.new(color)
	emitter.LightEmission = 1
	emitter.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, size or 0.6), NumberSequenceKeypoint.new(1, 0) })
	emitter.Lifetime = NumberRange.new(0.25, 0.5)
	emitter.Speed = NumberRange.new(8, 18)
	emitter.SpreadAngle = Vector2.new(180, 180)
	emitter.Drag = 4
	emitter.Rate = 0
	emitter.Parent = holder
	emitter:Emit(count)
	Debris:AddItem(holder, 0.8)
end

function SpellFx.ring(at: Vector3, radius: number, color: Color3, duration: number?)
	local ring = basePart("Ring", Vector3.new(0.3, 1, 1), color)
	ring.Shape = Enum.PartType.Cylinder
	ring.Transparency = 0.25
	ring.CFrame = CFrame.new(at.X, at.Y + 0.2, at.Z) * CFrame.Angles(0, 0, math.rad(90))
	local time = duration or 0.35
	TweenService:Create(ring, TweenInfo.new(time, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
		Size = Vector3.new(0.3, radius * 2, radius * 2),
		Transparency = 1,
	}):Play()
	Debris:AddItem(ring, time + 0.05)
end

-- A wind-up: the area fills in red before it strikes.
function SpellFx.warn(at: Vector3, radius: number, color: Color3, duration: number)
	local floorY = at.Y + 0.15
	local edge = basePart("WarnEdge", Vector3.new(0.12, radius * 2, radius * 2), color)
	edge.Shape = Enum.PartType.Cylinder
	edge.Transparency = 0.6
	edge.CFrame = CFrame.new(at.X, floorY, at.Z) * CFrame.Angles(0, 0, math.rad(90))
	local fill = basePart("WarnFill", Vector3.new(0.14, 0.5, 0.5), color)
	fill.Shape = Enum.PartType.Cylinder
	fill.Transparency = 0.45
	fill.CFrame = edge.CFrame
	TweenService:Create(fill, TweenInfo.new(duration, Enum.EasingStyle.Linear), { Size = Vector3.new(0.14, radius * 2, radius * 2) }):Play()
	Debris:AddItem(edge, duration + 0.05)
	Debris:AddItem(fill, duration + 0.05)
end

function SpellFx.beam(a: Vector3, b: Vector3, color: Color3, width: number?, time: number?)
	local length = (b - a).Magnitude
	if length < 0.1 then
		return
	end
	local w = width or 0.35
	local beam = basePart("Beam", Vector3.new(w, w, length), color)
	beam.CFrame = CFrame.lookAt((a + b) / 2, b)
	local core = basePart("BeamCore", Vector3.new(w * 0.4, w * 0.4, length), Color3.new(1, 1, 1))
	core.CFrame = beam.CFrame
	local t = time or 0.16
	TweenService:Create(beam, TweenInfo.new(t), { Transparency = 1, Size = Vector3.new(w * 0.2, w * 0.2, length) }):Play()
	TweenService:Create(core, TweenInfo.new(t), { Transparency = 1 }):Play()
	Debris:AddItem(beam, t + 0.05)
	Debris:AddItem(core, t + 0.05)
end

-- A ring spreading along the floor, drawn as segments so its gaps show.
function SpellFx.wave(at: Vector3, speed: number, reach: number, color: Color3, gaps: string?, segments: number?)
	local count = segments or 28
	local open = {}
	if gaps then
		for index in string.gmatch(gaps, "%d+") do
			open[tonumber(index)] = true
		end
	end
	local pieces = {}
	for i = 0, count - 1 do
		if not open[i] then
			local piece = basePart("Wave", Vector3.new(1, 1.6, 1), color)
			piece.Transparency = 0.2
			table.insert(pieces, { part = piece, angle = i / count * math.pi * 2 })
		end
	end
	local born = os.clock()
	local connection
	connection = RunService.RenderStepped:Connect(function()
		local radius = 2 + (os.clock() - born) * speed
		if radius > reach then
			connection:Disconnect()
			for _, piece in pieces do
				piece.part:Destroy()
			end
			return
		end
		local width = radius * math.pi * 2 / count * 0.92
		for _, piece in pieces do
			local d = Vector3.new(math.cos(piece.angle), 0, math.sin(piece.angle))
			local p = Vector3.new(at.X, at.Y + 0.8, at.Z) + d * radius
			piece.part.Size = Vector3.new(width, 1.6, 0.6)
			piece.part.CFrame = CFrame.lookAt(p, p + d)
			piece.part.Transparency = 0.2 + 0.6 * radius / reach
		end
	end)
end

-- A line of fire crossing a room in lanes, with some lanes left open
-- (server Run/Versions). `lanes` and `gaps` list "lane:from:to" in studs
-- along its way; `wait` is how long it only burns at the wall.
local fronts: { [number]: { [number]: { Part } } } = {}

function SpellFx.front(
	id: number,
	corner: Vector3,
	ahead: Vector3,
	speed: number,
	wait: number,
	lane: number,
	lanes: string,
	gaps: string,
	color: Color3
)
	local across = Vector3.new(math.abs(ahead.Z), 0, math.abs(ahead.X))
	local rows = {}
	local last = 0
	for i, from, to in string.gmatch(lanes, "(%d+):(%d+):(%d+)") do
		local n, a, b = tonumber(i) :: number, tonumber(from) :: number, tonumber(to) :: number
		local outer = basePart("Front", Vector3.new(lane * 0.98, 5, 1.6), color)
		local inner = basePart("FrontHeart", Vector3.new(lane * 0.7, 3, 1.8), Color3.fromHex("ffe08a"))
		outer.Transparency, inner.Transparency = 0.35, 0.15
		table.insert(rows, { n = n, from = a, to = b, outer = outer, inner = inner })
		last = math.max(last, b)
	end
	local parts = {}
	for _, row in rows do
		parts[row.n] = { row.outer, row.inner }
	end
	fronts[id] = parts
	-- Where it is safe to stand.
	for i, from, to in string.gmatch(gaps, "(%d+):(%d+):(%d+)") do
		local n, a, b = tonumber(i) :: number, tonumber(from) :: number, tonumber(to) :: number
		local at = corner + across * (n + 0.5) * lane + ahead * (a + b) / 2 + Vector3.new(0, 0.14, 0)
		local strip = basePart("FrontGap", Vector3.new(lane, 0.1, b - a), Color3.fromHex("bfe6ff"))
		strip.CFrame = CFrame.lookAt(at, at + ahead)
		strip.Transparency = 0.7
		local time = wait + b / speed
		TweenService:Create(strip, TweenInfo.new(time, Enum.EasingStyle.Quad, Enum.EasingDirection.In), { Transparency = 1 }):Play()
		Debris:AddItem(strip, time)
	end
	local born = os.clock()
	local connection
	connection = RunService.RenderStepped:Connect(function()
		local since = os.clock() - born
		local along = (since - wait) * speed
		if along > last or fronts[id] ~= parts then
			connection:Disconnect()
			for _, row in rows do
				row.outer:Destroy()
				row.inner:Destroy()
			end
			if fronts[id] == parts then
				fronts[id] = nil
			end
			return
		end
		local grown = math.clamp(since / wait, 0.12, 1)
		for _, row in rows do
			local shown = parts[row.n] ~= nil and along <= row.to
			local at = corner + across * (row.n + 0.5) * lane + ahead * math.max(row.from, along)
			local flick = math.sin(since * 13 + row.n * 2.1) * 0.5 + math.sin(since * 7.3 + row.n) * 0.5
			local high = (5 + flick * 1.1) * grown
			for i, part in { row.outer, row.inner } do
				local h = if i == 1 then high else high * 0.6
				part.Size = Vector3.new(part.Size.X, h, part.Size.Z)
				part.CFrame = if shown
					then CFrame.lookAt(at + Vector3.new(0, h / 2, 0), at + ahead + Vector3.new(0, h / 2, 0))
					else CFrame.new(0, -500, 0)
			end
		end
	end)
end

-- One lane of it is out, or (without an id) all of it.
function SpellFx.frontOut(id: number?, lane: number?)
	if not id then
		fronts = {}
	elseif fronts[id] and lane then
		local pair = fronts[id][lane]
		fronts[id][lane] = nil
		if pair then
			SpellFx.burst(pair[1].Position, Color3.fromHex("e8f0f4"), 6)
		end
	end
end

-- A flat fan on the floor: where a gust is about to blow.
function SpellFx.cone(at: Vector3, dir: Vector3, reach: number, angle: number, duration: number, color: Color3)
	for i = -2, 2 do
		local a = i / 2 * angle
		local c, s = math.cos(a), math.sin(a)
		local d = Vector3.new(dir.X * c - dir.Z * s, 0, dir.X * s + dir.Z * c)
		local mid = Vector3.new(at.X, at.Y + 0.15, at.Z) + d * reach / 2
		local ray = basePart("Cone", Vector3.new(0.6, 0.1, reach), color)
		ray.Transparency = 0.6
		ray.CFrame = CFrame.lookAt(mid, mid + d)
		TweenService:Create(ray, TweenInfo.new(duration), { Transparency = 1 }):Play()
		Debris:AddItem(ray, duration + 0.05)
	end
end

-- A line on the floor that fills in before it strikes.
function SpellFx.line(a: Vector3, b: Vector3, width: number, duration: number, color: Color3)
	local length = (b - a).Magnitude
	if length < 0.1 then
		return
	end
	local mid = (a + b) / 2 + Vector3.new(0, 0.2, 0)
	local edge = basePart("LineWarn", Vector3.new(width, 0.12, length), color)
	edge.Transparency = 0.6
	edge.CFrame = CFrame.lookAt(mid, mid + (b - a))
	TweenService:Create(edge, TweenInfo.new(duration, Enum.EasingStyle.Linear), { Transparency = 0.2 }):Play()
	Debris:AddItem(edge, duration + 0.1)
end

-- Damage numbers and reaction names float up from where they land.
local function floatText(at: Vector3, text: string, color: Color3, size: number, rise: number)
	local holder = basePart("Text", Vector3.one * 0.1, color)
	holder.Transparency = 1
	holder.CFrame = CFrame.new(at)
	local gui = Instance.new("BillboardGui")
	local tall = size + 4 -- as Ui.sizeText does for the screens
	gui.Size = UDim2.fromOffset(240, tall + 10)
	gui.AlwaysOnTop = true
	gui.LightInfluence = 0
	gui.MaxDistance = 120
	local label = Instance.new("TextLabel")
	label.Size = UDim2.fromScale(1, 1)
	label.BackgroundTransparency = 1
	label.Font = Enum.Font.FredokaOne
	label.TextSize = tall
	label.TextColor3 = color
	label.TextStrokeColor3 = Color3.fromHex("0c0f0d")
	label.TextStrokeTransparency = 0
	label.Text = text
	label.Parent = gui
	gui.Parent = holder
	TweenService:Create(
		holder,
		TweenInfo.new(0.8, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
		{ CFrame = CFrame.new(at + Vector3.new(math.random() - 0.5, rise, 0)) }
	):Play()
	TweenService
		:Create(
			label,
			TweenInfo.new(0.8, Enum.EasingStyle.Quad, Enum.EasingDirection.In),
			{ TextTransparency = 1, TextStrokeTransparency = 1 }
		)
		:Play()
	Debris:AddItem(holder, 0.85)
end

-- Orbiting lights around every climber who carries them, on the server's
-- clock so they sit where the server strikes with them.
local ORBIT_RADIUS = 2.2 * 3.4
local ORBIT_SPEED = 2.4
local orbiters = {} -- player -> { parts }

local function stepOrbitals()
	local now = Workspace:GetServerTimeNow()
	for _, other in Players:GetPlayers() do
		local count = (other:GetAttribute("Orbitals") :: number?) or 0
		if not other:GetAttribute("InRun") then
			count = 0
		end
		local list = orbiters[other] or {}
		orbiters[other] = list
		while #list < count do
			local orb = basePart("Orbital", Vector3.one * 1.3, Color3.fromHex("fff0b0"))
			orb.Shape = Enum.PartType.Ball
			if lights < MAX_LIGHTS then
				lights += 1
				local light = Instance.new("PointLight")
				light.Color = Color3.fromHex("ffd88a")
				light.Range = 7
				light.Brightness = 1
				light.Parent = orb
			end
			table.insert(list, orb)
		end
		while #list > count do
			local orb = table.remove(list)
			if orb:FindFirstChildOfClass("PointLight") then
				lights -= 1
			end
			orb:Destroy()
		end
		local root = other.Character and other.Character:FindFirstChild("HumanoidRootPart")
		for i, orb in list do
			if root then
				local angle = now * ORBIT_SPEED + (i - 1) * math.pi * 2 / count
				orb.CFrame = CFrame.new(root.Position + Vector3.new(math.cos(angle) * ORBIT_RADIUS, 0.6, math.sin(angle) * ORBIT_RADIUS))
			end
		end
	end
	for other, list in orbiters do
		if not other.Parent then
			for _, orb in list do
				orb:Destroy()
			end
			orbiters[other] = nil
		end
	end
end

-- A boss falls: the whole party's screens hold their breath for a beat.
-- The world seems to slow (the view narrows and the colour drains), then
-- light floods back.
local beatGrade: ColorCorrectionEffect? = nil
-- A finisher: what a player's kills look like (their Cos_finisher).
function SpellFx.finisher(at: Vector3, look, big: boolean)
	local color = Cosmetics.color(look.color, Color3.fromHex("ffcf7a"))
	local scale = if big then 2 else 1
	local style = look.style
	if style == "sparks" then
		SpellFx.burst(at, color, 18 * scale, 0.35)
	elseif style == "ash" then
		local holder = basePart("Ash", Vector3.one * 0.2, color)
		holder.Transparency = 1
		holder.CFrame = CFrame.new(at)
		local ash = Instance.new("ParticleEmitter")
		ash.Color = ColorSequence.new(color, Color3.fromHex("ff7a2a"))
		ash.Size = NumberSequence.new(0.3, 0.1)
		ash.Lifetime = NumberRange.new(0.8, 1.4)
		ash.Speed = NumberRange.new(0.5, 2)
		ash.SpreadAngle = Vector2.new(180, 180)
		ash.Acceleration = Vector3.new(0, -2, 0)
		ash.Rate = 0
		ash.Parent = holder
		ash:Emit(24 * scale)
		Debris:AddItem(holder, 1.6)
	elseif style == "bloom" then
		for i = 1, 6 * scale do
			local a = i / (6 * scale) * math.pi * 2
			local petal = basePart("Petal", Vector3.new(0.2, 0.7, 0.7), color)
			petal.Shape = Enum.PartType.Cylinder
			petal.CFrame = CFrame.new(at + Vector3.new(math.cos(a), -1, math.sin(a)) * 0.6) * CFrame.Angles(0, -a, math.rad(90))
			TweenService:Create(petal, TweenInfo.new(0.6, Enum.EasingStyle.Quad), { Size = Vector3.new(0.2, 1.6, 1.6), Transparency = 1 })
				:Play()
			Debris:AddItem(petal, 0.65)
		end
	elseif style == "bell" then
		SpellFx.ring(at, 5 * scale, color, 0.4)
		task.delay(0.15, function()
			SpellFx.ring(at, 8 * scale, color, 0.5)
		end)
		Sounds.at("stair", at, 0.5, 1.5)
	elseif style == "star" or style == "nova" then
		local star = basePart("Nova", Vector3.one, color)
		star.Shape = Enum.PartType.Ball
		star.CFrame = CFrame.new(at)
		TweenService:Create(star, TweenInfo.new(0.35, Enum.EasingStyle.Quad), { Size = Vector3.one * 6 * scale, Transparency = 1 }):Play()
		Debris:AddItem(star, 0.4)
		SpellFx.burst(at, Color3.new(1, 1, 1), 10 * scale, 0.3)
		SpellFx.ring(at, 4 * scale, color, 0.3)
	elseif style == "shatter" then
		-- Shards fly out, turning, and fall.
		for i = 1, 7 * scale do
			local a = i / (7 * scale) * math.pi * 2
			local out = Vector3.new(math.cos(a), 0.6 + (i % 3) * 0.4, math.sin(a))
			local shard = basePart("Shard", Vector3.new(0.16, 0.9, 0.4), color:Lerp(Color3.new(1, 1, 1), (i % 3) * 0.3))
			shard.CFrame = CFrame.new(at + out * 0.5) * CFrame.Angles(a, a * 2, 0)
			TweenService:Create(shard, TweenInfo.new(0.55, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
				CFrame = CFrame.new(at + out * 3.2 * (if big then 1.4 else 1) - Vector3.new(0, 1.2, 0))
					* CFrame.Angles(a + 4, a * 2 + 3, 2),
				Transparency = 1,
			}):Play()
			Debris:AddItem(shard, 0.6)
		end
	elseif style == "wisps" then
		-- Small lights drift up and wander off.
		for i = 1, 4 * scale do
			local a = i / (4 * scale) * math.pi * 2
			local side = Vector3.new(math.cos(a), 0, math.sin(a))
			local wisp = basePart("Wisp", Vector3.one * 0.45, color)
			wisp.Shape = Enum.PartType.Ball
			wisp.CFrame = CFrame.new(at + side * 0.6)
			TweenService:Create(wisp, TweenInfo.new(1 + i * 0.08, Enum.EasingStyle.Sine, Enum.EasingDirection.Out), {
				CFrame = CFrame.new(at + side * 1.8 + Vector3.new(0, 4 + (i % 2), 0)),
				Size = Vector3.one * 0.1,
				Transparency = 1,
			}):Play()
			Debris:AddItem(wisp, 1.5)
		end
	elseif style == "runes" then
		-- A ring of letters stands up out of the floor and burns away.
		for i = 1, 6 do
			local a = i / 6 * math.pi * 2
			local spot = at + Vector3.new(math.cos(a), 0, math.sin(a)) * 1.8 * scale
			local rune = basePart("Rune", Vector3.new(0.7, 0.12, 0.08), color)
			rune.CFrame = CFrame.lookAt(spot - Vector3.new(0, 1.5, 0), at - Vector3.new(0, 1.5, 0))
			TweenService:Create(rune, TweenInfo.new(0.5, Enum.EasingStyle.Back, Enum.EasingDirection.Out), {
				Size = Vector3.new(0.5, 1.5, 0.08),
				CFrame = CFrame.lookAt(spot, at),
			}):Play()
			TweenService:Create(rune, TweenInfo.new(0.4, Enum.EasingStyle.Quad, Enum.EasingDirection.In, 0, false, 0.45), {
				Transparency = 1,
			}):Play()
			Debris:AddItem(rune, 0.9)
		end
	elseif style == "wave" then
		-- Water rolls out along the floor.
		for i = 0, 2 do
			task.delay(i * 0.09, function()
				SpellFx.ring(at - Vector3.new(0, 1, 0), (4 + i * 2) * scale, color:Lerp(Color3.new(1, 1, 1), i * 0.25), 0.45)
			end)
		end
		SpellFx.burst(at, color, 12 * scale, 0.35)
	end
end

-- A clock has stopped: the colour goes out of things until it strikes.
local stillGrade: ColorCorrectionEffect? = nil
function SpellFx.still(seconds: number)
	if not stillGrade then
		local grade = Instance.new("ColorCorrectionEffect")
		grade.Name = "EmberkeepStill"
		grade.Parent = game:GetService("Lighting")
		stillGrade = grade
	end
	local on = seconds > 0
	TweenService:Create(stillGrade :: ColorCorrectionEffect, TweenInfo.new(if on then 0.2 else 0.35), {
		Saturation = if on then -0.55 else 0,
		TintColor = if on then Color3.fromHex("dfeaf4") else Color3.new(1, 1, 1),
	}):Play()
end

function SpellFx.beat(at: Vector3, color: Color3)
	if not beatGrade then
		local grade = Instance.new("ColorCorrectionEffect")
		grade.Name = "EmberkeepBeat"
		grade.Parent = game:GetService("Lighting")
		beatGrade = grade
	end
	local grade = beatGrade :: ColorCorrectionEffect
	local camera = workspace.CurrentCamera
	local fov = 70
	grade.TintColor = Color3.new(1, 1, 1)
	TweenService:Create(grade, TweenInfo.new(0.12), { Saturation = -0.6, Brightness = 0.08 }):Play()
	TweenService:Create(camera, TweenInfo.new(0.18, Enum.EasingStyle.Quad), { FieldOfView = fov - 9 }):Play()
	Sounds.play("fallen")
	SpellFx.ring(at, 30, color)
	SpellFx.burst(at + Vector3.new(0, 3, 0), color, 30)
	task.delay(0.9, function()
		TweenService:Create(grade, TweenInfo.new(1.1), { Saturation = 0, Brightness = 0, TintColor = Color3.new(1, 1, 1) }):Play()
		TweenService:Create(camera, TweenInfo.new(0.9, Enum.EasingStyle.Quad), { FieldOfView = fov }):Play()
	end)
end

function SpellFx.start()
	Net.event("Spell").OnClientEvent:Connect(function(message)
		if message.k == "ray" then
			for _, seg in message.segs do
				if message.z then
					-- Lightning: a jagged bolt.
					local from = seg[1]
					local steps = 6
					for i = 1, steps do
						local to = seg[1]:Lerp(seg[2], i / steps)
						if i < steps then
							to += Vector3.new(math.random() - 0.5, math.random() - 0.5, math.random() - 0.5) * 2.2
						end
						SpellFx.beam(from, to, message.c, message.w, 0.18)
						from = to
					end
				else
					SpellFx.beam(seg[1], seg[2], message.c, message.w, 0.14)
				end
			end
			local skin = wornLook(message.o, "skin")
			local last = message.segs[#message.segs]
			if skin and last then
				SpellFx.impact(last[2], message.c, skin)
			end
			local sound, pitch = if message.z then "crack" else "ray", 0.95 + math.random() * 0.12
			if message.o == player.UserId then
				Sounds.play(sound, 1, pitch)
			elseif message.segs[1] then
				Sounds.at(sound, message.segs[1][1], 0.8, pitch)
			end
		elseif message.k == "p" or message.k == "h" then
			addShots(message)
		elseif message.k == "hold" then
			for _, id in message.ids do
				if shots[id] then
					shots[id].held = message.d
				end
			end
		end
	end)
	Net.event("ShotEnd").OnClientEvent:Connect(function(ids)
		for _, id in ids do
			local v = shots[id]
			if v then
				removeVisual(v, true)
				shots[id] = nil
			end
		end
	end)
	local hitSoundAt = 0
	Net.event("Hits").OnClientEvent:Connect(function(list)
		for _, hit in list do
			if hit.r then
				floatText(hit.p, hit.r, hit.c, 34, 5)
				Sounds.play("reaction", 1, 0.92 + math.random() * 0.16)
			elseif hit.d then
				local shown = Settings.get("numbers") ~= false -- off: the hit still sounds
				if shown and hit.g then
					floatText(hit.p, `{hit.d}`, Color3.fromHex("8f8578"), 16, 3)
				elseif shown then
					floatText(hit.p, `{hit.d}{if hit.x then "!" else ""}`, hit.c, if hit.x then 28 else 20, 4)
				end
				if os.clock() - hitSoundAt > 0.05 then
					hitSoundAt = os.clock()
					Sounds.play(if hit.x then "crit" else "hit", 1, 0.9 + math.random() * 0.25)
				end
			end
		end
	end)
	Net.event("Fx").OnClientEvent:Connect(function(list)
		for _, fx in list do
			if fx.s and fx.p then
				Sounds.at(fx.s, fx.p, 1, 0.94 + math.random() * 0.12)
			end
			if fx.t == "ring" then
				SpellFx.ring(fx.p, fx.r, fx.c)
			elseif fx.t == "burst" then
				SpellFx.burst(fx.p, fx.c, fx.n or 8)
				local finisher = fx.k and wornLook(fx.k, "finisher")
				if finisher then
					SpellFx.finisher(fx.p, finisher, (fx.n or 8) >= 20)
				end
			elseif fx.t == "beam" then
				SpellFx.beam(fx.a, fx.b, fx.c, fx.w or 0.3, fx.d or 0.2)
			elseif fx.t == "warn" then
				SpellFx.warn(fx.p, fx.r, fx.c, fx.d)
			elseif fx.t == "shake" then
				local root = player.Character and player.Character:FindFirstChild("HumanoidRootPart")
				if root and (root.Position - fx.p).Magnitude < 80 then
					CameraController.shake(fx.m)
				end
			elseif fx.t == "rise" then
				-- An eruption: a column bursts up from the floor.
				if not (drawRise and drawRise(fx)) then
					local column = basePart("Rise", Vector3.new(1, fx.r * 2, fx.r * 2), fx.c)
					column.Shape = Enum.PartType.Cylinder
					column.Transparency = 0.25
					column.CFrame = CFrame.new(fx.p + Vector3.new(0, 0.5, 0)) * CFrame.Angles(0, 0, math.rad(90))
					TweenService:Create(column, TweenInfo.new(0.35, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
						Size = Vector3.new(14, fx.r * 1.4, fx.r * 1.4),
						CFrame = CFrame.new(fx.p + Vector3.new(0, 7, 0)) * CFrame.Angles(0, 0, math.rad(90)),
						Transparency = 1,
					}):Play()
					Debris:AddItem(column, 0.4)
				end
				if fx.e then
					Sounds.at(`rise_{fx.e}`, fx.p, 1, 0.94 + math.random() * 0.12)
				end
				SpellFx.burst(fx.p + Vector3.new(0, 2, 0), fx.c, 12)
			elseif fx.t == "front" then
				SpellFx.front(fx.i, fx.p, fx.d, fx.s, fx.k, fx.w, fx.l, fx.g, fx.c)
			elseif fx.t == "frontout" then
				SpellFx.frontOut(fx.i, fx.n)
			elseif fx.t == "wave" then
				SpellFx.wave(fx.p, fx.s, fx.r, fx.c, fx.g, fx.n)
			elseif fx.t == "cone" then
				SpellFx.cone(fx.p, fx.d, fx.r, fx.a, fx.w or 1, fx.c)
			elseif fx.t == "gust" then
				SpellFx.cone(fx.p, fx.d, fx.r, math.rad(32), 0.35, fx.c)
				SpellFx.burst(fx.p + fx.d * 6 + Vector3.new(0, 3, 0), fx.c, 10)
			elseif fx.t == "line" then
				SpellFx.line(fx.a, fx.b, fx.w, fx.d, fx.c)
			elseif fx.t == "push" then
				-- A shove from a gust or a pull: applied to our own character,
				-- which only we move.
				if fx.u == player.UserId then
					local root = player.Character and player.Character:FindFirstChild("HumanoidRootPart")
					if root then
						root.AssemblyLinearVelocity += fx.v
						if fx.y then
							local v = root.AssemblyLinearVelocity
							root.AssemblyLinearVelocity = Vector3.new(v.X, fx.y, v.Z)
						end
					end
				end
			elseif fx.t == "still" then
				SpellFx.still(fx.d)
			elseif fx.t == "dash" then
				if fx.u == player.UserId and onDashBack then
					onDashBack()
				end
			elseif fx.t == "seam" then
				-- The Miner's Lantern: the hidden doorway glows through the
				-- wall for its holder alone.
				if fx.u == player.UserId then
					local glow = basePart("SeamHint", Vector3.new(12, 13, 12), fx.c)
					glow.Transparency = 1
					glow.CFrame = CFrame.new(fx.p + Vector3.new(0, 4.5, 0))
					local highlight = Instance.new("Highlight")
					highlight.FillColor = fx.c
					highlight.OutlineColor = fx.c
					highlight.FillTransparency = 0.7
					highlight.DepthMode = Enum.HighlightDepthMode.AlwaysOnTop
					highlight.Adornee = glow
					highlight.Parent = glow
					TweenService:Create(
						highlight,
						TweenInfo.new(0.8, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut, -1, true),
						{ FillTransparency = 0.95 }
					):Play()
					Debris:AddItem(glow, fx.d)
				end
			elseif fx.t == "beat" then
				SpellFx.beat(fx.p, fx.c)
			elseif fx.t == "hurt" then
				CameraController.shake(0.35)
				Sounds.play("hurt")
				if onHurt then
					onHurt()
				end
			end
		end
	end)
	RunService.RenderStepped:Connect(step)
	RunService.RenderStepped:Connect(stepOrbitals)
end

return SpellFx
