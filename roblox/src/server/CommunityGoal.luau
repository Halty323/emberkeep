--!strict
-- The week's community goal (Shared/Community): adds up what climbs on this
-- server did, writes it to the shared count about once a minute, and pays
-- everyone who helped once the goal is met.
--
-- The count is spread over a few DataStore keys, so that many servers can
-- add to it at the same moment. Clients read it from attributes on
-- ReplicatedStorage (GoalWeek, GoalTotal, GoalNeed).

local DataStoreService = game:GetService("DataStoreService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Community = require(Shared.Community)
local Daily = require(Shared.Daily)
local Net = require(Shared.Net)
local Rng = require(Shared.Rng)
local Season = require(Shared.Season)

local CommunityGoal = {}

CommunityGoal.FLUSH_SECONDS = 60
local SHARDS = 5

export type Access = {
	get: (Player) -> any,
	update: (Player, (any) -> (), boolean?) -> (),
}
export type Now = { week: number, stat: string, need: number, total: number }

local notify = Net.event("Notify")
local access: Access
local shard = Rng.hash(game.JobId) % SHARDS + 1
local pending: { [number]: number } = {} -- by week, not yet written
local scales: { [number]: number } = {}
local totals: { [number]: number } = {}
local closed: { [number]: boolean } = {} -- past weeks: whether the goal was met

local function weekNow(): number
	return Daily.weekOf(Daily.dayOf(os.time()))
end

local function store(): DataStore
	return DataStoreService:GetDataStore("EmberkeepCommunity")
end

-- These raise when the store does not answer; `flush` and `settle` catch it.

local function readTotal(week: number): number
	local total = 0
	for i = 1, SHARDS do
		total += (store():GetAsync(`w{week}_{i}`) :: any) or 0
	end
	return total
end

-- A week's scale, set by the first server to ask from how the last week went.
local function readScale(week: number): number
	if scales[week] then
		return scales[week]
	end
	local saved = store():GetAsync(`s{week}`) :: any
	if type(saved) ~= "number" then
		local before = (store():GetAsync(`s{week - 1}`) :: any) or 1
		local met = readTotal(week - 1) / Community.need(Community.goalOf(week - 1), before)
		local scale = Community.nextScale(before, met)
		saved = store():UpdateAsync(`s{week}`, function(old: any)
			return if type(old) == "number" then old else scale
		end)
	end
	scales[week] = saved
	return saved
end

local function needOf(week: number): number
	return Community.need(Community.goalOf(week), readScale(week))
end

-- Whether a past week's goal was met.
local function metIn(week: number): boolean
	if closed[week] == nil then
		-- Through its own scale only: a week nobody opened was not met.
		local scale = store():GetAsync(`s{week}`) :: any
		closed[week] = type(scale) == "number" and readTotal(week) >= Community.need(Community.goalOf(week), scale)
	end
	return closed[week]
end

function CommunityGoal.now(): Now
	local week = weekNow()
	local goal = Community.goalOf(week)
	return {
		week = week,
		stat = goal.stat,
		need = Community.need(goal, scales[week] or 1),
		total = (totals[week] or 0) + (pending[week] or 0),
	}
end

local function show()
	local now = CommunityGoal.now()
	ReplicatedStorage:SetAttribute("GoalWeek", now.week)
	ReplicatedStorage:SetAttribute("GoalNeed", now.need)
	ReplicatedStorage:SetAttribute("GoalTotal", now.total)
end

-- A climb's part, from inside its payout: `data` is the climber's profile.
function CommunityGoal.add(_player: Player, data: any, numbers: { [string]: number })
	local week = weekNow()
	local amount = math.max(0, math.floor(numbers[Community.goalOf(week).stat] or 0))
	if amount == 0 then
		return
	end
	Community.add(data.community, week, amount)
	pending[week] = (pending[week] or 0) + amount
	show()
end

local function pay(player: Player, profile: any)
	profile.embers += Community.EMBERS
	Season.addLight(profile.season, Community.LIGHT)
	notify:FireClient(player, {
		title = "The community goal is met",
		line = `Everyone who climbed helped. +{Community.EMBERS} Embers and +{Community.LIGHT} Light for your part.`,
		color = Community.COLOR,
		kind = "banner",
	})
end

-- Pays a player what the goal owes them, if anything. Yields.
function CommunityGoal.settle(player: Player)
	local data = access.get(player)
	if not data then
		return
	end
	local week = weekNow()
	local share = data.community
	-- A share from a week that has ended waits with `last`.
	local past = share.last or (if share.week < week and share.amount > 0 and not share.paid then share else nil)
	if past then
		local which = past.week
		local ok, met = pcall(metIn, which)
		if ok then
			access.update(player, function(profile)
				local mine = profile.community
				local owed = false
				if mine.last and mine.last.week == which then
					mine.last = nil
					owed = true
				elseif mine.week == which and not mine.paid then
					mine.paid = true
					owed = true
				end
				if owed and met then
					pay(player, profile)
				end
			end, true)
		end
	end
	if share.week == week and share.amount > 0 and not share.paid and scales[week] then
		if (totals[week] or 0) >= needOf(week) then
			access.update(player, function(profile)
				local mine = profile.community
				if mine.week == week and not mine.paid then
					mine.paid = true
					pay(player, profile)
				end
			end, true)
		end
	end
end

-- Writes what this server's climbs added, reads the count, and pays anyone
-- here it owes.
function CommunityGoal.flush()
	for week, amount in table.clone(pending) do
		pending[week] = nil
		local ok, err = pcall(function()
			store():IncrementAsync(`w{week}_{shard}`, amount)
		end)
		if not ok then
			pending[week] = (pending[week] or 0) + amount -- with the next one
			warn("[Emberkeep] Adding to the community goal failed:", err)
		end
	end
	local week = weekNow()
	pcall(function()
		readScale(week)
		totals[week] = readTotal(week)
	end)
	show()
	for _, player in Players:GetPlayers() do
		task.spawn(CommunityGoal.settle, player)
	end
end

function CommunityGoal.start(profiles: Access)
	access = profiles
	show()
	task.spawn(function()
		while true do
			CommunityGoal.flush()
			task.wait(CommunityGoal.FLUSH_SECONDS)
		end
	end)
	game:BindToClose(function()
		for week, amount in pending do
			pcall(function()
				store():IncrementAsync(`w{week}_{shard}`, amount)
			end)
		end
	end)
end

return CommunityGoal
