--!nonstrict
-- The frame every menu-bar screen opens in: one slab of mossy stone in the
-- middle of the HUD's 1280 x 720 canvas, a title, a row of tabs, and a
-- scrolling body. Each screen only says what goes in its tabs.
--
-- Close it with the X, a tap outside, Escape or gamepad B.

local ContextActionService = game:GetService("ContextActionService")

local Ui = require(script.Parent.Parent.Ui)
local Sounds = require(script.Parent.Parent.Sounds)

export type Tab = { name: string, build: (body: ScrollingFrame) -> () }
export type Def = { key: string, title: string, tabs: { Tab }, tab: number? }

local Panel = {}

local C = Ui.colors
local WIDTH, HEIGHT = 900, 540

local gui: ScreenGui? = nil
local shade: Frame? = nil
local body: ScrollingFrame? = nil
local tabRow: Frame? = nil
local titleLabel: TextLabel? = nil
local open: Def? = nil
local fitScale: UIScale? = nil
local tabIndex = 1
local listeners: { (string?) -> () } = {}

function Panel.isOpen(): boolean
	return open ~= nil
end

function Panel.current(): string?
	return if open then open.key else nil
end

-- Called with the key of the panel that opened, or nil when it closes.
function Panel.onChange(fn: (string?) -> ())
	table.insert(listeners, fn)
end

local function changed()
	local key = Panel.current()
	for _, fn in listeners do
		task.spawn(fn, key)
	end
end

function Panel.close()
	if not open then
		return
	end
	open = nil
	if body then
		for _, child in body:GetChildren() do
			if child:GetAttribute("Keep") then
				child.Parent = nil
			end
		end
	end
	if shade then
		shade.Visible = false
	end
	Ui.blurWorld("panel", false)
	ContextActionService:UnbindAction("EmberkeepPanelClose")
	changed()
end

-- How much the panel is scaled on this screen.
function Panel.scale(): number
	return if fitScale then fitScale.Scale else 1
end

-- The body's size on the canvas, for screens that lay out by hand.
function Panel.bodySize(): Vector2
	local many = open ~= nil and #open.tabs > 1
	return Vector2.new(WIDTH - 36 - 14, HEIGHT - (if many then 112 else 76))
end

-- Next layout slot in a list, so builders need not count.
local function nextOrder(parent: Instance): number
	local n = (parent:GetAttribute("Order") or 0) + 1
	parent:SetAttribute("Order", n)
	return n
end
Panel.nextOrder = nextOrder

local function drawTabs()
	if not tabRow or not open then
		return
	end
	for _, child in tabRow:GetChildren() do
		if child:IsA("GuiObject") then
			child:Destroy()
		end
	end
	local many = #open.tabs > 1
	tabRow.Visible = many
	if body then
		body.Position = UDim2.fromOffset(22, if many then 94 else 58)
		body.Size = UDim2.new(1, -36, 1, if many then -110 else -74)
	end
	for i, tab in open.tabs do
		local selected = i == tabIndex
		local b = Instance.new("TextButton")
		b.AutoButtonColor = false
		b.BackgroundTransparency = 1
		b.Font = Ui.font
		b.Text = string.upper(tab.name)
		b.TextColor3 = if selected then C.gold else C.muted
		b.Size = UDim2.fromOffset(0, 30)
		b.AutomaticSize = Enum.AutomaticSize.X
		b.LayoutOrder = i
		Ui.sizeText(b, 18)
		b.Parent = tabRow
		if selected then
			Ui.frame(b, {
				AnchorPoint = Vector2.new(0, 1),
				Position = UDim2.fromScale(0, 1),
				Size = UDim2.new(1, 0, 0, 2),
				BackgroundColor3 = C.gold,
			})
		end
		b.Activated:Connect(function()
			if tabIndex ~= i then
				Sounds.play("tab")
				tabIndex = i
				drawTabs()
				Panel.refresh(true)
			end
		end)
	end
end

-- Rebuilds the open tab, keeping the scroll unless `top` is set.
function Panel.refresh(top: boolean?)
	if not open or not body then
		return
	end
	local scroll = body.CanvasPosition
	for _, child in body:GetChildren() do
		if child:GetAttribute("Keep") then
			-- A screen that keeps its own costly parts (the tree) takes them
			-- back in its builder.
			child.Parent = nil
		elseif not child:IsA("UIListLayout") and not child:IsA("UIPadding") then
			child:Destroy()
		end
	end
	body:SetAttribute("Order", 0)
	open.tabs[tabIndex].build(body)
	body.CanvasPosition = if top then Vector2.zero else scroll
end

function Panel.open(def: Def)
	if not shade then
		return
	end
	if open and open.key == def.key then
		Panel.close()
		return
	end
	open = def
	tabIndex = math.clamp(def.tab or 1, 1, #def.tabs);
	(titleLabel :: TextLabel).Text = def.title
	shade.Visible = true
	Ui.blurWorld("panel", true)
	drawTabs()
	Panel.refresh(true)
	ContextActionService:BindAction("EmberkeepPanelClose", function(_, state)
		if state == Enum.UserInputState.Begin then
			Panel.close()
		end
		return Enum.ContextActionResult.Sink
	end, false, Enum.KeyCode.Escape, Enum.KeyCode.ButtonB)
	changed()
end

-- Switches the open panel to another of its tabs.
function Panel.showTab(index: number)
	if open and open.tabs[index] then
		tabIndex = index
		drawTabs()
		Panel.refresh(true)
	end
end

-- Building blocks ------------------------------------------------------------

-- A gold heading inside a tab.
function Panel.heading(parent: Instance, text: string): TextLabel
	return Ui.text(parent, text, 20, C.gold, { Font = Ui.headFont, LayoutOrder = nextOrder(parent), Size = UDim2.new(1, 0, 0, 28) })
end

-- A wrapped line of body text.
function Panel.para(parent: Instance, text: string, color: Color3?, size: number?): TextLabel
	return Ui.text(parent, text, size or 16, color or C.muted, {
		Font = Ui.bodyFont,
		TextWrapped = true,
		AutomaticSize = Enum.AutomaticSize.Y,
		Size = UDim2.new(1, 0, 0, 0),
		LayoutOrder = nextOrder(parent),
		RichText = true,
	})
end

-- A darker inset card with its own vertical list.
function Panel.card(parent: Instance, edge: Color3?): Frame
	local f = Ui.frame(parent, {
		Size = UDim2.new(1, 0, 0, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		BackgroundColor3 = C.shadow,
		BackgroundTransparency = 0.35,
		LayoutOrder = nextOrder(parent),
	})
	Ui.inset(f, edge)
	local pad = Instance.new("UIPadding")
	pad.PaddingLeft = UDim.new(0, 12)
	pad.PaddingRight = UDim.new(0, 12)
	pad.PaddingTop = UDim.new(0, 8)
	pad.PaddingBottom = UDim.new(0, 8)
	pad.Parent = f
	Ui.list(f, Enum.FillDirection.Vertical, 4)
	return f
end

-- A row inside a card or tab: children placed by hand.
function Panel.row(parent: Instance, height: number): Frame
	return Ui.frame(parent, { BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, height), LayoutOrder = nextOrder(parent) })
end

-- A thin progress bar.
function Panel.bar(parent: Instance, fraction: number, color: Color3?, props: { [string]: any }?): Frame
	local back = Ui.frame(parent, { Size = UDim2.new(1, 0, 0, 6), BackgroundColor3 = C.ring, LayoutOrder = nextOrder(parent) })
	Ui.corner(back, 3)
	local fill = Ui.frame(back, { Size = UDim2.fromScale(math.clamp(fraction, 0, 1), 1), BackgroundColor3 = color or C.gold })
	Ui.corner(fill, 3)
	if props then
		for k, v in props do
			(back :: any)[k] = v
		end
	end
	return back
end

-- A compact button; a disabled one is dim and does nothing.
function Panel.button(parent: Instance, text: string, onClick: () -> (), props: { [string]: any }?, enabled: boolean?): TextButton
	local on = enabled ~= false
	local all: { [string]: any } = {
		Size = UDim2.fromOffset(150, 34),
		TextSize = 17,
		TextColor3 = if on then C.text else C.muted,
		AutoButtonColor = on,
	}
	for k, v in props or {} do
		all[k] = v
	end
	local b = Ui.button(parent, text, if on then C.button else C.ring, all)
	b.Activated:Connect(function()
		if on then
			Sounds.play("click")
			onClick()
		end
	end)
	return b
end

-- A button that spends something: the first tap asks, a second within a few
-- seconds does it.
function Panel.confirm(parent: Instance, text: string, onClick: () -> (), props: { [string]: any }?, enabled: boolean?): TextButton
	local armed = 0
	local b: TextButton
	b = Panel.button(parent, text, function()
		if armed > 0 then
			armed = 0
			b.Text = text
			onClick()
			return
		end
		local mine = os.clock()
		armed = mine
		b.Text = "Sure?"
		task.delay(3, function()
			if armed == mine and b.Parent then
				armed = 0
				b.Text = text
			end
		end)
	end, props, enabled)
	return b
end

-- A line with a name and note on the left, and buttons on the right.
function Panel.person(parent: Instance, name: string, note: string, color: Color3?, width: number?): Frame
	local room = width or 300
	local row = Panel.row(parent, 44)
	Ui.text(row, name, 18, color or C.text, {
		Size = UDim2.new(1, -room - 10, 0, 23),
		TextTruncate = Enum.TextTruncate.AtEnd,
	})
	Ui.text(row, note, 14, C.muted, {
		Position = UDim2.fromOffset(0, 23),
		Size = UDim2.new(1, -room - 10, 0, 19),
		Font = Ui.bodyFont,
		TextTruncate = Enum.TextTruncate.AtEnd,
	})
	local right = Ui.frame(row, {
		BackgroundTransparency = 1,
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.fromScale(1, 0),
		Size = UDim2.fromOffset(room, 42),
	})
	local layout = Ui.list(right, Enum.FillDirection.Horizontal, 6)
	layout.HorizontalAlignment = Enum.HorizontalAlignment.Right
	layout.VerticalAlignment = Enum.VerticalAlignment.Center
	return right
end

function Panel.start()
	gui = Ui.screen("EmberkeepPanels", 4)
	local g = gui :: ScreenGui
	g.ScreenInsets = Enum.ScreenInsets.DeviceSafeInsets
	local s = Ui.frame(g, {
		Size = UDim2.fromScale(1, 1),
		BackgroundColor3 = Color3.new(0, 0, 0),
		BackgroundTransparency = 0.5,
		Visible = false,
		Active = true,
	})
	shade = s
	-- A tap on the dark outside closes the panel.
	local outside = Instance.new("TextButton")
	outside.Text = ""
	outside.BackgroundTransparency = 1
	outside.Size = UDim2.fromScale(1, 1)
	outside.Parent = s
	outside.Activated:Connect(Panel.close)

	local frame = Ui.frame(s, {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromOffset(WIDTH, HEIGHT),
		BackgroundTransparency = 0.05,
		Active = true,
	})
	Ui.slab(frame)
	Ui.pins(frame)
	-- As large as the screen allows, up to the canvas size.
	fitScale = Ui.fitTo(frame, WIDTH + 24, HEIGHT + 24, 0.55)
	titleLabel = Ui.text(frame, "", 28, C.gold, {
		Position = UDim2.fromOffset(22, 14),
		Size = UDim2.new(1, -90, 0, 34),
		Font = Ui.headFont,
	})
	-- The close diamond.
	local close = Instance.new("TextButton")
	close.Text = ""
	close.BackgroundTransparency = 1
	close.AnchorPoint = Vector2.new(1, 0)
	close.Position = UDim2.new(1, -12, 0, 12)
	close.Size = UDim2.fromOffset(40, 40)
	close.Parent = frame
	Ui.diamond(close, Vector2.new(20, 20), 16, C.ring)
	Ui.text(close, "X", 18, C.text, { Size = UDim2.fromScale(1, 1), TextXAlignment = Enum.TextXAlignment.Center })
	close.Activated:Connect(function()
		Sounds.play("close")
		Panel.close()
	end)

	local row = Ui.frame(frame, { BackgroundTransparency = 1, Position = UDim2.fromOffset(22, 54), Size = UDim2.new(1, -44, 0, 32) })
	Ui.list(row, Enum.FillDirection.Horizontal, 22)
	tabRow = row

	local b = Instance.new("ScrollingFrame")
	b.BackgroundTransparency = 1
	b.BorderSizePixel = 0
	b.Position = UDim2.fromOffset(22, 94)
	b.Size = UDim2.new(1, -36, 1, -110)
	b.CanvasSize = UDim2.new()
	b.AutomaticCanvasSize = Enum.AutomaticSize.Y
	b.ScrollingDirection = Enum.ScrollingDirection.Y
	b.ScrollBarThickness = 6
	b.ScrollBarImageColor3 = C.panelEdge
	b.Parent = frame
	local pad = Instance.new("UIPadding")
	pad.PaddingRight = UDim.new(0, 12)
	pad.PaddingLeft = UDim.new(0, 2) -- or the frame cuts off the cards' edges
	pad.PaddingTop = UDim.new(0, 2)
	pad.Parent = b
	Ui.list(b, Enum.FillDirection.Vertical, 8)
	body = b
end

return Panel
