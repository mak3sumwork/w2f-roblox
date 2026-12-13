--!strict
-- The primitives that change Health, shields and mana. Every change emits a log event.

local CombatLog = require("./CombatLog")
local Config = require("./CombatConfig")
local Fixed = require("./Fixed")
local Hex = require("./Hex")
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
local REFLECTED_CAUSES = { Attack = true, TwinShot = true }

-- The holder's Link statuses (a copy: dealing link damage can end a link).
local function linksOf(u: Types.Unit): { Types.Status }
	local out: { Types.Status } = {}
	for _, st in u.statuses do
		if st.kind == "Link" then
			table.insert(out, st)
		end
	end
	return out
end

local function hasLink(u: Types.Unit, linkKey: string): boolean
	for _, st in u.statuses do
		if st.kind == "Link" and st.key == linkKey then
			return true
		end
	end
	return false
end

-- Remembers damage dealt for "in the last RECENT_TICKS" questions, dropping what is older.
local function recordDealt(sim: Types.Sim, source: Types.Unit, target: Types.Unit, amount: number)
	if amount <= 0 then
		return
	end
	local dealt = source.dealt
	while #dealt > 0 and sim.tick - dealt[1].tick >= Config.RECENT_TICKS do
		table.remove(dealt, 1)
	end
	table.insert(dealt, { tick = sim.tick, target = target.id, amount = amount })
end

-- A burst shield ended (broken or run out): its holder hits every living enemy within the radius for the burst plus
-- everything the shield absorbed.
local function burst(sim: Types.Sim, holder: Types.Unit, shield: Types.Shield)
	local b = shield.burst
	if b == nil or holder.hp <= 0 then
		return
	end
	table.insert(sim.events, CombatLog.Area(sim.tick, holder.id, holder.x, holder.y, b.radius, "Burst"))
	local amount = b.amount + shield.absorbed
	for _, e in ipairs(sim.units) do
		if e.side ~= holder.side and e.hp > 0 and Hex.Distance(holder.x, holder.y, e.x, e.y) <= b.radius then
			Damage.Deal(sim, holder, e, amount, b.damageType, "Burst")
		end
	end
end

-- A DeathWard caught a blow that would have killed its holder (now at 1 Health): the ward is spent, the holder is
-- untargetable for WARD_UNTARGETABLE_TICKS and heals the ward's percent of its max Health.
function Damage.Ward(sim: Types.Sim, holder: Types.Unit)
	local ward = Statuses.First(holder, "DeathWard")
	if ward == nil then
		return
	end
	Statuses.Remove(holder, "DeathWard")
	table.insert(sim.events, CombatLog.Passive(sim.tick, holder.id, "Saved"))
	local untilTick = sim.tick + Config.WARD_UNTARGETABLE_TICKS
	Statuses.Apply(holder, "Untargetable", 0, untilTick, ward.source, "deathWard")
	table.insert(
		sim.events,
		CombatLog.Status(sim.tick, ward.source, holder.id, "Untargetable", Config.WARD_UNTARGETABLE_TICKS, 0)
	)
	local healer = sim.units[ward.source] or holder
	Damage.Heal(sim, healer, holder, Fixed.PercentOf(holder.maxHp, ward.amount))
end

-- Kills the target at once (an `Execute` Damage event for the Health it had left). A DeathWard saves it instead.
-- Returns true if the target died.
function Damage.Execute(sim: Types.Sim, source: Types.Unit, target: Types.Unit): boolean
	if target.hp <= 0 then
		return false
	end
	local saved = Statuses.Has(target, "DeathWard")
	local rest = if saved then target.hp - 1 else target.hp
	target.hp -= rest
	target.lastHitBy = source.id
	if source.side ~= target.side then
		target.recentHits[source.id] = sim.tick
	end
	table.insert(sim.events, CombatLog.Damage(sim.tick, source.id, target.id, rest, 0, "True", "Execute", target.hp))
	if saved then
		Damage.Ward(sim, target)
		return false
	end
	return true
end

-- Mitigated damage reaches the target: shields first (oldest first), then Health. `raw` is the hit before mitigation
-- (it feeds mana). Returns the Health lost.
local function land(
	sim: Types.Sim,
	source: Types.Unit?,
	target: Types.Unit,
	remaining: number,
	raw: number,
	damageType: Types.DamageType,
	cause: string,
	crit: boolean?
): number
	local absorbed = 0
	local broken: { Types.Shield } = {}
	while remaining > 0 and #target.shields > 0 do
		local shield = target.shields[1]
		local take = math.min(shield.amount, remaining)
		shield.amount -= take
		shield.absorbed += take
		remaining -= take
		absorbed += take
		if shield.amount <= 0 then
			table.remove(target.shields, 1)
			table.insert(broken, shield)
		end
	end

	local lost = math.min(remaining, target.hp)
	local saved = lost >= target.hp and Statuses.Has(target, "DeathWard")
	if saved then
		lost = target.hp - 1
	end
	target.hp -= lost
	if source then
		target.lastHitBy = source.id
		if source.side ~= target.side then
			target.recentHits[source.id] = sim.tick
			recordDealt(sim, source, target, lost + absorbed)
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
		target.damageTaken += raw
	end
	local shieldMana = Mods.Get(target.mods, "manaOnShieldBreak")
	if #broken > 0 and shieldMana > 0 then
		Damage.GainMana(sim, target, #broken * shieldMana)
	end
	if saved then
		Damage.Ward(sim, target)
	end
	local selfHeal = Statuses.Max(target, "DamageHeal")
	if selfHeal > 0 and lost > 0 and target.hp > 0 then
		Damage.Heal(sim, target, target, Fixed.PercentOf(lost, selfHeal))
	end
	for _, shield in broken do
		burst(sim, target, shield)
	end
	return lost
end

-- Deals damage: the source's damage amp (Mods damagePerEnemyDeath) and sudden death grow the hit, then armor /
-- magic resist, then the target's damage reduction, then a Tether hands its share to the tether's source, then shields,
-- then Health. A source with Mods executeBelow kills a target its attack or ability left below that percent of max
-- Health. Returns the Health lost.
function Damage.Deal(
	sim: Types.Sim,
	source: Types.Unit?,
	target: Types.Unit,
	amount: number,
	damageType: Types.DamageType,
	cause: string,
	crit: boolean?,
	armorPen: number?
): number
	if target.hp <= 0 or amount <= 0 or target.outUntil ~= nil then
		return 0
	end
	if source and source.side ~= target.side then
		local amp = Mods.Get(source.mods, "damageAmp")
		if amp > 0 then
			amount = Fixed.PercentOf(amount, 100 + amp)
		end
		local perDeath = Mods.Get(source.mods, "damagePerEnemyDeath")
		if perDeath > 0 then
			amount = Fixed.PercentOf(amount, 100 + perDeath * sim.deaths[target.side])
		end
		local duel = Statuses.First(source, "Duel")
		if duel then
			amount = if duel.source == target.id
				then Fixed.PercentOf(amount, 100 + duel.amount)
				else Fixed.PercentOf(amount, 100 - (duel.penalty or 0))
		end
	end
	local ramp = Damage.SuddenDeathRamp(sim)
	if ramp > 0 then
		amount = Fixed.PercentOf(amount, 100 + ramp)
	end
	local remaining = amount
	local kept = 100 - (armorPen or 0)
	if damageType == "Physical" then
		remaining = (amount * 100) // (100 + Fixed.PercentOf(Unit.Armor(target), kept))
	elseif damageType == "Magic" then
		remaining = (amount * 100) // (100 + Fixed.PercentOf(Unit.MagicResist(target), kept))
	end
	remaining = math.max(1, remaining)
	local reduction = damageReduction(sim, target)
	if reduction > 0 then
		remaining = Fixed.PercentOf(remaining, 100 - reduction)
	end

	local tether = Statuses.First(target, "Tether")
	if tether then
		local holder = sim.units[tether.source]
		if holder and holder ~= target and holder.hp > 0 then
			local share = Fixed.PercentOf(remaining, tether.amount)
			if share > 0 then
				remaining -= share
				land(sim, source, holder, share, Fixed.PercentOf(amount, tether.amount), damageType, "Tether", crit)
			end
		end
	end

	local mitigated = remaining
	local lost = land(sim, source, target, remaining, amount, damageType, cause, crit)
	if source and source.side ~= target.side and source.hp > 0 then
		local vamp = Mods.Get(source.mods, "omnivamp")
		if vamp > 0 then
			Damage.Heal(sim, source, source, Fixed.PercentOf(mitigated, vamp))
		end
	end
	if source and EXECUTING_CAUSES[cause] and target.hp > 0 then
		local below = Mods.Get(source.mods, "executeBelow")
		if below > 0 and target.hp * 100 < below * target.maxHp then
			local rest = target.hp
			if Damage.Execute(sim, source, target) then
				lost += rest
			end
		end
	end
	-- Reflect: basic attacks hand a share back to a living attacker (as magic damage, never reflected again).
	if source and REFLECTED_CAUSES[cause] and source.hp > 0 then
		local reflect = Statuses.Max(target, "Reflect")
		if reflect > 0 then
			Damage.Deal(sim, target, source, Fixed.PercentOf(mitigated, reflect), "Magic", "Reflect")
		end
	end
	-- Link: every other holder of the same link takes the same share (true damage, never linked again).
	if cause ~= "Link" then
		for _, link in linksOf(target) do
			local share = Fixed.PercentOf(mitigated, link.amount)
			if share > 0 then
				for _, u in ipairs(sim.units) do
					if u ~= target and u.hp > 0 and hasLink(u, link.key) then
						Damage.Deal(sim, source, u, share, "True", "Link")
					end
				end
			end
		end
	end
	return lost
end

-- Heals up to max Health: the target's healing bonus (Mods healingReceived), then sudden death, then Wound. A target
-- with Mods noHeal is never healed. Returns the Health restored and the overheal (what the heal had left past max Health).
function Damage.Heal(sim: Types.Sim, source: Types.Unit, target: Types.Unit, amount: number): (number, number)
	amount = Damage.SuddenDeathHealing(sim, Fixed.PercentOf(amount, 100 + Mods.Get(target.mods, "healingReceived")))
	if target.hp <= 0 or amount <= 0 or Mods.Has(target.mods, "noHeal") then
		return 0, 0
	end
	local wound = math.min(100, Statuses.Max(target, "Wound"))
	local effective = Fixed.PercentOf(amount, 100 - wound)
	local healed = math.min(effective, target.maxHp - target.hp)
	if healed > 0 then
		target.hp += healed
		table.insert(sim.events, CombatLog.Heal(sim.tick, source.id, target.id, healed, target.hp))
	end
	return math.max(0, healed), effective - math.max(0, healed)
end

export type ShieldOptions = { key: string?, cap: number?, burst: Types.Burst?, raw: boolean? }

-- Adds a shield: the target's shielding bonus (Mods shieldingReceived), then the sudden-death cut (`raw` skips both: an
-- overheal that already went through them). A keyed shield the target still has grows instead, up to `cap`.
function Damage.GrantShield(
	sim: Types.Sim,
	source: Types.Unit,
	target: Types.Unit,
	amount: number,
	expires: number,
	options: ShieldOptions?
)
	local o: ShieldOptions = options or {}
	if not o.raw then
		amount =
			Damage.SuddenDeathHealing(sim, Fixed.PercentOf(amount, 100 + Mods.Get(target.mods, "shieldingReceived")))
	end
	if target.hp <= 0 or amount <= 0 then
		return
	end
	if o.key then
		for _, shield in target.shields do
			if shield.key == o.key then
				local added = if o.cap then math.min(amount, o.cap - shield.amount) else amount
				if added > 0 then
					shield.amount += added
					table.insert(sim.events, CombatLog.Shield(sim.tick, source.id, target.id, added, shield.expires))
				end
				return
			end
		end
		if o.cap then
			amount = math.min(amount, o.cap)
		end
	end
	table.insert(
		target.shields,
		{ amount = amount, expires = expires, key = o.key, cap = o.cap, absorbed = 0, burst = o.burst }
	)
	table.insert(sim.events, CombatLog.Shield(sim.tick, source.id, target.id, amount, expires))
end

-- Drops expired shields; a burst shield bursts as it runs out. All expired shields are removed before any burst, because a
-- burst can break other shields (an enemy's, which can burst back into this unit).
function Damage.ExpireShields(sim: Types.Sim, unit: Types.Unit)
	local expired: { Types.Shield } = {}
	for i = #unit.shields, 1, -1 do
		local shield = unit.shields[i]
		if shield.expires <= sim.tick then
			table.remove(unit.shields, i)
			table.insert(expired, 1, shield)
		end
	end
	for _, shield in expired do
		burst(sim, unit, shield)
	end
end

return Damage
