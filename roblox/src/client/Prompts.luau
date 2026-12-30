--!nonstrict
-- What you can do where you stand, in the original's place for it: a stone
-- plate at the bottom of the screen that says what is there and which key
-- (or tap) does it. It takes the place of Roblox's own bubbles for every
-- ProximityPrompt. The nearest one wins; Roblox decides which that is.

local Players = game:GetService("Players")
local ProximityPromptService = game:GetService("ProximityPromptService")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local Ui = require(script.Parent.Ui)
local Motion = require(script.Parent.Motion)

local Prompts = {}

local C = Ui.colors
local player = Players.LocalPlayer
local WIDTH, HEIGHT = 330, 66

local plate: TextButton
local top: TextLabel
local bottom: TextLabel
local bar: Frame
local shown: { { prompt: ProximityPrompt, input: Enum.ProximityPromptInputType } } = {}
local held: ProximityPrompt? = nil
local blocked: () -> boolean = function()
	return false
end

-- While a screen is open the plate waits.
function Prompts.setBlockedCheck(fn: () -> boolean)
	blocked = fn
end

-- "Press E", "Hold Y" or "Tap": what the hands on this device do.
function Prompts.how(input: Enum.ProximityPromptInputType, key: string, seconds: number): string
	if input == Enum.ProximityPromptInputType.Touch then
		return if seconds > 0 then "Hold" else "Tap"
	end
	return `{if seconds > 0 then "Hold" else "Press"} {string.gsub(key, "^Button", "")}`
end

-- Clear of what else stands at the bottom: the menu bar and the pad's panel
-- in the Hearth, the room's line and the small notices in a climb.
local function home(): UDim2
	local up
	if player:GetAttribute("InRun") == true then
		up = 128 * Ui.scale()
	else
		up = 26 + 92 * math.max(0.75 * Ui.GROW, Ui.scale())
		if player:GetAttribute("Pad") ~= nil then
			up += 118 * Ui.scale()
		end
	end
	return UDim2.new(0.5, 0, 1, -math.floor(up))
end

local current: ProximityPrompt? = nil
local function refresh()
	local last = shown[#shown]
	local prompt = last and last.prompt
	if not prompt or blocked() then
		plate.Visible = false
		current = nil
		return
	end
	local object, action = prompt.ObjectText, prompt.ActionText
	top.Text = if object ~= "" then object else action
	local key = if last.input == Enum.ProximityPromptInputType.Gamepad then prompt.GamepadKeyCode else prompt.KeyboardKeyCode
	local how = Prompts.how(last.input, key.Name, prompt.HoldDuration)
	bottom.Text = if object ~= "" then `{how}  ·  {action}` else how
	local at = home()
	if current ~= prompt then
		current = prompt
		bar.Size = UDim2.fromOffset(0, 3)
		Motion.rise(plate, at, 14)
	elseif held == nil then
		plate.Position = at
	end
	plate.Visible = true
end

local function forget(prompt: ProximityPrompt)
	for i = #shown, 1, -1 do
		if shown[i].prompt == prompt then
			table.remove(shown, i)
		end
	end
	if held == prompt then
		held = nil
	end
end

local function fill(to: number, seconds: number)
	TweenService:Create(bar, TweenInfo.new(seconds, Enum.EasingStyle.Linear), { Size = UDim2.new(to, -28 * to, 0, 3) }):Play()
end

function Prompts.start()
	local gui = Ui.screen("EmberkeepInteract", 2)
	gui.ScreenInsets = Enum.ScreenInsets.DeviceSafeInsets
	local face
	plate, face = Ui.tile(gui, {
		Name = "Interact",
		AnchorPoint = Vector2.new(0.5, 1),
		Position = home(),
		Size = UDim2.fromOffset(WIDTH, HEIGHT),
		BackgroundTransparency = 0.08,
		Visible = false,
	}, C.gold:Lerp(C.panelEdge, 0.5), 5)
	-- As large as the menu bar on a phone: a thumb has to find it.
	Ui.fitTo(plate, 1280 / Ui.GROW, 720 / Ui.GROW, 0.7)
	top = Ui.text(face, "", 19, C.gold, {
		Position = UDim2.fromOffset(14, 8),
		Size = UDim2.new(1, -28, 0, 26),
		TextXAlignment = Enum.TextXAlignment.Center,
	})
	bottom = Ui.text(face, "", 15, C.text, {
		Position = UDim2.fromOffset(14, 34),
		Size = UDim2.new(1, -28, 0, 21),
		TextXAlignment = Enum.TextXAlignment.Center,
		Font = Ui.bodyFont,
	})
	bar = Ui.frame(face, {
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.new(0.5, 0, 1, -7),
		Size = UDim2.fromOffset(0, 3),
		BackgroundColor3 = C.warm,
	})

	-- A tap on the plate is the key.
	plate.InputBegan:Connect(function(input)
		local prompt = current
		if prompt and (input.UserInputType == Enum.UserInputType.Touch or input.UserInputType == Enum.UserInputType.MouseButton1) then
			held = prompt
			prompt:InputHoldBegin()
		end
	end)
	-- The finger may slide off before it lifts, so any lift lets go.
	UserInputService.InputEnded:Connect(function(input)
		if held and (input.UserInputType == Enum.UserInputType.Touch or input.UserInputType == Enum.UserInputType.MouseButton1) then
			held:InputHoldEnd()
			held = nil
		end
	end)

	local function mine(item: Instance)
		if item:IsA("ProximityPrompt") then
			item.Style = Enum.ProximityPromptStyle.Custom
		end
	end
	for _, item in Workspace:GetDescendants() do
		mine(item)
	end
	Workspace.DescendantAdded:Connect(mine)
	ProximityPromptService.PromptShown:Connect(function(prompt, input)
		if prompt.Style ~= Enum.ProximityPromptStyle.Custom then
			return
		end
		forget(prompt)
		table.insert(shown, { prompt = prompt, input = input })
		refresh()
	end)
	ProximityPromptService.PromptHidden:Connect(function(prompt)
		forget(prompt)
		refresh()
	end)
	ProximityPromptService.PromptButtonHoldBegan:Connect(function(prompt)
		if prompt == current then
			bar.Size = UDim2.fromOffset(0, 3)
			fill(1, prompt.HoldDuration)
		end
	end)
	ProximityPromptService.PromptButtonHoldEnded:Connect(function()
		fill(0, 0.15)
	end)
	-- What it says and where it stands can change under it.
	local since = 0
	RunService.RenderStepped:Connect(function(dt)
		since += dt
		if since > 0.15 then
			since = 0
			refresh()
		end
	end)
end

return Prompts
