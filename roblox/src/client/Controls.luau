--!strict
-- Casting, dashing and switching view during a climb.
--   Mouse and keyboard: hold left click to cast, Shift or Q to dash, F to use
--   your held item, B to light a bomb, V for view.
--   Gamepad: right trigger casts, left shoulder dashes, right shoulder uses
--   the item, d-pad down lights a bomb, Y switches view.
--   Touch: CAST, DASH, ITEM, BOMB, JUMP and VIEW buttons; swipe on the right,
--   or drag a thumb held on CAST, to look.
--   While downed, C (gamepad X) moves the camera on to the next teammate.
--   Pings and quick chat are in Callouts.
-- The server checks every cast and dash; this side only asks, and moves you
-- at once so a dash never waits for the network.

local ContextActionService = game:GetService("ContextActionService")
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Config = require(Shared.Config)
local Net = require(Shared.Net)

local CameraController = require(script.Parent.CameraController)
local Sounds = require(script.Parent.Sounds)
local SpellFx = require(script.Parent.SpellFx)

local Controls = {}

local player = Players.LocalPlayer
local castEvent = Net.event("Cast")
local dashEvent = Net.event("Dash")
local actEvent = Net.event("Act")

local firing = false
local nextCast = 0
local dashReady = 0
local lastInputAssisted = false
local blocked: () -> boolean = function()
	return false
end

function Controls.setBlockedCheck(fn: () -> boolean)
	blocked = fn
end

local function canAct(): boolean
	return player:GetAttribute("InRun") == true
		and player:GetAttribute("Downed") ~= true
		and (player:GetAttribute("BookName") or "") ~= ""
		and not blocked()
end

local function rootPart(): BasePart?
	local c = player.Character
	return c and c:FindFirstChild("HumanoidRootPart") :: BasePart?
end

-- In the Hearth a dash is just for fun (and to show off a dash trail).
local function canStroll(): boolean
	return player:GetAttribute("InRun") ~= true and not blocked()
end

function Controls.dash()
	if not canAct() and not canStroll() then
		return
	end
	local now = os.clock()
	if now < dashReady then
		return
	end
	local root = rootPart()
	local humanoid = player.Character and player.Character:FindFirstChildOfClass("Humanoid")
	if not root or not humanoid then
		return
	end
	dashReady = now + ((player:GetAttribute("DashCooldown") :: number?) or Config.DASH_COOLDOWN)
	local dir = humanoid.MoveDirection
	if dir.Magnitude < 0.1 then
		dir = CameraController.flatLook()
	end
	dir = Vector3.new(dir.X, 0, dir.Z).Unit
	dashEvent:FireServer(dir)
	local attachment = root:FindFirstChild("RootAttachment") :: Attachment?
	if not attachment then
		return
	end
	local push = Instance.new("LinearVelocity")
	push.Attachment0 = attachment
	push.RelativeTo = Enum.ActuatorRelativeTo.World
	push.VelocityConstraintMode = Enum.VelocityConstraintMode.Plane
	push.PrimaryTangentAxis = Vector3.xAxis
	push.SecondaryTangentAxis = Vector3.zAxis
	push.PlaneVelocity = Vector2.new(dir.X, dir.Z) * Config.DASH_SPEED
	push.MaxForce = 1e6
	push.Parent = root
	task.delay(Config.DASH_TIME, function()
		push:Destroy()
	end)
	SpellFx.ring(root.Position - Vector3.new(0, 2.8, 0), 4, Color3.fromHex("9a8f7a"), 0.3)
	Sounds.play("dash", 1, 0.95 + math.random() * 0.1)
end

-- Seconds until the dash is back, for the DASH ring.
function Controls.dashLeft(): number
	return math.max(0, dashReady - os.clock())
end

-- A jump from the touch JUMP button (Roblox's own is hidden in a climb so
-- the buttons can sit together the way the original lays them out).
function Controls.jump()
	local humanoid = player.Character and player.Character:FindFirstChildOfClass("Humanoid")
	if humanoid and humanoid.FloorMaterial ~= Enum.Material.Air and player:GetAttribute("Downed") ~= true then
		humanoid:ChangeState(Enum.HumanoidStateType.Jumping)
	end
end

function Controls.useItem()
	if canAct() and (player:GetAttribute("Active") or "") ~= "" then
		actEvent:FireServer("item")
	end
end

function Controls.bomb()
	if canAct() then
		actEvent:FireServer("bomb")
	end
end

function Controls.setFiring(on: boolean, assisted: boolean?)
	firing = on
	lastInputAssisted = assisted == true
end

local function tryCast()
	if not firing or not canAct() then
		return
	end
	local now = os.clock()
	if now < nextCast then
		return
	end
	local root = rootPart()
	if not root then
		return
	end
	nextCast = now + ((player:GetAttribute("BookCooldown") :: number?) or 0.3)
	local origin = root.Position + Vector3.new(0, 1.4, 0) + CameraController.flatLook() * 2
	local aim = CameraController.aim(origin)
	castEvent:FireServer(aim, lastInputAssisted)
end

local function bind(name: string, fn: (Enum.UserInputState) -> (), ...: Enum.KeyCode | Enum.UserInputType)
	ContextActionService:BindAction(name, function(_, state)
		if player:GetAttribute("InRun") ~= true then
			return Enum.ContextActionResult.Pass
		end
		fn(state)
		return Enum.ContextActionResult.Sink
	end, false, ...)
end

function Controls.start()
	UserInputService.InputBegan:Connect(function(input, processed)
		if processed then
			return
		end
		if input.UserInputType == Enum.UserInputType.MouseButton1 then
			Controls.setFiring(true, false)
		end
	end)
	UserInputService.InputEnded:Connect(function(input)
		if input.UserInputType == Enum.UserInputType.MouseButton1 then
			Controls.setFiring(false)
		end
	end)
	bind("EmberkeepFirePad", function(state)
		Controls.setFiring(state == Enum.UserInputState.Begin or state == Enum.UserInputState.Change, true)
	end, Enum.KeyCode.ButtonR2)
	bind("EmberkeepDash", function(state)
		if state == Enum.UserInputState.Begin then
			Controls.dash()
		end
	end, Enum.KeyCode.LeftShift, Enum.KeyCode.Q, Enum.KeyCode.ButtonL1)
	bind("EmberkeepItem", function(state)
		if state == Enum.UserInputState.Begin then
			Controls.useItem()
		end
	end, Enum.KeyCode.F, Enum.KeyCode.ButtonR1)
	bind("EmberkeepBomb", function(state)
		if state == Enum.UserInputState.Begin then
			Controls.bomb()
		end
	end, Enum.KeyCode.B, Enum.KeyCode.DPadDown)
	-- Only while downed: gamepad X also answers prompts.
	ContextActionService:BindAction("EmberkeepWatch", function(_, state)
		if player:GetAttribute("InRun") ~= true or player:GetAttribute("Downed") ~= true then
			return Enum.ContextActionResult.Pass
		end
		if state == Enum.UserInputState.Begin then
			CameraController.nextWatch()
		end
		return Enum.ContextActionResult.Sink
	end, false, Enum.KeyCode.C, Enum.KeyCode.ButtonX)
	bind("EmberkeepView", function(state)
		if state == Enum.UserInputState.Begin then
			CameraController.toggleView()
		end
	end, Enum.KeyCode.V, Enum.KeyCode.ButtonY)
	RunService.RenderStepped:Connect(tryCast)
end

return Controls
