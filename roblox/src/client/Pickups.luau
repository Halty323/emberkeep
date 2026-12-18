--!nonstrict
-- Your own loot: coins, hearts, wards, keys, bombs and batteries only you
-- can see and collect. The server
-- tells this client where its drops are, and when it has picked them up.
-- Also hides reliquaries and stands you have already used.

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Items = require(Shared.Items)
local Net = require(Shared.Net)

local SpellFx = require(script.Parent.SpellFx)

local Pickups = {}

local player = Players.LocalPlayer
local folder = Instance.new("Folder")
folder.Name = "Pickups"
folder.Parent = Workspace

local items = {}

-- Each visual from the pickup catalog, as plain parts.
local function make(def: string, at: Vector3)
	local info = Items.pickups[def] or Items.pickups.copper_coin
	local scale = info.scale
	local p = Instance.new("Part")
	p.Anchored = true
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.CastShadow = false
	p.Material = Enum.Material.Neon
	p.Color = info.color
	if info.visual == "coin" then
		p.Shape = Enum.PartType.Cylinder
		p.Size = Vector3.new(0.3, 1.6, 1.6) * scale
	elseif info.visual == "heart" then
		p.Shape = Enum.PartType.Ball
		p.Size = Vector3.one * 1.5 * scale
	elseif info.visual == "ward" then
		p.Size = Vector3.one * 1.3 * scale
		p.Material = Enum.Material.Glass
		p.Transparency = 0.2
	elseif info.visual == "key" then
		p.Size = Vector3.new(0.4, 0.4, 1.8) * scale
		p.Material = Enum.Material.Metal
		local bow = Instance.new("Part")
		bow.Anchored = true
		bow.CanCollide = false
		bow.CanQuery = false
		bow.CanTouch = false
		bow.Shape = Enum.PartType.Cylinder
		bow.Size = Vector3.new(0.3, 1, 1) * scale
		bow.Color = info.color
		bow.Material = Enum.Material.Metal
		bow.Name = "Bow"
		bow.Parent = p
	elseif info.visual == "bomb" then
		p.Shape = Enum.PartType.Ball
		p.Size = Vector3.one * 1.6 * scale
		p.Material = Enum.Material.Metal
		local spark = Instance.new("Sparkles")
		spark.SparkleColor = Color3.fromHex("ffd38a")
		spark.Parent = p
	else -- battery
		p.Shape = Enum.PartType.Cylinder
		p.Size = Vector3.new(1.4, 0.8, 0.8) * scale
	end
	p.CFrame = CFrame.new(at)
	local light = Instance.new("PointLight")
	light.Color = p.Color
	light.Range = 5
	light.Brightness = 0.8
	light.Parent = p
	p.Parent = folder
	return p
end

local function pose(item, base: CFrame)
	local visual = item.visual
	if visual == "coin" then
		item.part.CFrame = base * CFrame.Angles(0, math.rad(90), 0)
	elseif visual == "ward" then
		item.part.CFrame = base * CFrame.Angles(math.rad(45), 0, math.rad(45))
	elseif visual == "battery" then
		item.part.CFrame = base * CFrame.Angles(0, 0, math.rad(90))
	elseif visual == "key" then
		item.part.CFrame = base
		local bow = item.part:FindFirstChild("Bow") :: BasePart?
		if bow then
			bow.CFrame = base * CFrame.new(0, 0, -0.9 * item.scale) * CFrame.Angles(0, math.rad(90), 0)
		end
	else
		item.part.CFrame = base
	end
end

function Pickups.start()
	Net.event("Pickups").OnClientEvent:Connect(function(message)
		if message.op == "add" then
			local info = Items.pickups[message.d] or Items.pickups.copper_coin
			items[message.id] = {
				part = make(message.d, message.p),
				at = message.p,
				visual = info.visual,
				scale = info.scale,
				born = os.clock(),
			}
		elseif message.op == "take" then
			local item = items[message.id]
			if item then
				if not message.silent then
					SpellFx.burst(item.at, item.part.Color, 5, 0.4)
				end
				item.part:Destroy()
				items[message.id] = nil
			end
		end
	end)
	RunService.RenderStepped:Connect(function()
		local t = os.clock()
		for id, item in items do
			local age = t - item.born
			local bob = math.sin(t * 3 + id) * 0.3 + math.min(age * 6, 1)
			local spin = CFrame.Angles(0, t * 2 + id, 0)
			pose(item, CFrame.new(item.at + Vector3.new(0, bob, 0)) * spin)
		end
		if player:GetAttribute("InRun") ~= true and next(items) then
			for id, item in items do
				item.part:Destroy()
				items[id] = nil
			end
		end
	end)
	-- Personal prompts: hide the ones you have used, and other climbers'
	-- held items (each of you finds your own).
	task.spawn(function()
		local tag = `,{player.UserId},`
		while true do
			task.wait(0.3)
			local run = Workspace:FindFirstChild("Run")
			local interact = run and run:FindFirstChild("Interact")
			if interact then
				for _, d in interact:GetDescendants() do
					local owner = d:GetAttribute("Owner")
					local foreign = owner ~= nil and owner ~= player.UserId
					if d:IsA("ProximityPrompt") then
						local taken = d:GetAttribute("Taken")
						d.Enabled = not foreign and not (type(taken) == "string" and string.find(taken, tag, 1, true) ~= nil)
					elseif d:IsA("BasePart") and owner ~= nil then
						d.LocalTransparencyModifier = if foreign then 1 else 0
						local light = d:FindFirstChildOfClass("PointLight")
						if light then
							light.Enabled = not foreign
						end
					end
				end
			end
		end
	end)
end

return Pickups
