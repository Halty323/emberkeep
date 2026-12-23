--!strict
-- Builds cosmetics from their recipes (shared/Cosmetics `look`): lanterns,
-- familiars and nameplates, out of parts, lights and particles. The server
-- hangs lanterns and nameplates on characters; clients build familiars and
-- the Satchel's previews from the same code, so a cosmetic looks the same
-- everywhere.

local Cosmetics = require(script.Parent.Cosmetics)

local LookKit = {}

local function hex(value: any, fallback: string): Color3
	return Cosmetics.color(value, Color3.fromHex(fallback))
end

local function piece(
	parent: Instance,
	name: string,
	size: Vector3,
	offset: CFrame,
	color: Color3,
	material: Enum.Material,
	shape: Enum.PartType?
): Part
	local p = Instance.new("Part")
	p.Name = name
	p.Size = size
	p.CFrame = offset
	p.Color = color
	p.Material = material
	if shape == Enum.PartType.Ball and (size.X ~= size.Y or size.Y ~= size.Z) then
		-- A Ball is only as wide as its shortest side; this is an egg.
		local egg = Instance.new("SpecialMesh")
		egg.MeshType = Enum.MeshType.Sphere
		egg.Parent = p
	else
		p.Shape = shape or Enum.PartType.Block
	end
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.CastShadow = false
	p.Massless = true
	p.Anchored = true
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	p.Parent = parent
	return p
end

-- A cylinder standing up (Roblox cylinders lie along X).
local function upright(
	parent: Instance,
	name: string,
	diameter: number,
	height: number,
	at: Vector3,
	color: Color3,
	material: Enum.Material
): Part
	return piece(
		parent,
		name,
		Vector3.new(height, diameter, diameter),
		CFrame.new(at) * CFrame.Angles(0, 0, math.rad(90)),
		color,
		material,
		Enum.PartType.Cylinder
	)
end

-- Gathers every part under one root so the model moves as one: welded for
-- a model hung on a character, anchored for one a client moves itself.
local function finish(model: Model, root: BasePart, welded: boolean)
	model.PrimaryPart = root
	for _, d in model:GetDescendants() do
		if d:IsA("BasePart") and d ~= root then
			if welded then
				local weld = Instance.new("WeldConstraint")
				weld.Part0 = root
				weld.Part1 = d
				weld.Parent = d
				d.Anchored = false
			end
		end
	end
	root.Anchored = not welded
end

-- A lantern about a stud and a half tall, centred on its root, with a flame
-- that lights the ground around it.
function LookKit.lantern(look: { [string]: any }, welded: boolean): Model
	local model = Instance.new("Model")
	model.Name = "CosLantern"
	local frame = hex(look.frame, "b8863b")
	local glass = hex(look.glass, "ffe3a8")
	local flameColor = hex(look.flame, "ffb14e")
	local shape = look.shape or "round"
	local root = piece(model, "Root", Vector3.new(0.2, 0.2, 0.2), CFrame.new(), frame, Enum.Material.Metal)
	root.Transparency = 1
	local body: Part
	if shape == "box" then
		body = piece(model, "Glass", Vector3.new(0.8, 1, 0.8), CFrame.new(), glass, Enum.Material.Glass)
		for _, x in { -0.42, 0.42 } do
			for _, z in { -0.42, 0.42 } do
				piece(model, "Edge", Vector3.new(0.1, 1.1, 0.1), CFrame.new(x, 0, z), frame, Enum.Material.Metal)
			end
		end
	elseif shape == "tall" then
		body = upright(model, "Glass", 0.7, 1.3, Vector3.zero, glass, Enum.Material.Glass)
	elseif shape == "orb" then
		body = piece(model, "Glass", Vector3.one, CFrame.new(), glass, Enum.Material.Glass, Enum.PartType.Ball)
		local ring = upright(model, "Ring", 1.15, 0.12, Vector3.zero, frame, Enum.Material.Metal)
		ring.CFrame = CFrame.Angles(math.rad(90), 0, 0)
	elseif shape == "star" then
		body = piece(model, "Glass", Vector3.one * 0.72, CFrame.new(), glass, Enum.Material.Glass)
		body.CFrame = CFrame.Angles(math.rad(45), math.rad(35), 0)
		for i = 0, 7 do
			local spin = CFrame.Angles(0, 0, math.rad(i * 45))
			local long = i % 2 == 0
			piece(
				model,
				"Ray",
				Vector3.new(0.16, if long then 0.75 else 0.4, 0.16),
				spin * CFrame.new(0, if long then 0.72 else 0.55, 0),
				glass:Lerp(Color3.new(1, 1, 1), 0.4),
				Enum.Material.Neon
			)
		end
	elseif shape == "moon" then
		-- A crescent: a disc of short pieces round three quarters of a ring.
		body = piece(model, "Glass", Vector3.one * 0.55, CFrame.new(0.12, 0, 0), glass, Enum.Material.Glass, Enum.PartType.Ball)
		for i = 0, 10 do
			local a = math.rad(50 + i * 26)
			local thick = 0.12 + 0.2 * math.sin(i / 10 * math.pi)
			piece(
				model,
				"Crescent",
				Vector3.new(thick, 0.34, 0.2),
				CFrame.Angles(0, 0, a) * CFrame.new(0.62, 0, 0),
				frame,
				Enum.Material.Neon
			)
		end
	elseif shape == "cage" then
		body = upright(model, "Glass", 0.62, 1.05, Vector3.zero, glass, Enum.Material.Glass)
		for i = 0, 7 do
			local a = i * math.pi / 4
			piece(
				model,
				"Bar",
				Vector3.new(0.07, 1.15, 0.07),
				CFrame.new(math.cos(a) * 0.45, 0, math.sin(a) * 0.45),
				frame,
				Enum.Material.Metal
			)
		end
		upright(model, "Band", 0.98, 0.08, Vector3.zero, frame, Enum.Material.Metal)
	elseif shape == "hive" then
		body = upright(model, "Glass", 0.95, 0.36, Vector3.zero, glass, Enum.Material.Glass)
		upright(model, "Comb", 0.78, 0.3, Vector3.new(0, 0.32, 0), glass, Enum.Material.Glass).Transparency = 0.35
		upright(model, "Comb", 0.78, 0.3, Vector3.new(0, -0.32, 0), glass, Enum.Material.Glass).Transparency = 0.35
		for _, y in { -0.17, 0.17 } do
			upright(model, "Band", 1, 0.07, Vector3.new(0, y, 0), frame, Enum.Material.Wood)
		end
	elseif shape == "crown" then
		body = piece(model, "Glass", Vector3.one * 0.95, CFrame.new(), glass, Enum.Material.Glass, Enum.PartType.Ball)
		upright(model, "Circlet", 1.08, 0.2, Vector3.new(0, 0.1, 0), frame, Enum.Material.Metal)
		for i = 0, 5 do
			local a = i * math.pi / 3
			piece(
				model,
				"Point",
				Vector3.new(0.18, 0.42, 0.1),
				CFrame.new(math.cos(a) * 0.5, 0.36, math.sin(a) * 0.5) * CFrame.Angles(0, -a + math.pi / 2, 0),
				frame,
				Enum.Material.Metal
			)
			piece(
				model,
				"Gem",
				Vector3.one * 0.13,
				CFrame.new(math.cos(a) * 0.55, 0.1, math.sin(a) * 0.55),
				flameColor,
				Enum.Material.Neon,
				Enum.PartType.Ball
			)
		end
	elseif shape == "keep" then
		-- The tower itself, four windows lit.
		body = piece(model, "Glass", Vector3.new(0.66, 1, 0.66), CFrame.new(), glass, Enum.Material.Glass)
		for _, x in { -0.36, 0.36 } do
			for _, z in { -0.36, 0.36 } do
				piece(model, "Corner", Vector3.new(0.16, 1.2, 0.16), CFrame.new(x, 0.04, z), frame, Enum.Material.Wood)
				piece(model, "Merlon", Vector3.new(0.2, 0.18, 0.2), CFrame.new(x, 0.7, z), frame, Enum.Material.Wood)
			end
		end
		piece(model, "Sill", Vector3.new(0.86, 0.08, 0.86), CFrame.new(0, 0, 0), frame, Enum.Material.Wood)
	else
		body = piece(model, "Glass", Vector3.new(0.9, 0.9, 0.9), CFrame.new(), glass, Enum.Material.Glass, Enum.PartType.Ball)
	end
	body.Transparency = 0.45
	-- Where the cap and the base go. (A cylinder's height is its X.)
	local h = ({ tall = 0.65, star = 0.62, moon = 0.72, cage = 0.54, hive = 0.47, keep = 0.5 } :: { [string]: number })[shape]
		or body.Size.Y / 2
	upright(model, "Cap", 0.75, 0.2, Vector3.new(0, h + 0.1, 0), frame, Enum.Material.Metal)
	upright(model, "Base", 0.8, 0.18, Vector3.new(0, -h - 0.09, 0), frame, Enum.Material.Metal)
	local handle = upright(model, "Handle", 0.5, 0.08, Vector3.new(0, h + 0.4, 0), frame, Enum.Material.Metal)
	handle.CFrame = CFrame.new(0, h + 0.4, 0) * CFrame.Angles(math.rad(90), 0, 0)
	local flame =
		piece(model, "Flame", Vector3.new(0.3, 0.42, 0.3), CFrame.new(0, -0.05, 0), flameColor, Enum.Material.Neon, Enum.PartType.Ball)
	local light = Instance.new("PointLight")
	light.Color = flameColor
	light.Range = 12
	light.Brightness = 0.9
	light.Parent = flame
	finish(model, root, welded)
	return model
end

local function eye(model: Model, at: Vector3, color: Color3, size: number?)
	piece(model, "Eye", Vector3.one * (size or 0.16), CFrame.new(at), color, Enum.Material.Neon, Enum.PartType.Ball)
end

-- A small creature, built like the foes are: soft bodies and glowing eyes.
-- Its root sits at its middle; `ground` says it walks rather than flies.
function LookKit.familiar(look: { [string]: any }): (Model, boolean)
	local model = Instance.new("Model")
	model.Name = "CosFamiliar"
	local body = hex(look.body, "ff9a4a")
	local glow = hex(look.glow, "ffd27a")
	local shape = look.shape or "wisp"
	local root = piece(model, "Root", Vector3.one * 0.2, CFrame.new(), body, Enum.Material.SmoothPlastic)
	root.Transparency = 1
	local ground = false
	if shape == "wisp" then
		local core = piece(model, "Core", Vector3.one * 0.7, CFrame.new(), glow, Enum.Material.Neon, Enum.PartType.Ball)
		local halo = piece(model, "Halo", Vector3.one * 1.1, CFrame.new(), body, Enum.Material.Neon, Enum.PartType.Ball)
		halo.Transparency = 0.6
		local fire = Instance.new("ParticleEmitter")
		fire.Color = ColorSequence.new(glow, body)
		fire.LightEmission = 1
		fire.Size = NumberSequence.new(0.35, 0)
		fire.Lifetime = NumberRange.new(0.4, 0.7)
		fire.Rate = 18
		fire.Speed = NumberRange.new(1, 2)
		fire.SpreadAngle = Vector2.new(20, 20)
		fire.EmissionDirection = Enum.NormalId.Top
		fire.Parent = core
	elseif shape == "moth" then
		piece(model, "Body", Vector3.new(0.3, 0.3, 0.8), CFrame.new(), body, Enum.Material.SmoothPlastic, Enum.PartType.Ball)
		for _, side in { -1, 1 } do
			local wing = piece(
				model,
				"Wing",
				Vector3.new(0.9, 0.05, 0.7),
				CFrame.new(side * 0.5, 0.05, 0) * CFrame.Angles(0, 0, math.rad(side * 15)),
				body,
				Enum.Material.SmoothPlastic
			)
			wing.Transparency = 0.25
			wing:SetAttribute("Flap", side)
		end
		eye(model, Vector3.new(-0.08, 0.08, -0.38), glow, 0.1)
		eye(model, Vector3.new(0.08, 0.08, -0.38), glow, 0.1)
	elseif shape == "bird" or shape == "owl" then
		local big = shape == "owl"
		local s = if big then 1.2 else 0.8
		local material = if big then Enum.Material.SmoothPlastic else Enum.Material.Glass
		local b = piece(model, "Body", Vector3.new(0.7, 0.75, 0.8) * s, CFrame.new(), body, material, Enum.PartType.Ball)
		if not big then
			b.Transparency = 0.2
		end
		piece(model, "Head", Vector3.one * 0.5 * s, CFrame.new(0, 0.45 * s, -0.25 * s), body, material, Enum.PartType.Ball)
		piece(model, "Beak", Vector3.new(0.12, 0.1, 0.22) * s, CFrame.new(0, 0.4 * s, -0.55 * s), glow, Enum.Material.SmoothPlastic)
		for _, side in { -1, 1 } do
			local wing = piece(
				model,
				"Wing",
				Vector3.new(0.12, 0.45, 0.6) * s,
				CFrame.new(side * 0.38 * s, 0, 0.05),
				body:Lerp(Color3.new(0, 0, 0), 0.2),
				material
			)
			wing:SetAttribute("Flap", side)
			eye(model, Vector3.new(side * 0.12, 0.52, -0.42) * s, glow, if big then 0.2 else 0.1)
			if big then
				piece(model, "Tuft", Vector3.new(0.1, 0.25, 0.1), CFrame.new(side * 0.16 * s, 0.7 * s, -0.22 * s), body, material)
			end
		end
	elseif shape == "pup" or shape == "cat" then
		ground = true
		local cat = shape == "cat"
		piece(model, "Body", Vector3.new(0.7, 0.6, 1.2), CFrame.new(0, 0, 0), body, Enum.Material.SmoothPlastic, Enum.PartType.Ball)
		piece(model, "Head", Vector3.one * 0.6, CFrame.new(0, 0.35, -0.6), body, Enum.Material.SmoothPlastic, Enum.PartType.Ball)
		for _, side in { -1, 1 } do
			piece(
				model,
				"Ear",
				Vector3.new(0.14, if cat then 0.28 else 0.22, 0.14),
				CFrame.new(side * 0.18, 0.72, -0.6) * CFrame.Angles(0, 0, math.rad(-side * 12)),
				body,
				Enum.Material.SmoothPlastic
			)
			eye(model, Vector3.new(side * 0.13, 0.42, -0.88), glow, 0.12)
			for _, z in { -0.4, 0.4 } do
				piece(model, "Leg", Vector3.new(0.16, 0.4, 0.16), CFrame.new(side * 0.22, -0.4, z), body, Enum.Material.SmoothPlastic)
			end
		end
		local tail = piece(
			model,
			"Tail",
			Vector3.new(0.12, 0.12, if cat then 0.8 else 0.5),
			CFrame.new(0, if cat then 0.3 else 0.14, if cat then 0.75 else 0.7) * CFrame.Angles(math.rad(if cat then 40 else 25), 0, 0),
			if cat then body else glow,
			if cat then Enum.Material.SmoothPlastic else Enum.Material.Neon
		)
		tail:SetAttribute("Wag", 1)
		if not cat then
			-- Coals glowing through its back.
			local coals =
				piece(model, "Coals", Vector3.new(0.5, 0.2, 0.8), CFrame.new(0, 0.25, 0), glow, Enum.Material.Neon, Enum.PartType.Ball)
			coals.Transparency = 0.3
		end
	elseif shape == "beetle" then
		ground = true
		piece(model, "Shell", Vector3.new(0.8, 0.45, 1), CFrame.new(0, 0, 0), body, Enum.Material.SmoothPlastic, Enum.PartType.Ball)
		piece(model, "Glow", Vector3.new(0.55, 0.3, 0.6), CFrame.new(0, 0.12, 0.1), glow, Enum.Material.Neon, Enum.PartType.Ball)
		piece(model, "Head", Vector3.new(0.4, 0.3, 0.3), CFrame.new(0, -0.02, -0.55), body, Enum.Material.SmoothPlastic, Enum.PartType.Ball)
		for _, side in { -1, 1 } do
			eye(model, Vector3.new(side * 0.1, 0.05, -0.68), glow, 0.08)
			for _, z in { -0.3, 0, 0.3 } do
				piece(model, "Leg", Vector3.new(0.4, 0.06, 0.06), CFrame.new(side * 0.42, -0.2, z), body, Enum.Material.SmoothPlastic)
			end
		end
	elseif shape == "fox" then
		ground = true
		local fur = Enum.Material.SmoothPlastic
		local pale = body:Lerp(Color3.new(1, 1, 1), 0.55)
		piece(model, "Body", Vector3.new(0.6, 0.55, 1.15), CFrame.new(), body, fur, Enum.PartType.Ball)
		piece(model, "Chest", Vector3.new(0.45, 0.45, 0.5), CFrame.new(0, -0.02, -0.4), pale, fur, Enum.PartType.Ball)
		piece(model, "Head", Vector3.new(0.6, 0.5, 0.55), CFrame.new(0, 0.38, -0.6), body, fur, Enum.PartType.Ball)
		piece(model, "Snout", Vector3.new(0.2, 0.18, 0.36), CFrame.new(0, 0.3, -0.92), pale, fur)
		piece(model, "Nose", Vector3.one * 0.09, CFrame.new(0, 0.34, -1.1), Color3.fromHex("1c1712"), fur, Enum.PartType.Ball)
		for _, side in { -1, 1 } do
			piece(
				model,
				"Ear",
				Vector3.new(0.2, 0.36, 0.1),
				CFrame.new(side * 0.2, 0.74, -0.56) * CFrame.Angles(0, 0, math.rad(-side * 14)),
				body,
				fur
			)
			eye(model, Vector3.new(side * 0.15, 0.44, -0.86), glow, 0.1)
			for _, z in { -0.38, 0.36 } do
				piece(
					model,
					"Leg",
					Vector3.new(0.13, 0.42, 0.13),
					CFrame.new(side * 0.18, -0.4, z),
					body:Lerp(Color3.new(0, 0, 0), 0.35),
					fur
				)
			end
		end
		local brush = CFrame.new(0, 0.22, 0.85) * CFrame.Angles(math.rad(28), 0, 0)
		piece(model, "Tail", Vector3.new(0.36, 0.36, 0.95), brush, body, fur, Enum.PartType.Ball):SetAttribute("Wag", 1)
		piece(model, "TailTip", Vector3.one * 0.3, brush * CFrame.new(0, 0, 0.4), glow, Enum.Material.Neon, Enum.PartType.Ball):SetAttribute(
			"Wag",
			1
		)
	elseif shape == "bat" then
		local dark = body:Lerp(Color3.new(0, 0, 0), 0.25)
		piece(model, "Body", Vector3.new(0.5, 0.6, 0.5), CFrame.new(), body, Enum.Material.SmoothPlastic, Enum.PartType.Ball)
		piece(model, "Head", Vector3.one * 0.44, CFrame.new(0, 0.38, -0.1), body, Enum.Material.SmoothPlastic, Enum.PartType.Ball)
		for _, side in { -1, 1 } do
			piece(
				model,
				"Ear",
				Vector3.new(0.18, 0.34, 0.07),
				CFrame.new(side * 0.15, 0.7, -0.08) * CFrame.Angles(0, 0, math.rad(-side * 16)),
				dark,
				Enum.Material.SmoothPlastic
			)
			eye(model, Vector3.new(side * 0.1, 0.42, -0.3), glow, 0.1)
			for i, w in { 0.62, 0.48 } do
				local wing = piece(
					model,
					"Wing",
					Vector3.new(0.6, 0.05, w),
					CFrame.new(side * (0.2 + i * 0.42), 0.12 - i * 0.03, 0.05) * CFrame.Angles(0, 0, math.rad(side * (24 - i * 12))),
					dark,
					Enum.Material.SmoothPlastic
				)
				wing:SetAttribute("Flap", side)
			end
		end
	elseif shape == "bee" then
		piece(model, "Body", Vector3.new(0.62, 0.58, 0.85), CFrame.new(), body, Enum.Material.SmoothPlastic, Enum.PartType.Ball)
		for _, z in { -0.08, 0.2 } do
			piece(
				model,
				"Stripe",
				Vector3.new(0.14, 0.6, 0.6),
				CFrame.new(0, 0, z) * CFrame.Angles(0, math.rad(90), 0),
				Color3.fromHex("2a2018"),
				Enum.Material.SmoothPlastic,
				Enum.PartType.Cylinder
			)
		end
		piece(
			model,
			"Head",
			Vector3.one * 0.42,
			CFrame.new(0, 0.06, -0.46),
			Color3.fromHex("2a2018"),
			Enum.Material.SmoothPlastic,
			Enum.PartType.Ball
		)
		piece(model, "Sting", Vector3.new(0.08, 0.08, 0.2), CFrame.new(0, 0, 0.5), Color3.fromHex("2a2018"), Enum.Material.SmoothPlastic)
		for _, side in { -1, 1 } do
			local wing = piece(
				model,
				"Wing",
				Vector3.new(0.62, 0.04, 0.4),
				CFrame.new(side * 0.36, 0.34, 0) * CFrame.Angles(0, 0, math.rad(side * 20)),
				glow,
				Enum.Material.Glass
			)
			wing.Transparency = 0.4
			wing:SetAttribute("Flap", side)
			eye(model, Vector3.new(side * 0.12, 0.12, -0.64), glow, 0.1)
			piece(
				model,
				"Feeler",
				Vector3.new(0.04, 0.26, 0.04),
				CFrame.new(side * 0.1, 0.34, -0.52),
				Color3.fromHex("2a2018"),
				Enum.Material.SmoothPlastic
			)
		end
	elseif shape == "jelly" then
		local bell =
			piece(model, "Bell", Vector3.new(0.95, 0.7, 0.95), CFrame.new(0, 0.15, 0), body, Enum.Material.Glass, Enum.PartType.Ball)
		bell.Transparency = 0.35
		piece(model, "Heart", Vector3.one * 0.36, CFrame.new(0, 0.18, 0), glow, Enum.Material.Neon, Enum.PartType.Ball)
		for i = 0, 5 do
			local a = i * math.pi / 3
			local length = 0.5 + (i % 3) * 0.14
			local arm = piece(
				model,
				"Arm",
				Vector3.new(0.07, length, 0.07),
				CFrame.new(math.cos(a) * 0.28, -0.2 - length / 2, math.sin(a) * 0.28),
				glow,
				Enum.Material.Neon
			)
			arm.Transparency = 0.35
			arm:SetAttribute("Wag", 1)
		end
	elseif shape == "drake" then
		local hide = Enum.Material.SmoothPlastic
		local dark = body:Lerp(Color3.new(0, 0, 0), 0.3)
		piece(model, "Body", Vector3.new(0.6, 0.6, 0.95), CFrame.new(), body, hide, Enum.PartType.Ball)
		piece(model, "Belly", Vector3.new(0.44, 0.44, 0.7), CFrame.new(0, -0.12, -0.06), glow, Enum.Material.Neon, Enum.PartType.Ball).Transparency =
			0.25
		piece(model, "Neck", Vector3.new(0.26, 0.5, 0.26), CFrame.new(0, 0.3, -0.42) * CFrame.Angles(math.rad(-28), 0, 0), body, hide)
		piece(model, "Head", Vector3.new(0.42, 0.36, 0.5), CFrame.new(0, 0.58, -0.62), body, hide, Enum.PartType.Ball)
		piece(model, "Snout", Vector3.new(0.24, 0.18, 0.3), CFrame.new(0, 0.52, -0.9), body, hide)
		for _, side in { -1, 1 } do
			eye(model, Vector3.new(side * 0.14, 0.66, -0.8), glow, 0.1)
			piece(
				model,
				"Horn",
				Vector3.new(0.08, 0.3, 0.08),
				CFrame.new(side * 0.13, 0.82, -0.48) * CFrame.Angles(math.rad(35), 0, math.rad(-side * 10)),
				glow,
				hide
			)
			for i, w in { 0.7, 0.5 } do
				local wing = piece(
					model,
					"Wing",
					Vector3.new(0.52, 0.05, w),
					CFrame.new(side * (0.16 + i * 0.4), 0.26 + i * 0.06, 0.1) * CFrame.Angles(0, 0, math.rad(side * 22)),
					if i == 1 then dark else glow,
					hide
				)
				wing:SetAttribute("Flap", side)
			end
			piece(model, "Foot", Vector3.new(0.14, 0.22, 0.24), CFrame.new(side * 0.2, -0.36, 0.1), dark, hide)
		end
		for i = 1, 3 do
			local tail = piece(
				model,
				"Tail",
				Vector3.new(0.26 - i * 0.05, 0.22 - i * 0.04, 0.36),
				CFrame.new(0, 0.02 + i * 0.05, 0.35 + i * 0.28),
				if i == 3 then glow else body,
				if i == 3 then Enum.Material.Neon else hide
			)
			tail:SetAttribute("Wag", 1)
		end
	elseif shape == "golem" then
		ground = true
		local stone = Enum.Material.Slate
		piece(model, "Base", Vector3.new(0.9, 0.5, 0.9), CFrame.new(0, -0.35, 0), body, stone)
		piece(model, "Tower", Vector3.new(0.7, 0.8, 0.7), CFrame.new(0, 0.3, 0), body:Lerp(Color3.new(1, 1, 1), 0.1), stone)
		for _, x in { -0.25, 0.25 } do
			for _, z in { -0.25, 0.25 } do
				piece(model, "Merlon", Vector3.new(0.2, 0.2, 0.2), CFrame.new(x, 0.8, z), body, stone)
			end
		end
		piece(model, "Window", Vector3.new(0.2, 0.3, 0.05), CFrame.new(0, 0.35, -0.36), glow, Enum.Material.Neon)
		for _, side in { -1, 1 } do
			piece(model, "Foot", Vector3.new(0.3, 0.25, 0.4), CFrame.new(side * 0.25, -0.72, 0), body, stone)
		end
	end
	local light = Instance.new("PointLight")
	light.Color = glow
	light.Range = 7
	light.Brightness = 0.6
	light.Parent = root
	finish(model, root, false)
	return model, ground
end

-- The plate over a player's head: their name, and their title under it.
function LookKit.nameplate(
	look: { [string]: any }?,
	name: string,
	title: string,
	titleColor: Color3?,
	tag: string?, -- their guild's
	keeper: boolean? -- a Hearth Keeper's flame beside the name
): BillboardGui
	local gui = Instance.new("BillboardGui")
	gui.Name = "CosNameplate"
	gui.Size = UDim2.fromOffset(230, 56)
	gui.StudsOffset = Vector3.new(0, 2.7, 0)
	gui.MaxDistance = 70
	gui.LightInfluence = 0
	gui.AlwaysOnTop = false
	gui.ResetOnSpawn = false
	local text = if look then hex(look.text, "ffe1b0") else Color3.fromHex("fff4dc")
	local plate = Instance.new("Frame")
	plate.Name = "Plate"
	plate.AnchorPoint = Vector2.new(0.5, 0)
	plate.Position = UDim2.fromScale(0.5, 0)
	plate.Size = UDim2.fromOffset(0, 30)
	plate.AutomaticSize = Enum.AutomaticSize.X
	plate.BackgroundColor3 = Color3.fromHex("1c1712")
	plate.BackgroundTransparency = if look then 0.25 else 1
	plate.Parent = gui
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, 6)
	corner.Parent = plate
	local pad = Instance.new("UIPadding")
	pad.PaddingLeft = UDim.new(0, 8)
	pad.PaddingRight = UDim.new(0, 8)
	pad.Parent = plate
	if look then
		local stroke = Instance.new("UIStroke")
		stroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
		stroke.Color = hex(look.edge, "b8863b")
		stroke.Thickness = if look.glow then 2 else 1.5
		stroke.Parent = plate
	end
	local label = Instance.new("TextLabel")
	label.Name = "Name"
	label.BackgroundTransparency = 1
	label.Size = UDim2.fromOffset(0, 30)
	label.AutomaticSize = Enum.AutomaticSize.X
	label.Font = Enum.Font.FredokaOne
	label.TextSize = 22
	label.TextColor3 = text
	label.TextStrokeColor3 = Color3.fromHex("0c0f0d")
	label.TextStrokeTransparency = 0
	label.Text = (if keeper then "◆ " else "") .. (if tag and tag ~= "" then `[{tag}] {name}` else name)
	label.Parent = plate
	if look and look.glow then
		local shine = Instance.new("UIGradient")
		shine.Color = ColorSequence.new(text, hex(look.glow, "ffb14e"))
		shine.Rotation = 90
		shine.Parent = label
	end
	local sub = Instance.new("TextLabel")
	sub.Name = "Title"
	sub.BackgroundTransparency = 1
	sub.AnchorPoint = Vector2.new(0.5, 0)
	sub.Position = UDim2.new(0.5, 0, 0, 33)
	sub.Size = UDim2.new(1, 0, 0, 22)
	sub.Font = Enum.Font.GothamMedium
	sub.TextSize = 18
	sub.TextColor3 = titleColor or Color3.fromHex("d9c9a0")
	sub.TextStrokeColor3 = Color3.fromHex("0c0f0d")
	sub.TextStrokeTransparency = 0
	sub.Text = title
	sub.Parent = gui
	return gui
end

return LookKit
