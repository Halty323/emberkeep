--!strict
-- Foe markers, after the original's draw_threats. Round the sight, a small
-- arrowhead points toward each foe close by and off screen, larger and
-- pulsing while it winds up or charges. Once only a few foes hold the room
-- shut, every one of them is marked wherever it is: an arrowhead when it is
-- off screen, a diamond over it when it is on screen, so the last foe of a
-- fight is never lost in a dark corner.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared.Config)

local Ui = require(script.Parent.Ui)

local Markers = {}

local player = Players.LocalPlayer
local runState = ReplicatedStorage:WaitForChild("RunState")

local REACH = 6 * Config.STUDS_PER_METRE -- the original's THREAT_REACH
local FEW = 3 -- this many foes left or fewer: mark them all
local RING = 64 -- how far from the sight the arrowheads sit, before scaling
local THREAT = Color3.fromHex("ff6b47")
local LAST = Color3.fromHex("f1cc8a")

local gui: ScreenGui
local arrows: { Frame } = {}
local pins: { Frame } = {}

local function arrow(): Frame
	-- A chevron of two short bars inside a holder that turns to point.
	local holder = Instance.new("Frame")
	holder.AnchorPoint = Vector2.new(0.5, 0.5)
	holder.Size = UDim2.fromOffset(24, 24)
	holder.BackgroundTransparency = 1
	for _, side in { -1, 1 } do
		local bar = Instance.new("Frame")
		bar.Name = "Bar"
		bar.AnchorPoint = Vector2.new(0.5, 0.5)
		bar.Position = UDim2.fromScale(0.5 + side * 0.17, 0.56)
		bar.Size = UDim2.fromScale(0.56, 0.17)
		bar.Rotation = side * 40
		bar.BorderSizePixel = 0
		local stroke = Instance.new("UIStroke")
		stroke.Color = Color3.fromHex("0a0807")
		stroke.Transparency = 0.4
		stroke.Thickness = 1
		stroke.Parent = bar
		bar.Parent = holder
	end
	holder.Parent = gui
	return holder
end

local function pin(): Frame
	local d = Ui.diamond(gui, Vector2.zero, 7, LAST)
	Ui.stroke(d, Color3.fromHex("0a0807"), 1.5)
	return d
end

local function paint(holder: Frame, color: Color3, alpha: number)
	for _, bar in holder:GetChildren() do
		if bar:IsA("Frame") then
			bar.BackgroundColor3 = color
			bar.BackgroundTransparency = 1 - alpha
		end
	end
end

local function foesFolder(): Instance?
	local run = Workspace:FindFirstChild("Run")
	return run and run:FindFirstChild("Foes")
end

local function update()
	local usedArrows, usedPins = 0, 0
	local camera = Workspace.CurrentCamera
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
	local folder = foesFolder()
	if player:GetAttribute("InRun") == true and root and folder then
		local view = camera.ViewportSize
		local centre = view / 2
		local scale = Ui.scale()
		local look = camera.CFrame.LookVector
		local ahead = Vector3.new(look.X, 0, look.Z)
		ahead = if ahead.Magnitude > 0.01 then ahead.Unit else Vector3.new(0, 0, -1)
		local right = Vector3.new(-ahead.Z, 0, ahead.X)
		local left = runState:GetAttribute("Remaining")
		local few = typeof(left) == "number" and left > 0 and left <= FEW
		local now = os.clock()
		for _, model in folder:GetChildren() do
			if not model:IsA("Model") or model:GetAttribute("Foe") ~= true or model:GetAttribute("Inert") == true then
				continue
			end
			local body = model.PrimaryPart
			if not body or model:GetAttribute("Calm") == true then
				continue -- it has not noticed anyone, and nobody is told
			end
			local quarry = model:GetAttribute("Quarry") == true -- the one to catch is always shown
			local hidden = model:GetAttribute("Hidden") == true
			local striking = model:GetAttribute("Striking") == true
			local towards = body.Position - root.Position
			local gap = Vector2.new(towards.X, towards.Z).Magnitude
			local radius = body.Size.X / 2
			local reach = REACH * (if striking then 1.7 else 1) + radius
			local screen, inFront = camera:WorldToViewportPoint(body.Position)
			local margin = view.Y * 0.05
			local onScreen = inFront
				and screen.X > margin
				and screen.X < view.X - margin
				and screen.Y > margin
				and screen.Y < view.Y - margin
			if onScreen then
				if few or quarry then
					usedPins += 1
					local p = pins[usedPins] or pin()
					pins[usedPins] = p
					local top = camera:WorldToViewportPoint(body.Position + Vector3.new(0, body.Size.Y / 2 + 2.2, 0))
					p.Position = UDim2.fromOffset(top.X, top.Y)
					p.Size = UDim2.fromOffset(10 * scale, 10 * scale)
					p.BackgroundTransparency = if hidden then 0.6 else 0.1 + 0.25 * math.abs(math.sin(now * 3))
					p.Visible = true
				end
				continue
			end
			local near = gap <= reach and not hidden
			if not near and not few and not quarry then
				continue
			end
			local alpha, size, color
			if near then
				local closeness = 1 - gap / reach
				alpha = 0.35 + 0.6 * closeness
				size = 0.8 + 0.3 * closeness
				color = THREAT
				if striking then
					alpha = 0.55 + 0.45 * math.abs(math.sin(now * 14))
					size = 1.3
				end
			else
				alpha = if hidden then 0.4 else 0.85
				size = 0.85
				color = LAST
			end
			local angle = math.atan2(towards:Dot(right), towards:Dot(ahead))
			local dir = Vector2.new(math.sin(angle), -math.cos(angle))
			usedArrows += 1
			local a = arrows[usedArrows] or arrow()
			arrows[usedArrows] = a
			local at = centre + dir * (RING + 10 * size) * scale
			a.Position = UDim2.fromOffset(at.X, at.Y)
			a.Rotation = math.deg(angle)
			a.Size = UDim2.fromOffset(24 * size * scale, 24 * size * scale)
			paint(a, color, alpha)
			a.Visible = true
		end
	end
	for i = usedArrows + 1, #arrows do
		arrows[i].Visible = false
	end
	for i = usedPins + 1, #pins do
		pins[i].Visible = false
	end
end

function Markers.start()
	gui = Ui.screen("EmberkeepMarkers", 0)
	gui.ScreenInsets = Enum.ScreenInsets.None
	RunService.RenderStepped:Connect(update)
end

return Markers
