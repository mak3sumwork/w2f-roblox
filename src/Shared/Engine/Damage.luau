--!strict
-- The primitives that change Health, shields and mana. Every change emits a log event.

local CombatLog = require("./CombatLog")
local Config = require("./CombatConfig")
local Fixed = require("./Fixed")
local Mods = require("./Mods")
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

-- Percent less damage the target takes after mitigation: Mods damageReductionWithAllies (while another ally lives)
-- and fullStacksDamageReduction (while its attack stacks are full). Capped at 100.
local function damageReduction(sim: Types.Sim, target: Types.Unit): number
	local reduction = 0
	local withAllies = Mods.Get(target.mods, "damageReductionWithAllies")
	if withAllies > 0 then
		for _, u in ipairs(sim.units) do
			if u ~= target and u.side == target.side and u.hp > 0 then
				reduction += withAllies
				break
			end
		end
	end
	if Unit.StacksFull(target) then
		reduction += Mods.Get(target.mods, "fullStacksDamageReduction")
	end
	return math.min(100, reduction)
end

local EXECUTING_CAUSES = { Attack = true, Spell = true, TwinShot = true }

-- Deals damage: the source's damage amp (Mods damagePerEnemyDeath) and sudden death grow the hit, then armor /
-- magic resist, then the target's damage reduction, then shields, then Health. A source with Mods executeBelow kills a
-- target its attack or ability left below that percent of max Health. Returns the Health lost.
function Damage.Deal(
	sim: Types.Sim,
	source: Types.Unit?,
	target: Types.Unit,
	amount: number,
	damageType: Types.DamageType,
	cause: string,
	crit: boolean?
): number
	if target.hp <= 0 or amount <= 0 then
		return 0
	end
	if source and source.side ~= target.side then
		local perDeath = Mods.Get(source.mods, "damagePerEnemyDeath")
		if perDeath > 0 then
			amount = Fixed.PercentOf(amount, 100 + perDeath * sim.deaths[target.side])
		end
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
	local reduction = damageReduction(sim, target)
	if reduction > 0 then
		remaining = Fixed.PercentOf(remaining, 100 - reduction)
	end

	local absorbed = 0
	local broken = 0
	while remaining > 0 and #target.shields > 0 do
		local shield = target.shields[1]
		local take = math.min(shield.amount, remaining)
		shield.amount -= take
		remaining -= take
		absorbed += take
		if shield.amount <= 0 then
			table.remove(target.shields, 1)
			broken += 1
		end
	end

	local lost = math.min(remaining, target.hp)
	target.hp -= lost
	if source then
		target.lastHitBy = source.id
		if source.side ~= target.side then
			target.recentHits[source.id] = sim.tick
		end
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
			target.hp,
			crit
		)
	)
	if target.manaMax > 0 then
		target.damageTaken += amount
	end
	local shieldMana = Mods.Get(target.mods, "manaOnShieldBreak")
	if broken > 0 and shieldMana > 0 then
		Damage.GainMana(sim, target, broken * shieldMana)
	end
	if source and EXECUTING_CAUSES[cause] and target.hp > 0 then
		local below = Mods.Get(source.mods, "executeBelow")
		if below > 0 and target.hp * 100 < below * target.maxHp then
			local rest = target.hp
			target.hp = 0
			table.insert(sim.events, CombatLog.Damage(sim.tick, source.id, target.id, rest, 0, "True", "Execute", 0))
			lost += rest
		end
	end
	return lost
end

-- Heals up to max Health: the target's healing bonus (Mods healingReceived), then sudden death, then Wound.
-- Returns the Health restored.
function Damage.Heal(sim: Types.Sim, source: Types.Unit, target: Types.Unit, amount: number): number
	amount = Damage.SuddenDeathHealing(sim, Fixed.PercentOf(amount, 100 + Mods.Get(target.mods, "healingReceived")))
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

-- Adds a shield: the target's shielding bonus (Mods shieldingReceived), then the sudden-death cut.
function Damage.GrantShield(sim: Types.Sim, source: Types.Unit, target: Types.Unit, amount: number, expires: number)
	amount = Damage.SuddenDeathHealing(sim, Fixed.PercentOf(amount, 100 + Mods.Get(target.mods, "shieldingReceived")))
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
