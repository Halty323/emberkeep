--!nonstrict
-- The small animals of the tower. They harm nobody, drop nothing and block
-- nothing: they are here because somebody lives here.
--
--   mice   keep to the foot of the walls, and run from anyone who comes
--          near with a light
--   moths  circle a burning lantern, and leave it for a spell that flies by
--   cat    on some floors a cat takes to one of the party (the server says
--          whom) and follows them until the stair. It chases mice, sits when
--          they stand, and can be stroked. In the Hearth it sleeps by the fire
--
-- All of it is drawn by each client on its own; only whose cat it is comes
-- from the server.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Net = require(Shared.Net)
local Rng = require(Shared.Rng)

local Sounds = require(script.Parent.Sounds)
local SpellFx = require(script.Parent.SpellFx)
local WovenFx = require(script.Parent.WovenFx)

local Critters = {}

local player = Players.LocalPlayer
local runState = ReplicatedStorage:WaitForChild("RunState")

local folder: Folder
local FAR = 90 -- studs: nothing farther away moves

local function part(parent: Instance, name: string, size: Vector3, color: Color3, material: Enum.Material?): Part
	local p = Instance.new("Part")
	p.Name = name
	p.Anchored = true
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.CastShadow = false
	p.Size = size
	p.Color = color
	p.Material = material or Enum.Material.SmoothPlastic
	p.Parent = parent
	return p
end

local function ball(parent: Instance, name: string, wide: number, color: Color3): Part
	local p = part(parent, name, Vector3.one * wide, color)
	p.Shape = Enum.PartType.Ball
	return p
end

-- A body made of parts that keep their places round one frame.
type Beast = { model: Model, pieces: { { part: Part, at: CFrame, joint: string? } } }
local function piece(beast: Beast, p: Part, at: CFrame, joint: string?)
	table.insert(beast.pieces, { part = p, at = at, joint = joint })
end

local function pose(beast: Beast, at: CFrame, joints: { [string]: CFrame })
	for _, p in beast.pieces do
		local bend = p.joint and joints[p.joint]
		p.part.CFrame = if bend then at * bend * p.at else at * p.at
	end
end

-- The floor under a point, or nil over a pit or a wall's top.
local params = RaycastParams.new()
params.FilterType = Enum.RaycastFilterType.Include
local ground: { Instance } = {}
local function floorAt(p: Vector3): Vector3?
	if #ground == 0 then
		return nil
	end
	local hit = Workspace:Raycast(p + Vector3.new(0, 3, 0), Vector3.new(0, -6, 0), params)
	return if hit and hit.Normal.Y > 0.6 then hit.Position else nil
end

-- Mice ---------------------------------------------------------------------------------

type Mouse = {
	beast: Beast,
	home: Vector3, -- the hole
	at: Vector3,
	to: Vector3,
	facing: number,
	along: Vector3, -- the way its wall runs
	state: string, -- sits, trots, flees, gone
	untilTime: number,
}
local mice: { Mouse } = {}
local MOUSE_FEAR = 14

local function newMouse(home: Vector3, along: Vector3, rng): Mouse
	local model = Instance.new("Model")
	model.Name = "Mouse"
	local beast: Beast = { model = model, pieces = {} }
	local fur = Color3.fromHex("8a7a6c"):Lerp(Color3.fromHex("cfc4b4"), rng:next() * 0.6)
	local pink = Color3.fromHex("d9a09a")
	local dark = Color3.fromHex("2a1c1c")
	piece(beast, ball(model, "Rump", 0.66, fur), CFrame.new(0, 0.33, 0.14))
	piece(beast, ball(model, "Chest", 0.54, fur), CFrame.new(0, 0.29, -0.2))
	piece(beast, ball(model, "Head", 0.42, fur), CFrame.new(0, 0.36, -0.52))
	piece(beast, ball(model, "Snout", 0.24, fur), CFrame.new(0, 0.3, -0.7))
	piece(beast, ball(model, "Nose", 0.09, pink), CFrame.new(0, 0.31, -0.82))
	for _, side in { -1, 1 } do
		piece(beast, ball(model, "Ear", 0.27, pink), CFrame.new(side * 0.19, 0.58, -0.43))
		piece(beast, ball(model, "Eye", 0.09, dark), CFrame.new(side * 0.13, 0.41, -0.69))
	end
	piece(beast, part(model, "Tail", Vector3.new(0.09, 0.09, 1), pink), CFrame.new(0, 0, 0.5), "tail")
	model.Parent = folder
	return { beast = beast, home = home, at = home, to = home, facing = rng:float(0, 6), along = along, state = "sits", untilTime = 0 }
end

local function hideMouse(m: Mouse, hidden: boolean)
	for _, p in m.beast.pieces do
		p.part.Transparency = if hidden then 1 else 0
	end
end

local function stepMouse(m: Mouse, near: Vector3?, now: number, dt: number)
	local gap = if near then (Vector3.new(near.X, m.at.Y, near.Z) - m.at).Magnitude else math.huge
	if m.state == "gone" then
		if now > m.untilTime and (not near or (near - m.home).Magnitude > MOUSE_FEAR * 2) then
			m.state, m.at, m.to, m.untilTime = "sits", m.home, m.home, now + 1
			hideMouse(m, false)
		end
		return
	end
	if gap < MOUSE_FEAR and m.state ~= "flees" then
		m.state, m.to = "flees", m.home
		if gap < MOUSE_FEAR * 0.8 then
			Sounds.at("mouse", m.at, 0.6)
		end
	elseif m.state == "sits" and now > m.untilTime then
		-- A few steps along the wall and back.
		local to = floorAt(m.home + m.along * (math.random() * 14 - 7) + Vector3.new(0, 0.5, 0))
		if to and math.abs(to.Y - m.at.Y) < 0.6 then
			m.state, m.to = "trots", to
		end
		m.untilTime = now + 1
	end
	local bob = 0
	if m.state ~= "sits" then
		local way = Vector3.new(m.to.X - m.at.X, 0, m.to.Z - m.at.Z)
		local speed = if m.state == "flees" then 22 else 6
		if way.Magnitude <= speed * dt + 0.1 then
			m.at = m.to
			if m.state == "flees" then
				m.state, m.untilTime = "gone", now + 9 + math.random() * 8
				hideMouse(m, true)
				return
			end
			m.state, m.untilTime = "sits", now + 1.5 + math.random() * 4
		else
			m.facing = math.atan2(-way.X, -way.Z)
			m.at += way.Unit * speed * dt
			bob = math.abs(math.sin(now * (if m.state == "flees" then 34 else 18))) * 0.14
		end
	else
		bob = if math.sin(now * 3 + m.home.X) > 0.6 then math.abs(math.sin(now * 16)) * 0.04 else 0 -- it nibbles
	end
	pose(m.beast, CFrame.new(m.at + Vector3.new(0, bob, 0)) * CFrame.Angles(0, m.facing, 0), {
		tail = CFrame.new(0, 0.2, 0.4) * CFrame.Angles(0.15, math.sin(now * 7 + m.home.X) * 0.5, 0),
	})
end

-- Moths ----------------------------------------------------------------------------------

local MOTHS = 7
local MOTH_SIGHT = 30
type Moth = { wings: { Part }, at: Vector3, seed: number, after: any }
local moths: { Moth } = {}
local lanterns: { BasePart } = {}
local lampAt: Vector3? = nil

local function newMoth(i: number): Moth
	local model = Instance.new("Model")
	model.Name = "Moth"
	local wings = {}
	for _ = 1, 2 do
		local wing = part(model, "Wing", Vector3.new(0.34, 0.03, 0.26), Color3.fromHex("e8dcc0"), Enum.Material.Fabric)
		table.insert(wings, wing)
	end
	model.Parent = folder
	return { wings = wings, at = Vector3.new(0, -500, 0), seed = i * 2.4, after = nil }
end

-- The brightest thing near the lamp: a spell in the air, while it flies.
local function spellNear(at: Vector3): any
	local best, near = nil, MOTH_SIGHT
	for _, shot in WovenFx.shots do
		local p = shot.pos
		if typeof(p) == "Vector3" then
			local d = (p - at).Magnitude
			if d < near then
				best, near = p, d
			end
		end
	end
	return best
end

local function stepMoths(now: number, dt: number)
	local lamp = lampAt
	local spell = lamp and spellNear(lamp)
	for i, m in moths do
		local target
		if lamp then
			local t = now * (1.3 + (i % 3) * 0.35) + m.seed
			local r = 1.2 + 0.7 * math.sin(now * 0.7 + m.seed * 3)
			local middle = if spell and i % 3 ~= 0 then spell else lamp
			target = middle + Vector3.new(math.cos(t) * r, 0.5 + math.sin(t * 1.7) * 0.8, math.sin(t) * r)
		end
		if not target then
			for _, wing in m.wings do
				wing.Transparency = 1
			end
			continue
		end
		if (m.at - target).Magnitude > 60 then
			m.at = target
		end
		m.at += (target - m.at) * math.min(1, dt * (if spell then 5 else 3))
		local flap = math.sin(now * 38 + m.seed) * 0.9
		local at = CFrame.new(m.at) * CFrame.Angles(0, now * 1.3 + m.seed, 0)
		for side, wing in m.wings do
			local s = if side == 1 then 1 else -1
			wing.Transparency = 0.1
			wing.CFrame = at * CFrame.Angles(0, 0, flap * s) * CFrame.new(0.17 * s, 0, 0)
		end
	end
end

-- The burning lantern nearest to you, looked for now and then.
local function findLamp(here: Vector3)
	lampAt = nil
	local near = 60
	for _, lamp in lanterns do
		if lamp.Parent then
			local light = lamp:FindFirstChildWhichIsA("PointLight")
			local d = (lamp.CFrame.Position - here).Magnitude
			if light and light.Enabled and d < near then
				lampAt, near = lamp.CFrame.Position, d
			end
		end
	end
end

-- The cat ----------------------------------------------------------------------------------

local cat = nil

local COATS = {
	{ "2f2a2c", "f1e8d8" },
	{ "c97f3e", "f3e2c4" },
	{ "8d8780", "e8e2d8" },
	{ "efe6d6", "d9a06a" },
}

local function newCat(at: Vector3, coat: number)
	local model = Instance.new("Model")
	model.Name = "Cat"
	local fur, light = Color3.fromHex(COATS[coat][1]), Color3.fromHex(COATS[coat][2])
	local beast: Beast = { model = model, pieces = {} }
	local body = part(model, "Body", Vector3.new(0.95, 0.9, 1.9), fur, Enum.Material.Fabric)
	piece(beast, body, CFrame.new(0, 1.05, 0.1), "body")
	piece(beast, part(model, "Bib", Vector3.new(0.7, 0.6, 0.3), light, Enum.Material.Fabric), CFrame.new(0, 1, -0.92), "body")
	piece(beast, ball(model, "Head", 1.05, fur), CFrame.new(0, 0, 0), "head")
	piece(beast, ball(model, "Muzzle", 0.45, light), CFrame.new(0, -0.16, -0.42), "head")
	for _, side in { -1, 1 } do
		local ear = part(model, "Ear", Vector3.new(0.34, 0.45, 0.16), fur, Enum.Material.Fabric)
		piece(beast, ear, CFrame.new(side * 0.3, 0.52, 0) * CFrame.Angles(0, 0, side * -0.25), "head")
		local eye = ball(model, "Eye", 0.2, Color3.fromHex("ffd76b"))
		eye.Material = Enum.Material.Neon
		piece(beast, eye, CFrame.new(side * 0.22, 0.08, -0.44), "head")
	end
	for i = 1, 4 do
		-- The front pair reaches up into the body, which rises when it sits.
		local long = if i <= 2 then 1.35 else 0.75
		piece(
			beast,
			part(model, "Leg", Vector3.new(0.28, long, 0.28), if i <= 2 then light else fur, Enum.Material.Fabric),
			CFrame.new(0, long / 2 - 0.75, 0),
			`leg{i}`
		)
	end
	piece(beast, part(model, "Tail", Vector3.new(0.24, 0.24, 1), fur, Enum.Material.Fabric), CFrame.new(0, 0, 0.5), "tail")
	piece(beast, part(model, "TailTip", Vector3.new(0.22, 0.22, 0.8), light, Enum.Material.Fabric), CFrame.new(0, 0, 0.4), "tip")
	local prompt = Instance.new("ProximityPrompt")
	prompt.ActionText = "Stroke it"
	prompt.ObjectText = "The cat"
	prompt.MaxActivationDistance = 7
	prompt.RequiresLineOfSight = false
	prompt.HoldDuration = 0
	prompt.Parent = body
	model.Parent = folder
	local c = { beast = beast, body = body, at = at, facing = 0, speed = 0, sit = 0, purrUntil = 0, still = 0, hunt = nil, sleeps = false }
	prompt.Triggered:Connect(function()
		c.purrUntil = os.clock() + 4
		Sounds.at("purr", c.at, 1)
		SpellFx.burst(c.at + Vector3.new(0, 2.4, 0), Color3.fromHex("ff8f9b"), 7, 0.35)
	end)
	return c
end

local LEGS = { Vector3.new(-0.3, 0.75, -0.6), Vector3.new(0.3, 0.75, -0.6), Vector3.new(-0.3, 0.75, 0.8), Vector3.new(0.3, 0.75, 0.8) }

local function drawCat(c, now: number)
	local step = now * 11
	local stride = math.clamp(c.speed / 12, 0, 1)
	local sit = c.sit
	local purr = if now < c.purrUntil then math.sin(now * 60) * 0.02 else 0
	local at = CFrame.new(c.at + Vector3.new(0, purr, 0)) * CFrame.Angles(0, c.facing, 0)
	local down = if c.sleeps then 0.55 else 0
	local joints = {
		body = CFrame.new(0, -down, 0) * CFrame.new(0, 0.7, 0.8) * CFrame.Angles(0.55 * sit, 0, 0) * CFrame.new(0, -0.7 - 0.5 * sit, -0.8),
		head = CFrame.new(0, 1.75 + 0.24 * sit - down * 1.7 + math.sin(now * 2) * 0.02, -1.15 + 0.3 * sit)
			* CFrame.Angles(if c.sleeps then -0.5 else 0, math.sin(now * 0.6) * 0.35 * sit, if now < c.purrUntil then 0.25 else 0),
		tail = CFrame.new(0, 1.35 - 1 * sit - down * 0.6, 1.05)
			* CFrame.Angles(0.7 * (1 - sit) * (1 - down), math.sin(now * 2.4) * 0.4 + (if c.sleeps then 1.4 else 0.6 * sit), 0),
	}
	joints.tip = joints.tail
		* CFrame.new(0, 0, 0.95)
		* CFrame.Angles(0.35 * (1 - sit), math.sin(now * 2.4 - 0.8) * 0.5 + (if c.sleeps then 1.2 else 0.7 * sit), 0)
	for i, hip in LEGS do
		local swing = math.sin(step + (if i == 1 or i == 4 then 0 else math.pi)) * 0.7 * stride
		local back = i > 2
		joints[`leg{i}`] = CFrame.new(hip - Vector3.new(0, down * 1.2 + (if back then 0.55 * sit else 0), if back then 0.35 * sit else 0))
			* CFrame.Angles(swing + (if back then -1.2 * sit elseif c.sleeps then 1.3 else 0), 0, 0)
	end
	pose(c.beast, at, joints)
end

local function catTarget(c, owner: Vector3?): (Vector3?, number)
	-- A mouse out of its hole is worth more than anybody.
	for _, m in mice do
		if m.state ~= "gone" and (m.at - c.at).Magnitude < 22 and (not owner or (owner - m.at).Magnitude < 40) then
			return m.at, if m.state == "flees" then 24 else 9
		end
	end
	if not owner then
		return nil, 0
	end
	local gap = Vector3.new(owner.X - c.at.X, 0, owner.Z - c.at.Z)
	if gap.Magnitude > 45 then
		c.at = owner - Vector3.new(0, 2.5, 0) + gap.Unit * -9 -- through a door that shut behind them
		c.at = floorAt(c.at + Vector3.new(0, 1, 0)) or c.at
	end
	if gap.Magnitude > 9 then
		return owner, math.clamp(gap.Magnitude * 1.3, 10, 26)
	end
	return nil, 0
end

local function stepCat(c, owner: Vector3?, now: number, dt: number)
	if not c.sleeps then
		local to, speed = catTarget(c, owner)
		if to and now > c.purrUntil then
			local way = Vector3.new(to.X - c.at.X, 0, to.Z - c.at.Z)
			c.still = 0
			c.speed += (speed - c.speed) * math.min(1, dt * 6)
			if way.Magnitude > 1.5 then
				local want = math.atan2(-way.X, -way.Z)
				local turn = (want - c.facing + math.pi) % (math.pi * 2) - math.pi
				c.facing += turn * math.min(1, dt * 9)
				local next = c.at + way.Unit * math.min(way.Magnitude, c.speed * dt)
				local floor = floorAt(next + Vector3.new(0, 1, 0))
				if floor then
					c.at = Vector3.new(next.X, c.at.Y + (floor.Y - c.at.Y) * math.min(1, dt * 14), next.Z)
				else
					c.at = next -- a cat jumps a gap
				end
			end
		else
			c.speed *= math.max(0, 1 - dt * 8)
			c.still += dt
		end
		c.sit += ((if c.still > 1.2 then 1 else 0) - c.sit) * math.min(1, dt * 5)
	end
	drawCat(c, now)
end

-- Where everyone goes ------------------------------------------------------------------------

local function clear()
	for _, m in mice do
		m.beast.model:Destroy()
	end
	table.clear(mice)
	if cat then
		cat.beast.model:Destroy()
		cat = nil
	end
	table.clear(lanterns)
	table.clear(ground)
	lampAt = nil
end

local WALLS = {
	{ 0, -1, Vector3.new(1, 0, 0) },
	{ 0, 1, Vector3.new(1, 0, 0) },
	{ -1, 0, Vector3.new(0, 0, 1) },
	{ 1, 0, Vector3.new(0, 0, 1) },
}

-- A new floor: mice in some of its rooms, each at the foot of a wall that
-- has no doorway in it.
local function settle(message)
	clear()
	local run = Workspace:FindFirstChild("Run")
	local geometry = run and run:FindFirstChild("Geometry")
	if geometry then
		table.insert(ground, geometry)
		for _, piece_ in geometry:GetDescendants() do
			if piece_.Name == "LanternFlame" then
				table.insert(lanterns, piece_)
			end
		end
	end
	params.FilterDescendantsInstances = ground
	local doors = {}
	for _, p in message.portals do
		doors[`{p.x},{p.z},{p.dx},{p.dz}`] = true
		doors[`{p.x + p.dx},{p.z + p.dz},{-p.dx},{-p.dz}`] = true
	end
	for _, room in message.rooms do
		if room.t == "boss" or room.t == "dark" or room.t == "yard" then
			continue
		end
		local rng = Rng.derive("mice", message.floor, room.id, #message.rooms)
		if not rng:chance(0.5) then
			continue
		end
		local own = {}
		for _, c in room.cells do
			own[`{c[1]},{c[2]}`] = true
		end
		local spots = {}
		for _, c in room.cells do
			for _, w in WALLS do
				if not own[`{c[1] + w[1]},{c[2] + w[2]}`] and not doors[`{c[1]},{c[2]},{w[1]},{w[2]}`] then
					local out = message.cell / 2 - 2.6
					local at = message.origin
						+ Vector3.new((c[1] + 0.5) * message.cell + w[1] * out, 0.5, (c[2] + 0.5) * message.cell + w[2] * out)
						+ w[3] * rng:float(-9, 9)
					table.insert(spots, { at = at, along = w[3] })
				end
			end
		end
		for _ = 1, rng:int(1, 2) do
			local spot = if #spots > 0 then table.remove(spots, rng:int(1, #spots)) else nil
			local at = spot and floorAt(spot.at)
			if at then
				table.insert(mice, newMouse(at, spot.along, rng))
			end
		end
	end
end

local function rootOf(userId: number?): Vector3?
	for _, other in Players:GetPlayers() do
		if other.UserId == userId then
			local root = other.Character and other.Character:FindFirstChild("HumanoidRootPart")
			return root and root.Position
		end
	end
	return nil
end

-- By the great fire, when nobody is climbing.
local HOME = Vector3.new(8, 0, 60)

local since = 1
function Critters.step(dt: number)
	since += dt
	dt = math.min(dt, 0.1)
	local now = os.clock()
	local inRun = player:GetAttribute("InRun") == true
	local here = rootOf(player.UserId)
	if not here then
		return
	end
	local owner = if inRun then runState:GetAttribute("Cat") else nil
	if since > 0.5 then
		since = 0
		findLamp(here)
		if cat and (cat.owner ~= owner or cat.home ~= not inRun) then
			cat.beast.model:Destroy()
			cat = nil
		end
		if not cat then
			if not inRun and Workspace:FindFirstChild("Hearth") then
				cat = newCat(HOME, 2)
				cat.sleeps, cat.home, cat.facing = true, true, 0.9
			elseif owner and rootOf(owner) then
				local at = rootOf(owner)
				cat = newCat(floorAt(at + Vector3.new(6, 0, 4)) or at - Vector3.new(0, 3, 0), 1 + owner % #COATS)
				cat.owner, cat.home = owner, false
			end
		end
	end
	for _, m in mice do
		if (m.home - here).Magnitude < FAR then
			-- Whoever is nearest, of all the climbers and the cat.
			local near, gap = nil, math.huge
			for _, other in Players:GetPlayers() do
				local at = rootOf(other.UserId)
				local d = if at then (at - m.at).Magnitude else math.huge
				if d < gap then
					near, gap = at, d
				end
			end
			if cat and (cat.at - m.at).Magnitude < math.min(gap, 9) then
				near = cat.at
			end
			stepMouse(m, near, now, dt)
		end
	end
	if inRun then
		stepMoths(now, dt)
	end
	if cat and (cat.at - here).Magnitude < 160 then
		stepCat(cat, owner and rootOf(owner), now, dt)
	end
end

function Critters.start()
	folder = Instance.new("Folder")
	folder.Name = "Critters"
	folder.Parent = Workspace
	for i = 1, MOTHS do
		moths[i] = newMoth(i)
	end
	Net.event("Map").OnClientEvent:Connect(function(message)
		if message.op == "floor" then
			-- The floor's walls may still be on their way here.
			task.delay(1, settle, message)
		end
	end)
	player:GetAttributeChangedSignal("InRun"):Connect(clear)
	RunService.RenderStepped:Connect(Critters.step)
end

-- For the tests.
Critters.mice = mice
function Critters.cat()
	return cat
end

return Critters
