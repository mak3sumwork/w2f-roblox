--!strict
-- Many random fights with the real roster: every one must finish, replay cleanly and be reproducible.
local Check = require("./check")
local CombatLog = require("../src/Shared/Engine/CombatLog")
local CombatSimulator = require("../src/Shared/Engine/CombatSimulator")
local Data = require("../src/Shared/Data")
local Rng = require("../src/Shared/Engine/Rng")
local Types = require("../src/Shared/Engine/Types")

local FIGHTS = 120

-- A random board of 3..8 units in rows [firstRow, firstRow + 3]; with `items`, each unit may carry up to 3 MVP items.
local function randomBoard(rng: Rng.Rng, firstRow: number, items: boolean): { Types.Placement }
	local cells: { { number } } = {}
	for y = firstRow, firstRow + 3 do
		for x = 0, 6 do
			table.insert(cells, { x, y })
		end
	end
	local board: { Types.Placement } = {}
	for _ = 1, rng:Range(3, 8) do
		local pick = table.remove(cells, rng:Range(1, #cells)) :: { number }
		local star = 1
		if rng:Chance(25) then
			star = 2
		end
		if rng:Chance(5) then
			star = 3
		end
		local carried: { number } = {}
		if items then
			for _ = 1, rng:Range(0, 3) do
				table.insert(carried, Data.itemIds[rng:Range(1, #Data.itemIds)])
			end
		end
		table.insert(board, {
			champion = Data.championIds[rng:Range(1, #Data.championIds)],
			star = star,
			x = pick[1],
			y = pick[2],
			items = carried,
		})
	end
	return board
end

return function()
	local wins = { A = 0, B = 0, Draw = 0 }
	local totalTicks = 0
	local limitEnds = 0
	local casts = 0
	local fastestCasting = 0 -- casts per minute of the busiest caster, over fights of 20 s or more
	local allValid, allDeterministic, allFinished = true, true, true

	for seed = 1, FIGHTS do
		local rng = Rng.new(seed * 7919):Stream("boards")
		local full = seed % 2 == 0 -- every other fight with traits and items
		local setup: Types.Setup = {
			boardA = randomBoard(rng, 0, full),
			boardB = randomBoard(rng, 4, full),
			seed = seed,
			champions = Data.champions,
			traits = if full then Data.traits else nil,
			items = if full then Data.items else nil,
		}
		local log = CombatSimulator.Simulate(setup)
		if #CombatLog.Validate(log) > 0 then
			allValid = false
			print(`fuzz seed {seed}: {CombatLog.Validate(log)[1]}`)
		end
		if log.endTick > 3600 or log.events[#log.events].t ~= "End" then
			allFinished = false
		end
		if seed <= 40 and CombatSimulator.Simulate(setup).checksum ~= log.checksum then
			allDeterministic = false
		end
		wins[log.winner] += 1
		totalTicks += log.endTick
		if log.reason == "Limit" then
			limitEnds += 1
		end
		local perUnit: { [number]: number } = {}
		local longEnough = log.endTick >= 20 * 30
		for _, e in log.events do
			if e.t == "SpellCast" then
				casts += 1
				perUnit[e.unit] = (perUnit[e.unit] or 0) + 1
			end
		end
		if longEnough then
			for _, n in perUnit do
				fastestCasting = math.max(fastestCasting, n * 60 * 30 // log.endTick)
			end
		end
	end

	Check.truthy(allValid, "every random fight replays cleanly")
	Check.truthy(allFinished, "every random fight ends with End within the hard limit")
	Check.truthy(allDeterministic, "re-running a random fight gives the same checksum")
	Check.equal(wins.A + wins.B + wins.Draw, FIGHTS, "every fight has a result")
	Check.truthy(
		wins.A >= FIGHTS * 0.25 and wins.B >= FIGHTS * 0.25,
		`neither side dominates random boards (A {wins.A}, B {wins.B}, draws {wins.Draw})`
	)
	local meanSeconds = totalTicks / FIGHTS / 30
	Check.truthy(
		meanSeconds > 8 and meanSeconds < 60,
		`mean fight length is believable ({string.format("%.1f", meanSeconds)} s)`
	)
	Check.equal(limitEnds, 0, "sudden death ends every real-roster fight before the hard limit")
	-- A walled Les refills from the damage he takes: ~36 casts a minute in long overtime fights (2026-12-14: 53 casts in
	-- 87 s). The count grows with the fight's length, so the check is a rate: more than 60 a minute is a runaway.
	Check.truthy(fastestCasting <= 60, `no unit snowballs mana into endless casts (fastest: {fastestCasting} a minute)`)
	Check.truthy(casts > FIGHTS, `spells are cast ({casts})`)
end
