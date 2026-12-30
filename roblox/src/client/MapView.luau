--!nonstrict
-- The floor map, ported from the Godot game's minimap and full map
-- (ui.gd draw_floor_map). The map knows the rooms you have walked through
-- and every room glimpsed through one of their open doorways, so it shows
-- each way on that is still unexplored. A hidden doorway shows nothing
-- until a bomb opens it.
--
-- A small map sits top right during a climb; M (gamepad Back, touch MAP)
-- opens the whole floor, and so does tapping the small map.

local ContextActionService = game:GetService("ContextActionService")
local Players = game:GetService("Players")
local GuiService = game:GetService("GuiService")
local RunService = game:GetService("RunService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local StarterGui = game:GetService("StarterGui")
local UserInputService = game:GetService("UserInputService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Floors = require(Shared.Floors)
local Net = require(Shared.Net)
local Twists = require(Shared.Twists)

local Ui = require(script.Parent.Ui)

local MapView = {}

local player = Players.LocalPlayer

local COLORS = {
	current = Color3.fromHex("f3e6c8"),
	treasure = Color3.fromHex("ffd27a"),
	shop = Color3.fromHex("afcfaa"),
	dark = Color3.fromHex("b98ae0"),
	boss = Color3.fromHex("da9b80"),
	secret = Color3.fromHex("b9a2c9"),
	rest = Color3.fromHex("ffb070"),
	folk = Color3.fromHex("8fc6e8"),
	cleared = Color3.fromHex("9b9e82"),
	unexplored = Color3.fromHex("626957"),
}

-- What the tower remembers waits here, whether or not you have found the
-- way yet: a champion, a grudge against one of you, something you woke.
local MARKS = {
	champion = { color = Color3.fromHex("ffcf6a"), word = "champion" },
	grudge = { color = Color3.fromHex("ff5a4a"), word = "grudge" },
	woken = { color = Color3.fromHex("8fe3ff"), word = "newly woken" },
	captive = { color = Color3.fromHex("ffffff"), word = "someone locked up" },
}
local MARK_ORDER = { "captive", "champion", "grudge", "woken" }

local floor = nil -- the plan the server sent
local visited: { [string]: boolean } = {}
local current: string? = nil
local changed = true

local gui: ScreenGui
local mini: Frame
local miniContent: Frame
local full: Frame
local fullContent: Frame
local fullLine: TextLabel
local twistLine: TextLabel
local markLine: Frame

local function ownerAt(x: number, z: number): string?
	return floor and floor.owners[`{x},{z}`]
end

-- Rooms you may know about: walked through, or seen through an open door.
local function known(): { [string]: boolean }
	local out = {}
	if floor.whole then
		for _, room in floor.rooms do
			out[room.id] = true
		end
		return out
	end
	for id in visited do
		out[id] = true
		for _, portal in floor.portalsOf[id] or {} do
			if not portal.hidden or portal.hint then
				out[if portal.a == id then portal.b else portal.a] = true
			end
		end
	end
	return out
end

local function colorOf(room): Color3
	if room.id == current then
		return COLORS.current
	end
	if COLORS[room.t] and room.t ~= "combat" then
		return COLORS[room.t]
	end
	return if visited[room.id] then COLORS.cleared else COLORS.unexplored
end

-- Draws the known rooms into `content`, one square per cell, with short
-- bars for doorways. Returns the pixel position of a cell coordinate.
local function draw(content: Frame, px: number): (number, number) -> Vector2
	for _, child in content:GetChildren() do
		child:Destroy()
	end
	local minX, minZ = math.huge, math.huge
	for _, room in floor.rooms do
		for _, c in room.cells do
			minX, minZ = math.min(minX, c[1]), math.min(minZ, c[2])
		end
	end
	local function at(x: number, z: number): Vector2
		return Vector2.new((x - minX) * px, (z - minZ) * px)
	end
	local seen = known()
	local inset = math.max(2, px * 0.12)
	for _, room in floor.rooms do
		if not seen[room.id] then
			continue
		end
		local color = colorOf(room)
		local walked = visited[room.id]
		local own = {}
		for _, c in room.cells do
			own[`{c[1]},{c[2]}`] = true
		end
		for _, c in room.cells do
			local x, z = c[1], c[2]
			-- Cells of one room merge across their own seams.
			local left = if own[`{x - 1},{z}`] then 0 else inset
			local right = if own[`{x + 1},{z}`] then 0 else inset
			local top = if own[`{x},{z - 1}`] then 0 else inset
			local bottom = if own[`{x},{z + 1}`] then 0 else inset
			local p = at(x, z)
			local square = Ui.frame(content, {
				Position = UDim2.fromOffset(p.X + left, p.Y + top),
				Size = UDim2.fromOffset(px - left - right, px - top - bottom),
				BackgroundColor3 = color,
				BackgroundTransparency = if walked then 0.15 else 0.75,
				BorderSizePixel = 0,
			})
			if room.id == current then
				Ui.stroke(square, Color3.fromHex("ffd27a"), 1.5)
			end
		end
	end
	for _, portal in floor.portals do
		if (portal.hidden and not portal.hint) or not seen[portal.a] or not seen[portal.b] then
			continue
		end
		local p = at(portal.x, portal.z) + Vector2.new(px / 2, px / 2) + Vector2.new(portal.dx, portal.dz) * (px / 2)
		local long = math.max(4, px * 0.32)
		local thin = math.max(2, px * 0.14)
		local size = if portal.dx ~= 0 then Vector2.new(inset * 2 + 2, long) else Vector2.new(long, inset * 2 + 2)
		if size.X < thin then
			size = Vector2.new(thin, size.Y)
		end
		Ui.frame(content, {
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromOffset(p.X, p.Y),
			Size = UDim2.fromOffset(size.X, size.Y),
			-- A hidden doorway the Cartographer knows of: a bomb opens it.
			BackgroundColor3 = if portal.hidden then COLORS.secret else Color3.fromHex("9d9878"),
			BorderSizePixel = 0,
		})
	end
	for _, room in floor.rooms do
		local mark = MARKS[room.m or ""]
		if mark then
			local x, z = 0, 0
			for _, c in room.cells do
				x += c[1] / #room.cells
				z += c[2] / #room.cells
			end
			if #room.cells == 3 then -- an L has its middle outside: its corner will do
				local corner = room.cells[1]
				for _, c in room.cells do
					if math.abs(c[1] - x) + math.abs(c[2] - z) < math.abs(corner[1] - x) + math.abs(corner[2] - z) then
						corner = c
					end
				end
				x, z = corner[1], corner[2]
			end
			local p = at(x, z) + Vector2.new(px / 2, px / 2)
			local r = math.max(5, px * 0.2)
			Ui.diamond(content, p, r + 1.5, Color3.fromHex("14110d"), { ZIndex = 2 })
			Ui.diamond(content, p, r, mark.color, { Name = "Mark", ZIndex = 2 })
		end
	end
	return at
end

-- Where you stand, in cells (fractional).
local function standing(): Vector2?
	local root = player.Character and player.Character:FindFirstChild("HumanoidRootPart")
	if not root or not floor then
		return nil
	end
	local p = root.Position - floor.origin
	return Vector2.new(p.X / floor.cell, p.Z / floor.cell)
end

local miniAt: ((number, number) -> Vector2)? = nil

local function update()
	if not floor or player:GetAttribute("InRun") ~= true then
		mini.Visible = false
		full.Visible = false
		Ui.blurWorld("map", false)
		return
	end
	mini.Visible = not full.Visible
	local here = standing()
	if here then
		local id = ownerAt(math.floor(here.X), math.floor(here.Y))
		if id and id ~= current then
			current = id
			changed = true
		end
		if id and not visited[id] then
			visited[id] = true
			changed = true
		end
	end
	if changed then
		changed = false
		miniAt = draw(miniContent, 18)
		if full.Visible then
			MapView.drawFull()
		end
	end
	if here and miniAt then
		local p = miniAt(0, 0) + here * 18
		miniContent.Position = UDim2.new(0.5, -p.X, 0.5, -p.Y)
	end
end

-- What bends the rules here: the floor's own twist, then the climb's.
local function twistNames(): string
	local runState = ReplicatedStorage:FindFirstChild("RunState")
	local names = {}
	if runState then
		local own = Floors.twistById[runState:GetAttribute("Twist") or ""]
		if own then
			table.insert(names, own.name)
		end
		for id in string.gmatch(runState:GetAttribute("ClimbTwists") or "", "[^,]+") do
			if Twists.byId[id] then
				table.insert(names, `{Twists.byId[id].name}: {Twists.byId[id].line}`)
			end
		end
	end
	return table.concat(names, "  ·  ")
end

function MapView.drawFull()
	twistLine.Text = twistNames()
	local w, h = 0, 0
	local minX, minZ, maxX, maxZ = math.huge, math.huge, -math.huge, -math.huge
	for _, room in floor.rooms do
		for _, c in room.cells do
			minX, minZ = math.min(minX, c[1]), math.min(minZ, c[2])
			maxX, maxZ = math.max(maxX, c[1]), math.max(maxZ, c[2])
		end
	end
	w, h = maxX - minX + 1, maxZ - minZ + 1
	local px = math.floor(math.min(560 / w, 356 / h, 56))
	fullContent.Size = UDim2.fromOffset(w * px, h * px)
	local at = draw(fullContent, px)
	local here = standing()
	if here then
		local p = at(0, 0) + here * px
		Ui.frame(fullContent, {
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromOffset(p.X, p.Y),
			Size = UDim2.fromOffset(10, 10),
			BackgroundColor3 = Color3.fromHex("ffd27a"),
			ZIndex = 3,
		})
	end
	markLine:ClearAllChildren()
	local layout = Ui.list(markLine, Enum.FillDirection.Horizontal, 5)
	layout.VerticalAlignment = Enum.VerticalAlignment.Center
	for i, id in MARK_ORDER do
		for _, room in floor.rooms do
			if room.m == id then
				local spot = Ui.frame(markLine, { BackgroundTransparency = 1, Size = UDim2.fromOffset(16, 20), LayoutOrder = i * 2 })
				Ui.diamond(spot, Vector2.new(8, 10), 6, MARKS[id].color)
				Ui.text(markLine, MARKS[id].word .. "  ", 14, MARKS[id].color, {
					Size = UDim2.fromOffset(0, 20),
					AutomaticSize = Enum.AutomaticSize.X,
					LayoutOrder = i * 2 + 1,
				})
				break
			end
		end
	end
	local main, seen = 0, 0
	for _, room in floor.rooms do
		if room.t ~= "secret" then
			main += 1
			if visited[room.id] then
				seen += 1
			end
		end
	end
	fullLine.Text =
		`Floor {floor.floor} · {seen} of {main} rooms visited · gold: reliquary · green: merchant · blue: a friend · purple: Death · red: the boss`
end

function MapView.toggle()
	if not floor or player:GetAttribute("InRun") ~= true then
		return
	end
	full.Visible = not full.Visible
	Ui.blurWorld("map", full.Visible)
	if full.Visible then
		MapView.drawFull()
	end
	update()
end

local function topInset(): number
	return math.max(0, GuiService:GetGuiInset().Y)
end

local function build()
	gui = Ui.screen("EmberkeepMap", 2)
	gui.ScreenInsets = Enum.ScreenInsets.DeviceSafeInsets
	-- The small map: a dark slab top right, on the HUD's 1280 x 720 canvas.
	mini = Ui.frame(gui, {
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, -12, 0, topInset() + 6),
		Size = UDim2.fromOffset(168, 168),
		BackgroundColor3 = Ui.colors.shadow,
		BackgroundTransparency = 0.2,
		ClipsDescendants = true,
		Visible = false,
	})
	mini.Name = "MiniMap"
	Ui.slab(mini)
	Ui.pins(mini)
	Ui.fit(mini)
	miniContent = Ui.frame(mini, { BackgroundTransparency = 1, Size = UDim2.fromOffset(1, 1) })
	Ui.diamond(mini, Vector2.new(84, 84), 6, Ui.colors.gold, {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		ZIndex = 3,
	})
	Ui.text(mini, if UserInputService.TouchEnabled then "TAP" else "M", 12, Ui.colors.muted, {
		AnchorPoint = Vector2.new(1, 1),
		Position = UDim2.new(1, -23, 1, -7),
		Size = UDim2.fromOffset(30, 16),
		TextXAlignment = Enum.TextXAlignment.Right,
		ZIndex = 4,
	})
	-- Tapping the small map opens the whole floor.
	local tap = Instance.new("TextButton")
	tap.Text = ""
	tap.BackgroundTransparency = 1
	tap.Size = UDim2.fromScale(1, 1)
	tap.ZIndex = 5
	tap.Parent = mini
	tap.Activated:Connect(function()
		MapView.toggle()
	end)

	full = Ui.frame(gui, {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromOffset(660, 500),
		BackgroundTransparency = 0.04,
		Visible = false,
	})
	Ui.slab(full)
	Ui.pins(full)
	Ui.fit(full)
	Ui.text(full, "The way home", 26, Ui.colors.gold, {
		Position = UDim2.fromOffset(20, 14),
		Size = UDim2.new(1, -140, 0, 32),
		Font = Ui.headFont,
	})
	markLine = Ui.frame(full, {
		Name = "Marks",
		BackgroundTransparency = 1,
		Position = UDim2.fromOffset(212, 20),
		Size = UDim2.fromOffset(330, 22),
	})
	twistLine = Ui.text(full, "", 14, Twists.COLOR, {
		Position = UDim2.fromOffset(20, 48),
		Size = UDim2.new(1, -40, 0, 34), -- the Gauntlet's three take two lines
		TextWrapped = true,
		TextYAlignment = Enum.TextYAlignment.Top,
		Font = Ui.bodyFont,
	})
	fullContent = Ui.frame(full, {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.new(0.5, 0, 0.5, 18),
		BackgroundTransparency = 1,
	})
	fullLine = Ui.text(full, "", 14, Ui.colors.muted, {
		AnchorPoint = Vector2.new(0, 1),
		Position = UDim2.new(0, 16, 1, -10),
		TextXAlignment = Enum.TextXAlignment.Center,
		TextWrapped = true,
		Size = UDim2.new(1, -32, 0, 34),
		Font = Ui.bodyFont,
	})
	local close = Ui.button(full, "Close", Ui.colors.button, {
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, -14, 0, 14),
		Size = UDim2.fromOffset(96, 34),
		TextSize = 16,
	})
	close.Activated:Connect(MapView.toggle)
end

-- Whether the whole map is open (it frees the cursor like a menu).
function MapView.isOpen(): boolean
	return full ~= nil and full.Visible
end

function MapView.start()
	build()
	Net.event("Map").OnClientEvent:Connect(function(message)
		if message.op == "floor" then
			local owners, portalsOf = {}, {}
			for _, room in message.rooms do
				for _, c in room.cells do
					owners[`{c[1]},{c[2]}`] = room.id
				end
			end
			for _, portal in message.portals do
				for _, side in { portal.a, portal.b } do
					portalsOf[side] = portalsOf[side] or {}
					table.insert(portalsOf[side], portal)
				end
			end
			message.owners = owners
			message.portalsOf = portalsOf
			floor = message
			visited = {}
			current = nil
			changed = true
		elseif message.op == "reveal" and floor then
			for _, portal in floor.portals do
				if portal.id == message.id then
					portal.hidden = false
					changed = true
				end
			end
		elseif message.op == "whole" and floor then
			-- The Mapmaker's copy: every room, and where the hidden one is.
			floor.whole = true
			for _, portal in floor.portals do
				portal.hint = portal.hint or portal.hidden
			end
			changed = true
		elseif message.op == "unmark" and floor then
			for _, room in floor.rooms do
				if room.id == message.id then
					room.m = nil
					changed = true
				end
			end
		end
	end)
	ContextActionService:BindAction("EmberkeepMap", function(_, state)
		if player:GetAttribute("InRun") ~= true then
			return Enum.ContextActionResult.Pass
		end
		if state == Enum.UserInputState.Begin then
			MapView.toggle()
		end
		return Enum.ContextActionResult.Sink
	end, false, Enum.KeyCode.M, Enum.KeyCode.ButtonSelect)
	-- The player list would sit on the map; it returns in the Hearth.
	player:GetAttributeChangedSignal("InRun"):Connect(function()
		local inRun = player:GetAttribute("InRun") == true
		pcall(function()
			StarterGui:SetCoreGuiEnabled(Enum.CoreGuiType.PlayerList, not inRun)
		end)
		if not inRun then
			floor = nil
			full.Visible = false
			Ui.blurWorld("map", false)
		end
		update()
	end)
	local acc = 0
	RunService.RenderStepped:Connect(function(dt)
		acc += dt
		if acc >= 0.1 then
			acc = 0
			update()
		end
	end)
end

return MapView
