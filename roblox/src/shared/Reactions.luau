--!strict
-- Elements meeting on a foe react (docs/COMBINATIONS.md). A foe carries the
-- elements that last touched it for four seconds; when a different element
-- lands, the two react and the element it carried is used up. Elements that
-- land in the same blow never react with each other.
--
-- In co-op a teammate's element reacts with yours, and that pays bonus XP.

export type Reaction = { id: string, name: string, color: Color3, description: string }

local Reactions = {}

Reactions.list = {
	shatter = {
		id = "shatter",
		name = "Shatter",
		color = Color3.fromHex("bfeaff"),
		description = "A heavy burst on the foe, which also strikes foes beside it",
	},
	overload = { id = "overload", name = "Overload", color = Color3.fromHex("d6c8ff"), description = "The foe explodes" },
	blight = {
		id = "blight",
		name = "Blight",
		color = Color3.fromHex("c6e070"),
		description = "Fire and poison spread to every foe close by, and scorch them",
	},
	brittle = { id = "brittle", name = "Brittle", color = Color3.fromHex("e0f4ff"), description = "40% more damage taken for five seconds" },
} :: { [string]: Reaction }

local PAIRS: { [string]: string } = {
	["frost+ember"] = "shatter",
	["ember+storm"] = "overload",
	["ember+venom"] = "blight",
	["frost+venom"] = "brittle",
}

-- The reaction between two elements, if any (order does not matter).
function Reactions.between(a: string, b: string): Reaction?
	local id = PAIRS[`{a}+{b}`] or PAIRS[`{b}+{a}`]
	return if id then Reactions.list[id] else nil
end

-- Given the marks a foe carries ({ element = expiry time }) and the
-- elements of a new hit, the reaction to trigger and the carried element it
-- uses up. Marks are checked in a stable order so a hit always picks the
-- same reaction.
function Reactions.find(marks: { [string]: number }, now: number, incoming: { string }): (Reaction?, string?)
	local carried: { string } = {}
	for element, expires in marks do
		if expires > now and not table.find(incoming, element) then
			table.insert(carried, element)
		end
	end
	table.sort(carried)
	for _, held in carried do
		for _, element in incoming do
			local reaction = Reactions.between(held, element)
			if reaction then
				return reaction, held
			end
		end
	end
	return nil, nil
end

return Reactions
