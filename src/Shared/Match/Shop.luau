--!strict
-- One player's shop (C++ `ShopManager`). A champion in a shop slot is checked out of the shared pool; a refresh puts the
-- old offer back first (so a reroll can show the same champion again). Gold and room checks live in PlayerState.

local Rng = require("../Engine/Rng")
local SharedPool = require("./SharedPool")

type Fields = {
	pool: SharedPool.SharedPool,
	odds: { { number } },
	rng: Rng.Rng,
	slots: { number }, -- champion id, 0 = empty (bought, or the whole pool was empty)
}

local Shop = {}
Shop.__index = Shop

export type Shop = typeof(setmetatable({} :: Fields, Shop))

-- `odds[level][cost]` = relative weights; `rng` is this shop's own stream.
function Shop.new(pool: SharedPool.SharedPool, slotCount: number, odds: { { number } }, rng: Rng.Rng): Shop
	local slots: { number } = {}
	for i = 1, slotCount do
		slots[i] = 0
	end
	return setmetatable({ pool = pool, odds = odds, rng = rng, slots = slots } :: Fields, Shop)
end

function Shop.Slots(self: Shop): { number }
	return self.slots
end

-- Picks a cost from the level's odds among the costs the pool still has, then a copy inside it. If every cost this
-- level can roll is sold out, the nearest cost with stock to the level's most likely cost (the cheaper on a tie) is used
-- instead, so a slot is only empty when the whole pool is.
local function drawOne(self: Shop, level: number): number
	local odds = self.odds[level]
	local total = 0
	local weights: { number } = {}
	for cost = 1, #odds do
		weights[cost] = if self.pool:RemainingInTier(cost) > 0 then odds[cost] else 0
		total += weights[cost]
	end
	if total > 0 then
		local roll = self.rng:Below(total)
		for cost = 1, #weights do
			if roll < weights[cost] then
				return self.pool:Draw(cost, self.rng) :: number
			end
			roll -= weights[cost]
		end
	end
	local favourite = 1
	for cost = 2, #odds do
		if odds[cost] > odds[favourite] then
			favourite = cost
		end
	end
	for distance = 0, #odds - 1 do
		for _, cost in { favourite - distance, favourite + distance } do
			if cost >= 1 and cost <= #odds and self.pool:RemainingInTier(cost) > 0 then
				return self.pool:Draw(cost, self.rng) :: number
			end
		end
	end
	return 0
end

-- Puts every unbought offer back into the pool and empties the shop.
function Shop.Clear(self: Shop)
	for i, id in self.slots do
		if id ~= 0 then
			assert(self.pool:Return(id, 1), "Shop: returned more copies than the pool ever had")
			self.slots[i] = 0
		end
	end
end

-- A new offer for a player of `level`: the old one goes back first.
function Shop.Refresh(self: Shop, level: number)
	self:Clear()
	for i = 1, #self.slots do
		self.slots[i] = drawOne(self, level)
	end
end

-- Hands over the champion in `slot` (1-based): the slot empties, the copy stays out of the pool (it becomes a unit).
function Shop.Take(self: Shop, slot: number): number
	local id = self.slots[slot]
	assert(id ~= nil and id ~= 0, "Shop: Take on an empty or invalid slot")
	self.slots[slot] = 0
	return id
end

return Shop
