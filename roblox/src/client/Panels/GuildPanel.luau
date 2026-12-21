--!nonstrict
-- The guild screen. Without a guild: find one, or found one. With one: the
-- hall (message, contract, level), its members, and for those who may, the
-- requests, invites, rules and banner. The week's leading guilds and the
-- Valor shop are there for everyone.

local Players = game:GetService("Players")
local UserInputService = game:GetService("UserInputService")

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Cosmetics = require(Shared.Cosmetics)
local Daily = require(Shared.Daily)
local GuildKit = require(Shared.GuildKit)
local Guilds = require(Shared.Guilds)
local Raids = require(Shared.Raids)

local GuildState = require(script.Parent.Parent.GuildState)
local MetaState = require(script.Parent.Parent.MetaState)
local SocialState = require(script.Parent.Parent.SocialState)
local Ui = require(script.Parent.Parent.Ui)
local Panel = require(script.Parent.Panel)
local ShopPanel = require(script.Parent.ShopPanel)
local Swatch = require(script.Parent.Swatch)

local GuildPanel = {}

local C = Ui.colors
local player = Players.LocalPlayer
local COPPER = Color3.fromHex("e08a54")
local GOOD = Color3.fromHex("b7ddc0")

-- Building blocks ------------------------------------------------------------

local function action(right: Frame, text: string, order: number, fn: () -> (), enabled: boolean?): TextButton
	return Panel.button(right, text, fn, { Size = UDim2.fromOffset(if #text > 9 then 118 else 84, 32), LayoutOrder = order }, enabled)
end

-- A button that asks once more before it does something hard to undo.
local function sure(parent: Instance, text: string, props: { [string]: any }, fn: () -> ()): TextButton
	local armed = false
	local b
	b = Panel.button(parent, text, function()
		if armed then
			fn()
			return
		end
		armed = true
		b.Text = "Sure?"
		b.TextColor3 = C.danger
		task.delay(3, function()
			if b.Parent then
				armed = false
				b.Text = text
				b.TextColor3 = C.text
			end
		end)
	end, props)
	return b
end

-- What has been typed, kept while the screen redraws around it.
local drafts: { [string]: string } = {}

local function field(parent: Instance, key: string, hint: string, width: UDim, most: number): TextBox
	local box = Instance.new("TextBox")
	box.Text = drafts[key] or ""
	box.PlaceholderText = hint
	box.PlaceholderColor3 = C.muted
	box.ClearTextOnFocus = false
	box.Font = Ui.bodyFont
	box.TextSize = 17
	box.TextColor3 = C.text
	box.TextXAlignment = Enum.TextXAlignment.Left
	box.TextTruncate = Enum.TextTruncate.AtEnd
	box.BackgroundColor3 = C.shadow
	box.Size = UDim2.new(width.Scale, width.Offset, 0, 34)
	box.Parent = parent
	Ui.corner(box, 6)
	Ui.stroke(box, C.ring, 1)
	local pad = Instance.new("UIPadding")
	pad.PaddingLeft = UDim.new(0, 8)
	pad.PaddingRight = UDim.new(0, 8)
	pad.Parent = box
	box:GetPropertyChangedSignal("Text"):Connect(function()
		local cut = utf8.len(box.Text) and utf8.offset(box.Text, most + 1)
		if cut then
			box.Text = string.sub(box.Text, 1, cut - 1)
			return
		end
		drafts[key] = box.Text
	end)
	return box
end

local function flag(parent: Instance, emblem, size: UDim2, props: { [string]: any }?): Frame
	local cloth = Ui.frame(parent, { Size = size, BackgroundColor3 = GuildKit.cloth(emblem) })
	Ui.corner(cloth, 4)
	Ui.stroke(cloth, C.panelEdge, 1)
	for k, v in props or {} do
		cloth[k] = v
	end
	GuildKit.draw(cloth, emblem)
	return cloth
end

local function fraction(have: number, goal: number): number
	return if goal > 0 then math.clamp(have / goal, 0, 1) else 0
end

-- A guild in a list: its flag, name and size, and buttons on the right.
local function guildRow(card: Frame, row, note: string): Frame
	local line = Panel.row(card, 42)
	flag(line, row.emblem, UDim2.fromOffset(34, 40))
	local inner = Ui.frame(line, { BackgroundTransparency = 1, Position = UDim2.fromOffset(44, 0), Size = UDim2.new(1, -44, 1, 0) })
	return Panel.person(inner, `[{row.tag}] {row.name}`, note, nil, 130)
end

-- Finding one ------------------------------------------------------------------

local function joinButton(right: Frame, row)
	local ask = GuildState.ask
	if ask and ask.id == row.id then
		action(right, "Asked", 1, function() end, false)
	elseif row.count >= row.slots then
		action(right, "Full", 1, function() end, false)
	elseif row.join == "invite" then
		-- An invite still in the guild's book works from here too.
		action(right, "Join", 1, function()
			GuildState.send("join", { id = row.id })
		end)
	else
		action(right, if row.join == "open" then "Join" else "Ask to join", 1, function()
			GuildState.send("join", { id = row.id })
		end)
	end
end

local function sizeNote(row): string
	return `Level {row.level} · {row.count} of {row.slots} members · {string.lower(Guilds.JOIN[row.join] or "")}`
end

local function waitingCard(body: ScrollingFrame)
	local ask = GuildState.ask
	if not ask then
		return
	end
	local card = Panel.card(body, C.gold)
	local right =
		Panel.person(card, `You asked to join {ask.name}`, "Its leader or an officer answers. You'll hear wherever you are.", C.gold)
	action(right, "Take back", 1, function()
		GuildState.send("cancel")
	end)
end

local function buildFind(body: ScrollingFrame)
	if GuildState.unread then
		Panel.para(Panel.card(body), "Your guild's hall is not answering yet. It will open here as soon as it does.", C.text)
		return
	end
	waitingCard(body)
	local intro = Panel.card(body, COPPER)
	Panel.heading(intro, "Join a guild").TextColor3 = COPPER
	Panel.para(
		intro,
		`A banner, a tag and up to {Guilds.slots(1)} friends or strangers. Every climb you finish counts for the guild, its weekly contract pays Marks to everyone who helped, and climbing with a guildmate pays {math.floor(
			Guilds.EMBER_BONUS * 100
		)}% more Embers.`,
		C.text
	)
	local row = Panel.row(intro, 36)
	local box = field(row, "find", "A guild's tag, like LAMP", UDim.new(0, 260), 4)
	local function look()
		GuildState.search = nil
		GuildState.send("find", { tag = box.Text })
	end
	Panel.button(row, "Find by tag", look, { Position = UDim2.fromOffset(272, 1), Size = UDim2.fromOffset(130, 32) })
	box.FocusLost:Connect(function(enter)
		if enter then
			look()
		end
	end)
	local search = GuildState.search
	if search then
		if search.row then
			joinButton(guildRow(intro, search.row, sizeNote(search.row)), search.row)
		else
			Panel.para(intro, if search.tag == "" then "A tag is three or four letters." else `No guild has the tag {search.tag}.`)
		end
	end
	local card = Panel.card(body)
	Panel.heading(card, "Looking for members now")
	local rows = GuildState.list
	if not rows then
		Panel.para(card, "Asking the halls...")
	elseif #rows == 0 then
		Panel.para(card, "No guild with members playing is looking right now. Found your own, or look again later.")
	else
		for _, r in rows do
			joinButton(guildRow(card, r, sizeNote(r)), r)
		end
	end
	Panel.button(card, "Look again", function()
		GuildState.send("list")
	end, { LayoutOrder = Panel.nextOrder(card) })
end

local function buildFound(body: ScrollingFrame)
	local level = player:GetAttribute("Level") or 1
	local embers = player:GetAttribute("Embers") or 0
	local card = Panel.card(body, COPPER)
	Panel.heading(card, "Found a guild").TextColor3 = COPPER
	Panel.para(
		card,
		`It takes level {Guilds.LEVEL} and {Guilds.number(Guilds.COST)} Embers. You are level {level} with {Guilds.number(embers)}.`,
		C.text
	)
	local names = Panel.row(card, 36)
	local name = field(names, "name", "Name, 3 to 20 letters", UDim.new(0, 320), 20)
	local tag = field(names, "tag", "Tag, 3 or 4 letters", UDim.new(0, 180), 4)
	tag.Position = UDim2.fromOffset(332, 0)
	Panel.para(
		card,
		"The tag stands in front of every member's name. Names and tags are unique, pass Roblox's text filter, and can't be changed later."
	)
	local ready = level >= Guilds.LEVEL and embers >= Guilds.COST
	Panel.button(card, `Found it for {Guilds.number(Guilds.COST)} Embers`, function()
		if not Guilds.cleanName(name.Text) then
			name:CaptureFocus()
		elseif not Guilds.cleanTag(tag.Text) then
			tag:CaptureFocus()
		else
			GuildState.send("found", { name = name.Text, tag = tag.Text })
		end
	end, { Size = UDim2.fromOffset(280, 38), LayoutOrder = Panel.nextOrder(card) }, ready)
	if not ready then
		Panel.para(card, "Joining a guild is free at any level.")
	end
end

-- Your guild -----------------------------------------------------------------------

local function contractCard(body: ScrollingFrame, g)
	local c = g.contract
	if not c then
		return
	end
	local done = c.have >= c.goal
	local card = Panel.card(body, if done then GOOD else nil)
	Panel.heading(card, `This week's contract · {c.text}`)
	Panel.bar(card, fraction(c.have, c.goal), if done then GOOD else C.warm)
	Panel.para(card, `{Guilds.number(math.min(c.have, c.goal))} of {Guilds.number(c.goal)}. Your share: {Guilds.number(c.mine)}.`, C.text)
	local ends = Daily.countdown(Daily.untilNextWeek(os.time()))
	Panel.para(
		card,
		if done and c.paid
			then `Done, and your {Guilds.CONTRACT_MARKS} Marks are paid. A new contract in {ends}.`
			elseif done then `Done. Everyone who helped is paid {Guilds.CONTRACT_MARKS} Marks: finish a climb this week to be one of them.`
			else `When it is met, everyone who helped is paid {Guilds.CONTRACT_MARKS} Marks. {ends} left.`
	)
end

-- When something is, in this player's own time: "Friday, 20:00".
local function clockText(at: number): string
	return os.date("%A, %H:%M", at)
end

-- The guild's raid night, and for an officer the call to gather.
function GuildPanel.nightCard(body: ScrollingFrame, g)
	if not g.raidAt then
		return
	end
	local now = os.time()
	local notice = Guilds.raidNotice(g.raidAt, now)
	local card = Panel.card(body, Raids.COLOR)
	Panel.heading(card, `Raid night · {clockText(g.raidAt)}`).TextColor3 = Raids.COLOR
	Panel.para(
		card,
		if notice == "now"
			then "Your guild raids now. Meet at the Raid Portal, party up, and look for more raiders if you need them."
			else `Your guild raids in {Daily.countdown(g.raidAt - now)}. Everyone who is playing is told an hour before.`,
		C.text
	)
	if GuildState.helps() and (notice == "soon" or notice == "now") then
		Panel.button(card, "Gather the guild", function()
			GuildState.send("gather")
		end, { Size = UDim2.fromOffset(200, 36), LayoutOrder = Panel.nextOrder(card) })
		Panel.para(card, "Every member in Emberkeep is asked to come to this Hearth.")
	end
end

local function buildHall(body: ScrollingFrame)
	local g = GuildState.guild
	local top = Panel.card(body, COPPER)
	local head = Panel.row(top, 96)
	flag(head, g.emblem, UDim2.fromOffset(72, 92))
	local side = Ui.frame(head, { BackgroundTransparency = 1, Position = UDim2.fromOffset(88, 0), Size = UDim2.new(1, -88, 1, 0) })
	Ui.text(side, `[{g.tag}] {g.name}`, 24, C.gold, { Font = Ui.headFont, TextTruncate = Enum.TextTruncate.AtEnd })
	Ui.text(
		side,
		`Level {g.level} · {#g.members} of {g.slots} members · you are {if g.rank == "member"
			then "a member"
			elseif g.rank == "officer" then "an officer"
			else "the leader"}`,
		16,
		C.muted,
		{
			Position = UDim2.fromOffset(0, 32),
			Font = Ui.bodyFont,
		}
	)
	-- Someone typed this: shown as plain text.
	Ui.text(side, if g.motd ~= "" then g.motd else "No message of the day.", 17, if g.motd ~= "" then C.text else C.muted, {
		Position = UDim2.fromOffset(0, 54),
		Size = UDim2.new(1, 0, 0, 40),
		TextWrapped = true,
		TextYAlignment = Enum.TextYAlignment.Top,
		Font = Ui.bodyFont,
		RichText = false,
	})

	GuildPanel.nightCard(body, g)
	contractCard(body, g)

	local card = Panel.card(body)
	if g.level >= Guilds.MAX_LEVEL then
		Panel.heading(card, "Guild level 20, the highest")
	else
		local from, to = Guilds.xpFor(g.level), Guilds.xpFor(g.level + 1)
		Panel.heading(card, `Guild level {g.level}`)
		Panel.bar(card, fraction(g.xp - from, to - from), COPPER)
		Panel.para(card, `{Guilds.number(to - g.xp)} XP to level {g.level + 1}. All the XP members earn in climbs counts.`, C.text)
		-- The next level that opens something, which may not be the next one.
		for level = g.level + 1, Guilds.MAX_LEVEL do
			local opens = Guilds.opensAt(level)
			if #opens > 0 then
				Panel.para(card, `Level {level} opens {table.concat(opens, ", ")}.`)
				break
			end
		end
	end
	Panel.para(card, `{Guilds.number(g.weekXp)} XP this week.`)
	Panel.para(body, 'To talk to guildmates on this server, use the guild tab in chat, or start a line with "/g".')
end

local RANK_ORDER = { leader = 1, officer = 2, member = 3 }

local function placeText(m): (string, boolean)
	if m.where == "here" then
		return "here", true
	elseif m.where == "climb" then
		return "climbing", true
	elseif m.where then
		return "in another Hearth", true
	end
	return `seen {Daily.countdown(math.max(60, os.time() - m.seen))} ago`, false
end

local function buildMembers(body: ScrollingFrame)
	local g = GuildState.guild
	local members = table.clone(g.members)
	table.sort(members, function(a, b)
		local ra, rb = RANK_ORDER[a.rank] or 3, RANK_ORDER[b.rank] or 3
		if ra ~= rb then
			return ra < rb
		elseif (a.where ~= nil) ~= (b.where ~= nil) then
			return a.where ~= nil
		elseif a.week ~= b.week then
			return a.week > b.week
		end
		return a.id < b.id
	end)
	local card = Panel.card(body)
	Panel.heading(card, `Members · {#members} of {g.slots}`)
	local leads = GuildState.leads()
	for _, m in members do
		local place, online = placeText(m)
		local me = m.id == player.UserId
		local right = Panel.person(
			card,
			m.name,
			`{Guilds.RANKS[m.rank]} · {place} · {Guilds.number(m.week)} XP this week`,
			if me then C.gold elseif online then GOOD else nil,
			if leads then 390 else 210
		)
		if me then
			continue
		end
		if m.where == "here" then
			action(right, "To party", 1, function()
				SocialState.ask("invite", { id = m.id })
			end)
		end
		if leads then
			action(right, if m.rank == "officer" then "Demote" else "Promote", 2, function()
				GuildState.send("rank", { id = m.id, rank = if m.rank == "officer" then "member" else "officer" })
			end)
			sure(right, "Hand over", { Size = UDim2.fromOffset(100, 32), LayoutOrder = 3 }, function()
				GuildState.send("lead", { id = m.id })
			end)
		end
		if leads or (GuildState.helps() and m.rank == "member") then
			sure(right, "Remove", { Size = UDim2.fromOffset(84, 32), LayoutOrder = 4 }, function()
				GuildState.send("remove", { id = m.id })
			end)
		end
	end
	local out = Panel.card(body)
	Panel.para(
		out,
		if #members == 1
			then "You are the only one here. Leaving closes the guild for good, and the Embers it cost do not come back."
			elseif leads then "If you leave, an officer takes over, or the longest-standing member."
			else "You can leave at any time and join another."
	)
	sure(out, if #members == 1 then "Close the guild" else "Leave the guild", {
		Size = UDim2.fromOffset(180, 36),
		LayoutOrder = Panel.nextOrder(out),
	}, function()
		GuildState.send("leave")
	end)
end

-- Running it ---------------------------------------------------------------------------

local function requestsCard(body: ScrollingFrame, g)
	local card = Panel.card(body, if #g.requests > 0 then C.gold else nil)
	Panel.heading(card, `Asking to join · {#g.requests}`)
	if #g.requests == 0 then
		Panel.para(card, "Nobody is waiting.")
	end
	local rows = table.clone(g.requests)
	table.sort(rows, function(a, b)
		return a.at < b.at
	end)
	for _, r in rows do
		local right = Panel.person(card, r.name, `asked {Daily.countdown(math.max(60, os.time() - r.at))} ago`)
		action(right, "Accept", 1, function()
			GuildState.send("decide", { id = r.id, yes = true })
		end)
		action(right, "Decline", 2, function()
			GuildState.send("decide", { id = r.id, yes = false })
		end)
	end
end

local function inviteCard(body: ScrollingFrame)
	local card = Panel.card(body)
	Panel.heading(card, "Invite")
	local shown = 0
	local function add(id: number, name: string, note: string)
		shown += 1
		local right = Panel.person(card, name, note)
		local b
		b = action(right, "Invite", 1, function()
			GuildState.send("invite", { id = id })
			b.Text = "Invited"
		end)
	end
	for _, other in Players:GetPlayers() do
		if other ~= player and not other:GetAttribute("GuildId") then
			add(other.UserId, other.DisplayName, `Level {other:GetAttribute("Level") or 1} · in this Hearth`)
		end
	end
	for _, row in SocialState.friends or {} do
		if not row.here and not Players:GetPlayerByUserId(row.id) then
			add(row.id, SocialState.names[row.id] or "A friend", "Your friend, elsewhere in Emberkeep")
		end
	end
	if shown == 0 then
		Panel.para(card, "Everyone here has a guild, and none of your friends are playing elsewhere.")
	end
end

local function motdCard(body: ScrollingFrame, g)
	local card = Panel.card(body)
	Panel.heading(card, "Message of the day")
	if drafts.motd == nil then
		drafts.motd = g.motd
	end
	local row = Panel.row(card, 36)
	local box = field(row, "motd", "Say something to the whole guild", UDim.new(1, -130), Guilds.MOTD_LENGTH)
	Panel.button(row, "Post", function()
		GuildState.send("motd", { text = box.Text })
	end, { AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, 0, 0, 1), Size = UDim2.fromOffset(110, 32) })
end

local function joinCard(body: ScrollingFrame, g)
	local card = Panel.card(body)
	Panel.heading(card, "Who may join")
	local row = Panel.row(card, 38)
	Ui.list(row, Enum.FillDirection.Horizontal, 8)
	for i, id in { "open", "request", "invite" } do
		local b = Panel.button(row, Guilds.JOIN[id], function()
			GuildState.send("mode", { join = id })
		end, { Size = UDim2.fromOffset(180, 34), LayoutOrder = i })
		if g.join == id then
			b.BackgroundColor3 = COPPER
			b.TextColor3 = C.shadow
		end
	end
	Panel.para(card, "Open guilds and those that take requests are listed under Find for everyone in Emberkeep.")
end

-- The raid night being chosen, in this player's own time.
local night = { day = 1, half = 40 } -- half hours after midnight: 20:00

local function nightAt(now: number): number
	local t = os.date("*t", now)
	local midnight = now - t.hour * 3600 - t.min * 60 - t.sec
	return midnight + night.day * 86400 + night.half * 1800
end

local function nightEditor(body: ScrollingFrame, g)
	local card = Panel.card(body, Raids.COLOR)
	Panel.heading(card, "Raid night").TextColor3 = Raids.COLOR
	if g.raidAt then
		Panel.para(card, `The guild raids on <b>{clockText(g.raidAt)}</b>, your time.`, C.text)
		Panel.button(card, "Call it off", function()
			GuildState.send("raid")
		end, { Size = UDim2.fromOffset(160, 34), LayoutOrder = Panel.nextOrder(card) })
		return
	end
	Panel.para(card, "Choose an evening. Every member sees it in their own time, and hears of it an hour before.", C.text)
	local now = os.time()
	local days = Panel.row(card, 36)
	Ui.list(days, Enum.FillDirection.Horizontal, 6)
	for day = 0, 6 do
		local name = if day == 0 then "Today" elseif day == 1 then "Tomorrow" else os.date("%A", now + day * 86400)
		local b = Panel.button(days, name, function()
			night.day = day
			Panel.refresh()
		end, { Size = UDim2.fromOffset(98, 34), TextSize = 15, LayoutOrder = day })
		if day == night.day then
			b.BackgroundColor3 = Raids.COLOR
			b.TextColor3 = C.shadow
		end
	end
	local at = nightAt(now)
	local row = Panel.row(card, 38)
	Ui.list(row, Enum.FillDirection.Horizontal, 8)
	local function step(text: string, by: number, order: number)
		Panel.button(row, text, function()
			night.half = (night.half + by) % 48
			Panel.refresh()
		end, { Size = UDim2.fromOffset(44, 34), LayoutOrder = order })
	end
	step("-", -1, 1)
	Ui.text(row, os.date("%H:%M", at), 22, C.gold, {
		Size = UDim2.fromOffset(80, 34),
		TextXAlignment = Enum.TextXAlignment.Center,
		Font = Ui.headFont,
		LayoutOrder = 2,
	})
	step("+", 1, 3)
	Panel.button(row, "Set the raid night", function()
		GuildState.send("raid", { at = at })
	end, { Size = UDim2.fromOffset(200, 34), LayoutOrder = 4 }, at > now)
end

local trying = nil -- the banner being put together

local function bannerCard(body: ScrollingFrame, g)
	local card = Panel.card(body)
	Panel.heading(card, "Banner")
	trying = trying or table.clone(g.emblem)
	local area = Panel.row(card, 170)
	flag(area, trying, UDim2.fromOffset(116, 166))
	local side = Ui.frame(area, { BackgroundTransparency = 1, Position = UDim2.fromOffset(132, 0), Size = UDim2.new(1, -132, 1, 0) })
	local function choices(key: string, list, y: number)
		local row = Ui.frame(side, { BackgroundTransparency = 1, Position = UDim2.fromOffset(0, y), Size = UDim2.new(1, 0, 0, 50) })
		Ui.list(row, Enum.FillDirection.Horizontal, 8)
		for i, option in list do
			local open = option.level <= g.level
			local b = Instance.new("TextButton")
			b.Text = ""
			b.LayoutOrder = i
			b.Size = UDim2.fromOffset(48, 48)
			b.AutoButtonColor = open
			b.BackgroundColor3 = if option.hex then Color3.fromHex(option.hex) else C.shadow
			b.Parent = row
			Ui.corner(b, 6)
			Ui.stroke(b, if trying[key] == option.id then C.gold else C.ring, if trying[key] == option.id then 3 else 1)
			if option.pieces then
				GuildKit.draw(b, { shape = option.id, cloth = "night", metal = trying.metal })
			end
			if not open then
				b.BackgroundTransparency = 0.6
				Ui.text(b, `Lv {option.level}`, 13, C.text, {
					Size = UDim2.fromScale(1, 1),
					TextXAlignment = Enum.TextXAlignment.Center,
					TextStrokeTransparency = 0.2,
					ZIndex = 10,
				})
			end
			b.Activated:Connect(function()
				if open then
					trying[key] = option.id
					Panel.refresh()
				end
			end)
		end
	end
	choices("shape", Guilds.SHAPES, 0)
	choices("cloth", Guilds.CLOTHS, 57)
	choices("metal", Guilds.METALS, 114)
	local same = trying.shape == g.emblem.shape and trying.cloth == g.emblem.cloth and trying.metal == g.emblem.metal
	Panel.button(card, "Hang this banner", function()
		GuildState.send("emblem", { emblem = trying })
	end, { Size = UDim2.fromOffset(200, 36), LayoutOrder = Panel.nextOrder(card) }, not same)
	Panel.para(
		card,
		"It hangs in the Guild Halls of any Hearth you or your guildmates are in. The guild's level opens more, and dresses the pole."
	)
end

local function buildManage(body: ScrollingFrame)
	local g = GuildState.guild
	requestsCard(body, g)
	inviteCard(body)
	nightEditor(body, g)
	motdCard(body, g)
	if GuildState.leads() then
		joinCard(body, g)
		bannerCard(body, g)
	end
end

-- For everyone -----------------------------------------------------------------------------

local function buildBoard(body: ScrollingFrame)
	local card = Panel.card(body, C.gold)
	Panel.heading(card, "This week's leading guilds")
	Panel.para(card, `By the XP their members earned in climbs. A new week in {Daily.countdown(Daily.untilNextWeek(os.time()))}.`)
	local rows = GuildState.board
	local mine = GuildState.guild
	if not rows then
		Panel.para(card, "Reading the board...")
	elseif #rows == 0 then
		Panel.para(card, "No guild has climbed yet this week.")
	end
	for i, row in rows or {} do
		local right = guildRow(card, row, `Level {row.level} · {row.count} members · {Guilds.number(row.weekXp)} XP`)
		Ui.text(right, `{i}`, 22, if i <= 3 then C.gold else C.muted, {
			Size = UDim2.fromOffset(60, 34),
			TextXAlignment = Enum.TextXAlignment.Right,
			Font = Ui.headFont,
		})
	end
	if mine then
		Panel.para(card, `{mine.name}: {Guilds.number(mine.weekXp)} XP this week.`, C.text)
	end
end

local function buildValor(body: ScrollingFrame)
	local marks = player:GetAttribute("Marks") or 0
	local card = Panel.card(body, COPPER)
	Panel.heading(card, `The Valor shop · {marks} Marks`).TextColor3 = COPPER
	Panel.para(
		card,
		`Raids pay Marks for each wing, once a week, and a guild's weekly contract pays {Guilds.CONTRACT_MARKS} to everyone who helped. This shelf never changes, so you can save for what you want. All of it is for looks.`,
		C.text
	)
	local grid = Swatch.grid(card, Panel.nextOrder(card), 170, 214)
	local owned = ShopPanel.owned()
	for i, c in Cosmetics.valor() do
		ShopPanel.offerCard(grid, { id = c.id, price = c.marks }, "valor", i, owned)
	end
end

-- Opening it ----------------------------------------------------------------------------------

-- Which set of tabs belongs on screen: they differ with your rank.
local function shape(): string
	return if not GuildState.guild then "none" elseif GuildState.helps() then "helps" else "member"
end
local openedAs = ""

function GuildPanel.open(name: string?)
	openedAs = shape()
	local tabs
	if openedAs == "none" then
		tabs = { { name = "Find", build = buildFind }, { name = "Found", build = buildFound } }
	else
		tabs = { { name = "Hall", build = buildHall }, { name = "Members", build = buildMembers } }
		if openedAs == "helps" then
			local n = #GuildState.guild.requests
			table.insert(tabs, { name = if n > 0 then `Manage ({n})` else "Manage", build = buildManage })
		end
	end
	table.insert(tabs, { name = "This week", build = buildBoard })
	table.insert(tabs, { name = "Valor shop", build = buildValor })
	local at = 1
	for i, tab in tabs do
		if tab.name == name then
			at = i
		end
	end
	if openedAs == "none" then
		GuildState.send("list")
	else
		SocialState.refreshFriends()
	end
	GuildState.send("board")
	trying = nil
	drafts.motd = nil
	Panel.open({ key = "guild", title = "Guild", tab = at, tabs = tabs })
end

local waitingToDraw = false
local function redraw()
	if Panel.current() ~= "guild" then
		return
	end
	-- Joined, left, or a new rank: other tabs.
	if shape() ~= openedAs then
		Panel.close()
		GuildPanel.open()
		return
	end
	-- Never pull a text box out from under someone typing.
	local typing = UserInputService:GetFocusedTextBox()
	if typing then
		if not waitingToDraw then
			waitingToDraw = true
			typing.FocusLost:Once(function()
				waitingToDraw = false
				-- After a press on the button beside it has landed.
				task.delay(0.3, redraw)
			end)
		end
		return
	end
	Panel.refresh()
end

function GuildPanel.start()
	GuildState.changed:Connect(redraw)
	SocialState.changed:Connect(function(op)
		if op == "friends" then
			redraw()
		end
	end)
	-- Marks spent, and what they bought.
	MetaState.changed:Connect(redraw)
	-- The hall is kept fresh while it is open.
	task.spawn(function()
		while true do
			task.wait(20)
			if Panel.current() == "guild" then
				GuildState.send("state")
			end
		end
	end)
end

return GuildPanel
