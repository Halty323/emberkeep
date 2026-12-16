--!strict
-- Seeded randomness that gives the same numbers on every server, client and
-- test runner. Roblox's own Random is deterministic too, but only inside
-- Roblox; this one also runs under Lune, so the tests can check that a seed
-- always builds the same tower and the same spellbooks.
--
-- hash() is the FNV-1a hash the Godot game uses (Content.stable_hash), so
-- ids like "forge:2:<seed>:<slot>:<tier>" hash to the same numbers.

local TWO32 = 4294967296

local Rng = {}
Rng.__index = Rng

export type Rng = typeof(setmetatable({} :: { state: number }, Rng))

-- 32-bit multiply, wrapped, without losing precision in doubles.
local function imul(a: number, b: number): number
	local ah, al = bit32.rshift(a, 16), bit32.band(a, 0xffff)
	local bh, bl = bit32.rshift(b, 16), bit32.band(b, 0xffff)
	local high = bit32.lshift((ah * bl + al * bh) % 65536, 16)
	return (al * bl + high) % TWO32
end

-- FNV-1a, 32 bits, over the bytes of a string.
function Rng.hash(text: string): number
	local h = 2166136261
	for i = 1, #text do
		h = bit32.bxor(h, string.byte(text, i))
		-- 16777619 = 2^24 + 403
		h = (bit32.lshift(h, 24) + h * 403) % TWO32
	end
	return h
end

function Rng.new(seed: number | string): Rng
	local state: number
	if type(seed) == "string" then
		state = Rng.hash(seed)
	else
		state = math.floor(seed) % TWO32
	end
	return setmetatable({ state = state }, Rng)
end

-- A generator for one purpose, derived from parts: Rng.derive("floor", seed, 1).
function Rng.derive(...: any): Rng
	local parts = table.pack(...)
	local strings = table.create(parts.n)
	for i = 1, parts.n do
		strings[i] = tostring(parts[i])
	end
	return Rng.new(table.concat(strings, ":"))
end

-- Mulberry32: a float in [0, 1).
function Rng.next(self: Rng): number
	local t = (self.state + 0x6D2B79F5) % TWO32
	self.state = t
	t = imul(bit32.bxor(t, bit32.rshift(t, 15)), bit32.bor(t, 1))
	t = bit32.bxor(t, (t + imul(bit32.bxor(t, bit32.rshift(t, 7)), bit32.bor(t, 61))) % TWO32)
	return bit32.bxor(t, bit32.rshift(t, 14)) / TWO32
end

-- An integer in [low, high], both included.
function Rng.int(self: Rng, low: number, high: number): number
	return low + math.floor(self:next() * (high - low + 1))
end

function Rng.float(self: Rng, low: number, high: number): number
	return low + self:next() * (high - low)
end

function Rng.chance(self: Rng, p: number): boolean
	return self:next() < p
end

function Rng.pick<T>(self: Rng, list: { T }): T
	return list[self:int(1, #list)]
end

-- Weighted pick: weightOf(item) gives each item's weight.
function Rng.weighted<T>(self: Rng, list: { T }, weightOf: (T) -> number): T?
	local total = 0
	for _, item in list do
		total += math.max(0, weightOf(item))
	end
	if total <= 0 then
		return nil
	end
	local roll = self:next() * total
	for _, item in list do
		roll -= math.max(0, weightOf(item))
		if roll < 0 then
			return item
		end
	end
	return list[#list]
end

-- Shuffles in place (Fisher-Yates) and returns the list.
function Rng.shuffle<T>(self: Rng, list: { T }): { T }
	for i = #list, 2, -1 do
		local j = self:int(1, i)
		list[i], list[j] = list[j], list[i]
	end
	return list
end

return Rng
