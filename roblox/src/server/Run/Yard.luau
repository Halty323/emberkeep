--!nonstrict
-- The Training Yard: one room of dummies for trying a build before a climb
-- (Shared/Climbs "yard"). It pays nothing, saves nothing and counts for no
-- quest. In the start room:
--   the lectern   swap your spellbook for another three to choose from
--   the shelf     three relics to try, as often as you like
--   the pedestal  three Great Relics, one carried at a time
--   the gate      back to the Hearth
-- and a damage meter on the HUD (YardDps, YardTotal, YardBest on the
-- Player), with a Reset on the lectern's other side.

local Players = game:GetService("Players")

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Config = require(Shared.Config)
local Net = require(Shared.Net)

local Yard = {}

local S = Config.STUDS_PER_METRE
local WINDOW = 5 -- seconds the meter averages over
local notify = Net.event("Notify")

type Meter = { hits: { { t: number, d: number } }, total: number, best: number, startedAt: number? }

local function prompt(parent: BasePart, action: string, object: string): ProximityPrompt
	local p = Instance.new("ProximityPrompt")
	p.ActionText = action
	p.ObjectText = object
	p.HoldDuration = 0
	p.MaxActivationDistance = 10
	p.RequiresLineOfSight = false
	p.KeyboardKeyCode = Enum.KeyCode.E
	p.Parent = parent
	return p
end

local function block(parent: Instance, name: string, size: Vector3, cframe: CFrame, color: string, material: Enum.Material): Part
	local p = Instance.new("Part")
	p.Name = name
	p.Anchored = true
	p.Size = size
	p.CFrame = cframe
	p.Color = Color3.fromHex(color)
	p.Material = material
	p.Parent = parent
	return p
end

function Yard.record(run, climber, dealt: number)
	local meter: Meter = run.yard.meters[climber]
	if not meter then
		meter = { hits = {}, total = 0, best = 0 }
		run.yard.meters[climber] = meter
	end
	local now = os.clock()
	meter.startedAt = meter.startedAt or now
	table.insert(meter.hits, { t = now, d = dealt })
	meter.total += dealt
	meter.best = math.max(meter.best, dealt)
end

function Yard.reset(run, climber)
	run.yard.meters[climber] = nil
	local p = climber.player
	p:SetAttribute("YardDps", 0)
	p:SetAttribute("YardTotal", 0)
	p:SetAttribute("YardBest", 0)
end

-- Ten times a second: each climber's damage over the last five seconds.
function Yard.step(run)
	local now = os.clock()
	for _, climber in run.climbersList do
		local meter = run.yard.meters[climber]
		local p = climber.player
		if meter then
			local kept, sum = {}, 0
			for _, hit in meter.hits do
				if now - hit.t <= WINDOW then
					table.insert(kept, hit)
					sum += hit.d
				end
			end
			meter.hits = kept
			local span = math.clamp(now - (meter.startedAt or now), 1, WINDOW)
			if #kept == 0 then
				meter.startedAt = nil
			end
			p:SetAttribute("YardDps", math.floor(sum / span + 0.5))
			p:SetAttribute("YardTotal", math.floor(meter.total + 0.5))
			p:SetAttribute("YardBest", math.floor(meter.best + 0.5))
		end
	end
end

-- Dummies in the hall, and the lectern, shelf and gate in the start room.
function Yard.build(run, offerBooks, leave)
	run.yard = { meters = {}, record = Yard.record }
	local world = run.world
	local start, hall
	for _, room in world.rooms do
		if room.plan.type == "start" then
			start = room
		elseif room.plan.type == "yard" then
			hall = room
		end
	end
	if not hall or not start then
		return
	end
	run.yardRoom = hall.id
	local c = hall.center
	local y = world.origin.Y
	local spots = {
		{ "dummy", Vector3.new(-6, 0, -8) },
		{ "dummy", Vector3.new(0, 0, -10) },
		{ "dummy", Vector3.new(6, 0, -8) },
		{ "dummy_marked", Vector3.new(-9, 0, 4) },
		{ "dummy_marked", Vector3.new(9, 0, 4) },
	}
	for _, spot in spots do
		local at = Vector3.new(c.X, y, c.Z) + spot[2] * S
		run.Foes.spawn(run, spot[1], hall, at, { summoned = true })
	end
	for _, x in { -4, 4 } do
		local a = Vector3.new(c.X, y, c.Z) + Vector3.new(x, 0, 10) * S
		local b = a + Vector3.new(x * 1.5, 0, -6) * S
		run.Foes.spawn(run, "dummy_walker", hall, a, { summoned = true, path = { a, b } })
	end
	-- The lectern: a new spread of books.
	local folder = world.folder
	local base = start.center
	local floorY = y
	local lectern =
		block(folder, "YardLectern", Vector3.new(3, 4, 2), CFrame.new(base.X - 8, floorY + 2, base.Z - 6), "3f2c1e", Enum.Material.Wood)
	block(
		folder,
		"YardBook",
		Vector3.new(2.6, 0.3, 1.8),
		CFrame.new(base.X - 8, floorY + 4.2, base.Z - 6) * CFrame.Angles(math.rad(-20), 0, 0),
		"7a2e24",
		Enum.Material.Fabric
	)
	local books = prompt(lectern, "Try another book", "Lectern")
	books.Triggered:Connect(function(player)
		local climber = run.climbers[player]
		if not climber then
			return
		end
		run.bookSeed = (run.bookSeed or run.seed) + 7919
		climber.book = nil
		offerBooks(run, climber)
	end)
	local reset = prompt(lectern, "Reset the meter", "Damage Meter")
	reset.UIOffset = Vector2.new(0, 60)
	reset.KeyboardKeyCode = Enum.KeyCode.R
	reset.GamepadKeyCode = Enum.KeyCode.DPadRight
	reset.Triggered:Connect(function(player)
		local climber = run.climbers[player]
		if climber then
			Yard.reset(run, climber)
		end
	end)
	-- The shelf: relics to try (Loot lets a practice reliquary refill).
	run.Loot.reliquary(run, Vector3.new(base.X + 8, floorY, base.Z - 6), 3, 1, "yard-shelf")
	-- And beside it the Great Relics: whichever is taken replaces the last.
	run.Loot.greatStand(run, Vector3.new(base.X + 8, floorY, base.Z + 3), "yard-great")
	-- The gate home.
	local gate = block(folder, "YardGate", Vector3.new(6, 8, 1), CFrame.new(base.X, floorY + 4, base.Z + 10), "1a120c", Enum.Material.Wood)
	local glow = block(folder, "YardGateGlow", Vector3.new(5, 7, 0.2), gate.CFrame * CFrame.new(0, 0, -0.6), "ffbf73", Enum.Material.Neon)
	glow.Transparency = 0.6
	glow.CanCollide = false
	local home = prompt(gate, "Back to the Hearth", "Yard Gate")
	home.Triggered:Connect(function(player)
		if run.climbers[player] then
			leave(run, player)
		end
	end)
	for _, player in Players:GetPlayers() do
		player:SetAttribute("YardDps", nil)
	end
end

function Yard.welcome(player: Player)
	task.delay(4, function()
		notify:FireClient(player, {
			title = "The Training Yard",
			line = "Dummies never strike back. The lectern deals new books, the torn page is new each time, the shelves have relics to try, great ones too, and the gate takes you home.",
			color = Color3.fromHex("e0c8a0"),
			kind = "banner",
		})
	end)
end

return Yard
