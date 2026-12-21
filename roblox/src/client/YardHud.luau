--!nonstrict
-- The Training Yard's damage meter, top centre while in the yard: damage a
-- second over the last five seconds, the total, and the best single hit.
-- Reset it at the lectern.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Ui = require(script.Parent.Ui)

local YardHud = {}

local C = Ui.colors
local player = Players.LocalPlayer

function YardHud.start()
	local runState = ReplicatedStorage:WaitForChild("RunState")
	local gui = Ui.screen("EmberkeepYard", 2)
	gui.ScreenInsets = Enum.ScreenInsets.DeviceSafeInsets
	local holder = Ui.frame(gui, {
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.new(0.5, 0, 0, 64),
		Size = UDim2.fromOffset(420, 64),
		BackgroundTransparency = 1,
		Visible = false,
	})
	Ui.fit(holder)
	local slab = Ui.frame(holder, { Size = UDim2.fromScale(1, 1), BackgroundTransparency = 0.1 })
	Ui.slab(slab)
	local title = Ui.text(slab, "DAMAGE METER", 14, C.gold, {
		Position = UDim2.fromOffset(14, 6),
		Size = UDim2.new(1, -28, 0, 16),
	})
	title.TextXAlignment = Enum.TextXAlignment.Center
	local cells = {}
	for i, name in { "per second", "total", "best hit" } do
		local x = (i - 1) / 3
		local value = Ui.text(slab, "0", 24, C.text, {
			Position = UDim2.new(x, 0, 0, 20),
			Size = UDim2.new(1 / 3, 0, 0, 26),
			TextXAlignment = Enum.TextXAlignment.Center,
		})
		Ui.text(slab, name, 12, C.muted, {
			Position = UDim2.new(x, 0, 0, 44),
			Size = UDim2.new(1 / 3, 0, 0, 14),
			TextXAlignment = Enum.TextXAlignment.Center,
			Font = Ui.bodyFont,
		})
		cells[i] = value
	end
	local function refresh()
		local inYard = runState:GetAttribute("Mode") == "yard" and player:GetAttribute("InRun") == true
		holder.Visible = inYard
		if not inYard then
			return
		end
		cells[1].Text = tostring(player:GetAttribute("YardDps") or 0)
		cells[2].Text = tostring(player:GetAttribute("YardTotal") or 0)
		cells[3].Text = tostring(player:GetAttribute("YardBest") or 0)
	end
	for _, name in { "YardDps", "YardTotal", "YardBest", "InRun" } do
		player:GetAttributeChangedSignal(name):Connect(refresh)
	end
	runState:GetAttributeChangedSignal("Mode"):Connect(refresh)
	refresh()
end

return YardHud
