--!nonstrict
-- The people of the tower, as this client sees them (Shared/Folk). What
-- they say appears over their heads, they breathe, and they turn to look
-- at you when you come near. In the Hearth, this side puts up the ones this
-- player has freed; the server only knows where each would stand. It also
-- hangs the signs over the Mapmaker's two stairs.

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Figures = require(Shared.Figures)
local Folk = require(Shared.Folk)
local Net = require(Shared.Net)
local Rng = require(Shared.Rng)

local MetaState = require(script.Parent.MetaState)
local Ui = require(script.Parent.Ui)

local People = {}

local player = Players.LocalPlayer

local LOOK_RANGE = 26 -- studs, from which they turn to you
local HOME_RANGE = 13 -- and from which they speak, in the Hearth
local QUIET = 45 -- seconds before one of them speaks again there

local gui: ScreenGui
local home: Folder -- the ones this client built

-- What they say -----------------------------------------------------------------

local WIDE = 290
local LETTERS = 38 -- a second
local bubbles: { [Instance]: { board: BillboardGui, words: TextLabel, letters: number, began: number, goneAt: number } } = {}

function People.say(model: Instance, name: string, line: string, color: Color3)
	local chest = model:IsA("Model") and model.PrimaryPart
	if not chest then
		return
	end
	local old = bubbles[model]
	if old then
		old.board:Destroy()
	end
	local board = Instance.new("BillboardGui")
	board.Name = "Words"
	board.Size = UDim2.fromOffset(WIDE, 104)
	board.StudsOffsetWorldSpace = Vector3.new(0, 4.4, 0)
	board.SizeOffset = Vector2.new(0, 0.5)
	board.AlwaysOnTop = true
	board.LightInfluence = 0
	board.MaxDistance = 70
	board.Adornee = chest
	board.Parent = gui
	-- The stone grows with the words, up from its foot.
	local stone = Ui.frame(board, {
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.fromScale(0.5, 1),
		Size = UDim2.fromOffset(WIDE, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		BackgroundColor3 = Ui.colors.shadow,
		BackgroundTransparency = 0.18,
	})
	Ui.corner(stone, 8)
	Ui.stroke(stone, color:Lerp(Ui.colors.shadow, 0.35), 1.5)
	Ui.padding(stone, 9)
	Ui.list(stone, Enum.FillDirection.Vertical, 1, Enum.HorizontalAlignment.Center)
	Ui.text(stone, name, 12, color, { TextXAlignment = Enum.TextXAlignment.Center, LayoutOrder = 1 })
	local words = Ui.text(stone, line, 14, Ui.colors.text, {
		Name = "Line",
		TextXAlignment = Enum.TextXAlignment.Center,
		TextWrapped = true,
		AutomaticSize = Enum.AutomaticSize.Y,
		Size = UDim2.new(1, 0, 0, 18),
		LayoutOrder = 2,
		Font = Ui.bodyFont,
		MaxVisibleGraphemes = 0,
	})
	local letters = utf8.len(line) or #line
	local now = os.clock()
	bubbles[model] = { board = board, words = words, letters = letters, began = now, goneAt = now + letters / LETTERS + 3.6 }
end

-- Alive -----------------------------------------------------------------------------

type Pose = {
	model: Model,
	seed: number,
	turn: number,
	base: CFrame,
	parts: { { part: BasePart, at: CFrame, head: boolean, limb: boolean } },
}
local poses: { [Model]: Pose } = {}
local STILL = { Hem = true, Solid = true, Staff = true, StaffLamp = true }

local function poseOf(model: Model): Pose
	local chest = model.PrimaryPart
	local base = chest.CFrame
	local parts = {}
	for _, piece in model:GetDescendants() do
		if piece:IsA("BasePart") and not STILL[piece.Name] then
			table.insert(parts, {
				part = piece,
				at = base:ToObjectSpace(piece.CFrame),
				head = piece:GetAttribute("Head") == true,
				limb = piece.Name == "Arm" or piece.Name == "Hand",
			})
		end
	end
	return { model = model, seed = #parts * 1.7 + base.Position.X, turn = 0, base = base, parts = parts }
end

local NECK = CFrame.new(0, 0.9, 0)

local function breathe(pose: Pose, near: Vector3?, now: number, dt: number)
	local want = 0
	if near then
		local to = pose.base:PointToObjectSpace(near)
		want = math.clamp(math.atan2(-to.X, -to.Z), -1.1, 1.1)
	else
		-- Nobody here: they look about, at nothing much.
		want = math.sin(now * 0.31 + pose.seed) * 0.5 * math.max(0, math.sin(now * 0.13 + pose.seed * 2))
	end
	pose.turn += (want - pose.turn) * math.min(1, dt * 5)
	local up = math.sin(now * 1.9 + pose.seed)
	local rise = CFrame.new(0, up * 0.045, 0)
	local nod = math.sin(now * 0.83 + pose.seed * 3) * 0.04
	local body = pose.base * rise
	local head = body * NECK * CFrame.Angles(0, pose.turn, 0) * CFrame.Angles(nod, 0, 0) * NECK:Inverse()
	local limb = body * CFrame.Angles(up * 0.02, 0, 0)
	for _, p in pose.parts do
		p.part.CFrame = (if p.head then head elseif p.limb then limb else body) * p.at
	end
end

-- At home ---------------------------------------------------------------------------

local built: { [string]: Model } = {}
local quietUntil: { [string]: number } = {}
local greeted: { [string]: boolean } = {}

local function record()
	local s = MetaState.state
	return s and s.folk
end

local function refreshHome()
	local folk = record()
	if not folk then
		return
	end
	for _, spot in CollectionService:GetTagged("FolkSpot") or {} do
		local who = spot:GetAttribute("Who")
		if Folk.byId[who] and table.find(folk.freed, who) and not built[who] then
			built[who] = Figures.build(who, spot.CFrame * CFrame.new(0, -spot.Size.Y / 2, 0), home)
			Figures.corner(who, spot.CFrame * CFrame.new(0, -spot.Size.Y / 2, 0), home)
		end
	end
end

local function homeTalk(at: Vector3, now: number)
	local folk = record()
	for who, model in built do
		local chest = model.PrimaryPart
		if chest and now > (quietUntil[who] or 0) and (chest.CFrame.Position - at).Magnitude < HOME_RANGE then
			quietUntil[who] = now + QUIET
			local person = Folk.byId[who]
			local line = person.home
			if greeted[who] or (folk and folk.last) then
				line = Folk.line(who, folk and folk.last, not greeted[who], Rng.new(math.floor(now)))
			end
			greeted[who] = true
			People.say(model, person.name, line, person.color)
			return
		end
	end
end

-- The signs over two stairs ------------------------------------------------------------

local signs: { [Instance]: BillboardGui } = {}

local function sign(stair: Instance)
	local name, twist, prize = string.match(stair:GetAttribute("Way") or "", "^(.-)|(.-)|(.-)$")
	local foot = stair:FindFirstChild("PromptPoint")
	if not name or not foot then
		return
	end
	local board = Instance.new("BillboardGui")
	board.Name = "WaySign"
	board.Size = UDim2.fromOffset(230, 92)
	board.StudsOffsetWorldSpace = Vector3.new(0, 6.5, 0)
	board.LightInfluence = 0
	board.AlwaysOnTop = true
	board.MaxDistance = 90
	board.Adornee = foot
	board.Parent = gui
	local stone = Ui.frame(board, { Size = UDim2.fromScale(1, 1), BackgroundColor3 = Ui.colors.shadow, BackgroundTransparency = 0.25 })
	Ui.corner(stone, 8)
	Ui.stroke(stone, stair.Color, 1.5)
	for i, row in
		{
			{ name, 19, stair.Color, Ui.headFont },
			{ twist, 13, Color3.fromHex("e8c0ff"), Ui.bodyFont },
			{ prize, 14, Ui.colors.gold, Ui.font },
		}
	do
		Ui.text(stone, row[1], row[2], row[3], {
			Position = UDim2.fromOffset(8, ({ 6, 36, 60 })[i]),
			Size = UDim2.new(1, -16, 0, row[2] + 6),
			TextXAlignment = Enum.TextXAlignment.Center,
			TextTruncate = Enum.TextTruncate.AtEnd,
			Font = row[4],
		})
	end
	signs[stair] = board
end

-- Every frame, and a slower look round ----------------------------------------------------

local since = 1
function People.step(dt: number)
	local now = os.clock()
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	local here = root and root.Position
	since += dt
	if since > 0.4 then
		since = 0
		for _, model in CollectionService:GetTagged("Figure") or {} do
			if not poses[model] and model:IsDescendantOf(Workspace) and model.PrimaryPart then
				poses[model] = poseOf(model)
			end
		end
		for _, stair in CollectionService:GetTagged("Way") or {} do
			if not signs[stair] and stair:IsDescendantOf(Workspace) then
				sign(stair)
			end
		end
		for stair, board in signs do
			if not stair:IsDescendantOf(Workspace) then
				board:Destroy()
				signs[stair] = nil
			end
		end
		if here and player:GetAttribute("InRun") ~= true then
			refreshHome()
			homeTalk(here, now)
		end
	end
	for model, pose in poses do
		local chest = model.PrimaryPart
		if not chest or not model:IsDescendantOf(Workspace) then
			poses[model] = nil
			continue
		end
		-- In a cage that is coming down, the server moves them.
		local moved = (chest.CFrame.Position - pose.base.Position).Magnitude
		if moved > 0.4 then
			poses[model] = nil
			continue
		end
		local far = if here then (here - pose.base.Position).Magnitude else math.huge
		if far < 120 then
			breathe(pose, if far < LOOK_RANGE then here else nil, now, dt)
		end
	end
	for model, bubble in bubbles do
		if now > bubble.goneAt or not model:IsDescendantOf(Workspace) then
			bubble.board:Destroy()
			bubbles[model] = nil
		else
			bubble.words.MaxVisibleGraphemes = math.min(bubble.letters, math.floor((now - bubble.began) * LETTERS))
		end
	end
end

function People.start()
	gui = Ui.screen("EmberkeepPeople", 1)
	home = Instance.new("Folder")
	home.Name = "FreedFolk"
	home.Parent = Workspace
	Net.event("Notify").OnClientEvent:Connect(function(item)
		if item.kind == "say" and typeof(item.figure) == "Instance" then
			People.say(item.figure, item.title, item.line, item.color)
		end
	end)
	RunService.RenderStepped:Connect(People.step)
end

return People
