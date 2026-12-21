--!strict
-- Made by tools/sync_roblox.py, which creates these on Roblox and writes
-- their ids here (README, "Shop, sounds and paintings"). Do not edit by
-- hand: the next run would write over it. An empty table is fine: what has
-- no id yet is left out of the game.

export type Ids = { [string]: number }

return {
	products = {} :: Ids,
	passes = {} :: Ids,
	badges = {} :: Ids,
	audio = {} :: Ids,
	images = {} :: Ids,
}
