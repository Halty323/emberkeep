--!strict
-- Roblox badges. tools/sync_roblox.py makes them and writes their ids to
-- AssetIds. A badge with no id yet (0) is skipped, so the game runs before
-- any exist.

local AssetIds = require(script.Parent.AssetIds)

export type Badge = { key: string, name: string, description: string, id: number }

-- What a finished climb tells the badge check.
export type Climb = {
	won: boolean,
	bossKilled: boolean,
	floorsCleared: number,
	heat: number,
	daily: boolean,
	partySize: number,
	secrets: number,
	bargains: number,
	trialsWon: number,
	reactionsKnown: number, -- of the twelve, ever
	relicsKnown: number, -- discovered, ever
	reactionsTotal: number,
	relicsTotal: number,
	raids: { [string]: boolean }?, -- raid difficulties cleared, ever
}

local Badges = {}

local function badge(key: string, name: string, description: string): Badge
	return { key = key, name = name, description = description, id = AssetIds.badges[key] or 0 }
end

Badges.list = {
	badge("first_climb", "First Steps", "Finish your first climb, however it ends."),
	badge("first_boss", "Warden Breaker", "Defeat a boss."),
	badge("top_floor", "The Last Hearth", "Reach the fifth floor."),
	badge("first_win", "Carry the Light Home", "Win a climb."),
	badge("heat_5", "Kindled", "Win a climb at heat 5 or higher."),
	badge("heat_10", "Inferno", "Win a climb at heat 10."),
	badge("secret", "Hidden Passage", "Bomb your way into a secret room."),
	badge("bargain", "Deal with Death", "Strike a bargain at a dark altar."),
	badge("trial", "Death Keeps Its Word", "Win one of Death's trials."),
	badge("together", "Many Hands", "Finish a climb with friends."),
	badge("daily", "Every Day a Tower", "Finish a daily climb."),
	badge("reactions", "What Meets, and What It Makes", "Set off all twelve reactions."),
	badge("relics_40", "Collector", "Discover 40 relics."),
	badge("relics_all", "The Things We Carry", "Discover every relic."),
	badge("paintings", "Quiet Hours", "Look at all ten of the tower's paintings."),
	badge("raid_normal", "The Crown Is Broken", "Clear all three wings of the Hollow Crown in one week."),
	badge("raid_heroic", "Unruled", "Clear all three wings of the Hollow Crown on Heroic in one week."),
	badge("raid_mythic", "Nobody's Subjects", "Clear all three wings of the Hollow Crown on Mythic in one week."),
}

Badges.byKey = {} :: { [string]: Badge }
for _, b in Badges.list do
	Badges.byKey[b.key] = b
end

-- The badges a climb has earned (whether or not they are already owned).
function Badges.earned(c: Climb): { string }
	local out = { "first_climb" }
	local function give(key: string, yes: boolean)
		if yes then
			table.insert(out, key)
		end
	end
	give("first_boss", c.bossKilled)
	give("top_floor", c.floorsCleared >= 4)
	give("first_win", c.won)
	give("heat_5", c.won and c.heat >= 5)
	give("heat_10", c.won and c.heat >= 10)
	give("secret", c.secrets > 0)
	give("bargain", c.bargains > 0)
	give("trial", c.trialsWon > 0)
	give("together", c.partySize > 1)
	give("daily", c.daily)
	give("reactions", c.reactionsKnown >= c.reactionsTotal)
	give("relics_40", c.relicsKnown >= 40)
	give("relics_all", c.relicsKnown >= c.relicsTotal)
	for _, id in { "normal", "heroic", "mythic" } do
		give(`raid_{id}`, c.raids ~= nil and c.raids[id] == true)
	end
	return out
end

return Badges
