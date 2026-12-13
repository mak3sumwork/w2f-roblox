--!strict
-- A combat unit: stats from a champion definition at a star level, plus the derived values the simulator uses.

local Config = require("./CombatConfig")
local Fixed = require("./Fixed")
local Mods = require("./Mods")
local Statuses = require("./Statuses")
local Types = require("./Types")

local Unit = {}

-- Resolve a per-star value for a star level (1..3).
function Unit.Value(value: Types.Value, star: number): number
	if type(value) == "number" then
		return value
	end
	return value[star]
end

function Unit.new(id: number, side: Types.Side, def: Types.ChampionDef, star: number, x: number, y: number): Types.Unit
	local mods = Mods.new()
	if def.passive then
		Mods.Add(mods, Mods.AtStar(def.passive, star))
	end
	return {
		id = id,
		side = side,
		champion = def.id,
		name = def.name,
		star = star,
		x = x,
		y = y,
		hp = def.hp[star],
		maxHp = def.hp[star],
		ad = def.ad[star],
		baseAd = def.ad[star],
		armor = def.armor,
		mr = def.mr,
		ap = Config.BASE_AP,
		attackSpeed = def.attackSpeed,
		attackSpeedBonus = 0,
		range = def.range,
		mana = def.mana.start,
		manaMax = def.mana.max,
		manaRegen = 0,
		manaFraction = 0,
		critChance = Config.CRIT_CHANCE,
		critDamage = Config.CRIT_DAMAGE,
		mods = mods,
		startRow = y,
		attackCount = 0,
		attackStacks = 0,
		streakTarget = nil,
		streakCount = 0,
		recentHits = {},
		lastStandingDone = false,
		ability = def.ability,
		target = nil,
		attackReady = 0,
		castUntil = 0,
		moveUntil = 0,
		pathRetry = 0,
		damageTaken = 0,
		shields = {},
		statuses = {},
		dots = {},
		dead = false,
		lastHitBy = nil,
		dealt = {},
		reviveAt = nil,
		revived = false,
		traits = table.clone(def.traits),
		casts = 0,
		adjacentBonus = 0,
		def = def,
		summon = false,
		outUntil = nil,
		back = nil,
		pilot = nil,
		flags = {},
		stacks = {},
		attacksTaken = 0,
		dodged = {},
		rescued = {},
		marks = {},
		charges = 0,
		spellBonus = 0,
		surfaceAt = nil,
		plant = def.special == "Plant",
		totalDealt = 0,
	}
end

function Unit.IsAlive(unit: Types.Unit): boolean
	return unit.hp > 0
end

-- Alive and on the board (not banished, not piloting).
function Unit.InFight(unit: Types.Unit): boolean
	return unit.hp > 0 and unit.outUntil == nil
end

-- (base + flat bonuses) scaled by the percent statuses, never below 0.
function Unit.Armor(unit: Types.Unit): number
	local flat = unit.armor + Statuses.Sum(unit, "Armor")
	return math.max(0, Fixed.PercentOf(flat, 100 + Statuses.Sum(unit, "ArmorPercent")))
end

function Unit.MagicResist(unit: Types.Unit): number
	local flat = unit.mr + Statuses.Sum(unit, "MagicResist")
	return math.max(0, Fixed.PercentOf(flat, 100 + Statuses.Sum(unit, "MagicResistPercent")))
end

-- Ability Power with its statuses (Blossom).
function Unit.AbilityPower(unit: Types.Unit): number
	return math.max(0, unit.ap + Statuses.Sum(unit, "AbilityPower"))
end

function Unit.AttackDamage(unit: Types.Unit): number
	return math.max(0, Fixed.PercentOf(unit.ad, 100 + Statuses.Sum(unit, "AttackDamage")))
end

-- Turns the unit's mods into stats, once, before the fight starts: flat bonuses first, then percents.
function Unit.Bake(unit: Types.Unit)
	local m = unit.mods
	local get = Mods.Get
	unit.maxHp = Fixed.PercentOf(unit.maxHp + get(m, "health"), 100 + get(m, "healthPercent"))
	unit.hp = unit.maxHp
	unit.ad = Fixed.PercentOf(unit.ad + get(m, "attackDamage"), 100 + get(m, "attackDamagePercent"))
	unit.armor = Fixed.PercentOf(unit.armor + get(m, "armor"), 100 + get(m, "armorPercent"))
	unit.mr = Fixed.PercentOf(unit.mr + get(m, "magicResist"), 100 + get(m, "magicResistPercent"))
	unit.ap += get(m, "abilityPower")
	unit.attackSpeedBonus += get(m, "attackSpeed")
	unit.critChance += get(m, "critChance")
	unit.range += get(m, "rangeBonus")
	unit.critDamage += get(m, "critDamage")
	if unit.manaMax > 0 then
		unit.manaMax += get(m, "maxMana")
		unit.manaRegen += get(m, "manaRegen")
	end
end

-- Percent attack speed from attack stacks (Mods attackSpeedPerAttack).
function Unit.StackAttackSpeed(unit: Types.Unit): number
	return unit.attackStacks * Mods.Get(unit.mods, "attackSpeedPerAttack")
end

-- True while the attack stacks are full.
function Unit.StacksFull(unit: Types.Unit): boolean
	local max = Mods.Get(unit.mods, "attackStacksMax")
	return max > 0 and unit.attackStacks >= max
end

-- Can a hit on this unit be a critical strike? (Mods critImmune says no.)
function Unit.Critable(unit: Types.Unit): boolean
	return not Mods.Has(unit.mods, "critImmune")
end

-- A critical strike's damage.
function Unit.CritAmount(unit: Types.Unit, amount: number): number
	return Fixed.PercentOf(amount, unit.critDamage)
end

-- Ticks between two basic attacks.
function Unit.AttackInterval(unit: Types.Unit, overtime: boolean): number
	local bonus = Statuses.Sum(unit, "AttackSpeed") + unit.attackSpeedBonus + Unit.StackAttackSpeed(unit)
	local speed = Fixed.PercentOf(unit.attackSpeed, 100 + bonus)
	speed = math.max(Config.MIN_ATTACK_SPEED, speed)
	local interval = (Fixed.TICKS_PER_SECOND * 100) // speed
	if overtime then
		interval = math.max(1, interval // Config.OVERTIME_MULTIPLIER)
	end
	return interval
end

function Unit.MoveTicks(overtime: boolean): number
	if overtime then
		return math.max(1, Config.MOVE_TICKS // Config.OVERTIME_MULTIPLIER)
	end
	return Config.MOVE_TICKS
end

function Unit.CanAct(unit: Types.Unit): boolean
	return not Statuses.Has(unit, "Stun")
end

function Unit.CanMove(unit: Types.Unit): boolean
	return not Statuses.Has(unit, "Stun") and not Statuses.Has(unit, "Root")
end

return Unit
