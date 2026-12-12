--!strict
-- The primitives that change Health, shields and mana. Every change emits a log event.

local CombatLog = require("./CombatLog")
local Config = require("./CombatConfig")
local Fixed = require("./Fixed")
local Statuses = require("./Statuses")
local Types = require("./Types")
local Unit = require("./Unit")

local Damage = {}

function Damage.GainMana(sim: Types.Sim, unit: Types.Unit, amount: number)
	if unit.manaMax <= 0 or unit.hp <= 0 or amount <= 0 then
		return
	end
	local new = math.min(unit.manaMax, unit.mana + amount)
	if new ~= unit.mana then
		unit.mana = new
		table.insert(sim.events, CombatLog.Mana(sim.tick, unit.id, new))
	end
end

-- Sudden death: the percent every hit grows by, +OVERTIME_DAMAGE_RAMP per whole second of overtime (0 in regulation).
function Damage.SuddenDeathRamp(sim: Types.Sim): number
	if not sim.overtime or sim.tick <= Config.OVERTIME_TICK then
		return 0
	end
	return (sim.tick - Config.OVERTIME_TICK) // Fixed.TICKS_PER_SECOND * Config.OVERTIME_DAMAGE_RAMP
end

-- Sudden death: heals and shields received in overtime are cut by OVERTIME_HEALING_CUT percent.
function Damage.SuddenDeathHealing(sim: Types.Sim, amount: number): number
	if not sim.overtime then
		return amount
	end
	return Fixed.PercentOf(amount, 100 - Config.OVERTIME_HEALING_CUT)
end

-- Turns the damage each unit took this tick into mana: 1 per DAMAGE_PER_MANA, at most DAMAGE_MANA_CAP per tick,
-- nothing while locked in a cast. Runs once at the end of the resolve phase, before deaths.
function Damage.ApplyDamageMana(sim: Types.Sim)
	for _, u in ipairs(sim.units) do
		local taken = u.damageTaken
		if taken > 0 then
			u.damageTaken = 0
			if sim.tick >= u.castUntil then
				Damage.GainMana(sim, u, math.min(Config.DAMAGE_MANA_CAP, taken // Config.DAMAGE_PER_MANA))
			end
		end
	end
end

-- Deals damage after armor / magic resist, then shields, then Health. Returns the Health lost.
function Damage.Deal(
	sim: Types.Sim,
	source: Types.Unit?,
	target: Types.Unit,
	amount: number,
	damageType: Types.DamageType,
	cause: string
): number
	if target.hp <= 0 or amount <= 0 then
		return 0
	end
	local ramp = Damage.SuddenDeathRamp(sim)
	if ramp > 0 then
		amount = Fixed.PercentOf(amount, 100 + ramp)
	end
	local remaining = amount
	if damageType == "Physical" then
		remaining = (amount * 100) // (100 + Unit.Armor(target))
	elseif damageType == "Magic" then
		remaining = (amount * 100) // (100 + Unit.MagicResist(target))
	end
	remaining = math.max(1, remaining)

	local absorbed = 0
	while remaining > 0 and #target.shields > 0 do
		local shield = target.shields[1]
		local take = math.min(shield.amount, remaining)
		shield.amount -= take
		remaining -= take
		absorbed += take
		if shield.amount <= 0 then
			table.remove(target.shields, 1)
		end
	end

	local lost = math.min(remaining, target.hp)
	target.hp -= lost
	if source then
		target.lastHitBy = source.id
	end
	table.insert(
		sim.events,
		CombatLog.Damage(
			sim.tick,
			if source then source.id else 0,
			target.id,
			lost,
			absorbed,
			damageType,
			cause,
			target.hp
		)
	)
	if target.manaMax > 0 then
		target.damageTaken += amount
	end
	return lost
end

-- Heals up to max Health. Sudden death, then Wound, reduce the heal. Returns the Health restored.
function Damage.Heal(sim: Types.Sim, source: Types.Unit, target: Types.Unit, amount: number): number
	amount = Damage.SuddenDeathHealing(sim, amount)
	if target.hp <= 0 or amount <= 0 then
		return 0
	end
	local wound = math.min(100, Statuses.Max(target, "Wound"))
	local healed = math.min(Fixed.PercentOf(amount, 100 - wound), target.maxHp - target.hp)
	if healed <= 0 then
		return 0
	end
	target.hp += healed
	table.insert(sim.events, CombatLog.Heal(sim.tick, source.id, target.id, healed, target.hp))
	return healed
end

-- Adds a shield (cut by sudden death in overtime).
function Damage.GrantShield(sim: Types.Sim, source: Types.Unit, target: Types.Unit, amount: number, expires: number)
	amount = Damage.SuddenDeathHealing(sim, amount)
	if target.hp <= 0 or amount <= 0 then
		return
	end
	table.insert(target.shields, { amount = amount, expires = expires })
	table.insert(sim.events, CombatLog.Shield(sim.tick, source.id, target.id, amount, expires))
end

-- Drops expired shields.
function Damage.ExpireShields(unit: Types.Unit, tick: number)
	for i = #unit.shields, 1, -1 do
		if unit.shields[i].expires <= tick then
			table.remove(unit.shields, i)
		end
	end
end

return Damage
