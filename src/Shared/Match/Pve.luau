--!strict
-- PvE rounds (C++ `Pve.cpp` + the drop half of `MatchManager.cpp`): which encounter a round uses, and paying drops.

local PlayerState = require("./PlayerState")
local Rng = require("../Engine/Rng")
local SharedPool = require("./SharedPool")
local Types = require("../Engine/Types")

export type Drop = { type: "Gold" | "Champion" | "Item", gold: number?, champion: number?, item: number? }

local Pve = {}

-- The encounter for a stage-round: the most specific match wins (stage + round > stage > round > any);
-- several equally specific ones are picked by `roll`. nil when nothing matches.
function Pve.Select(
	encounters: { [number]: Types.Encounter },
	ids: { number },
	stage: number,
	roundInStage: number,
	roll: number
): Types.Encounter?
	local best = -1
	local candidates: { Types.Encounter } = {}
	for _, id in ids do
		local e = encounters[id]
		local stageOk = e.stage == 0 or e.stage == stage
		local roundOk = e.round == 0 or e.round == roundInStage
		if stageOk and roundOk then
			local score = (if e.stage ~= 0 then 2 else 0) + (if e.round ~= 0 then 1 else 0)
			if score > best then
				best = score
				candidates = { e }
			elseif score == best then
				table.insert(candidates, e)
			end
		end
	end
	if #candidates == 0 then
		return nil
	end
	return candidates[roll % #candidates + 1]
end

local function usableCosts(line: Types.DropLine, pool: SharedPool.SharedPool): { number }
	local out: { number } = {}
	local costs: { number } = line.costs or {}
	for _, cost in costs do
		if pool:RemainingInTier(cost) > 0 and not table.find(out, cost) then
			table.insert(out, cost)
		end
	end
	return out
end

-- Can this line pay out right now? (A Champion line with every listed cost sold out cannot.)
function Pve.Usable(line: Types.DropLine, pool: SharedPool.SharedPool): boolean
	if line.type == "Champion" then
		return #usableCosts(line, pool) > 0
	elseif line.type == "Item" then
		return line.items ~= nil and #line.items > 0
	end
	return true
end

-- Pays one line once. A champion with no room on the roster (and no merge to make) goes back to the pool and is
-- paid as gold equal to its cost.
function Pve.PayLine(
	player: PlayerState.PlayerState,
	pool: SharedPool.SharedPool,
	champions: { [number]: Types.ChampionDef },
	line: Types.DropLine,
	rng: Rng.Rng
): Drop?
	if not Pve.Usable(line, pool) then
		return nil
	end
	if line.type == "Gold" then
		local lo, hi = line.minGold :: number, line.maxGold :: number
		local gold = rng:Range(lo, hi)
		player:AddGold(gold)
		return { type = "Gold", gold = gold }
	elseif line.type == "Champion" then
		local costs = usableCosts(line, pool)
		local id = pool:Draw(costs[rng:Below(#costs) + 1], rng) :: number
		if player:AcquireUnit(id, 0, false) == "Ok" then
			return { type = "Champion", champion = id }
		end
		assert(pool:Return(id, 1), "Pve: returned more copies than exist")
		local cost = champions[id].cost
		player:AddGold(cost)
		return { type = "Gold", gold = cost }
	end
	local items = line.items :: { number }
	local item = items[rng:Below(#items) + 1]
	if not player:AddItemToBag(item) then
		return nil
	end
	return { type = "Item", item = item }
end

-- One random drop for a win: a line picked by weight among the lines that can pay out.
function Pve.GrantDrop(
	player: PlayerState.PlayerState,
	pool: SharedPool.SharedPool,
	champions: { [number]: Types.ChampionDef },
	lines: { Types.DropLine },
	rng: Rng.Rng
): Drop?
	local total = 0
	local weights: { number } = {}
	for i, line in lines do
		weights[i] = if Pve.Usable(line, pool) then line.weight else 0
		total += weights[i]
	end
	if total <= 0 then
		return nil
	end
	local roll = rng:Below(total)
	for i, line in lines do
		if roll < weights[i] then
			return Pve.PayLine(player, pool, champions, line, rng)
		end
		roll -= weights[i]
	end
	return nil
end

-- Every guaranteed line, `count` times each (win or lose). Returns what was paid.
function Pve.GrantGuaranteed(
	player: PlayerState.PlayerState,
	pool: SharedPool.SharedPool,
	champions: { [number]: Types.ChampionDef },
	encounter: Types.Encounter,
	rng: Rng.Rng
): { Drop }
	local paid: { Drop } = {}
	for _, line in encounter.guaranteedDrops do
		for _ = 1, line.count do
			local drop = Pve.PayLine(player, pool, champions, line, rng)
			if drop then
				table.insert(paid, drop)
			end
		end
	end
	return paid
end

return Pve
