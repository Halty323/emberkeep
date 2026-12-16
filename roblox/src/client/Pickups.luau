--!nonstrict
-- Your own loot: coins and hearts only you can see and collect. The server
-- tells this client where its drops are, and when it has picked them up.
-- Also hides reliquaries and stands you have already used.

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Net = require(Shared.Net)

local SpellFx = require(script.Parent.SpellFx)

local Pickups = {}

local player = Players.LocalPlayer
local folder = Instance.new("Folder")
folder.Name = "Pickups"
folder.Parent = Workspace

local items = {}

local function make(kind: string, at: Vector3)
	local p = Instance.new("Part")
	p.Anchored = true
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.CastShadow = false
	p.Material = Enum.Material.Neon
	if kind == "coin" then
		p.Shape = Enum.PartType.Cylinder
		p.Size = Vector3.new(0.3, 1.6, 1.6)
		p.Color = Color3.fromHex("ffd27a")
	else
		p.Shape = Enum.PartType.Ball
		p.Size = Vector3.one * 1.5
		p.Color = Color3.fromHex("e8524a")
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

function Pickups.start()
	Net.event("Pickups").OnClientEvent:Connect(function(message)
		if message.op == "add" then
			items[message.id] = { part = make(message.kind, message.p), at = message.p, kind = message.kind, born = os.clock() }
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
			local base = CFrame.new(item.at + Vector3.new(0, bob, 0)) * spin
			item.part.CFrame = if item.kind == "coin" then base * CFrame.Angles(0, math.rad(90), 0) else base
		end
		if player:GetAttribute("InRun") ~= true and next(items) then
			for id, item in items do
				item.part:Destroy()
				items[id] = nil
			end
		end
	end)
	-- Personal prompts: hide the ones you have used.
	task.spawn(function()
		local tag = `,{player.UserId},`
		while true do
			task.wait(0.5)
			local run = Workspace:FindFirstChild("Run")
			local interact = run and run:FindFirstChild("Interact")
			if interact then
				for _, d in interact:GetDescendants() do
					if d:IsA("ProximityPrompt") then
						local taken = d:GetAttribute("Taken")
						d.Enabled = not (type(taken) == "string" and string.find(taken, tag, 1, true) ~= nil)
					end
				end
			end
		end
	end)
end

return Pickups
