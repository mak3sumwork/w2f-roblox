--!strict
-- Who an effect hits. Every list is in a total order (tie-break on unit id), never in table order.
-- An Untargetable enemy is never picked, by attacks or by effects.

local Config = require("./CombatConfig")
local Hex = require("./Hex")
local Statuses = require("./Statuses")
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
	EnemiesWithin = false,
	AroundTarget = false,
	DensestEnemyArea = false,
	PierceLine = false,
	Cone = false,
	TopDamageAlly = false,
}

-- Kinds built around the caster's current target: casting them needs that target in attack range.
Targeting.ANCHORED = { CurrentTarget = true, AroundTarget = true, PierceLine = true, Cone = true }

-- Kinds that take a radius (`radius` is required for these, optional for AroundTarget).
Targeting.RADIUS = { EnemiesWithin = true, AroundTarget = true, DensestEnemyArea = true, Cone = true }

function Targeting.CanBeTargeted(u: Types.Unit): boolean
	return u.hp > 0 and not Statuses.Has(u, "Untargetable")
end

-- Living allies (wantSame) or targetable enemies of `side`, in id order.
local function living(sim: Types.Sim, side: Types.Side, wantSame: boolean): { Types.Unit }
	local out: { Types.Unit } = {}
	for _, u in ipairs(sim.units) do
		if (u.side == side) == wantSame then
			if (wantSame and u.hp > 0) or (not wantSame and Targeting.CanBeTargeted(u)) then
				table.insert(out, u)
			end
		end
	end
	return out
end

local function within(list: { Types.Unit }, x: number, y: number, radius: number): { Types.Unit }
	local out: { Types.Unit } = {}
	for _, u in list do
		if Hex.Distance(x, y, u.x, u.y) <= radius then
			table.insert(out, u)
		end
	end
	return out
end

-- Damage `source` dealt in the last RECENT_TICKS (to `target` only, if given).
function Targeting.RecentDamage(sim: Types.Sim, source: Types.Unit, target: number?): number
	local total = 0
	for _, d in source.dealt do
		if sim.tick - d.tick < Config.RECENT_TICKS and (target == nil or d.target == target) then
			total += d.amount
		end
	end
	return total
end

-- The targetable enemy with the most enemies (itself included) within `radius` around it; ties: lowest id.
function Targeting.DensestCentre(sim: Types.Sim, caster: Types.Unit, radius: number): Types.Unit?
	local enemies = living(sim, caster.side, false)
	local best: Types.Unit? = nil
	local bestCount = 0
	for _, e in enemies do
		local n = #within(enemies, e.x, e.y, radius)
		if n > bestCount then
			best = e
			bestCount = n
		end
	end
	return best
end

local function currentTarget(sim: Types.Sim, caster: Types.Unit): Types.Unit?
	local t = if caster.target then sim.units[caster.target] else nil
	if t and Targeting.CanBeTargeted(t) then
		return t
	end
	return nil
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
		if u.side ~= unit.side and Targeting.CanBeTargeted(u) then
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
		local target = currentTarget(sim, caster)
		return if target then { target } else {}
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
	elseif kind == "EnemiesWithin" then
		return within(living(sim, caster.side, false), caster.x, caster.y, spec.radius or 1)
	elseif kind == "AroundTarget" then
		local t = currentTarget(sim, caster)
		if t == nil then
			return {}
		end
		local out: { Types.Unit } = {}
		for _, u in within(living(sim, caster.side, false), t.x, t.y, spec.radius or 1) do
			if u ~= t then
				table.insert(out, u)
			end
		end
		return out
	elseif kind == "DensestEnemyArea" then
		local centre = Targeting.DensestCentre(sim, caster, spec.radius or 1)
		if centre == nil then
			return {}
		end
		return within(living(sim, caster.side, false), centre.x, centre.y, spec.radius or 1)
	elseif kind == "PierceLine" then
		local t = currentTarget(sim, caster)
		if t == nil then
			return {}
		end
		local out: { Types.Unit } = { t }
		local d = Hex.Distance(caster.x, caster.y, t.x, t.y)
		local enemies = living(sim, caster.side, false)
		for i, p in Hex.Ray(caster.x, caster.y, t.x, t.y, Config.PIERCE_STEPS) do
			if i > d then
				if not Hex.InBounds(p.x, p.y) then
					break
				end
				for _, u in enemies do
					if u.x == p.x and u.y == p.y then
						table.insert(out, u)
					end
				end
			end
		end
		return out
	elseif kind == "Cone" then
		local t = currentTarget(sim, caster)
		if t == nil then
			return {}
		end
		local hexes: { [number]: boolean } = {}
		for _, p in Hex.Cone(caster.x, caster.y, t.x, t.y, spec.radius or 1) do
			hexes[p.y * Hex.WIDTH + p.x] = true
		end
		local out: { Types.Unit } = {}
		for _, u in living(sim, caster.side, false) do
			if hexes[u.y * Hex.WIDTH + u.x] then
				table.insert(out, u)
			end
		end
		return out
	elseif kind == "TopDamageAlly" then
		local best: Types.Unit? = nil
		local bestDamage = -1
		for _, u in living(sim, caster.side, true) do
			if u ~= caster then
				local dealt = Targeting.RecentDamage(sim, u)
				if dealt > bestDamage then
					best = u
					bestDamage = dealt
				end
			end
		end
		return if best then { best } else {}
	end
	error(`Targeting.Select: unknown target kind '{kind}'`)
end

return Targeting
