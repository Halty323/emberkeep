--!nonstrict
-- What lies on the floor, ported from scripts/combat/residue.gd: wax, ice,
-- fire, moss, glass, water and ink on a grid of flat tiles, and clouds of
-- spores or steam above it.
--
-- Wax and moss catch fire and the fire runs along them; chill turns wax and
-- water to ice; fire melts ice, burns ink away and boils water into steam;
-- lightning runs through a pool to every foe standing in it; glass splits
-- any spell that crosses it. Fire the party lit ("tame") never hurts the
-- party. Foes standing in water are soaked, in wax waxed, on ice chilled.

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Config = require(Shared.Config)

local Residue = {}
Residue.__index = Residue

local S = Config.STUDS_PER_METRE
Residue.TILE = 4.8 -- studs; a room cell is ten tiles across
local TILE = Residue.TILE
local FIRE_LIFE = 3.2
local ICE_LIFE = 9.0
local SPREAD_DELAY = 0.28
local MAX_CLOUDS = 5
local CLOUD_LIFE = 6.5
local STEAM_LIFE = 3.5
local CLOUD_BLAST = 22
local MAX_TILES = 1400

Residue.DRAG = { moss = 0.75, water = 0.8, ink = 0.6, ice = 1.12 }
-- What a foe takes from where it stands, as an element mark.
Residue.MARKS = { water = "tide", wax = "wax", ice = "frost" }

local LOOKS = {
	water = { color = Color3.fromHex("4f8fa8"), material = Enum.Material.Glass, transparency = 0.35, reflect = 0.25 },
	wax = { color = Color3.fromHex("e7d6ae"), material = Enum.Material.SmoothPlastic, transparency = 0.05, reflect = 0.1 },
	fire = { color = Color3.fromHex("ff7a2a"), material = Enum.Material.Neon, transparency = 0.2, reflect = 0 },
	ice = { color = Color3.fromHex("c4e8f5"), material = Enum.Material.Ice, transparency = 0.15, reflect = 0.2 },
	moss = { color = Color3.fromHex("5f8a42"), material = Enum.Material.Grass, transparency = 0, reflect = 0 },
	glass = { color = Color3.fromHex("d8f2ff"), material = Enum.Material.Glass, transparency = 0.45, reflect = 0.35 },
	ink = { color = Color3.fromHex("3a2e4a"), material = Enum.Material.SmoothPlastic, transparency = 0.05, reflect = 0.15 },
}
-- Moss that dried where it grew (the Burnt Halls).
local DRY = { color = Color3.fromHex("6e5638"), material = Enum.Material.Grass, transparency = 0, reflect = 0 }
local THICK = { wax = 0.35, ink = 0.25, moss = 0.25, water = 0.2, ice = 0.18, glass = 0.12, fire = 0.15 }
local CLOUD_COLORS = {
	spores = Color3.fromHex("c9d47a"),
	poisoned = Color3.fromHex("9fdb8a"),
	steam = Color3.fromHex("e8f0f4"),
}

local function key(ix: number, iz: number): string
	return `{ix},{iz}`
end

function Residue.new(run, world, parent: Instance)
	local folder = Instance.new("Folder")
	folder.Name = "Residue"
	folder.Parent = parent
	local self = setmetatable({
		run = run,
		world = world,
		origin = world.origin,
		folder = folder,
		tiles = {}, -- key -> { kind, ix, iz, age, life, spread, under, tame, part, lasting, born }
		count = 0,
		timed = {},
		clouds = {},
		tick = 0,
		flicker = 0,
		born = 0,
		dry = world.floor.hazard == "cinders",
		sheet = nil, -- { room, level }: a room under water (Run/Versions)
	}, Residue)
	return self
end

function Residue:destroy()
	self.folder:Destroy()
	self.tiles = {}
	self.clouds = {}
end

function Residue:index(at: Vector3): (number, number)
	local p = at - self.origin
	return math.floor(p.X / TILE), math.floor(p.Z / TILE)
end

function Residue:center(ix: number, iz: number): Vector3
	return self.origin + Vector3.new((ix + 0.5) * TILE, 0, (iz + 0.5) * TILE)
end

-- A tile is floor when its centre stands inside a room.
function Residue:isFloor(ix: number, iz: number): boolean
	local c = self:center(ix, iz)
	local roomId = self.run.Builder.roomAt(self.world, c)
	local room = roomId and self.world.rooms[roomId]
	return room ~= nil and self.run.Builder.inside(self.world, room, c, 1) and not self.run.Builder.pitAt(self.world, c, -TILE * 0.4)
end

function Residue:kindAt(at: Vector3): string
	local ix, iz = self:index(at)
	local tile = self.tiles[key(ix, iz)]
	if self.sheet and not (tile and tile.kind == "ice") and self:under(at) then
		return "water"
	end
	return if tile then tile.kind else ""
end

-- Whether the tide covers a point's floor.
function Residue:under(at: Vector3): boolean
	local sheet = self.sheet
	return sheet ~= nil
		and self.run.Builder.roomAt(self.world, at) == sheet.room.id
		and self.run.Builder.groundAt(self.world, at) < self.origin.Y + sheet.level
end

-- The tide comes in over a room, `level` studs deep, or goes out again. It
-- puts out what burns there, and what froze on it goes with it.
function Residue:flood(room, level: number?)
	local was = self.sheet
	self.sheet = if room then { room = room, level = level } else nil
	for _, t in if room or was then self:roomTiles(room or was.room) else {} do
		local tile = self.tiles[key(t[1], t[2])]
		if tile and (tile.floe or (room and tile.kind == "fire")) then
			self:setTile(t[1], t[2], "")
		end
	end
end

function Residue:tameAt(at: Vector3): boolean
	local ix, iz = self:index(at)
	local tile = self.tiles[key(ix, iz)]
	return tile ~= nil and tile.tame == true
end

-- Tiles whose centres fall within `radius` studs of a point.
function Residue:tilesIn(at: Vector3, radius: number): { { number } }
	local out = {}
	local r = math.max(radius, TILE * 0.5)
	local ax, az = self:index(at - Vector3.new(r, 0, r))
	local bx, bz = self:index(at + Vector3.new(r, 0, r))
	for ix = ax, bx do
		for iz = az, bz do
			local c = self:center(ix, iz)
			if Vector3.new(c.X - at.X, 0, c.Z - at.Z).Magnitude <= r and self:isFloor(ix, iz) then
				table.insert(out, { ix, iz })
			end
		end
	end
	return out
end

-- Every floor tile of a room.
function Residue:roomTiles(room): { { number } }
	local out = {}
	for _, cell in room.plan.cells do
		local c = self.run.Builder.cellCenter(self.origin, cell.x, cell.z)
		for _, t in self:tilesIn(c, Config.CELL * 0.72) do
			if self.run.Builder.roomAt(self.world, self:center(t[1], t[2])) == room.id then
				table.insert(out, t)
			end
		end
	end
	return out
end

local function styleTile(part: BasePart, kind: string, dry: boolean?)
	local look = if dry and kind == "moss" then DRY else LOOKS[kind]
	part.Color = look.color
	part.Material = look.material
	part.Transparency = look.transparency
	part.Reflectance = look.reflect
	part.Size = Vector3.new(TILE + 0.05, THICK[kind] or 0.2, TILE + 0.05)
end

function Residue:makePart(ix: number, iz: number, kind: string): BasePart
	local p = Instance.new("Part")
	p.Name = "Residue"
	p.Anchored = true
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.CastShadow = false
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	styleTile(p, kind, self.dry)
	local c = self:center(ix, iz)
	p.CFrame = CFrame.new(c.X, self.run.Builder.groundAt(self.world, c) + p.Size.Y / 2 + 0.02, c.Z)
	p.Parent = self.folder
	return p
end

-- Older temporary tiles go first when the floor is crowded.
function Residue:trim()
	if self.count <= MAX_TILES then
		return
	end
	local oldest, oldestKey = nil, nil
	for k, tile in self.tiles do
		if not tile.lasting and (not oldest or tile.born < oldest.born) then
			oldest, oldestKey = tile, k
		end
	end
	if oldestKey then
		self:setTile(oldest.ix, oldest.iz, "")
	end
end

function Residue:setTile(ix: number, iz: number, kind: string, lasting: boolean?, tame: boolean?)
	local k = key(ix, iz)
	local tile = self.tiles[k]
	local previous = if tile then tile.kind else ""
	if kind == previous and kind ~= "fire" and kind ~= "ice" then
		return
	end
	if kind == "" then
		if tile then
			if tile.part then
				tile.part:Destroy()
			end
			self.tiles[k] = nil
			self.timed[k] = nil
			self.count -= 1
		end
		return
	end
	local life = if lasting then -1 elseif kind == "fire" then FIRE_LIFE elseif kind == "ice" then ICE_LIFE else -1
	self.born += 1
	if tile then
		tile.under = if kind == "fire" or kind == "ice"
			then (if previous == "fire" or previous == "ice" then tile.under else previous)
			else ""
		tile.kind = kind
		tile.age = 0
		tile.life = life
		tile.spread = SPREAD_DELAY
		tile.tame = tame == true and kind == "fire"
		tile.lasting = lasting == true
		tile.born = self.born
		if kind ~= previous then
			styleTile(tile.part, kind, self.dry)
			local c = self:center(ix, iz)
			tile.part.CFrame = CFrame.new(c.X, self.run.Builder.groundAt(self.world, c) + tile.part.Size.Y / 2 + 0.02, c.Z)
		end
	else
		tile = {
			kind = kind,
			ix = ix,
			iz = iz,
			age = 0,
			life = life,
			spread = SPREAD_DELAY,
			under = "",
			tame = tame == true and kind == "fire",
			lasting = lasting == true,
			born = self.born,
			part = self:makePart(ix, iz, kind),
		}
		self.tiles[k] = tile
		self.count += 1
		self:trim()
	end
	if kind == "fire" or life > 0 then
		self.timed[k] = true
	else
		self.timed[k] = nil
	end
end

-- A room's floor wiped clean, and the air above it.
function Residue:clearRoom(room)
	for _, t in self:roomTiles(room) do
		self:setTile(t[1], t[2], "")
	end
	for i = #self.clouds, 1, -1 do
		if self.run.Builder.roomAt(self.world, self.clouds[i].at) == room.id then
			self:removeCloud(i)
		end
	end
end

-- Lays a patch. Fire only takes on wax and moss; nothing covers fire.
function Residue:add(kind: string, at: Vector3, radius: number, lasting: boolean?, tame: boolean?)
	for _, t in self:tilesIn(at, radius) do
		local tile = self.tiles[key(t[1], t[2])]
		local current = if tile then tile.kind else ""
		if kind == "fire" and current ~= "wax" and current ~= "moss" then
			continue
		end
		if current == "fire" and kind ~= "fire" then
			continue
		end
		self:setTile(t[1], t[2], kind, lasting, tame)
	end
end

-- Fire that takes on bare stone too, for a little while: a vent's breath.
function Residue:scorch(at: Vector3, radius: number, tame: boolean?)
	for _, t in self:tilesIn(at, radius) do
		local tile = self.tiles[key(t[1], t[2])]
		if (tile and tile.kind == "water") or (self.sheet and self:under(self:center(t[1], t[2]))) then
			continue
		end
		self:setTile(t[1], t[2], "fire", false, tame)
	end
end

function Residue:ignite(at: Vector3, radius: number, tame: boolean?)
	local boiled = false
	for _, t in self:tilesIn(at, radius) do
		local tile = self.tiles[key(t[1], t[2])]
		local current = if tile then tile.kind else ""
		if current == "wax" or current == "moss" then
			self:setTile(t[1], t[2], "fire", false, tame)
		elseif current == "ice" then
			self:setTile(t[1], t[2], if tile.under ~= "" then tile.under elseif tile.floe then "" else "water")
		elseif current == "ink" then
			self:setTile(t[1], t[2], "")
		elseif current == "water" then
			boiled = true
		end
	end
	if boiled and not self:cloudAt(at) then
		self:addCloud(at, math.max(1.2 * S, radius * 1.4), "steam")
	end
	-- One bursting cloud can set off the next, so each is looked up again.
	for _, cloud in table.clone(self.clouds) do
		local index = table.find(self.clouds, cloud)
		if
			index
			and cloud.kind == "spores"
			and Vector3.new(cloud.at.X - at.X, 0, cloud.at.Z - at.Z).Magnitude < cloud.radius + radius * 0.5
		then
			self:explodeCloud(index, tame)
		end
	end
end

function Residue:freeze(at: Vector3, radius: number)
	for _, t in self:tilesIn(at, radius) do
		local tile = self.tiles[key(t[1], t[2])]
		local current = if tile then tile.kind else ""
		if current ~= "ice" and self.sheet and self:under(self:center(t[1], t[2])) then
			-- A floe on the high water: somewhere to stand.
			self:setTile(t[1], t[2], "ice")
			local floe = self.tiles[key(t[1], t[2])]
			if floe then
				floe.floe = true
				floe.part.CFrame += Vector3.new(0, self.sheet.level, 0)
			end
			continue
		end
		if current == "wax" or current == "water" then
			self:setTile(t[1], t[2], "ice")
		elseif current == "fire" then
			self:setTile(t[1], t[2], if tile.under == "wax" then "wax" else "")
		end
	end
end

-- Burn, chill and poison meeting what lies here. Only the party's spells
-- react, so the fire they light is tame.
function Residue:react(at: Vector3, radius: number, stats)
	if (stats.burn or 0) > 0 or (stats.explosion or 0) > 0 then
		self:ignite(at, radius, true)
	end
	if (stats.chill or 0) > 0 then
		self:freeze(at, radius)
	end
	if (stats.poison or 0) > 0 then
		local cloud = self:cloudAt(at)
		if cloud then
			self:poisonCloud(cloud)
		end
	end
end

-- How much the floor drags at feet (1 is none).
function Residue:slowAt(at: Vector3): number
	local factor = Residue.DRAG[self:kindAt(at)] or 1
	local cloud = self:cloudAt(at)
	if cloud and self.clouds[cloud].kind == "spores" then
		factor *= 0.8
	end
	return factor
end

-- Tiles of `kinds` linked to a point through touching tiles of those kinds.
function Residue:linked(at: Vector3, reach: number, kinds: { string }): { any }
	local queue = {}
	local seen = {}
	for _, t in self:tilesIn(at, reach) do
		local tile = self.tiles[key(t[1], t[2])]
		if tile and table.find(kinds, tile.kind) then
			table.insert(queue, tile)
			seen[key(t[1], t[2])] = true
		end
	end
	local i = 1
	while i <= #queue and i < 500 do
		local tile = queue[i]
		i += 1
		for _, d in { { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 } } do
			local k = key(tile.ix + d[1], tile.iz + d[2])
			local next = self.tiles[k]
			if not seen[k] and next and table.find(kinds, next.kind) then
				seen[k] = true
				table.insert(queue, next)
			end
		end
	end
	return queue
end

-- Lightning striking a foe in water runs through the whole pool. Returns
-- how many foes it reached.
function Residue:shock(at: Vector3, damage: number, struck: { [number]: boolean }, climber): number
	if self:kindAt(at) ~= "water" then
		return 0
	end
	local pool = {}
	local tide = self.sheet ~= nil and self:under(at)
	for _, tile in self:linked(at, TILE * 0.6, { "water" }) do
		pool[key(tile.ix, tile.iz)] = true
	end
	local run = self.run
	local reached = 0
	for _, foe in table.clone(run.foes) do
		if foe.alive and not struck[foe.id] then
			local ix, iz = self:index(foe.position)
			if pool[key(ix, iz)] or (tide and not foe.def.flying and self:under(foe.position)) then
				struck[foe.id] = true
				run.Spells.fx(run, { t = "beam", a = at + Vector3.new(0, 0.5, 0), b = run.Foes.center(foe), c = Color3.fromHex("c4e2ff") })
				run.Foes.shocked(run, foe, damage, climber)
				reached += 1
			end
		end
	end
	return reached
end

function Residue:crossesGlass(a: Vector3, b: Vector3): boolean
	local steps = math.max(1, math.ceil((b - a).Magnitude / (TILE * 0.5)))
	for i = 0, steps do
		if self:kindAt(a:Lerp(b, i / steps)) == "glass" then
			return true
		end
	end
	return false
end

-- Clouds ---------------------------------------------------------------------

function Residue:addCloud(at: Vector3, radius: number, kind: string?, tame: boolean?)
	kind = kind or "spores"
	if #self.clouds >= MAX_CLOUDS then
		self:removeCloud(1)
	end
	local p = Instance.new("Part")
	p.Name = "Cloud"
	p.Shape = Enum.PartType.Ball
	p.Anchored = true
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.CastShadow = false
	p.Material = Enum.Material.SmoothPlastic
	p.Color = CLOUD_COLORS[kind]
	p.Transparency = 0.72
	p.Size = Vector3.new(radius * 2, radius * 1.2, radius * 2)
	p.CFrame = CFrame.new(Vector3.new(at.X, self.origin.Y + radius * 0.45, at.Z))
	p.Parent = self.folder
	local emitter = Instance.new("ParticleEmitter")
	emitter.Color = ColorSequence.new(CLOUD_COLORS[kind])
	emitter.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 1), NumberSequenceKeypoint.new(1, 3) })
	emitter.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.6), NumberSequenceKeypoint.new(1, 1) })
	emitter.Lifetime = NumberRange.new(1.5, 2.5)
	emitter.Rate = 6
	emitter.Speed = NumberRange.new(0.5, 1.5)
	emitter.SpreadAngle = Vector2.new(180, 180)
	emitter.Shape = Enum.ParticleEmitterShape.Sphere
	emitter.Parent = p
	table.insert(self.clouds, {
		at = Vector3.new(at.X, self.origin.Y, at.Z),
		radius = radius,
		kind = kind,
		age = 0,
		life = if kind == "steam" then STEAM_LIFE else CLOUD_LIFE,
		poisoned = false,
		tame = tame == true,
		part = p,
	})
end

function Residue:cloudAt(at: Vector3): number?
	for i, cloud in self.clouds do
		if Vector3.new(cloud.at.X - at.X, 0, cloud.at.Z - at.Z).Magnitude < cloud.radius then
			return i
		end
	end
	return nil
end

function Residue:removeCloud(index: number)
	local cloud = table.remove(self.clouds, index)
	if cloud and cloud.part then
		cloud.part:Destroy()
	end
end

function Residue:poisonCloud(index: number)
	local cloud = self.clouds[index]
	if cloud and cloud.kind == "spores" and not cloud.poisoned then
		cloud.poisoned = true
		cloud.age = math.min(cloud.age, CLOUD_LIFE * 0.4)
		cloud.part.Color = CLOUD_COLORS.poisoned
	end
end

-- Fire sets spores off: everything inside is struck, and the blast lights
-- what lies beneath. Spores the party set off spare the party.
function Residue:explodeCloud(index: number, tame: boolean?)
	local cloud = self.clouds[index]
	if not cloud then
		return
	end
	self:removeCloud(index)
	local run = self.run
	run.Spells.fx(run, { t = "ring", p = cloud.at, r = cloud.radius, c = Color3.fromHex("c9d47a") })
	run.Spells.fx(run, { t = "burst", p = cloud.at + Vector3.new(0, 2, 0), c = Color3.fromHex("e6d27a"), n = 14 })
	run.Spells.fx(run, { t = "shake", m = 0.2, p = cloud.at })
	run.Spells.makeNoise(run, cloud.at, 3)
	for _, foe in table.clone(run.foes) do
		if
			foe.alive
			and foe.targetable
			and Vector3.new(foe.position.X - cloud.at.X, 0, foe.position.Z - cloud.at.Z).Magnitude < cloud.radius + foe.radius
		then
			run.Foes.damage(run, foe, CLOUD_BLAST, { cause = "blast", owner = run.lastIgniter })
		end
	end
	if not tame then
		for _, climber in run.climbersList do
			local root = run.Party.root(climber)
			if root and Vector3.new(root.Position.X - cloud.at.X, 0, root.Position.Z - cloud.at.Z).Magnitude < cloud.radius then
				run.Director.hurtClimber(run, climber, 1, "bursting spores")
			end
		end
	end
	self:ignite(cloud.at, cloud.radius * 0.8, tame)
end

-- The clock ----------------------------------------------------------------

function Residue:step(dt: number)
	local run = self.run
	self.tick -= dt
	local touch = self.tick <= 0
	if touch then
		self.tick = 0.25
	end
	self.flicker -= dt
	local flicker = self.flicker <= 0
	if flicker then
		self.flicker = 0.12
	end
	for k in table.clone(self.timed) do
		local tile = self.tiles[k]
		if not tile then
			self.timed[k] = nil
			continue
		end
		tile.age += dt
		if tile.kind == "fire" then
			if flicker and tile.part then
				tile.part.Color = Color3.fromHex("ff7a2a"):Lerp(Color3.fromHex("ffc05a"), math.random())
			end
			tile.spread -= dt
			if tile.spread <= 0 then
				tile.spread = 99
				for _, d in { { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 } } do
					local next = self.tiles[key(tile.ix + d[1], tile.iz + d[2])]
					if next and (next.kind == "wax" or next.kind == "moss") then
						self:setTile(next.ix, next.iz, "fire", false, tile.tame)
					end
				end
			end
		end
		if tile.life > 0 and tile.age >= tile.life then
			-- Fire leaves nothing; ice melts back to what it was.
			self:setTile(tile.ix, tile.iz, if tile.kind == "ice" then tile.under else "")
		end
	end
	for _, cloud in table.clone(self.clouds) do
		local i = table.find(self.clouds, cloud)
		if not i then
			continue -- another cloud's burst took it
		end
		cloud.age += dt
		if cloud.age >= cloud.life then
			self:removeCloud(i)
			continue
		end
		cloud.part.Transparency = 0.72 + 0.25 * (cloud.age / cloud.life)
		if cloud.kind ~= "spores" then
			continue
		end
		if self:kindAt(cloud.at) == "fire" then
			self:explodeCloud(i, self:tameAt(cloud.at))
			continue
		end
		if touch then
			for _, foe in run.foes do
				if
					foe.alive
					and foe.targetable
					and Vector3.new(foe.position.X - cloud.at.X, 0, foe.position.Z - cloud.at.Z).Magnitude < cloud.radius
				then
					if cloud.poisoned then
						run.Foes.applyStatus(run, foe, { poison = 0.8 }, nil)
					elseif foe.poisonUntil > os.clock() then
						self:poisonCloud(i)
					end
				end
			end
		end
	end
	if not touch then
		return
	end
	local now = os.clock()
	for _, foe in run.foes do
		if not foe.alive or foe.def.flying then
			continue
		end
		local under = self:kindAt(foe.position)
		if under == "fire" then
			run.Foes.applyStatus(run, foe, { burn = 1.2 }, nil)
		elseif under == "water" then
			foe.burnUntil = 0 -- water puts a burning foe out
		end
		local mark = Residue.MARKS[under]
		if mark and (foe.marks[mark] or 0) < now + 1 then
			foe.marks[mark] = now + 1.5
			if mark == "frost" then
				foe.chillUntil = math.max(foe.chillUntil, now + 0.6)
				foe.chillPower = math.max(foe.chillPower, 0.8)
			end
		end
	end
	for _, climber in run.climbersList do
		local root = run.Party.root(climber)
		if root and not climber.downed then
			local at = root.Position
			if at.Y - self.run.Builder.groundAt(self.world, at) < 6 and self:kindAt(at) == "fire" and not self:tameAt(at) then
				run.Director.hurtClimber(run, climber, 1, "flames underfoot")
			end
			local drag = self:slowAt(at)
			local used = if (climber.stats.leaky_boots or 0) > 0 then "water" else ""
			local own = if (climber.stats.ink_well or 0) > 0 then "ink" else ""
			local kind = self:kindAt(at)
			if kind ~= "" and (kind == used or kind == own) then
				drag = 1 -- they are used to it
			end
			if math.abs(drag - (climber.footing or 1)) > 0.01 then
				climber.footing = drag
				run.Party.rebuild(climber)
			end
		end
	end
end

-- A splash where something lands, for show.
function Residue:splash(at: Vector3, kind: string)
	local look = LOOKS[kind]
	if look then
		self.run.Spells.fx(self.run, { t = "burst", p = at + Vector3.new(0, 1, 0), c = look.color, n = 5 })
	end
end

return Residue
