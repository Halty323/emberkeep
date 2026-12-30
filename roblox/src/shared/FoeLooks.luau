--!nonstrict
-- What each foe looks like and how it carries itself, so that you can tell
-- them apart by outline alone across a dark room. The gelatin body, its
-- core and its eyes stay as they were; every kind adds at most six parts of
-- its own, a posture and a way of moving.
--
-- The server leans the body (`posture`), as that is one part it sends
-- anyway. The client hangs the rest on it and moves the limbs
-- (Client/FoeBodies), so nothing more crosses the network.
--
-- A look is a function of the foe's radius and height in studs that calls
-- `add` for each part. The front is -Z, and heights count from the middle of
-- the body. A part hangs on a joint: `at` is where the joint sits, `off`
-- where the part is from there, and `move` how the joint turns.
--
--   move    step (legs, by turns), swing (arms, slowly), flap (wings),
--           spin (always), jaw (opens to strike), arms (raised to strike),
--           tail (waves behind), flame (flickers), beat (in and out), hang

local FoeLooks = {}

FoeLooks.MOST = 6 -- parts of its own a foe may have

local BLOCK, BALL, ROD, WEDGE = "Block", "Ball", "Cylinder", "Wedge"
local rad = math.rad
local function v(x: number, y: number, z: number): Vector3
	return Vector3.new(x, y, z)
end
local function at(x: number, y: number, z: number): CFrame
	return CFrame.new(x, y, z)
end
local function turn(x: number, y: number, z: number): CFrame
	return CFrame.Angles(rad(x), rad(y), rad(z))
end
local UP = turn(0, 0, 90) -- stands a rod on its end
local FORTH = turn(0, 90, 0) -- lays a rod along the way it faces

-- Ways of moving ------------------------------------------------------------------

-- Each takes the foe's age, how fast it goes (0 to 1 or a little more) and
-- its size, and gives how far off the floor it is and how it leans.
local gaits = {}

function gaits.hop(t: number, pace: number, r: number): (number, CFrame)
	local up = math.abs(math.sin(t * 6.5)) * (0.12 + 0.75 * pace) * r
	return up, CFrame.Angles(-0.16 * pace * math.cos(t * 13), 0, 0)
end
function gaits.waddle(t: number, pace: number, r: number): (number, CFrame)
	local s = math.sin(t * 7)
	return math.abs(s) * 0.12 * pace * r, CFrame.Angles(0, s * 0.12 * pace, s * 0.2 * pace)
end
function gaits.stomp(t: number, pace: number, r: number): (number, CFrame)
	local s = math.sin(t * 4.2)
	-- Up slowly, down hard.
	local lift = math.max(0, math.sin(t * 8.4)) ^ 2 * 0.2 * pace * r
	return lift, CFrame.Angles(-0.08 * pace, s * 0.1 * pace, s * 0.13 * pace)
end
function gaits.gallop(t: number, pace: number, r: number): (number, CFrame)
	local s = math.sin(t * 9)
	return math.max(0, s) * 0.3 * pace * r, CFrame.Angles(math.cos(t * 9) * 0.17 * pace - 0.05, 0, 0)
end
function gaits.scuttle(t: number, pace: number, r: number): (number, CFrame)
	return 0.03 * r, CFrame.Angles(0.03 * math.sin(t * 2), math.sin(t * 15) * 0.13 * pace, math.sin(t * 15) * 0.05 * pace)
end
function gaits.slither(t: number, pace: number, _r: number): (number, CFrame)
	return 0, CFrame.Angles(0, math.sin(t * 5) * 0.28 * (0.3 + 0.7 * pace), 0)
end
function gaits.glide(t: number, pace: number, r: number): (number, CFrame)
	return (0.25 + 0.14 * math.sin(t * 1.7)) * r, CFrame.Angles(-0.24 * pace - 0.05, 0, math.sin(t * 1.1) * 0.06)
end
function gaits.dart(t: number, pace: number, r: number): (number, CFrame)
	return (0.35 + 0.22 * math.sin(t * 6)) * r, CFrame.Angles(-0.35 * pace, 0, math.sin(t * 5) * 0.3)
end
function gaits.flutter(t: number, pace: number, r: number): (number, CFrame)
	return (0.5 * math.sin(t * 5.3) + 0.25 * math.sin(t * 9.1)) * r, CFrame.Angles(-0.2 * pace, 0, math.sin(t * 3.7) * 0.25)
end
function gaits.ooze(t: number, pace: number, _r: number): (number, CFrame)
	return 0, CFrame.Angles(math.sin(t * 3.4) * 0.12 * pace, 0, math.sin(t * 2.1) * 0.05)
end
function gaits.drag(t: number, pace: number, r: number): (number, CFrame)
	-- A long step, then the bad leg is pulled after it.
	local s = math.sin(t * 3.1)
	return math.max(0, s) * 0.12 * pace * r, CFrame.Angles(-0.12 - 0.05 * s * pace, -0.08 * s * pace, 0.1 * s * pace + 0.05)
end
function gaits.strut(t: number, pace: number, r: number): (number, CFrame)
	local s = math.sin(t * 6)
	return math.abs(s) * 0.08 * pace * r, CFrame.Angles(0.06, s * 0.12 * pace, 0)
end
function gaits.root(t: number, _pace: number, _r: number): (number, CFrame)
	return 0, CFrame.Angles(math.sin(t * 1.3) * 0.05, 0, math.sin(t * 1.7) * 0.08)
end
function gaits.hover(t: number, pace: number, r: number): (number, CFrame)
	return (0.35 + 0.1 * math.sin(t * 1.4)) * r, CFrame.Angles(-0.1 * pace, t * 0.7, 0)
end
function gaits.wind(t: number, pace: number, _r: number): (number, CFrame)
	-- Clockwork: it moves in ticks.
	local tick = math.floor(t * 8) % 2 * 2 - 1
	return 0, CFrame.Angles(0, tick * 0.05 * pace, tick * 0.09 * pace)
end
function gaits.dangle(t: number, pace: number, r: number): (number, CFrame)
	-- From its strings: it swings, and is late for its own steps.
	return math.abs(math.sin(t * 2.1)) * 0.25 * r,
		CFrame.Angles(-0.2 * pace + math.sin(t * 2.6) * 0.09, math.sin(t * 1.5) * 0.3, math.sin(t * 2.1) * 0.14)
end
function gaits.still(): (number, CFrame)
	return 0, CFrame.identity
end

-- Bodies -------------------------------------------------------------------------------

export type Part = {
	name: string,
	shape: string,
	size: Vector3,
	color: Color3?, -- none: the body's own, whatever it turns
	shade: number?, -- how much darker than the body
	glow: boolean?,
	clear: number?, -- transparency
	at: CFrame,
	off: CFrame,
	move: string?,
	side: number,
	amount: number,
	rate: number,
	round: boolean?, -- a sphere squeezed into its box
}
type Look = {
	gait: string,
	strike: number, -- degrees: rears back (more than 0) or puts its head down
	still: boolean?, -- its parts never turn with chills and poisons
	parts: ((r: number, h: number, add: any) -> ())?,
}

local looks: { [string]: Look } = {}
FoeLooks.byKind = looks

local WAX, WICK, FIRE = "f0dfb8", "2a211b", "ffb14a"
local IRON, WOOD, BONE = "4f4a48", "7a5230", "efe4cc"

-- A candle end that hops: a wick, its flame and two stub feet.
looks.mote = {
	gait = "hop",
	strike = 14,
	parts = function(r, _h, add)
		add("Wick", ROD, v(0.55, 0.16, 0.16) * r, WICK, at(0, r * 1.15, 0), UP)
		add("Flame", WEDGE, v(0.24, 0.75, 0.42) * r, FIRE, at(0, r * 1.45, 0), at(0, r * 0.3, 0), { move = "flame", glow = true })
		for _, side in { -1, 1 } do
			add("Foot", BALL, v(0.55, 0.55, 0.55) * r, nil, at(side * r * 0.5, -r * 0.55, 0), at(0, -r * 0.3, -r * 0.1), {
				move = "step",
				side = side,
				shade = 0.35,
			})
		end
	end,
}

-- A pot-bellied thing with a spout for a mouth and quills down its back.
looks.spitter = {
	gait = "scuttle",
	strike = 20,
	parts = function(r, _h, add)
		add("Spout", ROD, v(1.1, 0.62, 0.62) * r, nil, at(0, -r * 0.12, -r * 0.8), at(0, 0, -r * 0.5) * FORTH, { shade = 0.25 })
		add("Lip", ROD, v(0.2, 0.92, 0.92) * r, "5e6b64", at(0, -r * 0.12, -r * 1.8), FORTH)
		for i, y in { 0.85, 0.35, -0.2 } do
			add(
				"Quill",
				WEDGE,
				v(0.16, 1.05 - i * 0.12, 0.42) * r,
				"e9efe6",
				at(0, r * y, r * math.sqrt(1 - y * y) * 0.8) * turn(35 + i * 22, 0, 0),
				at(0, r * 0.45, 0),
				{ move = "beat", amount = 0.12 }
			)
		end
		add("Tail", BALL, v(0.7, 0.7, 0.7) * r, nil, at(0, -r * 0.55, r * 0.8), at(0, 0, r * 0.3), { move = "tail", shade = 0.2 })
	end,
}

-- All shoulder and horn.
looks.charger = {
	gait = "gallop",
	strike = -26,
	parts = function(r, _h, add)
		for _, side in { -1, 1 } do
			add(
				"Horn",
				WEDGE,
				v(0.3, 1.35, 0.5) * r,
				BONE,
				at(side * r * 0.72, r * 0.42, -r * 0.62) * turn(-62, side * -14, side * -18),
				at(0, r * 0.62, 0)
			)
			add("Hoof", ROD, v(0.8, 0.42, 0.42) * r, "5b3a26", at(side * r * 0.55, -r * 0.45, -r * 0.45), at(0, -r * 0.4, 0) * UP, {
				move = "step",
				side = side,
				amount = 0.9,
			})
		end
		add("Hump", BALL, v(1.35, 1.35, 1.35) * r, nil, at(0, r * 0.5, r * 0.42), CFrame.identity, { shade = 0.18, clear = 0.2 })
		add("Tuft", WEDGE, v(0.2, 0.9, 0.4) * r, "5b3a26", at(0, r * 0.2, r * 1.05) * turn(120, 0, 0), at(0, r * 0.4, 0), { move = "tail" })
	end,
}

-- Two halves that would rather be apart, with a bright seam between them.
looks.splitter = {
	gait = "waddle",
	strike = 10,
	parts = function(r, _h, add)
		for _, side in { -1, 1 } do
			add("Half", BALL, v(1.35, 1.35, 1.35) * r, nil, at(side * r * 0.66, 0, 0), CFrame.identity, {
				move = "beat",
				side = side,
				amount = 0.22,
				clear = 0.3,
				shade = if side < 0 then 0.2 else 0,
			})
			add(
				"Feeler",
				ROD,
				v(1.1, 0.12, 0.12) * r,
				"d9c8ee",
				at(side * r * 0.62, r * 0.55, -r * 0.2),
				turn(0, 0, 90 - side * 28) * at(r * 0.5, 0, 0),
				{
					move = "swing",
					side = side,
				}
			)
		end
		add("Seam", ROD, v(0.12, 2.25, 2.25) * r, "f4e6ff", CFrame.identity, CFrame.identity, { glow = true, clear = 0.35 })
	end,
}

-- An ape of dough: knuckles on the floor, a heavy brow, tusks.
looks.brute = {
	gait = "stomp",
	strike = 24,
	parts = function(r, h, add)
		for _, side in { -1, 1 } do
			add("Arm", ROD, v(1.5, 0.62, 0.62) * r, nil, at(side * r * 1.25, h * 0.3, -r * 0.1), at(0, -r * 0.6, 0) * UP, {
				move = "arms",
				side = side,
				shade = 0.12,
				clear = 0.1,
			})
			add("Fist", BLOCK, v(0.95, 0.85, 0.95) * r, nil, at(side * r * 1.25, h * 0.3, -r * 0.1), at(0, -r * 1.5, -r * 0.1), {
				move = "arms",
				side = side,
				shade = 0.35,
				clear = 0,
			})
		end
		add("Brow", BLOCK, v(1.7, 0.42, 0.6) * r, nil, at(0, h * 0.3, -r * 0.95), CFrame.identity, { shade = 0.45, clear = 0 })
		add(
			"Jaw",
			BLOCK,
			v(1.5, 0.5, 0.75) * r,
			nil,
			at(0, -h * 0.16, -r * 0.95),
			CFrame.identity,
			{ move = "jaw", side = -1, amount = 0.7, shade = 0.3, clear = 0 }
		)
	end,
}

-- A scrap of a splitter, all tail.
looks.wisp = {
	gait = "dart",
	strike = 0,
	parts = function(r, _h, add)
		for i = 1, 3 do
			add("Wake", BALL, v(1, 1, 1) * r * (1.5 - i * 0.36), nil, at(0, 0, r * 0.5), at(0, r * 0.12 * i, r * 0.72 * i), {
				move = "tail",
				amount = i * 0.5,
				clear = 0.25 + i * 0.15,
			})
		end
	end,
}

-- A moth with a candle snuffer for a hat. (Its wings are the server's.)
looks.snuffer = {
	gait = "flutter",
	strike = 0,
	parts = function(r, _h, add)
		add("Cap", ROD, v(0.5, 1.15, 1.15) * r, "b9a26a", at(0, r * 1.0, 0), UP)
		add("Peak", ROD, v(0.75, 0.5, 0.5) * r, "b9a26a", at(0, r * 1.5, 0), UP)
		add("Tail", BALL, v(1.05, 1.05, 1.05) * r, "8f8468", at(0, -r * 0.35, r * 0.7), at(0, 0, r * 0.35), { move = "tail" })
		for _, side in { -1, 1 } do
			add(
				"Feeler",
				ROD,
				v(1, 0.1, 0.1) * r,
				WICK,
				at(side * r * 0.3, r * 0.4, -r * 0.8),
				turn(0, side * -60, 35 * side) * at(side * r * 0.45, 0, 0),
				{
					move = "swing",
					side = side,
				}
			)
		end
	end,
}

-- A drop of wax with a long neck and a skirt where it meets the floor.
looks.drip = {
	gait = "ooze",
	strike = 0,
	parts = function(r, _h, add)
		add("Neck", BALL, v(1.3, 1.3, 1.3) * r, nil, at(0, r * 0.75, 0), CFrame.identity, { move = "hang", amount = 0.12, clear = 0.2 })
		add(
			"Tip",
			BALL,
			v(0.75, 0.75, 0.75) * r,
			nil,
			at(0, r * 0.75, 0),
			at(0, r * 0.75, 0),
			{ move = "hang", amount = 0.35, clear = 0.1 }
		)
		add("Point", WEDGE, v(0.3, 0.7, 0.35) * r, WAX, at(0, r * 0.75, 0), at(0, r * 1.35, 0), { move = "hang", amount = 0.55 })
		add("Skirt", ROD, v(0.22, 2.9, 2.9) * r, WAX, at(0, -r * 0.9, 0), UP, { clear = 0.15 })
	end,
}

-- A convict: cage for a helm, cuffs, and the ball at the end of its chain.
looks.shackled = {
	gait = "drag",
	strike = 26,
	parts = function(r, h, add)
		for _, side in { -1, 1 } do
			add("Arm", ROD, v(1.45, 0.55, 0.55) * r, nil, at(side * r * 1.2, h * 0.25, -r * 0.1), at(0, -r * 0.6, 0) * UP, {
				move = "arms",
				side = side,
				shade = 0.15,
			})
			add("Cuff", ROD, v(0.4, 0.85, 0.85) * r, IRON, at(side * r * 1.2, h * 0.25, -r * 0.1), at(0, -r * 1.15, 0) * UP, {
				move = "arms",
				side = side,
				metal = true,
			})
		end
		add("Helm", BLOCK, v(1.5, 0.25, 1.5) * r, IRON, at(0, h * 0.52, 0), CFrame.identity, { metal = true })
		add("Bars", BLOCK, v(0.18, h * 0.3 / r, 0.12) * r, IRON, at(0, h * 0.37, -r * 1), CFrame.identity, { metal = true })
	end,
}

-- A long flat snout, a ridge and a rudder of a tail.
looks.lurker = {
	gait = "slither",
	strike = 12,
	parts = function(r, h, add)
		add("Snout", BLOCK, v(0.95, 0.3, 1.5) * r, nil, at(0, h * 0.05, -r * 0.8), at(0, r * 0.1, -r * 0.65), { move = "jaw", shade = 0.1 })
		add(
			"Jaw",
			BLOCK,
			v(0.85, 0.2, 1.35) * r,
			"d9d2b4",
			at(0, -h * 0.12, -r * 0.8),
			at(0, -r * 0.1, -r * 0.6),
			{ move = "jaw", side = -1 }
		)
		for i = 1, 2 do
			add("Ridge", WEDGE, v(0.18, 0.62 - i * 0.1, 0.8) * r, "3f6460", at(0, h * 0.55, r * (i * 0.75 - 0.95)), CFrame.identity)
		end
		add(
			"Tail",
			WEDGE,
			v(0.24, 0.8, 1.5) * r,
			nil,
			at(0, 0, r * 0.95),
			at(0, 0, r * 0.7) * turn(0, 180, 0),
			{ move = "tail", amount = 1.4, shade = 0.2 }
		)
	end,
}

-- Rubber hat, two arms and the bucket it is about to throw.
looks.bailer = {
	gait = "waddle",
	strike = 18,
	parts = function(r, h, add)
		add("Brim", ROD, v(0.16, 2.7, 2.7) * r, "d8b64a", at(0, h * 0.44, 0) * turn(-10, 0, 0), UP)
		add("Crown", ROD, v(0.7, 1.4, 1.4) * r, "d8b64a", at(0, h * 0.44, 0) * turn(-10, 0, 0), at(0, r * 0.35, 0) * UP)
		for _, side in { -1, 1 } do
			add("Arm", ROD, v(1.15, 0.38, 0.38) * r, nil, at(side * r * 0.92, h * 0.12, 0), at(0, -r * 0.2, -r * 0.42) * FORTH, {
				move = "arms",
				side = 0,
				shade = 0.2,
			})
		end
		add(
			"Bucket",
			ROD,
			v(1.0, 1.15, 1.15) * r,
			"8c6a44",
			at(0, h * 0.12, 0),
			at(0, -r * 0.2, -r * 1.45) * UP,
			{ move = "arms", side = 0 }
		)
		add(
			"Water",
			ROD,
			v(0.12, 1.0, 1.0) * r,
			"7fc4e6",
			at(0, h * 0.12, 0),
			at(0, r * 0.32, -r * 1.45) * UP,
			{ move = "arms", side = 0, glow = true, clear = 0.2 }
		)
	end,
}

-- A toadstool on legs.
looks.sporecap = {
	gait = "waddle",
	strike = -14,
	parts = function(r, h, add)
		add(
			"Cap",
			BALL,
			v(3.5, 1.7, 3.5) * r,
			"a8443c",
			at(0, h * 0.42, 0),
			CFrame.identity,
			{ round = true, move = "beat", amount = 0.04 }
		)
		for i = 1, 3 do
			local a = i * 2.1 + 0.4
			add(
				"Spot",
				BALL,
				v(0.72, 0.3, 0.72) * r,
				"f3e6cf",
				at(math.cos(a) * r * 1.0, h * 0.42 + r * 0.66, math.sin(a) * r * 1.0),
				CFrame.identity,
				{ round = true }
			)
		end
		add("Frill", ROD, v(0.18, 2.35, 2.35) * r, "e6d8bc", at(0, h * 0.24, 0), UP, { clear = 0.15 })
	end,
}

-- A seedling with claws for roots.
looks.rootling = {
	gait = "root",
	strike = 12,
	parts = function(r, h, add)
		for i = 0, 2 do
			add("Root", WEDGE, v(0.36, 0.55, 1.5) * r, "5a4630", at(0, -h * 0.42, 0) * turn(0, i * 120 + 30, 0), at(0, 0, -r * 1.2), nil)
		end
		for _, side in { -1, 1 } do
			add(
				"Leaf",
				BALL,
				v(0.7, 0.2, 1.9) * r,
				"8fbf55",
				at(0, h * 0.48, 0) * turn(0, side * 70, 0),
				turn(28, 0, 0) * at(0, 0, -r * 0.9),
				{
					round = true,
					move = "swing",
					side = side,
				}
			)
		end
		add("Bud", BALL, v(0.75, 0.75, 0.75) * r, "e58aa0", at(0, h * 0.55, 0), CFrame.identity)
	end,
}

-- A low beetle behind its mirror. (The face is the server's.)
looks.lichen = {
	gait = "scuttle",
	strike = -10,
	parts = function(r, h, add)
		add("Shell", BALL, v(1.9, 1.3, 2.1) * r, "5d7a62", at(0, h * 0.25, r * 0.25), CFrame.identity, { round = true })
		for _, side in { -1, 1 } do
			for _, z in { -0.35, 0.65 } do
				add(
					"Leg",
					BLOCK,
					v(0.95, 0.2, 0.24) * r,
					"3f5446",
					at(side * r * 0.9, -h * 0.1, z * r),
					turn(0, 0, side * -30) * at(side * r * 0.42, 0, 0),
					{
						move = "step",
						side = side * (if z > 0 then -1 else 1),
						amount = 0.4,
					}
				)
			end
		end
	end,
}

-- A hood with nobody much in it, empty sleeves and a hem that trails.
looks.mourner = {
	gait = "glide",
	strike = 0,
	parts = function(r, h, add)
		add("Hood", BALL, v(2.15, 2.0, 2.3) * r, "6d6485", at(0, h * 0.36, r * 0.18), CFrame.identity, { round = true, clear = 0.1 })
		add("Peak", WEDGE, v(0.7, 0.9, 1.0) * r, "6d6485", at(0, h * 0.36 + r * 0.85, r * 0.55), turn(-20, 180, 0), { clear = 0.1 })
		for _, side in { -1, 1 } do
			add(
				"Sleeve",
				WEDGE,
				v(0.5, 1.8, 0.95) * r,
				"82789c",
				at(side * r * 0.95, h * 0.12, -r * 0.1),
				turn(150, 0, 0) * at(0, r * 0.8, 0),
				{
					move = "swing",
					side = side,
					clear = 0.15,
				}
			)
		end
		add("Hem", ROD, v(0.75, 2.6, 2.6) * r, "6d6485", at(0, -h * 0.4, r * 0.2), UP, { clear = 0.3 })
	end,
}

-- A slab of candle, burning at the top and running down the sides.
looks.tallow = {
	gait = "stomp",
	strike = 18,
	parts = function(r, h, add)
		add("Wick", ROD, v(0.5, 0.18, 0.18) * r, WICK, at(0, h * 0.5 + r * 0.2, 0), UP)
		add("Flame", WEDGE, v(0.34, 1.0, 0.55) * r, FIRE, at(0, h * 0.5 + r * 0.45, 0), at(0, r * 0.4, 0), { move = "flame", glow = true })
		for i, p in { { -0.7, 0.95, 1.5 }, { 0.75, 0.9, 1.0 }, { 0.98, -0.2, 1.7 } } do
			add("Run", ROD, v(p[3], 0.5, 0.5) * r, WAX, at(p[1] * r, h * 0.5 - p[3] * r * 0.5, -p[2] * r), UP, { clear = 0.05, name = i })
		end
		add("Pool", BLOCK, v(2.3, 0.35, 2.3) * r, WAX, at(0, h * 0.5, 0), CFrame.identity)
	end,
}

-- A tall hat, a long pole and the lamp at the end. (The lamp is the server's.)
looks.lampwright = {
	gait = "strut",
	strike = 12,
	parts = function(r, h, add)
		add("Brim", ROD, v(0.14, 2.3, 2.3) * r, "3a2f2a", at(0, h * 0.46, 0), UP)
		add("Hat", ROD, v(1.35, 1.3, 1.3) * r, "3a2f2a", at(0, h * 0.46 + r * 0.7, 0), UP)
		add("Band", ROD, v(0.24, 1.36, 1.36) * r, "b5803f", at(0, h * 0.46 + r * 0.2, 0), UP)
		add("Pole", ROD, v(h * 1.15 / r, 0.16, 0.16) * r, WOOD, at(r * 0.98, h * 0.02, -r * 0.4), UP)
		add("Hook", BLOCK, v(0.14, 0.14, 0.7) * r, WOOD, at(r * 0.98, h * 0.55, -r * 0.7), CFrame.identity)
		add("Coat", WEDGE, v(1.9, 1.5, 0.7) * r, "5a4636", at(0, -h * 0.28, r * 0.95), turn(0, 180, 0))
	end,
}

-- An open book page, folded down the middle, flapping.
looks.pages = {
	gait = "flutter",
	strike = 0,
	parts = function(r, _h, add)
		for _, side in { -1, 1 } do
			add("Leaf", BLOCK, v(2.3, 0.1, 2.7) * r, "f3ecd8", at(0, 0, 0), at(side * r * 1.15, 0, 0), { move = "flap", side = side })
			add(
				"Lines",
				BLOCK,
				v(1.5, 0.12, 1.7) * r,
				"8a7f74",
				at(0, 0, 0),
				at(side * r * 1.15, 0.01, 0),
				{ move = "flap", side = side, clear = 0.35 }
			)
		end
	end,
}

-- A clerk with a quill as long as itself.
looks.scrivener = {
	gait = "strut",
	strike = -12,
	parts = function(r, h, add)
		add(
			"Quill",
			WEDGE,
			v(0.12, 3.6, 0.95) * r,
			"f0ece0",
			at(r * 1.15, h * 0.05, -r * 0.4) * turn(24, 0, -12),
			at(0, r * 0.8, 0),
			{ move = "arms", side = 0 }
		)
		add(
			"Nib",
			BLOCK,
			v(0.16, 0.7, 0.16) * r,
			"2b2a3a",
			at(r * 1.15, h * 0.05, -r * 0.4) * turn(24, 0, -12),
			at(0, -r * 1.3, 0),
			{ move = "arms", side = 0 }
		)
		add("Ledger", BLOCK, v(1.5, 0.2, 1.1) * r, "7a3f3a", at(-r * 0.2, -h * 0.08, -r * 1.25) * turn(24, 0, 0), CFrame.identity)
		add(
			"Paper",
			BLOCK,
			v(1.3, 0.12, 0.95) * r,
			"f3ecd8",
			at(-r * 0.2, -h * 0.08 + r * 0.14, -r * 1.25) * turn(24, 0, 0),
			CFrame.identity
		)
		add("Cap", BLOCK, v(2.1, 0.16, 2.1) * r, "2b2a3a", at(0, h * 0.53, 0) * turn(0, 45, 0), CFrame.identity)
		add("Tassel", ROD, v(0.8, 0.14, 0.14) * r, "d8b64a", at(-r * 1.2, h * 0.5, 0), at(0, -r * 0.4, 0) * UP, { move = "swing" })
	end,
}

-- Not a creature so much as a crystal: shards hang about it, turning.
looks.prism = {
	gait = "hover",
	strike = 0,
	parts = function(r, h, add)
		add("Point", WEDGE, v(1.1, 1.3, 0.6) * r, nil, at(0, h * 0.5 + r * 0.55, -r * 0.3), CFrame.identity, { clear = 0.2 })
		add("Point", WEDGE, v(1.1, 1.3, 0.6) * r, nil, at(0, h * 0.5 + r * 0.55, r * 0.3), turn(0, 180, 0), { clear = 0.2, shade = 0.15 })
		for i = 0, 3 do
			add(
				"Shard",
				BLOCK,
				v(0.34, 1.25, 0.34) * r,
				"e8f8ff",
				at(0, (i % 2 - 0.5) * h * 0.4, 0) * turn(0, i * 90, 0),
				at(r * 1.65, 0, 0) * turn(18, 45, 18),
				{
					move = "spin",
					rate = 1.1,
					clear = 0.15,
				}
			)
		end
	end,
}

-- Slag: lumps stuck on anyhow, with the heat showing in a crack.
looks.clinker = {
	gait = "stomp",
	strike = -18,
	parts = function(r, h, add)
		add(
			"Lump",
			BLOCK,
			v(1.15, 1.05, 1.1) * r,
			nil,
			at(-r * 0.75, h * 0.42, r * 0.2) * turn(20, 30, 15),
			CFrame.identity,
			{ shade = 0.3, clear = 0 }
		)
		add(
			"Lump",
			BLOCK,
			v(0.9, 0.85, 0.95) * r,
			nil,
			at(r * 0.85, h * 0.2, -r * 0.35) * turn(-15, 50, 25),
			CFrame.identity,
			{ shade = 0.45, clear = 0 }
		)
		add(
			"Lump",
			BLOCK,
			v(1.0, 0.75, 1.0) * r,
			nil,
			at(r * 0.55, -h * 0.35, r * 0.7) * turn(35, 10, -20),
			CFrame.identity,
			{ shade = 0.35, clear = 0 }
		)
		add(
			"Lump",
			BLOCK,
			v(0.7, 1.05, 0.7) * r,
			nil,
			at(r * 0.35, h * 0.62, r * 0.25) * turn(12, 60, -22),
			CFrame.identity,
			{ shade = 0.5, clear = 0 }
		)
		add(
			"Crack",
			BLOCK,
			v(0.2, h * 0.75 / r, 0.12) * r,
			"ff7a36",
			at(-r * 0.15, 0, -r * 0.98) * turn(0, 0, 24),
			CFrame.identity,
			{ glow = true, move = "beat", amount = 0.03 }
		)
	end,
}

-- A pair of bellows walking on its handles, nozzle first.
looks.bellows = {
	gait = "waddle",
	strike = 16,
	parts = function(r, h, add)
		add("Nozzle", ROD, v(1.5, 0.55, 0.55) * r, "b08a4a", at(0, 0, -r * 0.9), at(0, 0, -r * 0.7) * FORTH, { metal = true })
		add("Mouth", ROD, v(0.25, 0.95, 0.95) * r, "b08a4a", at(0, 0, -r * 2.3), FORTH, { metal = true })
		for i = 0, 1 do
			add(
				"Fold",
				BLOCK,
				v(2.5, 0.22, 2.4) * r,
				"4e3524",
				at(0, (i - 0.5) * h * 0.5, 0),
				CFrame.identity,
				{ move = "beat", side = i * 2 - 1, amount = 0.16 }
			)
		end
		for _, side in { -1, 1 } do
			add(
				"Handle",
				BLOCK,
				v(0.3, 0.26, 1.5) * r,
				WOOD,
				at(0, side * h * 0.42, r * 0.9),
				at(0, 0, r * 0.7),
				{ move = "jaw", side = side, amount = 0.8 }
			)
		end
	end,
}

-- A flame that got up and ran.
looks.cinderling = {
	gait = "gallop",
	strike = 0,
	parts = function(r, _h, add)
		for i, p in { { 0, 1.9, 0.2, "ffcf5a" }, { -0.55, 1.25, 0.1, "ff8a3c" }, { 0.55, 1.35, 0.25, "ff8a3c" } } do
			add(
				"Tongue",
				WEDGE,
				v(0.4, p[2] :: number, 0.7) * r,
				p[4],
				at((p[1] :: number) * r, r * 0.5, (p[3] :: number) * r),
				turn(-8, 180, (p[1] :: number) * -30) * at(0, r * 0.7, 0),
				{
					move = "flame",
					glow = true,
					clear = 0.1,
					side = i,
				}
			)
		end
		for _, side in { -1, 1 } do
			add(
				"Foot",
				BLOCK,
				v(0.34, 0.7, 0.4) * r,
				WICK,
				at(side * r * 0.45, -r * 0.6, 0),
				at(0, -r * 0.3, 0),
				{ move = "step", side = side }
			)
		end
	end,
}

-- A gear on its side; the teeth go round.
looks.cog = {
	gait = "wind",
	strike = 0,
	parts = function(r, h, add)
		for i = 0, 2 do
			add(
				"Teeth",
				BLOCK,
				v(3.1, h * 0.55 / r, 0.55) * r,
				"8a6a34",
				at(0, 0, 0) * turn(0, i * 60, 0),
				CFrame.identity,
				{ move = "spin", rate = 1.6, metal = true }
			)
		end
		add("Axle", ROD, v(1.0, 0.6, 0.6) * r, "5b4524", at(0, h * 0.4, 0), UP, { metal = true })
		add(
			"Key",
			BLOCK,
			v(1.1, 0.5, 0.2) * r,
			"e2c06a",
			at(0, h * 0.4 + r * 0.7, 0),
			CFrame.identity,
			{ move = "spin", rate = -4, metal = true }
		)
	end,
}

-- A bell that walks: yoke, shoulders, a wide lip and the clapper under it.
looks.chime = {
	gait = "strut",
	strike = 20,
	parts = function(r, h, add)
		add("Lip", ROD, v(0.42, 2.7, 2.7) * r, "a07c34", at(0, -h * 0.32, 0), UP, { metal = true })
		add("Waist", ROD, v(0.5, 2.15, 2.15) * r, "c9a03f", at(0, -h * 0.14, 0), UP, { metal = true })
		add("Yoke", BLOCK, v(2.0, 0.36, 0.5) * r, WOOD, at(0, h * 0.56, 0), CFrame.identity)
		add("Ring", BLOCK, v(0.4, 0.7, 0.3) * r, "a07c34", at(0, h * 0.5, 0), CFrame.identity, { metal = true })
		add(
			"Clapper",
			BALL,
			v(0.8, 0.8, 0.8) * r,
			"5b4524",
			at(0, 0, 0),
			at(0, -h * 0.47, 0),
			{ move = "hang", amount = 0.3, metal = true }
		)
	end,
}

-- The foes that wake in the tower ------------------------------------------------------------

-- A porter behind a door (the door is the server's: it stops spells).
looks.doorkeeper = {
	gait = "stomp",
	strike = -16,
	parts = function(r, h, add)
		add("Cap", ROD, v(0.45, 1.75, 1.75) * r, "39485a", at(0, h * 0.5 + r * 0.2, 0), UP)
		add("Peak", BLOCK, v(1.3, 0.14, 0.8) * r, "1f2731", at(0, h * 0.5 + r * 0.1, -r * 0.95), CFrame.identity)
	end,
}

-- Hooded and low, all legs (the sack is the server's: it swells).
looks.pilferer = {
	gait = "scuttle",
	strike = 0,
	parts = function(r, _h, add)
		add("Hood", BALL, v(2.1, 1.5, 2.1) * r, "3e4a34", at(0, r * 0.55, r * 0.22), CFrame.identity, { round = true })
		add("Tip", WEDGE, v(0.7, 0.9, 1.3) * r, "3e4a34", at(0, r * 1.15, r * 0.9), turn(35, 180, 0))
		add("Scarf", BLOCK, v(1.9, 0.34, 1.7) * r, "b0503f", at(0, -r * 0.28, -r * 0.22), CFrame.identity)
		for _, side in { -1, 1 } do
			add(
				"Leg",
				BLOCK,
				v(0.32, 0.95, 0.36) * r,
				"2f3529",
				at(side * r * 0.5, -r * 0.5, 0),
				at(0, -r * 0.42, 0),
				{ move = "step", side = side, amount = 1.5 }
			)
		end
	end,
}

-- A seamstress: a needle as long as she is and a spool on her back.
looks.mender = {
	gait = "glide",
	strike = 10,
	parts = function(r, h, add)
		add(
			"Needle",
			ROD,
			v(h * 1.15 / r, 0.14, 0.14) * r,
			"dfe6ea",
			at(r * 1.25, 0, -r * 0.3) * turn(-12, 0, -8),
			UP,
			{ move = "swing", metal = true }
		)
		add("Spool", ROD, v(1.35, 1.0, 1.0) * r, "ff8fa6", at(0, h * 0.12, r * 1.15), CFrame.identity)
		for _, side in { -1, 1 } do
			add("Rim", ROD, v(0.2, 1.45, 1.45) * r, WOOD, at(side * r * 0.75, h * 0.12, r * 1.15), CFrame.identity)
		end
		add("Bonnet", BALL, v(2.2, 1.3, 2.1) * r, BONE, at(0, h * 0.47, r * 0.15), CFrame.identity, { round = true })
		add("Skirt", ROD, v(h * 0.3 / r, 2.5, 2.5) * r, "a8677a", at(0, -h * 0.36, 0), UP)
	end,
}

-- A keg on two feet, its fuse already lit.
looks.kegling = {
	gait = "waddle",
	strike = 0,
	parts = function(r, _h, add)
		for _, side in { -1, 1 } do
			add("Hoop", ROD, v(0.24, 1.95, 1.95) * r, IRON, at(0, side * r * 0.5, 0), UP, { metal = true })
			add(
				"Foot",
				BLOCK,
				v(0.5, 0.5, 0.8) * r,
				"3a2a1c",
				at(side * r * 0.5, -r * 0.7, 0),
				at(0, -r * 0.1, -r * 0.1),
				{ move = "step", side = side }
			)
		end
		add("Fuse", ROD, v(0.8, 0.16, 0.16) * r, WICK, at(0, r * 1.3, 0) * turn(0, 0, 14), UP)
		add(
			"Spark",
			BALL,
			v(0.46, 0.6, 0.46) * r,
			FIRE,
			at(-r * 0.12, r * 1.72, 0),
			CFrame.identity,
			{ move = "flame", glow = true, round = true }
		)
	end,
}

-- A spyglass on three legs, with one red eye at the end of it.
looks.sighter = {
	gait = "strut",
	strike = 0,
	parts = function(r, h, add)
		add("Barrel", ROD, v(2.6, 1.1, 1.1) * r, "5a4636", at(0, h * 0.3, -r * 0.9), FORTH, { metal = true })
		add("Bell", ROD, v(0.5, 1.7, 1.7) * r, "c9a03f", at(0, h * 0.3, -r * 2.1), FORTH, { metal = true })
		add("Eye", BALL, v(1.15, 1.15, 0.6) * r, "ff5a45", at(0, h * 0.3, -r * 2.3), CFrame.identity, { glow = true, round = true })
		for i = 0, 2 do
			add(
				"Leg",
				BLOCK,
				v(0.22, h * 0.62 / r, 0.22) * r,
				IRON,
				at(0, -h * 0.05, 0) * turn(0, i * 120, 0) * turn(36, 0, 0),
				at(0, -h * 0.2, 0),
				{ move = "step", side = if i == 0 then 1 else -1, amount = 0.35, metal = true }
			)
		end
	end,
}

-- A chest that was never a chest: the lid is its jaw.
looks.mimic = {
	gait = "hop",
	strike = 18,
	parts = function(r, h, add)
		add(
			"Lid",
			BLOCK,
			v(2.15, 0.55, 2.15) * r,
			"6b4522",
			at(0, h * 0.5, r * 1.0),
			at(0, r * 0.32, -r * 1.05),
			{ move = "jaw", side = 1, amount = 1.3 }
		)
		add(
			"Teeth",
			BLOCK,
			v(1.8, 0.28, 0.16) * r,
			BONE,
			at(0, h * 0.5, r * 1.0),
			at(0, 0, -r * 2.02),
			{ move = "jaw", side = 1, amount = 1.3 }
		)
		add("Under", BLOCK, v(1.8, 0.28, 0.16) * r, BONE, at(0, h * 0.5 + r * 0.05, -r * 0.92), CFrame.identity)
		add(
			"Tongue",
			BLOCK,
			v(0.7, 0.16, 1.5) * r,
			"d9596a",
			at(0, h * 0.42, -r * 0.9) * turn(-24, 0, 0),
			at(0, 0, -r * 0.6),
			{ move = "tail", amount = 1.2 }
		)
		add("Band", BLOCK, v(2.0, 0.3, 2.0) * r, "e0b050", at(0, -h * 0.2, 0), CFrame.identity, { metal = true })
		add("Lock", BLOCK, v(0.5, 0.6, 0.2) * r, "e0b050", at(0, h * 0.12, -r * 1.02), CFrame.identity, { metal = true })
	end,
}

-- Mostly mouth; the rod over it ends in a light (the lure).
looks.angler = {
	gait = "slither",
	strike = 12,
	parts = function(r, h, add)
		add(
			"Jaw",
			BLOCK,
			v(1.9, 0.3, 1.1) * r,
			"2b4a50",
			at(0, -h * 0.15, -r * 0.5),
			at(0, -r * 0.05, -r * 0.6),
			{ move = "jaw", side = -1 }
		)
		add("Teeth", BLOCK, v(1.7, 0.34, 0.12) * r, BONE, at(0, h * 0.02, -r * 1.12), CFrame.identity)
		add(
			"Rod",
			ROD,
			v(1.9, 0.14, 0.14) * r,
			"2b4a50",
			at(0, h * 0.45, -r * 0.1) * turn(-38, 0, 0),
			UP * at(r * 0.9, 0, 0),
			{ move = "swing", amount = 0.4 }
		)
		for _, side in { -1, 1 } do
			add(
				"Fin",
				WEDGE,
				v(0.16, 0.9, 1.2) * r,
				"2f5a62",
				at(side * r * 1.05, 0, r * 0.1) * turn(0, side * 40, side * 60),
				CFrame.identity,
				{ move = "swing", side = side, amount = 2 }
			)
		end
		add("Tail", WEDGE, v(0.2, 1.3, 1.4) * r, "2f5a62", at(0, h * 0.1, r * 0.95), at(0, 0, r * 0.6), { move = "tail", amount = 1.4 })
	end,
}

-- A metronome that has got up.
looks.tocker = {
	gait = "wind",
	strike = 0,
	parts = function(r, h, add)
		add("Case", WEDGE, v(1.9, h * 1.02 / r, 0.9) * r, "6b4a2c", at(0, 0, r * 0.75), CFrame.identity)
		add("Foot", BLOCK, v(2.5, 0.45, 2.4) * r, "4a3320", at(0, -h * 0.5 + r * 0.22, r * 0.1), CFrame.identity)
		add(
			"Arm",
			BLOCK,
			v(0.16, h * 0.95 / r, 0.12) * r,
			"e8d28a",
			at(0, -h * 0.25, -r * 1.0),
			at(0, h * 0.45, 0),
			{ move = "hang", amount = 0.42, metal = true }
		)
		add(
			"Weight",
			BLOCK,
			v(0.62, 0.5, 0.3) * r,
			"c9803f",
			at(0, -h * 0.25, -r * 1.0),
			at(0, h * 0.72, 0),
			{ move = "hang", amount = 0.42, metal = true }
		)
		add("Key", BLOCK, v(0.2, 0.55, 1.0) * r, "e2c06a", at(r * 1.1, -h * 0.1, r * 0.2), CFrame.identity, { metal = true })
	end,
}

-- A Keeper's outline: hat, cloak and an open book. Someone climbed before you.
looks.shade = {
	gait = "glide",
	strike = 8,
	parts = function(r, h, add)
		add("Brim", ROD, v(0.18, 2.9, 2.9) * r, "2c2748", at(0, h * 0.46, 0) * turn(-8, 0, 5), UP)
		add("Crown", WEDGE, v(1.1, 1.7, 1.3) * r, "2c2748", at(0, h * 0.46 + r * 0.9, r * 0.1), turn(0, 180, 0))
		add(
			"Cloak",
			WEDGE,
			v(2.1, h * 0.95 / r, 1.4) * r,
			"3a3360",
			at(0, h * 0.1, r * 0.6),
			at(0, -h * 0.12, r * 0.35),
			{ move = "tail", amount = 0.35 }
		)
		for _, side in { -1, 1 } do
			add(
				"Page",
				BLOCK,
				v(0.95, 0.12, 1.15) * r,
				BONE,
				at(side * r * 0.46, h * 0.02, -r * 1.35) * turn(18, 0, side * 16),
				CFrame.identity,
				{ glow = true }
			)
		end
		add("Eyes", BLOCK, v(0.95, 0.16, 0.1) * r, "fff0c6", at(0, h * 0.13, -r * 0.95), CFrame.identity, { glow = true })
	end,
}

-- A small sun that has fallen flat; its rays turn.
looks.sunspot = {
	gait = "still",
	strike = 0,
	parts = function(r, h, add)
		for i = 0, 3 do
			add(
				"Ray",
				BLOCK,
				v(4.4, h * 0.3 / r, 0.42) * r,
				if i % 2 == 0 then "ffd27a" else "ff7a2a",
				at(0, -h * 0.25, 0) * turn(0, i * 45, 0),
				CFrame.identity,
				{ move = "spin", rate = if i % 2 == 0 then 0.8 else -0.6, glow = true }
			)
		end
		add("Heart", BALL, v(1.5, h * 0.9 / r, 1.5) * r, "fff0c6", at(0, h * 0.3, 0), CFrame.identity, { glow = true, round = true })
	end,
}

-- The Angler's light, bobbing on its line.
looks.lure = {
	gait = "hover",
	strike = 0,
	parts = function(r, _h, add)
		add("Line", ROD, v(2.4, 0.16, 0.16) * r, "2b4a50", at(0, r * 1.9, 0), UP)
	end,
}

-- The bosses of the floors' second versions. There is only ever one of
-- each, so they may have twice as many parts.
FoeLooks.MOST_BOSS = 14

-- A hoarder in a tall hat, a lens over one eye and jars at his belt. (The
-- great jar on his back fills up, so the server hangs that.)
looks.collector = {
	gait = "stomp",
	strike = -14,
	parts = function(r, h, add)
		add("Brim", ROD, v(0.2, 2.7, 2.7) * r, "2f2838", at(0, h * 0.5 + r * 0.05, 0) * turn(0, 0, 4), UP)
		add("Crown", ROD, v(1.25, 1.6, 1.6) * r, "3a3146", at(0, h * 0.5 + r * 0.7, 0) * turn(0, 0, 4), UP)
		add("Band", ROD, v(0.24, 1.68, 1.68) * r, "c9a04a", at(0, h * 0.5 + r * 0.26, 0) * turn(0, 0, 4), UP)
		add("Lens", ROD, v(0.24, 0.78, 0.78) * r, "ffe3a0", at(r * 0.36, h * 0.16, -r * 1.0), FORTH, { glow = true })
		add("Rim", ROD, v(0.16, 0.98, 0.98) * r, "c9a04a", at(r * 0.36, h * 0.16, -r * 0.98), FORTH, { metal = true })
		add("Apron", BLOCK, v(1.6, h * 0.42 / r, 0.16) * r, "5a4a3a", at(0, -h * 0.24, -r * 1.02), CFrame.identity)
		for i, side in { -1, 0, 1 } do
			add(
				"BeltJar",
				BLOCK,
				v(0.42, 0.55, 0.42) * r,
				({ "c9b0ff", "ffd98a", "9fd8ff" })[i],
				at(side * r * 0.62, -h * 0.12, -r * 1.25),
				at(0, -r * 0.2, 0),
				{ glow = true, move = "hang", amount = 0.12 }
			)
		end
		for _, side in { -1, 1 } do
			add(
				"Arm",
				BLOCK,
				v(0.5, 1.9, 0.5) * r,
				"4a4058",
				at(side * r * 1.2, h * 0.2, -r * 0.1),
				at(0, -r * 0.8, 0),
				{ move = "arms", side = side }
			)
			add(
				"Boot",
				BLOCK,
				v(0.75, 0.5, 1.1) * r,
				"2a2028",
				at(side * r * 0.5, -h * 0.5 + r * 0.25, -r * 0.1),
				at(0, 0, -r * 0.15),
				{ move = "step", side = side, amount = 0.5 }
			)
		end
	end,
}

-- An old brass suit: a round helmet with one lit window, and lead boots.
looks.diver = {
	gait = "drag",
	strike = 12,
	parts = function(r, h, add)
		add("Helmet", BALL, v(2.1, 2.1, 2.1) * r, "c99a3e", at(0, h * 0.5 + r * 0.45, 0), CFrame.identity, { metal = true })
		add("Window", ROD, v(0.3, 1.1, 1.1) * r, "bff5e6", at(0, h * 0.5 + r * 0.5, -r * 0.98), FORTH, { glow = true })
		add("Frame", ROD, v(0.24, 1.4, 1.4) * r, "7d5c22", at(0, h * 0.5 + r * 0.5, -r * 0.93), FORTH, { metal = true })
		add("Collar", ROD, v(0.4, 2.7, 2.7) * r, "8a6a2c", at(0, h * 0.5 - r * 0.35, 0), UP, { metal = true })
		add("Weight", BLOCK, v(1.1, 0.8, 0.4) * r, "4b4f55", at(0, h * 0.12, -r * 1.0), CFrame.identity, { metal = true })
		add("Belt", ROD, v(0.35, 2.05, 2.05) * r, "4a3524", at(0, -h * 0.12, 0), UP)
		add("Valve", ROD, v(0.5, 0.6, 0.6) * r, "e0b860", at(0, h * 0.5 + r * 0.6, r * 1.05), FORTH, { metal = true })
		for _, side in { -1, 1 } do
			add(
				"Arm",
				BLOCK,
				v(0.62, 2.0, 0.62) * r,
				"8f7a4c",
				at(side * r * 1.25, h * 0.28, 0),
				at(0, -r * 0.85, 0),
				{ move = "arms", side = side, amount = 0.7 }
			)
			add(
				"Boot",
				BLOCK,
				v(0.95, 0.8, 1.4) * r,
				"4b4f55",
				at(side * r * 0.58, -h * 0.5 + r * 0.4, 0),
				at(0, 0, -r * 0.2),
				{ move = "step", side = side, metal = true, amount = 0.5 }
			)
		end
		add(
			"Harpoon",
			ROD,
			v(4.6, 0.2, 0.2) * r,
			"d8d8d0",
			at(r * 1.3, h * 0.05, -r * 0.6),
			FORTH,
			{ metal = true, move = "swing", amount = 0.3 }
		)
	end,
}
looks.coupling = {
	gait = "still",
	strike = 0,
	still = true,
	parts = function(r, h, add)
		add("Flange", ROD, v(0.4, 2.8, 2.8) * r, "7d5c22", at(0, -h * 0.5 + r * 0.2, 0), UP, { metal = true })
		add("Wheel", ROD, v(0.24, 2.4, 2.4) * r, "c8493a", at(0, h * 0.5 + r * 0.3, 0), UP, { metal = true, move = "spin", rate = 0.6 })
		add("Spoke", BLOCK, v(2.7, 0.3, 0.3) * r, "8a2f24", at(0, h * 0.5 + r * 0.34, 0), CFrame.identity, { move = "spin", rate = 0.6 })
	end,
}

-- A great deer burnt black, with fire still in its antlers.
looks.stag = {
	gait = "gallop",
	strike = -24,
	parts = function(r, h, add)
		add("Hind", BALL, v(1.7, 1.6, 1.9) * r, "4a413b", at(0, h * 0.02, r * 1.0), CFrame.identity, { round = true })
		add("Neck", BLOCK, v(0.8, 1.5, 0.8) * r, "4a413b", at(0, h * 0.35, -r * 0.75) * turn(-34, 0, 0), at(0, r * 0.4, 0))
		add("Head", BLOCK, v(0.75, 0.7, 1.3) * r, "3a322d", at(0, h * 0.5 + r * 0.7, -r * 1.35), at(0, 0, -r * 0.25))
		add("Eyes", BLOCK, v(0.82, 0.16, 0.2) * r, "ffb14a", at(0, h * 0.5 + r * 0.82, -r * 1.55), CFrame.identity, { glow = true })
		for _, side in { -1, 1 } do
			add(
				"Antler",
				BLOCK,
				v(0.2, 1.5, 0.2) * r,
				"2a231f",
				at(side * r * 0.3, h * 0.5 + r * 0.95, -r * 1.2) * turn(30, 0, side * -48),
				at(0, r * 0.7, 0)
			)
			add(
				"Tine",
				WEDGE,
				v(0.18, 0.8, 0.4) * r,
				"ff8a3a",
				at(side * r * 0.8, h * 0.5 + r * 1.3, -r * 1.1) * turn(-26, 0, side * 6),
				at(0, r * 0.3, 0),
				{ glow = true, move = "flame", side = side }
			)
			add(
				"Tip",
				WEDGE,
				v(0.18, 0.95, 0.4) * r,
				"ffc05a",
				at(side * r * 1.35, h * 0.5 + r * 1.75, -r * 0.8) * turn(10, 0, side * -24),
				at(0, r * 0.35, 0),
				{ glow = true, move = "flame", side = side }
			)
			for _, back in { -1, 1 } do
				add(
					"Leg",
					BLOCK,
					v(0.32, 1.7, 0.36) * r,
					"2f2723",
					at(side * r * 0.5, -h * 0.18, back * r * 0.85 + r * 0.1),
					at(0, -r * 0.35, 0),
					{ move = "step", side = side * back }
				)
			end
		end
	end,
}

-- A long coat, a flat hat and a spade.
looks.gravedigger = {
	gait = "waddle",
	strike = -18,
	parts = function(r, h, add)
		add("Brim", ROD, v(0.16, 3.0, 3.0) * r, "23242e", at(0, h * 0.44, 0) * turn(-7, 0, 0), UP)
		add("Hat", ROD, v(0.8, 1.5, 1.5) * r, "2b2c38", at(0, h * 0.44 + r * 0.4, 0) * turn(-7, 0, 0), UP)
		add("Eyes", BLOCK, v(1.0, 0.16, 0.12) * r, "c6d0ff", at(0, h * 0.3, -r * 0.98), CFrame.identity, { glow = true })
		add("Scarf", ROD, v(0.5, 1.95, 1.95) * r, "5d4a63", at(0, h * 0.17, 0), UP)
		add(
			"Coat",
			WEDGE,
			v(2.2, h * 0.72 / r, 1.2) * r,
			"34364a",
			at(0, h * 0.12, r * 0.6),
			at(0, -h * 0.24, r * 0.35),
			{ move = "tail", amount = 0.3 }
		)
		for _, side in { -1, 1 } do
			add(
				"Arm",
				BLOCK,
				v(0.46, 1.9, 0.46) * r,
				"3a3c50",
				at(side * r * 1.1, h * 0.16, -r * 0.1),
				at(0, -r * 0.75, -r * 0.1),
				{ move = "arms", side = side, amount = 0.9 }
			)
		end
		add(
			"Shaft",
			ROD,
			v(4.4, 0.2, 0.2) * r,
			"7a5230",
			at(r * 1.25, h * 0.02, -r * 0.7) * turn(0, 0, 8),
			UP,
			{ move = "swing", amount = 0.6 }
		)
		add(
			"Spade",
			BLOCK,
			v(1.1, 1.3, 0.16) * r,
			"a8b0bc",
			at(r * 1.25, h * 0.02, -r * 0.7) * turn(0, 0, 8),
			at(0, r * 2.6, 0),
			{ move = "swing", amount = 0.6, metal = true }
		)
	end,
}
looks.grave = {
	gait = "still",
	strike = 0,
	still = true,
	parts = function(r, h, add)
		add("Hole", ROD, v(0.12, 1.5, 1.5) * r, "050507", at(0, h * 0.5 + 0.05, -r * 0.1), UP)
		add("Stone", BLOCK, v(1.1, 1.5, 0.28) * r, "7c7f8e", at(0, h * 0.5 + r * 0.45, r * 0.95) * turn(9, 0, 4), CFrame.identity)
		add("Cross", BLOCK, v(0.7, 0.14, 0.32) * r, "4a4c58", at(0, h * 0.5 + r * 0.7, r * 0.93) * turn(9, 0, 4), CFrame.identity)
	end,
}

-- A walking page of type: loose sheets, a visor and a stamp for a hand.
looks.misprint = {
	gait = "glide",
	strike = -16,
	parts = function(r, h, add)
		for i, lean in { -9, 5, -3 } do
			add(
				"Sheet",
				BLOCK,
				v(1.9 - i * 0.1, h * 0.34 / r, 0.1) * r,
				if i == 2 then "d8cbb0" else BONE,
				at(0, h * (0.3 - i * 0.2), -r * 1.02) * turn(-6, 0, lean),
				CFrame.identity
			)
			add("Line", BLOCK, v(1.3, 0.14, 0.06) * r, "2a1f3a", at(0, h * (0.34 - i * 0.2), -r * 1.1) * turn(-6, 0, lean), CFrame.identity)
		end
		add("Visor", ROD, v(0.14, 2.5, 2.5) * r, "3f7a5c", at(0, h * 0.45, -r * 0.35) * turn(-10, 0, 0), UP, { clear = 0.15 })
		add("Eyes", BLOCK, v(1.0, 0.18, 0.12) * r, "e9d8ff", at(0, h * 0.36, -r * 1.0), CFrame.identity, { glow = true })
		add("Quill", WEDGE, v(0.16, 2.0, 0.6) * r, BONE, at(r * 0.75, h * 0.5 + r * 0.6, r * 0.2) * turn(18, 0, -16), CFrame.identity)
		add(
			"Tail",
			WEDGE,
			v(1.9, h * 0.6 / r, 1.1) * r,
			"3a2e4a",
			at(0, 0, r * 0.6),
			at(0, -h * 0.18, r * 0.35),
			{ move = "tail", amount = 0.35 }
		)
		for _, side in { -1, 1 } do
			add(
				"Arm",
				BLOCK,
				v(0.36, 1.9, 0.36) * r,
				"4a3c60",
				at(side * r * 1.1, h * 0.22, -r * 0.1),
				at(0, -r * 0.8, 0),
				{ move = "arms", side = side }
			)
		end
		add(
			"Stamp",
			BLOCK,
			v(0.95, 0.55, 0.95) * r,
			"8a3a34",
			at(r * 1.1, h * 0.22, -r * 0.1),
			at(0, -r * 1.95, 0),
			{ move = "arms", side = 1 }
		)
	end,
}

-- The Glassblower and her reflections: the same woman, but in the glass she
-- has her pipe in the other hand.
local function glassblower(hand: number, glass: boolean)
	return function(r, h, add)
		local clear = if glass then 0.35 else 0
		add("Hair", BALL, v(1.5, 1.4, 1.5) * r, if glass then "f4dcd2" else "7a3f34", at(0, h * 0.5 + r * 0.3, r * 0.1), CFrame.identity, {
			round = true,
			clear = clear,
		})
		add("Bun", BALL, v(0.8, 0.8, 0.8) * r, if glass then "f4dcd2" else "8f4c3c", at(0, h * 0.5 + r * 1.05, r * 0.3), CFrame.identity, {
			round = true,
			clear = clear,
		})
		add("Goggles", ROD, v(0.24, 0.55, 0.55) * r, "ffd27a", at(-r * 0.34, h * 0.34, -r * 0.98), FORTH, { glow = true })
		add("Goggles", ROD, v(0.24, 0.55, 0.55) * r, "ffd27a", at(r * 0.34, h * 0.34, -r * 0.98), FORTH, { glow = true })
		add(
			"Apron",
			BLOCK,
			v(1.6, h * 0.5 / r, 0.14) * r,
			if glass then "e8d0c8" else "5a3a32",
			at(0, -h * 0.16, -r * 1.02),
			CFrame.identity,
			{
				clear = clear,
			}
		)
		add(
			"Skirt",
			WEDGE,
			v(2.2, h * 0.5 / r, 1.1) * r,
			if glass then "f0d8d0" else "8f5648",
			at(0, -h * 0.05, r * 0.55),
			at(0, -h * 0.18, r * 0.35),
			{ move = "tail", amount = 0.25, clear = clear }
		)
		for _, side in { -1, 1 } do
			add(
				"Arm",
				BLOCK,
				v(0.42, 1.8, 0.42) * r,
				if glass then "f4dcd2" else "c98a78",
				at(side * r * 1.12, h * 0.2, -r * 0.1),
				at(0, -r * 0.75, 0),
				{ move = "arms", side = side, amount = 0.8, clear = clear }
			)
		end
		-- Facing the way she does, her right is +X.
		add("Pipe", ROD, v(3.4, 0.2, 0.2) * r, "4a4a50", at(hand * r * 1.15, h * 0.12, -r * 1.2) * turn(14, 0, 0), FORTH, { metal = true })
		add(
			"Gather",
			BALL,
			v(0.95, 0.95, 0.95) * r,
			"ffb070",
			at(hand * r * 1.15, h * 0.12, -r * 1.2) * turn(14, 0, 0),
			at(0, 0, -r * 1.9),
			{
				glow = true,
				move = "beat",
				amount = 0.6,
			}
		)
	end
end
looks.glassblower = { gait = "waddle", strike = -14, parts = glassblower(1, false) }
looks.reflection = { gait = "waddle", strike = -14, parts = glassblower(-1, true) }
-- The Theatre ----------------------------------------------------------------------------

-- A jointed puppet: a round wooden head, a painted jacket, limbs that swing
-- a moment after it does. Its strings are the server's (Kinds/Stage).
looks.marionette = {
	gait = "dangle",
	strike = -22,
	parts = function(r, h, add)
		add("Head", BALL, v(1.5, 1.5, 1.5) * r, "e0b484", at(0, h * 0.5 + r * 0.55, 0), CFrame.identity, { round = true })
		add("Hat", WEDGE, v(1.1, 1.3, 1.1) * r, "b8453c", at(0, h * 0.5 + r * 1.65, 0) * turn(0, 0, 8), CFrame.identity)
		for _, side in { -1, 1 } do
			add(
				"Arm",
				BLOCK,
				v(0.36, 1.9, 0.36) * r,
				"b8453c",
				at(side * r * 1.05, h * 0.36, 0) * turn(0, 0, side * 24),
				at(0, -r * 0.85, 0),
				{ move = "swing", side = side }
			)
			add(
				"Leg",
				BLOCK,
				v(0.42, 1.5, 0.42) * r,
				"4a5a7a",
				at(side * r * 0.45, -h * 0.34, 0),
				at(0, -r * 0.6, 0),
				{ move = "step", side = side }
			)
		end
	end,
}

-- Somebody in a hood, half out of a box, with the book of the play.
looks.prompter = {
	gait = "strut",
	strike = 10,
	parts = function(r, h, add)
		add("Shell", BALL, v(2.6, 2.3, 1.5) * r, "e8c878", at(0, h * 0.26, r * 0.75), CFrame.identity, { round = true })
		add("Rim", BLOCK, v(2.5, 0.22, 0.3) * r, "b08a3c", at(0, h * 0.02, r * 0.35), CFrame.identity)
		add("Script", BLOCK, v(1.7, 0.16, 1.2) * r, BONE, at(0, -h * 0.02, -r * 1.25) * turn(28, 0, 0), CFrame.identity)
		add("Spine", BLOCK, v(0.18, 0.24, 1.3) * r, "b8453c", at(0, -h * 0.02 + r * 0.05, -r * 1.25) * turn(28, 0, 0), CFrame.identity)
		add("Candle", ROD, v(0.8, 0.26, 0.26) * r, WAX, at(r * 1.1, h * 0.16, -r * 0.7), UP)
		add(
			"Flame",
			WEDGE,
			v(0.2, 0.55, 0.34) * r,
			FIRE,
			at(r * 1.1, h * 0.16 + r * 0.4, -r * 0.7),
			at(0, r * 0.25, 0),
			{ move = "flame", glow = true }
		)
	end,
}

-- All in black, sleeves rolled up, both hands on the wall in front of it.
looks.stagehand = {
	gait = "stomp",
	strike = -16,
	parts = function(r, h, add)
		add("Head", BALL, v(1.0, 1.0, 1.0) * r, "c8a284", at(0, h * 0.5 + r * 0.4, -r * 0.2), CFrame.identity, { round = true })
		add("Cap", ROD, v(0.4, 1.15, 1.15) * r, "2c2c34", at(0, h * 0.5 + r * 0.8, -r * 0.2), UP)
		for _, side in { -1, 1 } do
			add(
				"Arm",
				BLOCK,
				v(0.42, 0.42, 1.3) * r,
				"c8a284",
				at(side * r * 1.05, h * 0.16, -r * 0.4),
				at(0, 0, -r * 0.45),
				{ move = "arms", side = side, amount = 0.3 }
			)
			add(
				"Boot",
				BLOCK,
				v(0.6, 0.6, 0.9) * r,
				"2c2c34",
				at(side * r * 0.55, -h * 0.5 + r * 0.3, 0),
				CFrame.identity,
				{ move = "step", side = side }
			)
		end
	end,
}

-- A leading man who was never asked: half his mask laughs and half weeps,
-- and he wears a ruff, a cloak and somebody else's crown.
looks.understudy = {
	gait = "strut",
	strike = -18,
	parts = function(r, h, add)
		add("Ruff", ROD, v(0.4, 2.7, 2.7) * r, BONE, at(0, h * 0.3, 0), UP)
		add("Head", BALL, v(1.6, 1.8, 1.5) * r, "3a2c3c", at(0, h * 0.5 + r * 0.45, -r * 0.05), CFrame.identity, { round = true })
		add("Laugh", BLOCK, v(0.62, 1.4, 0.2) * r, "f4ead0", at(-r * 0.31, h * 0.5 + r * 0.45, -r * 0.8), CFrame.identity)
		add("Weep", BLOCK, v(0.62, 1.4, 0.2) * r, "4a4660", at(r * 0.31, h * 0.5 + r * 0.35, -r * 0.8), CFrame.identity)
		add("Grin", BLOCK, v(0.4, 0.14, 0.12) * r, "b8453c", at(-r * 0.3, h * 0.5 + r * 0.1, -r * 0.91) * turn(0, 0, -22), CFrame.identity)
		add(
			"Tear",
			BALL,
			v(0.2, 0.34, 0.14) * r,
			"9ad0f0",
			at(r * 0.34, h * 0.5 + r * 0.1, -r * 0.91),
			CFrame.identity,
			{ round = true, glow = true }
		)
		add("Crown", ROD, v(0.42, 1.5, 1.5) * r, "e0b04a", at(0, h * 0.5 + r * 1.3, 0) * turn(0, 0, 9), UP, { metal = true })
		add(
			"Point",
			WEDGE,
			v(0.4, 0.6, 0.4) * r,
			"e0b04a",
			at(0, h * 0.5 + r * 1.7, -r * 0.5) * turn(0, 0, 9),
			CFrame.identity,
			{ metal = true }
		)
		add(
			"Cloak",
			WEDGE,
			v(2.7, h * 0.78 / r, 0.9) * r,
			"8f2f3a",
			at(0, h * 0.26, r * 0.95),
			at(0, -h * 0.36, r * 0.1),
			{ move = "tail", amount = 0.35 }
		)
		for _, side in { -1, 1 } do
			add(
				"Sleeve",
				BLOCK,
				v(0.62, 1.5, 0.62) * r,
				"8f2f3a",
				at(side * r * 1.15, h * 0.22, 0) * turn(0, 0, side * 16),
				at(0, -r * 0.65, 0),
				{ move = "arms", side = side }
			)
			add(
				"Glove",
				BALL,
				v(0.6, 0.6, 0.6) * r,
				BONE,
				at(side * r * 1.15, h * 0.22, 0) * turn(0, 0, side * 16),
				at(0, -r * 1.55, 0),
				{ move = "arms", side = side, round = true }
			)
		end
	end,
}

-- The Observatory -------------------------------------------------------------------------

-- A moth with a star for a body and long pale wings.
looks.star_moth = {
	gait = "flutter",
	strike = -30,
	parts = function(r, _h, add)
		for _, side in { -1, 1 } do
			add(
				"Wing",
				WEDGE,
				v(2.3, 0.1, 1.9) * r,
				"dfe6ff",
				at(side * r * 0.3, r * 0.2, 0),
				at(side * r * 1.2, 0, -r * 0.2),
				{ move = "flap", side = side }
			)
			add("Tip", BLOCK, v(0.9, 0.12, 0.7) * r, "8fa0f0", at(side * r * 0.3, r * 0.2, 0), at(side * r * 2.0, 0, r * 0.6), {
				move = "flap",
				side = side,
				glow = true,
			})
		end
		add(
			"Star",
			BLOCK,
			v(0.9, 0.9, 0.3) * r,
			"ffffff",
			at(0, r * 0.95, 0) * turn(0, 0, 45),
			CFrame.identity,
			{ move = "spin", rate = 1, glow = true }
		)
	end,
}

-- One great round eye of glass on a tall thin coat.
looks.lensman = {
	gait = "drag",
	strike = 8,
	parts = function(r, h, add)
		add("Lens", ROD, v(0.3, 2.3, 2.3) * r, "cfe8ff", at(0, h * 0.42, -r * 1.1), FORTH, { clear = 0.25, glow = true })
		add("Rim", ROD, v(0.22, 2.7, 2.7) * r, "a07838", at(0, h * 0.42, -r * 0.95), FORTH, { metal = true })
		add("Brim", ROD, v(0.18, 2.6, 2.6) * r, "3a3f5c", at(0, h * 0.5 + r * 1.0, 0), UP)
		add("Hat", ROD, v(1.0, 1.4, 1.4) * r, "3a3f5c", at(0, h * 0.5 + r * 1.5, 0), UP)
		for _, side in { -1, 1 } do
			add(
				"Tail",
				WEDGE,
				v(0.8, h * 0.5 / r, 0.5) * r,
				"3a3f5c",
				at(side * r * 0.5, -h * 0.05, r * 0.8),
				at(0, -h * 0.2, r * 0.1),
				{ move = "tail", amount = 0.3 }
			)
		end
	end,
}

-- A burning glass on three legs.
looks.lens = {
	gait = "still",
	strike = 0,
	still = true,
	parts = function(r, h, add)
		add(
			"Glass",
			ROD,
			v(0.36, 3.7, 3.7) * r,
			"e8f4ff",
			at(0, h * 0.5 + r * 1.6, 0),
			FORTH,
			{ clear = 0.2, glow = true, move = "spin", rate = 0.4 }
		)
		add("Hoop", ROD, v(0.28, 4.3, 4.3) * r, "a07838", at(0, h * 0.5 + r * 1.6, 0), FORTH, { metal = true, move = "spin", rate = 0.4 })
		for _, a in { 0, 120, 240 } do
			add("Leg", BLOCK, v(0.36, h / r, 0.36) * r, "7d5c22", turn(0, a, 0) * at(0, 0, r * 1.3) * turn(-16, 0, 0), CFrame.identity)
		end
	end,
}

-- A little sun in brass rings. Its planets are the server's (Kinds/Sky).
looks.orrery = {
	gait = "hover",
	strike = 0,
	parts = function(r, _h, add)
		add(
			"Ring",
			ROD,
			v(0.14, 3.1, 3.1) * r,
			"b8923e",
			at(0, 0, 0) * turn(0, 0, 78),
			CFrame.identity,
			{ metal = true, move = "spin", rate = 0.7 }
		)
		add("Plate", ROD, v(0.24, 1.5, 1.5) * r, "7d5c22", at(0, -r * 1.05, 0), UP, { metal = true })
		add("Pin", ROD, v(1.1, 0.2, 0.2) * r, "7d5c22", at(0, r * 1.25, 0), UP, { metal = true })
		add("Pole", BALL, v(0.4, 0.4, 0.4) * r, "ffe9b0", at(0, r * 1.85, 0), CFrame.identity, { round = true, glow = true })
	end,
}

-- A robe the colour of night, a tall hat, and a telescope she leans on.
looks.astronomer = {
	gait = "glide",
	strike = 12,
	parts = function(r, h, add)
		add("Hat", WEDGE, v(1.3, 2.3, 1.3) * r, "2c3468", at(0, h * 0.5 + r * 1.55, r * 0.2) * turn(10, 0, 0), CFrame.identity)
		add("Brim", ROD, v(0.18, 2.7, 2.7) * r, "2c3468", at(0, h * 0.5 + r * 0.45, 0), UP)
		add("Moon", ROD, v(0.2, 0.7, 0.7) * r, "ffe9b0", at(0, h * 0.5 + r * 1.2, -r * 0.7) * turn(10, 0, 0), FORTH, { glow = true })
		add("Hair", BLOCK, v(1.7, 1.9, 0.5) * r, "e8ecf8", at(0, h * 0.28, r * 0.85), at(0, 0, 0), { move = "tail", amount = 0.2 })
		add("Eyes", BLOCK, v(1.0, 0.16, 0.12) * r, "ffffff", at(0, h * 0.34, -r * 0.98), CFrame.identity, { glow = true })
		add(
			"Robe",
			WEDGE,
			v(2.8, h * 0.62 / r, 1.3) * r,
			"2c3468",
			at(0, 0, r * 0.7),
			at(0, -h * 0.2, r * 0.1),
			{ move = "tail", amount = 0.25 }
		)
		for i, p in { { -0.8, -0.1 }, { 0.5, -0.28 }, { 0.75, 0.05 } } do
			add(
				"Star",
				BLOCK,
				v(0.24, 0.24, 0.1) * r,
				"ffe9b0",
				at(p[1] * r, h * p[2], -r * 1.0) * turn(0, 0, 45 + i * 10),
				CFrame.identity,
				{ glow = true }
			)
		end
		for _, side in { -1, 1 } do
			add(
				"Sleeve",
				WEDGE,
				v(0.6, 1.7, 0.9) * r,
				"3c478c",
				at(side * r * 1.1, h * 0.2, -r * 0.2),
				at(0, -r * 0.7, 0),
				{ move = "arms", side = side, amount = 0.8 }
			)
		end
		add("Tube", ROD, v(3.2, 0.5, 0.5) * r, "b8923e", at(r * 1.35, h * 0.12, -r * 0.7) * turn(38, 0, 0), FORTH, { metal = true })
		add(
			"Glass",
			ROD,
			v(0.3, 0.75, 0.75) * r,
			"cfe8ff",
			at(r * 1.35, h * 0.12, -r * 0.7) * turn(38, 0, 0),
			at(0, 0, -r * 1.6) * FORTH,
			{ glow = true }
		)
	end,
}

-- A star she has set down on the floor.
looks.star_point = {
	gait = "still",
	strike = 0,
	still = true,
	parts = function(r, h, add)
		add("Ray", BLOCK, v(0.5, 2.7, 0.5) * r, "ffffff", at(0, h * 0.35, 0), CFrame.identity, { glow = true, move = "spin", rate = 1.2 })
		add("Ray", BLOCK, v(2.7, 0.5, 0.5) * r, "ffffff", at(0, h * 0.35, 0), CFrame.identity, { glow = true, move = "spin", rate = 1.2 })
		add("Base", ROD, v(0.14, 2.6, 2.6) * r, "8fa0f0", at(0, -h * 0.5 + 0.1, 0), UP, { clear = 0.4, glow = true })
	end,
}

looks.bubble = {
	gait = "hover",
	strike = 0,
	parts = function(r, _h, add)
		add(
			"Skin",
			BALL,
			v(2.5, 2.5, 2.5) * r,
			"ffe4d2",
			CFrame.identity,
			CFrame.identity,
			{ round = true, clear = 0.6, move = "beat", amount = 0.4 }
		)
		add("Shine", BALL, v(0.5, 0.5, 0.5) * r, "ffffff", at(-r * 0.6, r * 0.8, -r * 0.6), CFrame.identity, { round = true, glow = true })
	end,
}

-- A painted wooden bird, too big for its clock, on the end of a spring.
looks.cuckoo = {
	gait = "hop",
	strike = 20,
	parts = function(r, h, add)
		add("Head", BALL, v(1.35, 1.35, 1.35) * r, "6fa6ae", at(0, h * 0.5 + r * 0.45, -r * 0.45), CFrame.identity, { round = true })
		add(
			"Beak",
			WEDGE,
			v(0.55, 0.4, 1.1) * r,
			"f0a840",
			at(0, h * 0.5 + r * 0.5, -r * 1.2),
			at(0, r * 0.12, -r * 0.35),
			{ move = "jaw" }
		)
		add("Jaw", BLOCK, v(0.5, 0.18, 0.9) * r, "c9803f", at(0, h * 0.5 + r * 0.28, -r * 1.2), at(0, 0, -r * 0.3))
		for _, side in { -1, 1 } do
			add(
				"Eye",
				ROD,
				v(0.16, 0.42, 0.42) * r,
				"fff0c6",
				at(side * r * 0.62, h * 0.5 + r * 0.6, -r * 0.7),
				CFrame.identity,
				{ glow = true }
			)
			add(
				"Wing",
				WEDGE,
				v(0.24, 1.3, 2.1) * r,
				"3f6f78",
				at(side * r * 1.0, h * 0.15, 0),
				at(side * r * 0.12, 0, r * 0.45),
				{ move = "flap", side = side, amount = 0.6 }
			)
			add("Foot", BLOCK, v(0.45, 0.2, 0.8) * r, "f0a840", at(side * r * 0.45, -h * 0.5 + r * 0.1, -r * 0.3), CFrame.identity, {
				move = "step",
				side = side,
				amount = 0.5,
			})
		end
		add("Crest", WEDGE, v(0.22, 0.9, 0.8) * r, "e06a5a", at(0, h * 0.5 + r * 1.2, -r * 0.3) * turn(-20, 0, 0), CFrame.identity)
		add("Tail", WEDGE, v(1.1, 0.24, 1.6) * r, "3f6f78", at(0, h * 0.05, r * 0.8) * turn(24, 180, 0), at(0, 0, -r * 0.7), {
			move = "tail",
			amount = 0.5,
		})
		add("Spring", ROD, v(1.2, 0.5, 0.5) * r, "c9b07a", at(0, -h * 0.1, r * 1.1), FORTH, { metal = true })
	end,
}
looks.wall_clock = {
	gait = "still",
	strike = 5,
	still = true,
	parts = function(r, h, add)
		add("RoofLeft", BLOCK, v(1.9, 0.3, 1.8) * r, "5a3f28", at(-r * 0.7, h * 0.5 + r * 0.45, 0) * turn(0, 0, 38), CFrame.identity)
		add("RoofRight", BLOCK, v(1.9, 0.3, 1.8) * r, "5a3f28", at(r * 0.7, h * 0.5 + r * 0.45, 0) * turn(0, 0, -38), CFrame.identity)
		add("Face", ROD, v(0.2, 1.5, 1.5) * r, "f2e6c4", at(0, h * 0.16, -r * 1.02), FORTH, { glow = true })
		add("Hand", BLOCK, v(0.14, 1.1, 0.1) * r, "2a2018", at(0, h * 0.16, -r * 1.16), CFrame.identity, { move = "spin", rate = 0.4 })
		add("Door", BLOCK, v(0.9, 0.9, 0.12) * r, "3f6f78", at(0, h * 0.42, -r * 1.02), CFrame.identity)
		add("Bob", ROD, v(0.18, 0.7, 0.7) * r, "e2c06a", at(0, -h * 0.2, -r * 0.95), at(0, -h * 0.24, 0) * FORTH, {
			move = "swing",
			amount = 1.2,
			metal = true,
		})
	end,
}

-- A Keeper's outline once more, but old, burnt at the hem and crowned with
-- what is left of the first fire.
looks.first_keeper = {
	gait = "glide",
	strike = -10,
	parts = function(r, h, add)
		add("Brim", ROD, v(0.18, 3.1, 3.1) * r, "3a2622", at(0, h * 0.44, 0) * turn(-8, 0, -5), UP)
		add("Crown", WEDGE, v(1.2, 1.5, 1.4) * r, "4a302a", at(0, h * 0.44 + r * 0.8, r * 0.1), turn(0, 180, 0))
		add(
			"Ember",
			BALL,
			v(0.5, 0.5, 0.5) * r,
			"ffb14a",
			at(0, h * 0.44 + r * 0.2, -r * 0.95),
			CFrame.identity,
			{ glow = true, move = "beat" }
		)
		add("Beard", WEDGE, v(1.0, 1.5, 0.5) * r, "d8d0c4", at(0, h * 0.06, -r * 0.95) * turn(180, 0, 0), CFrame.identity)
		add("Eyes", BLOCK, v(0.95, 0.16, 0.1) * r, "ffcf8a", at(0, h * 0.26, -r * 0.98), CFrame.identity, { glow = true })
		add(
			"Cloak",
			WEDGE,
			v(2.3, h * 0.95 / r, 1.5) * r,
			"5a3a34",
			at(0, h * 0.12, r * 0.6),
			at(0, -h * 0.16, r * 0.35),
			{ move = "tail", amount = 0.35 }
		)
		for i = -1, 1 do
			add("Hem", WEDGE, v(0.5, 0.6, 0.2) * r, "ff8a3a", at(i * r * 0.7, -h * 0.48, r * 1.15), CFrame.identity, {
				glow = true,
				move = "flame",
				side = if i == 0 then -1 else 1,
			})
		end
		for _, side in { -1, 1 } do
			add(
				"Page",
				BLOCK,
				v(0.95, 0.12, 1.15) * r,
				BONE,
				at(side * r * 0.46, h * 0.0, -r * 1.45) * turn(18, 0, side * 16),
				CFrame.identity,
				{ glow = true }
			)
		end
		add("Staff", ROD, v(h * 1.15 / r, 0.22, 0.22) * r, "6a4a34", at(r * 1.35, h * 0.06, -r * 0.3), UP, { move = "swing", amount = 0.2 })
		add("Lamp", BALL, v(0.8, 0.8, 0.8) * r, "ffd27a", at(r * 1.35, h * 0.06, -r * 0.3), at(0, h * 0.62, 0), {
			glow = true,
			round = true,
			move = "swing",
			amount = 0.2,
		})
	end,
}

-- Reading a look ----------------------------------------------------------------------------

-- The parts of a kind at a size, or none.
function FoeLooks.parts(kind: string, r: number, h: number): { Part }
	local look = looks[kind]
	local out: { Part } = {}
	if not look or not look.parts then
		return out
	end
	look.parts(r, h, function(name, shape, size, color, joint, off, opts)
		opts = opts or {}
		table.insert(out, {
			name = name,
			shape = shape,
			size = size,
			color = if color then Color3.fromHex(color) else nil,
			shade = opts.shade,
			glow = opts.glow,
			metal = opts.metal,
			clear = opts.clear or (if color then 0 else 0.25),
			round = opts.round,
			at = joint,
			off = off,
			move = opts.move,
			side = opts.side or 1,
			amount = opts.amount or 1,
			rate = opts.rate or 1,
		})
	end)
	return out
end

-- How a foe stands at this moment: how far off the floor, and its lean
-- about its feet. `striking` is true while it winds up. Nil: as before.
function FoeLooks.posture(kind: string, age: number, pace: number, r: number, striking: boolean): (number?, CFrame?)
	local look = looks[kind]
	if not look then
		return nil, nil
	end
	local up, lean = gaits[look.gait](age, math.clamp(pace, 0, 1.3), r)
	if striking then
		return up * 0.3, CFrame.Angles(rad(look.strike), 0, 0)
	end
	return up, lean
end

-- The turn of a part's joint. `t` runs with the clock, `stride` with the
-- ground covered, and `strike` goes from 0 to 1 as it winds up.
function FoeLooks.joint(p: Part, t: number, stride: number, pace: number, strike: number): CFrame
	local move = p.move
	if not move then
		return CFrame.identity
	elseif move == "step" then
		return CFrame.Angles(math.sin(stride + (if p.side > 0 then 0 else math.pi)) * 0.75 * p.amount * math.min(1, pace), 0, 0)
	elseif move == "swing" then
		return CFrame.Angles(math.sin(t * 2.3 + p.side) * 0.16 * p.amount, 0, math.sin(t * 1.7 + p.side * 2) * 0.12 * p.amount)
	elseif move == "flap" then
		return CFrame.Angles(0, 0, p.side * (0.25 + math.sin(t * 13) * 0.6) * p.amount)
	elseif move == "spin" then
		return CFrame.Angles(0, t * p.rate, 0)
	elseif move == "jaw" then
		return CFrame.Angles(p.side * (0.05 + 0.04 * math.sin(t * 2) + 0.5 * strike) * p.amount, 0, 0)
	elseif move == "arms" then
		local walk = math.sin(stride + (if p.side > 0 then 0 else math.pi)) * 0.45 * math.min(1, pace) * math.abs(p.side)
		return CFrame.Angles(walk * (1 - strike) + 2.1 * strike * p.amount, 0, 0)
	elseif move == "tail" then
		return CFrame.Angles(math.sin(t * 3) * 0.06 * p.amount, math.sin(t * 5 - p.amount) * 0.28 * p.amount, 0)
	elseif move == "flame" then
		local lick = math.sin(t * 17 + p.side * 2) * 0.1 + math.sin(t * 29 + p.side) * 0.06
		return CFrame.Angles(lick + 0.2 * math.min(1, pace), 0, lick * 0.8)
	elseif move == "beat" then
		-- In and out from the middle of the body.
		local out = 1 + math.sin(t * 3.2 + p.side) * p.amount + strike * p.amount
		return CFrame.new(p.at:VectorToObjectSpace(p.at.Position * (out - 1)))
	elseif move == "hang" then
		return CFrame.Angles(math.sin(t * 2.7) * p.amount, 0, math.sin(t * 2.1 + 1) * p.amount)
	end
	return CFrame.identity
end

return FoeLooks
