--!nonstrict
-- The Friends screen: your party, your friends in Emberkeep, and the open
-- parties on every server.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Climbs = require(Shared.Climbs)
local Config = require(Shared.Config)
local Heat = require(Shared.Heat)
local Net = require(Shared.Net)
local Parties = require(Shared.Parties)
local Raids = require(Shared.Raids)

local SocialState = require(script.Parent.Parent.SocialState)
local Ui = require(script.Parent.Parent.Ui)
local Panel = require(script.Parent.Panel)

local FriendsPanel = {}

local C = Ui.colors
local player = Players.LocalPlayer
local GOOD = Color3.fromHex("b7ddc0")
local MODES = { "climb", "quick", "daily", "gauntlet", "yard" }

local function isPrivate(): boolean
	return ReplicatedStorage:WaitForChild("RunState"):GetAttribute("PrivateHearth") == true
end

local personRow = Panel.person

local function action(right: Frame, text: string, order: number, fn: () -> (), enabled: boolean?)
	return Panel.button(right, text, fn, { Size = UDim2.fromOffset(if #text > 9 then 130 else 92, 32), LayoutOrder = order }, enabled)
end

local function inviteButton(right: Frame, id: number, order: number)
	local b
	b = action(right, "Invite", order, function()
		SocialState.ask("invite", { id = id })
		b.Text = "Invited"
	end)
end

-- Your party ----------------------------------------------------------------------------

local function bonusLine(party): string?
	local parts = {}
	if party.friends > 0 then
		table.insert(parts, `<b>Friends:</b> +{math.floor(Parties.friendBonus(party.friends) * 100 + 0.5)}% XP`)
	end
	if party.mentor then
		table.insert(parts, `<b>Mentor:</b> +{math.floor(Parties.MENTOR_BONUS * 100 + 0.5)}% XP`)
	end
	return if #parts > 0 then table.concat(parts, "   ·   ") else nil
end

local function membersCard(body: ScrollingFrame, party)
	local leads = SocialState.leads()
	local card = Panel.card(body, C.gold)
	Panel.heading(card, `Your party · {#party.members} of {Config.MAX_PARTY}`)
	for _, member in party.members do
		local note = `Level {member.level}` .. (if member.id == party.leader then " · leads the party" else "")
		if party.checking then
			note ..= if member.ready then " · ready" else " · not ready yet"
		end
		local right = personRow(card, member.name, note, if member.ready then GOOD else nil)
		if leads and member.id ~= player.UserId then
			action(right, "Make leader", 1, function()
				SocialState.ask("lead", { id = member.id })
			end)
			action(right, "Remove", 2, function()
				SocialState.ask("remove", { id = member.id })
			end)
		elseif member.id == player.UserId then
			action(right, "Leave", 2, function()
				SocialState.ask("leave")
			end)
		end
	end
	local bonus = bonusLine(party)
	if bonus then
		Panel.para(card, bonus, C.gold)
	end
end

local function climbCard(body: ScrollingFrame, party)
	local leads = SocialState.leads()
	local card = Panel.card(body)
	local mode = Climbs.mode(party.mode)
	Panel.heading(card, "The climb")
	if leads then
		local row = Panel.row(card, 38)
		Ui.list(row, Enum.FillDirection.Horizontal, 6)
		for i, id in MODES do
			local b = Panel.button(row, Climbs.mode(id).name, function()
				SocialState.ask("mode", { mode = id })
			end, { Size = UDim2.fromOffset(138, 34), TextSize = 16, LayoutOrder = i })
			if id == party.mode then
				b.BackgroundColor3 = mode.color
				b.TextColor3 = C.shadow
			end
		end
		if (player:GetAttribute("Level") or 1) >= Raids.LEVEL then
			local raids = Panel.row(card, 38)
			Ui.list(raids, Enum.FillDirection.Horizontal, 6)
			for i, def in Raids.list do
				local b = Panel.button(raids, `Raid · {def.name}`, function()
					SocialState.ask("mode", { mode = def.mode })
				end, { Size = UDim2.fromOffset(138, 34), TextSize = 16, LayoutOrder = i })
				if def.mode == party.mode then
					b.BackgroundColor3 = def.color
					b.TextColor3 = C.shadow
				end
			end
		end
	end
	Panel.para(card, `<b>{mode.name}.</b> {mode.line}`, C.text)
	if mode.heat then
		if party.heatMax > 0 then
			local right = personRow(
				card,
				`Heat {party.heat}`,
				if party.heat > 0
					then `{Heat.LEVELS[party.heat].name} · the party has unlocked up to {party.heatMax}`
					else `The party has unlocked up to {party.heatMax}`,
				Heat.COLOR
			)
			if leads then
				for i, step in { -1, 1 } do
					local to = party.heat + step
					Panel.button(right, if step < 0 then "-" else "+", function()
						Net.event("Heat"):FireServer(to)
					end, { Size = UDim2.fromOffset(40, 32), LayoutOrder = i }, to >= 0 and to <= party.heatMax)
				end
			end
		else
			Panel.para(card, `Heat opens at level {Heat.LEVEL}, after a win, once everyone here has unlocked it.`)
		end
	end
	if party.blocked then
		Panel.para(card, party.blocked, C.danger)
	end
	local raid = Raids.ofMode(party.mode)
	local looking = SocialState.finder
	if raid and looking then
		Panel.para(card, `<b>The Raid Finder is looking for you:</b> {looking.waiting} waiting on all servers.`, GOOD)
		if leads then
			Panel.button(card, "Stop looking", function()
				SocialState.ask("unseek")
			end, { Size = UDim2.fromOffset(200, 34), LayoutOrder = Panel.nextOrder(card) })
		end
	elseif raid and leads and #party.members < Config.MAX_PARTY and not party.checking then
		Panel.button(card, "Find more raiders", function()
			SocialState.ask("seek", { difficulty = raid.id })
		end, { Size = UDim2.fromOffset(200, 34), LayoutOrder = Panel.nextOrder(card) })
	end
	if not leads then
		Panel.para(card, "The leader picks the climb and starts it.")
	elseif party.checking then
		Panel.button(card, "Cancel the ready check", function()
			SocialState.ask("cancel")
		end, { Size = UDim2.fromOffset(240, 38), LayoutOrder = Panel.nextOrder(card) })
	else
		Panel.button(card, if #party.members > 1 then "Ready check, then climb" else "Climb now", function()
			SocialState.ask("start")
			Panel.close()
		end, { Size = UDim2.fromOffset(240, 38), LayoutOrder = Panel.nextOrder(card) }, not party.blocked)
	end
end

local function nearbyCard(body: ScrollingFrame, party)
	local mine = {}
	for _, member in if party then party.members else {} do
		mine[member.id] = true
	end
	local others = {}
	for _, other in Players:GetPlayers() do
		if other ~= player and not mine[other.UserId] then
			table.insert(others, other)
		end
	end
	table.sort(others, function(a, b)
		return a.DisplayName < b.DisplayName
	end)
	local card = Panel.card(body)
	Panel.heading(card, "In this Hearth")
	if #others == 0 then
		Panel.para(card, "Nobody else is here right now. Invite a friend, or look on the Quick Join tab.")
	end
	for _, other in others do
		local size = other:GetAttribute("PartySize") or 1
		local note = `Level {other:GetAttribute("Level") or 1}` .. (if size > 1 then ` · in a party of {size}` else "")
		if other:GetAttribute("InRun") then
			-- Studio only: published climbs run on their own servers.
			local right = personRow(card, other.DisplayName, `{note} · climbing`)
			action(right, "Ask to join", 1, function()
				SocialState.ask("ask", { id = other.UserId })
			end, SocialState.waiting == nil)
		else
			local right = personRow(card, other.DisplayName, note)
			if not party or #party.members < Config.MAX_PARTY then
				inviteButton(right, other.UserId, 1)
			end
		end
	end
end

local function buildParty(body: ScrollingFrame)
	local party = SocialState.party
	if party then
		membersCard(body, party)
		climbCard(body, party)
	else
		local card = Panel.card(body, C.gold)
		Panel.heading(card, "Climb together")
		Panel.para(
			card,
			`Up to {Config.MAX_PARTY} climb as one party, and it stays together between climbs. Each Roblox friend in it pays you {math.floor(
				Parties.FRIEND_BONUS * 100
			)}% more XP, and a party that spans {Parties.MENTOR_LEVELS} levels pays both ends {math.floor(Parties.MENTOR_BONUS * 100)}% more.`,
			C.text
		)
		Panel.button(card, "Start a party", function()
			SocialState.ask("make")
		end, { Size = UDim2.fromOffset(220, 38), LayoutOrder = Panel.nextOrder(card) })
	end
	local invite = Panel.card(body, GOOD)
	Panel.heading(invite, "Bring a friend").TextColor3 = GOOD
	Panel.para(invite, "A Roblox invite reaches friends who are not playing yet. Whoever accepts lands in your party.", C.text)
	Panel.button(invite, "Invite Roblox friends", SocialState.robloxInvite, {
		Size = UDim2.fromOffset(240, 38),
		LayoutOrder = Panel.nextOrder(invite),
	})
	if party and SocialState.leads() then
		local open = Panel.card(body)
		if isPrivate() then
			Panel.para(open, "This is a Private Hearth: its parties stay off the Quick Join board.")
		else
			local right = personRow(
				open,
				if party.open then "Open to everyone" else "Invite only",
				if party.open
					then "Listed on the Quick Join board, on every server."
					else "Open it to find company on the Quick Join board."
			)
			action(right, if party.open then "Close it" else "Open it", 1, function()
				SocialState.ask("open", { open = not party.open })
			end)
		end
	end
	nearbyCard(body, party)
end

-- Friends -----------------------------------------------------------------------------------

local function friendNote(row): string
	if row.where == "climb" then
		local mode = Climbs.mode(row.mode)
		if mode.practice then
			return "In the Training Yard"
		end
		return `{mode.name} · {if mode.raid then "wing" else "floor"} {row.floor} of {row.last} · {row.count} climbing`
	end
	local where = if row.here then "In this Hearth" elseif row.private then "In a Private Hearth" else "In another Hearth"
	return if row.count > 1 then `{where} · in a party of {row.count}` else where
end

local function friendRow(card: Frame, row)
	local right = personRow(card, SocialState.names[row.id] or "A friend", friendNote(row))
	local waiting = SocialState.waiting
	if row.where == "climb" then
		if waiting and waiting.friend == row.id then
			action(right, if waiting.state == "waiting" then "Joining next" else "Asking...", 1, function() end, false)
			action(right, "Cancel", 2, function()
				SocialState.ask("unask")
			end)
		else
			action(right, "Ask to join", 1, function()
				SocialState.ask("ask", { id = row.id })
			end, row.ok and waiting == nil)
			if not row.ok and row.why then
				Panel.para(card, row.why)
			end
		end
		return
	end
	local party = SocialState.party
	local mine = false
	for _, member in if party then party.members else {} do
		mine = mine or member.id == row.id
	end
	if mine then
		return
	end
	if not row.here then
		action(right, "Join", 1, function()
			SocialState.ask("visit", { id = row.id })
		end)
	end
	if not party or #party.members < Config.MAX_PARTY then
		inviteButton(right, row.id, 2)
	end
end

function FriendsPanel.buildFriends(body: ScrollingFrame)
	local card = Panel.card(body, GOOD)
	Panel.heading(card, "Friends in Emberkeep").TextColor3 = GOOD
	local rows = SocialState.friends
	if not rows then
		Panel.para(card, "Looking for your friends...")
	elseif #rows == 0 then
		Panel.para(card, "None of your Roblox friends are playing right now.")
	else
		table.sort(rows, function(a, b)
			return (SocialState.names[a.id] or "") < (SocialState.names[b.id] or "")
		end)
		for _, row in rows do
			friendRow(card, row)
		end
	end
	Panel.para(card, "Join goes to their Hearth. Ask to join brings you into their climb on its next floor, if their party agrees.")
	local more = Panel.card(body)
	Panel.heading(more, "Bring the others")
	local n = SocialState.elsewhere
	Panel.para(
		more,
		if n > 0
			then `{n} more {if n == 1 then "friend is" else "friends are"} online. Send an invite and they land in your party.`
			else "Send a Roblox invite. Whoever accepts lands in your party.",
		C.text
	)
	Panel.button(more, "Invite Roblox friends", SocialState.robloxInvite, {
		Size = UDim2.fromOffset(240, 38),
		LayoutOrder = Panel.nextOrder(more),
	})
end

-- Quick Join -----------------------------------------------------------------------------------

local function buildQuick(body: ScrollingFrame)
	local card = Panel.card(body, C.gold)
	Panel.heading(card, "Open parties")
	local rows = SocialState.board
	local party = SocialState.party
	local shown = 0
	for _, row in rows or {} do
		if party and row.code == party.code then
			continue
		end
		shown += 1
		local mode = Climbs.mode(row.mode)
		local heat = if row.heat > 0 then ` · heat {row.heat}` else ""
		local right = personRow(
			card,
			`{row.leader}'s party`,
			`{mode.name}{heat} · {row.count} of {Config.MAX_PARTY} · leader is level {row.level}`,
			mode.color
		)
		local low = (player:GetAttribute("Level") or 1) < Climbs.requiredLevel(row.mode)
		action(right, "Join", 1, function()
			SocialState.ask("quick", { code = row.code })
			Panel.close()
		end, not low)
	end
	if not rows then
		Panel.para(card, "Reading the board...")
	elseif shown == 0 then
		Panel.para(card, "No open parties right now. Open yours and others will find it here.")
	end
	Panel.button(card, "Look again", function()
		SocialState.ask("board")
	end, { Size = UDim2.fromOffset(150, 34), LayoutOrder = Panel.nextOrder(card) })
	local mine = Panel.card(body)
	if isPrivate() then
		Panel.para(mine, "This is a Private Hearth: its parties stay off the board.")
	elseif party and not SocialState.leads() then
		Panel.para(mine, "Your party's leader can open it to everyone.")
	elseif party and party.open then
		Panel.para(mine, "Your party is on the board. It comes off when it is full or starts climbing.", GOOD)
		Panel.button(mine, "Close my party", function()
			SocialState.ask("open", { open = false })
		end, { Size = UDim2.fromOffset(200, 36), LayoutOrder = Panel.nextOrder(mine) })
	else
		Panel.para(mine, "Want company? Open your party and anyone on any server can join it.", C.text)
		Panel.button(mine, "Open my party", function()
			SocialState.ask("open", { open = true })
		end, { Size = UDim2.fromOffset(200, 36), LayoutOrder = Panel.nextOrder(mine) })
	end
end

function FriendsPanel.open(tab: number?)
	SocialState.refreshFriends()
	SocialState.ask("board")
	Panel.open({
		key = "friends",
		title = "Friends",
		tab = tab,
		tabs = {
			{ name = "Party", build = buildParty },
			{ name = "Friends", build = FriendsPanel.buildFriends },
			{ name = "Quick Join", build = buildQuick },
		},
	})
end

function FriendsPanel.start()
	SocialState.changed:Connect(function()
		if Panel.current() == "friends" then
			Panel.refresh()
		end
	end)
	-- While the screen is open, places are kept fresh.
	task.spawn(function()
		while true do
			task.wait(15)
			if Panel.current() == "friends" then
				SocialState.refreshFriends()
				SocialState.ask("board")
			end
		end
	end)
	local function redraw()
		if Panel.current() == "friends" then
			Panel.refresh()
		end
	end
	Players.PlayerAdded:Connect(redraw)
	Players.PlayerRemoving:Connect(function()
		task.defer(redraw)
	end)
end

return FriendsPanel
