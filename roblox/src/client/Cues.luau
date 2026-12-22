--!strict
-- Sounds for things that happen to the climb rather than to a foe: doors
-- shutting and opening, a warden standing up, a new floor, a light going
-- out or coming back, and a new level. All of it is read from attributes
-- the HUD shows anyway.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Players = game:GetService("Players")

local Sounds = require(script.Parent.Sounds)

local Cues = {}

local player = Players.LocalPlayer

function Cues.start()
	local runState = ReplicatedStorage:WaitForChild("RunState")
	local function inRun(): boolean
		return player:GetAttribute("InRun") == true
	end
	-- Calls `fn` with the old and new value each time an attribute changes.
	local function on(thing: Instance, name: string, fn: (any, any) -> ())
		local was = thing:GetAttribute(name)
		thing:GetAttributeChangedSignal(name):Connect(function()
			local old = was
			was = thing:GetAttribute(name)
			fn(old, was)
		end)
	end
	-- A room's doors: shut while foes remain.
	on(runState, "Remaining", function(old, new)
		if not inRun() then
			return
		elseif old == nil and new ~= nil then
			Sounds.play("door_slam")
			Sounds.play("door_lock", 1, 0.85)
		elseif new == nil and runState:GetAttribute("Phase") ~= "results" then
			Sounds.play("gate")
		end
	end)
	on(runState, "BossName", function(old, new)
		if inRun() and old == nil and new ~= nil then
			Sounds.play("boss")
		end
	end)
	on(runState, "FloorNumber", function(_, new)
		if inRun() and type(new) == "number" and new > 1 then
			Sounds.play("stair")
		end
	end)
	on(player, "Downed", function(old, new)
		if not inRun() then
			return
		elseif new == true then
			Sounds.play("down")
		elseif old == true then
			Sounds.play("relight")
		end
	end)
	on(player, "Level", function(old, new)
		-- (The first level to arrive is the saved one.)
		if type(old) == "number" and type(new) == "number" and new > old and not inRun() then
			Sounds.play("levelup")
		end
	end)
end

return Cues
