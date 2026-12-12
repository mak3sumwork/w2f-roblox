--!strict
-- Pinned fights. If one of these changes, a combat RULE changed: confirm that was intended, then update the numbers
-- (and note the rule in CLAUDE.md "Locked Mechanics").
local Check = require("./check")
local CombatSimulator = require("../src/Shared/Engine/CombatSimulator")
local Data = require("../src/Shared/Data")
local Types = require("../src/Shared/Engine/Types")

local mixedA: { Types.Placement } = {
	{ champion = 102, star = 2, x = 2, y = 3 }, -- Bone
	{ champion = 104, star = 1, x = 4, y = 3 }, -- Nyx
	{ champion = 105, star = 1, x = 1, y = 1 }, -- Pyra
	{ champion = 106, star = 1, x = 3, y = 1 }, -- Rot
	{ champion = 201, star = 1, x = 5, y = 0 }, -- Fern
}
local mixedB: { Types.Placement } = {
	{ champion = 305, star = 1, x = 3, y = 4 }, -- Soul
	{ champion = 303, star = 1, x = 5, y = 4 }, -- Faire
	{ champion = 301, star = 1, x = 2, y = 6 }, -- Baira
	{ champion = 302, star = 1, x = 4, y = 7 }, -- Cyla
	{ champion = 101, star = 1, x = 1, y = 5 }, -- Bit
}
-- Healers and shielders only: R1 stalled these to the hard limit; sudden death has to end them.
local fernA: { Types.Placement } = {
	{ champion = 201, star = 2, x = 2, y = 2 },
	{ champion = 201, star = 1, x = 4, y = 2 },
	{ champion = 201, star = 1, x = 3, y = 0 },
}
local fernB: { Types.Placement } = {
	{ champion = 201, star = 1, x = 2, y = 5 },
	{ champion = 201, star = 2, x = 4, y = 5 },
	{ champion = 201, star = 1, x = 3, y = 7 },
}
-- Blind + heal against stun + poison (R1's Nyx blind-lock lived here).
local nyxFernA: { Types.Placement } = {
	{ champion = 104, star = 2, x = 3, y = 3 },
	{ champion = 104, star = 1, x = 1, y = 2 },
	{ champion = 201, star = 1, x = 5, y = 1 },
}
local boneRotB: { Types.Placement } = {
	{ champion = 102, star = 1, x = 3, y = 4 },
	{ champion = 106, star = 1, x = 2, y = 6 },
	{ champion = 106, star = 1, x = 5, y = 6 },
}

-- Every MVP trait active (A: Bruiser, Bastion, Helios, Marksman; B: Duelist, Assassin, Sorcerer, Mystic) and every MVP
-- item carried: pins the trait and item hooks in a real fight.
local fullA: { Types.Placement } = {
	{ champion = 102, star = 1, x = 1, y = 3, items = { 35, 45 } }, -- Bone: Final Rampart, Pulsing Heart
	{ champion = 305, star = 1, x = 3, y = 3, items = { 25 } }, -- Soul: Soul's Sword
	{ champion = 104, star = 1, x = 5, y = 3, items = { 20 } }, -- Nyx: Fishtank
	{ champion = 401, star = 1, x = 2, y = 2, items = { 11 } }, -- Alesk: Sayona's Casket
	{ champion = 105, star = 1, x = 1, y = 0, items = { 36, 29 } }, -- Pyra: Twin Snipers, Full Kit
	{ champion = 302, star = 1, x = 5, y = 0, items = { 36 } }, -- Cyla: Twin Snipers
}
local fullB: { Types.Placement } = {
	{ champion = 101, star = 1, x = 1, y = 4, items = { 25 } }, -- Bit
	{ champion = 303, star = 1, x = 3, y = 4, items = { 29 } }, -- Faire
	{ champion = 202, star = 1, x = 5, y = 4, items = { 29 } }, -- Lunis
	{ champion = 304, star = 1, x = 4, y = 5, items = { 36 } }, -- Ravik
	{ champion = 106, star = 1, x = 0, y = 7, items = { 40 } }, -- Rot: Overcharger
	{ champion = 301, star = 1, x = 2, y = 7, items = { 40, 6 } }, -- Baira
	{ champion = 103, star = 1, x = 4, y = 7, items = { 11 } }, -- Mira
	{ champion = 201, star = 1, x = 6, y = 7, items = { 20 } }, -- Fern
}

local golden: { any } = {
	{
		name = "mixed",
		a = mixedA,
		b = mixedB,
		seed = 1,
		winner = "A",
		endTick = 902,
		events = 531,
		checksum = 275739728,
	},
	{
		name = "fern mirror",
		a = fernA,
		b = fernB,
		seed = 2,
		winner = "A",
		endTick = 1255,
		events = 1094,
		checksum = 2618073170,
	},
	{
		name = "nyx+fern vs bone+rot",
		a = nyxFernA,
		b = boneRotB,
		seed = 3,
		winner = "A",
		endTick = 692,
		events = 366,
		checksum = 3231127304,
	},
	{
		name = "traits and items",
		a = fullA,
		b = fullB,
		seed = 4,
		full = true,
		winner = "A",
		endTick = 673,
		events = 887,
		checksum = 1698575547,
	},
}

return function()
	for _, g in golden do
		local log = CombatSimulator.Simulate({
			boardA = g.a,
			boardB = g.b,
			seed = g.seed,
			champions = Data.champions,
			traits = if g.full then Data.traits else nil,
			items = if g.full then Data.items else nil,
		})
		Check.equal(log.winner, g.winner, `golden {g.name}: winner`)
		Check.equal(log.endTick, g.endTick, `golden {g.name}: end tick`)
		Check.equal(#log.events, g.events, `golden {g.name}: event count`)
		Check.equal(log.checksum, g.checksum, `golden {g.name}: checksum`)
		Check.equal(log.reason, "Wipe", `golden {g.name}: ends by a wipe, not the hard limit`)
	end
end
