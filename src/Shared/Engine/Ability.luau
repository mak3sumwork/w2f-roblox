--!strict
-- Ability effects. Each effect type is a general primitive driven by data, never by a champion's name.
-- A cast runs its effects in order; each effect picks its targets when it runs. `strength` (percent, 100 = normal)
-- scales every amount of a cast (a Rally recast at 50%), never durations.

local CombatLog = require("./CombatLog")
local Config = require("./CombatConfig")
local Control = require("./Control")
local Damage = require("./Damage")
local Fixed = require("./Fixed")
local Hex = require("./Hex")
local Mods = require("./Mods")
local Statuses = require("./Statuses")
local Targeting = require("./Targeting")
local Types = require("./Types")
local Unit = require("./Unit")

local Ability = {}

-- One cast in progress: what it may scale by, whether it has killed an enemy yet, who the last effect picked, and
-- (inside a Delayed effect) the zone it landed on.
type Cast = { strength: number, killed: boolean, previous: { Types.Unit }, zone: Types.Zone?, copy: boolean }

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
		amount = Fixed.PercentOf(amount, Unit.AbilityPower(caster))
	elseif damageType == "Physical" and caster.baseAd > 0 then
		amount = Fixed.MulDiv(amount, Unit.AttackDamage(caster), caster.baseAd)
	end
	return Fixed.PercentOf(amount, 100 + Mods.Get(caster.mods, "abilityDamage") + caster.spellBonus)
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

-- The free neighbour of `t` nearest `u` (ties: neighbour order), or nil; `u`'s own hex counts as free.
local function besideTarget(sim: Types.Sim, u: Types.Unit, t: Types.Unit): Hex.Pos?
	local best: Hex.Pos? = nil
	local bestDist = math.huge
	for _, n in Hex.Neighbors(t.x, t.y) do
		local at = sim.grid[key(n.x, n.y)]
		if at == nil or at == u.id then
			local d = Hex.Distance(u.x, u.y, n.x, n.y)
			if d < bestDist then
				best = n
				bestDist = d
			end
		end
	end
	return best
end

-- The caster's partner (the ally of champion `allyStrike`, lowest id, in the fight) blinks next to the target and
-- strikes it for allyStrikePercent of its AD (physical).
local function allyStrike(sim: Types.Sim, caster: Types.Unit, effect: Types.Effect, t: Types.Unit)
	if t.hp <= 0 then
		return
	end
	for _, ally in ipairs(sim.units) do
		if
			ally ~= caster
			and ally.side == caster.side
			and ally.champion == effect.allyStrike
			and Unit.InFight(ally)
		then
			if Hex.Distance(ally.x, ally.y, t.x, t.y) > 1 then
				local spot = besideTarget(sim, ally, t)
				if spot then
					jump(sim, ally, spot.x, spot.y)
				end
			end
			local amount = Fixed.PercentOf(Unit.AttackDamage(ally), effect.allyStrikePercent or 100)
			Damage.Deal(sim, ally, t, amount, "Physical", "AllyStrike")
			return
		end
	end
end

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
	local canCrit = effect.canCrit == true or Mods.Has(caster.mods, "abilityCrit")
	for i, t in targets do
		local this = Fixed.PercentOf(amount, 100 + (bonus[t.id] or 0))
		local crit = canCrit and t.hp > 0 and sim.rng:Chance(caster.critChance) and Unit.Critable(t)
		local dealt = if crit then Unit.CritAmount(caster, this) else this
		Damage.Deal(sim, caster, t, dealt, damageType, "Spell", crit, effect.armorPen)
		if effect.allyStrike then
			allyStrike(sim, caster, effect, t)
		end
		if effect.growth then
			amount = Fixed.PercentOf(amount, 100 + effect.growth)
		end
		if effect.falloff and i == 1 then
			amount = Fixed.PercentOf(amount, effect.falloff)
		end
	end
end

-- One wave of a waves effect: lands on whoever the target spec picks now; enemies the previous wave also hit take
-- waveBonus percent more per wave in a row. Schedules the next wave.
-- Is the caster still inside cast number `castNumber` (alive, on the board, not interrupted, no newer cast)?
function Ability.Channelling(sim: Types.Sim, caster: Types.Unit, castNumber: number): boolean
	return Unit.InFight(caster) and caster.casts == castNumber and sim.tick <= caster.castUntil
end

local function wave(sim: Types.Sim, p: Types.Pending)
	local caster, effect = p.caster, p.effect
	if p.channel and not Ability.Channelling(sim, caster, p.cast) then
		return
	end
	local targets = Targeting.Select(sim, caster, effect.target)
	if #targets > 0 then
		if Targeting.AREAS[effect.target.kind] then
			local centre = if effect.target.kind == "DensestEnemyArea"
				then Targeting.DensestCentre(sim, caster, effect.target.radius or 1)
				else nil
			local at = centre or targets[1]
			table.insert(
				sim.events,
				CombatLog.Area(sim.tick, caster.id, at.x, at.y, effect.target.radius or 0, p.ability.name)
			)
		end
		hit(
			sim,
			caster,
			effect,
			targets,
			{ strength = p.strength, killed = false, previous = {}, copy = false },
			p.bonus
		)
	end
	if p.wave < (effect.waves or 1) then
		local nextBonus: { [number]: number } = {}
		for _, t in targets do
			nextBonus[t.id] = (p.bonus[t.id] or 0) + (effect.waveBonus or 0)
		end
		local following: Types.Pending = {
			at = sim.tick + (effect.waveInterval or 1),
			caster = caster,
			ability = p.ability,
			effect = effect,
			strength = p.strength,
			wave = p.wave + 1,
			bonus = nextBonus,
			cast = p.cast,
			channel = p.channel,
		}
		table.insert(sim.pending, following)
	end
end

handlers.Damage = function(sim, caster, ability, effect, targets, cast)
	if (effect.waves or 1) > 1 then
		local channel: boolean = ability.channel == true and not cast.copy
		wave(sim, {
			at = sim.tick,
			caster = caster,
			ability = ability,
			effect = effect,
			strength = cast.strength,
			wave = 1,
			bonus = {},
			cast = caster.casts,
			channel = channel,
		})
	else
		hit(sim, caster, effect, targets, cast, {})
	end
end

handlers.Shield = function(sim, caster, _ability, effect, targets, cast)
	local amount = amountOf(caster, effect.amount, cast)
	if effect.healthPercent then
		amount += Fixed.PercentOf(caster.maxHp, amountOf(caster, effect.healthPercent, cast))
	end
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
	for _, t in targets do
		local amount = if effect.healthPercent
			then Fixed.PercentOf(t.maxHp, amountOf(caster, effect.healthPercent, cast))
			else amountOf(caster, effect.amount, cast)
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
		local statusKey = `{caster.id}:{ability.name}:{kind}`
		if t.hp <= 0 then
			continue
		elseif Statuses.CROWD_CONTROL[kind] then
			Control.Apply(sim, caster, t, kind, expires - sim.tick, statusKey, effect.knockUp)
		else
			if kind == "HealthPercent" then
				Ability.GrowMaxHealth(sim, t, amount, expires, caster.id, statusKey)
			else
				Statuses.Apply(t, kind, amount, expires, caster.id, statusKey, effect.attacks)
			end
			table.insert(sim.events, CombatLog.Status(sim.tick, caster.id, t.id, kind, expires - sim.tick, amount))
		end
	end
end

-- +percent max Health (and Health) until `expires`; re-applying the same key replaces the old bonus. The expire phase
-- takes it back (CombatSimulator).
function Ability.GrowMaxHealth(
	sim: Types.Sim,
	u: Types.Unit,
	percent: number,
	expires: number,
	source: number,
	statusKey: string
)
	for _, st in u.statuses do
		if st.kind == "HealthPercent" and st.key == statusKey then
			Ability.ShrinkMaxHealth(sim, u, st)
		end
	end
	local added = Fixed.PercentOf(u.maxHp, percent)
	local st = Statuses.Apply(u, "HealthPercent", percent, expires, source, statusKey)
	st.value = added
	u.maxHp += added
	u.hp += added
	table.insert(sim.events, CombatLog.MaxHp(sim.tick, u.id, u.maxHp, u.hp))
end

-- Takes a HealthPercent bonus back (its Health too, never below 1).
function Ability.ShrinkMaxHealth(sim: Types.Sim, u: Types.Unit, st: Types.Status)
	local added = st.value or 0
	st.value = 0
	if added <= 0 then
		return
	end
	u.maxHp -= added
	u.hp = math.max(1, math.min(u.hp, u.maxHp))
	table.insert(sim.events, CombatLog.MaxHp(sim.tick, u.id, u.maxHp, u.hp))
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
	jumps: boolean,
	healPercent: number?,
	convertPercent: number?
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
		healPercent = healPercent or 0,
		convertPercent = convertPercent or 0,
	})
	table.insert(
		sim.events,
		CombatLog.Dot(sim.tick, source.id, target.id, visual, damageType, total, payouts * Config.DOT_INTERVAL)
	)
end

handlers.DoT = function(sim, caster, ability, effect, targets, cast)
	local damageType: Types.DamageType = effect.damageType or "Magic"
	local total = if effect.amount then scaled(caster, damageType, amountOf(caster, effect.amount, cast)) else 0
	local seconds = durationOf(caster, effect) // Config.DOT_INTERVAL
	for _, t in targets do
		if effect.healthPercent then
			total = Fixed.PercentOf(t.maxHp, amountOf(caster, effect.healthPercent, cast) * seconds)
		end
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
				effect.jumps == true,
				effect.healPercent,
				if effect.convertPercent then Unit.Value(effect.convertPercent, caster.star) else nil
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
	local best = besideTarget(sim, caster, t)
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

-- Each target slides `range` hexes straight away from the caster, as far as the arena and free hexes allow.
handlers.Knockback = function(sim, caster, _ability, effect, targets, _cast)
	local push = effect.range or 1
	for _, t in targets do
		if t.hp > 0 and Unit.InFight(t) then
			local d = Hex.Distance(caster.x, caster.y, t.x, t.y)
			local to: Hex.Pos? = nil
			for _, p in Hex.Ray(caster.x, caster.y, t.x, t.y, d + push) do
				local step = Hex.Distance(caster.x, caster.y, p.x, p.y)
				if step > d then
					if not Hex.InBounds(p.x, p.y) or sim.grid[key(p.x, p.y)] ~= nil then
						break
					end
					to = p
				end
			end
			if to and Control.Displace(sim, caster, t) then
				local dest = to :: Hex.Pos
				sim.grid[key(t.x, t.y)] = nil
				table.insert(sim.events, CombatLog.Dash(sim.tick, t.id, t.x, t.y, dest.x, dest.y, Config.DASH_TICKS))
				t.x, t.y = dest.x, dest.y
				sim.grid[key(t.x, t.y)] = t.id
			end
		end
	end
end

-- The caster and its (first) target trade hexes.
handlers.Swap = function(sim, caster, _ability, _effect, targets, _cast)
	local t = targets[1]
	if t == nil or caster.hp <= 0 or not Control.Displace(sim, caster, t) then
		return
	end
	table.insert(sim.events, CombatLog.Swap(sim.tick, caster.id, caster.x, caster.y, t.id, t.x, t.y))
	caster.x, caster.y, t.x, t.y = t.x, t.y, caster.x, caster.y
	sim.grid[key(caster.x, caster.y)] = caster.id
	sim.grid[key(t.x, t.y)] = t.id
end

-- Mana leaves each target; all of it goes to the caster's living ally (not the caster) closest to casting: the highest
-- share of max mana that is not full yet (ties: lowest id).
handlers.ManaSteal = function(sim, caster, _ability, effect, targets, cast)
	local amount = amountOf(caster, effect.amount, cast)
	local stolen = 0
	for _, t in targets do
		local taken = math.min(t.mana, amount)
		if taken > 0 and t.hp > 0 then
			t.mana -= taken
			stolen += taken
			table.insert(sim.events, CombatLog.Mana(sim.tick, t.id, t.mana))
			table.insert(sim.events, CombatLog.Steal(sim.tick, caster.id, t.id, "Mana", taken))
		end
	end
	local best: Types.Unit? = nil
	local bestShare = -1
	for _, u in ipairs(sim.units) do
		if u ~= caster and u.side == caster.side and u.hp > 0 and u.manaMax > 0 and u.mana < u.manaMax then
			local share = u.mana * 1000 // u.manaMax
			if share > bestShare then
				best = u
				bestShare = share
			end
		end
	end
	if best and stolen > 0 then
		Damage.GainMana(sim, best, stolen)
	end
end

-- Caster and target duel: each holds a Duel status whose source is the other. The target's carries the reward.
handlers.Duel = function(sim, caster, ability, effect, targets, cast)
	local t = targets[1]
	if t == nil or t.hp <= 0 or caster.hp <= 0 then
		return
	end
	local duration = durationOf(caster, effect)
	local expires = sim.tick + duration
	local bonus = effect.amount and Unit.Value(effect.amount, caster.star) or 0
	local statusKey = `{caster.id}:{ability.name}:Duel`
	local mine = Statuses.Apply(caster, "Duel", bonus, expires, t.id, statusKey)
	mine.penalty = effect.penalty
	local theirs = Statuses.Apply(t, "Duel", bonus, expires, caster.id, statusKey)
	theirs.penalty = effect.penalty
	theirs.reward = {
		unit = caster.id,
		healPercent = effect.winHealPercent or 0,
		attackDamage = amountOf(caster, effect.winAttackDamage, cast),
	}
	table.insert(sim.events, CombatLog.Status(sim.tick, t.id, caster.id, "Duel", duration, bonus))
	table.insert(sim.events, CombatLog.Status(sim.tick, caster.id, t.id, "Duel", duration, bonus))
end

-- A trap on each target's hex: armed after `delay`, it catches the first enemy standing on it (CombatSimulator).
handlers.Trap = function(sim, caster, _ability, effect, targets, cast)
	local damageType: Types.DamageType = effect.damageType or "Physical"
	local damage = scaled(caster, damageType, amountOf(caster, effect.amount, cast))
	local armAt = sim.tick + (effect.delay or 0)
	local expires = armAt + (effect.linger or 0)
	for _, t in targets do
		table.insert(sim.traps, {
			x = t.x,
			y = t.y,
			side = caster.side,
			source = caster.id,
			armAt = armAt,
			expires = expires,
			damage = damage,
			damageType = damageType,
			root = durationOf(caster, effect),
		})
		table.insert(sim.events, CombatLog.Trap(sim.tick, caster.id, t.x, t.y, armAt, expires))
	end
end

-- A target left below `amount` percent of its max Health dies. With growHealth each kill is a permanent gain (Grow event).
handlers.Execute = function(sim, caster, _ability, effect, targets, _cast)
	local below = Unit.Value(effect.amount or 0, caster.star)
	for _, t in targets do
		if t.hp > 0 and t.hp * 100 < below * t.maxHp and Damage.Execute(sim, caster, t) then
			if effect.growHealth and caster.side ~= t.side then
				table.insert(sim.events, CombatLog.Grow(sim.tick, caster.id, "Health", effect.growHealth))
			end
		end
	end
end

-- Puts a new unit into the fight (next id, on a free hex) and logs it.
function Ability.Spawn(sim: Types.Sim, u: Types.Unit, source: Types.Unit)
	u.summon = true
	table.insert(sim.units, u)
	sim.grid[key(u.x, u.y)] = u.id
	table.insert(
		sim.events,
		CombatLog.Spawn(sim.tick, {
			id = u.id,
			side = u.side,
			champion = u.champion,
			name = u.name,
			star = u.star,
			x = u.x,
			y = u.y,
			hp = u.hp,
			maxHp = u.maxHp,
			mana = u.mana,
			manaMax = u.manaMax,
			range = u.range,
		}, source.id)
	)
end

-- The free hex nearest (x, y) (Hex.NearestFree), or nil.
local function freeNear(sim: Types.Sim, x: number, y: number): Hex.Pos?
	return Hex.NearestFree(x, y, function(hx: number, hy: number): boolean
		return sim.grid[key(hx, hy)] ~= nil
	end)
end

-- Raises counts[cast number] units of `summon` (the last count repeats) on the free hexes nearest the caster.
handlers.Summon = function(sim, caster, _ability, effect, _targets, _cast)
	local def = effect.summon :: Types.SummonDef
	local counts: { number } = effect.counts or { 1 }
	local count = counts[math.min(caster.casts, #counts)]
	for _ = 1, count do
		local spot = freeNear(sim, caster.x, caster.y)
		if spot == nil then
			return
		end
		local champion: Types.ChampionDef = {
			id = 0,
			name = def.name,
			cost = 0,
			traits = {},
			hp = def.hp,
			ad = def.ad,
			armor = def.armor,
			mr = def.mr,
			attackSpeed = def.attackSpeed,
			range = def.range,
			mana = { start = 0, max = 0 },
		}
		local u = Unit.new(#sim.units + 1, caster.side, champion, caster.star, spot.x, spot.y)
		u.attackReady = sim.tick + 1
		Ability.Spawn(sim, u, caster)
	end
end

-- Each target leaves the fight for `duration`; it comes back with the caster's damage and execute (CombatSimulator).
handlers.Banish = function(sim, caster, _ability, effect, targets, cast)
	local damageType: Types.DamageType = effect.damageType or "Magic"
	local damage = scaled(caster, damageType, amountOf(caster, effect.amount, cast))
	local below = if effect.executeBelow then Unit.Value(effect.executeBelow, caster.star) else 0
	for _, t in targets do
		if Unit.InFight(t) and not Control.Shrugs(sim, caster, t, nil) then
			Ability.TakeOut(sim, t, sim.tick + durationOf(caster, effect), "Banish")
			t.back = { source = caster.id, damage = damage, damageType = damageType, executeBelow = below }
		end
	end
end

-- Off the board until `untilTick` (math.huge = until something brings it back): no acting, no being hit.
function Ability.TakeOut(sim: Types.Sim, u: Types.Unit, untilTick: number, reason: string)
	sim.grid[key(u.x, u.y)] = nil
	u.outUntil = untilTick
	u.target = nil
	table.insert(sim.events, CombatLog.Out(sim.tick, u.id, reason))
end

-- Back onto its hex (or the nearest free one). Returns false if the board is full.
function Ability.BringBack(sim: Types.Sim, u: Types.Unit, x: number, y: number): boolean
	local spot = freeNear(sim, x, y)
	if spot == nil then
		return false
	end
	u.outUntil = nil
	u.x, u.y = spot.x, spot.y
	sim.grid[key(spot.x, spot.y)] = u.id
	table.insert(sim.events, CombatLog.Return(sim.tick, u.id, spot.x, spot.y))
	return true
end

-- The nearest ally with one of `traits` (else the caster) is hurled onto the densest enemy area: it lands on the free hex
-- nearest its centre, and enemies within the radius of the centre take damage and are knocked up.
handlers.Throw = function(sim, caster, ability, effect, targets, cast)
	if #targets == 0 or not Unit.InFight(caster) then
		return
	end
	local radius = effect.target.radius or 1
	local centre = Targeting.DensestCentre(sim, caster, radius) or targets[1]
	local wanted: { string } = effect.traits or {}
	local thrown = caster
	local bestDist = math.huge
	for _, u in ipairs(sim.units) do
		if u ~= caster and u.side == caster.side and Unit.InFight(u) then
			local fits = false
			for _, trait in u.traits do
				fits = fits or table.find(wanted, trait) ~= nil
			end
			local d = Hex.Distance(caster.x, caster.y, u.x, u.y)
			if fits and d < bestDist then
				thrown = u
				bestDist = d
			end
		end
	end
	local spot = Hex.NearestFree(centre.x, centre.y, isBlocked(sim, thrown))
	if spot == nil then
		return
	end
	if thrown ~= caster then
		table.insert(sim.events, CombatLog.Passive(sim.tick, thrown.id, "Thrown"))
	end
	jump(sim, thrown, spot.x, spot.y)
	table.insert(sim.events, CombatLog.Area(sim.tick, caster.id, centre.x, centre.y, radius, ability.name))
	local damageType: Types.DamageType = effect.damageType or "Magic"
	local damage = scaled(caster, damageType, amountOf(caster, effect.amount, cast))
	local duration = durationOf(caster, effect)
	for _, e in ipairs(sim.units) do
		if
			e.side ~= caster.side
			and Targeting.CanBeTargeted(e)
			and Hex.Distance(centre.x, centre.y, e.x, e.y) <= radius
		then
			Damage.Deal(sim, caster, e, damage, damageType, "Spell")
			Control.Apply(sim, caster, e, "Stun", duration, `{caster.id}:{ability.name}:Stun`, true)
		end
	end
end

-- The caster listens for the next enemy cast (Ability.Cast hears it); `fallback` runs if none comes in time.
handlers.Echo = function(sim, caster, ability, effect, _targets, _cast)
	local duration = durationOf(caster, effect)
	table.insert(sim.echoes, {
		unit = caster,
		expires = sim.tick + duration,
		strength = effect.strength or 100,
		range = effect.range or 1,
		fallback = effect.fallback or {},
		ability = ability,
	})
	table.insert(sim.events, CombatLog.Passive(sim.tick, caster.id, "Listening"))
end

-- A zone on the target area's centre; its effects land `delay` later (Ability.ResolvePending).
handlers.Delayed = function(sim, caster, ability, effect, targets, cast)
	if #targets == 0 then
		return
	end
	local radius = effect.target.radius or 0
	local centre = if effect.target.kind == "DensestEnemyArea"
		then Targeting.DensestCentre(sim, caster, radius) or targets[1]
		else targets[1]
	local zone: Types.Zone = { x = centre.x, y = centre.y, radius = radius }
	local at = sim.tick + (effect.delay or 0)
	table.insert(sim.events, CombatLog.Zone(sim.tick, caster.id, zone.x, zone.y, radius, at))
	table.insert(sim.pending, {
		at = at,
		caster = caster,
		ability = ability,
		effect = effect,
		strength = cast.strength,
		wave = 1,
		bonus = {},
		cast = caster.casts,
		channel = ability.channel == true and not cast.copy,
		zone = zone,
	})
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
	Swap = true,
	ManaSteal = true,
	Duel = true,
	Trap = true,
	Execute = true,
	Summon = true,
	Banish = true,
	Throw = true,
	Echo = true,
	Delayed = true,
	Knockback = true,
}

Ability.STEAL_STATS = STEAL_FIELDS

-- An effect's targets: Previous = the living units the effect before it picked, anything else from Targeting.
function Ability.Targets(
	sim: Types.Sim,
	caster: Types.Unit,
	spec: Types.TargetSpec,
	previous: { Types.Unit },
	zone: Types.Zone?
): { Types.Unit }
	if spec.kind == "ZoneEnemies" or spec.kind == "ZoneAllies" then
		local out: { Types.Unit } = {}
		if zone == nil then
			return out
		end
		local enemies = spec.kind == "ZoneEnemies"
		for _, u in ipairs(sim.units) do
			local fits = if enemies
				then u.side ~= caster.side and Targeting.CanBeTargeted(u)
				else u.side == caster.side and Unit.InFight(u)
			if fits and Hex.Distance(zone.x, zone.y, u.x, u.y) <= zone.radius then
				table.insert(out, u)
			end
		end
		return out
	elseif spec.kind ~= "Previous" then
		return Targeting.Select(sim, caster, spec)
	end
	local out: { Types.Unit } = {}
	for _, u in previous do
		if u.hp > 0 then
			table.insert(out, u)
		end
	end
	return out
end

-- The name and effects of cast number `castNumber`: a cycling ability runs its phases in order (then loops).
function Ability.Phase(ability: Types.Ability, castNumber: number): (string, { Types.Effect })
	local cycle = ability.cycle
	if cycle and #cycle > 0 then
		local phase = cycle[(castNumber - 1) % #cycle + 1]
		return `{ability.name}: {phase.name}`, phase.effects
	end
	return ability.name, ability.effects
end

-- Can the caster cast its next cast right now? Needs a living target for the first effect; kinds built on the current
-- target (Targeting.ANCHORED) need it within attack range.
local function canRun(sim: Types.Sim, caster: Types.Unit, effects: { Types.Effect }): boolean
	local first = effects[1]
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

function Ability.CanCast(sim: Types.Sim, caster: Types.Unit, ability: Types.Ability): boolean
	local _, effects = Ability.Phase(ability, caster.casts + 1)
	return canRun(sim, caster, effects)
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

-- Runs effects in order (an `onKill` effect only after an earlier one killed an enemy). Returns whether one killed.
local function runEffects(
	sim: Types.Sim,
	caster: Types.Unit,
	ability: Types.Ability,
	effects: { Types.Effect },
	cast: Cast
): boolean
	local before = livingEnemies(sim, caster)
	for _, effect in effects do
		if not effect.onKill or cast.killed then
			local targets = Ability.Targets(sim, caster, effect.target, cast.previous, cast.zone)
			cast.previous = targets
			handlers[effect.type](sim, caster, ability, effect, targets, cast)
			for _, e in before do
				if e.hp <= 0 then
					cast.killed = true
				end
			end
		end
	end
	return cast.killed
end

export type Copy = { name: string, effects: { Types.Effect } }

-- Listening enemies (Echo) within range of the caster hear the cast and cast it again, for their own side, at their
-- strength (each echo once, in the order they started). A copy is never heard again.
local function echo(sim: Types.Sim, caster: Types.Unit, ability: Types.Ability, heard: Copy)
	if #sim.echoes == 0 then
		return
	end
	local kept: { Types.Echo } = {}
	local fired: { Types.Echo } = {}
	for _, e in sim.echoes do
		local u = e.unit
		if
			u.side ~= caster.side
			and Unit.InFight(u)
			and sim.tick < e.expires
			and Hex.Distance(u.x, u.y, caster.x, caster.y) <= e.range
		then
			table.insert(fired, e)
		else
			table.insert(kept, e)
		end
	end
	sim.echoes = kept
	for _, e in fired do
		table.insert(sim.events, CombatLog.Passive(sim.tick, e.unit.id, "Echo"))
		if canRun(sim, e.unit, heard.effects) then
			Ability.Cast(sim, e.unit, ability, 0, e.strength, heard)
		end
	end
end

-- Partners that answer this champion's casts (Mods allyCastFrom, Omnilium (2): Les's Wall Mode shields Lum).
local function partnerCast(sim: Types.Sim, caster: Types.Unit)
	for _, a in ipairs(sim.units) do
		if
			a ~= caster
			and a.side == caster.side
			and Unit.InFight(a)
			and Mods.Get(a.mods, "allyCastFrom") == caster.champion
		then
			local percent = Mods.Get(a.mods, "allyCastShieldPercent")
			if percent > 0 then
				local expires = sim.tick + Mods.Get(a.mods, "allyCastShieldTicks")
				Damage.GrantShield(sim, a, a, Fixed.PercentOf(a.maxHp, percent), expires)
			end
			Damage.GainMana(sim, a, Mods.Get(a.mods, "allyCastMana"))
		end
	end
end

-- Runs the ability: logs a SpellCast, then every effect of this cast's phase in order. With recastOnKill a cast that
-- kills casts again at once (windup 0), up to that many times. `windup` is presentation only: the ticks of wind-up a
-- viewer animates before the spell lands. `copy` (an Echo) casts those effects instead and is never heard again.
function Ability.Cast(
	sim: Types.Sim,
	caster: Types.Unit,
	ability: Types.Ability,
	windup: number,
	strength: number?,
	copy: Copy?
)
	local recasts = 0
	local thisWindup = windup
	while true do
		caster.casts += 1
		local name, effects = Ability.Phase(ability, caster.casts)
		if copy then
			name, effects = copy.name, copy.effects
		end
		local firstTargets = Targeting.Select(sim, caster, effects[1].target)
		local ids: { number } = {}
		for _, t in firstTargets do
			table.insert(ids, t.id)
		end
		table.insert(sim.events, CombatLog.SpellCast(sim.tick, caster.id, name, ids, ability.castTicks, thisWindup))
		local cast: Cast = { strength = strength or 100, killed = false, previous = {}, copy = copy ~= nil }
		partnerCast(sim, caster)
		local killed = runEffects(sim, caster, ability, effects, cast)
		if copy == nil then
			echo(sim, caster, ability, { name = name, effects = effects })
		end
		if not killed or recasts >= (ability.recastOnKill or 0) or not canRun(sim, caster, effects) then
			return
		end
		recasts += 1
		thisWindup = 0
	end
end

-- A Delayed effect lands: its effects on its zone (dropped if it belonged to a channel that broke).
local function land(sim: Types.Sim, p: Types.Pending)
	if p.channel and not Ability.Channelling(sim, p.caster, p.cast) then
		return
	end
	local zone = p.zone :: Types.Zone
	table.insert(sim.events, CombatLog.Area(sim.tick, p.caster.id, zone.x, zone.y, zone.radius, p.ability.name))
	local cast: Cast = { strength = p.strength, killed = false, previous = {}, zone = zone, copy = not p.channel }
	runEffects(sim, p.caster, p.ability, p.effect.effects or {}, cast)
end

-- Echoes that ran out without hearing a cast: their fallback runs (if the listener still fights).
local function echoesRunOut(sim: Types.Sim)
	if #sim.echoes == 0 then
		return
	end
	local kept: { Types.Echo } = {}
	local done: { Types.Echo } = {}
	for _, e in sim.echoes do
		table.insert(if sim.tick >= e.expires then done else kept, e)
	end
	sim.echoes = kept
	for _, e in done do
		if Unit.InFight(e.unit) and #e.fallback > 0 then
			table.insert(sim.events, CombatLog.Passive(sim.tick, e.unit.id, "Echo faded"))
			runEffects(
				sim,
				e.unit,
				e.ability,
				e.fallback,
				{ strength = 100, killed = false, previous = {}, copy = false }
			)
		end
	end
end

-- Repeated casts whose tick has come (Mods echoCastTicks): the same effects again at their strength, if the caster
-- still fights and the first effect has a target.
local function resolveRecasts(sim: Types.Sim)
	if #sim.recasts == 0 then
		return
	end
	local due: { Types.Recast } = {}
	local later: { Types.Recast } = {}
	for _, r in sim.recasts do
		table.insert(if r.at <= sim.tick then due else later, r)
	end
	sim.recasts = later
	for _, r in due do
		if Unit.InFight(r.unit) and canRun(sim, r.unit, r.effects) then
			table.insert(sim.events, CombatLog.Passive(sim.tick, r.unit.id, "Echo cast"))
			Ability.Cast(sim, r.unit, r.ability, 0, r.strength, { name = r.name, effects = r.effects })
		end
	end
end

-- Waves and Delayed effects whose tick has come, in the order they were scheduled; then echoes that ran out, then
-- repeated casts.
function Ability.ResolvePending(sim: Types.Sim)
	if #sim.pending > 0 then
		local due: { Types.Pending } = {}
		local later: { Types.Pending } = {}
		for _, p in sim.pending do
			table.insert(if p.at <= sim.tick then due else later, p)
		end
		sim.pending = later
		for _, p in due do
			if p.zone then
				land(sim, p)
			else
				wave(sim, p)
			end
		end
	end
	echoesRunOut(sim)
	resolveRecasts(sim)
end

return Ability
