--!strict
-- The one finite pool of champion copies shared by every player (C++ `SharedChampionPool`). Every copy is in exactly one place:
-- the pool, a shop slot or a player's roster. `VerifyIntegrity` checks that given what everyone else holds.

local Rng = require("../Engine/Rng")
local Types = require("../Engine/Types")

type Fields = {
	champions: { [number]: Types.ChampionDef },
	initial: { [number]: number },
	remaining: { [number]: number },
	tierMembers: { { number } }, -- champion ids per cost, ascending
	tierRemaining: { number },
}

local SharedPool = {}
SharedPool.__index = SharedPool

export type SharedPool = typeof(setmetatable({} :: Fields, SharedPool))

-- `poolCopies[cost]` copies of every champion; ids are ordered ascending so draws never depend on table order.
function SharedPool.new(champions: { [number]: Types.ChampionDef }, poolCopies: { number }): SharedPool
	local ids: { number } = {}
	for id in champions do
		table.insert(ids, id)
	end
	table.sort(ids)
	local self: Fields = { champions = champions, initial = {}, remaining = {}, tierMembers = {}, tierRemaining = {} }
	for cost = 1, #poolCopies do
		self.tierMembers[cost] = {}
		self.tierRemaining[cost] = 0
	end
	for _, id in ids do
		local cost = champions[id].cost
		local copies = poolCopies[cost]
		assert(copies ~= nil, `SharedPool: champion {id} has cost {cost}, the pool has no tier for it`)
		self.initial[id] = copies
		self.remaining[id] = copies
		table.insert(self.tierMembers[cost], id)
		self.tierRemaining[cost] += copies
	end
	return setmetatable(self, SharedPool)
end

-- Copies a unit stands for: 1 star = 1, 2 star = 3, 3 star = 9.
local COPIES_FOR_STAR = { 1, 3, 9 }
function SharedPool.CopiesForStar(star: number): number
	return assert(COPIES_FOR_STAR[star], `SharedPool: star must be 1, 2 or 3 (got {star})`)
end

function SharedPool.Remaining(self: SharedPool, id: number): number
	return self.remaining[id] or 0
end

function SharedPool.Initial(self: SharedPool, id: number): number
	return self.initial[id] or 0
end

function SharedPool.RemainingInTier(self: SharedPool, cost: number): number
	return self.tierRemaining[cost] or 0
end

-- Takes one random copy of the given cost: every remaining COPY is equally likely, so a champion with more copies
-- left is drawn more often. Returns the champion id, or nil if the tier is sold out.
function SharedPool.Draw(self: SharedPool, cost: number, rng: Rng.Rng): number?
	local left = self:RemainingInTier(cost)
	if left <= 0 then
		return nil
	end
	local roll = rng:Below(left)
	for _, id in self.tierMembers[cost] do
		local copies = self.remaining[id]
		if roll < copies then
			self.remaining[id] -= 1
			self.tierRemaining[cost] -= 1
			return id
		end
		roll -= copies
	end
	error("SharedPool: tier count out of sync")
end

-- Takes `copies` of one champion (scripted setups, tests). False and no change if not enough remain.
function SharedPool.Take(self: SharedPool, id: number, copies: number): boolean
	local have = self.remaining[id]
	if have == nil or copies <= 0 or have < copies then
		return false
	end
	self.remaining[id] = have - copies
	self.tierRemaining[self.champions[id].cost] -= copies
	return true
end

-- Puts copies back. False and no change if that would pass the champion's supply: always a bookkeeping bug in the caller.
function SharedPool.Return(self: SharedPool, id: number, copies: number): boolean
	local have = self.remaining[id]
	if have == nil or copies <= 0 or have + copies > self.initial[id] then
		return false
	end
	self.remaining[id] = have + copies
	self.tierRemaining[self.champions[id].cost] += copies
	return true
end

-- `outstanding[id]` = copies held outside the pool (shop slots count 1, roster units CopiesForStar). Returns every champion
-- whose copies do not add up, plus any tier total out of sync (empty = the pool is consistent).
function SharedPool.VerifyIntegrity(self: SharedPool, outstanding: { [number]: number }): { string }
	local errors: { string } = {}
	for id, held in outstanding do
		if self.initial[id] == nil and held ~= 0 then
			table.insert(errors, `champion {id}: {held} copies held, but it is not in the pool`)
		end
	end
	for cost, members in self.tierMembers do
		local sum = 0
		for _, id in members do
			local held = outstanding[id] or 0
			sum += self.remaining[id]
			if self.remaining[id] + held ~= self.initial[id] then
				table.insert(
					errors,
					`champion {id}: {self.remaining[id]} in the pool + {held} held ~= {self.initial[id]} copies`
				)
			end
		end
		if sum ~= self.tierRemaining[cost] then
			table.insert(errors, `cost {cost}: tier count {self.tierRemaining[cost]} ~= {sum}`)
		end
	end
	table.sort(errors)
	return errors
end

return SharedPool
