--!nonstrict
-- Hangs each foe's own parts on the body the server moves (what they are:
-- Shared/FoeLooks), and moves its limbs. Nothing here is asked for by the
-- server or told to it: a foe is hit, and hits, by its body alone.

local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local FoeKinds = require(Shared.Foes)
local FoeLooks = require(Shared.FoeLooks)

local FoeBodies = {}

local FAR = 95 -- studs: beyond this, limbs hold still
local OUT = CFrame.Angles(0, 0, math.rad(-90)) -- a tall body is a rod on its end

type Worn = {
	body: BasePart,
	unroll: CFrame?,
	parts: { any },
	list: { BasePart },
	clear: number, -- the body's own transparency
	fade: number,
	tint: Color3,
	stride: number,
	pace: number,
	strike: number,
	last: Vector3,
	seed: number,
}
local worn: { [Model]: Worn } = {}
FoeBodies.worn = worn

local function shaded(color: Color3, shade: number?): Color3
	return if shade then color:Lerp(Color3.new(0.05, 0.04, 0.05), shade) else color
end

local function dress(model: Model, body: BasePart): Worn?
	local r, h = model:GetAttribute("R"), model:GetAttribute("H")
	if type(r) ~= "number" or type(h) ~= "number" then
		return nil
	end
	local def = FoeKinds[model.Name]
	local parts = FoeLooks.parts(model.Name, r, h)
	local list = {}
	for _, piece in parts do
		local p = Instance.new("Part")
		p.Name = "Look" .. piece.name
		p.Anchored = true
		p.CanCollide = false
		p.CanQuery = false
		p.CanTouch = false
		p.CastShadow = false
		p.Size = piece.size
		if piece.round then
			local mesh = Instance.new("SpecialMesh")
			mesh.MeshType = Enum.MeshType.Sphere
			mesh.Parent = p
		else
			p.Shape = (Enum.PartType :: any)[piece.shape]
		end
		p.Color = piece.color or shaded(body.Color, piece.shade)
		p.Material = if piece.glow
			then Enum.Material.Neon
			elseif piece.metal then Enum.Material.Metal
			elseif not piece.color then Enum.Material.Glass
			else Enum.Material.SmoothPlastic
		p.Transparency = piece.clear
		p.Parent = model
		table.insert(list, p)
	end
	return {
		body = body,
		unroll = if type(def) == "table" and def.shape == "tall" then OUT else nil,
		parts = parts,
		list = list,
		clear = if type(def) == "table" and def.inert then 0 else 0.35,
		fade = 0,
		tint = body.Color,
		stride = 0,
		pace = 0,
		strike = 0,
		last = body.CFrame.Position,
		seed = r * 7 + #parts,
	}
end

local moved: { BasePart } = {}
local places: { CFrame } = {}

-- Where a foe's parts are now. `here` is the camera, or nil to pose anyway.
local function pose(model: Model, w: Worn, now: number, dt: number, here: Vector3?)
	local body = w.body
	local frame = body.CFrame
	local at = frame.Position
	local gone = Vector3.new(at.X - w.last.X, 0, at.Z - w.last.Z).Magnitude
	w.last = at
	local speed = if dt > 0 then gone / dt else 0
	w.pace += (math.clamp(speed / 7, 0, 1.4) - w.pace) * math.min(1, dt * 6)
	w.stride += gone * 0.9
	w.strike += ((if model:GetAttribute("Striking") == true then 1 else 0) - w.strike) * math.min(1, dt * 14)
	local fade = math.clamp((body.Transparency - w.clear) / (1 - w.clear), 0, 1)
	if math.abs(fade - w.fade) > 0.01 then
		w.fade = fade
		for i, p in w.list do
			local clear = w.parts[i].clear
			p.Transparency = clear + (1 - clear) * fade
		end
	end
	if body.Color ~= w.tint then
		w.tint = body.Color
		for i, p in w.list do
			if not w.parts[i].color then
				p.Color = shaded(body.Color, w.parts[i].shade)
			end
		end
	end
	local base = if w.unroll then frame * w.unroll else frame
	local still = here ~= nil and (here - at).Magnitude > FAR
	local t = if still then 0 else now + w.seed
	for i, p in w.list do
		local piece = w.parts[i]
		table.insert(moved, p)
		table.insert(places, base * piece.at * FoeLooks.joint(piece, t, w.stride, w.pace, w.strike) * piece.off)
	end
end

function FoeBodies.step(dt: number)
	local run = Workspace:FindFirstChild("Run")
	local folder = run and run:FindFirstChild("Foes")
	for model in worn do
		if model.Parent == nil or model.Parent ~= folder then
			worn[model] = nil
		end
	end
	if not folder then
		return
	end
	table.clear(moved)
	table.clear(places)
	local camera = Workspace.CurrentCamera
	local here = camera and camera.CFrame.Position
	local now = os.clock()
	for _, model in folder:GetChildren() do
		if not model:IsA("Model") or not FoeLooks.byKind[model.Name] then
			continue
		end
		local w = worn[model]
		if not w then
			local body = model.PrimaryPart
			w = body and dress(model, body)
			if not w then
				continue -- not all here yet
			end
			worn[model] = w
		end
		pose(model, w, now, dt, here)
	end
	if #moved > 0 then
		Workspace:BulkMoveTo(moved, places, Enum.BulkMoveMode.FireCFrameChanged)
	end
end

function FoeBodies.start()
	RunService.RenderStepped:Connect(FoeBodies.step)
end

return FoeBodies
