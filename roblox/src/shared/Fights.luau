--!strict
-- The kinds of fight a room can hold besides the usual one, and which
-- rooms of a floor hold them. About half the fights have a twist.
--
-- Pure data; the server's Run/Fights plays them.

local FloorGen = require(script.Parent.FloorGen)
local Rng = require(script.Parent.Rng)

local Fights = {}

export type Fight = {
	id: string,
	name: string,
	line: string,
	prize: string, -- what winning it gives, for the banner after
	weight: number,
	cells: number?, -- the smallest room it fits
	color: Color3,
}

local function hex(v: string): Color3
	return Color3.fromHex(v)
end

Fights.list = {
	{
		id = "waves",
		name = "Three waves",
		line = "They come from a different side each time.",
		prize = "Coins for everyone.",
		weight = 1.2,
		color = hex("f2a67a"),
	},
	{
		id = "lantern",
		name = "Hold the lantern",
		line = "Keep the marked lantern burning. They want it out.",
		prize = "The lantern leaves a heart.",
		weight = 1,
		color = hex("ffd27a"),
	},
	{
		id = "hunt",
		name = "The hunt",
		line = "One of them carries something and runs. Catch it.",
		prize = "It dropped what it carried.",
		weight = 1.1,
		color = hex("ffe08a"),
	},
	{
		id = "blackout",
		name = "Blackout",
		line = "Relight the lanterns to see what hunts you.",
		prize = "Sparks and coins for the light you brought back.",
		weight = 1,
		cells = 2,
		color = hex("9fb4e8"),
	},
} :: { Fight }

-- The bell is no kind of its own: it hangs in a room with a usual fight,
-- and ringing it brings that fight back, harder.
Fights.bell = {
	id = "bell",
	name = "The cursed bell",
	line = "They hear it, and they come back worse.",
	prize = "The bell gives up a relic.",
	weight = 0,
	color = hex("c9a4ff"),
} :: Fight

Fights.byId = { bell = Fights.bell } :: { [string]: Fight }
for _, fight in Fights.list do
	Fights.byId[fight.id] = fight
end

Fights.CHANCE = 0.52
Fights.BELL = 0.5

-- Decides a floor's fights. `keep` are rooms that already hold something
-- of their own (a champion, a grudge). `gentle` leaves the first floor of a
-- newcomer's climb to the usual kind.
function Fights.assign(plan: FloorGen.FloorPlan, keep: { [string]: any }, gentle: boolean?)
	local rng = Rng.derive("fights", plan.seed, plan.number)
	if gentle and plan.number == 1 then
		return
	end
	local taken: { [string]: boolean } = {}
	local usual: { FloorGen.Room } = {}
	for _, id in plan.order do
		local room = plan.rooms[id]
		if room.type ~= "combat" or room.foes then
			continue
		end
		local want = rng:chance(Fights.CHANCE)
		local fight = rng:weighted(Fights.list, function(f: Fight)
			return if taken[f.id] or #room.cells < (f.cells or 1) then 0 else f.weight
		end) :: Fight?
		if want and fight and not keep[id] then
			room.fight = fight.id
			taken[fight.id] = true
		elseif not keep[id] and not room.awardsRelic then
			table.insert(usual, room)
		end
	end
	if #usual > 0 and rng:chance(Fights.BELL) then
		rng:pick(usual).bell = true
	end
end

return Fights
