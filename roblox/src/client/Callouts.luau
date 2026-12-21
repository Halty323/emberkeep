--!nonstrict
-- Pings and quick chat during a climb (Shared/Callouts).
--   Ping: G, gamepad d-pad up, or the PING ring on touch. It marks what the
--   crosshair is on, for the whole party, for five seconds.
--   Quick chat: T, gamepad d-pad left, or the CHAT ring on touch opens a row
--   of lines; 1 to 8 (or a tap) says one over your head and in the feed.
--   The feed also shows the relics and bargains your teammates take.

local ContextActionService = game:GetService("ContextActionService")
local Debris = game:GetService("Debris")
local Players = game:GetService("Players")
local Workspace = game:GetService("Workspace")

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Callouts = require(Shared.Callouts)
local Net = require(Shared.Net)

local Sounds = require(script.Parent.Sounds)
local Ui = require(script.Parent.Ui)

local CalloutsClient = {}

local player = Players.LocalPlayer
local event = Net.event("Callout")
local camera = Workspace.CurrentCamera
local C = Ui.colors

local gui: ScreenGui
local chatRow: Frame
local feed: Frame
local marks: Folder
local pings: { [number]: Instance } = {} -- one standing ping per player
local feedOrder = 0

local function inRun(): boolean
	return player:GetAttribute("InRun") == true
end

-- What the crosshair is on: a ping kind, the spot, and the thing itself.
local function aimed(): (string, Vector3, Instance?)
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	local exclude: { Instance } = { marks }
	if player.Character then
		table.insert(exclude, player.Character)
	end
	local fx = Workspace:FindFirstChild("SpellFx")
	if fx then
		table.insert(exclude, fx)
	end
	params.FilterDescendantsInstances = exclude
	local from = camera.CFrame.Position
	local look = camera.CFrame.LookVector
	local hit = Workspace:Raycast(from, look * 500, params)
	if not hit then
		return "spot", from + look * 60, nil
	end
	local run = Workspace:FindFirstChild("Run")
	local foes = run and run:FindFirstChild("Foes")
	local interact = run and run:FindFirstChild("Interact")
	local pickups = Workspace:FindFirstChild("Pickups")
	if foes and hit.Instance:IsDescendantOf(foes) then
		local model: Instance = hit.Instance
		while model.Parent and model.Parent ~= foes do
			model = model.Parent
		end
		return "foe", hit.Position, model
	end
	if interact and hit.Instance:IsDescendantOf(interact) then
		return "loot", hit.Position, hit.Instance
	end
	if pickups and hit.Instance:IsDescendantOf(pickups) then
		return "loot", hit.Position, nil
	end
	if hit.Normal.Y < 0.5 then
		return "way", hit.Position, nil -- a wall or a doorway: go there
	end
	return "spot", hit.Position, nil
end

function CalloutsClient.ping()
	if not inRun() then
		return
	end
	local kind, at, target = aimed()
	event:FireServer({ op = "ping", at = at, kind = kind, target = target })
end

local function setChat(open: boolean)
	chatRow.Visible = open and inRun()
end

function CalloutsClient.toggleChat()
	setChat(not chatRow.Visible)
end

function CalloutsClient.isChatOpen(): boolean
	return chatRow ~= nil and chatRow.Visible
end

function CalloutsClient.say(index: number)
	if not inRun() or not Callouts.PHRASES[index] then
		return
	end
	event:FireServer({ op = "say", index = index })
	setChat(false)
end

-- Showing them ---------------------------------------------------------------------

local function billboard(adornee: Instance, offset: Vector3, width: number): BillboardGui
	local board = Instance.new("BillboardGui")
	board.Size = UDim2.fromOffset(width, 46)
	board.StudsOffsetWorldSpace = offset
	board.AlwaysOnTop = true
	board.LightInfluence = 0
	board.MaxDistance = 400
	board.Adornee = adornee
	board.Parent = gui
	return board
end

local function addFeed(name: string, text: string, color: Color3)
	feedOrder += 1
	local line = Ui.text(feed, `<b>{name}</b> {text}`, 16, color, {
		RichText = true,
		LayoutOrder = feedOrder,
		TextStrokeTransparency = 0.4,
		TextTruncate = Enum.TextTruncate.AtEnd,
	})
	local lines = {}
	for _, child in feed:GetChildren() do
		if child:IsA("TextLabel") then
			table.insert(lines, child)
		end
	end
	table.sort(lines, function(a, b)
		return a.LayoutOrder < b.LayoutOrder
	end)
	for i = 1, #lines - 4 do
		lines[i]:Destroy()
	end
	Debris:AddItem(line, 8)
end

local function showPing(message)
	local def = Callouts.PINGS[message.kind]
	if not def then
		return
	end
	local old = pings[message.from]
	if old then
		old:Destroy()
	end
	local adornee: Instance
	local target = message.target
	if typeof(target) == "Instance" and target.Parent then
		adornee = if target:IsA("Model") then (target.PrimaryPart or target:FindFirstChildWhichIsA("BasePart", true) or target) else target
	else
		local spot = Instance.new("Part")
		spot.Anchored = true
		spot.CanCollide = false
		spot.CanQuery = false
		spot.CanTouch = false
		spot.Transparency = 1
		spot.Size = Vector3.one * 0.2
		spot.CFrame = CFrame.new(message.at)
		spot.Parent = marks
		Debris:AddItem(spot, Callouts.PING_SECONDS)
		adornee = spot
	end
	local mine = message.from == player.UserId
	local board = billboard(adornee, Vector3.new(0, 4, 0), 140)
	local pin = Ui.diamond(board, Vector2.new(70, 12), 9, def.color)
	Ui.stroke(pin, C.shadow, 1.5)
	Ui.text(board, if mine then def.label else `{message.name}: {def.label}`, 15, def.color, {
		Position = UDim2.fromOffset(0, 24),
		Size = UDim2.new(1, 0, 0, 18),
		TextXAlignment = Enum.TextXAlignment.Center,
		TextStrokeTransparency = 0.3,
	})
	pings[message.from] = board
	Debris:AddItem(board, Callouts.PING_SECONDS)
	Sounds.play("click", 0.45, if message.kind == "foe" then 0.7 else 1.3)
end

local function showSay(message)
	local phrase = Callouts.PHRASES[message.index]
	if not phrase then
		return
	end
	addFeed(`{message.name}:`, phrase.text, phrase.color)
	local speaker = Players:GetPlayerByUserId(message.from)
	local head = speaker and speaker.Character and speaker.Character:FindFirstChild("Head")
	if head then
		local board = billboard(head, Vector3.new(0, 2.6, 0), 180)
		local bubble = Ui.frame(board, {
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromScale(0.5, 0.5),
			Size = UDim2.fromOffset(0, 32),
			AutomaticSize = Enum.AutomaticSize.X,
			BackgroundTransparency = 0.1,
		})
		Ui.slab(bubble, phrase.color)
		local pad = Instance.new("UIPadding")
		pad.PaddingLeft = UDim.new(0, 10)
		pad.PaddingRight = UDim.new(0, 10)
		pad.Parent = bubble
		Ui.text(bubble, phrase.text, 17, phrase.color, {
			Size = UDim2.fromOffset(0, 32),
			AutomaticSize = Enum.AutomaticSize.X,
			TextXAlignment = Enum.TextXAlignment.Center,
		})
		Debris:AddItem(board, Callouts.SAY_SECONDS)
	end
	Sounds.play("click", 0.35, 1.6)
end

-- Building ---------------------------------------------------------------------------

local function build()
	gui = Ui.screen("EmberkeepCallouts", 2)
	marks = Instance.new("Folder")
	marks.Name = "CalloutMarks"
	marks.Parent = Workspace
	-- The quick chat row, low in the middle, above the touch rings' height.
	chatRow = Ui.frame(gui, {
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.new(0.5, 0, 1, -150),
		Size = UDim2.fromOffset(640, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		BackgroundTransparency = 0.12,
		Visible = false,
	})
	Ui.slab(chatRow)
	Ui.fitTo(chatRow, 700, 720, 0.6)
	Ui.padding(chatRow, 8)
	local layout = Ui.list(chatRow, Enum.FillDirection.Horizontal, 6, Enum.HorizontalAlignment.Center)
	layout.Wraps = true
	for i, phrase in Callouts.PHRASES do
		local b = Ui.button(chatRow, `{i}  {phrase.text}`, Color3.fromHex("3a3a30"), {
			Size = UDim2.fromOffset(148, 38),
			LayoutOrder = i,
		})
		b.TextSize = 16
		b.TextColor3 = phrase.color
		b.Activated:Connect(function()
			CalloutsClient.say(i)
		end)
	end
	-- The feed of lines said, at the left under the HUD slab.
	feed = Ui.frame(gui, {
		Position = UDim2.new(0, 14, 0.5, 0),
		Size = UDim2.fromOffset(300, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		BackgroundTransparency = 1,
	})
	Ui.fit(feed)
	Ui.list(feed, Enum.FillDirection.Vertical, 2)
end

function CalloutsClient.start()
	build()
	event.OnClientEvent:Connect(function(message)
		if type(message) ~= "table" then
			return
		end
		if message.op == "ping" then
			showPing(message)
		elseif message.op == "say" then
			showSay(message)
		elseif message.op == "feed" then
			-- What a teammate took, or agreed to with Death.
			addFeed(message.name, message.text, message.color or C.text)
		end
	end)
	local function bind(name: string, fn: () -> (), ...: Enum.KeyCode)
		ContextActionService:BindAction(name, function(_, state)
			if not inRun() then
				return Enum.ContextActionResult.Pass
			end
			if state == Enum.UserInputState.Begin then
				fn()
			end
			return Enum.ContextActionResult.Sink
		end, false, ...)
	end
	bind("EmberkeepPing", CalloutsClient.ping, Enum.KeyCode.G, Enum.KeyCode.DPadUp)
	bind("EmberkeepQuickChat", CalloutsClient.toggleChat, Enum.KeyCode.T, Enum.KeyCode.DPadLeft)
	local numbers = {
		Enum.KeyCode.One,
		Enum.KeyCode.Two,
		Enum.KeyCode.Three,
		Enum.KeyCode.Four,
		Enum.KeyCode.Five,
		Enum.KeyCode.Six,
		Enum.KeyCode.Seven,
		Enum.KeyCode.Eight,
	}
	ContextActionService:BindAction("EmberkeepQuickChatPick", function(_, state, input)
		if not CalloutsClient.isChatOpen() then
			return Enum.ContextActionResult.Pass
		end
		if state == Enum.UserInputState.Begin then
			local index = table.find(numbers, input.KeyCode)
			if index then
				CalloutsClient.say(index)
			end
		end
		return Enum.ContextActionResult.Sink
	end, false, table.unpack(numbers))
	player:GetAttributeChangedSignal("InRun"):Connect(function()
		if not inRun() then
			setChat(false)
			for _, board in pings do
				board:Destroy()
			end
			pings = {}
		end
	end)
end

return CalloutsClient
