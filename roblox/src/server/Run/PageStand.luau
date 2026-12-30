--!nonstrict
-- Torn pages in a climb (Shared/Pages): one lies on every floor, under a
-- stone in a room that has to be fought for first. Every climber finds
-- their own there, and lays it in their book, hands it to a friend or
-- burns it.

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Forge = require(Shared.Forge)
local Net = require(Shared.Net)
local Pages = require(Shared.Pages)
local Rng = require(Shared.Rng)
local Woven = require(Shared.Woven)

local Party = require(script.Parent.Party)
local WorldBuilder = require(script.Parent.WorldBuilder)

local PageStand = {}

local notify = Net.event("Notify")
local offerEvent = Net.event("Offer")

local function tell(climber, title: string, line: string, kind: string?)
	notify:FireClient(climber.player, { title = title, line = line, color = Pages.COLOR, kind = kind or "small" })
end

-- A flat stone with a page floating over it.
local function build(run, at: Vector3, label: string): (Part, ProximityPrompt)
	local ground = Vector3.new(at.X, run.world.origin.Y, at.Z)
	local stone = Instance.new("Part")
	stone.Name = "PageStone"
	stone.Anchored = true
	stone.CanCollide = false
	stone.Size = Vector3.new(3.2, 0.7, 2.6)
	stone.CFrame = CFrame.new(ground + Vector3.new(0, 0.35, 0)) * CFrame.Angles(0, 0.5, 0)
	stone.Color = Color3.fromHex("5b5348")
	stone.Material = Enum.Material.Slate
	stone.Parent = run.world.interact
	local paper = Instance.new("Part")
	paper.Name = "TornPage"
	paper.Anchored = true
	paper.CanCollide = false
	paper.CanQuery = false
	paper.CastShadow = false
	paper.Size = Vector3.new(1.5, 0.08, 2)
	paper.CFrame = CFrame.new(ground + Vector3.new(0, 3.1, 0)) * CFrame.Angles(math.rad(62), 0.5, 0.12)
	paper.Color = Pages.COLOR
	paper.Material = Enum.Material.Neon
	paper.Transparency = 0.1
	paper.Parent = stone
	local light = Instance.new("PointLight")
	light.Color = Pages.COLOR
	light.Range = 13
	light.Brightness = 1.2
	light.Parent = paper
	local prompt = Instance.new("ProximityPrompt")
	prompt.ActionText = "Read the page"
	prompt.ObjectText = label
	prompt.HoldDuration = 0
	prompt.MaxActivationDistance = 11
	prompt.RequiresLineOfSight = false
	prompt.KeyboardKeyCode = Enum.KeyCode.E
	prompt:SetAttribute("Taken", ",")
	prompt.Parent = stone
	return stone, prompt
end

-- The page a climber finds under a key: always the same one, whatever
-- they do to their book in between.
local function pageFor(run, climber, key: string)
	climber.pages = climber.pages or {}
	if not climber.pages[key] then
		-- On a seeded tower everyone finds the page the seed says.
		local reader = if run.mode.seeded then 0 else climber.player.UserId
		climber.pages[key] = Pages.find(`{run.seed}:{key}:{reader}`, climber.book)
	end
	return climber.pages[key]
end

local function summaryOf(book, line: string)
	return { id = book.id, name = book.name, color = book.color, say = Woven.say(line, book.lines[line]) }
end

-- Opens a page on its reader's screen.
function PageStand.show(run, climber, key: string)
	if climber.takenHere[key] then
		tell(climber, "You took your page here", "")
		return
	end
	local book = climber.book
	if not book then
		tell(climber, "Choose your spellbook first", "Then come back for the page.")
		return
	end
	if not book.lines then
		tell(climber, "This page does not fit your book", "It was bound before books were written in lines.")
		return
	end
	local page = pageFor(run, climber, key)
	if not page then
		return
	end
	local after, fault = Forge.lay(book, page.line, page.root, page.dark)
	local friends = {}
	for _, other in run.climbersList do
		if other ~= climber and other.book and other.book.lines then
			table.insert(friends, { userId = other.player.UserId, name = other.player.DisplayName })
		end
	end
	offerEvent:FireClient(climber.player, {
		kind = "page",
		key = key,
		title = "A torn page",
		line = page.line,
		lineName = Woven.LINE_NAMES[page.line],
		says = Pages.say(page),
		before = summaryOf(book, page.line),
		after = if after then summaryOf(after, page.line) else nil,
		fault = fault,
		boost = if page.dark then Forge.DARK_PAGE_BOOST else Forge.PAGE_BOOST,
		coins = Pages.BURN_COINS,
		friends = friends,
		options = {},
	})
end

local function take(run, climber, key: string)
	climber.takenHere[key] = true
	climber.pages[key] = nil
	local stand = run.pageStands and run.pageStands[key]
	if not stand then
		return
	end
	if stand.owner then
		run.pageStands[key] = nil
		stand.stone:Destroy()
	else
		local taken = stand.prompt:GetAttribute("Taken") or ","
		stand.prompt:SetAttribute("Taken", `{taken}{climber.player.UserId},`)
	end
end

local function stand(run, key: string, at: Vector3, label: string, owner)
	local stone, prompt = build(run, at, label)
	run.pageStands = run.pageStands or {}
	run.pageStands[key] = { stone = stone, prompt = prompt, owner = owner }
	prompt.Triggered:Connect(function(player)
		local climber = run.climbers[player]
		if not climber or climber.downed then
			return
		end
		if owner and owner ~= climber then
			tell(climber, `This page is {owner.player.DisplayName}'s`, "")
			return
		end
		PageStand.show(run, climber, key)
	end)
	return prompt
end

-- Lays a page in a climber's book. False if the book will not hold it.
function PageStand.lay(run, climber, page): boolean
	local before = climber.book
	local made = if before then Forge.lay(before, page.line, page.root, page.dark) else nil
	if not made then
		tell(climber, "The page will not take", "Nothing this book throws would ever land. Try another.")
		return false
	end
	Party.setBook(climber, made)
	climber.lastPage = page
	climber.summary.pages = (climber.summary.pages or 0) + 1
	local root = Party.root(climber)
	if root then
		run.Spells.fx(run, { t = "ring", p = root.Position - Vector3.new(0, 2.5, 0), r = 7, c = made.color })
		run.Spells.fx(run, { t = "burst", p = root.Position + Vector3.new(0, 1, 0), c = Pages.COLOR, n = 16, s = "conjure" })
	end
	tell(climber, made.name, made.description, "item")
	run.Director.feed(run, climber, `laid a page: {string.lower(Woven.LINE_NAMES[page.line])}`, Pages.COLOR)
	return true
end

-- What a reader does with an open page.
function PageStand.choose(run, climber, key: string, what: any, to: any)
	local page = climber.pages and climber.pages[key]
	if not page or climber.takenHere[key] or climber.downed then
		return
	end
	if what == "lay" then
		if PageStand.lay(run, climber, page) then
			take(run, climber, key)
		end
	elseif what == "burn" then
		take(run, climber, key)
		climber.coins += Pages.BURN_COINS
		run.Powers.onCoin(run, climber)
		Party.publish(climber)
		tell(climber, "The page burns", `+{Pages.BURN_COINS} coins`)
	elseif what == "give" then
		for _, other in run.climbersList do
			if other ~= climber and other.player.UserId == to and other.book and other.book.lines then
				take(run, climber, key)
				run.nextGift = (run.nextGift or 0) + 1
				local gift = `gift:{run.nextGift}`
				other.pages = other.pages or {}
				other.pages[gift] = page
				-- It lies at their feet until they decide.
				local root = Party.root(other)
				stand(run, gift, if root then root.Position else run.world.startPosition, `From {climber.player.DisplayName}`, other)
				tell(climber, `You hand the page to {other.player.DisplayName}`, "")
				tell(other, `{climber.player.DisplayName} hands you a page`, Pages.say(page), "item")
				if not run.activeRoom then
					PageStand.show(run, other, gift)
				end
				return
			end
		end
	end
end

-- One page on each floor, in a room of its own if there is one to spare.
function PageStand.floorBuilt(run)
	run.pageStands = {}
	run.pageRoom = nil
	local rng = Rng.derive("page-spot", run.seed, run.floorNumber)
	local best, bestScore = nil, -1
	for _, id in run.world.plan.order do
		local plan = run.world.rooms[id].plan
		if plan.type == "combat" or plan.type == "rest" then
			local score = rng:next()
				+ (if plan.type == "combat" then 4 else 0)
				+ (if plan.awardsRelic then 0 else 2)
				+ (if plan.chest then 0 else 1)
			if score > bestScore then
				best, bestScore = run.world.rooms[id], score
			end
		end
	end
	if not best then
		return
	end
	local at = WorldBuilder.chestSpot(run.world, best, rng) or best.anchor
	local prompt = stand(run, `page:{run.floorNumber}`, at, "Torn page", nil)
	run.pageRoom = best.id
	prompt.Enabled = run.roomState[best.id] == "cleared"
end

function PageStand.roomCleared(run, room)
	if run.pageRoom ~= room.id then
		return
	end
	local found = run.pageStands[`page:{run.floorNumber}`]
	if found then
		found.prompt.Enabled = true
		for _, climber in run.climbersList do
			tell(climber, "A torn page lies here", "One line of a spellbook. It could be yours.", "item")
		end
	end
end

-- The Training Yard's page: a new one every time it is read.
function PageStand.yard(run, at: Vector3)
	run.pageStands = run.pageStands or {}
	local _, prompt = build(run, at, "Torn page")
	prompt.Triggered:Connect(function(player)
		local climber = run.climbers[player]
		if climber then
			climber.yardPages = (climber.yardPages or 0) + 1
			PageStand.show(run, climber, `yard:{climber.yardPages}`)
		end
	end)
end

return PageStand
