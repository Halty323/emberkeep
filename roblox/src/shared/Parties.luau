--!strict
-- Parties: up to four players who climb together. Pure rules only; the
-- server's Social module keeps the book and tells the players.
--
--   A party lives in one Hearth server and is known by a six-letter code.
--   The code travels in invites and with a climb's ticket, so members who
--   return from the tower find the same party again.
--   Any member may invite. The leader picks the climb, starts the ready
--   check and may remove members; a removed player needs a new invite.
--   Climbing with Roblox friends and climbing with someone far above or
--   below your level both pay extra XP, for everyone they apply to.

local Climbs = require(script.Parent.Climbs)
local Config = require(script.Parent.Config)
local Heat = require(script.Parent.Heat)

export type Party = {
	code: string,
	leader: number,
	members: { number }, -- in the order they joined
	mode: string,
	open: boolean, -- listed on the Quick Join board
	ready: { [number]: boolean },
	deadline: number?, -- when the ready check runs out; nil when none runs
	removed: { [number]: boolean },
}

export type Book = { parties: { [string]: Party }, home: { [number]: string } }

local Parties = {}

Parties.READY_SECONDS = 20
Parties.INVITE_SECONDS = 45

-- Codes ---------------------------------------------------------------------

Parties.CODE_LENGTH = 6
local LETTERS = "ABCDEFGHJKMNPQRSTUVWXYZ23456789" -- no I, L, O, 0 or 1
local PREFIX = "party:"

-- `random(low, high)` returns a whole number, both ends included.
function Parties.newCode(random: (number, number) -> number): string
	local out = {}
	for i = 1, Parties.CODE_LENGTH do
		local at = random(1, #LETTERS)
		out[i] = string.sub(LETTERS, at, at)
	end
	return table.concat(out)
end

function Parties.cleanCode(text: any): string?
	if type(text) ~= "string" or #text ~= Parties.CODE_LENGTH then
		return nil
	end
	local code = string.upper(text)
	for i = 1, #code do
		if not string.find(LETTERS, string.sub(code, i, i), 1, true) then
			return nil
		end
	end
	return code
end

-- What a Roblox invite carries, and reading it back.
function Parties.launchData(code: string): string
	return PREFIX .. code
end

function Parties.fromLaunchData(text: any): string?
	if type(text) ~= "string" or string.sub(text, 1, #PREFIX) ~= PREFIX then
		return nil
	end
	return Parties.cleanCode(string.sub(text, #PREFIX + 1))
end

-- The book --------------------------------------------------------------------

function Parties.book(): Book
	return { parties = {}, home = {} }
end

function Parties.of(book: Book, userId: number): Party?
	local code = book.home[userId]
	return if code then book.parties[code] else nil
end

-- Anything that changes who climbs, or what, calls a running check off.
function Parties.endCheck(party: Party)
	party.deadline = nil
	party.ready = {}
end

function Parties.leave(book: Book, userId: number): Party?
	local party = Parties.of(book, userId)
	book.home[userId] = nil
	if not party then
		return nil
	end
	local at = table.find(party.members, userId)
	if at then
		table.remove(party.members, at)
	end
	Parties.endCheck(party)
	if #party.members == 0 then
		book.parties[party.code] = nil
	elseif party.leader == userId then
		party.leader = party.members[1]
	end
	return party
end

function Parties.create(book: Book, userId: number, code: string): Party
	Parties.leave(book, userId)
	local party: Party = {
		code = code,
		leader = userId,
		members = { userId },
		mode = "climb",
		open = false,
		ready = {},
		deadline = nil,
		removed = {},
	}
	book.parties[code] = party
	book.home[userId] = code
	return party
end

function Parties.join(book: Book, userId: number, code: string): (Party?, string?)
	local party = book.parties[code]
	if not party then
		return nil, "That party has broken up."
	end
	if table.find(party.members, userId) then
		return party, nil
	end
	if party.removed[userId] then
		return nil, "You need a new invite to that party."
	end
	if #party.members >= Config.MAX_PARTY then
		return nil, "That party is full."
	end
	Parties.leave(book, userId)
	table.insert(party.members, userId)
	book.home[userId] = code
	Parties.endCheck(party)
	return party, nil
end

-- Back from a climb: the first member to return opens the party again
-- under its old code and the others find it.
function Parties.arrive(book: Book, userId: number, code: string): (Party?, string?)
	if book.parties[code] then
		return Parties.join(book, userId, code)
	end
	return Parties.create(book, userId, code), nil
end

-- A fresh invite clears an earlier removal.
function Parties.invited(party: Party, userId: number)
	party.removed[userId] = nil
end

local function leads(book: Book, leader: number, other: number?): Party?
	local party = Parties.of(book, leader)
	if not party or party.leader ~= leader then
		return nil
	end
	if other and (other == leader or not table.find(party.members, other)) then
		return nil
	end
	return party
end

function Parties.remove(book: Book, leader: number, userId: number): boolean
	local party = leads(book, leader, userId)
	if not party then
		return false
	end
	Parties.leave(book, userId)
	party.removed[userId] = true
	return true
end

function Parties.promote(book: Book, leader: number, userId: number): boolean
	local party = leads(book, leader, userId)
	if not party then
		return false
	end
	party.leader = userId
	Parties.endCheck(party)
	return true
end

function Parties.setMode(book: Book, leader: number, mode: string): boolean
	local party = leads(book, leader)
	if not party or not Climbs.MODES[mode] then
		return false
	end
	if party.mode ~= mode then
		party.mode = mode
		Parties.endCheck(party)
	end
	return true
end

function Parties.setOpen(book: Book, leader: number, open: boolean): boolean
	local party = leads(book, leader)
	if not party then
		return false
	end
	party.open = open
	return true
end

-- The ready check ----------------------------------------------------------------

function Parties.startCheck(party: Party, now: number)
	party.ready = { [party.leader] = true }
	party.deadline = now + Parties.READY_SECONDS
end

function Parties.setReady(party: Party, userId: number, ready: boolean)
	if party.deadline and table.find(party.members, userId) then
		party.ready[userId] = if ready then true else nil
	end
end

function Parties.allReady(party: Party): boolean
	if not party.deadline then
		return false
	end
	for _, id in party.members do
		if not party.ready[id] then
			return false
		end
	end
	return true
end

function Parties.expired(party: Party, now: number): boolean
	return party.deadline ~= nil and now >= party.deadline
end

-- The climb ------------------------------------------------------------------------

-- The leader's heat, as far as every member has unlocked it.
function Parties.heat(mode: string, choice: number, unlocked: { number }): number
	if not Climbs.mode(mode).heat then
		return 0
	end
	local heat = choice
	for _, n in unlocked do
		heat = math.min(heat, n)
	end
	return math.clamp(math.floor(heat), 0, Heat.MAX)
end

-- "The Daily Climb", "The Hollow Crown · Heroic".
function Parties.modeName(mode: string): string
	local name = Climbs.mode(mode).name
	return if string.sub(name, 1, 4) == "The " then name else `The {name}`
end

-- Why members of these levels cannot start this climb, or nil. `alone`
-- lets one player try a raid in Studio.
function Parties.blocked(mode: string, levels: { number }, alone: boolean?): string?
	local need = Climbs.requiredLevel(mode)
	for _, level in levels do
		if level < need then
			return `{Parties.modeName(mode)} opens at level {need} for each of you.`
		end
	end
	local fewest = Climbs.mode(mode).minParty or 1
	if #levels < fewest and not alone then
		return `{Parties.modeName(mode)} takes at least {fewest} climbers. The Raid Finder can match you with more.`
	end
	return nil
end

-- Bonuses ----------------------------------------------------------------------------

Parties.FRIEND_BONUS = 0.1
Parties.FRIEND_BONUS_MAX = 0.3
Parties.MENTOR_BONUS = 0.2
Parties.MENTOR_LEVELS = 30

-- Extra XP for climbing with this many Roblox friends.
function Parties.friendBonus(friends: number): number
	return math.min(Parties.FRIEND_BONUS_MAX, Parties.FRIEND_BONUS * friends)
end

-- Whether anyone in the party is thirty levels or more away from `level`.
function Parties.mentor(level: number, others: { number }): boolean
	for _, other in others do
		if math.abs(other - level) >= Parties.MENTOR_LEVELS then
			return true
		end
	end
	return false
end

-- Joining a climb in progress ------------------------------------------------------------

export type ClimbInfo = { mode: string, floor: number, last: number, count: number }

-- Whether a player of this level may ask to join a climb on its next floor.
function Parties.canAsk(climb: ClimbInfo, level: number?): (boolean, string?)
	local need = Climbs.requiredLevel(climb.mode)
	if climb.mode == "yard" then
		return false, "They are in the Training Yard."
	elseif Climbs.mode(climb.mode).seeded then
		return false, `Nobody can join a {Climbs.mode(climb.mode).name} once it starts.`
	elseif climb.count >= Config.MAX_PARTY then
		return false, "Their climb is full."
	elseif climb.floor >= climb.last then
		return false, if Climbs.mode(climb.mode).raid then "They are on the last wing." else "They are on the last floor."
	elseif level and level < need then
		return false, `{Parties.modeName(climb.mode)} opens at level {need}.`
	end
	return true, nil
end

-- The climbing party's answer: true or false once it is settled, nil while
-- it waits. More than half must agree; when the time is up, more yes than no.
function Parties.vote(yes: number, no: number, climbers: number, timeUp: boolean): boolean?
	if yes * 2 > climbers then
		return true
	elseif no > 0 and no * 2 >= climbers then
		return false
	elseif timeUp then
		return yes > no
	end
	return nil
end

return Parties
