--!strict
-- How strongly the floor holds on to you. The server says so (the player's
-- attribute `Weight`, set by Run/Stages under the Observatory's dome); this
-- client moves its own character, so it is the one to act on it. Only this
-- screen's gravity changes: nobody else's does.

local Players = game:GetService("Players")

local Weight = {}

local player = Players.LocalPlayer
local FALL = 150 -- the game's usual gravity (default.project.json)
Weight.LIGHT_JUMP = 10.5 -- studs: a head still clears the glass, 18 up

-- How the character jumped before, to give back.
local before: { humanoid: Humanoid, power: boolean, height: number }? = nil

local function apply()
	local weight = player:GetAttribute("Weight") :: number?
	workspace.Gravity = FALL * (weight or 1)
	local humanoid = player.Character and player.Character:FindFirstChildOfClass("Humanoid")
	local was = before
	if weight and humanoid and (not was or was.humanoid ~= humanoid) then
		before = { humanoid = humanoid, power = humanoid.UseJumpPower, height = humanoid.JumpHeight }
		humanoid.UseJumpPower = false
		humanoid.JumpHeight = Weight.LIGHT_JUMP
	elseif not weight and was then
		was.humanoid.UseJumpPower = was.power
		was.humanoid.JumpHeight = was.height
		before = nil
	end
end

function Weight.start()
	player:GetAttributeChangedSignal("Weight"):Connect(apply)
	player.CharacterAdded:Connect(function(character)
		character:WaitForChild("Humanoid", 10)
		apply()
	end)
	apply()
end

return Weight
