--!strict
-- The owner's controls for what is on, without publishing: one small record
-- in a DataStore (Shared/Calendar.Live), read every five minutes by every
-- server and announced at once through MessagingService. Clients read it
-- from the LiveOps attribute on ReplicatedStorage.
--
-- The owner of the game (or of its group) types it in chat:
--   /live status
--   /live kindling on 48      Kindling for 48 hours; also off, auto
--   /live twist open_house    this week's twist; also none, auto
--   /live holiday midwinter   a holiday now; also none, auto
--   /live news Servers restart at six
-- Anyone else who types it gets nothing: the server checks who asked.

local DataStoreService = game:GetService("DataStoreService")
local GroupService = game:GetService("GroupService")
local HttpService = game:GetService("HttpService")
local MessagingService = game:GetService("MessagingService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TextService = game:GetService("TextService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Calendar = require(Shared.Calendar)
local Raids = require(Shared.Raids)
local Config = require(Shared.Config)
local Net = require(Shared.Net)

local LiveOps = {}

LiveOps.READ_SECONDS = 300

local STORE = "EmberkeepLiveOps"
local KEY = "live"
local TOPIC = "liveops"

local notify = Net.event("Notify")
local known = false -- whether the record has been read since the server began
local listeners: { () -> () } = {}

-- Called when what is on may have changed.
function LiveOps.onChange(fn: () -> ())
	table.insert(listeners, fn)
end

local function use(raw: any)
	Calendar.live = Calendar.cleanLive(raw)
	ReplicatedStorage:SetAttribute("LiveOps", HttpService:JSONEncode(Calendar.live))
	for _, fn in listeners do
		task.spawn(fn)
	end
end

local function store(): DataStore
	return DataStoreService:GetDataStore(STORE)
end

function LiveOps.read()
	local ok, raw = pcall(function()
		return store():GetAsync(KEY)
	end)
	if RunService:IsStudio() and Config.STUDIO_LIVE ~= "" and not known then
		-- What a test asks for goes before what the published game has on.
		known = true
		local told, reply = Calendar.command(nil, Config.STUDIO_LIVE, os.time())
		print(`[Emberkeep] Studio: {reply}`)
		use(told)
	elseif RunService:IsStudio() and Config.STUDIO_LIVE ~= "" then
		return -- told already; "/live" in the chat may have changed it since
	elseif ok then
		known = true
		use(raw)
	elseif RunService:IsStudio() then
		known = true -- no API access: the calendar alone
	else
		warn("[Emberkeep] Reading the live events record failed:", raw)
	end
end

-- Waits for the record, so nobody's holiday is closed on a guess. False if
-- it could not be read in time.
function LiveOps.ready(timeout: number): boolean
	local deadline = os.clock() + timeout
	while not known and os.clock() < deadline do
		task.wait(0.1)
	end
	return known
end

local function owns(player: Player): boolean
	if RunService:IsStudio() then
		return true
	elseif game.CreatorType == Enum.CreatorType.User then
		return player.UserId == game.CreatorId
	end
	local ok, group = pcall(function()
		return GroupService:GetGroupInfoAsync(game.CreatorId)
	end)
	return ok and group.Owner ~= nil and group.Owner.Id == player.UserId
end

local function answer(player: Player, line: string)
	notify:FireClient(player, { title = "Live events", line = line, color = Color3.fromHex("9fd3ff"), kind = "banner" })
end

-- "/live ..." from the chat.
function LiveOps.command(player: Player, text: string)
	if not owns(player) then
		return
	end
	local order = string.match(text, "^/%a+%s*(.-)%s*$") or ""
	if string.lower(order) == "status" then
		answer(player, Calendar.status(os.time()))
		return
	end
	local new, reply = Calendar.command(Calendar.live, order, os.time())
	if not new then
		answer(player, reply)
		return
	end
	-- Everyone sees the news, so it passes Roblox's filter like any chat.
	if new.news ~= "" and new.news ~= Calendar.live.news then
		local ok, filtered = pcall(function()
			return (TextService:FilterStringAsync(new.news, player.UserId) :: any):GetNonChatStringForBroadcastAsync()
		end)
		if not ok and not RunService:IsStudio() then
			answer(player, "Roblox's text filter did not answer. Try again in a moment.")
			return
		elseif ok and filtered ~= new.news then
			answer(player, "Roblox's text filter changed that. Word it another way.")
			return
		end
	end
	local ok, err = pcall(function()
		store():UpdateAsync(KEY, function()
			return new
		end)
	end)
	if not ok and not RunService:IsStudio() then
		warn("[Emberkeep] Saving the live events record failed:", err)
		answer(player, "It could not be saved. Try again in a moment.")
		return
	end
	use(new)
	answer(player, reply)
	pcall(function()
		MessagingService:PublishAsync(TOPIC, { live = new })
	end)
end

function LiveOps.start()
	use(nil)
	task.spawn(function()
		pcall(function()
			MessagingService:SubscribeAsync(TOPIC, function(packet)
				local data = (packet :: any).Data
				if type(data) == "table" and type(data.live) == "table" then
					known = true
					use(data.live)
				end
			end)
		end)
	end)
	task.spawn(function()
		while true do
			LiveOps.read()
			-- The week's raid books, for the Raids screen.
			ReplicatedStorage:SetAttribute("RaidBooks", Raids.writeBooks(Calendar.raid(os.time()).seed))
			-- Sooner while the store has not answered yet.
			task.wait(if known then LiveOps.READ_SECONDS else 10)
		end
	end)
end

-- The chat command itself, made once by the entry point.
function LiveOps.listen()
	local command = Instance.new("TextChatCommand")
	command.Name = "LiveCommand"
	command.PrimaryAlias = "/live"
	command.AutocompleteVisible = false
	command.Triggered:Connect(function(source, text)
		local player = game:GetService("Players"):GetPlayerByUserId(source.UserId)
		if player then
			LiveOps.command(player, text)
		end
	end)
	command.Parent = game:GetService("TextChatService")
end

return LiveOps
