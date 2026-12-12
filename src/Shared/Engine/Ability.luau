--!strict
-- Ability effects. Each effect type is a general primitive driven by data, never by a champion's name.

local CombatLog = require("./CombatLog")
local Config = require("./CombatConfig")
local Damage = require("./Damage")
local Fixed = require("./Fixed")
local Hex = require("./Hex")
local Mods = require("./Mods")
local Statuses = require("./Statuses")
local Targeting = require("./Targeting")
local Types = require("./Types")
local Unit = require("./Unit")

local Ability = {}

type Handler = (
	sim: Types.Sim,
	caster: Types.Unit,
	ability: Types.Ability,
	effect: Types.Effect,
	targets: { Types.Unit }
) -> ()

local function amountOf(caster: Types.Unit, effect: Types.Effect): number
	return Unit.Value(effect.amount or 0, caster.star)
end

local function durationOf(caster: Types.Unit, effect: Types.Effect): number
	return Unit.Value(effect.duration or 0, caster.star)
end

-- Magic damage scales with AP; physical damage scales with the caster's AD growth over its star's AD (items,
-- traits, buffs). Then the caster's ability damage bonus (Mods abilityDamage).
local function scaled(caster: Types.Unit, damageType: Types.DamageType, amount: number): number
	if damageType == "Magic" then
		amount = Fixed.PercentOf(amount, caster.ap)
	elseif damageType == "Physical" and caster.baseAd > 0 then
		amount = Fixed.MulDiv(amount, Unit.AttackDamage(caster), caster.baseAd)
	end
	return Fixed.PercentOf(amount, 100 + Mods.Get(caster.mods, "abilityDamage"))
end

local handlers: { [string]: Handler } = {}

-- Ability hits crit only for casters with Mods abilityCrit (rolled per target from the "combat" stream).
handlers.Damage = function(sim, caster, _ability, effect, targets)
	local damageType: Types.DamageType = effect.damageType or "Physical"
	local amount = scaled(caster, damageType, amountOf(caster, effect))
	local canCrit = Mods.Has(caster.mods, "abilityCrit")
	for _, t in targets do
		local crit = canCrit and t.hp > 0 and sim.rng:Chance(caster.critChance)
		Damage.Deal(sim, caster, t, if crit then Unit.CritAmount(caster, amount) else amount, damageType, "Spell", crit)
	end
end

handlers.Shield = function(sim, caster, _ability, effect, targets)
	local amount = amountOf(caster, effect)
	local expires = sim.tick + durationOf(caster, effect)
	for _, t in targets do
		Damage.GrantShield(sim, caster, t, amount, expires)
	end
end

handlers.Heal = function(sim, caster, _ability, effect, targets)
	local amount = amountOf(caster, effect)
	for _, t in targets do
		Damage.Heal(sim, caster, t, amount)
	end
end

handlers.Status = function(sim, caster, ability, effect, targets)
	local kind: Types.StatusKind = assert(effect.status, "Status effect needs a status")
	local duration = durationOf(caster, effect)
	local amount = if effect.amount then amountOf(caster, effect) else 0
	for _, t in targets do
		if t.hp > 0 then
			Statuses.Apply(t, kind, amount, sim.tick + duration, caster.id, `{caster.id}:{ability.name}:{kind}`)
			table.insert(sim.events, CombatLog.Status(sim.tick, caster.id, t.id, kind, duration, amount))
		end
	end
end

handlers.DoT = function(sim, caster, ability, effect, targets)
	local damageType: Types.DamageType = effect.damageType or "Magic"
	local total = scaled(caster, damageType, amountOf(caster, effect))
	local duration = durationOf(caster, effect)
	local payouts = math.max(1, duration // Config.DOT_INTERVAL)
	local per = total // payouts
	local visual = effect.visual or "Burn"
	for _, t in targets do
		if t.hp > 0 then
			local key = `{caster.id}:{ability.name}`
			for i = #t.dots, 1, -1 do
				if t.dots[i].key == key then
					table.remove(t.dots, i)
				end
			end
			table.insert(t.dots, {
				key = key,
				source = caster.id,
				damageType = damageType,
				per = per,
				remainder = total - per * payouts,
				ticksLeft = payouts,
				nextTick = sim.tick + Config.DOT_INTERVAL,
				visual = visual,
			})
			table.insert(
				sim.events,
				CombatLog.Dot(sim.tick, caster.id, t.id, visual, damageType, total, payouts * Config.DOT_INTERVAL)
			)
		end
	end
end

Ability.EFFECT_TYPES = {
	Damage = true,
	Shield = true,
	Heal = true,
	Status = true,
	DoT = true,
}

-- Can the caster cast right now? Needs a living, in-range target for the first effect.
function Ability.CanCast(sim: Types.Sim, caster: Types.Unit, ability: Types.Ability): boolean
	local first = ability.effects[1]
	local targets = Targeting.Select(sim, caster, first.target)
	if #targets == 0 then
		return false
	end
	if first.target.kind == "CurrentTarget" then
		local t = targets[1]
		return Hex.Distance(caster.x, caster.y, t.x, t.y) <= caster.range
	end
	return true
end

-- `windup` is presentation only: the ticks of wind-up a viewer animates before the spell lands.
function Ability.Cast(sim: Types.Sim, caster: Types.Unit, ability: Types.Ability, windup: number)
	local firstTargets = Targeting.Select(sim, caster, ability.effects[1].target)
	local ids: { number } = {}
	for _, t in firstTargets do
		table.insert(ids, t.id)
	end
	table.insert(sim.events, CombatLog.SpellCast(sim.tick, caster.id, ability.name, ids, ability.castTicks, windup))
	for _, effect in ability.effects do
		local targets = Targeting.Select(sim, caster, effect.target)
		handlers[effect.type](sim, caster, ability, effect, targets)
	end
end

return Ability
