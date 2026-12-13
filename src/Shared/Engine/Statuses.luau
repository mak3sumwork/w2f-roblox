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
	Tether = true,
	Untargetable = true,
	Taunt = true,
	Reflect = true,
	Link = true,
	DeathWard = true,
	Duel = true,
	HealthPercent = true,
	DamageHeal = true,
	CcImmune = true,
	Marked = true,
	Undying = true,
	AbilityPower = true,
}

-- Kinds whose `amount` means something (Armor / MagicResist flat, Tether and the rest percent).
Statuses.TAKES_AMOUNT = {
	Wound = true,
	AttackSpeed = true,
	AttackDamage = true,
	Armor = true,
	MagicResist = true,
	ArmorPercent = true,
	MagicResistPercent = true,
	Tether = true,
	Reflect = true,
	Link = true,
	DeathWard = true,
	Duel = true,
	HealthPercent = true,
	DamageHeal = true,
	Marked = true,
	AbilityPower = true,
}

function Statuses.Apply(
	unit: Types.Unit,
	kind: Types.StatusKind,
	amount: number,
	expires: number,
	source: number,
	key: string,
	attacks: number?
): Types.Status
	for _, s in unit.statuses do
		if s.kind == kind and s.key == key then
			s.amount = amount
			s.expires = expires
			s.source = source
			s.attacks = attacks
			return s
		end
	end
	local s: Types.Status =
		{ kind = kind, amount = amount, expires = expires, source = source, key = key, attacks = attacks }
	table.insert(unit.statuses, s)
	return s
end

-- Crowd control: what CcImmune stops (displacements are checked where they happen).
Statuses.CROWD_CONTROL = { Stun = true, Root = true, Taunt = true }

-- Removes every status of a kind.
function Statuses.Remove(unit: Types.Unit, kind: Types.StatusKind)
	for i = #unit.statuses, 1, -1 do
		if unit.statuses[i].kind == kind then
			table.remove(unit.statuses, i)
		end
	end
end

-- The holder attacked: statuses that last N attacks count one down and end at 0.
function Statuses.CountAttack(unit: Types.Unit)
	for i = #unit.statuses, 1, -1 do
		local s = unit.statuses[i]
		if s.attacks ~= nil then
			s.attacks -= 1
			if s.attacks <= 0 then
				table.remove(unit.statuses, i)
			end
		end
	end
end

-- The first status of a kind (application order), or nil.
function Statuses.First(unit: Types.Unit, kind: Types.StatusKind): Types.Status?
	for _, s in unit.statuses do
		if s.kind == kind then
			return s
		end
	end
	return nil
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
