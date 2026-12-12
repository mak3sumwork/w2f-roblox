--!strict
local Check = require("./check")
local Config = require("../src/Shared/Match/Config")
local Fixtures = require("./fixtures")
local Rng = require("../src/Shared/Engine/Rng")
local SharedPool = require("../src/Shared/Match/SharedPool")
local Shop = require("../src/Shared/Match/Shop")

-- Copies outside the pool: one per shop slot.
local function held(shops: { Shop.Shop }): { [number]: number }
	local out: { [number]: number } = {}
	for _, s in shops do
		for _, id in s:Slots() do
			if id ~= 0 then
				out[id] = (out[id] or 0) + 1
			end
		end
	end
	return out
end

local function costOf(champions: { [number]: any }, id: number): number
	return champions[id].cost
end

return function()
	local config = Config.new()
	local defs = {}
	for i = 1, 5 do
		table.insert(defs, Fixtures.champion(i, { cost = 1 }))
		table.insert(defs, Fixtures.champion(10 + i, { cost = 2 }))
		table.insert(defs, Fixtures.champion(20 + i, { cost = 3 }))
	end
	local champions = Fixtures.library(defs)
	local pool = SharedPool.new(champions, config.poolCopies)
	local shop = Shop.new(pool, config.shopSlots, config.shopOdds, Rng.new(3):Stream("shop1"))

	Check.equal(#shop:Slots(), 5, "5 slots")
	Check.equal(shop:Slots()[1], 0, "a new shop is empty until the first refresh")
	shop:Refresh(1)
	for _, id in shop:Slots() do
		Check.equal(costOf(champions, id), 1, "level 1 only offers 1-cost champions")
	end
	Check.equal(#pool:VerifyIntegrity(held({ shop })), 0, "offered copies are checked out of the pool")
	Check.equal(pool:RemainingInTier(1), 5 * 29 - 5, "five copies left the pool")

	-- A refresh returns the old offer first.
	shop:Refresh(1)
	Check.equal(pool:RemainingInTier(1), 5 * 29 - 5, "a refresh keeps exactly one offer out")
	Check.equal(#pool:VerifyIntegrity(held({ shop })), 0, "consistent after a refresh")

	-- Take hands the copy over; the slot empties; the copy stays out of the pool.
	local slot1 = shop:Slots()[1]
	Check.equal(shop:Take(1), slot1, "Take returns the champion")
	Check.equal(shop:Slots()[1], 0, "the slot is empty")
	local bought = { [slot1] = 1 }
	local holding = held({ shop })
	holding[slot1] = (holding[slot1] or 0) + bought[slot1]
	Check.equal(#pool:VerifyIntegrity(holding), 0, "the bought copy is held, not returned")
	Check.equal(pcall(shop.Take, shop, 1), false, "taking an empty slot is an error (PlayerState checks first)")
	Check.equal(pcall(shop.Take, shop, 9), false, "taking a slot that does not exist is an error")

	-- Odds: at level 4 (55 / 30 / 15) over many refreshes the mix is close to the table.
	local counts = { 0, 0, 0 }
	local big = SharedPool.new(champions, { 100000, 100000, 100000, 1, 1 })
	local oddsShop = Shop.new(big, 5, config.shopOdds, Rng.new(11))
	for _ = 1, 2000 do
		oddsShop:Refresh(4)
		for _, id in oddsShop:Slots() do
			local cost = costOf(champions, id)
			counts[cost] += 1
		end
	end
	Check.truthy(math.abs(counts[1] - 5500) < 250, `level 4: about 55% 1-costs ({counts[1]} of 10000)`)
	Check.truthy(math.abs(counts[2] - 3000) < 250, `about 30% 2-costs ({counts[2]})`)
	Check.truthy(math.abs(counts[3] - 1500) < 200, `about 15% 3-costs ({counts[3]})`)

	-- A sold-out cost is skipped; when every cost the level can roll is gone, the nearest cost with stock is used.
	local tiny = SharedPool.new(champions, { 1, 1, 1, 1, 1 })
	local a = Shop.new(tiny, 5, config.shopOdds, Rng.new(1))
	a:Refresh(1)
	for _, id in a:Slots() do
		Check.equal(costOf(champions, id), 1, "the five 1-cost copies are offered")
	end
	local b = Shop.new(tiny, 5, config.shopOdds, Rng.new(2))
	b:Refresh(1)
	for _, id in b:Slots() do
		Check.equal(costOf(champions, id), 2, "1-costs sold out: a level-1 shop falls back to 2-costs (nearest)")
	end
	local c = Shop.new(tiny, 5, config.shopOdds, Rng.new(3))
	c:Refresh(1)
	for _, id in c:Slots() do
		Check.equal(costOf(champions, id), 3, "then 3-costs")
	end
	local d = Shop.new(tiny, 5, config.shopOdds, Rng.new(4))
	d:Refresh(1)
	for _, id in d:Slots() do
		Check.equal(id, 0, "the whole pool is empty: slots stay empty, no error")
	end
	Check.equal(#tiny:VerifyIntegrity(held({ a, b, c, d })), 0, "every copy is in exactly one shop")
	a:Clear()
	Check.equal(tiny:RemainingInTier(1), 5, "Clear returns the offer")
	Check.equal(a:Slots()[1], 0, "and empties the shop")
	Check.equal(#tiny:VerifyIntegrity(held({ a, b, c, d })), 0, "still consistent")

	-- Fallback tie: a level that only rolls 2-costs, with 2-costs sold out and 1-costs and 3-costs left: the cheaper wins.
	local tieChampions = Fixtures.library({ Fixtures.champion(1, { cost = 1 }), Fixtures.champion(3, { cost = 3 }) })
	local tiePool = SharedPool.new(tieChampions, { 1, 1, 1 })
	local e = Shop.new(tiePool, 1, { { 0, 100, 0 } }, Rng.new(5))
	e:Refresh(1)
	Check.equal(e:Slots()[1], 1, "nearest stock to the favourite cost 2: 1 and 3 tie, the cheaper (1) is used")
	e:Take(1)
	e:Refresh(1)
	Check.equal(e:Slots()[1], 3, "with 1-costs gone too, the 3-cost")

	-- Same seed, same offers.
	local function offers(seed: number): string
		local p = SharedPool.new(champions, config.poolCopies)
		local s = Shop.new(p, 5, config.shopOdds, Rng.new(seed))
		local out = {}
		for _ = 1, 10 do
			s:Refresh(6)
			table.insert(out, table.concat(s:Slots(), ","))
		end
		return table.concat(out, ";")
	end
	Check.equal(offers(42), offers(42), "shops are deterministic")
	Check.truthy(offers(42) ~= offers(43), "a different seed deals different offers")
end
