--!nonstrict
-- The interface's pictures, drawn from plain shapes in the original's
-- parchment, brass and ember colours (its ui.gd draws its keys, coins and
-- flames the same way). They need no uploaded images, and stay sharp at any
-- size. Each is drawn in a 36 x 36 box with its middle at `at`.

local Lamplight = require(script.Parent.Lamplight)
local Motion = require(script.Parent.Motion)
local Ui = require(script.Parent.Ui)

local Icons = {}

local PARCHMENT = Color3.fromHex("ecdcb9")
local SHADE = Color3.fromHex("b39d73")
local BRASS = Color3.fromHex("d8b26a")
local DARK = Color3.fromHex("23241e")
local EMBER = Color3.fromHex("ffb14e")
local LEATHER = Color3.fromHex("a8703f")
local COPPER = Color3.fromHex("c9713f")

type Pen = {
	bar: (x: number, y: number, w: number, h: number, color: Color3, turn: number?, round: number?) -> Frame,
	disc: (x: number, y: number, r: number, color: Color3) -> Frame,
	ring: (x: number, y: number, r: number, color: Color3, thick: number) -> Frame,
	gem: (x: number, y: number, r: number, color: Color3) -> Frame,
}

-- Bars are placed by their middle; everything is in the 36 x 36 box.
local function pen(box: Frame): Pen
	return {
		bar = function(x, y, w, h, color, turn, round)
			local f = Ui.frame(box, {
				AnchorPoint = Vector2.new(0.5, 0.5),
				Position = UDim2.fromOffset(x, y),
				Size = UDim2.fromOffset(w, h),
				Rotation = turn or 0,
				BackgroundColor3 = color,
			})
			if round then
				Ui.corner(f, round)
			end
			return f
		end,
		disc = function(x, y, r, color)
			return Ui.circle(box, Vector2.new(x, y), r, color)
		end,
		ring = function(x, y, r, color, thick)
			local f = Ui.circle(box, Vector2.new(x, y), r, color, { BackgroundTransparency = 1 })
			Ui.stroke(f, color, thick)
			return f
		end,
		gem = function(x, y, r, color)
			return Ui.diamond(box, Vector2.new(x, y), r, color)
		end,
	}
end

local draw: { [string]: (Pen) -> () } = {}

-- The tower, a light in its door and a flame on its top.
function draw.climb(p)
	p.gem(18, 5, 5, EMBER)
	p.gem(18, 6, 2.4, Color3.fromHex("fff0c6"))
	for i = -1, 1 do
		p.bar(18 + i * 7, 12, 4.6, 6, PARCHMENT)
	end
	p.bar(18, 16, 19, 4, PARCHMENT)
	p.bar(18, 25, 14, 16, SHADE)
	p.bar(15, 25, 8, 16, PARCHMENT)
	p.bar(18, 33.5, 22, 3, PARCHMENT)
	p.bar(18, 28.6, 5.4, 8, DARK, 0, 3)
	p.bar(18, 30, 2.6, 4.6, EMBER, 0, 1)
	p.bar(18, 20.5, 2.4, 3.6, DARK, 0, 1)
end

-- The Ember Tree: a trunk, its boughs, and a light at the end of each.
function draw.tree(p)
	p.bar(18, 25, 3.2, 18, SHADE, 0, 1)
	p.bar(12.5, 20, 2.4, 14, SHADE, -48, 1)
	p.bar(23.5, 20, 2.4, 14, SHADE, 48, 1)
	p.bar(18, 33.6, 14, 2.6, SHADE, 0, 1)
	p.gem(18, 9, 8, EMBER)
	p.gem(18, 10, 3.4, Color3.fromHex("fff0c6"))
	p.gem(7, 15, 5.4, BRASS)
	p.gem(29, 15, 5.4, BRASS)
	p.gem(10.5, 25, 3.6, Color3.fromHex("9fc7a4"))
	p.gem(25.5, 25, 3.6, Color3.fromHex("9fc7a4"))
end

function draw.satchel(p)
	p.ring(18, 12, 7, SHADE, 2.6)
	p.bar(18, 23, 27, 20, LEATHER, 0, 5)
	p.bar(18, 18.5, 27, 11, Color3.fromHex("8a5830"), 0, 5)
	p.bar(18, 23.6, 27, 1.6, Color3.fromHex("5b3a20"))
	p.gem(18, 24, 5, BRASS)
	p.gem(18, 24, 2.2, DARK)
	p.bar(8.5, 23, 2, 16, Color3.fromHex("c78f58"))
	p.bar(27.5, 23, 2, 16, Color3.fromHex("c78f58"))
end

-- A scroll with a seal.
function draw.quests(p)
	p.bar(18, 18, 20, 25, PARCHMENT)
	p.bar(18, 6, 26, 5, SHADE, 0, 2.5)
	p.bar(18, 30, 26, 5, SHADE, 0, 2.5)
	p.bar(16, 13, 11, 1.8, Color3.fromHex("8c7a58"))
	p.bar(16, 17.5, 11, 1.8, Color3.fromHex("8c7a58"))
	p.bar(14, 22, 7, 1.8, Color3.fromHex("8c7a58"))
	p.disc(24, 24, 5, Color3.fromHex("b4452f"))
	p.gem(24, 24, 2.6, Color3.fromHex("f0a58c"))
end

-- A star over the tower: what runs on the clock.
function draw.events(p)
	local blue = Color3.fromHex("9fd3ff")
	p.ring(18, 18, 14.5, SHADE, 1.8)
	p.bar(18, 18, 2.6, 25, blue, 0, 1)
	p.bar(18, 18, 25, 2.6, blue, 0, 1)
	p.bar(18, 18, 2, 16, BRASS, 45, 1)
	p.bar(18, 18, 16, 2, BRASS, 45, 1)
	p.gem(18, 18, 7, blue)
	p.gem(18, 18, 3.2, Color3.fromHex("f2fbff"))
end

local function coin(p: Pen, x: number, y: number, r: number)
	p.disc(x, y + 1.4, r, Color3.fromHex("5d4520"))
	p.disc(x, y, r, Color3.fromHex("ceab68"))
	p.ring(x, y, r - 2.6, Color3.fromHex("9c7a3c"), 1.2)
	p.gem(x, y, r * 0.42, Color3.fromHex("fff0c6"))
end

function draw.shop(p)
	coin(p, 24, 12, 9)
	coin(p, 12.5, 23, 10)
	p.gem(28, 28, 4.2, EMBER)
end

-- A banner on its pole.
function draw.guild(p)
	p.gem(12.6, 25.5, 6.2, COPPER)
	p.gem(23.4, 25.5, 6.2, COPPER)
	p.bar(18, 16.5, 22, 19, COPPER)
	p.bar(8.6, 17, 2, 20, Color3.fromHex("f0c08a"))
	p.bar(27.4, 17, 2, 20, Color3.fromHex("f0c08a"))
	p.bar(18, 5.5, 30, 3.4, SHADE, 0, 1.7)
	p.disc(3.6, 5.5, 2.6, BRASS)
	p.disc(32.4, 5.5, 2.6, BRASS)
	p.gem(18, 17, 6.4, BRASS)
	p.gem(18, 17, 2.8, COPPER)
end

-- An open book, in any colour: the journal, and every spellbook.
local function book(p: Pen, cover: Color3, mark: Color3)
	p.bar(18, 20, 33, 23, cover, 0, 3)
	p.bar(10.4, 18.6, 14.4, 20, SHADE, 4, 1.5)
	p.bar(25.6, 18.6, 14.4, 20, SHADE, -4, 1.5)
	p.bar(10.6, 17.6, 13.6, 19, PARCHMENT, 4, 1.5)
	p.bar(25.4, 17.6, 13.6, 19, PARCHMENT, -4, 1.5)
	p.bar(18, 18.6, 1.6, 21, Color3.fromHex("6b5636"))
	for i = 0, 3 do
		p.bar(10.6, 12 + i * 3.8, if i == 3 then 5 else 8.6, 1.3, Color3.fromHex("9a8660"), 4)
	end
	p.ring(25.4, 17.4, 4.6, mark, 1.3)
	p.gem(25.4, 17.4, 3, mark)
end

function draw.more(p)
	book(p, Color3.fromHex("7a4a2e"), Color3.fromHex("c0622e"))
end

function draw.settings(p)
	for i = 0, 3 do
		p.bar(18, 18, 5, 31, SHADE, i * 45, 1)
	end
	p.disc(18, 18, 11, PARCHMENT)
	p.disc(18, 18, 5, DARK)
	p.gem(18, 18, 2.8, EMBER)
end

function draw.friends(p)
	for _, who in { { 11, SHADE }, { 25, SHADE }, { 18, PARCHMENT } } do
		local x, color = who[1], who[2]
		local low = if color == PARCHMENT then 3 else 0
		p.disc(x, 11 + low, 5, color)
		p.bar(x, 24 + low, 13, 12, color, 0, 5)
	end
	p.gem(18, 27, 3, EMBER)
end

function draw.raid(p)
	local dark = Color3.fromHex("b98ae0")
	for i = -1, 1 do
		p.gem(18 + i * 10, 13 - (if i == 0 then 5 else 0), 5, dark)
		p.bar(18 + i * 10, 20 - (if i == 0 then 2 else 0), 5, if i == 0 then 17 else 12, dark)
	end
	p.bar(18, 26, 28, 7, dark, 0, 1)
	p.gem(18, 26, 3, Color3.fromHex("f2e4ff"))
end

-- What sleeps in the tower (shared Waking), one picture each.

local GLASS = Color3.fromHex("d5e6f2")
local STEEL = Color3.fromHex("cdd3cf")
local BLOOD = Color3.fromHex("d9596a")

-- Not woken yet: a lantern that is out.
function draw.asleep(p)
	local iron = Color3.fromHex("6a6f64")
	p.ring(18, 6.5, 4, iron, 1.8)
	p.bar(18, 11.5, 14, 3, iron, 0, 1)
	p.bar(18, 21, 17, 17, Color3.fromHex("353a33"), 0, 3)
	p.bar(18, 31, 20, 3, iron, 0, 1)
	p.gem(18, 21.5, 5, Color3.fromHex("4d5349"))
end

function draw.mirrored(p)
	p.gem(18, 18, 16, BRASS)
	p.gem(18, 18, 12.5, Color3.fromHex("7f98ab"))
	p.bar(15, 15, 3, 13, GLASS, 45, 1)
	p.bar(20.5, 20.5, 2, 9, GLASS, 45, 1)
end

function draw.tethered(p)
	p.gem(9, 10, 6, Color3.fromHex("5d6258"))
	p.ring(9, 10, 7.5, STEEL, 1.6)
	for i = 0, 2 do
		p.ring(15.5 + i * 4.6, 16.5 + i * 4.2, 3, STEEL, 1.8)
	end
	p.bar(28, 29, 9, 9, Color3.fromHex("8a5830"), 0, 2)
	p.gem(28, 29, 3.4, EMBER)
end

function draw.leeching(p)
	p.disc(18, 22, 10, BLOOD)
	p.gem(18, 14, 9.4, BLOOD)
	p.bar(18, 7.5, 3.4, 6, BLOOD, 0, 1)
	p.disc(14.5, 23, 2.6, Color3.fromHex("ffc2c8"))
end

function draw.blinking(p)
	p.gem(11, 23, 9, Color3.fromHex("2f6a5c"))
	p.gem(15, 20, 9, Color3.fromHex("4f9e8a"))
	p.gem(22, 14, 10.5, Color3.fromHex("7fe0c8"))
	p.gem(22, 14, 4, Color3.fromHex("eafff8"))
end

function draw.stormbound(p)
	local violet = Color3.fromHex("a99cff")
	p.disc(12, 11, 6, SHADE)
	p.disc(20, 9, 7.5, PARCHMENT)
	p.disc(26, 12, 5, SHADE)
	p.bar(19, 14, 20, 4, PARCHMENT, 0, 2)
	p.bar(20, 20, 3.4, 10, violet, 25, 1)
	p.bar(17.5, 23.6, 9, 2.8, violet, 0, 1)
	p.bar(16, 29, 3, 10, violet, 25, 1)
end

function draw.haunted(p)
	local pale = Color3.fromHex("dfe6cf")
	p.disc(18, 14, 10, pale)
	p.bar(18, 21, 20, 14, pale)
	for i = -1, 1 do
		p.gem(18 + i * 7, 28, 4.6, pale)
	end
	p.disc(14.4, 14, 2.4, DARK)
	p.disc(21.6, 14, 2.4, DARK)
end

function draw.grand_mimic(p)
	p.bar(18, 11, 29, 11, LEATHER, 0, 4)
	p.bar(18, 27, 29, 12, LEATHER, 0, 3)
	p.bar(18, 18.5, 27, 7, DARK)
	for i = -2, 2 do
		p.gem(18 + i * 5.4, 16, 2.9, PARCHMENT)
	end
	for i = -1, 2 do
		p.gem(15.3 + i * 5.4, 21.4, 2.9, PARCHMENT)
	end
	p.bar(18, 27, 5, 6, BRASS, 0, 1)
	p.bar(18, 8, 29, 2, BRASS)
end

function draw.kegmaster(p)
	p.bar(18, 18, 24, 28, LEATHER, 0, 7)
	p.bar(18, 18, 28, 14, LEATHER, 0, 6)
	p.bar(18, 9.5, 26, 3, STEEL, 0, 1)
	p.bar(18, 26.5, 26, 3, STEEL, 0, 1)
	p.disc(18, 18, 4.4, DARK)
	p.disc(18, 18, 2.2, EMBER)
end

function draw.lamp_thief(p)
	for i = -1, 1 do
		p.gem(18 + i * 10, if i == 0 then 9 else 12, 5.6, BRASS)
	end
	p.bar(18, 20, 28, 11, BRASS, 0, 2)
	p.bar(18, 25, 30, 4, Color3.fromHex("a5813f"), 0, 1)
	p.gem(18, 19, 4, EMBER)
	p.gem(18, 19, 1.8, Color3.fromHex("fff0c6"))
	p.gem(8.5, 19.6, 2.4, Color3.fromHex("fff0c6"))
	p.gem(27.5, 19.6, 2.4, Color3.fromHex("fff0c6"))
end

function draw.swarm_mother(p)
	local wing = Color3.fromHex("b7a6d8")
	p.bar(10, 16, 12, 9, wing, 25, 4)
	p.bar(26, 16, 12, 9, wing, -25, 4)
	p.bar(18, 19, 7, 18, Color3.fromHex("6f5f92"), 0, 3.5)
	for i, at in { { 5, 6 }, { 31, 6 }, { 4, 28 }, { 32, 28 }, { 11, 32 }, { 25, 32 } } do
		p.gem(at[1], at[2], if i % 2 == 0 then 3 else 2.4, wing)
	end
end

function draw.duelist(p)
	for _, side in { -1, 1 } do
		p.bar(18, 16, 3, 28, STEEL, side * 40, 1)
		p.bar(18 - side * 7.4, 25, 10, 2.6, BRASS, side * 40, 1)
		p.bar(18 - side * 10, 28, 3.4, 7, BLOOD, side * 40, 1)
	end
end

function draw.bellringer(p)
	p.ring(18, 6, 3.4, BRASS, 2)
	p.disc(18, 16, 8.6, BRASS)
	p.bar(18, 21, 17.2, 10, BRASS)
	p.bar(18, 26.6, 26, 4, Color3.fromHex("a5813f"), 0, 2)
	p.disc(18, 30.4, 3.4, PARCHMENT)
	p.bar(14, 18, 2.4, 11, Color3.fromHex("f4dca4"), 0, 1)
end

function draw.doorkeeper(p)
	p.bar(18, 18, 22, 30, LEATHER, 0, 2)
	p.bar(18, 10, 24, 3, STEEL, 0, 1)
	p.bar(18, 26, 24, 3, STEEL, 0, 1)
	for i = -1, 1 do
		p.bar(18 + i * 5.6, 18, 1.2, 28, Color3.fromHex("5c3d22"))
	end
	p.ring(24, 18, 2.6, BRASS, 1.8)
end

function draw.pilferer(p)
	local moss = Color3.fromHex("6f7f4c")
	p.disc(22, 22, 10.5, Color3.fromHex("b08d57"))
	p.bar(24, 11, 7, 5, Color3.fromHex("b08d57"), 20, 1)
	p.bar(24, 13.4, 8, 2, BLOOD, 20, 1)
	p.disc(11, 17, 7.4, moss)
	p.gem(11, 9.4, 4.4, moss)
	p.disc(9, 18, 1.8, Color3.fromHex("fff0c6"))
	p.disc(13.4, 18, 1.8, Color3.fromHex("fff0c6"))
	p.gem(24, 23, 4, BRASS)
end

function draw.mender(p)
	local thread = Color3.fromHex("ff9fb0")
	p.bar(18, 18, 2.8, 32, STEEL, 40, 1.4)
	p.ring(27.4, 7, 3, STEEL, 1.6)
	p.disc(11, 11, 6.4, thread)
	p.bar(11, 5.6, 13, 2.4, LEATHER, 0, 1)
	p.bar(11, 16.4, 13, 2.4, LEATHER, 0, 1)
	p.bar(20, 14, 14, 1.4, thread, 20)
	p.bar(26, 28, 9, 1.4, thread, -30)
end

function draw.kegling(p)
	p.bar(18, 22, 18, 19, LEATHER, 0, 6)
	p.bar(18, 17, 19, 2.6, STEEL, 0, 1)
	p.bar(18, 27, 19, 2.6, STEEL, 0, 1)
	p.bar(13, 33, 5, 3, DARK, 0, 1)
	p.bar(23, 33, 5, 3, DARK, 0, 1)
	p.bar(20, 9.4, 2, 7, PARCHMENT, 25)
	p.gem(22, 5.4, 4, EMBER)
	p.disc(14.6, 22, 1.8, DARK)
	p.disc(21.4, 22, 1.8, DARK)
end

function draw.sighter(p)
	p.bar(15, 15, 22, 9, LEATHER, -20, 2)
	p.disc(27, 11, 6.4, BRASS)
	p.disc(27, 11, 4, BLOOD)
	p.disc(27, 11, 1.6, Color3.fromHex("ffd9c0"))
	p.bar(11, 27, 2.4, 15, STEEL, 20, 1)
	p.bar(18, 27, 2.4, 15, STEEL, -20, 1)
end

function draw.mimic(p)
	p.bar(18, 12, 26, 10, LEATHER, -8, 3)
	p.bar(18, 27, 26, 13, LEATHER, 0, 3)
	p.bar(18, 19.4, 24, 5, DARK)
	for i = -1, 2 do
		p.gem(15.6 + i * 5, 21.6, 2.6, PARCHMENT)
	end
	p.bar(24, 25, 6, 9, BLOOD, 0, 3)
	p.disc(12, 12, 2.6, Color3.fromHex("fff0c6"))
	p.disc(12, 12, 1.2, DARK)
end

function draw.angler(p)
	local water, deep = Color3.fromHex("6fc0c4"), Color3.fromHex("2f5a62")
	p.disc(17, 23, 10.4, deep)
	p.gem(31, 23, 5, deep)
	p.bar(13, 25.6, 12, 2.6, DARK, 0, 1)
	for i = 0, 2 do
		p.gem(9 + i * 4, 24.6, 1.8, PARCHMENT)
	end
	p.disc(13, 19, 2, Color3.fromHex("fff0c6"))
	p.bar(12.4, 9.4, 2, 9, deep, -30)
	p.disc(7.6, 6.6, 3.6, EMBER)
	p.disc(7.6, 6.6, 1.6, Color3.fromHex("fff0c6"))
	p.bar(18, 33.4, 28, 2, water, 0, 1)
end

function draw.tocker(p)
	p.bar(18, 31, 24, 5, LEATHER, 0, 1)
	p.bar(18, 24, 18, 10, LEATHER, 0, 1)
	p.bar(18, 15, 13, 10, LEATHER, 0, 1)
	p.bar(18, 7.4, 8, 6, LEATHER, 0, 1)
	p.bar(20.6, 15.6, 2.2, 23, PARCHMENT, 18, 1)
	p.gem(23, 9, 4, BRASS)
	p.disc(18, 27, 2, BRASS)
end

function draw.shade(p)
	local night, dusk = Color3.fromHex("3a3360"), Color3.fromHex("9a90e0")
	p.bar(18, 25, 18, 18, night, 0, 6)
	p.disc(18, 17, 6.4, dusk)
	p.bar(18, 12.6, 25, 3.4, night, 0, 1.6)
	p.gem(18, 8, 6, night)
	p.bar(15.6, 17.4, 3, 1.8, Color3.fromHex("fff0c6"), 0, 0.8)
	p.bar(20.6, 17.4, 3, 1.8, Color3.fromHex("fff0c6"), 0, 0.8)
	p.bar(14, 28, 8, 6, PARCHMENT, 10, 1)
	p.bar(22, 28, 8, 6, PARCHMENT, -10, 1)
end

function draw.sunspot(p)
	for i = 0, 3 do
		p.bar(18, 18, 3.6, 33, if i % 2 == 0 then EMBER else BRASS, i * 45, 1.6)
	end
	p.disc(18, 18, 9.6, EMBER)
	p.disc(18, 18, 6, Color3.fromHex("fff0c6"))
end

-- The Callings (Shared/Callings).
function draw.calling_spark(p)
	p.gem(18, 13, 11, EMBER)
	p.gem(18, 15, 5.4, Color3.fromHex("fff0c6"))
	p.bar(18, 30, 18, 3, BRASS, 0, 1)
	p.bar(9, 26, 2, 10, BRASS, 0, 1)
	p.bar(27, 26, 2, 10, BRASS, 0, 1)
end

function draw.calling_bombardier(p)
	p.disc(16, 21, 11, DARK)
	p.disc(12, 17, 3, STEEL)
	p.bar(24, 11, 5, 5, STEEL, 40, 1)
	p.bar(28, 7, 2, 7, PARCHMENT, 45, 1)
	p.gem(31, 4.4, 5, EMBER)
end

function draw.calling_lamplighter(p)
	p.disc(18, 19, 14, Color3.fromHex("5a4a2c"))
	p.bar(18, 19, 13, 16, BRASS, 0, 3)
	p.bar(18, 19, 9, 12, Color3.fromHex("fff0c6"), 0, 2)
	p.gem(18, 19, 5, EMBER)
	p.bar(18, 9, 16, 3, LEATHER, 0, 1)
	p.bar(18, 29, 16, 3, LEATHER, 0, 1)
	p.bar(18, 5, 5, 4, BRASS, 0, 1)
end

function draw.calling_dancer(p)
	local rose = Color3.fromHex("f3a6c0")
	p.disc(24, 8, 4.4, rose)
	p.bar(20, 18, 6, 14, rose, 30, 3)
	p.bar(12, 27, 4, 12, rose, 60, 2)
	p.bar(24, 27, 4, 12, rose, -20, 2)
	p.bar(7, 11, 9, 2, PARCHMENT, 0, 1)
	p.bar(6, 17, 7, 2, PARCHMENT, 0, 1)
end

function draw.calling_waxwright(p)
	local wax, dim = Color3.fromHex("f0dcb0"), Color3.fromHex("c8a870")
	p.bar(18, 22, 16, 16, wax, 0, 4)
	p.disc(18, 11.4, 5, wax)
	p.bar(7.6, 22, 5, 13, dim, 0, 2)
	p.bar(28.4, 22, 5, 13, dim, 0, 2)
	p.gem(18, 4, 5, EMBER)
	p.disc(16.2, 11.4, 0.9, DARK)
	p.disc(19.8, 11.4, 0.9, DARK)
	p.bar(18, 32.6, 13, 4, dim, 0, 1)
end

function draw.calling_gambler(p)
	local back = Color3.fromHex("6a58a8")
	p.bar(12, 19, 14, 22, PARCHMENT, -14, 2)
	p.bar(23, 19, 14, 22, back, 12, 2)
	p.gem(23, 19, 7, Color3.fromHex("d8c8ff"))
	p.gem(11.4, 18.6, 6, BLOOD)
end

function draw.calling_warden(p)
	local steel = Color3.fromHex("9fc4e8")
	p.bar(18, 13, 24, 16, steel, 0, 3)
	p.gem(18, 21, 11.6, steel)
	p.bar(18, 16, 4, 20, Color3.fromHex("5a7a9c"), 0, 1)
	p.bar(18, 13, 18, 4, Color3.fromHex("5a7a9c"), 0, 1)
end

-- The floors that wake: a jar broken open, the tide at a stair, an antler
-- on fire and one candle in the dark.
function draw.stores(p)
	local glass, light = Color3.fromHex("8a7ab0"), Color3.fromHex("c9b0ff")
	p.bar(18, 5.6, 14, 5, LEATHER, 0, 1)
	p.bar(18, 21, 23, 26, glass, 0, 6)
	p.bar(18, 21.6, 18, 21, Color3.fromHex("3a3050"), 0, 4)
	p.gem(14, 26, 4.4, light)
	p.gem(22, 22, 3.6, EMBER)
	p.gem(15, 16.6, 2.8, Color3.fromHex("fff0c6"))
	p.bar(24.6, 13, 1.6, 11, light, 35)
	p.bar(27, 19, 1.6, 8, light, -40)
end

function draw.tidal(p)
	local water, foam = Color3.fromHex("3f8f8a"), Color3.fromHex("8fe0cc")
	p.disc(18, 13, 10.6, BRASS)
	p.disc(18, 13, 7.2, DARK)
	p.disc(18, 13, 5.6, foam)
	p.bar(18, 13, 1.8, 13, BRASS)
	for _, x in { 5.4, 30.6 } do
		p.disc(x, 13, 2.6, BRASS)
	end
	p.bar(18, 28, 32, 10, water, 0, 3)
	for i = -1, 1 do
		p.gem(18 + i * 10, 24, 4.4, foam)
	end
	p.bar(18, 30, 30, 8, water, 0, 2)
end

function draw.burnt(p)
	local horn = Color3.fromHex("4a3f3a")
	for _, side in { -1, 1 } do
		p.bar(18 + side * 6, 19, 3, 16, horn, side * 32, 1)
		p.bar(18 + side * 11.4, 11, 2.6, 13, horn, side * 8, 1)
		p.bar(18 + side * 5.4, 11.6, 2.4, 10, horn, side * -14, 1)
		p.gem(18 + side * 12.6, 5.6, 4, EMBER)
		p.gem(18 + side * 4, 6.6, 3, Color3.fromHex("ff8a3a"))
	end
	p.gem(18, 27, 7.4, horn)
	p.bar(18, 29.6, 6, 9, horn, 0, 2)
	p.disc(15, 26, 1.6, EMBER)
	p.disc(21, 26, 1.6, EMBER)
end

function draw.blind(p)
	p.disc(18, 18, 16, Color3.fromHex("20222e"))
	p.disc(18, 13, 9.6, Color3.fromHex("3f4260"))
	p.disc(18, 13, 5.6, Color3.fromHex("6d72a0"))
	p.bar(18, 25, 6.4, 14, PARCHMENT, 0, 2)
	p.bar(18, 31.6, 13, 2.6, BRASS, 0, 1)
	p.gem(18, 13, 4.4, EMBER)
	p.gem(18, 14, 2, Color3.fromHex("fff0c6"))
end

-- And of the upper ones: a page with its order struck out, a bubble on a
-- pipe, a clock with a bird in it and a fire burnt nearly down.
function draw.inked(p)
	p.bar(18, 18, 24, 30, PARCHMENT, -4, 2)
	p.bar(16.4, 9.6, 14, 2.4, Color3.fromHex("6a5a80"), -4, 1)
	p.bar(18, 18, 18, 6, Color3.fromHex("2a1f3a"), -4, 1)
	p.bar(18, 18, 25, 2.6, BLOOD, -14, 1)
	p.disc(27, 28.6, 6, Color3.fromHex("4a3a68"))
	p.disc(20.6, 31, 2.6, Color3.fromHex("4a3a68"))
end

function draw.glassworks(p)
	local glass = Color3.fromHex("ffd8c4")
	p.bar(9.6, 27, 3, 20, STEEL, 45, 1)
	p.disc(21, 14, 11.4, Color3.fromHex("c98a78"))
	p.disc(21, 14, 9.4, Color3.fromHex("6a4640"))
	p.disc(17.4, 10.6, 2.8, glass)
	p.disc(24.4, 18.6, 1.6, glass)
	p.gem(13.4, 22.6, 4.4, EMBER)
end

function draw.stopped(p)
	p.gem(18, 9.4, 11, LEATHER)
	p.bar(18, 20, 22, 19, LEATHER, 0, 2)
	p.disc(18, 19.6, 7.6, PARCHMENT)
	p.bar(18, 16.6, 1.8, 7, DARK, 0, 1)
	p.bar(16.4, 17.4, 1.8, 5, DARK, -40, 1)
	p.bar(18, 6.6, 5, 4.4, Color3.fromHex("6fa6ae"), 0, 2)
	p.gem(22, 7, 2.2, EMBER)
	p.bar(18, 31, 1.6, 5, BRASS, 0, 1)
	p.disc(18, 33.4, 2.6, BRASS)
end

function draw.dying(p)
	p.disc(18, 18, 16, Color3.fromHex("1e1a24"))
	p.disc(18, 22, 9.6, Color3.fromHex("4a2f28"))
	p.bar(14, 28, 15, 4, LEATHER, 18, 1)
	p.bar(22, 28, 15, 4, LEATHER, -18, 1)
	p.gem(18, 21, 5.4, Color3.fromHex("ff8a4a"))
	p.gem(18, 22, 2.6, Color3.fromHex("fff0c6"))
	p.disc(12, 11, 1, EMBER)
	p.disc(24.6, 8.6, 0.8, EMBER)
end

function draw.theatre(p)
	local red, deep = Color3.fromHex("b8453c"), Color3.fromHex("8f2f3a")
	p.bar(18, 18, 30, 26, Color3.fromHex("2a1a1c"), 0, 2)
	p.disc(18, 19, 7.6, PARCHMENT)
	p.disc(15, 17.4, 1.3, DARK)
	p.disc(21, 17.4, 1.3, DARK)
	p.bar(18, 22.6, 6.4, 1.8, red, 0, 1)
	p.bar(5.6, 18, 5.6, 27, red, 0, 2)
	p.bar(30.4, 18, 5.6, 27, red, 0, 2)
	p.bar(9, 14, 3, 18, deep, 10, 1)
	p.bar(27, 14, 3, 18, deep, -10, 1)
	p.bar(18, 5.4, 32, 4.6, BRASS, 0, 2)
end

function draw.observatory(p)
	local night = Color3.fromHex("33406e")
	p.disc(18, 19, 14, night)
	p.bar(18, 28.6, 31, 9, Color3.fromHex("8a7c4c"), 0, 2)
	p.bar(20.4, 15.6, 5, 17, BRASS, 42, 2)
	p.disc(26.4, 9, 3.2, Color3.fromHex("cfe8ff"))
	p.gem(11, 13.4, 3.6, Color3.fromHex("ffffff"))
	p.gem(14.6, 21, 2.2, Color3.fromHex("ffe9b0"))
	p.disc(17.6, 8.6, 0.9, Color3.fromHex("ffffff"))
end

function draw.calling_lifelight(p)
	local leaf = Color3.fromHex("a8e0b0")
	p.disc(18, 18, 13, Color3.fromHex("3c5a44"))
	p.bar(18, 18, 6, 17, leaf, 0, 2)
	p.bar(18, 18, 17, 6, leaf, 0, 2)
	p.gem(30, 7, 5, Color3.fromHex("fff0c6"))
end

-- Draws one. `scale` makes it larger than its 36 x 36.
function Icons.draw(name: string, parent: Instance, at: UDim2, scale: number?, props: { [string]: any }?): Frame
	local box = Ui.frame(parent, {
		Name = "Icon",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = at,
		Size = UDim2.fromOffset(36, 36),
		BackgroundTransparency = 1,
	})
	if props then
		for k, v in props do
			(box :: any)[k] = v
		end
	end
	if scale and scale ~= 1 then
		local s = Instance.new("UIScale")
		s.Scale = scale
		s.Parent = box
	end
	(draw[name] or draw.more)(pen(box))
	return box
end

function Icons.has(name: string): boolean
	return draw[name] ~= nil
end

-- A spellbook in its own colour.
function Icons.book(parent: Instance, at: UDim2, color: Color3, scale: number?): Frame
	local box = Icons.draw("none", parent, at, scale)
	for _, child in box:GetChildren() do
		if child:IsA("GuiObject") then
			child:Destroy()
		end
	end
	book(pen(box), color:Lerp(Color3.new(), 0.45), color:Lerp(Color3.new(), 0.2))
	return box
end

-- What a card is about, as the original shows it: a gem in the card's own
-- colour, in a dark well with a broken ring turning round it. A spellbook
-- lies open in the well instead, and `icon` puts one of these pictures there.
function Icons.medallion(parent: Instance, at: UDim2, color: Color3, isBook: boolean?, icon: string?): Frame
	local well = Ui.circle(parent, Vector2.zero, 34, Color3.fromHex("12170f"), { Position = at, BackgroundTransparency = 0.4 })
	well.Name = "Medallion"
	local arc = Ui.circle(well, Vector2.new(34, 34), 40, color, { BackgroundTransparency = 1 })
	Ui.stroke(arc, color, 1.6)
	local gap = Instance.new("UIGradient")
	if Lamplight.round then
		gap.Type = Enum.GradientType.Conical
	end
	gap.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 1),
		NumberSequenceKeypoint.new(0.06, 0.45),
		NumberSequenceKeypoint.new(0.66, 0.45),
		NumberSequenceKeypoint.new(0.72, 1),
		NumberSequenceKeypoint.new(1, 1),
	})
	gap.Rotation = 140
	gap.Parent = (arc :: any).UIStroke
	Motion.turn(gap, 16)
	if isBook then
		Icons.book(well, UDim2.fromOffset(34, 35), color, 1.25)
		return well
	end
	if icon then
		Icons.draw(icon, well, UDim2.fromOffset(34, 34), 1.35)
		return well
	end
	Ui.diamond(well, Vector2.new(34, 36), 26, Color3.fromHex("1c221c"))
	local rim = Ui.diamond(well, Vector2.new(34, 34), 24, color, { BackgroundTransparency = 1 })
	Ui.stroke(rim, color, 1.6)
	local gem = Ui.diamond(well, Vector2.new(34, 34), 14, color)
	Ui.diamond(well, Vector2.new(31, 29), 4, color:Lerp(Color3.new(1, 1, 1), 0.65))
	Motion.breathe(gem)
	return well
end

return Icons
