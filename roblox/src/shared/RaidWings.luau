--!strict
-- The Hollow Crown's three floors, laid out by hand (Shared/Raids has the
-- rules, Floors.raids the names and looks).
--
-- Every wing runs start, two fights, a lesson, a fight and the boss. The
-- lesson is a room of small foes with the boss's own trick, so nobody meets
-- it for the first time in the boss's hall. From the second wing on, the
-- start room opens on a fire, a merchant and one of Death's bargain rooms.

local FloorGen = require(script.Parent.FloorGen)
local Floors = require(script.Parent.Floors)

local RaidWings = {}

type Wing = { rooms: { FloorGen.RoomSpec }, doors: { { number } } }

local E, W, S, N = { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 }

local function door(x: number, z: number, dir: { number }): { number }
	return { x, z, dir[1], dir[2] }
end

-- The same place in each quarter of a room.
local function quarters(x: number, z: number): { { x: number, z: number } }
	return { { x = -x, z = -z }, { x = x, z = -z }, { x = -x, z = z }, { x = x, z = z } }
end

local function lanterns(at: { { x: number, z: number } }, lit: boolean)
	local out = {}
	for _, p in at do
		table.insert(out, { x = p.x, z = p.z, lit = lit })
	end
	return out
end

local WINGS: { Wing } = {
	-- The Divided Gate: a road east, back under itself, and the gate.
	{
		rooms = {
			{ cells = { { 0, 0 } }, type = "start" },
			{ cells = { { 1, 0 }, { 2, 0 } }, type = "combat" },
			{ cells = { { 3, 0 }, { 4, 0 }, { 3, 1 } }, type = "combat", more = { awardsRelic = true } },
			{
				cells = { { 3, 2 }, { 3, 3 } },
				type = "combat",
				more = {
					foes = { { kind = "dawnling", count = 2, each = 1 } },
					hint = {
						"Two bodies, one life",
						"These pairs are bound together. Strike one far below the other and it can't be hurt: bring both down at once.",
					},
				},
			},
			{ cells = { { 1, 2 }, { 2, 2 } }, type = "combat" },
			{
				cells = { { -1, 2 }, { 0, 2 }, { -1, 3 }, { 0, 3 } },
				type = "boss",
				more = {
					divided = true,
					lanterns = lanterns(quarters(42, 42), true),
					pillars = quarters(24, 25),
				},
			},
		},
		doors = {
			door(0, 0, E),
			door(2, 0, E),
			door(3, 1, S),
			door(3, 2, W),
			door(1, 2, W),
		},
	},
	-- The Unlit Nave: up the dark side aisles to the choir.
	{
		rooms = {
			{ cells = { { 0, 0 } }, type = "start" },
			{ cells = { { -1, 0 } }, type = "rest" },
			{ cells = { { 0, 1 } }, type = "shop" },
			{ cells = { { 0, -1 } }, type = "dark" },
			{ cells = { { 1, 0 }, { 1, 1 } }, type = "combat" },
			{ cells = { { 2, 1 }, { 3, 1 } }, type = "combat", more = { awardsRelic = true } },
			{
				cells = { { 4, 0 }, { 4, 1 } },
				type = "combat",
				more = {
					foes = { { kind = "chorister", count = 3, each = 1 } },
					hint = {
						"They sing in the dark",
						"Nothing hurts them there. Cast at both lanterns together, one climber each, and strike while they burn.",
					},
					verse = 2,
					lanterns = lanterns({ { x = -14, z = -26 }, { x = 14, z = 26 } }, false),
					pillars = { { x = 0, z = -8 }, { x = 0, z = 8 } },
				},
			},
			{ cells = { { 4, -1 }, { 5, -1 } }, type = "combat" },
			{
				cells = { { 4, -3 }, { 5, -3 }, { 4, -2 }, { 5, -2 } },
				type = "boss",
				more = {
					verse = 4,
					lanterns = lanterns(quarters(27, 27), false),
					pillars = { { x = -24, z = 0 }, { x = 24, z = 0 } },
				},
			},
		},
		doors = {
			door(0, 0, W),
			door(0, 0, S),
			door(0, 0, N),
			door(0, 0, E),
			door(1, 1, E),
			door(3, 1, E),
			door(4, 0, N),
			door(5, -1, N),
		},
	},
	-- The Empty Throne: the court, and the hall with nobody in it.
	{
		rooms = {
			{ cells = { { 0, 0 } }, type = "start" },
			{ cells = { { 0, 1 } }, type = "rest" },
			{ cells = { { 0, -1 } }, type = "shop" },
			{ cells = { { -1, 0 } }, type = "dark" },
			{ cells = { { 1, -1 }, { 2, -1 }, { 1, 0 }, { 2, 0 } }, type = "combat", more = { awardsRelic = true } },
			{ cells = { { 3, 0 }, { 3, 1 } }, type = "combat" },
			{
				cells = { { 1, 1 }, { 2, 1 } },
				type = "combat",
				more = {
					foes = { { kind = "courtier", count = 3, each = 1 } },
					hint = {
						"The empty court",
						"Their wards break when two climbers' elements react. Strike one that a friend has just struck.",
					},
				},
			},
			{ cells = { { 1, 2 }, { 2, 2 }, { 1, 3 } }, type = "combat" },
			{
				cells = { { -1, 3 }, { 0, 3 }, { -1, 4 }, { 0, 4 } },
				type = "boss",
				more = {
					tiles = 8,
					lanterns = lanterns(quarters(16, 16), true),
					pillars = {},
				},
			},
		},
		doors = {
			door(0, 0, S),
			door(0, 0, N),
			door(0, 0, W),
			door(0, 0, E),
			door(2, 0, E),
			door(3, 1, W),
			door(1, 1, S),
			door(1, 3, W),
		},
	},
}

function RaidWings.plan(wing: number, seed: number): FloorGen.FloorPlan
	local spec = WINGS[wing]
	return FloorGen.compose(seed, wing, Floors.raids[wing].id, spec.rooms, spec.doors)
end

return RaidWings
