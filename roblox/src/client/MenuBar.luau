--!nonstrict
-- The menu bar: a row of small stones along the bottom of the Hearth that
-- opens every system from anywhere, so nobody has to walk to a station. A
-- flame on a stone means something waits there (a box to open, a quest to
-- claim).
--
-- Screens register themselves with `MenuBar.add`. During a climb the bar
-- hides and one small MENU stone beside the map keeps Settings and the
-- Journal in reach.

local GuiService = game:GetService("GuiService")
local Players = game:GetService("Players")

local Icons = require(script.Parent.Icons)
local Motion = require(script.Parent.Motion)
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
local built: { [string]: { frame: GuiButton, dot: Frame, chosen: boolean } } = {}
local blocked: () -> boolean = function()
	return false
end

local SPACING = 86
local WIDE, TALL = 80, 78

-- Other screens (the climb's choices) can hide the bar while they show.
function MenuBar.setBlockedCheck(fn: () -> boolean)
	blocked = fn
end

local function makeButton(entry: Entry, x: number)
	local button, face = Ui.tile(bar, {
		Name = "Bar" .. entry.label,
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.fromOffset(x, 4),
		Size = UDim2.fromOffset(WIDE, TALL),
	})
	Icons.draw(entry.key, face, UDim2.fromOffset(WIDE / 2, 31))
	Ui.text(face, entry.label, 13, C.text, {
		Name = "Label",
		Position = UDim2.fromOffset(6, 51),
		Size = UDim2.new(1, -12, 0, 18),
		TextXAlignment = Enum.TextXAlignment.Center,
	})
	-- A little flame at the corner.
	local dot = Ui.frame(button, {
		Name = "Dot",
		BackgroundTransparency = 1,
		Position = UDim2.fromOffset(WIDE - 18, -8),
		Size = UDim2.fromOffset(26, 26),
		Visible = false,
		ZIndex = 3,
	})
	Ui.diamond(dot, Vector2.new(13, 13), 11, Color3.fromHex("20251f"))
	Motion.breathe(Ui.diamond(dot, Vector2.new(13, 13), 8.5, C.warm))
	Ui.diamond(dot, Vector2.new(13, 14), 3.6, Color3.fromHex("fff0c6"))
	button.Activated:Connect(function()
		Sounds.play("click")
		entry.open()
	end)
	built[entry.key] = { frame = button, dot = dot, chosen = false }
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
			local chosen = Panel.current() == entry.key
			if chosen ~= b.chosen then
				b.chosen = chosen
				if chosen then
					Ui.choose(b.frame)
				else
					Ui.unchoose(b.frame)
				end
			end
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
	bar.Name = "MenuBar"
	-- Big enough to tap on a phone: never below 0.75 of the canvas size.
	Ui.fitTo(bar, 1280 / Ui.GROW, 720 / Ui.GROW, 0.75)
	layout()
	-- During a climb: one small stone beside the map, clear of the touch rings.
	-- It shares the map's corner and scale: the map is 168 wide, from 6 down.
	local corner = Ui.frame(gui, {
		BackgroundTransparency = 1,
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, -12, 0, math.max(0, GuiService:GetGuiInset().Y) + 6),
		Size = UDim2.fromOffset(168, 168),
	})
	Ui.fit(corner)
	local face
	runButton, face = Ui.tile(corner, {
		Name = "RunMenu",
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.fromOffset(-8, 2),
		Size = UDim2.fromOffset(60, 54),
		Visible = false,
	}, nil, 4)
	Icons.draw("more", face, UDim2.fromOffset(30, 21), 0.72)
	Ui.text(face, "Menu", 10, C.text, {
		Position = UDim2.fromOffset(5, 34),
		Size = UDim2.new(1, -10, 0, 14),
		TextXAlignment = Enum.TextXAlignment.Center,
	})
	runButton.Activated:Connect(function()
		Sounds.play("click")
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
