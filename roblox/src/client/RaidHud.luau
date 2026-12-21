--!nonstrict
-- What a raid adds to the HUD, under the boss's plate: the party's second
-- chances, what the gate waits for, and the rule of the fight in one line.
-- The server's Run/Raid and Kinds/Raid write the RunState attributes.

local GuiService = game:GetService("GuiService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Raids = require(Shared.Raids)

local Ui = require(script.Parent.Ui)

local RaidHud = {}

local C = Ui.colors
local player = Players.LocalPlayer

function RaidHud.start()
	local runState = ReplicatedStorage:WaitForChild("RunState")
	local gui = Ui.screen("EmberkeepRaid", 2)
	gui.ScreenInsets = Enum.ScreenInsets.DeviceSafeInsets
	local holder = Ui.frame(gui, {
		Name = "Raid",
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.new(0.5, 0, 0, math.max(GuiService:GetGuiInset().Y, 36) + 8),
		Size = UDim2.fromOffset(600, 70),
		BackgroundTransparency = 1,
		Visible = false,
	})
	Ui.fit(holder)
	local chances = Ui.frame(holder, {
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.fromScale(0.5, 0),
		Size = UDim2.fromOffset(220, 20),
		BackgroundTransparency = 1,
	})
	local pips = {}
	for i = 1, Raids.CHANCES do
		pips[i] = Ui.diamond(chances, Vector2.new(12 + (i - 1) * 18, 10), 6, Raids.COLOR)
	end
	local left = Ui.text(chances, "", 14, C.muted, {
		Position = UDim2.fromOffset(18 * Raids.CHANCES + 8, 0),
		Size = UDim2.fromOffset(160, 20),
		TextStrokeTransparency = 0.6,
		Font = Ui.bodyFont,
	})
	local note = Ui.text(holder, "", 18, C.text, {
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.new(0.5, 0, 0, 22),
		Size = UDim2.fromOffset(600, 44),
		TextXAlignment = Enum.TextXAlignment.Center,
		TextYAlignment = Enum.TextYAlignment.Top,
		TextStrokeTransparency = 0.45,
		TextWrapped = true,
		Font = Ui.bodyFont,
	})
	local function refresh()
		local def = Raids.byId[runState:GetAttribute("Raid") or ""]
		holder.Visible = def ~= nil and player:GetAttribute("InRun") == true
		if not def then
			return
		end
		local n = runState:GetAttribute("Chances") or 0
		for i, pip in pips do
			pip.BackgroundColor3 = if i <= n then Raids.COLOR else C.heartEmpty
		end
		left.Text = if n == 0 then "No second chances" elseif n == 1 then "1 second chance" else `{n} second chances`
		left.TextColor3 = if n == 0 then C.danger else C.muted
		-- Death's trials write their line where the chances are.
		chances.Visible = (player:GetAttribute("TrialLine") or "") == ""
		local gate = runState:GetAttribute("Gate")
		note.Text = gate or runState:GetAttribute("BossNote") or ""
		note.TextColor3 = if gate then C.gold else C.text
	end
	for _, name in { "Raid", "Chances", "Gate", "BossNote" } do
		runState:GetAttributeChangedSignal(name):Connect(refresh)
	end
	for _, name in { "InRun", "TrialLine" } do
		player:GetAttributeChangedSignal(name):Connect(refresh)
	end
	refresh()
end

return RaidHud
