--!strict
-- Torn pages: one line of a living spellbook on its own (Shared/Woven).
--
-- One lies somewhere on every floor. Lay it over the same line of your
-- book, hand it to a friend or burn it for coins. Dark pages are Death's:
-- stronger, and they cost a heart. After a climb one line of your book is
-- kept on your shelf in the Hearth, and one of the next four starting
-- books is written around it.
--
-- A page is written down as "path:123456", dark ones as "path:123456*".

local Forge = require(script.Parent.Forge)
local Rng = require(script.Parent.Rng)
local Woven = require(script.Parent.Woven)

local Pages = {}

export type Page = { line: string, root: number, dark: boolean? }

Pages.COLOR = Color3.fromHex("f0dcb0")
Pages.BURN_COINS = 10
-- How often each line turns up. The path and the ending change a book the
-- most without making it another book.
Pages.WEIGHT = { hand = 1, body = 0.8, path = 1.5, ending = 1.5, rhythm = 1, ink = 0.8 } :: { [string]: number }

function Pages.write(page: Page): string
	return `{page.line}:{string.format("%d", page.root)}{if page.dark then "*" else ""}`
end

-- A page from its text, or nil if it is not one.
function Pages.read(text: any): Page?
	if type(text) ~= "string" then
		return nil
	end
	local line, root, dark = string.match(text, "^(%l+):(%d+)(%*?)$")
	local value = tonumber(root)
	if not line or not value or value >= 2 ^ 32 or not table.find(Woven.PAGES, line) then
		return nil
	end
	return { line = line, root = value, dark = if dark == "*" then true else nil }
end

-- What a page says, in a few words.
function Pages.say(page: Page): string
	return Woven.say(page.line, Woven.roll(page.line, page.root))
end

-- The line of a book, as a page.
function Pages.of(book: Forge.Book, line: string): Page?
	local root = book.roots and book.roots[line]
	return if root then { line = line, root = root } else nil
end

-- A page that suits a book: another kind of line than the one it has, and
-- the book it makes passes the forge. The same key always finds the same
-- page for the same book. Nil if the book is too old to take pages.
function Pages.find(key: string, book: Forge.Book, dark: boolean?): (Page?, Forge.Book?)
	local lines, roots = book.lines :: any, book.roots
	if not lines or not roots then
		return nil, nil
	end
	local rng = Rng.derive("page", key)
	local spare: Page? = nil
	local spareBook: Forge.Book? = nil
	for _ = 1, 24 do
		local line = rng:weighted(Woven.PAGES, function(l)
			return Pages.WEIGHT[l]
		end) :: string
		local root = Rng.hash(`page:{key}:{rng:next()}`)
		local rolled = Woven.roll(line, root)
		if Woven.idOf(line, rolled) == Woven.idOf(line, lines[line]) then
			continue
		end
		local made, fault = Forge.lay(book, line, root, dark)
		if made then
			local page = { line = line, root = root, dark = dark }
			if not fault then
				return page, made
			end
			spare, spareBook = spare or page, spareBook or made
		end
	end
	return spare, spareBook
end

return Pages
