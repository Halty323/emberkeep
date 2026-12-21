--!nonstrict
-- Guilds on the server (rules in Shared/Guilds).
--
--   One record per guild in a DataStore, changed only inside UpdateAsync,
--   so two servers changing one guild both count. Its name and tag have
--   keys of their own, which is what makes them unique.
--   A server keeps a copy of each guild that has a member on it, reads it
--   again every minute, and shows it on the players as attributes: GuildId,
--   GuildName, GuildTag, GuildEmblem and GuildLevel. The nameplate, the
--   Hearth's banners and guild chat all follow those.
--   A profile remembers which guild its player is in. The record has the
--   last word: someone let in or removed while away finds out when they
--   next arrive, and a record that cannot be read changes nothing.
--
-- Every text a player typed goes through Roblox's filter before it is
-- saved, and again before it is shown.

local DataStoreService = game:GetService("DataStoreService")
local HttpService = game:GetService("HttpService")
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local TextService = game:GetService("TextService")

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Daily = require(Shared.Daily)
local Guilds = require(Shared.Guilds)
local Net = require(Shared.Net)

local Friends = require(script.Parent.Friends)
local Links = require(script.Parent.Links)
local Prompts = require(script.Parent.Prompts)
local Teleport = require(script.Parent.Teleport)

local GuildHall = {}

GuildHall.FLUSH_SECONDS = 2 -- climbs that end together are saved together
GuildHall.RETRY_SECONDS = 2
GuildHall.REFRESH_SECONDS = 60
GuildHall.NIGHT_SECONDS = 15
GuildHall.ASK_GAP = 0.2 -- seconds between two of a player's asks of one kind
GuildHall.BOARD_SECONDS = 120
GuildHall.BOARD_ROWS = 15

-- Profiles, handed in so this can run against test profiles.
export type Deps = {
	get: (player: Player, timeout: number?) -> any?,
	update: (player: Player, change: (any) -> (), show: boolean?) -> (),
	journey: (player: Player, data: any, step: string) -> (),
}
local deps: Deps

local event = Net.event("Guild")
local notify = Net.event("Notify")

local WARM = Color3.fromHex("f1cc8a")
local GOOD = Color3.fromHex("b7ddc0")
local BAD = Color3.fromHex("e0a18b")
local BUSY = "The guild halls are not answering. Try again in a moment."

local cache: { [string]: Guilds.Guild } = {} -- guilds with members here
local stamps: { [string]: number } = {} -- counts this server's changes, so an older read is dropped

local function tell(player: Player, title: string, line: string?, color: Color3?, kind: string?)
	if player.Parent then
		notify:FireClient(player, { title = title, line = line or "", color = color or WARM, kind = kind or "small" })
	end
end

local function weekNow(): number
	return Daily.weekOf(Daily.dayOf(os.time()))
end

-- The store ----------------------------------------------------------------------------

local STORE_NAME = "EmberkeepGuilds_v1"
local store: any = nil
-- In Studio without API access, guilds live in memory for the session.
local memory: { [string]: any }? = nil

local function copy(value: any): any
	if type(value) ~= "table" then
		return value
	end
	local out = {}
	for k, v in value do
		out[k] = copy(v)
	end
	return out
end

-- Runs `fn` on the store, trying three times. The first result says
-- whether it worked.
local function reach(what: string, fn: (any) -> any): (boolean, any)
	for attempt = 1, 3 do
		if memory then
			break
		end
		local ok, result = pcall(function()
			store = store or DataStoreService:GetDataStore(STORE_NAME)
			return fn(store)
		end)
		if ok then
			return true, result
		end
		warn(`[Emberkeep] Guilds: {what} failed (attempt {attempt}):`, result)
		if RunService:IsStudio() then
			warn("[Emberkeep] Guilds are kept in memory for this session.")
			memory = {}
		elseif attempt < 3 then
			task.wait(attempt * GuildHall.RETRY_SECONDS)
		end
	end
	return false, nil
end

local function read(key: string): (boolean, any)
	local ok, value = reach(`reading {key}`, function(ds)
		-- Straight from the store: another server may have just written it.
		local options = Instance.new("DataStoreGetOptions")
		options.UseCache = false
		return (ds:GetAsync(key, options))
	end)
	if memory then
		return true, copy(memory[key])
	end
	return ok, value
end

-- `fn` gets the value and returns the new one, or nil to leave it.
local function edit(key: string, fn: (any) -> any): boolean
	local ok = reach(`writing {key}`, function(ds)
		ds:UpdateAsync(key, fn)
		return nil
	end)
	if memory then
		local value = fn(copy(memory[key]))
		if value ~= nil then
			memory[key] = copy(value)
		end
		return true
	end
	return ok
end

local function erase(key: string)
	reach(`removing {key}`, function(ds)
		ds:RemoveAsync(key)
		return nil
	end)
	if memory then
		memory[key] = nil
	end
end

local function recordKey(id: string): string
	return `g_{id}`
end

local function nameKey(name: string): string
	return `name_{Guilds.nameKey(name)}`
end

local function tagKey(tag: string): string
	return `tag_{tag}`
end

-- Reads a guild. The second result is false when the store did not answer,
-- which is not the same as the guild being gone.
local function fetch(id: string): (Guilds.Guild?, boolean)
	local stamp = stamps[id]
	local ok, raw = read(recordKey(id))
	if not ok then
		return cache[id], false
	end
	if stamps[id] ~= stamp then
		-- Changed here while that was read: what we have is newer.
		return cache[id], cache[id] ~= nil
	end
	local g = Guilds.clean(raw)
	if g then
		Guilds.startWeek(g, weekNow(), os.time())
	end
	cache[id] = g
	return g, true
end

-- Applies a rule to a guild's record. Returns the guild as it now stands
-- (nil if it could not be saved, or is gone), whether the rule allowed it,
-- and why not.
local function change(id: string, rule: (Guilds.Guild, number) -> (boolean, string?)): (Guilds.Guild?, boolean, string?)
	local after: Guilds.Guild? = nil
	local allowed, why = false, nil
	local saved = edit(recordKey(id), function(raw)
		after, allowed, why = nil, false, nil
		local g = Guilds.clean(raw)
		if not g then
			why = "That guild is gone."
			return nil
		end
		local now = os.time()
		Guilds.startWeek(g, weekNow(), now)
		allowed, why = rule(g, now)
		after = g
		return if allowed or why == "requested" then g else nil
	end)
	if not saved then
		return nil, false, BUSY
	end
	if after and (allowed or why == "requested") then
		stamps[id] = (stamps[id] or 0) + 1
		cache[id] = if next(after.members) then after else nil
	end
	return after, allowed, why
end

-- Text --------------------------------------------------------------------------------------

local filtered: { [string]: string } = {}

-- Text as everyone may see it, or nil when the filter does not answer.
-- `by` is someone on this server: the author, or a guildmate showing it.
local function shown(text: string, by: Player): string?
	if text == "" then
		return ""
	end
	if not filtered[text] then
		local ok, result = pcall(function()
			return (TextService:FilterStringAsync(text, by.UserId) :: any):GetNonChatStringForBroadcastAsync()
		end)
		if not ok and RunService:IsStudio() then
			result = text -- test players have no account to filter for
		elseif not ok then
			warn("[Emberkeep] Filtering text failed:", result)
			return nil
		end
		filtered[text] = result
	end
	return filtered[text]
end

-- What a player sees ---------------------------------------------------------------------------

local function emblemText(e: Guilds.Emblem): string
	return `{e.shape}:{e.cloth}:{e.metal}`
end

-- One line about a guild for someone who is not in it.
local function rowOf(g: Guilds.Guild, viewer: Player): { [string]: any }
	local level = Guilds.levelOf(g.xp)
	return {
		id = g.id,
		name = shown(g.name, viewer) or "A guild",
		tag = shown(g.tag, viewer) or "",
		level = level,
		count = Guilds.count(g),
		slots = Guilds.slots(level),
		join = g.join,
		emblem = g.emblem,
		weekXp = g.weekXp,
	}
end

-- Which guildmates are playing, asked at most every 45 seconds a guild.
local around: { [string]: { at: number, where: { [string]: string } } } = {}
local function whereabouts(g: Guilds.Guild): { [string]: string }
	local known = around[g.id]
	if known and os.clock() - known.at < 45 then
		return known.where
	end
	local where = {}
	around[g.id] = { at = os.clock(), where = where }
	local asked = 0
	for id, m in g.members do
		if asked < 25 and os.time() - m.s < 86400 and not Players:GetPlayerByUserId(tonumber(id) :: number) then
			asked += 1
			task.spawn(function()
				local presence = Links.presenceOf(tonumber(id) :: number)
				where[id] = if presence then presence.where else nil
			end)
		end
	end
	return where
end

local function viewOf(g: Guilds.Guild, player: Player, paidWeek: number): { [string]: any }
	local level = Guilds.levelOf(g.xp)
	local rank = Guilds.rankOf(g, player.UserId)
	local where = whereabouts(g)
	local members = {}
	for id, m in g.members do
		local userId = tonumber(id) :: number
		local here = Players:GetPlayerByUserId(userId) ~= nil
		table.insert(members, {
			id = userId,
			name = m.n,
			rank = m.r,
			seen = m.s,
			week = m.w,
			total = m.t,
			where = if here then "here" else where[id],
		})
	end
	local requests = {}
	if rank == "leader" or rank == "officer" then
		for id, r in g.requests do
			table.insert(requests, { id = tonumber(id), name = r.n, at = r.at })
		end
	end
	local c = g.contract
	return {
		id = g.id,
		name = shown(g.name, player) or "Your guild",
		tag = shown(g.tag, player) or "",
		motd = shown(g.motd, player) or "",
		level = level,
		xp = g.xp,
		weekXp = g.weekXp,
		slots = Guilds.slots(level),
		join = g.join,
		emblem = g.emblem,
		rank = rank,
		members = members,
		requests = requests,
		raidAt = if g.raidAt and os.time() < g.raidAt + Guilds.RAID_OPEN then g.raidAt else nil,
		contract = if c
			then {
				text = Guilds.contractText(c),
				goal = c.goal,
				have = c.have,
				mine = c.by[tostring(player.UserId)] or 0,
				paid = paidWeek >= c.week,
			}
			else nil,
	}
end

-- Sends a player the guild they are in, or that they are in none and
-- which one they asked.
local function sendState(player: Player)
	local data = deps.get(player, 10)
	if not data then
		return
	end
	local g = if data.guild ~= "" then cache[data.guild] else nil
	local ask = nil
	if data.guild == "" and data.guildAsk ~= "" then
		local asked = cache[data.guildAsk] or fetch(data.guildAsk)
		if asked then
			ask = { id = asked.id, name = shown(asked.name, player) or "A guild" }
		end
	end
	local view = if g then viewOf(g, player, data.contractWeek) else nil
	if player.Parent then
		-- `unread`: in a guild the store has not told us about yet.
		event:FireClient(player, { op = "state", guild = view, ask = ask, unread = data.guild ~= "" and view == nil })
	end
end

local function wear(player: Player, g: Guilds.Guild?)
	if g then
		player:SetAttribute("GuildName", shown(g.name, player) or "A guild")
		player:SetAttribute("GuildTag", shown(g.tag, player) or "")
		player:SetAttribute("GuildEmblem", emblemText(g.emblem))
		player:SetAttribute("GuildLevel", Guilds.levelOf(g.xp))
		player:SetAttribute("GuildId", g.id)
	else
		for _, name in { "GuildId", "GuildName", "GuildTag", "GuildEmblem", "GuildLevel" } do
			player:SetAttribute(name, nil)
		end
	end
end

-- Pays a member the Marks a finished contract owes them.
local function pay(player: Player, g: Guilds.Guild)
	local data = deps.get(player, 0)
	while data do
		local week = Guilds.owed(g, player.UserId, data.contractWeek)
		if not week then
			return
		end
		deps.update(player, function(d)
			d.contractWeek = week
			d.marks += Guilds.CONTRACT_MARKS
		end, true)
		if data.contractWeek ~= week then
			return -- their profile is gone from here: another server pays
		end
		tell(
			player,
			"The guild's contract is done",
			`+{Guilds.CONTRACT_MARKS} Marks for your share. Spend them in the Valor shop, under Guild.`,
			WARM,
			"banner"
		)
	end
end

-- Shows every member on this server the guild as it now stands.
local function changed(id: string)
	local g = cache[id]
	for _, player in Players:GetPlayers() do
		local data = deps.get(player, 0)
		if g and data and data.guild == id and Guilds.rankOf(g, player.UserId) then
			task.spawn(function()
				wear(player, g)
				pay(player, g)
				sendState(player)
			end)
		end
	end
end

-- Membership -------------------------------------------------------------------------------------

-- The list of guilds looking for members, on every server.
local listedAt: { [string]: number } = {}
local function list(g: Guilds.Guild, by: Player, now: boolean?)
	if not now and os.clock() - (listedAt[g.id] or -math.huge) < 180 then
		return
	end
	listedAt[g.id] = os.clock()
	local row = rowOf(g, by)
	Links.setRecruiting(g.id, if g.join ~= "invite" and row.count < row.slots then row else nil)
end

local function withdraw(id: string, userId: number)
	task.spawn(change, id, function(g)
		return Guilds.withdraw(g, userId), nil
	end)
end

-- The player is on this guild's list: their profile says so from now on.
local function adopt(player: Player, g: Guilds.Guild)
	local before = ""
	local kept = false
	deps.update(player, function(data)
		kept = true
		before = data.guildAsk
		data.guild = g.id
		data.guildAsk = ""
		deps.journey(player, data, "guild")
	end, true)
	if not kept then
		return -- they have left; the profile they load next asks again
	end
	if before ~= "" and before ~= g.id then
		withdraw(before, player.UserId)
	end
	tell(player, `Welcome to {shown(g.name, player) or "the guild"}`, "Your climbs now count for it.", GOOD, "banner")
	changed(g.id)
end

local function drop(player: Player, title: string?, line: string?)
	deps.update(player, function(data)
		data.guild = ""
	end)
	wear(player, nil)
	if title then
		tell(player, title, line, BAD, "banner")
	end
	sendState(player)
end

-- Compares a player's profile with the guild's record and settles any
-- difference: let in, removed, or turned down while they were elsewhere.
-- `reading`, when given, reads the record once for several players.
local function check(player: Player, reading: ((string) -> (Guilds.Guild?, boolean))?)
	local get = reading or fetch
	local data = deps.get(player, 30)
	if not data then
		return
	end
	if data.guild ~= "" then
		local id = data.guild
		local g, answered = get(id)
		if not player.Parent or data.guild ~= id then
			return
		end
		if g and Guilds.rankOf(g, player.UserId) then
			wear(player, g)
			pay(player, g)
			sendState(player)
			list(g, player)
		elseif answered then
			drop(player, "You are no longer in the guild", "Find another, or found your own, under Guild.")
		end
	elseif data.guildAsk ~= "" then
		local id = data.guildAsk
		local g, answered = get(id)
		if not player.Parent or data.guild ~= "" or data.guildAsk ~= id then
			return
		end
		if g and Guilds.rankOf(g, player.UserId) then
			adopt(player, g)
		elseif answered and not (g and g.requests[tostring(player.UserId)]) then
			deps.update(player, function(d)
				d.guildAsk = ""
			end)
			tell(player, "Your request was not taken up", "There are more guilds under Guild, then Find.")
			sendState(player)
		end
	end
end

-- Tells whichever server a player is on to look at their guild again.
local function news(userId: number)
	local player = Players:GetPlayerByUserId(userId)
	if player then
		task.spawn(check, player)
		return
	end
	task.spawn(function()
		local presence = Links.presenceOf(userId)
		if presence and presence.job ~= game.JobId then
			Links.send(presence.job, "guildnews", { to = userId })
		end
	end)
end

Links.on("guildnews", function(message)
	local player = type(message.to) == "number" and Players:GetPlayerByUserId(message.to)
	if player then
		check(player)
	end
end)

-- Joins a guild, or asks to.
local function enter(player: Player, id: string)
	local data = deps.get(player, 5)
	if not data then
		return
	end
	if data.guild ~= "" then
		tell(player, "You are in a guild", "Leave it first, under Guild, then Members.", BAD)
		return
	end
	local g, ok, why = change(id, function(guild, now)
		if Guilds.rankOf(guild, player.UserId) then
			return true, nil
		end
		return Guilds.join(guild, player.UserId, player.DisplayName, now)
	end)
	if ok and g then
		if player.Parent then
			adopt(player, g)
		else
			withdraw(id, player.UserId)
		end
	elseif why == "requested" and g then
		local before = data.guildAsk
		deps.update(player, function(d)
			d.guildAsk = id
		end)
		if before ~= "" and before ~= id then
			withdraw(before, player.UserId)
		end
		tell(player, "Request sent", `{shown(g.name, player) or "The guild"}'s leader or an officer answers it.`)
		changed(id)
		sendState(player)
	else
		tell(player, "Can't join", why, BAD)
	end
end

-- Founding ------------------------------------------------------------------------------------------

-- Takes a name or tag for a guild. One held by a founding that never
-- finished is free again after two minutes.
local function reserve(key: string, id: string): (boolean, string?)
	local _, holder = read(key)
	local stale = nil
	if type(holder) == "table" and os.time() - (holder.at or 0) > 120 then
		local ok, raw = read(recordKey(holder.id))
		if ok and not Guilds.clean(raw) then
			stale = holder.id
		end
	end
	local taken = false
	local saved = edit(key, function(old)
		taken = type(old) == "table" and old.id ~= id and old.id ~= stale
		return if taken then nil else { id = id, at = os.time() }
	end)
	if not saved then
		return false, BUSY
	end
	return not taken, if taken then "taken" else nil
end

local function found(player: Player, message: any)
	local data = deps.get(player, 5)
	if not data or data.guild ~= "" then
		return
	end
	if (player:GetAttribute("Level") or 1) < Guilds.LEVEL then
		tell(player, `Founding opens at level {Guilds.LEVEL}`, "You can join a guild at any level.", BAD)
		return
	end
	if data.embers < Guilds.COST then
		tell(player, "Not enough Embers", `Founding a guild takes {Guilds.number(Guilds.COST)}.`, BAD)
		return
	end
	local name, tag = Guilds.cleanName(message.name), Guilds.cleanTag(message.tag)
	if not name then
		tell(player, "Choose another name", "Three to twenty letters, numbers and spaces.", BAD)
		return
	end
	if not tag then
		tell(player, "Choose another tag", "Three or four letters, A to Z.", BAD)
		return
	end
	local okName, okTag = shown(name, player), shown(tag, player)
	if not okName or not okTag then
		tell(player, "Can't check that name right now", "Try again in a moment.", BAD)
		return
	end
	if okName ~= name or okTag ~= tag then
		tell(player, "Choose another", `Roblox's text filter does not allow that {if okName ~= name then "name" else "tag"}.`, BAD)
		return
	end

	local id = string.gsub(HttpService:GenerateGUID(false), "-", "")
	local held = {}
	local function release()
		for _, key in held do
			erase(key)
		end
	end
	for _, want in { { nameKey(name), `The name {name}` }, { tagKey(tag), `The tag {tag}` } } do
		local ok, why = reserve(want[1], id)
		if not ok then
			release()
			if why == "taken" then
				tell(player, `{want[2]} is taken`, "Try another.", BAD)
			else
				tell(player, "Can't found it right now", why, BAD)
			end
			return
		end
		table.insert(held, want[1])
	end
	local g = Guilds.new(id, name, tag, player.UserId, player.DisplayName, os.time())
	Guilds.startWeek(g, weekNow(), os.time())
	if not edit(recordKey(id), function()
		return g
	end) then
		release()
		tell(player, "Can't found it right now", BUSY .. " Nothing was paid.", BAD)
		return
	end
	-- Paid for only once the guild is there, in the same step as joining it.
	local paid = false
	deps.update(player, function(d)
		if d.embers >= Guilds.COST and d.guild == "" then
			d.embers -= Guilds.COST
			paid = true
		end
	end, true)
	if not paid then
		erase(recordKey(id))
		release()
		return
	end
	stamps[id] = (stamps[id] or 0) + 1
	cache[id] = g
	adopt(player, g)
	list(g, player, true)
end

-- Leaving and closing -----------------------------------------------------------------------------------

local function leave(player: Player)
	local data = deps.get(player, 5)
	if not data or data.guild == "" then
		return
	end
	local id = data.guild
	local how = "left"
	local g, ok, why = change(id, function(guild)
		how = Guilds.leave(guild, player.UserId)
		return true, nil
	end)
	if not ok and why == BUSY then
		tell(player, "Can't leave right now", why, BAD)
		return
	end
	if g and how == "closed" then
		-- The record is saved with nobody in it, so nobody can join while
		-- its keys go.
		Links.setRecruiting(id, nil)
		erase(nameKey(g.name))
		erase(tagKey(g.tag))
		erase(recordKey(id))
	end
	drop(player)
	tell(player, "You left the guild", if how == "closed" then "You were the last one, so it is closed." else nil)
	changed(id)
end

-- Invites -------------------------------------------------------------------------------------------------

local function offer(player: Player, id: string, by: string)
	local data = deps.get(player, 5)
	if not data or data.guild ~= "" then
		return
	end
	local g = cache[id] or fetch(id)
	if not g or not player.Parent then
		return
	end
	local name = shown(g.name, player)
	if not name then
		return
	end
	Prompts.ask(player, {
		key = `guild:{id}`,
		title = `{by} invites you to {name}`,
		line = `[{shown(g.tag, player) or ""}] · guild level {Guilds.levelOf(g.xp)} · {Guilds.count(g)} members`,
		yes = "Join",
		no = "Not now",
		seconds = 30,
	}, function(answer)
		if answer then
			enter(player, id)
		end
	end)
end

Links.on("guildinvite", function(message)
	local player = type(message.to) == "number" and Players:GetPlayerByUserId(message.to)
	if player and type(message.guild) == "string" then
		offer(player, message.guild, tostring(message.name))
	end
end)

local invitedAt: { [string]: number } = {}
local function invite(player: Player, id: string, userId: number)
	local key = `{id}>{userId}`
	if os.clock() - (invitedAt[key] or -math.huge) < 45 then
		tell(player, "Give them a moment", "Your guild invited them just now.")
		return
	end
	local target = Players:GetPlayerByUserId(userId)
	if target and target:GetAttribute("GuildId") then
		tell(player, `{target.DisplayName} is in a guild`, "They would have to leave it first.")
		return
	end
	local presence = nil
	if not target then
		presence = if Friends.are(player, userId) then Links.presenceOf(userId) else nil
		if not presence then
			tell(player, "They are not in Emberkeep", "Invite them when they are playing.")
			return
		end
	end
	local _, ok, why = change(id, function(g, now)
		return Guilds.invite(g, player.UserId, userId, now)
	end)
	if not ok then
		tell(player, "Can't invite them", why, BAD)
		return
	end
	invitedAt[key] = os.clock()
	tell(player, "Invite sent", "It stays good for a week.")
	if target then
		offer(target, id, player.DisplayName)
	elseif presence then
		Links.send(presence.job, "guildinvite", { to = userId, guild = id, name = player.DisplayName })
	end
end

-- What climbs give the guild --------------------------------------------------------------------------------

local pending: { [string]: { [number]: { [string]: number } } } = {}
local flushing: { [string]: boolean } = {}

-- This week's order of guilds, kept apart from the records so it can be
-- read in order.
local function weekBoard(week: number): any
	return DataStoreService:GetOrderedDataStore(`EmberkeepGuildWeek_{week}`)
end

local function flush(id: string)
	local batch = pending[id]
	if not batch then
		return
	end
	pending[id] = nil
	local levelBefore = 0
	local g, ok, why = change(id, function(guild, now)
		levelBefore = Guilds.levelOf(guild.xp)
		for userId, numbers in batch do
			Guilds.contribute(guild, userId, numbers, weekNow(), now)
		end
		return true, nil
	end)
	if not ok then
		if why == BUSY then
			-- Kept for the next try, with whatever came in meanwhile.
			for userId, numbers in batch do
				GuildHall.add(id, userId, numbers)
			end
		end
		return
	end
	changed(id)
	local after = g and Guilds.levelOf(g.xp) or 0
	if g and after > levelBefore then
		local opens = {}
		for level = levelBefore + 1, after do
			for _, line in Guilds.opensAt(level) do
				table.insert(opens, line)
			end
		end
		for _, player in Players:GetPlayers() do
			if player:GetAttribute("GuildId") == id then
				tell(
					player,
					`{player:GetAttribute("GuildName")} is level {after}`,
					if #opens > 0 then `Opened: {table.concat(opens, ", ")}.` else nil,
					GOOD,
					"banner"
				)
			end
		end
	end
	if g and g.weekXp > 0 and not memory then
		local xp = g.weekXp
		pcall(function()
			weekBoard(g.week):UpdateAsync(id, function(old)
				return if type(old) == "number" and old >= xp then nil else xp
			end)
		end)
	end
end

local function flushSoon(id: string, seconds: number)
	if flushing[id] then
		return
	end
	flushing[id] = true
	task.delay(seconds, function()
		flushing[id] = nil
		flush(id)
		if pending[id] then
			flushSoon(id, 30)
		end
	end)
end

-- Adds a climb's numbers to what waits to be saved.
function GuildHall.add(id: string, userId: number, numbers: { [string]: number })
	local batch = pending[id] or {}
	pending[id] = batch
	local mine = batch[userId] or {}
	batch[userId] = mine
	for key, n in numbers do
		if type(n) == "number" then
			mine[key] = (mine[key] or 0) + n
		end
	end
end

-- A climb a member finished. Returns the guild's name for the results
-- screen, or nil if they have no guild.
function GuildHall.contribute(player: Player, numbers: { [string]: number }): string?
	local id = player:GetAttribute("GuildId")
	if type(id) ~= "string" then
		return nil
	end
	GuildHall.add(id, player.UserId, numbers)
	flushSoon(id, GuildHall.FLUSH_SECONDS)
	return player:GetAttribute("GuildName") :: string?
end

-- The week's leading guilds, read at most every two minutes.
local boardAt = -math.huge
local boardRows: { any } = {}
local boardBusy = false
local function board(viewer: Player): { any }
	if boardBusy or os.clock() - boardAt < GuildHall.BOARD_SECONDS then
		return boardRows
	end
	boardBusy = true
	local ok, page = pcall(function()
		return weekBoard(weekNow()):GetSortedAsync(false, GuildHall.BOARD_ROWS):GetCurrentPage()
	end)
	if ok then
		local rows = {}
		for _, entry in page do
			local answered, raw = read(recordKey(entry.key))
			local g = answered and Guilds.clean(raw)
			if g and viewer.Parent then
				local row = rowOf(g, viewer)
				row.weekXp = entry.value
				table.insert(rows, row)
			end
		end
		boardRows = rows
		boardAt = os.clock()
	end
	boardBusy = false
	return boardRows
end

-- What clients may ask ---------------------------------------------------------------------------------------

-- An officer's or leader's change to their own guild. `after` runs once it
-- is saved.
local function manage(player: Player, rule: (Guilds.Guild, number) -> (boolean, string?), after: ((Guilds.Guild) -> ())?)
	local data = deps.get(player, 5)
	if not data or data.guild == "" then
		return
	end
	local id = data.guild
	local g, ok, why = change(id, rule)
	if ok and g then
		changed(id)
		if after then
			after(g)
		end
	else
		tell(player, "That didn't work", why, BAD)
		-- What the player was looking at was out of date.
		if g then
			changed(id)
		end
	end
end

local ops: { [string]: (Player, any) -> () } = {}

function ops.state(player)
	sendState(player)
end

function ops.found(player, message)
	found(player, message)
end

function ops.join(player, message)
	if type(message.id) == "string" and #message.id <= 40 then
		enter(player, message.id)
	end
end

function ops.cancel(player)
	local data = deps.get(player, 5)
	if data and data.guildAsk ~= "" then
		withdraw(data.guildAsk, player.UserId)
		deps.update(player, function(d)
			d.guildAsk = ""
		end)
		sendState(player)
	end
end

function ops.leave(player)
	leave(player)
end

function ops.list(player)
	event:FireClient(player, { op = "list", rows = Links.recruiting() })
end

function ops.board(player)
	event:FireClient(player, { op = "board", rows = board(player) })
end

function ops.find(player, message)
	local tag = Guilds.cleanTag(message.tag)
	local row = nil
	if tag then
		local ok, holder = read(tagKey(tag))
		if ok and type(holder) == "table" then
			local answered, raw = read(recordKey(holder.id))
			local g = answered and Guilds.clean(raw)
			row = if g then rowOf(g, player) else nil
		end
	end
	if player.Parent then
		event:FireClient(player, { op = "search", tag = tag or "", row = row })
	end
end

function ops.invite(player, message)
	local data = deps.get(player, 5)
	if data and data.guild ~= "" and message.id then
		invite(player, data.guild, message.id)
	end
end

function ops.decide(player, message)
	manage(player, function(g, now)
		return Guilds.decide(g, player.UserId, message.id, message.yes == true, now)
	end, function()
		news(message.id)
	end)
end

function ops.remove(player, message)
	manage(player, function(g)
		return Guilds.remove(g, player.UserId, message.id)
	end, function()
		news(message.id)
	end)
end

function ops.rank(player, message)
	manage(player, function(g)
		return Guilds.setRank(g, player.UserId, message.id, tostring(message.rank))
	end, function()
		news(message.id)
	end)
end

function ops.lead(player, message)
	manage(player, function(g)
		return Guilds.setLead(g, player.UserId, message.id)
	end, function()
		news(message.id)
	end)
end

function ops.mode(player, message)
	manage(player, function(g)
		return Guilds.setJoin(g, player.UserId, tostring(message.join))
	end, function(g)
		list(g, player, true)
	end)
end

function ops.motd(player, message)
	local text = Guilds.cleanMotd(message.text)
	if not text then
		return
	end
	local ok = shown(text, player)
	if ok ~= text then
		tell(
			player,
			"Not posted",
			if ok then "Roblox's text filter does not allow that message." else "Can't check it right now. Try again in a moment.",
			BAD
		)
		return
	end
	manage(player, function(g)
		return Guilds.setMotd(g, player.UserId, text)
	end)
end

function ops.emblem(player, message)
	manage(player, function(g)
		return Guilds.setEmblem(g, player.UserId, message.emblem)
	end, function(g)
		list(g, player, true)
	end)
end

-- Raid nights: one hour, told to every member who is playing, and an
-- officer who gathers the guild in their Hearth.

function ops.raid(player, message)
	local at = message.at
	if at ~= nil and type(at) ~= "number" then
		return
	end
	manage(player, function(g, now)
		return Guilds.setRaid(g, player.UserId, at, now)
	end)
end

local gatheredAt: { [string]: number } = {}

function ops.gather(player)
	local g = cache[player:GetAttribute("GuildId") or ""]
	local rank = g and Guilds.rankOf(g, player.UserId)
	if not g or (rank ~= "leader" and rank ~= "officer") or Teleport.isRunServer() then
		return
	end
	local notice = Guilds.raidNotice(g.raidAt, os.time())
	if notice ~= "soon" and notice ~= "now" then
		tell(player, "It is not raid night yet", "You can gather the guild from ten minutes before.", BAD)
		return
	end
	if os.clock() - (gatheredAt[g.id] or -math.huge) < 60 then
		tell(player, "Give them a moment", "The guild was called just now.")
		return
	end
	gatheredAt[g.id] = os.clock()
	local here = Teleport.here()
	local call = { guild = g.id, vip = here.vip, name = player.DisplayName }
	for id, m in g.members do
		local userId = tonumber(id) :: number
		local member = Players:GetPlayerByUserId(userId)
		if member and member ~= player then
			tell(member, `{player.DisplayName} gathers the guild`, "Raid night. Meet at the Raid Portal.", WARM, "banner")
		elseif not member and os.time() - m.s < 7 * 86400 then
			task.spawn(function()
				local presence = Links.presenceOf(userId)
				if presence and presence.job ~= game.JobId then
					local letter = table.clone(call) :: any
					letter.to = userId
					Links.send(presence.job, "guildgather", letter)
				end
			end)
		end
	end
	tell(player, "The guild is called", "Everyone who is playing hears it.", GOOD)
end

Links.on("guildgather", function(message)
	local player = type(message.to) == "number" and Players:GetPlayerByUserId(message.to)
	if not player or player:GetAttribute("GuildId") ~= message.guild then
		return
	end
	if Teleport.isRunServer() then
		tell(player, `{message.name} gathers the guild`, "Raid night. Join them in the Hearth after this climb.", WARM, "banner")
		return
	end
	Prompts.ask(player, {
		key = "gather:",
		title = `{message.name} gathers the guild`,
		line = "Raid night. Go to their Hearth?",
		yes = "Go",
		no = "Not now",
		seconds = 45,
	}, function(answer)
		if answer and not player:GetAttribute("Launching") then
			Teleport.toHearth(player, message.job, message.vip or "", { kind = "visit", open = false })
		end
	end)
end)

local NIGHT = {
	hour = { title = "Raid night within the hour", line = "Your guild raids in %d minutes." },
	soon = { title = "Raid night is about to begin", line = "Gather in the Hearth, by the Raid Portal." },
	now = { title = "It is raid night", line = "Your guild raids now. The Raid Portal is in the Hearth." },
}
local heard: { [Player]: string } = {}

-- Tells members here about their guild's raid night, once for each stage.
function GuildHall.nights()
	for _, player in Players:GetPlayers() do
		local g = cache[player:GetAttribute("GuildId") or ""]
		local notice = g and Guilds.raidNotice(g.raidAt, os.time())
		if g and g.raidAt and notice then
			local key = `{g.raidAt}:{notice}`
			if heard[player] ~= key then
				heard[player] = key
				local left = math.max(1, math.ceil((g.raidAt - os.time()) / 60))
				local words = (NIGHT :: any)[notice]
				tell(player, words.title, if notice == "hour" then string.format(words.line, left) else words.line, WARM, "banner")
			end
		end
	end
end

-- When this player's guild raids next, if it does. Yields.
function GuildHall.nightOf(player: Player): number?
	local data = deps.get(player, 10)
	if not data or data.guild == "" then
		return nil
	end
	local g = cache[data.guild] or fetch(data.guild)
	return if g then g.raidAt else nil
end

-- Looking only; everything else runs one at a time for each player.
local LOOKS = { state = true, list = true, board = true, find = true }

-- Reads every guild with a member here again, and looks in on the players
-- who wait for an answer.
function GuildHall.refresh()
	local byGuild: { [string]: { Player } } = {}
	for _, player in Players:GetPlayers() do
		local data = deps.get(player, 0)
		local id = data and (if data.guild ~= "" then data.guild else data.guildAsk)
		if id and id ~= "" then
			byGuild[id] = byGuild[id] or {}
			table.insert(byGuild[id], player)
		end
	end
	for id in cache do
		if not byGuild[id] and not pending[id] then
			cache[id] = nil
			around[id] = nil
		end
	end
	for id, players in byGuild do
		task.spawn(function()
			local g, answered = fetch(id)
			for _, player in players do
				task.spawn(check, player, function(wanted)
					if wanted == id then
						return g, answered
					end
					return fetch(wanted)
				end)
			end
		end)
	end
end

local function arrived(player: Player)
	check(player)
	local data = deps.get(player, 0)
	local id = data and data.guild or ""
	local g = cache[id]
	local mine = g and g.members[tostring(player.UserId)]
	-- Last seen, for the members list and the size of the next contract.
	if mine and (os.time() - mine.s > 43200 or mine.n ~= player.DisplayName) then
		change(id, function(guild, now)
			local m = guild.members[tostring(player.UserId)]
			if not m then
				return false, nil
			end
			m.s = now
			m.n = player.DisplayName
			return true, nil
		end)
	end
	sendState(player)
end

function GuildHall.start(with: Deps)
	deps = with
	local lastAsk: { [Player]: { [string]: number } } = {}
	local working: { [Player]: boolean } = {}
	event.OnServerEvent:Connect(function(player, message)
		if type(message) ~= "table" then
			return
		end
		local op = ops[message.op]
		if not op then
			return
		end
		if message.id ~= nil and message.op ~= "join" then
			local id = message.id
			if type(id) ~= "number" or id ~= id or math.abs(id) > 2 ^ 53 then
				return
			end
			message.id = math.floor(id)
		end
		local asked = lastAsk[player] or {}
		lastAsk[player] = asked
		local now = os.clock()
		local looks = LOOKS[message.op]
		if now - (asked[message.op] or -math.huge) < GuildHall.ASK_GAP then
			return
		end
		asked[message.op] = now
		if looks then
			op(player, message)
			return
		end
		if working[player] then
			return
		end
		working[player] = true
		local ok, err = pcall(op, player, message)
		working[player] = nil
		if not ok then
			warn(`[Emberkeep] Guild {message.op} failed:`, err)
		end
	end)
	Players.PlayerAdded:Connect(arrived)
	for _, player in Players:GetPlayers() do
		task.spawn(arrived, player)
	end
	Players.PlayerRemoving:Connect(function(player)
		lastAsk[player] = nil
		working[player] = nil
		heard[player] = nil
	end)
	task.spawn(function()
		while true do
			task.wait(GuildHall.NIGHT_SECONDS)
			GuildHall.nights()
		end
	end)
	task.spawn(function()
		while true do
			task.wait(GuildHall.REFRESH_SECONDS)
			GuildHall.refresh()
			for key, at in invitedAt do
				if os.clock() - at > 45 then
					invitedAt[key] = nil
				end
			end
		end
	end)
	game:BindToClose(function()
		local waiting = 0
		for id in pending do
			waiting += 1
			task.spawn(function()
				flush(id)
				waiting -= 1
			end)
		end
		local deadline = os.clock() + 20
		while waiting > 0 and os.clock() < deadline do
			task.wait(0.1)
		end
	end)
end

return GuildHall
