--!strict
-- A climber who steps into a pit comes back up where they last stood, half
-- a heart poorer. It never takes the last one.

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Config = require(Shared.Config)

local Party = require(script.Parent.Party)
local WorldBuilder = require(script.Parent.WorldBuilder)

local Footing = {}

local DEEP = 5 -- studs below the floor
local GRACE = 1.2

function Footing.step(run: any)
	if run.raid then
		return -- its last hall has falling floors of its own (Run/Raid)
	end
	for _, climber in run.climbersList do
		local root = Party.root(climber)
		if not root or climber.spectating then
			continue
		end
		local at = root.Position
		if at.Y > run.world.origin.Y - DEEP then
			local room = run.world.rooms[WorldBuilder.roomAt(run.world, at) or ""]
			if
				room
				and at.Y - WorldBuilder.groundAt(run.world, at) < 4.5
				and WorldBuilder.inside(run.world, room, at, 1)
				and not WorldBuilder.blocked(run.world, room, at, 1)
			then
				climber.footingAt = at
			end
			continue
		end
		local back = climber.footingAt or run.world.startPosition
		if not WorldBuilder.roomAt(run.world, back) then
			back = run.world.startPosition
		end
		local character = climber.player.Character
		if character then
			root.AssemblyLinearVelocity = Vector3.zero
			character:PivotTo(CFrame.new(back.X, WorldBuilder.groundAt(run.world, back) + 3.5, back.Z))
		end
		run.Spells.fx(run, { t = "ring", p = back, r = Config.STUDS_PER_METRE, c = Color3.fromHex("8a8478") })
		if not climber.downed and (climber.hp > 1 or climber.wards > 0) then
			run.actor = nil
			run.Director.hurtClimber(run, climber, 1, "a long drop")
		end
		climber.graceUntil = math.max(climber.graceUntil or 0, os.clock() + GRACE)
	end
end

function Footing.clearFloor(run: any)
	for _, climber in run.climbersList do
		climber.footingAt = nil
	end
end

return Footing
