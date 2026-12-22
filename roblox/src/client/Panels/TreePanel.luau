--!nonstrict
-- The Tree screen: the Ember Tree as a constellation you drag and zoom
-- (pinch on a phone, the wheel on a computer), with a card for the node you
-- tap; saved builds and build codes; and the masteries that feed the tree.
--
-- The constellation is built once and kept between redraws: only colours
-- change when you learn or forget a node.

local Players = game:GetService("Players")
local UserInputService = game:GetService("UserInputService")

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Keeper = require(Shared.Keeper)
local Mastery = require(Shared.Mastery)
local Net = require(Shared.Net)
local Progression = require(Shared.Progression)
local Relics = require(Shared.Relics)
local Tree = require(Shared.Tree)

local MetaState = require(script.Parent.Parent.MetaState)
local Sounds = require(script.Parent.Parent.Sounds)
local Ui = require(script.Parent.Parent.Ui)
local Panel = require(script.Parent.Panel)

local TreePanel = {}

local C = Ui.colors
local player = Players.LocalPlayer
local treeEvent = Net.event("Tree")

local CANVAS = 2300
local SIZES = { start = 15, minor = 7, notable = 12, attune = 11, kit = 9, keystone = 15, kinship = 8 }

local view = nil -- the kept frame: viewport, canvas, card
local canvas: Frame
local scale: UIScale
local nodeFrames: { [string]: { diamond: Frame, ring: UIStroke } } = {}
local lineFrames: { { frame: Frame, a: string, b: string } } = {}
local cardFrame: Frame
local portFrame: Frame
local header: TextLabel
local selected: string? = nil
local zoom = 0.55
local pan = Vector2.zero
local search = ""

local function state()
	return MetaState.state
end

local function learnedSet(): { [string]: boolean }
	local set = {}
	local s = state()
	for _, id in (s and s.tree) or {} do
		set[id] = true
	end
	return set
end

local function context(): Tree.Context
	local s = state()
	return { level = player:GetAttribute("Level") or 1, wins = (s and s.elementWins) or {} }
end

local function points(): number
	local s = state()
	return (s and s.points) or 0
end

local function colorOf(node): Color3
	return Tree.INFO[node.root].color
end

local function send(message)
	Sounds.play("click", 0.5, 1.15)
	treeEvent:FireServer(message)
end

local function place()
	if canvas then
		scale.Scale = zoom
		canvas.Position = UDim2.new(0.5, pan.X, 0.5, pan.Y)
	end
end

-- Centres the view on a tree position.
local function focus(x: number, y: number)
	pan = Vector2.new(-x * zoom, -y * zoom)
	place()
end

-- Colours every node and line for the current allocation and search.
local function paint()
	if not canvas then
		return
	end
	local set = learnedSet()
	local ctx = context()
	local total = points()
	local spent = Tree.spent(set)
	local query = string.lower(search)
	for id, f in nodeFrames do
		local node = Tree.byId[id]
		local learned = set[id] or node.kind == "start"
		local can = not learned and Tree.canLearn(set, id, ctx, total)
		local open = Tree.gateOpen(node, ctx)
		local color = colorOf(node)
		f.diamond.BackgroundColor3 = if learned then color elseif can then C.panel else C.shadow
		f.diamond.BackgroundTransparency = if learned or can or open then 0 else 0.4
		f.ring.Color = if id == selected then C.text elseif learned or can then color else C.ring
		f.ring.Thickness = if id == selected then 3 elseif can then 2 else 1
		if query ~= "" then
			local hit = string.find(string.lower(node.name .. " " .. node.text), query, 1, true) ~= nil
			if hit then
				f.ring.Color = C.warm
				f.ring.Thickness = 3
			else
				f.diamond.BackgroundTransparency = 0.6
			end
		end
	end
	for _, l in lineFrames do
		local both = (set[l.a] or l.a == Tree.START) and (set[l.b] or l.b == Tree.START)
		l.frame.BackgroundColor3 = if both then C.gold else C.ring
		l.frame.BackgroundTransparency = if both then 0 else 0.25
	end
	local s = state()
	local mastery = (s and s.masteryPoints) or 0
	local raids = (s and s.raidPoints) or 0
	local from = `{Tree.levelPoints(player:GetAttribute("Level") or 1)} from levels, {mastery} from masteries`
	if raids > 0 then
		from ..= `, {raids} from raids`
	end
	header.Text = `{total - spent} free · {spent} spent of {total} ({from})`
end

-- The card for the node you tapped.
local function drawCard()
	for _, child in cardFrame:GetChildren() do
		if child:IsA("GuiObject") then
			child:Destroy()
		end
	end
	local node = selected and Tree.byId[selected]
	cardFrame.Visible = node ~= nil
	if not node then
		return
	end
	local set = learnedSet()
	local ctx = context()
	local learned = set[node.id] == true
	local kinds = {
		start = "The centre",
		minor = "Minor",
		notable = "Notable",
		attune = "Attunement",
		kit = "Starting kit",
		keystone = "Oath keystone",
		kinship = "Kinship",
	}
	local where = if node.root == "hearth" or node.root == "kin"
		then Tree.INFO[node.root].name
		else `{Tree.INFO[node.root].name} Root, ring {math.min(node.ring, 3)}{if node.ring == 4 then " (the Oath tip)" else ""}`
	Ui.text(cardFrame, node.name, 19, colorOf(node), { Font = Ui.headFont, Size = UDim2.new(1, 0, 0, 24), LayoutOrder = 1 })
	Ui.text(cardFrame, `{kinds[node.kind]} · {where} · {node.cost} point{if node.cost == 1 then "" else "s"}`, 13, C.muted, {
		Font = Ui.bodyFont,
		LayoutOrder = 2,
	})
	Ui.text(cardFrame, node.text, 15, C.text, {
		Font = Ui.bodyFont,
		TextWrapped = true,
		AutomaticSize = Enum.AutomaticSize.Y,
		Size = UDim2.new(1, 0, 0, 0),
		LayoutOrder = 3,
	})
	-- A Root's notables open its element's relics in climbs.
	if node.kind == "notable" and Tree.INFO[node.root] and node.root ~= "hearth" then
		local names = {}
		for _, relic in Relics.list do
			if relic.root == node.root then
				table.insert(names, relic.name)
			end
		end
		if #names > 0 then
			Ui.text(
				cardFrame,
				`Any {Tree.INFO[node.root].name} notable adds {table.concat(names, ", ")} to your relic pools.`,
				13,
				C.gold,
				{
					Font = Ui.bodyFont,
					TextWrapped = true,
					AutomaticSize = Enum.AutomaticSize.Y,
					Size = UDim2.new(1, 0, 0, 0),
					LayoutOrder = 4,
				}
			)
		end
	end
	local open, why = Tree.gateOpen(node, ctx)
	if node.oath then
		Ui.text(cardFrame, "An Oath: taking it shuts its pair.", 13, C.curse, { Font = Ui.bodyFont, LayoutOrder = 4 })
	end
	if not open then
		Ui.text(cardFrame, why or "", 14, C.danger, { LayoutOrder = 5 })
	end
	local row = Ui.frame(cardFrame, { BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 32), LayoutOrder = 6 })
	Ui.list(row, Enum.FillDirection.Horizontal, 6)
	if node.kind == "start" then
		return
	end
	if learned then
		Panel.button(row, "Forget", function()
			send({ op = "forget", id = node.id })
		end, { Size = UDim2.fromOffset(110, 30), TextSize = 15 }, Tree.canForget(set, node.id))
	else
		local can, reason = Tree.canLearn(set, node.id, ctx, points())
		Panel.button(row, "Learn", function()
			send({ op = "learn", id = node.id })
		end, { Size = UDim2.fromOffset(100, 30), TextSize = 15 }, can)
		if not can and open then
			local path = Tree.path(set, node.id, ctx)
			if path and #path > 1 then
				local cost = 0
				for _, id in path do
					cost += Tree.byId[id].cost
				end
				local free = points() - Tree.spent(set)
				Panel.button(row, `Learn path ({cost})`, function()
					send({ op = "path", id = node.id })
				end, { Size = UDim2.fromOffset(150, 30), TextSize = 15 }, cost <= free)
			elseif reason then
				Ui.text(row, reason, 13, C.muted, { Size = UDim2.fromOffset(180, 30), Font = Ui.bodyFont })
			end
		end
	end
end

local function choose(id: string?)
	selected = id
	drawCard()
	paint()
end

-- Builds the constellation once.
local function build()
	view = Ui.frame(nil :: any, { BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 0) })
	view:SetAttribute("Keep", true)
	view.Name = "TreeView"
	-- The top line: points, search and respec.
	local top = Ui.frame(view, { BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 30) })
	header = Ui.text(top, "", 14, C.gold, { Size = UDim2.new(1, -330, 1, 0), TextWrapped = true, Font = Ui.bodyFont })
	local box = Instance.new("TextBox")
	box.PlaceholderText = "Find a node..."
	box.Text = ""
	box.ClearTextOnFocus = false
	box.Font = Ui.bodyFont
	box.TextSize = 15
	box.TextColor3 = C.text
	box.PlaceholderColor3 = C.muted
	box.BackgroundColor3 = C.shadow
	box.AnchorPoint = Vector2.new(1, 0)
	box.Position = UDim2.new(1, -112, 0, 0)
	box.Size = UDim2.fromOffset(200, 28)
	box.Parent = top
	Ui.corner(box, 6)
	box:GetPropertyChangedSignal("Text"):Connect(function()
		search = box.Text
		paint()
	end)
	Panel.button(top, "Respec", function()
		send({ op = "reset" })
		choose(nil)
	end, { AnchorPoint = Vector2.new(1, 0), Position = UDim2.fromScale(1, 0), Size = UDim2.fromOffset(100, 28), TextSize = 15 })

	-- The viewport you drag.
	local port = Ui.frame(view, {
		Position = UDim2.fromOffset(0, 36),
		Size = UDim2.new(1, 0, 0, 340),
		BackgroundColor3 = C.shadow,
		BackgroundTransparency = 0.3,
		ClipsDescendants = true,
		Active = true,
	})
	Ui.corner(port, 8)
	portFrame = port
	canvas = Ui.frame(port, {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Size = UDim2.fromOffset(CANVAS, CANVAS),
		BackgroundTransparency = 1,
	})
	scale = Instance.new("UIScale")
	scale.Parent = canvas
	local half = CANVAS / 2
	-- Lines first, so nodes sit on top.
	for _, node in Tree.nodes do
		for _, other in node.links do
			local b = Tree.byId[other]
			if b.index > node.index then
				local a2 = Vector2.new(node.x, node.y)
				local b2 = Vector2.new(b.x, b.y)
				local mid = (a2 + b2) / 2
				local d = b2 - a2
				local line = Ui.frame(canvas, {
					AnchorPoint = Vector2.new(0.5, 0.5),
					Position = UDim2.fromOffset(half + mid.X, half + mid.Y),
					Size = UDim2.fromOffset(d.Magnitude, 3),
					Rotation = math.deg(math.atan2(d.Y, d.X)),
					BackgroundColor3 = C.ring,
				})
				table.insert(lineFrames, { frame = line, a = node.id, b = other })
			end
		end
	end
	for _, node in Tree.nodes do
		local r = SIZES[node.kind] or 8
		local button = Instance.new("TextButton")
		button.Text = ""
		button.BackgroundTransparency = 1
		button.AnchorPoint = Vector2.new(0.5, 0.5)
		button.Position = UDim2.fromOffset(half + node.x, half + node.y)
		button.Size = UDim2.fromOffset(math.max(28, r * 2.4), math.max(28, r * 2.4))
		button.ZIndex = 2
		button.Parent = canvas
		local diamond = Ui.diamond(button, Vector2.new(button.Size.X.Offset / 2, button.Size.Y.Offset / 2), r, C.shadow, { ZIndex = 2 })
		local ring = Instance.new("UIStroke")
		ring.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
		ring.Parent = diamond
		nodeFrames[node.id] = { diamond = diamond, ring = ring }
		button.Activated:Connect(function()
			if not TreePanel.dragged then
				Sounds.play("click", 0.35, 1.3)
				choose(node.id)
			end
		end)
	end
	-- Root jumps along the bottom of the viewport.
	local jumps = Ui.frame(port, {
		BackgroundTransparency = 1,
		AnchorPoint = Vector2.new(0, 1),
		Position = UDim2.new(0, 8, 1, -6),
		Size = UDim2.new(1, -16, 0, 26),
		ZIndex = 5,
	})
	Ui.list(jumps, Enum.FillDirection.Horizontal, 4)
	local targets = { { "hearth", 0, 0 } }
	for i, element in Tree.ELEMENTS do
		local angle = -math.pi / 2 + (i - 1) * (math.pi / 4)
		table.insert(targets, { element, math.cos(angle) * 560, math.sin(angle) * 560 })
	end
	for i, t in targets do
		local info = Tree.INFO[t[1]]
		local b = Panel.button(jumps, info.name, function()
			focus(t[2], t[3])
		end, { Size = UDim2.fromOffset(if i == 1 then 92 else 70, 24), TextSize = 13, LayoutOrder = i, ZIndex = 5 })
		b.TextColor3 = info.color
	end
	-- Zoom buttons.
	for k, label in { "+", "-" } do
		Panel.button(port, label, function()
			TreePanel.zoomBy(if label == "+" then 1.25 else 0.8)
		end, {
			AnchorPoint = Vector2.new(1, 0),
			Position = UDim2.new(1, -8, 0, 8 + (k - 1) * 34),
			Size = UDim2.fromOffset(30, 30),
			ZIndex = 5,
		})
	end
	-- The node card, bottom right over the viewport.
	cardFrame = Ui.frame(port, {
		AnchorPoint = Vector2.new(1, 1),
		Position = UDim2.new(1, -46, 1, -38),
		Size = UDim2.fromOffset(330, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		BackgroundColor3 = C.panel,
		BackgroundTransparency = 0.05,
		ZIndex = 6,
		Visible = false,
		Active = true,
	})
	Ui.corner(cardFrame, 8)
	Ui.stroke(cardFrame, C.panelEdge, 1.5)
	Ui.padding(cardFrame, 10)
	Ui.list(cardFrame, Enum.FillDirection.Vertical, 4)

	-- Dragging and zooming.
	local dragging: InputObject? = nil
	local last: Vector3? = nil
	local moved = 0
	local function inside(pos: Vector3): boolean
		local p, s = port.AbsolutePosition, port.AbsoluteSize
		return pos.X >= p.X and pos.Y >= p.Y and pos.X <= p.X + s.X and pos.Y <= p.Y + s.Y
	end
	UserInputService.InputBegan:Connect(function(input)
		if Panel.current() ~= "tree" or not view.Parent then
			return
		end
		local t = input.UserInputType
		if (t == Enum.UserInputType.MouseButton1 or t == Enum.UserInputType.Touch) and inside(input.Position) and not dragging then
			dragging = input
			last = input.Position
			moved = 0
			TreePanel.dragged = false
		end
	end)
	UserInputService.InputChanged:Connect(function(input)
		if Panel.current() ~= "tree" or not view.Parent then
			return
		end
		if input.UserInputType == Enum.UserInputType.MouseWheel and inside(input.Position) then
			TreePanel.zoomBy(if input.Position.Z > 0 then 1.15 else 1 / 1.15)
		elseif dragging and last and (input == dragging or input.UserInputType == Enum.UserInputType.MouseMovement) then
			local delta = input.Position - last
			last = input.Position
			moved += math.abs(delta.X) + math.abs(delta.Y)
			if moved > 8 then
				TreePanel.dragged = true
			end
			-- Screen pixels to panel units: undo the panel's own scale.
			pan += Vector2.new(delta.X, delta.Y) / math.max(0.2, Panel.scale())
			place()
		end
	end)
	UserInputService.InputEnded:Connect(function(input)
		if input == dragging or (dragging and input.UserInputType == Enum.UserInputType.MouseButton1) then
			dragging = nil
			last = nil
			task.defer(function()
				TreePanel.dragged = false
			end)
		end
	end)
	UserInputService.TouchPinch:Connect(function(_, pinch, _, inputState)
		if Panel.current() ~= "tree" or not view.Parent then
			return
		end
		if inputState == Enum.UserInputState.Begin then
			TreePanel.pinchFrom = zoom
		elseif TreePanel.pinchFrom then
			TreePanel.setZoom(TreePanel.pinchFrom * pinch)
			TreePanel.dragged = true
		end
	end)
	place()
end

function TreePanel.setZoom(z: number)
	local new = math.clamp(z, 0.2, 1.6)
	pan *= new / zoom
	zoom = new
	place()
end

function TreePanel.zoomBy(k: number)
	TreePanel.setZoom(zoom * k)
end

local function buildTree(body: ScrollingFrame)
	local level = player:GetAttribute("Level") or 1
	if level < Tree.OPEN_LEVEL then
		Panel.para(body, `The Ember Tree opens at level {Tree.OPEN_LEVEL}. Every climb pays XP, win or lose.`, C.text)
		return
	end
	if not view then
		build()
	end
	local size = Panel.bodySize()
	view.Size = UDim2.new(1, 0, 0, size.Y - 8)
	portFrame.Size = UDim2.new(1, 0, 0, size.Y - 46)
	view.LayoutOrder = Panel.nextOrder(body)
	view.Parent = body
	paint()
	drawCard()
end

-- Builds -----------------------------------------------------------------------

local function codeBox(parent: Instance, text: string, editable: boolean): TextBox
	local box = Instance.new("TextBox")
	box.Text = text
	box.ClearTextOnFocus = false
	box.TextEditable = editable
	box.Font = Enum.Font.Code
	box.TextSize = 13
	box.TextColor3 = C.gold
	box.PlaceholderText = "Paste a build code (ET1...)"
	box.PlaceholderColor3 = C.muted
	box.BackgroundColor3 = C.shadow
	box.TextXAlignment = Enum.TextXAlignment.Left
	box.TextTruncate = Enum.TextTruncate.AtEnd
	box.Size = UDim2.new(1, -170, 0, 28)
	box.Parent = parent
	Ui.corner(box, 6)
	return box
end

local function buildBuilds(body: ScrollingFrame)
	local s = state()
	local level = player:GetAttribute("Level") or 1
	if not s then
		Panel.para(body, "Reading your tree...")
		return
	end
	if level < Progression.BUILDS_LEVEL then
		Panel.para(body, `Saved builds and build codes open at level {Progression.BUILDS_LEVEL}. Respec is free at any level.`, C.text)
		return
	end
	local current = Panel.card(body, C.gold)
	Panel.heading(current, "This tree")
	Panel.para(current, "Share this code with a friend, or keep it somewhere safe.", C.muted)
	local row = Panel.row(current, 30)
	codeBox(row, s.code or "", true)
	local importRow = Panel.row(current, 30)
	local box = codeBox(importRow, "", true)
	Panel.button(importRow, "Use this code", function()
		send({ op = "import", code = box.Text })
	end, { AnchorPoint = Vector2.new(1, 0), Position = UDim2.fromScale(1, 0), Size = UDim2.fromOffset(160, 28), TextSize = 15 })

	-- A Hearth Keeper has two more; what is saved there stays loadable after.
	local slots = s.buildSlots + (if player:GetAttribute("Keeper") == true then Keeper.BUILD_SLOTS else 0)
	Panel.heading(body, `Saved builds · {#s.builds} of {slots}`)
	for slot = 1, math.max(slots, #s.builds) do
		local b = s.builds[slot]
		local card = Panel.card(body)
		local line = Panel.row(card, 30)
		Ui.text(line, if b then `{slot}. {b.name} · {b.count} nodes` else `{slot}. Empty`, 17, if b then C.text else C.muted, {
			Size = UDim2.new(1, -330, 1, 0),
		})
		local buttons = Ui.frame(line, {
			BackgroundTransparency = 1,
			AnchorPoint = Vector2.new(1, 0),
			Position = UDim2.fromScale(1, 0),
			Size = UDim2.fromOffset(330, 30),
		})
		local layout = Ui.list(buttons, Enum.FillDirection.Horizontal, 6)
		layout.HorizontalAlignment = Enum.HorizontalAlignment.Right
		if b then
			Panel.button(buttons, "Load", function()
				send({ op = "load", slot = slot })
			end, { Size = UDim2.fromOffset(80, 28), TextSize = 15, LayoutOrder = 1 })
		end
		if slot <= #s.builds + 1 and slot <= slots then
			Panel.button(buttons, if b then "Overwrite" else "Save here", function()
				send({ op = "save", slot = slot })
			end, { Size = UDim2.fromOffset(110, 28), TextSize = 15, LayoutOrder = 2 })
		end
		if b then
			Panel.button(buttons, "Delete", function()
				send({ op = "delete", slot = slot })
			end, { Size = UDim2.fromOffset(80, 28), TextSize = 15, LayoutOrder = 3 })
			local codeRow = Panel.row(card, 28)
			codeBox(codeRow, b.code or "", true).Size = UDim2.new(1, 0, 0, 26)
		end
	end
	if s.buildSlots < Progression.MAX_BUILD_SLOTS then
		Panel.button(body, `Another slot ({Progression.BUILD_SLOT_EMBERS} Embers)`, function()
			send({ op = "slot" })
		end, {
			Size = UDim2.fromOffset(280, 34),
			LayoutOrder = Panel.nextOrder(body),
		}, (s.embers or 0) >= Progression.BUILD_SLOT_EMBERS)
	end
end

-- Masteries --------------------------------------------------------------------

local function masteryRow(parent: Instance, name: string, rankText: string, fraction: number, color: Color3?)
	local row = Panel.row(parent, 20)
	Ui.text(row, name, 15, C.text, { Size = UDim2.new(0.45, 0, 1, 0) })
	Ui.text(row, rankText, 14, color or C.gold, {
		Position = UDim2.fromScale(0.45, 0),
		Size = UDim2.new(0.55, 0, 1, 0),
		TextXAlignment = Enum.TextXAlignment.Right,
		Font = Ui.bodyFont,
	})
	Panel.bar(parent, fraction, color)
end

local function buildMasteries(body: ScrollingFrame)
	local s = state()
	if not s or not s.mastery then
		Panel.para(body, "Reading your masteries...")
		return
	end
	local m = s.mastery
	Panel.para(
		body,
		`Masteries give {s.masteryPoints} of {Mastery.maxPoints()} tree points so far. Every style you love moves you forward.`,
		C.text
	)

	local patterns = Panel.card(body)
	Panel.heading(patterns, "Spellbooks")
	Panel.para(patterns, "Fell foes, climb floors and win with a book of each pattern. A tree point at ranks 5 and 10.")
	for _, id in Mastery.PATTERNS do
		local xp = m.p[id] or 0
		local rank = Mastery.patternRank(xp)
		local low = if rank == 0 then 0 else Mastery.patternNeed(rank)
		local high = Mastery.patternNeed(math.min(rank + 1, Mastery.PATTERN_RANKS))
		local fraction = if rank >= Mastery.PATTERN_RANKS then 1 else (xp - low) / math.max(1, high - low)
		masteryRow(patterns, Mastery.patternName(id), `rank {rank} of {Mastery.PATTERN_RANKS}`, fraction)
	end

	local floors = Panel.card(body)
	Panel.heading(floors, "Floors")
	Panel.para(floors, "Clear rooms on each floor and beat its boss. A tree point at rank 5.")
	for _, id in Mastery.FLOORS do
		local score = m.f[id] or 0
		local rank = Mastery.floorRank(score)
		local low = if rank == 0 then 0 else Mastery.FLOOR_NEED[rank]
		local high = Mastery.FLOOR_NEED[math.min(rank + 1, Mastery.FLOOR_RANKS)]
		local fraction = if rank >= Mastery.FLOOR_RANKS then 1 else (score - low) / math.max(1, high - low)
		masteryRow(floors, Mastery.floorName(id), `rank {rank} of {Mastery.FLOOR_RANKS}`, fraction)
	end

	local bosses = Panel.card(body)
	Panel.heading(bosses, "Bosses")
	Panel.para(bosses, "Beat each boss at heat 0, 3, 6 and 10. A tree point at heat 10.")
	for _, id in Mastery.FLOORS do
		local tier = Mastery.bossTier(m.b[id])
		local next = Mastery.BOSS_TIERS[tier + 1]
		masteryRow(
			bosses,
			Mastery.bossName(id),
			if next then `{tier} of 4 · next at heat {next}` else "all four",
			tier / #Mastery.BOSS_TIERS,
			Color3.fromHex("da9b80")
		)
	end

	local journal = Panel.card(body)
	Panel.heading(journal, "Journal")
	local found = s.journalFound or 0
	local steps = Mastery.journalSteps(found)
	masteryRow(
		journal,
		`{found} of {Mastery.journalTotal()} found`,
		`step {steps} of {Mastery.JOURNAL_STEPS}`,
		steps / Mastery.JOURNAL_STEPS,
		C.ward
	)
	Panel.para(journal, "Relics, pairings and resonances. A tree point for every tenth.")
end

function TreePanel.open(tab: number?)
	Panel.open({
		key = "tree",
		title = "The Ember Tree",
		tab = tab,
		tabs = {
			{ name = "Tree", build = buildTree },
			{ name = "Builds", build = buildBuilds },
			{ name = "Masteries", build = buildMasteries },
		},
	})
end

-- Free points wait on the bar's Tree diamond.
function TreePanel.freePoints(): number
	local s = state()
	if not s or not s.tree then
		return 0
	end
	local set = learnedSet()
	return math.max(0, points() - Tree.spent(set))
end

return TreePanel
