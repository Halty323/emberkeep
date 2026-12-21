--!strict
-- The Journey: a new player's first steps, one system at a time, in the
-- order the level gates open them. Each step pays a little; finishing them
-- all pays a starter lantern and a title.
--
-- Steps whose system is not in the game yet (`ready = false`) stay hidden
-- and never block the rest; they join when their update lands.

export type Step = { id: string, text: string, hint: string, ready: boolean }

local Journey = {}

Journey.STEP_EMBERS = 50
Journey.LANTERN = "lantern_journey"
Journey.TITLE = "title_wayfinder"

Journey.STEPS = {
	{ id = "climb", text = "Finish a climb", hint = "Step on a glowing pad, or press Climb on the bar.", ready = true },
	{ id = "tree", text = "Learn your first tree point", hint = "Open the Tree on the bar from level 2.", ready = true },
	{ id = "box", text = "Open a login box", hint = "Quests, then Calendar.", ready = true },
	{ id = "daily", text = "Climb the daily tower", hint = "The blue pad, from level 3.", ready = true },
	{ id = "cosmetic", text = "Wear a cosmetic", hint = "Open the Satchel (level 5).", ready = true },
	{ id = "heat", text = "Climb at heat 1", hint = "Win a climb, then choose heat on the Climb screen (level 5).", ready = true },
	{ id = "party", text = "Climb with someone", hint = "Share a pad with another player.", ready = true },
	{ id = "build", text = "Save a build", hint = "Tree, then Builds (level 8).", ready = true },
	{ id = "weekly", text = "Finish a weekly quest", hint = "Quests, then This week (level 5).", ready = true },
	{ id = "guild", text = "Join or found a guild", hint = "Open Guild on the bar.", ready = true },
	{
		id = "gauntlet",
		text = "Finish a floor of the Weekly Gauntlet",
		hint = "The red pad, from level 10. Events shows this week's twists.",
		ready = true,
	},
	{ id = "level20", text = "Reach level 20", hint = "Every climb pays XP, win or lose. Raids open then.", ready = true },
} :: { Step }

Journey.byId = {} :: { [string]: Step }
for _, s in Journey.STEPS do
	Journey.byId[s.id] = s
end

-- The next step to show, or nil when every ready step is done.
function Journey.next(done: { [string]: boolean }): Step?
	for _, s in Journey.STEPS do
		if s.ready and not done[s.id] then
			return s
		end
	end
	return nil
end

-- Whether the whole Journey (all twelve) is done.
function Journey.complete(done: { [string]: boolean }): boolean
	for _, s in Journey.STEPS do
		if not done[s.id] then
			return false
		end
	end
	return true
end

function Journey.counts(done: { [string]: boolean }): (number, number)
	local n, total = 0, 0
	for _, s in Journey.STEPS do
		if s.ready then
			total += 1
			if done[s.id] then
				n += 1
			end
		end
	end
	return n, total
end

return Journey
