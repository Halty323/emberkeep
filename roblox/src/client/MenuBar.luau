--!nonstrict
-- The menu bar: a row of diamonds along the bottom of the Hearth that opens
-- every system from anywhere, so nobody has to walk to a station. A dot on
-- a diamond means something waits there (a box to open, a quest to claim).
--
-- Screens register themselves with `MenuBar.add`. During a climb the bar
-- hides and one small MENU diamond under the map keeps Settings and the
-- Journal in reach.

local GuiService = game:GetService("GuiService")
local Players = game:GetService("Players")

local Ui = require(script.Parent.Ui)
local Sounds = require(script.Parent.Sounds)
local Panel = require(script.Parent.Panels.Panel)

export type Entry = {
	key: string,
	label: string,
	order: number,
	color: Color3?,
	open: () -> (),
	dot: (() -> boolean)?,
	inRun: boolean?, -- also offered during a climb, behind MENU
}

local MenuBar = {}

local C = Ui.colors
local player = Players.LocalPlayer

local entries: { Entry } = {}
local gui: ScreenGui
local bar: Frame
local runButton: TextButton
local built: { [string]: { frame: Frame, diamond: Frame, dot: Frame } } = {}
local blocked: () -> boolean = function()
	return false
end

local SPACING = 86
local R = 26

-- Other screens (the climb's choices) can hide the bar while they show.
function MenuBar.setBlockedCheck(fn: () -> boolean)
	blocked = fn
end

local function makeButton(entry: Entry, x: number)
	local holder = Ui.frame(bar, {
		BackgroundTransparency = 1,
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.fromOffset(x, 0),
		Size = UDim2.fromOffset(SPACING, 86),
	})
	local button = Instance.new("TextButton")
	button.Text = ""
	button.BackgroundTransparency = 1
	button.Size = UDim2.fromScale(1, 1)
	button.Parent = holder
	local back = Ui.diamond(holder, Vector2.new(SPACING / 2, 32), R + 3, C.panelEdge)
	local diamond = Ui.diamond(holder, Vector2.new(SPACING / 2, 32), R, C.panel)
	local shade = Instance.new("UIGradient")
	shade.Rotation = 45
	shade.Color = ColorSequence.new(Color3.fromRGB(255, 252, 240), Color3.fromRGB(150, 150, 140))
	shade.Parent = diamond
	-- The mark inside: the first letter, in the screen's own colour.
	Ui.text(holder, string.sub(entry.label, 1, 1), 24, entry.color or C.gold, {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromOffset(SPACING / 2, 32),
		Size = UDim2.fromOffset(40, 30),
		TextXAlignment = Enum.TextXAlignment.Center,
		Font = Ui.headFont,
	})
	Ui.text(holder, string.upper(entry.label), 13, C.text, {
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.fromOffset(SPACING / 2, 66),
		Size = UDim2.fromOffset(SPACING, 16),
		TextXAlignment = Enum.TextXAlignment.Center,
		TextStrokeTransparency = 0.4,
		TextStrokeColor3 = C.shadow,
	})
	local dot = Ui.circle(holder, Vector2.new(SPACING / 2 + 22, 12), 6, C.warm, { Visible = false, ZIndex = 3 })
	Ui.stroke(dot, C.shadow, 1.5)
	button.Activated:Connect(function()
		Sounds.play("click", 0.5, 1)
		entry.open()
	end)
	built[entry.key] = { frame = holder, diamond = back, dot = dot }
end

local function layout()
	for _, b in built do
		b.frame:Destroy()
	end
	built = {}
	table.sort(entries, function(a, b)
		return a.order < b.order
	end)
	local width = #entries * SPACING
	bar.Size = UDim2.fromOffset(width, 86)
	for i, entry in entries do
		makeButton(entry, (i - 0.5) * SPACING)
	end
end

function MenuBar.add(entry: Entry)
	table.insert(entries, entry)
	if bar then
		layout()
	end
end

-- Lights or clears the dots, and shows the bar where it belongs.
function MenuBar.refresh()
	if not bar then
		return
	end
	local inRun = player:GetAttribute("InRun") == true
	bar.Visible = not inRun and not blocked()
	runButton.Visible = inRun and not blocked() and not Panel.isOpen()
	for _, entry in entries do
		local b = built[entry.key]
		if b then
			b.dot.Visible = entry.dot ~= nil and entry.dot()
			b.diamond.BackgroundColor3 = if Panel.current() == entry.key then C.gold else C.panelEdge
		end
	end
end

function MenuBar.start(openRunMenu: () -> ())
	gui = Ui.screen("EmberkeepMenuBar", 3)
	gui.ScreenInsets = Enum.ScreenInsets.DeviceSafeInsets
	bar = Ui.frame(gui, {
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.new(0.5, 0, 1, -6),
		BackgroundTransparency = 1,
		Size = UDim2.fromOffset(0, 86),
	})
	-- Big enough to tap on a phone: never below 0.75 of the canvas size.
	Ui.fitTo(bar, 1280, 720, 0.75)
	layout()
	-- During a climb: one small diamond under the map.
	-- It shares the map's corner and scale: the map is 168 wide, from 6 down.
	local corner = Ui.frame(gui, {
		BackgroundTransparency = 1,
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, -12, 0, math.max(0, GuiService:GetGuiInset().Y) + 6),
		Size = UDim2.fromOffset(168, 240),
	})
	Ui.fit(corner)
	runButton = Instance.new("TextButton")
	runButton.Text = ""
	runButton.BackgroundTransparency = 1
	runButton.AnchorPoint = Vector2.new(1, 0)
	runButton.Position = UDim2.new(1, 0, 0, 176)
	runButton.Size = UDim2.fromOffset(64, 56)
	runButton.Visible = false
	runButton.Parent = corner
	Ui.diamond(runButton, Vector2.new(32, 20), 17, C.panelEdge)
	Ui.diamond(runButton, Vector2.new(32, 20), 15, C.panel)
	Ui.text(runButton, "≡", 20, C.gold, {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromOffset(32, 20),
		Size = UDim2.fromOffset(30, 24),
		TextXAlignment = Enum.TextXAlignment.Center,
	})
	Ui.text(runButton, "MENU", 11, C.text, {
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.fromOffset(32, 40),
		Size = UDim2.fromOffset(64, 14),
		TextXAlignment = Enum.TextXAlignment.Center,
		TextStrokeTransparency = 0.4,
		TextStrokeColor3 = C.shadow,
	})
	runButton.Activated:Connect(function()
		Sounds.play("click", 0.5, 1)
		openRunMenu()
	end)
	player:GetAttributeChangedSignal("InRun"):Connect(function()
		if player:GetAttribute("InRun") == true then
			Panel.close()
		end
		MenuBar.refresh()
	end)
	Panel.onChange(MenuBar.refresh)
	task.spawn(function()
		while true do
			task.wait(0.5)
			MenuBar.refresh()
		end
	end)
	MenuBar.refresh()
end

return MenuBar
