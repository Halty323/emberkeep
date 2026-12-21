--!strict
-- The climb's camera: over the shoulder in third person by default, first
-- person as a toggle (V, gamepad Y, or the VIEW button on touch). Your
-- character always faces where the camera looks, like shift-lock, so
-- spells go where the crosshair is.
--
-- In the Hearth the normal Roblox camera is used.

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local Settings = require(script.Parent.Settings)

local CameraController = {}

local player = Players.LocalPlayer
local camera = Workspace.CurrentCamera

local MOUSE_SENSITIVITY = 0.0035
local TOUCH_SENSITIVITY = 0.006
local GAMEPAD_SPEED = 3.2
local DISTANCE = 14
local SHOULDER = 2.4
local HEIGHT = 1.6
local MIN_PITCH, MAX_PITCH = math.rad(-70), math.rad(60)

local yaw = 0
local pitch = math.rad(-12)
local firstPerson = false
local active = false
local cursorFree: () -> boolean = function()
	return false
end
local gamepadLook = Vector2.zero
local lookTouch: InputObject? = nil
local lookTouchLast: Vector3? = nil
local shake = 0

function CameraController.setCursorCheck(fn: () -> boolean)
	cursorFree = fn
end

function CameraController.isFirstPerson(): boolean
	return firstPerson
end

function CameraController.toggleView()
	firstPerson = not firstPerson
end

-- A touch that began on a button (CAST) also turns the camera as it drags,
-- so you can keep casting while you turn.
function CameraController.takeTouch(input: InputObject)
	lookTouch = input
	lookTouchLast = input.Position
end

function CameraController.shake(amount: number)
	if Settings.get("shake") == false then
		return
	end
	shake = math.max(shake, amount)
end

-- Watching a teammate while your light is out: the camera follows a
-- standing teammate instead of your wisp. C (gamepad X, or a tap on the
-- downed bar) moves on to the next teammate, and then back to you.
local watched: Player? = nil
local watchSelf = false

local function standing(p: Player): BasePart?
	if p == player or p:GetAttribute("InRun") ~= true or p:GetAttribute("Downed") == true then
		return nil
	end
	local c = p.Character
	return c and c:FindFirstChild("HumanoidRootPart") :: BasePart?
end

local function teammates(): { Player }
	local list = {}
	for _, p in Players:GetPlayers() do
		if standing(p) then
			table.insert(list, p)
		end
	end
	table.sort(list, function(a, b)
		return a.UserId < b.UserId
	end)
	return list
end

-- Who the camera follows now, if not you.
function CameraController.watching(): Player?
	if player:GetAttribute("Downed") ~= true or watchSelf then
		return nil
	end
	if watched and standing(watched) then
		return watched
	end
	-- The nearest standing teammate.
	local own = player.Character and player.Character:FindFirstChild("HumanoidRootPart") :: BasePart?
	local best, bestGap = nil, math.huge
	for _, p in teammates() do
		local r = standing(p) :: BasePart
		local gap = if own then (r.Position - own.Position).Magnitude else 0
		if gap < bestGap then
			best, bestGap = p, gap
		end
	end
	watched = best
	return best
end

function CameraController.nextWatch()
	if player:GetAttribute("Downed") ~= true then
		return
	end
	local list = teammates()
	if #list == 0 then
		return
	end
	if watchSelf then
		watchSelf = false
		watched = list[1]
		return
	end
	local index = if watched then table.find(list, watched) else nil
	if index and index < #list then
		watched = list[index + 1]
	else
		watchSelf = true
		watched = nil
	end
end

local function character(): (Model?, BasePart?, Humanoid?)
	local c = player.Character
	if not c then
		return nil, nil, nil
	end
	return c, c:FindFirstChild("HumanoidRootPart") :: BasePart?, c:FindFirstChildOfClass("Humanoid")
end

local function setActive(on: boolean)
	if on == active then
		return
	end
	active = on
	local _, root, humanoid = character()
	if on then
		camera.CameraType = Enum.CameraType.Scriptable
		if root then
			local look = root.CFrame.LookVector
			yaw = math.atan2(-look.X, -look.Z)
		end
	else
		camera.CameraType = Enum.CameraType.Custom
		UserInputService.MouseBehavior = Enum.MouseBehavior.Default
		UserInputService.MouseIconEnabled = true
		if humanoid then
			humanoid.AutoRotate = true
			camera.CameraSubject = humanoid
		end
		local c = player.Character
		if c then
			for _, d in c:GetDescendants() do
				if d:IsA("BasePart") then
					d.LocalTransparencyModifier = 0
				end
			end
		end
	end
end

-- Where the crosshair points, as a direction from where spells leave.
function CameraController.aim(origin: Vector3): Vector3
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	local exclude: { Instance } = {}
	for _, p in Players:GetPlayers() do
		if p.Character then
			table.insert(exclude, p.Character)
		end
	end
	local fx = Workspace:FindFirstChild("SpellFx")
	if fx then
		table.insert(exclude, fx)
	end
	params.FilterDescendantsInstances = exclude
	local from = camera.CFrame.Position
	local look = camera.CFrame.LookVector
	local hit = Workspace:Raycast(from, look * 400, params)
	local point = if hit then hit.Position else from + look * 400
	local dir = point - origin
	-- A wall right at your shoulder: just shoot where the camera looks.
	if dir.Magnitude < 6 or dir.Unit:Dot(look) < 0.2 then
		return look
	end
	return dir.Unit
end

function CameraController.flatLook(): Vector3
	return Vector3.new(-math.sin(yaw), 0, -math.cos(yaw))
end

local function update(dt: number)
	local inRun = player:GetAttribute("InRun") == true
	setActive(inRun)
	if not active then
		return
	end
	local c, root, humanoid = character()
	if not c or not root or not humanoid then
		return
	end
	local free = cursorFree()
	UserInputService.MouseBehavior = if free then Enum.MouseBehavior.Default else Enum.MouseBehavior.LockCenter
	UserInputService.MouseIconEnabled = free
	-- Gamepad right stick.
	if gamepadLook.Magnitude > 0.15 then
		local k = GAMEPAD_SPEED * Settings.get("sensitivity")
		yaw -= gamepadLook.X * k * dt
		pitch = math.clamp(pitch + gamepadLook.Y * k * 0.7 * dt, MIN_PITCH, MAX_PITCH)
	end
	humanoid.AutoRotate = false
	local rotation = CFrame.Angles(0, yaw, 0) * CFrame.Angles(pitch, 0, 0)
	-- The character faces the camera's heading.
	root.CFrame = CFrame.new(root.Position) * CFrame.Angles(0, yaw, 0)
	local focus = root.Position + Vector3.new(0, HEIGHT, 0)
	local target = CameraController.watching()
	local targetRoot = target and standing(target)
	if targetRoot then
		focus = targetRoot.Position + Vector3.new(0, HEIGHT, 0)
	elseif player:GetAttribute("Downed") ~= true then
		watchSelf = false
		watched = nil
	end
	local position: Vector3
	local hide = 0
	if firstPerson and not targetRoot then
		local head = c:FindFirstChild("Head") :: BasePart?
		position = if head then head.Position + Vector3.new(0, 0.3, 0) else focus + Vector3.new(0, 1, 0)
		hide = 1
	else
		local desired = focus + rotation:VectorToWorldSpace(Vector3.new(SHOULDER, HEIGHT * 0.6, DISTANCE))
		local params = RaycastParams.new()
		params.FilterType = Enum.RaycastFilterType.Exclude
		local exclude: { Instance } = { c }
		if targetRoot and targetRoot.Parent then
			table.insert(exclude, targetRoot.Parent)
		end
		for _, name in { "SpellFx", "Pickups" } do
			local f = Workspace:FindFirstChild(name)
			if f then
				table.insert(exclude, f)
			end
		end
		local run = Workspace:FindFirstChild("Run")
		local foes = run and run:FindFirstChild("Foes")
		if foes then
			table.insert(exclude, foes)
		end
		params.FilterDescendantsInstances = exclude
		local hit = Workspace:Raycast(focus, desired - focus, params)
		position = if hit then hit.Position + hit.Normal * 0.6 else desired
		-- Fade the character when the camera is pushed right up to it.
		local closeness = (position - focus).Magnitude
		hide = if closeness < 4 then 0.7 else 0
	end
	for _, d in c:GetDescendants() do
		if d:IsA("BasePart") then
			d.LocalTransparencyModifier = hide
		end
	end
	local shakeOffset = Vector3.zero
	if shake > 0 then
		shake = math.max(0, shake - dt * 2.5)
		shakeOffset = Vector3.new(math.random() - 0.5, math.random() - 0.5, math.random() - 0.5) * shake
	end
	camera.CFrame = CFrame.new(position + shakeOffset) * rotation
	camera.Focus = CFrame.new(focus)
end

function CameraController.start()
	UserInputService.InputChanged:Connect(function(input)
		if not active then
			return
		end
		if input.UserInputType == Enum.UserInputType.MouseMovement and not cursorFree() then
			local k = MOUSE_SENSITIVITY * Settings.get("sensitivity")
			yaw -= input.Delta.X * k
			pitch = math.clamp(pitch - input.Delta.Y * k, MIN_PITCH, MAX_PITCH)
		elseif input.UserInputType == Enum.UserInputType.Gamepad1 and input.KeyCode == Enum.KeyCode.Thumbstick2 then
			gamepadLook = Vector2.new(input.Position.X, input.Position.Y)
		elseif input.UserInputType == Enum.UserInputType.Touch and input == lookTouch then
			local last = lookTouchLast or input.Position
			local delta = input.Position - last
			lookTouchLast = input.Position
			local k = TOUCH_SENSITIVITY * Settings.get("sensitivity")
			yaw -= delta.X * k
			pitch = math.clamp(pitch - delta.Y * k, MIN_PITCH, MAX_PITCH)
		end
	end)
	-- Touch: a swipe that starts on the right of the screen turns the camera.
	UserInputService.TouchStarted:Connect(function(input, processed)
		if not active or processed or lookTouch then
			return
		end
		if input.Position.X > camera.ViewportSize.X * 0.4 then
			lookTouch = input
			lookTouchLast = input.Position
		end
	end)
	UserInputService.TouchEnded:Connect(function(input)
		if input == lookTouch then
			lookTouch = nil
			lookTouchLast = nil
		end
	end)
	RunService:BindToRenderStep("EmberkeepCamera", Enum.RenderPriority.Camera.Value + 1, update)
end

return CameraController
