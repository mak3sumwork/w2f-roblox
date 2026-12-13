--!strict
-- Crowd control in one place: stuns, roots, taunts, knock-ups and displacements (swap, throw, knock-back, pull) go through
-- here, so immunity (CcImmune), displacement immunity (Mods unmovable), interrupts and the "first time crowd-controlled"
-- hook (Mods ccBreakAttackSpeed) work the same for every source.

local CombatLog = require("./CombatLog")
local Config = require("./CombatConfig")
local Mods = require("./Mods")
local Statuses = require("./Statuses")
local Types = require("./Types")

local Control = {}

local FOREVER = Config.HARD_LIMIT_TICK + 1

-- True while a CcImmune status on `u` comes from a source that still lives.
function Control.Immune(sim: Types.Sim, u: Types.Unit): boolean
	for _, st in u.statuses do
		if st.kind == "CcImmune" then
			local source = sim.units[st.source]
			if source and source.hp > 0 then
				return true
			end
		end
	end
	return false
end

-- An enemy's crowd control (`kind` nil = a displacement) does nothing to an immune unit.
function Control.Shrugs(sim: Types.Sim, source: Types.Unit, target: Types.Unit, kind: Types.StatusKind?): boolean
	if source.side == target.side or (kind ~= nil and not Statuses.CROWD_CONTROL[kind]) then
		return false
	end
	return Control.Immune(sim, target)
end

-- Ends `u`'s cast lock now. A channel's waves stop with it. Without `force` only an interruptible channel breaks;
-- with `force` (a crit interrupt) any cast in progress does, and the caster keeps half its mana.
function Control.Interrupt(sim: Types.Sim, u: Types.Unit, force: boolean?)
	local ability = u.ability
	if ability == nil or sim.tick > u.castUntil then
		return
	end
	if not force and not (ability.channel and ability.interruptible) then
		return
	end
	u.castUntil = sim.tick - 1
	table.insert(sim.events, CombatLog.Passive(sim.tick, u.id, "Interrupted"))
	if force and u.manaMax > 0 then
		u.mana = math.max(u.mana, u.manaMax // 2)
		table.insert(sim.events, CombatLog.Mana(sim.tick, u.id, u.mana))
	end
end

-- The first enemy crowd control on a unit with Mods ccBreakAttackSpeed makes it immune for the fight, and faster.
local function crowdControlled(sim: Types.Sim, source: Types.Unit, target: Types.Unit)
	if source.side == target.side then
		return
	end
	local speed = Mods.Get(target.mods, "ccBreakAttackSpeed")
	if speed > 0 and not target.flags.ccBreak then
		target.flags.ccBreak = true
		Statuses.Apply(target, "CcImmune", 0, FOREVER, target.id, "ccBreak")
		Statuses.Apply(target, "AttackSpeed", speed, FOREVER, target.id, "ccBreak")
		table.insert(sim.events, CombatLog.Passive(sim.tick, target.id, "Unstoppable"))
		table.insert(
			sim.events,
			CombatLog.Status(sim.tick, target.id, target.id, "AttackSpeed", FOREVER - sim.tick, speed)
		)
	end
end

-- May an enemy move (or knock up) `target`? Not if it is immune; not if it is unmovable (Mods unmovable), which also
-- grows its Armor and Magic Resist by that much for the rest of the fight each time something tries.
local function movable(sim: Types.Sim, source: Types.Unit, target: Types.Unit): boolean
	if source.side == target.side then
		return true
	end
	if Control.Immune(sim, target) then
		return false
	end
	local stack = Mods.Get(target.mods, "unmovable")
	if stack > 0 then
		local total = (target.stacks.unmovable or 0) + stack
		target.stacks.unmovable = total
		Statuses.Apply(target, "Armor", total, FOREVER, target.id, "unmovable")
		Statuses.Apply(target, "MagicResist", total, FOREVER, target.id, "unmovable")
		table.insert(sim.events, CombatLog.Passive(sim.tick, target.id, "Unmovable"))
		return false
	end
	return true
end

-- An enemy displacement (swap, throw, knock-back, pull) on `target`: true if it may happen (the caller moves it).
function Control.Displace(sim: Types.Sim, source: Types.Unit, target: Types.Unit): boolean
	if not movable(sim, source, target) then
		return false
	end
	if source.side ~= target.side then
		Control.Interrupt(sim, target)
		crowdControlled(sim, source, target)
	end
	return true
end

-- Stuns, roots or taunts `target` (a knock-up is a Stun that is also a displacement). Returns true if it landed.
function Control.Apply(
	sim: Types.Sim,
	source: Types.Unit,
	target: Types.Unit,
	kind: Types.StatusKind,
	duration: number,
	statusKey: string,
	knockUp: boolean?
): boolean
	if target.hp <= 0 or Control.Shrugs(sim, source, target, kind) then
		return false
	end
	if knockUp and not movable(sim, source, target) then
		return false
	end
	Statuses.Apply(target, kind, 0, sim.tick + duration, source.id, statusKey)
	table.insert(sim.events, CombatLog.Status(sim.tick, source.id, target.id, kind, duration, 0))
	if source.side ~= target.side then
		if kind == "Stun" then
			Control.Interrupt(sim, target)
		end
		crowdControlled(sim, source, target)
	end
	return true
end

return Control
