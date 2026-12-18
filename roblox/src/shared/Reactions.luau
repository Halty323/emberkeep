--!strict
-- Elements meeting on a foe react (docs/COMBINATIONS.md and
-- scripts/items/synergies.gd). A foe carries the elements that last touched
-- it for four seconds; when a different element lands, the two react and the
-- element it carried is used up. Elements that land in the same blow never
-- react with each other.
--
-- Elements come from spellbooks and relics (ember, frost, venom, storm,
-- tide, glass, radiance, wax) and from the floor: a foe standing in water is
-- soaked (tide), in wax waxed, on ice chilled (frost).
--
-- In co-op a teammate's element reacts with yours, and that pays bonus XP.

export type Reaction = { id: string, name: string, color: Color3, description: string, a: string, b: string }

local Reactions = {}

local function reaction(id: string, a: string, b: string, name: string, color: string, description: string): Reaction
	return { id = id, a = a, b = b, name = name, color = Color3.fromHex(color), description = description }
end

Reactions.list = {
	shatter = reaction("shatter", "frost", "ember", "Shatter", "ffd2b8", "A heavy burst on the foe, which also strikes foes beside it"),
	steam = reaction("steam", "ember", "tide", "Steam", "e8eef0", "Scalding steam hurts and slows everything near"),
	blight = reaction("blight", "ember", "venom", "Blight", "c8d65a", "Fire and poison spread to every foe close by, and scorch them"),
	overload = reaction("overload", "ember", "storm", "Overload", "ffb8f0", "The foe explodes"),
	wildfire = reaction("wildfire", "ember", "wax", "Wildfire", "ffb050", "It burns long and hot and pools burning wax beneath it"),
	freeze = reaction(
		"freeze",
		"frost",
		"tide",
		"Freeze",
		"bff0ff",
		"Frozen solid: no movement or attacks, and 50% more damage taken (bosses freeze only briefly)"
	),
	brittle = reaction("brittle", "frost", "venom", "Brittle", "d0f0c8", "40% more damage taken for five seconds"),
	set = reaction("set", "frost", "wax", "Set Fast", "f0e8d0", "Held in place"),
	surge = reaction(
		"surge",
		"storm",
		"tide",
		"Surge",
		"a8d8ff",
		"Lightning strikes every soaked foe in the room, and every foe standing in water"
	),
	prism = reaction("prism", "glass", "radiance", "Prism", "fff4d8", "Six seeking beams burst from the foe"),
	flare = reaction("flare", "radiance", "*", "Flare", "fff0c0", "Laid bare: 30% more damage taken for five seconds"),
	refract = reaction("refract", "glass", "*", "Refract", "d8f8ff", "Four shards burst out, carrying the element that struck"),
} :: { [string]: Reaction }

-- The order reactions are listed in the journal.
Reactions.ORDER = { "shatter", "steam", "blight", "overload", "wildfire", "freeze", "brittle", "set", "surge", "prism", "flare", "refract" }

-- The reaction between two elements, if any (order does not matter). The
-- named pairs come first; radiance with anything else flares, glass with
-- anything else refracts.
function Reactions.between(a: string, b: string): Reaction?
	if a == b then
		return nil
	end
	for _, id in Reactions.ORDER do
		local r = Reactions.list[id]
		if r.b ~= "*" and ((r.a == a and r.b == b) or (r.a == b and r.b == a)) then
			return r
		end
	end
	if a == "radiance" or b == "radiance" then
		return Reactions.list.flare
	end
	if a == "glass" or b == "glass" then
		return Reactions.list.refract
	end
	return nil
end

-- Given the marks a foe carries ({ element = expiry time }) and the
-- elements of a new hit, the reaction to trigger, the carried element it
-- uses up and the element that set it off. Marks are checked in a stable
-- order so a hit always picks the same reaction.
function Reactions.find(marks: { [string]: number }, now: number, incoming: { string }): (Reaction?, string?, string?)
	local carried: { string } = {}
	for element, expires in marks do
		if expires > now and not table.find(incoming, element) then
			table.insert(carried, element)
		end
	end
	table.sort(carried)
	for _, held in carried do
		for _, element in incoming do
			local found = Reactions.between(held, element)
			if found then
				return found, held, element
			end
		end
	end
	return nil, nil, nil
end

return Reactions
