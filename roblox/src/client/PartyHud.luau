--!nonstrict
-- The party strip at the top centre of the Hearth, and the small cards that
-- ask you something: an invite, a ready check, a friend who wants to join
-- your climb. Answer a card with a tap, with Y or N, or on a gamepad with
-- d-pad right for yes and a left stick click for no.

local ContextActionService = game:GetService("ContextActionService")
local GuiService = game:GetService("GuiService")
local Players = game:GetService("Players")
local UserInputService = game:GetService("UserInputService")

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Climbs = require(Shared.Climbs)
local Config = require(Shared.Config)

local SocialState = require(script.Parent.SocialState)
local Sounds = require(script.Parent.Sounds)
local Ui = require(script.Parent.Ui)

local PartyHud = {}

local C = Ui.colors
local player = Players.LocalPlayer

local gui: ScreenGui
local strip: Frame
local cards: Frame
local openParty: () -> () = function() end
local openRaid: () -> () = function() end
local blocked: () -> boolean = function()
	return false
end
local prompts = {} -- in the order they came: { key, frame, bar, ends, seconds }

-- Screens that cover the middle hide the strip while they show.
function PartyHud.setBlockedCheck(fn: () -> boolean)
	blocked = fn
end

-- The strip ------------------------------------------------------------------------

local function small(text: string, order: number, color: Color3, fn: () -> ()): TextButton
	local b = Ui.button(strip, text, color, { Size = UDim2.fromOffset(0, 34), AutomaticSize = Enum.AutomaticSize.X, LayoutOrder = order })
	b.TextSize = 17
	local pad = Instance.new("UIPadding")
	pad.PaddingLeft = UDim.new(0, 12)
	pad.PaddingRight = UDim.new(0, 12)
	pad.Parent = b
	b.Activated:Connect(function()
		Sounds.play("click", 0.5, 1)
		fn()
	end)
	return b
end

-- The Raid Finder is looking: how many wait, and a way to its screen.
local function looking()
	local finder = SocialState.finder
	if finder then
		small(`Raid Finder · {finder.waiting} waiting`, 9, Color3.fromHex("4a3e5a"), openRaid)
	end
end

local function drawStrip()
	for _, child in strip:GetChildren() do
		if child:IsA("GuiObject") then
			child:Destroy()
		end
	end
	local party = SocialState.party
	if not party then
		small("Party up", 1, Color3.fromHex("3a4a3a"), openParty)
		return
	end
	for i, member in party.members do
		local cell = Ui.frame(strip, {
			BackgroundTransparency = 1,
			Size = UDim2.fromOffset(0, 34),
			AutomaticSize = Enum.AutomaticSize.X,
			LayoutOrder = i,
		})
		Ui.diamond(cell, Vector2.new(12, 17), 9, if member.ready then C.ward elseif member.id == party.leader then C.gold else C.heartEmpty)
		Ui.text(cell, member.name, 17, if member.ready then C.ward else C.text, {
			Position = UDim2.fromOffset(27, 0),
			Size = UDim2.fromOffset(0, 34),
			AutomaticSize = Enum.AutomaticSize.X,
			TextStrokeTransparency = 0.5,
		})
	end
	if party.checking then
		if SocialState.leads() then
			small("Cancel", 10, C.ring, function()
				SocialState.ask("cancel")
			end)
		end
	elseif SocialState.leads() and not party.blocked and not SocialState.finder then
		local name = Climbs.mode(party.mode).name
		small(if party.heat > 0 then `Start {name} · heat {party.heat}` else `Start {name}`, 10, Color3.fromHex("7a5a2e"), function()
			SocialState.ask("start")
		end)
	end
	looking()
	small(if #party.members < Config.MAX_PARTY then "Invite" else "Party", 11, Color3.fromHex("3a4a3a"), openParty)
end

-- The cards -------------------------------------------------------------------------

local function drop(key: string)
	for i, prompt in prompts do
		if prompt.key == key then
			prompt.frame:Destroy()
			table.remove(prompts, i)
			return
		end
	end
end

local function answer(key: string, yes: boolean)
	SocialState.answer(key, yes)
	Sounds.play("click", 0.5, if yes then 1.2 else 0.8)
	drop(key)
end

local function show(prompt)
	drop(prompt.key)
	local frame = Ui.frame(cards, {
		Size = UDim2.fromOffset(430, 104),
		BackgroundTransparency = 0.06,
		LayoutOrder = math.floor(os.clock()),
		Active = true,
	})
	Ui.slab(frame, C.gold)
	Ui.text(frame, prompt.title, 20, C.gold, {
		Position = UDim2.fromOffset(14, 8),
		Size = UDim2.new(1, -28, 0, 24),
		TextTruncate = Enum.TextTruncate.AtEnd,
	})
	Ui.text(frame, prompt.line, 16, C.text, {
		Position = UDim2.fromOffset(14, 32),
		Size = UDim2.new(1, -28, 0, 20),
		Font = Ui.bodyFont,
		TextTruncate = Enum.TextTruncate.AtEnd,
	})
	local keys = UserInputService.KeyboardEnabled
	for _, side in
		{
			{ yes = true, text = prompt.yes, key = "Y", x = 14, color = Color3.fromHex("4a5a3e") },
			{ yes = false, text = prompt.no, key = "N", x = 220, color = Color3.fromHex("4a3a32") },
		}
	do
		local b = Ui.button(frame, if keys then `{side.text}  [{side.key}]` else side.text, side.color, {
			Position = UDim2.fromOffset(side.x, 58),
			Size = UDim2.fromOffset(196, 34),
		})
		b.TextSize = 17
		b.Activated:Connect(function()
			answer(prompt.key, side.yes)
		end)
	end
	local bar = Ui.frame(frame, {
		AnchorPoint = Vector2.new(0, 1),
		Position = UDim2.new(0, 6, 1, -3),
		Size = UDim2.new(1, -12, 0, 2),
		BackgroundColor3 = C.gold,
	})
	table.insert(prompts, { key = prompt.key, frame = frame, bar = bar, ends = os.clock() + prompt.seconds, seconds = prompt.seconds })
	Sounds.play("relic", 0.35, 1.3)
end

-- The keys answer the oldest card, and do nothing when no card is up.
local function key(yes: boolean)
	return function(_, state)
		local first = prompts[1]
		if not first then
			return Enum.ContextActionResult.Pass
		end
		if state == Enum.UserInputState.Begin then
			answer(first.key, yes)
		end
		return Enum.ContextActionResult.Sink
	end
end

function PartyHud.start(open: () -> (), raid: () -> ())
	openParty = open
	openRaid = raid
	gui = Ui.screen("EmberkeepParty", 3)
	gui.ScreenInsets = Enum.ScreenInsets.DeviceSafeInsets
	local top = math.max(0, GuiService:GetGuiInset().Y)
	strip = Ui.frame(gui, {
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.new(0.5, 0, 0, top + 6),
		Size = UDim2.fromOffset(0, 46),
		AutomaticSize = Enum.AutomaticSize.X,
		BackgroundTransparency = 0.2,
	})
	Ui.slab(strip)
	Ui.fitTo(strip, 1000, 720, 0.6)
	Ui.padding(strip, 6)
	local layout = Ui.list(strip, Enum.FillDirection.Horizontal, 12)
	layout.VerticalAlignment = Enum.VerticalAlignment.Center
	-- Cards have a layer over the panels and choices, so an invite can be
	-- answered whatever is open.
	local over = Ui.screen("EmberkeepPrompts", 6)
	over.ScreenInsets = Enum.ScreenInsets.DeviceSafeInsets
	cards = Ui.frame(over, {
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.new(0.5, 0, 0, top + 60),
		Size = UDim2.fromOffset(430, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		BackgroundTransparency = 1,
	})
	Ui.fitTo(cards, 860, 640, 0.65)
	Ui.list(cards, Enum.FillDirection.Vertical, 8)

	SocialState.changed:Connect(function(op)
		if op == "party" or op == "finder" then
			drawStrip()
		end
	end)
	SocialState.prompted:Connect(function(op, what)
		if op == "ask" then
			show(what)
		else
			drop(what)
		end
	end)
	ContextActionService:BindAction("EmberkeepYes", key(true), false, Enum.KeyCode.Y, Enum.KeyCode.DPadRight)
	ContextActionService:BindAction("EmberkeepNo", key(false), false, Enum.KeyCode.N, Enum.KeyCode.ButtonL3)
	drawStrip()
	task.spawn(function()
		while true do
			task.wait(0.1)
			strip.Visible = player:GetAttribute("InRun") ~= true and not blocked()
			local now = os.clock()
			for i = #prompts, 1, -1 do
				local prompt = prompts[i]
				local left = prompt.ends - now
				if left <= 0 then
					prompt.frame:Destroy()
					table.remove(prompts, i)
				else
					prompt.bar.Size = UDim2.new(left / prompt.seconds, -12, 0, 2)
				end
			end
		end
	end)
end

return PartyHud
