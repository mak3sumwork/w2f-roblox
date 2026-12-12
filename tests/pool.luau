--!strict
local Check = require("./check")
local Fixtures = require("./fixtures")
local Rng = require("../src/Shared/Engine/Rng")
local SharedPool = require("../src/Shared/Match/SharedPool")

return function()
	local champions = Fixtures.library({
		Fixtures.champion(1, { cost = 1 }),
		Fixtures.champion(2, { cost = 1 }),
		Fixtures.champion(3, { cost = 2 }),
	})
	local pool = SharedPool.new(champions, { 4, 2, 1, 1, 1 })
	Check.equal(pool:Initial(1), 4, "cost-1 champions get the cost-1 copies")
	Check.equal(pool:Initial(3), 2, "cost-2 champions get the cost-2 copies")
	Check.equal(pool:Remaining(2), 4, "the pool starts full")
	Check.equal(pool:RemainingInTier(1), 8, "tier total = copies x champions")
	Check.equal(pool:RemainingInTier(3), 0, "an empty tier has 0")
	Check.equal(pool:Remaining(99), 0, "unknown champions have no copies")
	Check.equal(#pool:VerifyIntegrity({}), 0, "a full pool with nothing held is consistent")

	Check.equal(SharedPool.CopiesForStar(1), 1, "a 1-star unit is 1 copy")
	Check.equal(SharedPool.CopiesForStar(2), 3, "a 2-star unit is 3 copies")
	Check.equal(SharedPool.CopiesForStar(3), 9, "a 3-star unit is 9 copies")
	Check.equal(pcall(SharedPool.CopiesForStar, 4), false, "star 4 is an error")

	-- Draws: the tier empties copy by copy, then returns nil; the integrity check follows every step.
	local rng = Rng.new(5)
	local held: { [number]: number } = {}
	local consistent = true
	for _ = 1, 8 do
		local id = pool:Draw(1, rng)
		Check.truthy(id == 1 or id == 2, "a cost-1 draw gives a cost-1 champion")
		held[id :: number] = (held[id :: number] or 0) + 1
		consistent = consistent and #pool:VerifyIntegrity(held) == 0
	end
	Check.truthy(consistent, "pool + held adds up after every draw")
	Check.equal(held[1], 4, "every copy of champion 1 was drawn")
	Check.equal(held[2], 4, "every copy of champion 2 was drawn")
	Check.equal(pool:Draw(1, rng), nil, "a sold-out tier draws nothing")
	Check.equal(pool:Draw(4, rng), nil, "a tier with no champions draws nothing")
	Check.equal(pool:Draw(9, rng), nil, "a tier that does not exist draws nothing")

	-- Return and Take refuse anything that would break the books.
	Check.truthy(pool:Return(1, 3), "copies go back")
	held[1] -= 3
	Check.equal(pool:Remaining(1), 3, "returned copies are in the pool again")
	Check.truthy(not pool:Return(1, 2), "returning more than the supply is refused")
	Check.equal(pool:Remaining(1), 3, "...and changes nothing")
	Check.truthy(not pool:Return(99, 1), "returning an unknown champion is refused")
	Check.truthy(not pool:Return(1, 0), "returning 0 copies is refused")
	Check.truthy(pool:Take(1, 3), "copies can be taken on purpose")
	held[1] += 3
	Check.truthy(not pool:Take(1, 1), "taking from an empty champion is refused")
	Check.truthy(not pool:Take(3, 3), "taking more than remain is refused")
	Check.equal(pool:Remaining(3), 2, "...and changes nothing")
	Check.equal(#pool:VerifyIntegrity(held), 0, "still consistent")

	-- The check catches a copy that vanished or appeared.
	held[1] -= 1
	local errors = pool:VerifyIntegrity(held)
	Check.equal(#errors, 1, "a lost copy is reported")
	Check.truthy(string.find(errors[1], "champion 1", 1, true) ~= nil, `it names the champion ({errors[1]})`)
	held[1] += 2
	Check.equal(#pool:VerifyIntegrity(held), 1, "a duplicated copy is reported")
	held[1] -= 1
	held[42] = 1
	Check.equal(#pool:VerifyIntegrity(held), 1, "a held champion that is not in the pool is reported")
	held[42] = nil

	-- Each remaining COPY is equally likely: with 3 copies of A left and 1 of B, A is drawn about 3x as often.
	local counts = { [1] = 0, [2] = 0 }
	for seed = 1, 4000 do
		local p = SharedPool.new(champions, { 4, 2, 1, 1, 1 })
		p:Take(1, 1)
		p:Take(2, 3)
		local id = p:Draw(1, Rng.new(seed)) :: number
		counts[id] += 1
	end
	Check.truthy(counts[1] > 2850 and counts[1] < 3150, `3:1 copies -> about 3000 of 4000 draws ({counts[1]})`)

	-- Same seed, same draws (ids are walked in ascending order, never table order).
	local function sequence(seed: number): string
		local p = SharedPool.new(champions, { 4, 2, 1, 1, 1 })
		local r = Rng.new(seed)
		local out = {}
		for _ = 1, 8 do
			table.insert(out, tostring(p:Draw(1, r)))
		end
		return table.concat(out, ",")
	end
	Check.equal(sequence(7), sequence(7), "draws are deterministic")

	-- A champion whose cost has no pool tier is a loud error.
	local ok, err = pcall(SharedPool.new, Fixtures.library({ Fixtures.champion(9, { cost = 6 }) }), { 1, 1, 1, 1, 1 })
	Check.equal(ok, false, "cost 6 with a 5-tier pool errors")
	Check.truthy(string.find(tostring(err), "cost 6", 1, true) ~= nil, "the message names the cost")
end
