--!strict
-- Leaderboards on every server: the daily climb's, the Gauntlet's and the
-- Mythic raid's, one for each league (Shared/Leagues), and the season's highest heat.
--
-- A board is an OrderedDataStore of best scores by user id. When the day or
-- the week is over, the first server that needs to know works out which
-- scores made the top tenth and the top hundredth and writes them down, so
-- everyone is measured against the same line. A player's profile remembers
-- the boards they are on (`standings`) and is paid the next time they are
-- in the Hearth.

local DataStoreService = game:GetService("DataStoreService")
local Players = game:GetService("Players")

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Cosmetics = require(Shared.Cosmetics)
local Leagues = require(Shared.Leagues)
local Net = require(Shared.Net)

local Boards = {}

Boards.ROWS = 10
Boards.KEEP = 12 -- standings a profile remembers (Progression.STANDINGS)
local CACHE_SECONDS = 60
local MAX_PAGES = 50 -- a page is 100 scores

export type Row = { userId: number, name: string, score: string }
export type Access = {
	get: (Player) -> any,
	update: (Player, (any) -> (), boolean?) -> (),
}

local notify = Net.event("Notify")
local GOLD = Color3.fromHex("ffd35a")

-- Names -------------------------------------------------------------------------

function Boards.daily(seed: number, league: string): string
	return `EmberkeepDaily_{seed}_{league}`
end

function Boards.gauntlet(week: number, league: string): string
	return `EmberkeepGauntlet_{week}_{league}`
end

function Boards.raid(week: number, league: string): string
	return `EmberkeepRaid_{week}_{league}`
end

function Boards.heat(season: number): string
	return `EmberkeepHeat_{season}`
end

local function ordered(board: string): OrderedDataStore
	return DataStoreService:GetOrderedDataStore(board)
end

-- How many climbers each board holds, and its closing lines.
local function facts(): DataStore
	return DataStoreService:GetDataStore("EmberkeepBoardFacts")
end

-- Posting -------------------------------------------------------------------------

function Boards.post(board: string, userId: number, score: number)
	local entered = false
	local ok, err = pcall(function()
		ordered(board):UpdateAsync(tostring(userId), function(old: any)
			entered = old == nil
			if type(old) == "number" and old >= score then
				return nil
			end
			return math.floor(score)
		end)
	end)
	if not ok then
		warn(`[Emberkeep] Posting to {board} failed:`, err)
		return
	end
	if entered then
		pcall(function()
			facts():IncrementAsync(`n_{board}`, 1)
		end)
	end
end

-- Puts a score on a board, and remembers on the profile to look when the
-- board closes.
function Boards.enter(player: Player, data: any, kind: string, board: string, score: number, closes: number)
	local mine = nil
	for _, s in data.standings do
		if s.board == board then
			mine = s
		end
	end
	if mine then
		mine.score = math.max(mine.score, score)
	else
		while #data.standings >= Boards.KEEP do
			table.remove(data.standings, 1)
		end
		table.insert(data.standings, { board = board, kind = kind, score = score, closes = closes })
	end
	task.spawn(Boards.post, board, player.UserId, score)
end

-- Reading --------------------------------------------------------------------------

local names: { [number]: string } = {}
local cache: { [string]: { at: number, rows: { Row } } } = {}

local function nameOf(userId: number): string
	if not names[userId] then
		local ok, name = pcall(function()
			return Players:GetNameFromUserIdAsync(userId)
		end)
		if not ok then
			return "A climber"
		end
		names[userId] = name
	end
	return names[userId]
end

-- The top of a board, best first, with each score as `text` writes it. Kept
-- for a minute, so the Hearth's wall and every open screen share one read.
function Boards.top(board: string, text: (number) -> string): { Row }
	local have = cache[board]
	if have and os.clock() - have.at < CACHE_SECONDS then
		return have.rows
	end
	local rows: { Row } = {}
	local ok, err = pcall(function()
		for _, entry in ordered(board):GetSortedAsync(false, Boards.ROWS):GetCurrentPage() :: { any } do
			local id = tonumber(entry.key)
			if id then
				table.insert(rows, { userId = id, name = nameOf(id), score = text(entry.value) })
			end
		end
	end)
	if not ok then
		warn(`[Emberkeep] Reading {board} failed:`, err)
	end
	cache[board] = { at = os.clock(), rows = rows }
	return rows
end

-- Closing ----------------------------------------------------------------------------

local lines: { [string]: Leagues.Cutoffs } = {}

-- The scores that earned a place on a closed board, or nil if the stores do
-- not answer.
local function cutoffs(board: string): Leagues.Cutoffs?
	if lines[board] then
		return lines[board]
	end
	local ok, result = pcall(function()
		local saved = facts():GetAsync(`c_{board}`) :: any
		if type(saved) == "table" then
			return { top1 = saved.top1 or 0, top10 = saved.top10 or 0 }
		end
		local entrants = (facts():GetAsync(`n_{board}`) :: any) or 0
		local places = Leagues.placesFor(entrants, 0.1)
		local scores = {}
		local pages = ordered(board):GetSortedAsync(false, 100) :: any
		for _ = 1, MAX_PAGES do
			for _, entry in pages:GetCurrentPage() do
				table.insert(scores, entry.value)
			end
			if #scores >= places or pages.IsFinished then
				break
			end
			pages:AdvanceToNextPageAsync()
		end
		-- The count is kept apart from the scores, so never trust it below
		-- what was just read.
		local cut = Leagues.cutoffs(scores, math.max(entrants, if pages.IsFinished then #scores else 0))
		-- Another server may have written its line first: that one stands.
		local agreed = facts():UpdateAsync(`c_{board}`, function(old: any)
			return if type(old) == "table" then old else cut
		end) :: any
		return { top1 = agreed.top1, top10 = agreed.top10 }
	end)
	if not ok then
		warn(`[Emberkeep] Closing {board} failed:`, result)
		return nil
	end
	lines[board] = result
	return result
end

local PLACE = { top1 = "hundredth", top10 = "tenth" }
local BOARD = { daily = "a daily climb", gauntlet = "a week's Gauntlet", raid = "a week's Mythic raid" }

-- Pays what a player's closed boards earned them. Yields.
function Boards.settle(player: Player, access: Access)
	local data = access.get(player)
	if not data then
		return
	end
	local now = os.time()
	for _, standing in table.clone(data.standings) do
		if standing.closes > now then
			continue
		end
		local cut = cutoffs(standing.board)
		if not cut then
			continue -- kept, and tried again next time
		end
		local place = Leagues.earned(standing.score, cut)
		access.update(player, function(profile)
			-- Only once, however many times this was asked for.
			local at = nil
			for i, s in profile.standings do
				if s.board == standing.board then
					at = i
				end
			end
			if not at then
				return
			end
			table.remove(profile.standings, at)
			local prizes = Leagues.PRIZES[standing.kind]
			if not place or not prizes then
				return
			end
			local gains = {}
			local embers = 0
			for _, key in if place == "top1" then { "top1", "top10" } else { "top10" } do
				local prize = prizes[key]
				if not prize then
					continue
				end
				if profile.owned[prize.cosmetic] then
					embers += prize.embers
				else
					profile.owned[prize.cosmetic] = true
					table.insert(gains, Cosmetics.byId[prize.cosmetic].name)
				end
			end
			if embers > 0 then
				profile.embers += embers
				table.insert(gains, `{embers} Embers`)
			end
			notify:FireClient(player, {
				title = "Top of the board",
				line = `You finished {BOARD[standing.kind]} in the top {PLACE[place]} of your league: {table.concat(gains, " and ")}.`,
				color = GOLD,
				kind = "banner",
			})
		end, true)
	end
end

return Boards
