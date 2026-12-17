--!strict
-- Floor themes and room templates, converted from content/floors.json and
-- content/rooms.json in the Godot game. Milestone 1 builds the Waking
-- Cellar; the other floors get added here as they are ported.

export type RosterEntry = { kind: string, weight: number, cap: number }
export type Look = {
	floor: { Color3 },
	wall: Color3,
	cap: Color3,
	base: Color3,
	motes: Color3,
	lamp: Color3,
	ambient: Color3, -- Lighting.Ambient while the floor is played
	fog: Color3, -- Atmosphere colour
	floorMaterial: Enum.Material,
	wallMaterial: Enum.Material,
	ceiling: Color3,
	ceilingMaterial: Enum.Material,
	beam: Color3, -- ceiling joists
}
export type Floor = {
	id: string,
	name: string,
	epigraph: string,
	arrival: { string },
	boss: { kind: string, name: string, intro: { string } },
	roster: { RosterEntry },
	look: Look,
}
export type RoomTemplate = {
	id: string,
	name: string,
	cells: { { number } },
	rotations: { number },
	roles: { [string]: boolean },
	weight: number,
}
export type Twist = { id: string, name: string, line: string, weight: number }

local function hex(value: string): Color3
	return Color3.fromHex(value)
end

local Floors = {}

Floors.list = {
	{
		id = "cellar",
		name = "The Waking Cellar",
		epigraph = "Where the keepers stored their little lights. One of them wakes.",
		arrival = { "You wake in the cellar", "Clear rooms, find relics, climb to the light." },
		boss = {
			kind = "warden",
			name = "THE HEARTH WARDEN",
			intro = { "The Hearth Warden listens", "It hunts by sound. Only in its lantern's light can it be hurt." },
		},
		roster = {
			{ kind = "mote", weight = 3.0, cap = 9 },
			{ kind = "spitter", weight = 2.0, cap = 9 },
			{ kind = "charger", weight = 2.0, cap = 9 },
			{ kind = "snuffer", weight = 1.4, cap = 2 },
			{ kind = "drip", weight = 1.4, cap = 3 },
			{ kind = "shackled", weight = 0.7, cap = 1 },
		},
		-- Cool stone in shadow, warm pools under the lanterns, a plank
		-- ceiling on heavy joists (content/floors.json: ceiling "wood").
		-- Colours are a little lighter than Godot's because Roblox
		-- materials darken the colour they are given.
		look = {
			floor = { hex("57514a"), hex("524d47"), hex("5b544b"), hex("4e4a44"), hex("5e554b") },
			wall = hex("5c6166"),
			cap = hex("7a7466"),
			base = hex("2f3539"),
			motes = hex("efbc78"),
			lamp = hex("ffc68a"),
			ambient = hex("4e5462"),
			fog = hex("1b222b"),
			floorMaterial = Enum.Material.Slate,
			wallMaterial = Enum.Material.Cobblestone,
			ceiling = hex("3a2e24"),
			ceilingMaterial = Enum.Material.WoodPlanks,
			beam = hex("4f3f2e"),
		},
	},
} :: { Floor }

Floors.byId = {} :: { [string]: Floor }
for _, floor in Floors.list do
	Floors.byId[floor.id] = floor
end

-- The order a run climbs. Milestone 1: one floor.
function Floors.forNumber(_number: number): Floor
	return Floors.byId.cellar
end

local function roles(list: { string }): { [string]: boolean }
	local set = {}
	for _, role in list do
		set[role] = true
	end
	return set
end

Floors.rooms = {
	{
		id = "hearth_1x1",
		name = "Hearth room",
		cells = { { 0, 0 } },
		rotations = { 0 },
		roles = roles({ "start", "combat", "treasure", "shop", "rest", "boss" }),
		weight = 10,
	},
	{
		id = "hall_2x1",
		name = "Long hall",
		cells = { { 0, 0 }, { 1, 0 } },
		rotations = { 0 },
		roles = roles({ "combat", "boss", "treasure", "shop", "rest" }),
		weight = 2.2,
	},
	{
		id = "hall_1x2",
		name = "Deep hall",
		cells = { { 0, 0 }, { 0, 1 } },
		rotations = { 0 },
		roles = roles({ "combat", "boss", "treasure", "shop", "rest" }),
		weight = 2.2,
	},
	{
		id = "great_2x2",
		name = "Great hall",
		cells = { { 0, 0 }, { 1, 0 }, { 0, 1 }, { 1, 1 } },
		rotations = { 0 },
		roles = roles({ "combat", "boss" }),
		weight = 1.1,
	},
	{
		id = "bend_l3",
		name = "Crooked passage",
		cells = { { 0, 0 }, { 1, 0 }, { 0, 1 } },
		rotations = { 0, 1, 2, 3 },
		roles = roles({ "combat", "treasure", "rest" }),
		weight = 2.0,
	},
} :: { RoomTemplate }

Floors.roomById = {} :: { [string]: RoomTemplate }
for _, room in Floors.rooms do
	Floors.roomById[room.id] = room
end

-- Twists that can turn up on the first floor (content/floors.json "twists").
Floors.twists = {
	{ id = "dim", name = "Guttering", line = "Half the lanterns here have given up.", weight = 1.0 },
	{ id = "gilded", name = "Gilded", line = "Something here still pays in gold.", weight = 0.8 },
} :: { Twist }
Floors.FIRST_FLOOR_TWIST_CHANCE = 0.35

return Floors
