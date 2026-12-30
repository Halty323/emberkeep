--!strict
-- Floor themes, climbs and twists, converted from content/floors.json, and
-- the room templates from content/rooms.json in the Godot game.
--
-- A climb is five floors: the first is the Waking Cellar or the Drowned
-- Cistern, the last is always the Last Hearth, and the three between are
-- three of the five middle themes in the seed's own order.

local Rng = require(script.Parent.Rng)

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
	candles: number, -- how many candles dress the room (1 = usual)
}
export type Floor = {
	id: string,
	of: string?, -- the floor it is another version of
	name: string,
	band: string,
	epigraph: string,
	arrival: { string },
	lore: string,
	boss: { kind: string, name: string, intro: { string }, defeated: string? },
	roster: { RosterEntry },
	open: string?, -- what opens it, for a floor that is no other's version (Shared/Deeds)
	hazard: string, -- "", water, wax, frost, vents, pendulums, jars, tide, cinders, blind, ink, panes, stopped, dying, scenery, stars
	excludeTwists: { string },
	deadLanterns: number, -- share of lanterns that start dead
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
export type Twist = { id: string, name: string, line: string, minDepth: number, weight: number }

local function hex(value: string): Color3
	return Color3.fromHex(value)
end

-- Roblox materials darken the colour they are given, so the Godot colours
-- are lifted a little toward white.
local function lift(value: string, amount: number): Color3
	return Color3.fromHex(value):Lerp(Color3.new(1, 1, 1), amount)
end

local function floorColors(list: { string }): { Color3 }
	local out = {}
	for _, v in list do
		table.insert(out, lift(v, 0.07))
	end
	return out
end

local function roster(list: { { any } }): { RosterEntry }
	local out = {}
	for _, e in list do
		table.insert(out, { kind = e[1] :: string, weight = e[2] :: number, cap = e[3] :: number })
	end
	return out
end

local Floors = {}

Floors.list = {
	{
		id = "cellar",
		name = "The Waking Cellar",
		band = "first",
		epigraph = "Where the keepers stored their little lights. One of them wakes.",
		arrival = { "You wake in the cellar", "Clear rooms, find relics, climb to the light." },
		lore = "The keepers of Emberkeep gathered every stray spark they could find and shut them in jars beneath the tower, to burn a little at a time. The jailer still walks the cellar with the only lantern allowed to shine there.",
		boss = {
			kind = "warden",
			name = "THE HEARTH WARDEN",
			intro = { "The Hearth Warden listens", "It hunts by sound. Only in its lantern's light can it be hurt." },
		},
		roster = roster({
			{ "mote", 3.0, 9 },
			{ "spitter", 2.0, 9 },
			{ "charger", 2.0, 9 },
			{ "snuffer", 1.4, 2 },
			{ "drip", 1.4, 3 },
			{ "shackled", 0.7, 1 },
		}),
		hazard = "",
		excludeTwists = {},
		deadLanterns = 0.55,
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
			candles = 1.0,
		},
	},
	{
		id = "cistern",
		name = "The Drowned Cistern",
		band = "first",
		epigraph = "The keep drank from here once. Now the water drinks the light.",
		arrival = { "You wake above black water", "Keep out of the deep pools. Climb to the light." },
		lore = "Beside the cellar lies the cistern that fed the tower. When the keepers flooded it to drown the sparks that escaped their jars, something long and patient moved in below the surface, and it has been opening the sluices ever since.",
		boss = {
			kind = "sluice",
			name = "THE SLUICE MOTHER",
			intro = { "The Sluice Mother stirs", "She hides in the flood. When the water drains, she is stranded." },
		},
		roster = roster({
			{ "mote", 2.4, 9 },
			{ "spitter", 1.6, 9 },
			{ "charger", 1.4, 9 },
			{ "drip", 1.6, 3 },
			{ "lurker", 1.7, 3 },
			{ "bailer", 1.2, 2 },
			{ "snuffer", 0.6, 1 },
		}),
		hazard = "water",
		excludeTwists = { "flooded" },
		deadLanterns = 0.45,
		look = {
			floor = floorColors({ "36424a", "323d45", "3a474f", "2f3940", "3d4a52" }),
			wall = lift("2c3a42", 0.17),
			cap = lift("4f6a70", 0.1),
			base = lift("1a2a30", 0.08),
			motes = hex("9fd8e0"),
			lamp = hex("ffc48a"),
			ambient = hex("3f5864"),
			fog = hex("0f2230"),
			floorMaterial = Enum.Material.Slate,
			wallMaterial = Enum.Material.Cobblestone,
			ceiling = lift("2c3a42", 0.1),
			ceilingMaterial = Enum.Material.Slate,
			beam = lift("1a2a30", 0.15),
			candles = 0.6,
		},
	},
	{
		id = "halls",
		name = "The Mosslit Halls",
		band = "middle",
		epigraph = "The moss remembers every light that passed. It grew to keep them.",
		arrival = { "The Mosslit Halls", "Every spore here is listening." },
		lore = "The tower's great halls were left to the moss when the keepers moved upward. It feeds on stray light, and its gardener tends it with roots that run under every floor.",
		boss = {
			kind = "mosskeeper",
			name = "THE MOSSKEEPER",
			intro = { "The Mosskeeper takes root", "Missed spells feed its moss; fire burns it through its roots." },
		},
		roster = roster({
			{ "mote", 1.4, 9 },
			{ "spitter", 1.4, 9 },
			{ "charger", 1.3, 9 },
			{ "splitter", 1.8, 9 },
			{ "brute", 1.2, 3 },
			{ "sporecap", 1.4, 2 },
			{ "rootling", 1.1, 1 },
			{ "lichen", 1.2, 2 },
		}),
		hazard = "",
		excludeTwists = { "overgrown" },
		deadLanterns = 0.35,
		look = {
			floor = floorColors({ "444a3c", "404536", "49503f", "3c4234", "4a4c3d" }),
			wall = lift("37433b", 0.16),
			cap = lift("5d6650", 0.1),
			base = lift("202b26", 0.08),
			motes = hex("b9e3a0"),
			lamp = hex("ffd08a"),
			ambient = hex("4c5a4c"),
			fog = hex("17241c"),
			floorMaterial = Enum.Material.Slate,
			wallMaterial = Enum.Material.Cobblestone,
			ceiling = lift("37433b", 0.08),
			ceilingMaterial = Enum.Material.Slate,
			beam = lift("202b26", 0.15),
			candles = 0.8,
		},
	},
	{
		id = "crypt",
		name = "The Candle Crypt",
		band = "middle",
		epigraph = "Every candle here was someone's last light.",
		arrival = { "The Candle Crypt", "The mourners only show themselves in light." },
		lore = "The keepers who died in the tower were laid out with a candle each, and the candles never went out. The wax has been pouring for a hundred years, and the woman who dips new ones has started making them in other shapes.",
		boss = {
			kind = "chandler",
			name = "THE CHANDLER",
			intro = { "The Chandler dips her wick", "Her wax becomes fire. Stay on bare stone, or burn it first." },
		},
		roster = roster({
			{ "mote", 1.4, 9 },
			{ "spitter", 1.2, 9 },
			{ "splitter", 1.4, 9 },
			{ "brute", 1.0, 3 },
			{ "mourner", 1.6, 3 },
			{ "tallow", 1.2, 2 },
			{ "snuffer", 1.0, 2 },
			{ "lampwright", 0.6, 1 },
		}),
		hazard = "wax",
		excludeTwists = {},
		deadLanterns = 0.35,
		look = {
			floor = floorColors({ "4a4245", "453e41", "4f474a", "413a3d", "52494b" }),
			wall = lift("3a3238", 0.16),
			cap = lift("6e6158", 0.1),
			base = lift("241c22", 0.08),
			motes = hex("f2d6a0"),
			lamp = hex("ffb060"),
			ambient = hex("54485a"),
			fog = hex("1f1626"),
			floorMaterial = Enum.Material.Marble,
			wallMaterial = Enum.Material.Granite,
			ceiling = lift("3a3238", 0.08),
			ceilingMaterial = Enum.Material.Granite,
			beam = lift("241c22", 0.15),
			candles = 2.2,
		},
	},
	{
		id = "archive",
		name = "The Frostbound Archive",
		band = "middle",
		epigraph = "The keepers wrote down every flame they ever put out.",
		arrival = { "The Frostbound Archive", "The floors are ice. Fire undoes the frost." },
		lore = "Every spark the keepers extinguished was recorded here, on pages kept cold so the ink could not burn. The archivist still files them, and the pages have learned to fly.",
		boss = {
			kind = "archivist",
			name = "THE HOARFROST ARCHIVIST",
			intro = { "The Hoarfrost Archivist looks up", "Her frost turns your spells aside. Burning melts it." },
		},
		roster = roster({
			{ "mote", 1.2, 9 },
			{ "spitter", 1.4, 9 },
			{ "charger", 1.0, 9 },
			{ "brute", 1.0, 3 },
			{ "pages", 1.5, 2 },
			{ "scrivener", 1.3, 2 },
			{ "prism", 0.8, 2 },
		}),
		hazard = "frost",
		excludeTwists = {},
		deadLanterns = 0.3,
		look = {
			floor = floorColors({ "5a6168", "555c63", "5f666d", "50575e", "626a71" }),
			wall = lift("46505a", 0.14),
			cap = lift("8d98a0", 0.08),
			base = lift("2c3640", 0.08),
			motes = hex("e8f4ff"),
			lamp = hex("ffd9a8"),
			ambient = hex("5e6878"),
			fog = hex("223042"),
			floorMaterial = Enum.Material.Marble,
			wallMaterial = Enum.Material.WoodPlanks,
			ceiling = hex("3e4650"),
			ceilingMaterial = Enum.Material.WoodPlanks,
			beam = hex("2f3740"),
			candles = 0.5,
		},
	},
	{
		id = "kiln",
		name = "The Ashen Kiln",
		band = "middle",
		epigraph = "Where the lanterns were fired, and the flawed ones thrown back in.",
		arrival = { "The Ashen Kiln", "Watch the vents. Everything here wants to burn." },
		lore = "Halfway up the tower the keepers built the kiln that made their lanterns. It was never allowed to cool. The furnace at its heart has been fed so many sparks that it has started to want more.",
		boss = {
			kind = "kilnmother",
			name = "THE KILNMOTHER",
			intro = { "The Kilnmother opens her door", "Strike her heart while the door stands open." },
		},
		roster = roster({
			{ "mote", 1.0, 9 },
			{ "charger", 1.4, 9 },
			{ "splitter", 1.0, 9 },
			{ "brute", 1.2, 3 },
			{ "clinker", 1.5, 3 },
			{ "bellows", 1.2, 2 },
			{ "cinderling", 1.4, 4 },
		}),
		hazard = "vents",
		excludeTwists = {},
		deadLanterns = 0.3,
		look = {
			floor = floorColors({ "3a3532", "36312e", "3e3835", "322d2a", "413a36" }),
			wall = lift("2f2a28", 0.16),
			cap = lift("5e4a3c", 0.1),
			base = lift("1c1715", 0.08),
			motes = hex("ff9a5a"),
			lamp = hex("ff8a4a"),
			ambient = hex("644238"),
			fog = hex("2e160e"),
			floorMaterial = Enum.Material.Basalt,
			wallMaterial = Enum.Material.Brick,
			ceiling = lift("2f2a28", 0.08),
			ceilingMaterial = Enum.Material.Basalt,
			beam = lift("1c1715", 0.12),
			candles = 0.4,
		},
	},
	{
		id = "belfry",
		name = "The Clockwork Belfry",
		band = "middle",
		epigraph = "The bell rang the hours a light was allowed to burn.",
		arrival = { "The Clockwork Belfry", "Everything moves on the beat. Learn the swing." },
		lore = "The keepers rationed warmth by the clock. Their bell tolled curfew, and every lantern in the tower went dark on the last stroke. The clock still runs, and its keeper still counts.",
		boss = {
			kind = "hourkeeper",
			name = "THE HOUR KEEPER",
			intro = { "The Hour Keeper starts the clock", "Its hands sweep the floor. Dash through them on the strike." },
		},
		roster = roster({
			{ "mote", 1.0, 9 },
			{ "spitter", 1.2, 9 },
			{ "charger", 1.4, 9 },
			{ "splitter", 1.2, 9 },
			{ "brute", 1.0, 3 },
			{ "cog", 1.6, 4 },
			{ "chime", 1.3, 2 },
			{ "prism", 0.6, 2 },
		}),
		hazard = "pendulums",
		excludeTwists = {},
		deadLanterns = 0.25,
		look = {
			floor = floorColors({ "514a3e", "4c4539", "554d40", "474034", "584f42" }),
			wall = lift("40382e", 0.15),
			cap = lift("8a7550", 0.08),
			base = lift("262016", 0.08),
			motes = hex("e9c46a"),
			lamp = hex("ffc87a"),
			ambient = hex("635a46"),
			fog = hex("2c2618"),
			floorMaterial = Enum.Material.Slate,
			wallMaterial = Enum.Material.WoodPlanks,
			ceiling = hex("3d3122"),
			ceilingMaterial = Enum.Material.WoodPlanks,
			beam = hex("5a4630"),
			candles = 0.7,
		},
	},
	{
		id = "hearth",
		name = "The Last Hearth",
		band = "summit",
		epigraph = "All the warmth the keepers took ended up here.",
		arrival = { "The Last Hearth", "Daylight through the high windows. Every lantern lit." },
		lore = "At the top of the tower burns the hearth the keepers fed with everything they gathered. What tends it now is not a keeper but the light itself, grown vast and afraid of going out.",
		boss = {
			kind = "last_light",
			name = "THE LAST LIGHT",
			intro = { "The Last Light holds your glow", "It casts your own spells. Relight what it drains." },
		},
		roster = roster({
			{ "mote", 0.8, 9 },
			{ "spitter", 1.1, 9 },
			{ "charger", 1.4, 9 },
			{ "splitter", 1.1, 9 },
			{ "brute", 1.3, 3 },
			{ "lampwright", 1.1, 2 },
			{ "prism", 1.1, 2 },
			{ "cinderling", 1.8, 4 },
		}),
		hazard = "",
		excludeTwists = {},
		deadLanterns = 0,
		look = {
			floor = floorColors({ "5a4c3e", "54473a", "5e5043", "4f4337", "615244" }),
			wall = lift("4a4038", 0.15),
			cap = lift("7a6a52", 0.08),
			base = lift("2c241c", 0.08),
			motes = hex("ffd59a"),
			lamp = hex("ffd08a"),
			ambient = hex("6e6250"),
			fog = hex("2a2016"),
			floorMaterial = Enum.Material.Sandstone,
			wallMaterial = Enum.Material.Sandstone,
			ceiling = hex("4a3726"),
			ceilingMaterial = Enum.Material.WoodPlanks,
			beam = hex("614832"),
			candles = 1.2,
		},
	},
} :: { Floor }

-- Second versions of the climb's floors (Shared/Waking wakes them). A
-- version is the same place gone another way: it stands where its floor
-- would, with its own light, hazard, crowd and boss. Masteries and the
-- journal count it as the floor it is a version of.
Floors.versions = {
	{
		id = "stores",
		of = "cellar",
		name = "The Shattered Stores",
		band = "first",
		epigraph = "Every jar has a name on it, and none of the names are the spark's.",
		arrival = { "The Shattered Stores", "Break a shelf of jars, and catch what flies out." },
		lore = "Not every spark was kept to burn. One keeper only liked to have them. He filled a second cellar with jars nobody asked for, and long after the others climbed the stair he is still counting.",
		boss = {
			kind = "collector",
			name = "THE COLLECTOR",
			intro = { "The Collector wants yours too", "He swallows spells into the jar on his back. Fill it until it bursts." },
		},
		roster = roster({
			{ "mote", 2.0, 9 },
			{ "spitter", 1.5, 9 },
			{ "splitter", 1.6, 9 },
			{ "charger", 1.2, 9 },
			{ "snuffer", 1.6, 3 },
			{ "drip", 0.8, 2 },
		}),
		hazard = "jars",
		excludeTwists = {},
		deadLanterns = 0.65,
		look = {
			floor = floorColors({ "4a4650", "45424c", "4f4a55", "413e48", "534d58" }),
			wall = lift("4a4856", 0.12),
			cap = lift("7c6f94", 0.08),
			base = lift("26242e", 0.08),
			motes = hex("c9b0ff"),
			lamp = hex("ffc68a"),
			ambient = hex("545068"),
			fog = hex("1c1a2c"),
			floorMaterial = Enum.Material.Slate,
			wallMaterial = Enum.Material.Brick,
			ceiling = hex("302a34"),
			ceilingMaterial = Enum.Material.WoodPlanks,
			beam = hex("4a3f4c"),
			candles = 0.7,
		},
	},
	{
		id = "tidal",
		of = "cistern",
		name = "The Tidal Cistern",
		band = "first",
		epigraph = "They locked the sea out. It learned the hours of the lock.",
		arrival = { "The Tidal Cistern", "When the water rises, get onto a ledge or a lantern's stone." },
		lore = "The keepers dug the cistern deeper than they told anyone, and one night it found the sea. Since then the water comes and goes as it pleases. They sent a diver down to close the hole. He has not finished yet.",
		boss = {
			kind = "diver",
			name = "THE OLD DIVER",
			intro = { "The Old Diver walks the bottom", "His brass suit turns spells. Break the coupling on his air line." },
		},
		roster = roster({
			{ "mote", 1.6, 9 },
			{ "spitter", 1.7, 9 },
			{ "charger", 1.0, 9 },
			{ "drip", 1.2, 3 },
			{ "lurker", 2.2, 3 },
			{ "bailer", 1.6, 2 },
		}),
		hazard = "tide",
		excludeTwists = { "flooded" },
		deadLanterns = 0.35,
		look = {
			floor = floorColors({ "4a5550", "46514c", "4f5a54", "414c47", "535e58" }),
			wall = lift("3a4a48", 0.17),
			cap = lift("8a7a4e", 0.1),
			base = lift("1c2c2c", 0.08),
			motes = hex("a8f0d8"),
			lamp = hex("ffd08a"),
			ambient = hex("456660"),
			fog = hex("0e2c2c"),
			floorMaterial = Enum.Material.Cobblestone,
			wallMaterial = Enum.Material.Slate,
			ceiling = lift("2c3f3c", 0.1),
			ceilingMaterial = Enum.Material.Slate,
			beam = hex("6a5a34"),
			candles = 0.5,
		},
	},
	{
		id = "burnt",
		of = "halls",
		name = "The Burnt Halls",
		band = "middle",
		epigraph = "The moss kept every light. One of them was still lit.",
		arrival = { "The Burnt Halls", "Fire runs across the room. Find the gap, or dash through." },
		lore = "One dry summer the moss gave back everything it had swallowed, all at once. The great halls have been burning since, a little here and a little there, and something with antlers walks behind the fire.",
		boss = {
			kind = "stag",
			name = "THE STAG OF ASH",
			intro = { "The Stag of Ash lowers its head", "No pillar stops it. A wall does: stand near one, and step aside." },
		},
		roster = roster({
			{ "mote", 1.0, 9 },
			{ "spitter", 1.2, 9 },
			{ "charger", 1.8, 9 },
			{ "splitter", 1.2, 9 },
			{ "brute", 1.2, 3 },
			{ "cinderling", 1.8, 4 },
			{ "clinker", 1.0, 2 },
			{ "sporecap", 0.8, 1 },
		}),
		hazard = "cinders",
		excludeTwists = { "overgrown" },
		deadLanterns = 0.3,
		look = {
			floor = floorColors({ "46403a", "413b36", "4b443d", "3d3732", "50483f" }),
			wall = lift("3f3833", 0.16),
			cap = lift("7a5a40", 0.1),
			base = lift("231d1a", 0.08),
			motes = hex("ffb070"),
			lamp = hex("ffb468"),
			ambient = hex("66503e"),
			fog = hex("2e1c12"),
			floorMaterial = Enum.Material.Slate,
			wallMaterial = Enum.Material.Cobblestone,
			ceiling = lift("332c28", 0.08),
			ceilingMaterial = Enum.Material.Slate,
			beam = hex("241c18"),
			candles = 0.6,
		},
	},
	{
		id = "blind",
		of = "crypt",
		name = "The Blind Crypt",
		band = "middle",
		epigraph = "They took the candles down so that the dead could sleep.",
		arrival = { "The Blind Crypt", "No candles here. You see by the light you carry." },
		lore = "Under the crypt lies the older one, from before there was wax to spare. Nobody here was given a candle, and the man who digs has never needed one. He knows every grave by the sound of it.",
		boss = {
			kind = "gravedigger",
			name = "THE GRAVEDIGGER",
			intro = { "The Gravedigger has room for you", "He goes down one grave and comes up another. Fill them in with your spells." },
		},
		roster = roster({
			{ "mote", 1.4, 9 },
			{ "charger", 1.0, 9 },
			{ "splitter", 1.3, 9 },
			{ "brute", 1.2, 3 },
			{ "mourner", 2.0, 3 },
			{ "tallow", 1.0, 2 },
			{ "lampwright", 1.1, 2 },
		}),
		hazard = "blind",
		excludeTwists = { "dim" },
		deadLanterns = 1,
		look = {
			floor = floorColors({ "4a4852", "45434d", "4f4c57", "413f49", "53505b" }),
			wall = lift("3c3a48", 0.16),
			cap = lift("5e5a6e", 0.1),
			base = lift("201e28", 0.08),
			motes = hex("9aa0c8"),
			lamp = hex("ffc07a"),
			ambient = hex("232430"),
			fog = hex("0a0a12"),
			floorMaterial = Enum.Material.Slate,
			wallMaterial = Enum.Material.Granite,
			ceiling = lift("28262f", 0.05),
			ceilingMaterial = Enum.Material.Granite,
			beam = lift("1a1820", 0.1),
			candles = 0, -- none at all, and no lamps on its walls
		},
	},
	{
		id = "inked",
		of = "archive",
		name = "The Inkbound Archive",
		band = "middle",
		epigraph = "Somebody left the last word open, and it ran.",
		arrival = { "The Inkbound Archive", "Ink wells up in the aisles. A tall shelf falls the way you push it." },
		lore = "One winter it was too warm to freeze the books, and the ink woke up. It has been down off the shelves ever since, looking for something to say. Most of what it writes is a mistake, and all of it is an order.",
		boss = {
			kind = "misprint",
			name = "THE MISPRINT",
			intro = {
				"The Misprint has corrections for you",
				"Do what is written on the floor. Everyone who obeys makes him strike it out.",
			},
		},
		roster = roster({
			{ "mote", 1.0, 9 },
			{ "spitter", 1.4, 9 },
			{ "charger", 1.0, 9 },
			{ "splitter", 1.0, 9 },
			{ "brute", 1.0, 3 },
			{ "scrivener", 1.8, 2 },
			{ "pages", 1.4, 2 },
			{ "snuffer", 0.8, 2 },
		}),
		hazard = "ink",
		excludeTwists = { "flooded" },
		deadLanterns = 0.35,
		look = {
			floor = floorColors({ "5a5348", "544d43", "5f584c", "4f483f", "635b4e" }),
			wall = lift("4a4036", 0.14),
			cap = lift("7e6a48", 0.08),
			base = lift("231c22", 0.08),
			motes = hex("c0a8e8"),
			lamp = hex("ffd29a"),
			ambient = hex("5c5262"),
			fog = hex("1e1828"),
			floorMaterial = Enum.Material.WoodPlanks,
			wallMaterial = Enum.Material.WoodPlanks,
			ceiling = hex("3a322e"),
			ceilingMaterial = Enum.Material.WoodPlanks,
			beam = hex("2c2422"),
			candles = 0.8,
		},
	},
	{
		id = "glassworks",
		of = "kiln",
		name = "The Glassworks",
		band = "middle",
		epigraph = "Every pane was a window once. She never says what to.",
		arrival = { "The Glassworks", "Cast through a pane of hot glass, and one spell becomes three." },
		lore = "Behind the kiln is a cooler room where the lantern glass was blown. The keepers wanted it clear and thin. The woman who blew it wanted company, and began to breathe faces into the panes.",
		boss = {
			kind = "glassblower",
			name = "THE GLASSBLOWER",
			intro = {
				"The Glassblower takes a breath",
				"Dash out of her bubbles. Among her reflections, only she holds the pipe in her right hand.",
			},
		},
		roster = roster({
			{ "mote", 1.2, 9 },
			{ "spitter", 1.2, 9 },
			{ "charger", 1.4, 9 },
			{ "splitter", 1.0, 9 },
			{ "brute", 1.0, 3 },
			{ "clinker", 1.4, 3 },
			{ "prism", 1.2, 2 },
			{ "cinderling", 1.0, 4 },
		}),
		hazard = "panes",
		excludeTwists = {},
		deadLanterns = 0.3,
		look = {
			floor = floorColors({ "4a4644", "454140", "4f4a48", "403d3c", "544f4c" }),
			wall = lift("433a3a", 0.16),
			cap = lift("8a7a70", 0.12),
			base = lift("201c1e", 0.08),
			motes = hex("ffd0b0"),
			lamp = hex("ffb27a"),
			ambient = hex("66545a"),
			fog = hex("2c1c20"),
			floorMaterial = Enum.Material.Slate,
			wallMaterial = Enum.Material.Brick,
			ceiling = lift("352e30", 0.08),
			ceilingMaterial = Enum.Material.Slate,
			beam = lift("221c1c", 0.12),
			candles = 0.4,
		},
	},
	{
		id = "stopped",
		of = "belfry",
		name = "The Stopped Belfry",
		band = "middle",
		epigraph = "It is always a minute to. Nobody will say to what.",
		arrival = { "The Stopped Belfry", "When the clock stops, spells hang in the air. The bell lets them go." },
		lore = "There is a second belfry, wound once and never again. Its clock runs for a few breaths, sticks, and has to be struck before it goes on. Something nests in the clocks on the walls and has no patience with any of it.",
		boss = {
			kind = "cuckoo",
			name = "THE CUCKOO",
			intro = { "The Cuckoo is in one of the clocks", "Watch which one is ticking. It comes straight out, and then it is winded." },
		},
		roster = roster({
			{ "mote", 1.0, 9 },
			{ "spitter", 1.6, 9 },
			{ "charger", 1.2, 9 },
			{ "splitter", 1.2, 9 },
			{ "brute", 1.0, 3 },
			{ "cog", 1.4, 4 },
			{ "chime", 1.3, 2 },
		}),
		hazard = "stopped",
		excludeTwists = {},
		deadLanterns = 0.25,
		look = {
			floor = floorColors({ "4c5050", "474b4b", "515555", "424646", "565a59" }),
			wall = lift("3a4244", 0.16),
			cap = lift("8c8468", 0.1),
			base = lift("1e2426", 0.08),
			motes = hex("cfe6e0"),
			lamp = hex("ffd898"),
			ambient = hex("546064"),
			fog = hex("1a2428"),
			floorMaterial = Enum.Material.Slate,
			wallMaterial = Enum.Material.WoodPlanks,
			ceiling = hex("2c3436"),
			ceilingMaterial = Enum.Material.WoodPlanks,
			beam = hex("4a4a3c"),
			candles = 0.6,
		},
	},
	{
		id = "dying",
		of = "hearth",
		name = "The Dying Hearth",
		band = "summit",
		epigraph = "Someone has to sit up with it. Someone always has.",
		arrival = { "The Dying Hearth", "The lanterns burn low. Stay in the light, and strike them bright again." },
		lore = "On some nights the climb ends in a colder room. The fire here is nearly out, and beside it sits the very first keeper, who made all the rules and has forgotten what they were for. They will not let anyone else feed it.",
		boss = {
			kind = "first_keeper",
			name = "THE FIRST KEEPER",
			intro = {
				"The First Keeper climbs as you do",
				"They dash, cast your book and carry a relic of yours. In lantern light they can be hurt.",
			},
		},
		roster = roster({
			{ "mote", 1.0, 9 },
			{ "spitter", 1.1, 9 },
			{ "charger", 1.4, 9 },
			{ "splitter", 1.1, 9 },
			{ "brute", 1.2, 3 },
			{ "snuffer", 1.2, 2 },
			{ "lampwright", 1.3, 2 },
			{ "cinderling", 1.4, 4 },
		}),
		hazard = "dying",
		excludeTwists = { "dim" },
		deadLanterns = 0,
		look = {
			floor = floorColors({ "4a4340", "453e3b", "4e4744", "403a38", "534b47" }),
			wall = lift("3a3434", 0.16),
			cap = lift("6e5c4c", 0.08),
			base = lift("1e1a1c", 0.08),
			motes = hex("ff9a6a"),
			lamp = hex("ffb070"),
			ambient = hex("3c3640"),
			fog = hex("100c12"),
			floorMaterial = Enum.Material.Marble,
			wallMaterial = Enum.Material.Granite,
			ceiling = lift("262226", 0.05),
			ceilingMaterial = Enum.Material.WoodPlanks,
			beam = hex("2e2622"),
			candles = 0.3,
		},
	},
} :: { Floor }

-- Two floors that open by a deed (Shared/Deeds) and then turn up between the
-- others. They are kept apart from the eight: the daily tower never passes
-- them, and their bosses pay no points of the tree.
Floors.more = {
	{
		id = "theatre",
		name = "The Keepers' Theatre",
		band = "middle",
		open = "theatre",
		epigraph = "The show has been running for a hundred years. Nobody has told the cast that the house is empty.",
		arrival = { "The Keepers' Theatre", "Watch the marks on the floor. The scenery comes down where they are." },
		lore = "On winter evenings the keepers put on plays for one another, and carved the cast themselves, out of what was left of the pews. When the last keeper went up the stairs the curtain was still open. The puppets have been waiting for their applause ever since, and they have started to improvise.",
		boss = {
			kind = "understudy",
			name = "THE UNDERSTUDY",
			intro = {
				"The Understudy knows every part",
				"He plays the bosses you have beaten, one move from each. When he bows, he is open.",
			},
		},
		roster = roster({
			{ "marionette", 2.6, 4 },
			{ "prompter", 1.2, 1 },
			{ "stagehand", 1.4, 2 },
			{ "mote", 1.4, 9 },
			{ "spitter", 1.0, 9 },
			{ "charger", 1.0, 9 },
			{ "lampwright", 0.8, 2 },
		}),
		hazard = "scenery",
		excludeTwists = { "flooded" },
		deadLanterns = 0.4,
		look = {
			floor = floorColors({ "6a4a34", "63452f", "704f38", "5c402c", "78563c" }),
			wall = lift("5a2430", 0.1),
			cap = lift("b08a48", 0.08),
			base = lift("2c1418", 0.06),
			motes = hex("ffd9a0"),
			lamp = hex("ffd08a"),
			ambient = hex("5c4650"),
			fog = hex("1e1016"),
			floorMaterial = Enum.Material.WoodPlanks,
			wallMaterial = Enum.Material.Fabric,
			ceiling = lift("2a1a1c", 0.05),
			ceilingMaterial = Enum.Material.WoodPlanks,
			beam = hex("6a4a2c"),
			candles = 1.1,
		},
	},
	{
		id = "observatory",
		name = "The Observatory",
		band = "middle",
		open = "observatory",
		epigraph = "From up here the stars look close enough to be a danger. They are.",
		arrival = { "The Observatory", "You weigh next to nothing here. Jump over what runs along the floor." },
		lore = "One keeper never cared for the fire at all. She built a dome of glass above the workshops and counted the other lights instead, the far ones, and wrote to them. After many years they began to write back, and after that the floor stopped holding on to people quite so firmly.",
		boss = {
			kind = "astronomer",
			name = "THE ASTRONOMER",
			intro = {
				"The Astronomer draws on the floor",
				"Break her stars before she joins them, or jump when the lines light up.",
			},
		},
		roster = roster({
			{ "star_moth", 2.8, 6 },
			{ "lensman", 1.3, 2 },
			{ "orrery", 1.3, 2 },
			{ "mote", 1.2, 9 },
			{ "prism", 0.9, 1 },
			{ "spitter", 1.0, 9 },
			{ "chime", 0.7, 1 },
		}),
		hazard = "stars",
		excludeTwists = { "overgrown", "flooded" },
		deadLanterns = 0.5,
		look = {
			floor = floorColors({ "3a4462", "36405c", "3f4a69", "323b56", "465272" }),
			wall = lift("3a4668", 0.12),
			cap = lift("b0a068", 0.08),
			base = lift("1a2034", 0.08),
			motes = hex("cfe0ff"),
			lamp = hex("dfe6ff"),
			ambient = hex("56628a"),
			fog = hex("0e1426"),
			floorMaterial = Enum.Material.Marble,
			wallMaterial = Enum.Material.Marble,
			ceiling = hex("1c2646"),
			ceilingMaterial = Enum.Material.Glass,
			beam = hex("8a7c4c"),
			candles = 0.4,
		},
	},
} :: { Floor }

-- The Hollow Crown's three wings (Shared/Raids). They are kept apart from
-- the list above, so a climb, the journal and the masteries never count them.
Floors.raids = {
	{
		id = "raid_gate",
		name = "The Divided Gate",
		band = "raid",
		epigraph = "Two wardens were set to watch one door. They have never agreed which side of it they are on.",
		arrival = { "The Divided Gate", "Split up. Keep together." },
		lore = "Above the Last Hearth there is a door the keepers built and never spoke of. They gave it two wardens, one for the morning and one for the night, and bound their lives into one thread so that neither could be bribed alone.",
		boss = {
			kind = "dawn",
			name = "DAWN AND DUSK",
			intro = { "Dawn and Dusk share one life", "Fight both at once. The one that falls behind can't be hurt." },
			defeated = "The gate stands open.",
		},
		roster = roster({
			{ "mote", 1.2, 9 },
			{ "charger", 1.6, 9 },
			{ "brute", 1.4, 3 },
			{ "clinker", 1.2, 3 },
			{ "lampwright", 0.8, 1 },
			{ "scrivener", 1.0, 2 },
			{ "splitter", 1.2, 9 },
		}),
		hazard = "",
		excludeTwists = {},
		deadLanterns = 0.35,
		look = {
			floor = floorColors({ "4e4a5a", "4a4656", "534e5e", "464252", "575166" }),
			wall = lift("4c4860", 0.12),
			cap = lift("a08a58", 0.1),
			base = lift("26222e", 0.08),
			motes = hex("ffd59a"),
			lamp = hex("ffcf8a"),
			ambient = hex("5a566e"),
			fog = hex("1c1a26"),
			floorMaterial = Enum.Material.Slate,
			wallMaterial = Enum.Material.Marble,
			ceiling = hex("2c2838"),
			ceilingMaterial = Enum.Material.Slate,
			beam = hex("8a7444"),
			candles = 0.8,
		},
	},
	{
		id = "raid_nave",
		name = "The Unlit Nave",
		band = "raid",
		epigraph = "They still sing for the light. It stopped listening long ago.",
		arrival = { "The Unlit Nave", "Four lanterns, one breath." },
		lore = "The keepers' choir sang to the first flame every evening so that it would not feel alone. When the last keeper put the lanterns out, the choir went on singing in the dark, and in time there was nothing left of it but the song.",
		boss = {
			kind = "choir",
			name = "THE LANTERN CHOIR",
			intro = { "The Lantern Choir sings in the dark", "Light all four lanterns together. While they burn, it can be hurt." },
			defeated = "The song ends. The way to the throne is lit.",
		},
		roster = roster({
			{ "mote", 1.0, 9 },
			{ "spitter", 1.2, 9 },
			{ "mourner", 1.6, 3 },
			{ "snuffer", 1.2, 2 },
			{ "tallow", 1.1, 2 },
			{ "pages", 1.2, 2 },
			{ "scrivener", 1.1, 2 },
			{ "chime", 0.8, 1 },
		}),
		hazard = "",
		excludeTwists = {},
		deadLanterns = 0.7,
		look = {
			floor = floorColors({ "2e3146", "2b2e42", "32354b", "292c3e", "363a52" }),
			wall = lift("33374e", 0.12),
			cap = lift("5a6080", 0.08),
			base = lift("171926", 0.08),
			motes = hex("a8b8ff"),
			lamp = hex("ffe0a8"),
			ambient = hex("464c68"),
			fog = hex("10121e"),
			floorMaterial = Enum.Material.Marble,
			wallMaterial = Enum.Material.Cobblestone,
			ceiling = hex("1c1e2e"),
			ceilingMaterial = Enum.Material.Slate,
			beam = hex("3c4058"),
			candles = 1.4,
		},
	},
	{
		id = "raid_throne",
		name = "The Empty Throne",
		band = "raid",
		epigraph = "Nobody has sat here for a hundred years. The crown never noticed.",
		arrival = { "The Empty Throne", "It has never needed a head." },
		lore = "The last keeper died on the throne and the crown went on ruling. It took the warmth from everyone who came to serve it, then from the lanterns, then from the stones of the floor. It is still hungry, and it is still giving orders.",
		boss = {
			kind = "hollow_crown",
			name = "THE HOLLOW CROWN",
			intro = { "The Hollow Crown wears nobody", "Its shield breaks when two climbers' elements react on it." },
			defeated = "It rolls across the floor, and is only a crown.",
		},
		roster = roster({
			{ "mote", 0.8, 9 },
			{ "spitter", 1.0, 9 },
			{ "brute", 1.4, 3 },
			{ "prism", 1.1, 2 },
			{ "mourner", 1.1, 2 },
			{ "cog", 1.2, 3 },
			{ "cinderling", 1.4, 4 },
			{ "lampwright", 1.0, 2 },
		}),
		hazard = "",
		excludeTwists = {},
		deadLanterns = 0.45,
		look = {
			floor = floorColors({ "5e564c", "585047", "635b50", "524b42", "695f52" }),
			wall = lift("5a5048", 0.14),
			cap = lift("c0a050", 0.08),
			base = lift("2e2822", 0.08),
			motes = hex("e8d8ff"),
			lamp = hex("ffd890"),
			ambient = hex("665e70"),
			fog = hex("231c26"),
			floorMaterial = Enum.Material.Marble,
			wallMaterial = Enum.Material.Marble,
			ceiling = hex("38302c"),
			ceilingMaterial = Enum.Material.WoodPlanks,
			beam = hex("9a7c3c"),
			candles = 1.6,
		},
	},
} :: { Floor }

Floors.byId = {} :: { [string]: Floor }
Floors.versionOf = {} :: { [string]: Floor } -- by the floor it is a version of
for _, list in { Floors.list, Floors.versions, Floors.more, Floors.raids } do
	for _, floor in list do
		Floors.byId[floor.id] = floor
		if floor.of then
			Floors.versionOf[floor.of] = floor
		end
	end
end

-- The floor this one is a version of, or itself.
function Floors.home(id: string): string
	local floor = Floors.byId[id]
	return floor and floor.of or id
end

-- Floors a climb has been to, each version counting as its floor as well.
function Floors.reached(ids: { string }): { string }
	local out = {}
	for _, id in ids do
		for _, each in { id, Floors.home(id) } do
			if not table.find(out, each) then
				table.insert(out, each)
			end
		end
	end
	return out
end

-- A twist as a floor takes it: none, if it would make no sense there.
function Floors.twistOn(id: string, twist: string): string
	local floor = Floors.byId[id]
	return if floor and table.find(floor.excludeTwists, twist) then "" else twist
end

Floors.BANDS = { "first", "middle", "middle", "middle", "summit" }
Floors.FLOORS = #Floors.BANDS
Floors.FIRST_FLOOR_TWIST_CHANCE = 0.35

Floors.twists = {
	{ id = "dim", name = "Guttering", line = "Half the lanterns here have given up.", minDepth = 1, weight = 1.0 },
	{ id = "overgrown", name = "Overgrown", line = "Moss has taken the floors.", minDepth = 1, weight = 1.0 },
	{ id = "gilded", name = "Gilded", line = "Something here still pays in gold.", minDepth = 1, weight = 0.8 },
	{ id = "flooded", name = "Flooded", line = "The water rose while no one was watching.", minDepth = 2, weight = 1.0 },
	{ id = "swarming", name = "Swarming", line = "More of them, and hungrier.", minDepth = 2, weight = 1.0 },
	{ id = "restless", name = "Restless", line = "Nothing here sleeps any more.", minDepth = 2, weight = 1.0 },
	{ id = "windswept", name = "Windswept", line = "A draught runs through every room.", minDepth = 2, weight = 1.0 },
} :: { Twist }
Floors.twistById = {} :: { [string]: Twist }
for _, twist in Floors.twists do
	Floors.twistById[twist.id] = twist
end

export type Climb = { themes: { string }, twists: { string } }

local climbs: { [number]: Climb } = {}

-- Which theme takes each floor, and which twist: from the seed alone, so a
-- seed always climbs the same tower. Each band takes a theme not yet used,
-- and a twist never repeats within a climb.
function Floors.climb(seed: number): Climb
	local cached = climbs[seed]
	if cached then
		return cached
	end
	local rng = Rng.new(Rng.hash(`climb:{seed}`))
	local themes: { string } = {}
	for _, band in Floors.BANDS do
		local pool = {}
		for _, floor in Floors.list do
			if floor.band == band and not table.find(themes, floor.id) then
				table.insert(pool, floor.id)
			end
		end
		table.insert(themes, rng:pick(pool))
	end
	local twists: { string } = {}
	for depth, themeId in themes do
		local theme = Floors.byId[themeId]
		local chosen = ""
		if depth > 1 or rng:chance(Floors.FIRST_FLOOR_TWIST_CHANCE) then
			local pool = {}
			for _, twist in Floors.twists do
				if depth >= twist.minDepth and not table.find(twists, twist.id) and not table.find(theme.excludeTwists, twist.id) then
					table.insert(pool, twist)
				end
			end
			local twist = rng:weighted(pool, function(t: Twist)
				return t.weight
			end)
			chosen = if twist then twist.id else ""
		end
		table.insert(twists, chosen)
	end
	local climb = { themes = themes, twists = twists }
	climbs[seed] = climb
	return climb
end

-- The theme of a floor of a seed's climb.
function Floors.forNumber(number: number, seed: number?): Floor
	if not seed then
		return Floors.byId.cellar
	end
	local climb = Floors.climb(seed)
	return Floors.byId[climb.themes[math.clamp(number, 1, #climb.themes)]]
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
		roles = roles({ "start", "combat", "treasure", "shop", "rest", "boss", "secret", "dark" }),
		weight = 10,
	},
	{
		id = "hall_2x1",
		name = "Long hall",
		cells = { { 0, 0 }, { 1, 0 } },
		rotations = { 0 },
		roles = roles({ "combat", "boss", "treasure", "shop", "rest", "dark" }),
		weight = 2.2,
	},
	{
		id = "hall_1x2",
		name = "Deep hall",
		cells = { { 0, 0 }, { 0, 1 } },
		rotations = { 0 },
		roles = roles({ "combat", "boss", "treasure", "shop", "rest", "dark" }),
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

return Floors
