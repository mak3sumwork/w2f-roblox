--!strict
-- Ability effects. Each effect type is a general primitive driven by data, never by a champion's name.
-- A cast runs its effects in order; each effect picks its targets when it runs. `strength` (percent, 100 = normal)
-- scales every amount of a cast (a Rally recast at 50%), never durations.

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

-- One cast in progress: what it may scale by, and whether it has killed an enemy yet.
type Cast = { strength: number, killed: boolean }

type Handler = (
	sim: Types.Sim,
	caster: Types.Unit,
	ability: Types.Ability,
	effect: Types.Effect,
	targets: { Types.Unit },
	cast: Cast
) -> ()

local function amountOf(caster: Types.Unit, value: Types.Value?, cast: Cast): number
	return Fixed.PercentOf(Unit.Value(value or 0, caster.star), cast.strength)
end

local function durationOf(caster: Types.Unit, effect: Types.Effect): number
	return Unit.Value(effect.duration or 0, caster.star)
end

-- Magic damage scales with AP; physical damage scales with the caster's AD growth over its star's AD (items,
-- traits, buffs, steals). Then the caster's ability damage bonus (Mods abilityDamage).
local function scaled(caster: Types.Unit, damageType: Types.DamageType, amount: number): number
	if damageType == "Magic" then
		amount = Fixed.PercentOf(amount, caster.ap)
	elseif damageType == "Physical" and caster.baseAd > 0 then
		amount = Fixed.MulDiv(amount, Unit.AttackDamage(caster), caster.baseAd)
	end
	return Fixed.PercentOf(amount, 100 + Mods.Get(caster.mods, "abilityDamage"))
end

local function key(x: number, y: number): number
	return y * Hex.WIDTH + x
end

-- Moves a unit to a free hex at once and logs it.
local function jump(sim: Types.Sim, u: Types.Unit, x: number, y: number)
	if x == u.x and y == u.y then
		return
	end
	sim.grid[key(u.x, u.y)] = nil
	table.insert(sim.events, CombatLog.Dash(sim.tick, u.id, u.x, u.y, x, y, Config.DASH_TICKS))
	u.x, u.y = x, y
	sim.grid[key(x, y)] = u.id
end

local function isBlocked(sim: Types.Sim, self: Types.Unit): (number, number) -> boolean
	return function(x: number, y: number): boolean
		local at = sim.grid[key(x, y)]
		return at ~= nil and at ~= self.id
	end
end

-- Jumps `u` to the hex behind `target` (seen from u), or the nearest free hex to it.
function Ability.JumpBehind(sim: Types.Sim, u: Types.Unit, target: Types.Unit)
	local behind = Hex.Behind(u.x, u.y, target.x, target.y)
	local spot = Hex.NearestFree(behind.x, behind.y, isBlocked(sim, u))
	if spot then
		jump(sim, u, spot.x, spot.y)
	end
end

local handlers: { [string]: Handler } = {}

-- Ability hits crit only for casters with Mods abilityCrit (rolled per target from the "combat" stream). `growth` makes
-- each target after the first take that percent more than the one before. `waves` repeats the effect on later ticks.
local function hit(
	sim: Types.Sim,
	caster: Types.Unit,
	effect: Types.Effect,
	targets: { Types.Unit },
	cast: Cast,
	bonus: {
		[number]: number,
	}
)
	local damageType: Types.DamageType = effect.damageType or "Physical"
	local amount = scaled(caster, damageType, amountOf(caster, effect.amount, cast))
	local canCrit = Mods.Has(caster.mods, "abilityCrit")
	for _, t in targets do
		local this = Fixed.PercentOf(amount, 100 + (bonus[t.id] or 0))
		local crit = canCrit and t.hp > 0 and sim.rng:Chance(caster.critChance)
		Damage.Deal(sim, caster, t, if crit then Unit.CritAmount(caster, this) else this, damageType, "Spell", crit)
		if effect.growth then
			amount = Fixed.PercentOf(amount, 100 + effect.growth)
		end
	end
end

-- One wave of a waves effect: lands on whoever the target spec picks now; enemies the previous wave also hit take
-- waveBonus percent more per wave in a row. Schedules the next wave.
local function wave(sim: Types.Sim, p: Types.Pending)
	local caster, effect = p.caster, p.effect
	local targets = Targeting.Select(sim, caster, effect.target)
	if #targets > 0 then
		local centre = if effect.target.kind == "DensestEnemyArea"
			then Targeting.DensestCentre(sim, caster, effect.target.radius or 1)
			else nil
		local at = centre or targets[1]
		table.insert(
			sim.events,
			CombatLog.Area(sim.tick, caster.id, at.x, at.y, effect.target.radius or 0, p.ability.name)
		)
		hit(sim, caster, effect, targets, { strength = p.strength, killed = false }, p.bonus)
	end
	if p.wave < (effect.waves or 1) then
		local nextBonus: { [number]: number } = {}
		for _, t in targets do
			nextBonus[t.id] = (p.bonus[t.id] or 0) + (effect.waveBonus or 0)
		end
		table.insert(sim.pending, {
			at = sim.tick + (effect.waveInterval or 1),
			caster = caster,
			ability = p.ability,
			effect = effect,
			strength = p.strength,
			wave = p.wave + 1,
			bonus = nextBonus,
		})
	end
end

handlers.Damage = function(sim, caster, ability, effect, targets, cast)
	if (effect.waves or 1) > 1 then
		wave(sim, {
			at = sim.tick,
			caster = caster,
			ability = ability,
			effect = effect,
			strength = cast.strength,
			wave = 1,
			bonus = {},
		})
	else
		hit(sim, caster, effect, targets, cast, {})
	end
end

handlers.Shield = function(sim, caster, _ability, effect, targets, cast)
	local amount = if effect.healthPercent
		then Fixed.PercentOf(caster.maxHp, amountOf(caster, effect.healthPercent, cast))
		else amountOf(caster, effect.amount, cast)
	local expires = sim.tick + durationOf(caster, effect)
	local burst: Types.Burst? = nil
	if effect.burstDamage then
		local damageType: Types.DamageType = effect.burstType or "Magic"
		burst = {
			source = caster.id,
			amount = scaled(caster, damageType, amountOf(caster, effect.burstDamage, cast)),
			radius = effect.burstRadius or 1,
			damageType = damageType,
		}
	end
	for _, t in targets do
		Damage.GrantShield(sim, caster, t, amount, expires, { burst = burst })
	end
end

handlers.Heal = function(sim, caster, _ability, effect, targets, cast)
	local amount = amountOf(caster, effect.amount, cast)
	for _, t in targets do
		local _, overheal = Damage.Heal(sim, caster, t, amount)
		if effect.overhealShield and overheal > 0 then
			Damage.GrantShield(sim, caster, t, overheal, sim.tick + effect.overhealShield, { raw = true })
		end
	end
end

handlers.Status = function(sim, caster, ability, effect, targets, cast)
	local kind: Types.StatusKind = assert(effect.status, "Status effect needs a status")
	local duration = durationOf(caster, effect)
	if effect.stepDamage then
		local recent = Targeting.RecentDamage(sim, caster, caster.target)
		duration += (recent // effect.stepDamage) * (effect.stepDuration or 0)
		if effect.maxDuration then
			duration = math.min(duration, effect.maxDuration)
		end
	end
	if effect.durationPercent then
		duration = Fixed.PercentOf(duration, effect.durationPercent)
	end
	local expires = if effect.attacks and duration == 0 then Config.HARD_LIMIT_TICK + 1 else sim.tick + duration
	local amount = if effect.amount then amountOf(caster, effect.amount, cast) else 0
	for _, t in targets do
		if t.hp > 0 then
			Statuses.Apply(t, kind, amount, expires, caster.id, `{caster.id}:{ability.name}:{kind}`, effect.attacks)
			table.insert(sim.events, CombatLog.Status(sim.tick, caster.id, t.id, kind, expires - sim.tick, amount))
		end
	end
end

-- Starts (or restarts) a DoT on one unit.
function Ability.StartDot(
	sim: Types.Sim,
	source: Types.Unit,
	target: Types.Unit,
	dotKey: string,
	damageType: Types.DamageType,
	total: number,
	duration: number,
	visual: string,
	jumps: boolean
)
	local payouts = math.max(1, duration // Config.DOT_INTERVAL)
	local per = total // payouts
	for i = #target.dots, 1, -1 do
		if target.dots[i].key == dotKey then
			table.remove(target.dots, i)
		end
	end
	table.insert(target.dots, {
		key = dotKey,
		source = source.id,
		damageType = damageType,
		per = per,
		remainder = total - per * payouts,
		ticksLeft = payouts,
		nextTick = sim.tick + Config.DOT_INTERVAL,
		visual = visual,
		total = total,
		duration = duration,
		jumps = jumps,
	})
	table.insert(
		sim.events,
		CombatLog.Dot(sim.tick, source.id, target.id, visual, damageType, total, payouts * Config.DOT_INTERVAL)
	)
end

handlers.DoT = function(sim, caster, ability, effect, targets, cast)
	local damageType: Types.DamageType = effect.damageType or "Magic"
	local total = scaled(caster, damageType, amountOf(caster, effect.amount, cast))
	for _, t in targets do
		if t.hp > 0 then
			Ability.StartDot(
				sim,
				caster,
				t,
				`{caster.id}:{ability.name}`,
				damageType,
				total,
				durationOf(caster, effect),
				effect.visual or "Burn",
				effect.jumps == true
			)
		end
	end
end

-- To the hex behind the target (seen from the caster).
handlers.Dash = function(sim, caster, _ability, _effect, targets, _cast)
	local t = targets[1]
	if t and caster.hp > 0 then
		Ability.JumpBehind(sim, caster, t)
	end
end

-- Next to the target (the free neighbour nearest the caster; ties: neighbour order), which becomes the current target.
handlers.Blink = function(sim, caster, _ability, _effect, targets, _cast)
	local t = targets[1]
	if t == nil or caster.hp <= 0 then
		return
	end
	caster.target = t.id
	if Hex.Distance(caster.x, caster.y, t.x, t.y) == 1 then
		return
	end
	local best: Hex.Pos? = nil
	local bestDist = math.huge
	for _, n in Hex.Neighbors(t.x, t.y) do
		if sim.grid[key(n.x, n.y)] == nil then
			local d = Hex.Distance(caster.x, caster.y, n.x, n.y)
			if d < bestDist then
				best = n
				bestDist = d
			end
		end
	end
	if best then
		jump(sim, caster, best.x, best.y)
	end
end

local STEAL_FIELDS: { [string]: "ad" | "armor" | "mr" } = { AttackDamage = "ad", Armor = "armor", MagicResist = "mr" }

-- Moves a percent of each listed base stat from the target to the caster for the rest of the fight.
handlers.Steal = function(sim, caster, _ability, effect, targets, cast)
	local percent = amountOf(caster, effect.amount, cast)
	local to: any = caster
	local stats: { string } = effect.stats or {}
	for _, t in targets do
		if t.hp > 0 then
			local from: any = t
			for _, stat in stats do
				local field = STEAL_FIELDS[stat]
				local taken = Fixed.PercentOf(from[field], percent)
				if taken > 0 then
					from[field] -= taken
					to[field] += taken
					table.insert(sim.events, CombatLog.Steal(sim.tick, caster.id, t.id, stat, taken))
				end
			end
		end
	end
end

Ability.EFFECT_TYPES = {
	Damage = true,
	Shield = true,
	Heal = true,
	Status = true,
	DoT = true,
	Dash = true,
	Blink = true,
	Steal = true,
}

Ability.STEAL_STATS = STEAL_FIELDS

-- Can the caster cast right now? Needs a living target for the first effect; kinds built on the current target
-- (Targeting.ANCHORED) need it within attack range.
function Ability.CanCast(sim: Types.Sim, caster: Types.Unit, ability: Types.Ability): boolean
	local first = ability.effects[1]
	local targets = Targeting.Select(sim, caster, first.target)
	if #targets == 0 then
		return false
	end
	if Targeting.ANCHORED[first.target.kind] then
		local t = if caster.target then sim.units[caster.target] else nil
		return t ~= nil and Hex.Distance(caster.x, caster.y, t.x, t.y) <= caster.range
	end
	return true
end

local function livingEnemies(sim: Types.Sim, caster: Types.Unit): { Types.Unit }
	local out: { Types.Unit } = {}
	for _, u in ipairs(sim.units) do
		if u.side ~= caster.side and u.hp > 0 then
			table.insert(out, u)
		end
	end
	return out
end

-- Runs the ability: logs a SpellCast, then every effect in order (an `onKill` effect only after an earlier effect of
-- this cast killed an enemy). With recastOnKill a cast that kills casts again at once (windup 0), up to that many times.
-- `windup` is presentation only: the ticks of wind-up a viewer animates before the spell lands.
function Ability.Cast(sim: Types.Sim, caster: Types.Unit, ability: Types.Ability, windup: number, strength: number?)
	local recasts = 0
	local thisWindup = windup
	while true do
		local firstTargets = Targeting.Select(sim, caster, ability.effects[1].target)
		local ids: { number } = {}
		for _, t in firstTargets do
			table.insert(ids, t.id)
		end
		table.insert(
			sim.events,
			CombatLog.SpellCast(sim.tick, caster.id, ability.name, ids, ability.castTicks, thisWindup)
		)
		local cast: Cast = { strength = strength or 100, killed = false }
		local before = livingEnemies(sim, caster)
		for _, effect in ability.effects do
			if not effect.onKill or cast.killed then
				local targets = Targeting.Select(sim, caster, effect.target)
				handlers[effect.type](sim, caster, ability, effect, targets, cast)
				for _, e in before do
					if e.hp <= 0 then
						cast.killed = true
					end
				end
			end
		end
		if not cast.killed or recasts >= (ability.recastOnKill or 0) or not Ability.CanCast(sim, caster, ability) then
			return
		end
		recasts += 1
		thisWindup = 0
	end
end

-- Waves whose tick has come, in the order they were scheduled.
function Ability.ResolvePending(sim: Types.Sim)
	if #sim.pending == 0 then
		return
	end
	local due: { Types.Pending } = {}
	local later: { Types.Pending } = {}
	for _, p in sim.pending do
		table.insert(if p.at <= sim.tick then due else later, p)
	end
	sim.pending = later
	for _, p in due do
		wave(sim, p)
	end
end

return Ability
