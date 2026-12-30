--!nonstrict
-- What moves in the interface, so that none of it lies dead on the screen:
-- emblems breathe, embers drift up behind an open menu, a menu rises into
-- place, and what changes on the HUD gives a small beat. Everything here is
-- small and short, and nothing waits for it.

local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")

local Motion = {}

local clock = 0
local flames: { [GuiObject]: { size: UDim2, ring: any, seed: number } } = {}
local turning: { [UIGradient]: number } = {}
local drifts: { { screen: Frame, on: boolean, sparks: { any } } } = {}
local seeds = 0

-- A flame that swells and settles, with its ring brightening in time.
function Motion.breathe(flame: GuiObject, ring: UIStroke?)
	seeds += 1.3
	flames[flame] = { size = flame.Size, ring = ring, seed = seeds }
end

-- A broken ring round something precious, turning slowly.
function Motion.turn(gradient: UIGradient, degreesPerSecond: number)
	turning[gradient] = degreesPerSecond
end

-- Embers -----------------------------------------------------------------------------------

local SPARKS = 16
local EMBERS = { Color3.fromHex("ffb14e"), Color3.fromHex("ffd38a"), Color3.fromHex("f0894a") }

local function light(spark)
	spark.x = math.random()
	spark.y = 1.02 + math.random() * 0.15
	spark.speed = 0.035 + math.random() * 0.06
	spark.sway = 0.006 + math.random() * 0.014
	spark.phase = math.random() * 7
	spark.life = 0
	spark.last = 6 + math.random() * 7
end

-- A layer of embers on `screen`, which covers the whole view. They rise only
-- while it is on.
function Motion.embers(screen: Frame): (boolean) -> ()
	local drift = { screen = screen, on = false, sparks = {} }
	for i = 1, SPARKS do
		local size = 2 + (i % 4)
		local dot = Instance.new("Frame")
		dot.Name = "Spark"
		dot.AnchorPoint = Vector2.new(0.5, 0.5)
		dot.Size = UDim2.fromOffset(size, size)
		dot.Rotation = 45
		dot.BorderSizePixel = 0
		dot.BackgroundColor3 = EMBERS[i % #EMBERS + 1]
		dot.BackgroundTransparency = 1
		dot.Parent = screen
		local spark = { dot = dot }
		light(spark)
		spark.y = math.random() -- the first ones are already on their way
		spark.life = spark.last * (1 - spark.y) * 0.6
		drift.sparks[i] = spark
	end
	table.insert(drifts, drift)
	return function(on: boolean)
		drift.on = on
	end
end

local function step(dt: number)
	clock += dt
	for flame, f in flames do
		if flame.Parent == nil then
			flames[flame] = nil
		else
			local t = clock * 2.6 + f.seed
			local swell = 1 + 0.07 * math.sin(t) + 0.03 * math.sin(t * 2.7)
			flame.Size = UDim2.fromOffset(f.size.X.Offset * swell, f.size.Y.Offset * swell)
			if f.ring then
				f.ring.Transparency = 0.6 - 0.18 * math.sin(t)
			end
		end
	end
	for gradient, speed in turning do
		if gradient.Parent == nil then
			turning[gradient] = nil
		else
			gradient.Rotation = (gradient.Rotation + speed * dt) % 360
		end
	end
	for _, drift in drifts do
		if drift.on then
			for _, spark in drift.sparks do
				spark.life += dt
				spark.y -= spark.speed * dt
				if spark.life > spark.last or spark.y < -0.03 then
					light(spark)
				end
				local dot = spark.dot
				dot.Position = UDim2.fromScale(spark.x + math.sin(clock * 0.8 + spark.phase) * spark.sway, spark.y)
				local left = math.clamp((spark.last - spark.life) / 2, 0, 1) * math.clamp(spark.life / 0.8, 0, 1)
				local twinkle = 0.75 + 0.25 * math.sin(clock * 6 + spark.phase * 3)
				dot.BackgroundTransparency = 1 - 0.85 * left * twinkle
			end
		end
	end
end
Motion.step = step

-- Menus and numbers --------------------------------------------------------------------------

-- A menu comes up into its place.
function Motion.rise(object: GuiObject, home: UDim2, from: number?, after: number?)
	object.Position = home + UDim2.fromOffset(0, from or 26)
	local how = TweenInfo.new(0.32, Enum.EasingStyle.Back, Enum.EasingDirection.Out, 0, false, after or 0)
	TweenService:Create(object, how, { Position = home }):Play()
end

-- The dark behind a menu, or a wash of colour, comes in or goes.
function Motion.fade(object: GuiObject, from: number, to: number, seconds: number)
	object.BackgroundTransparency = from
	TweenService:Create(object, TweenInfo.new(seconds, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), { BackgroundTransparency = to })
		:Play()
end

-- One beat, for something that just changed. `size` is its size at rest.
function Motion.beat(object: GuiObject, size: UDim2, much: number?)
	local k = much or 1.45
	object.Size = UDim2.new(size.X.Scale * k, size.X.Offset * k, size.Y.Scale * k, size.Y.Offset * k)
	TweenService:Create(object, TweenInfo.new(0.34, Enum.EasingStyle.Back, Enum.EasingDirection.Out), { Size = size }):Play()
end

-- A bar fills or drains to where it belongs.
function Motion.fill(bar: GuiObject, fraction: number, seconds: number?)
	TweenService:Create(bar, TweenInfo.new(seconds or 0.3, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
		Size = UDim2.fromScale(math.clamp(fraction, 0, 1), 1),
	}):Play()
end

function Motion.start()
	RunService.RenderStepped:Connect(step)
end

return Motion
