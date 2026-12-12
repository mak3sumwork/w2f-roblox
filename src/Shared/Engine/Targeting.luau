--!strict
-- Who an effect hits. Every list is in a total order (tie-break on unit id), never in table order.

local Hex = require("./Hex")
local Types = require("./Types")

local Targeting = {}

Targeting.KINDS = {
	Self = false,
	CurrentTarget = false,
	LowestHpEnemy = false,
	HighestHpEnemy = false,
	AllEnemies = false,
	AllAllies = false,
	LowestHpAllies = true, -- true = needs a count
	AdjacentEnemies = false,
	NearestEnemies = true,
}

local function living(sim: Types.Sim, side: Types.Side, wantSame: boolean): { Types.Unit }
	local out: { Types.Unit } = {}
	for _, u in ipairs(sim.units) do
		if u.hp > 0 and ((u.side == side) == wantSame) then
			table.insert(out, u)
		end
	end
	return out
end

local function take(list: { Types.Unit }, count: number?): { Types.Unit }
	if count == nil or count >= #list then
		return list
	end
	local out: { Types.Unit } = {}
	for i = 1, count do
		out[i] = list[i]
	end
	return out
end

-- The nearest living enemy; ties go to the lowest id.
function Targeting.Nearest(sim: Types.Sim, unit: Types.Unit): Types.Unit?
	local best: Types.Unit? = nil
	local bestDist = math.huge
	for _, u in ipairs(sim.units) do
		if u.hp > 0 and u.side ~= unit.side then
			local d = Hex.Distance(unit.x, unit.y, u.x, u.y)
			if d < bestDist then
				best = u
				bestDist = d
			end
		end
	end
	return best
end

-- The nearest living enemy within the unit's attack range (ties: lowest id), or nil.
function Targeting.NearestInRange(sim: Types.Sim, unit: Types.Unit): Types.Unit?
	local best = Targeting.Nearest(sim, unit)
	if best and Hex.Distance(unit.x, unit.y, best.x, best.y) <= unit.range then
		return best
	end
	return nil
end

function Targeting.Select(sim: Types.Sim, caster: Types.Unit, spec: Types.TargetSpec): { Types.Unit }
	local kind = spec.kind
	if kind == "Self" then
		if caster.hp > 0 then
			return { caster }
		end
		return {}
	elseif kind == "CurrentTarget" then
		local target = if caster.target then sim.units[caster.target] else nil
		if target and target.hp > 0 then
			return { target }
		end
		return {}
	elseif kind == "AllEnemies" then
		return living(sim, caster.side, false)
	elseif kind == "AllAllies" then
		return living(sim, caster.side, true)
	elseif kind == "AdjacentEnemies" then
		local out: { Types.Unit } = {}
		for _, u in living(sim, caster.side, false) do
			if Hex.Distance(caster.x, caster.y, u.x, u.y) == 1 then
				table.insert(out, u)
			end
		end
		return out
	elseif kind == "LowestHpEnemy" or kind == "HighestHpEnemy" then
		local list = living(sim, caster.side, false)
		local lowest = kind == "LowestHpEnemy"
		table.sort(list, function(a, b)
			if a.hp ~= b.hp then
				if lowest then
					return a.hp < b.hp
				end
				return a.hp > b.hp
			end
			return a.id < b.id
		end)
		return take(list, 1)
	elseif kind == "LowestHpAllies" then
		local list = living(sim, caster.side, true)
		table.sort(list, function(a, b)
			if a.hp ~= b.hp then
				return a.hp < b.hp
			end
			return a.id < b.id
		end)
		return take(list, spec.count)
	elseif kind == "NearestEnemies" then
		local list = living(sim, caster.side, false)
		table.sort(list, function(a, b)
			local da = Hex.Distance(caster.x, caster.y, a.x, a.y)
			local db = Hex.Distance(caster.x, caster.y, b.x, b.y)
			if da ~= db then
				return da < db
			end
			return a.id < b.id
		end)
		return take(list, spec.count)
	end
	error(`Targeting.Select: unknown target kind '{kind}'`)
end

return Targeting
