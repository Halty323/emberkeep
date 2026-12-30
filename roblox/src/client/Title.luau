--!nonstrict
-- The first thing a player sees, after the original's title screen: no
-- panel and no buttons, only the fire in the great hall, the name in large
-- parchment letters, and a few lines of text to choose from. The hall is
-- the real one, with whoever is in it.
--
-- It shows once, to someone who has just opened the game. Coming back from
-- a climb, or arriving at a friend's side, goes straight in.

local GuiService = game:GetService("GuiService")
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local TeleportService = game:GetService("TeleportService")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local Hud = require(script.Parent.Hud)
local Motion = require(script.Parent.Motion)
local Sounds = require(script.Parent.Sounds)
local Ui = require(script.Parent.Ui)

local Title = {}

export type Line = { text: string, open: (() -> ())?, stay: boolean? }

local C = Ui.colors
local INK = Color3.fromHex("05080a")
local player = Players.LocalPlayer

-- Before the fireplace (server/Hearth.luau, south), with the fire standing
-- in the right of the picture and the words on the dark to its left.
Title.EYE = CFrame.lookAt(Vector3.new(-6, 7.5, 30), Vector3.new(10, 8, 72))
Title.FOV = 48

local open = false
local hidden: { ScreenGui } = {}

function Title.isOpen(): boolean
	return open
end

-- The rest of the interface waits until the player is in.
local function hideOthers()
	for _, gui in player.PlayerGui:GetChildren() do
		if
			gui:IsA("ScreenGui")
			and string.sub(gui.Name, 1, 9) == "Emberkeep"
			and gui.Enabled
			and not table.find({ "EmberkeepTitle", "EmberkeepPanels", "EmberkeepLampProbe", "EmberkeepPrompts" }, gui.Name)
		then
			gui.Enabled = false
			table.insert(hidden, gui)
		end
	end
end

-- The hall's own name board hangs over the mantel, and would say the name a
-- second time.
local function nameBoard(on: boolean)
	local hall = Workspace:FindFirstChild("Hearth")
	local board = hall and hall:FindFirstChild("NameBoard", true)
	if board then
		board.LocalTransparencyModifier = if on then 0 else 1
		for _, face in board:GetChildren() do
			if face:IsA("SurfaceGui") then
				face.Enabled = on
			end
		end
	end
end

local function walking(on: boolean)
	pcall(function()
		GuiService.TouchControlsEnabled = on
		local controls = require(player.PlayerScripts:WaitForChild("PlayerModule", 5)):GetControls()
		if on then
			controls:Enable()
		else
			controls:Disable()
		end
	end)
end

-- The picture. Roblox's own camera goes on working underneath and is given
-- back what it had each frame, so it never learns of this, and the view can
-- glide from here to wherever it is.
local function look(): (() -> ()) -> ()
	local camera = Workspace.CurrentCamera
	local own, ownFov = camera.CFrame, camera.FieldOfView
	local leaving: number? = nil
	local done: (() -> ())? = nil
	local t = 0
	RunService:BindToRenderStep("EmberkeepTitleBefore", Enum.RenderPriority.Camera.Value - 1, function()
		camera.CFrame = own
	end)
	RunService:BindToRenderStep("EmberkeepTitleAfter", Enum.RenderPriority.Camera.Value + 2, function(dt)
		t += dt
		own = camera.CFrame
		local sway = CFrame.new(math.sin(t * 0.21) * 0.5, math.sin(t * 0.33) * 0.18, 0)
			* CFrame.Angles(math.sin(t * 0.27) * 0.004, math.sin(t * 0.19) * 0.01, 0)
		local view = Title.EYE * sway
		local gone = 0
		if leaving then
			gone = math.min(1, (t - leaving) / 1.1)
			gone = gone * gone * (3 - 2 * gone)
		end
		camera.CFrame = view:Lerp(own, gone)
		camera.FieldOfView = Title.FOV + (ownFov - Title.FOV) * gone
		if gone >= 1 then
			RunService:UnbindFromRenderStep("EmberkeepTitleBefore")
			RunService:UnbindFromRenderStep("EmberkeepTitleAfter")
			if done then
				done()
			end
		end
	end)
	return function(after)
		leaving, done = t, after
	end
end

-- A line of the menu: plain text, which a bar of gold and a warm wash mark
-- under the cursor.
local function choice(parent: Instance, line: Line, order: number, pick: () -> ()): TextButton
	local row = Ui.frame(parent, { BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 54), LayoutOrder = order })
	local wash = Ui.frame(row, { Size = UDim2.fromScale(1, 1), BackgroundColor3 = Color3.fromHex("c98f4a"), BackgroundTransparency = 1 })
	local fade = Instance.new("UIGradient")
	fade.Transparency = NumberSequence.new(0, 1)
	fade.Parent = wash
	local bar = Ui.frame(row, {
		AnchorPoint = Vector2.new(0, 0.5),
		Position = UDim2.fromScale(0, 0.5),
		Size = UDim2.fromOffset(2, 0),
		BackgroundColor3 = C.gold,
	})
	local b = Instance.new("TextButton")
	b.Name = "Choice"
	b.AutoButtonColor = false
	b.BackgroundTransparency = 1
	b.Font = Ui.headFont
	b.Text = line.text
	b.TextColor3 = C.text
	b.TextXAlignment = Enum.TextXAlignment.Left
	b.Size = UDim2.fromScale(1, 1)
	Ui.sizeText(b, 26)
	local pad = Instance.new("UIPadding")
	pad.Parent = b
	b.Parent = row
	local quick = TweenInfo.new(0.14, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
	local function mark(on: boolean)
		TweenService:Create(wash, quick, { BackgroundTransparency = if on then 0.72 else 1 }):Play()
		TweenService:Create(bar, quick, { Size = if on then UDim2.new(0, 2, 1, -6) else UDim2.fromOffset(2, 0) }):Play()
		TweenService:Create(pad, quick, { PaddingLeft = UDim.new(0, if on then 14 else 0) }):Play()
		b.TextColor3 = if on then Color3.fromHex("ffe3aa") else C.text
	end
	b.MouseEnter:Connect(function()
		mark(true)
		if UserInputService.MouseEnabled then
			Sounds.play("tab", 0.3, 1.5)
		end
	end)
	b.MouseLeave:Connect(function()
		mark(false)
	end)
	b.SelectionGained:Connect(function()
		mark(true)
	end)
	b.SelectionLost:Connect(function()
		mark(false)
	end)
	b.Activated:Connect(function()
		Sounds.play("click")
		pick()
	end)
	return b
end

-- Draws it, and calls `lines[i].open` for what is chosen. A line that stays
-- opens over the title; any other goes into the Hearth first.
function Title.show(lines: { Line })
	if open then
		return
	end
	open = true
	hideOthers()
	Hud.hold(true)
	walking(false)
	local leave = look()

	local gui = Ui.screen("EmberkeepTitle", 3)
	local ink = Ui.frame(gui, { Name = "Ink", Size = UDim2.fromScale(1, 1), BackgroundColor3 = INK, Active = true })
	local wash = Instance.new("UIGradient")
	wash.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.04),
		NumberSequenceKeypoint.new(0.24, 0.16),
		NumberSequenceKeypoint.new(0.5, 0.78),
		NumberSequenceKeypoint.new(0.7, 1),
		NumberSequenceKeypoint.new(1, 1),
	})
	wash.Parent = ink
	local sparks = Ui.frame(gui, { Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1 })
	Motion.embers(sparks)(true)

	-- All the words fade together.
	local words = Instance.new("CanvasGroup")
	words.Name = "Words"
	words.BackgroundTransparency = 1
	words.AnchorPoint = Vector2.new(0, 0.5)
	words.Position = UDim2.new(0.045, 0, 0.5, 0)
	words.Size = UDim2.fromOffset(560, 226 + 54 * #lines)
	words.Parent = gui
	Ui.fitTo(words, 1180, 262 + 54 * #lines, 0.5)
	Ui.emblem(words, UDim2.fromOffset(24, 26), 12)
	Ui.text(words, "THE HEARTH IS WAITING", 13, C.gold, { Position = UDim2.fromOffset(58, 16), Size = UDim2.fromOffset(400, 20) })
	Ui.text(words, "Emberkeep", 74, C.text, {
		Font = Ui.headFont,
		Position = UDim2.fromOffset(2, 52),
		Size = UDim2.new(1, -4, 0, 88),
	})
	Ui.text(words, "The tower remembers your light.", 18, C.muted, {
		Font = Ui.headFont,
		Position = UDim2.fromOffset(6, 144),
		Size = UDim2.new(1, -8, 0, 26),
	})
	Ui.frame(words, { Position = UDim2.fromOffset(6, 188), Size = UDim2.fromOffset(120, 1), BackgroundColor3 = C.panelEdge })
	local menu = Ui.frame(words, {
		BackgroundTransparency = 1,
		Position = UDim2.fromOffset(4, 210),
		Size = UDim2.fromOffset(420, 54 * #lines),
	})
	Ui.list(menu, Enum.FillDirection.Vertical, 0)

	-- Who is climbing, in the other corner.
	local corner = Ui.frame(gui, {
		BackgroundTransparency = 1,
		AnchorPoint = Vector2.new(1, 1),
		Position = UDim2.new(0.965, 0, 0.955, 0),
		Size = UDim2.fromOffset(320, 56),
	})
	Ui.fit(corner)
	local who =
		Ui.text(corner, "", 18, C.text, { Font = Ui.headFont, TextXAlignment = Enum.TextXAlignment.Right, Size = UDim2.new(1, 0, 0, 28) })
	local level = Ui.text(corner, "", 15, C.muted, {
		Font = Ui.bodyFont,
		TextXAlignment = Enum.TextXAlignment.Right,
		Position = UDim2.fromOffset(0, 30),
		Size = UDim2.new(1, 0, 0, 22),
	})
	local function sayWho()
		who.Text = player.DisplayName
		level.Text = `{player:GetAttribute("Title") or "Captive Spark"}  ·  Level {player:GetAttribute("Level") or 1}`
	end
	for _, name in { "Title", "Level" } do
		player:GetAttributeChangedSignal(name):Connect(sayWho)
	end
	sayWho()

	local function enter(after: (() -> ())?)
		if not open then
			return
		end
		open = false
		Sounds.play("relight")
		GuiService.SelectedObject = nil
		local slow = TweenInfo.new(0.7, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
		TweenService:Create(words, TweenInfo.new(0.35), { GroupTransparency = 1 }):Play()
		TweenService:Create(ink, slow, { BackgroundTransparency = 1 }):Play()
		corner.Visible = false
		walking(true)
		leave(function()
			gui:Destroy()
			nameBoard(true)
			for _, other in hidden do
				other.Enabled = true
			end
			table.clear(hidden)
			Hud.hold(false)
			if after then
				after()
			end
		end)
	end
	-- A climb that starts without them (a party's) does not wait for a choice.
	player:GetAttributeChangedSignal("InRun"):Connect(function()
		if player:GetAttribute("InRun") == true then
			enter()
		end
	end)
	local first
	for i, line in lines do
		local b = choice(menu, line, i, function()
			if line.stay and line.open then
				line.open()
			else
				enter(line.open)
			end
		end)
		first = first or b
	end
	if UserInputService.GamepadEnabled then
		GuiService.SelectedObject = first
	end
	-- Up out of the dark, once the hall is there to be seen.
	local dark = Ui.frame(gui, { Name = "Dark", Size = UDim2.fromScale(1, 1), BackgroundColor3 = INK, ZIndex = 5 })
	words.GroupTransparency = 1
	task.spawn(function()
		pcall(function()
			Workspace:WaitForChild("Hearth", 12):WaitForChild("NameBoard", 6)
			if open then
				nameBoard(false)
			end
		end)
		TweenService:Create(dark, TweenInfo.new(1.4, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), { BackgroundTransparency = 1 })
			:Play()
		TweenService
			:Create(words, TweenInfo.new(0.9, Enum.EasingStyle.Quad, Enum.EasingDirection.Out, 0, false, 0.4), { GroupTransparency = 0 })
			:Play()
	end)
end

-- Whether this player has just opened the game: every way in from inside it
-- (a climb, the way home, a friend's Hearth) carries teleport data.
function Title.justArrived(): boolean
	local ok, data = pcall(function()
		return TeleportService:GetLocalPlayerTeleportData()
	end)
	return player:GetAttribute("InRun") ~= true and not (ok and data ~= nil)
end

return Title
