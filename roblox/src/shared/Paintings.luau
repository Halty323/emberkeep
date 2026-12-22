--!strict
-- The paintings of the tower: ten works in the public domain, hung where a
-- floor rests and in its hidden galleries (painting_library.gd and
-- collection_service.gd in the Godot game). Looking at one keeps it for good
-- and pays a few Embers the first time; the whole set gives a nameplate.
--
-- The pictures are in assets/paintings and get their ids from
-- tools/sync_roblox.py. Until a picture is uploaded its frame is covered
-- with a dust cloth. Two works of the Godot game's twelve are left out
-- because of Roblox's rules on nudity and romance: The Birth of Venus and
-- The Kiss.
--
-- The set never grows: a new work would go in a set of its own, so nobody
-- loses a prize they have earned.

local AssetIds = require(script.Parent.AssetIds)
local Rng = require(script.Parent.Rng)

export type Painting = {
	id: string,
	title: string,
	artist: string,
	date: string,
	holding: string, -- where the real one hangs
	aspect: number, -- width over height
	caption: string,
}

type Profile = { embers: number, paintings: { [string]: boolean }, owned: { [string]: any } }

local Paintings = {}

Paintings.EMBERS = 15 -- for the first look at each
Paintings.PRIZE = "nameplate_gilt" -- for all of them

local function work(id: string, title: string, artist: string, date: string, holding: string, aspect: number, caption: string): Painting
	return { id = id, title = title, artist = artist, date = date, holding = holding, aspect = aspect, caption = caption }
end

Paintings.list = {
	work(
		"mona_lisa",
		"Mona Lisa",
		"Leonardo da Vinci",
		"c. 1503–1519",
		"Musée du Louvre, Paris",
		0.673,
		"A woman sits before a hazy, winding landscape, modelled with soft transitions of light and shadow."
	),
	work(
		"last_supper",
		"The Last Supper",
		"Leonardo da Vinci",
		"1495–1498",
		"Santa Maria delle Grazie, Milan",
		1.839,
		"Thirteen friends at one table, in the moment after hard news. Painted straight onto a dining hall's wall, it began to flake within decades."
	),
	work(
		"girl_pearl",
		"Girl with a Pearl Earring",
		"Johannes Vermeer",
		"c. 1665",
		"Mauritshuis, The Hague",
		0.846,
		"A girl in a blue and yellow turban turns toward the viewer; light catches a large pearl at her ear."
	),
	work(
		"night_watch",
		"The Night Watch",
		"Rembrandt van Rijn",
		"1642",
		"Rijksmuseum, Amsterdam",
		1.229,
		"The militia company of Captain Frans Banninck Cocq sets out, its figures caught in raking light and deep shadow."
	),
	work(
		"las_meninas",
		"Las Meninas",
		"Diego Velázquez",
		"1656",
		"Museo Nacional del Prado, Madrid",
		0.868,
		"The young Infanta stands among her attendants while the painter works at a vast canvas; the king and queen appear in a mirror."
	),
	work(
		"starry_night",
		"The Starry Night",
		"Vincent van Gogh",
		"1889",
		"The Museum of Modern Art, New York",
		1.263,
		"A swirling night sky rolls above a small village and a flame-like cypress."
	),
	work(
		"impression_sunrise",
		"Impression, Sunrise",
		"Claude Monet",
		"1872",
		"Musée Marmottan Monet, Paris",
		1.289,
		"An orange sun rises over the hazy port of Le Havre; the title later gave the Impressionists their name."
	),
	work(
		"woman_with_parasol",
		"Woman with a Parasol",
		"Claude Monet",
		"1875",
		"National Gallery of Art, Washington",
		0.807,
		"Camille Monet and the couple's son stand on a breezy hillside, seen from below against a bright, moving sky."
	),
	work(
		"scream_1893",
		"The Scream",
		"Edvard Munch",
		"1893",
		"National Museum, Oslo",
		0.806,
		"A figure on a bridge clutches its face beneath a blood-red evening sky."
	),
	work(
		"arnolfini_portrait",
		"The Arnolfini Portrait",
		"Jan van Eyck",
		"1434",
		"The National Gallery, London",
		0.742,
		"A merchant and a woman stand in a Bruges room; a round mirror on the back wall reflects the whole scene."
	),
} :: { Painting }

Paintings.byId = {} :: { [string]: Painting }
for _, p in Paintings.list do
	Paintings.byId[p.id] = p
end

-- The picture to show, or nil while it is not uploaded.
function Paintings.image(id: string): string?
	local asset = AssetIds.images[id]
	return if asset then `rbxassetid://{asset}` else nil
end

-- The largest size in a box that keeps the work's proportions.
function Paintings.fit(aspect: number, width: number, height: number): (number, number)
	if aspect >= width / height then
		return width, width / aspect
	end
	return height * aspect, height
end

-- What hangs on a floor: the works fewest of these climbers have seen, then
-- those that have not hung on an earlier floor of the climb. The order is
-- the climb's own, and never touches its other rolls.
function Paintings.hang(
	seed: number,
	floor: number,
	count: number,
	seen: { { [string]: boolean } },
	before: { [string]: boolean }
): { string }
	local ids = {}
	for _, p in Paintings.list do
		table.insert(ids, p.id)
	end
	Rng.derive("paintings", seed, floor):shuffle(ids)
	local rank = {}
	for i, id in ids do
		local known = 0
		for _, set in seen do
			known += if set[id] then 1 else 0
		end
		rank[id] = known * 1000 + (if before[id] then 100 else 0) + i
	end
	table.sort(ids, function(a, b)
		return rank[a] < rank[b]
	end)
	return table.move(ids, 1, math.min(count, #ids), 1, {})
end

function Paintings.found(paintings: { [string]: boolean }): number
	local n = 0
	for _, p in Paintings.list do
		n += if paintings[p.id] then 1 else 0
	end
	return n
end

-- Gives the prize to whoever has the whole set and not the prize.
function Paintings.settle(profile: Profile): boolean
	if profile.owned[Paintings.PRIZE] or Paintings.found(profile.paintings) < #Paintings.list then
		return false
	end
	profile.owned[Paintings.PRIZE] = true
	return true
end

-- Someone looks at a painting. Says whether it was their first look, and
-- whether that finished the set.
function Paintings.look(profile: Profile, id: string): (boolean, boolean)
	if not Paintings.byId[id] or profile.paintings[id] then
		return false, false
	end
	profile.paintings[id] = true
	profile.embers += Paintings.EMBERS
	return true, Paintings.settle(profile)
end

return Paintings
