--!strict
-- Pinned fights. If one of these changes, a combat RULE changed: confirm that was intended, then update the numbers
-- (and note the rule in CLAUDE.md "Locked Mechanics").
local Check = require("./check")
local CombatSimulator = require("../src/Shared/Engine/CombatSimulator")
local Data = require("../src/Shared/Data")
local Types = require("../src/Shared/Engine/Types")

local boardA: { Types.Placement } = {
	{ champion = 102, star = 2, x = 2, y = 3 }, -- Bone
	{ champion = 104, star = 1, x = 4, y = 3 }, -- Nyx
	{ champion = 105, star = 1, x = 1, y = 1 }, -- Pyra
	{ champion = 106, star = 1, x = 3, y = 1 }, -- Rot
	{ champion = 201, star = 1, x = 5, y = 0 }, -- Fern
}
local boardB: { Types.Placement } = {
	{ champion = 305, star = 1, x = 3, y = 4 }, -- Soul
	{ champion = 303, star = 1, x = 5, y = 4 }, -- Faire
	{ champion = 301, star = 1, x = 2, y = 6 }, -- Baira
	{ champion = 302, star = 1, x = 4, y = 7 }, -- Cyla
	{ champion = 101, star = 1, x = 1, y = 5 }, -- Bit
}

local golden = {
	{ seed = 1, winner = "A", endTick = 881, events = 495, checksum = 3436692259 },
	{ seed = 2, winner = "A", endTick = 845, events = 496, checksum = 1424776799 },
	{ seed = 3, winner = "A", endTick = 817, events = 478, checksum = 3378634213 },
}

return function()
	for _, g in golden do
		local log =
			CombatSimulator.Simulate({ boardA = boardA, boardB = boardB, seed = g.seed, champions = Data.champions })
		Check.equal(log.winner, g.winner, `golden seed {g.seed}: winner`)
		Check.equal(log.endTick, g.endTick, `golden seed {g.seed}: end tick`)
		Check.equal(#log.events, g.events, `golden seed {g.seed}: event count`)
		Check.equal(log.checksum, g.checksum, `golden seed {g.seed}: checksum`)
	end
end
