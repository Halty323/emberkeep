--!strict
-- Emberkeep's client entry point.

local Players = game:GetService("Players")
local ProximityPromptService = game:GetService("ProximityPromptService")

local Callouts = require(script.Parent.Callouts)
local CameraController = require(script.Parent.CameraController)
local Controls = require(script.Parent.Controls)
local Critters = require(script.Parent.Critters)
local FoeBodies = require(script.Parent.FoeBodies)
local GuildState = require(script.Parent.GuildState)
local Hud = require(script.Parent.Hud)
local Lamplight = require(script.Parent.Lamplight)
local MapView = require(script.Parent.MapView)
local Markers = require(script.Parent.Markers)
local MenuBar = require(script.Parent.MenuBar)
local Menus = require(script.Parent.Menus)
local MetaState = require(script.Parent.MetaState)
local Motion = require(script.Parent.Motion)
local PartyHud = require(script.Parent.PartyHud)
local People = require(script.Parent.People)
local Pickups = require(script.Parent.Pickups)
local Prompts = require(script.Parent.Prompts)
local RaidHud = require(script.Parent.RaidHud)
local SocialState = require(script.Parent.SocialState)
local SpellFx = require(script.Parent.SpellFx)
local Title = require(script.Parent.Title)
local Cues = require(script.Parent.Cues)
local Happenings = require(script.Parent.Happenings)
local Music = require(script.Parent.Music)
local Wearables = require(script.Parent.Wearables)
local Weight = require(script.Parent.Weight)
local WovenFx = require(script.Parent.WovenFx)
local YardHud = require(script.Parent.YardHud)
local Panel = require(script.Parent.Panels.Panel)
local ClimbPanel = require(script.Parent.Panels.ClimbPanel)
local EventsPanel = require(script.Parent.Panels.EventsPanel)
local FriendsPanel = require(script.Parent.Panels.FriendsPanel)
local GuildPanel = require(script.Parent.Panels.GuildPanel)
local MorePanel = require(script.Parent.Panels.MorePanel)
local PaintingPanel = require(script.Parent.Panels.PaintingPanel)
local QuestsPanel = require(script.Parent.Panels.QuestsPanel)
local SatchelPanel = require(script.Parent.Panels.SatchelPanel)
local RaidPanel = require(script.Parent.Panels.RaidPanel)
local ShopPanel = require(script.Parent.Panels.ShopPanel)
local TowerTabs = require(script.Parent.Panels.TowerTabs)
local TreePanel = require(script.Parent.Panels.TreePanel)

local player = Players.LocalPlayer

-- Anything on screen that wants the cursor and the player's hands.
local function busy(): boolean
	return Menus.isOpen() or Panel.isOpen() or MapView.isOpen() or Callouts.isChatOpen() or Title.isOpen()
end

-- The light on the interface, and what moves in it, before any of it is made.
Lamplight.start()
Motion.start()
Menus.start()
Panel.start()
CameraController.setCursorCheck(busy)
Controls.setBlockedCheck(busy)
CameraController.start()
SpellFx.setHurtHandler(Hud.flashHurt)
SpellFx.start()
WovenFx.start()
Controls.start()
Weight.start()
Pickups.start()
Hud.start()
Markers.start()
MapView.start()
MetaState.start()
EventsPanel.start()
Callouts.start()
MorePanel.start()
Wearables.start()
Happenings.start()
People.start()
Critters.start()
FoeBodies.start()
YardHud.start()
RaidHud.start()
FriendsPanel.start()
PartyHud.setBlockedCheck(function()
	return Menus.isOpen() or Panel.isOpen()
end)
PartyHud.start(function()
	FriendsPanel.open(1)
end, function()
	RaidPanel.open()
end)
SocialState.start()
GuildPanel.start()
ShopPanel.start()
PaintingPanel.start()
Cues.start()
Music.start()
TowerTabs.start()
RaidPanel.start()
GuildState.start()
Prompts.setBlockedCheck(busy)
Prompts.start()

-- The menu bar, in the order the plan gives. Friends
-- open from the party strip at the top, the Quick Join board and More.
MenuBar.add({
	key = "climb",
	label = "Climb",
	order = 10,
	open = function()
		ClimbPanel.open(if TowerTabs.waiting() then 2 else 1)
	end,
	dot = TowerTabs.waiting,
})
MenuBar.add({
	key = "tree",
	label = "Tree",
	order = 20,
	color = Color3.fromHex("ffb14e"),
	open = function()
		TreePanel.open()
	end,
	dot = function()
		return (player:GetAttribute("Level") or 1) >= 2 and TreePanel.freePoints() > 0
	end,
})
MenuBar.add({
	key = "satchel",
	label = "Satchel",
	order = 30,
	color = Color3.fromHex("e0c8a0"),
	open = function()
		SatchelPanel.open()
	end,
	dot = function()
		return SatchelPanel.unseen() > 0
	end,
})
MenuBar.add({
	key = "quests",
	label = "Quests",
	order = 40,
	color = Color3.fromHex("b7ddc0"),
	open = function()
		QuestsPanel.open()
	end,
	dot = function()
		return MetaState.waiting().quests == true
	end,
})
MenuBar.add({
	key = "events",
	label = "Events",
	order = 50,
	color = Color3.fromHex("9fd3ff"),
	open = function()
		EventsPanel.open()
	end,
	dot = function()
		return MetaState.waiting().events == true
	end,
})
MenuBar.add({
	key = "shop",
	label = "Shop",
	order = 60,
	color = Color3.fromHex("ffb14e"),
	open = function()
		ShopPanel.open()
	end,
	dot = function()
		local s = MetaState.state
		return s ~= nil and s.pedlar ~= nil
	end,
})
MenuBar.add({
	key = "guild",
	label = "Guild",
	order = 70,
	color = Color3.fromHex("e08a54"),
	open = function()
		GuildPanel.open()
	end,
	dot = GuildState.waiting,
})
MenuBar.add({
	key = "more",
	label = "More",
	order = 90,
	color = Color3.fromHex("c4bda7"),
	open = function()
		MorePanel.open()
	end,
})
MenuBar.setBlockedCheck(Menus.isOpen)
MenuBar.start(function()
	MorePanel.open(2)
end)

SocialState.changed:Connect(function(op)
	local key = Panel.current()
	if key == "more" or (key == "climb" and op == "party") then
		Panel.refresh()
	end
end)

-- Open screens redraw when what they show changes.
MetaState.changed:Connect(function(op)
	local key = Panel.current()
	if op ~= "state" and key ~= "events" and not (op == "live" and key == "climb") then
		return -- boards, the community goal and the calendar show on Events
	end
	if key == "quests" or key == "events" or key == "climb" or key == "tree" or key == "satchel" or key == "shop" then
		Panel.refresh()
	end
	MenuBar.refresh()
end)
for _, name in { "HeatChoice", "HeatUnlocked", "Level" } do
	player:GetAttributeChangedSignal(name):Connect(function()
		local key = Panel.current()
		if key == "climb" or key == "tree" then
			Panel.refresh()
		end
	end)
end

-- The Hearth's stations: a prompt names the screen it opens (and its tab).
local stations = {
	climb = function(tab)
		ClimbPanel.open(tab)
	end,
	tree = function(tab)
		TreePanel.open(tab)
	end,
	satchel = function(tab)
		SatchelPanel.open(tab)
	end,
	shop = function(tab)
		ShopPanel.open(tab)
	end,
	quests = function(tab)
		QuestsPanel.open(tab)
	end,
	events = function(tab)
		EventsPanel.open(tab)
	end,
	friends = function(tab)
		FriendsPanel.open(tab)
	end,
	guild = function()
		GuildPanel.open()
	end,
	raid = function()
		RaidPanel.open()
	end,
}
ProximityPromptService.PromptTriggered:Connect(function(prompt, who)
	if who ~= player or busy() then
		return
	end
	local open = stations[prompt:GetAttribute("Opens") or ""]
	if open then
		open(prompt:GetAttribute("Tab"))
	end
end)

-- Someone who has just opened the game is met by the fire. The rest is
-- ready behind it.
if Title.justArrived() then
	Title.show({
		{ text = "Enter the Hearth" },
		{
			text = "Climb the tower",
			open = function()
				ClimbPanel.open()
			end,
		},
		{
			text = "Climb together",
			open = function()
				FriendsPanel.open(1)
			end,
		},
		{
			text = "Journal",
			stay = true,
			open = function()
				MorePanel.open(1)
			end,
		},
		{
			text = "Settings",
			stay = true,
			open = function()
				MorePanel.open(2)
			end,
		},
	})
end
