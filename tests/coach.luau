--!strict
local Check = require("./check")
local Coach = require("../src/Shared/Protocol/Coach")

local function situation(overrides: { [string]: any }): Coach.Situation
	local s: { [string]: any } = {
		phase = "Planning",
		alive = true,
		level = 3,
		boardCount = 3,
		benchCount = 0,
		gold = 0,
		cheapestOffer = 1,
		bagCount = 0,
		pve = false,
	}
	for k, v in overrides do
		s[k] = v
	end
	return s :: any
end

local function has(text: string, word: string, label: string)
	Check.truthy(string.find(text, word, 1, true) ~= nil, `{label}: "{text}" mentions "{word}"`)
end

return function()
	has(Coach.Hint(situation({ alive = false })), "out", "eliminated")
	has(Coach.Hint(situation({ phase = "Combat" })), "Health", "PvP combat")
	has(Coach.Hint(situation({ phase = "Combat", pve = true })), "monsters", "PvE combat")
	has(Coach.Hint(situation({ phase = "Resolution" })), "Next round", "resolution")
	-- The opening: a free unit on the bench and an empty board -> drag it, even with gold to spend.
	has(
		Coach.Hint(situation({ boardCount = 0, benchCount = 1, level = 1, gold = 5 })),
		"Drag",
		"unit waiting on the bench"
	)
	has(Coach.Hint(situation({ boardCount = 0, gold = 1 })), "Tap a card", "nothing at all, can buy")
	has(Coach.Hint(situation({ bagCount = 2 })), "item", "items to hand out")
	has(Coach.Hint(situation({ boardCount = 2, gold = 3 })), "room", "room on the board")
	has(Coach.Hint(situation({ gold = 3 })), "3 copies", "board full, gold left")
	has(Coach.Hint(situation({ gold = 3, cheapestOffer = 4 })), "Ready", "cannot afford anything")
	local emptyShop = situation({ gold = 3 })
	emptyShop.cheapestOffer = nil
	has(Coach.Hint(emptyShop), "Ready", "empty shop")
	-- A full board with a unit on the bench is not "drag": the board is full.
	has(Coach.Hint(situation({ benchCount = 2 })), "Ready", "full board, bench units, no gold")

	local units = {
		{ champion = 101, star = 1 },
		{ champion = 101, star = 1 },
		{ champion = 101, star = 2 },
		{ champion = 102, star = 1 },
	}
	Check.equal(Coach.Copies(units, 101), 2, "two 1-star copies (the 2-star does not count)")
	Check.equal(Coach.Copies(units, 103), 0, "none owned")
end
