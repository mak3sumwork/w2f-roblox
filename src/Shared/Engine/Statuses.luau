--!strict
-- Status effects on a unit. A status is active while tick < expires.
-- Applying a status with the same kind + key refreshes it instead of stacking.

local Types = require("./Types")

local Statuses = {}

Statuses.KINDS = {
	Stun = true,
	Root = true,
	Blind = true,
	Wound = true,
	AttackSpeed = true,
	AttackDamage = true,
	Armor = true,
	MagicResist = true,
	ArmorPercent = true,
	MagicResistPercent = true,
}

function Statuses.Apply(
	unit: Types.Unit,
	kind: Types.StatusKind,
	amount: number,
	expires: number,
	source: number,
	key: string
)
	for _, s in unit.statuses do
		if s.kind == kind and s.key == key then
			s.amount = amount
			s.expires = expires
			s.source = source
			return
		end
	end
	table.insert(unit.statuses, { kind = kind, amount = amount, expires = expires, source = source, key = key })
end

function Statuses.Has(unit: Types.Unit, kind: Types.StatusKind): boolean
	for _, s in unit.statuses do
		if s.kind == kind then
			return true
		end
	end
	return false
end

function Statuses.Sum(unit: Types.Unit, kind: Types.StatusKind): number
	local total = 0
	for _, s in unit.statuses do
		if s.kind == kind then
			total += s.amount
		end
	end
	return total
end

function Statuses.Max(unit: Types.Unit, kind: Types.StatusKind): number
	local best = 0
	for _, s in unit.statuses do
		if s.kind == kind and s.amount > best then
			best = s.amount
		end
	end
	return best
end

function Statuses.Expire(unit: Types.Unit, tick: number)
	for i = #unit.statuses, 1, -1 do
		if unit.statuses[i].expires <= tick then
			table.remove(unit.statuses, i)
		end
	end
end

return Statuses
