--!strict
-- Draws a guild's emblem from plain frames, the same on the banners in the
-- Hearth and in the guild screen. Guilds.SHAPES holds the shapes.

local Guilds = require(script.Parent.Guilds)

local GuildKit = {}

function GuildKit.cloth(emblem: Guilds.Emblem): Color3
	return Color3.fromHex(Guilds.clothById[emblem.cloth].hex)
end

function GuildKit.metal(emblem: Guilds.Emblem): Color3
	return Color3.fromHex(Guilds.metalById[emblem.metal].hex)
end

-- An emblem from the text on a player's GuildEmblem attribute.
function GuildKit.read(text: any): Guilds.Emblem
	local parts = if type(text) == "string" then string.split(text, ":") else {}
	return Guilds.cleanEmblem({ shape = parts[1], cloth = parts[2], metal = parts[3] })
end

-- A square frame holding the emblem, as large as fits in the middle of
-- `parent`. The cloth itself is the caller's: it is behind the frame.
function GuildKit.draw(parent: Instance, emblem: Guilds.Emblem): Frame
	local square = Instance.new("Frame")
	square.Name = "Emblem"
	square.BackgroundTransparency = 1
	square.AnchorPoint = Vector2.new(0.5, 0.5)
	square.Position = UDim2.fromScale(0.5, 0.5)
	square.Size = UDim2.fromScale(1, 1)
	local aspect = Instance.new("UIAspectRatioConstraint")
	aspect.AspectRatio = 1
	aspect.Parent = square
	local cloth, metal = GuildKit.cloth(emblem), GuildKit.metal(emblem)
	for i, piece in Guilds.shapeById[emblem.shape].pieces do
		local f = Instance.new("Frame")
		f.BorderSizePixel = 0
		f.AnchorPoint = Vector2.new(0.5, 0.5)
		f.Position = UDim2.fromScale(piece.x, piece.y)
		f.BackgroundColor3 = if piece.cut then cloth else metal
		f.ZIndex = i + 1
		local w, h = piece.w, piece.h
		if piece.k == "d" then
			-- A diamond as wide as the piece is a turned square.
			w, h = w / math.sqrt(2), h / math.sqrt(2)
			f.Rotation = 45
		else
			f.Rotation = piece.turn or 0
		end
		f.Size = UDim2.fromScale(w, h)
		if piece.k == "c" then
			local round = Instance.new("UICorner")
			round.CornerRadius = UDim.new(0.5, 0)
			round.Parent = f
		end
		f.Parent = square
	end
	square.Parent = parent
	return square
end

return GuildKit
