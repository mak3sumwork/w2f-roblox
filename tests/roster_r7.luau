--!strict
-- R7 primitives (the other 21 champions), one small hand-made fight each (never the production roster).
local Ability = require("../src/Shared/Engine/Ability")
local Check = require("./check")
local Control = require("../src/Shared/Engine/Control")
local CombatLog = require("../src/Shared/Engine/CombatLog")
local CombatSimulator = require("../src/Shared/Engine/CombatSimulator")
local Damage = require("../src/Shared/Engine/Damage")
local Fixtures = require("./fixtures")
local Statuses = require("../src/Shared/Engine/Statuses")
local Targeting = require("../src/Shared/Engine/Targeting")
local Types = require("../src/Shared/Engine/Types")
local Unit = require("../src/Shared/Engine/Unit")
local Validate = require("../src/Shared/Data/Validate")
local Hex = require("../src/Shared/Engine/Hex")

local at = Fixtures.at

local function run(defs: { Types.ChampionDef }, a: { Types.Placement }, b: { Types.Placement }): Types.CombatLog
	local log = CombatSimulator.Simulate(Fixtures.setup(Fixtures.library(defs), a, b))
	local errors = CombatLog.Validate(log)
	Check.equal(#errors, 0, `log replays cleanly ({errors[1] or "ok"})`)
	return log
end

local function prepare(defs: { Types.ChampionDef }, a: { Types.Placement }, b: { Types.Placement }): Types.Sim
	return CombatSimulator.Prepare(Fixtures.setup(Fixtures.library(defs), a, b)).sim
end

local function ability(name: string, effects: { any }): Types.Ability
	return { name = name, trigger = "Mana", castTicks = 15, effects = effects } :: any
end

-- A caster that casts on tick 1 (full mana).
local function caster(id: number, a: Types.Ability, overrides: { [string]: any }?): Types.ChampionDef
	local o: { [string]: any } = { mana = { start = 100, max = 100 }, ability = a }
	for k, v in overrides or {} do
		o[k] = v
	end
	return Fixtures.champion(id, o)
end

local function eventsOf(events: { Types.Event }, t: string, pred: ((Types.Event) -> boolean)?): { Types.Event }
	local out = {}
	for _, e in events do
		if e.t == t and (pred == nil or pred(e)) then
			table.insert(out, e)
		end
	end
	return out
end

-- Slow, weak, never moves (range 9): a target that stays where it was put.
local sitter = Fixtures.champion(90, { ad = { 1, 1, 1 }, attackSpeed = 10, range = 9 })

local function place(sim: Types.Sim, u: Types.Unit, x: number, y: number)
	sim.grid[u.y * 7 + u.x] = nil
	u.x, u.y = x, y
	sim.grid[y * 7 + x] = u.id
end

local function batch1()
	-- Armor and Magic Resist per adjacent ally, following the board.
	local moss =
		Fixtures.champion(1, { armor = 10, mr = 10, passive = { adjacentAllyResist = 6, adjacentAllyMax = 4 } })
	local sim = prepare({ moss, sitter }, { at(1, 3, 1), at(90, 2, 1), at(90, 4, 1) }, { at(90, 3, 7) })
	CombatSimulator.Step(sim)
	Check.equal(Unit.Armor(sim.units[1]), 22, "two adjacent allies: +12 Armor")
	Check.equal(Unit.MagicResist(sim.units[1]), 22, "...and +12 Magic Resist")
	place(sim, sim.units[3], 6, 0)
	CombatSimulator.Step(sim)
	Check.equal(Unit.Armor(sim.units[1]), 16, "one ally walked away: +6")

	-- Traps: armed after the delay, they catch whoever stands on them; an unused trap waits for the next enemy.
	local trapper = caster(
		2,
		ability("Traps", {
			{
				type = "Trap",
				target = { kind = "TargetAndNearest", count = 2 },
				damageType = "True",
				amount = 50,
				duration = 30,
				delay = 3,
				linger = 60,
			},
		}),
		{ range = 9 }
	)
	sim = prepare({ trapper, sitter }, { at(2, 3, 0) }, { at(90, 3, 3), at(90, 5, 5) })
	for _ = 1, 4 do
		CombatSimulator.Step(sim)
	end
	local caught = eventsOf(sim.events, "Damage", function(e)
		return e.cause == "Trap"
	end)
	Check.equal(#caught, 2, "both armed traps caught the enemy standing on them")
	Check.equal(caught[1].tick, 4, "...on the tick they armed")
	Check.equal(Statuses.Has(sim.units[2], "Root"), true, "a caught enemy is rooted")
	Check.equal(#sim.traps, 0, "a trap that caught someone is gone")
	sim = prepare({ sitter }, { at(90, 0, 0) }, { at(90, 6, 7) })
	table.insert(sim.traps, {
		x = 3,
		y = 3,
		side = "A",
		source = 1,
		armAt = 0,
		expires = 20,
		damage = 10,
		damageType = "True",
		root = 15,
	})
	CombatSimulator.Step(sim)
	Check.equal(#sim.traps, 1, "nobody on the trap: it waits")
	place(sim, sim.units[2], 3, 3)
	CombatSimulator.Step(sim)
	Check.equal(#sim.traps, 0, "an enemy steps on it: caught")
	Check.equal(sim.units[2].hp, 990, "...and hurt")
	sim = prepare({ sitter }, { at(90, 0, 0) }, { at(90, 6, 7) })
	table.insert(sim.traps, {
		x = 0,
		y = 0,
		side = "B",
		source = 2,
		armAt = 0,
		expires = 3,
		damage = 10,
		damageType = "True",
		root = 15,
	})
	CombatSimulator.Step(sim)
	Check.equal(sim.units[1].hp, 990, "a trap catches the other side only (and units already on it)")
	sim = prepare({ sitter }, { at(90, 0, 0) }, { at(90, 6, 7) })
	table.insert(sim.traps, {
		x = 3,
		y = 3,
		side = "A",
		source = 1,
		armAt = 0,
		expires = 2,
		damage = 10,
		damageType = "True",
		root = 15,
	})
	CombatSimulator.Step(sim)
	CombatSimulator.Step(sim)
	Check.equal(#sim.traps, 0, "an unused trap runs out")

	-- Reflect: basic attacks hand a share of the damage back as magic damage.
	local hitter = Fixtures.champion(3, { ad = { 100, 100, 100 } })
	sim = prepare({ hitter, sitter }, { at(3, 3, 3) }, { at(90, 3, 4) })
	Statuses.Apply(sim.units[2], "Reflect", 40, 1000, 2, "test")
	CombatSimulator.Step(sim)
	local reflected = eventsOf(sim.events, "Damage", function(e)
		return e.cause == "Reflect"
	end)
	Check.equal(#reflected, 1, "the attack was reflected")
	Check.equal(reflected[1].target, 1, "...onto the attacker")
	Check.equal(reflected[1].amount, 40, "...40% of the 100 it dealt")
	Check.equal(reflected[1].damageType, "Magic", "...as magic damage")

	-- Swap with the farthest enemy, then stun both (Previous = the swapped enemy).
	local swapper = caster(
		4,
		ability("Swap", {
			{ type = "Swap", target = { kind = "FarthestEnemy" } },
			{ type = "Status", target = { kind = "Previous" }, status = "Stun", duration = 30 },
			{ type = "Status", target = { kind = "Self" }, status = "Stun", duration = 30 },
		})
	)
	local log = run({ swapper, sitter }, { at(4, 3, 0) }, { at(90, 3, 4), at(90, 0, 7) })
	local swap = Fixtures.find(log, "Swap")
	Check.truthy(swap, "the caster swapped")
	if swap then
		Check.equal(swap.other, 3, "...with the farthest enemy")
		Check.equal(`{swap.otherX},{swap.otherY}`, "0,7", "...which stood at (0, 7)")
	end
	local stuns = eventsOf(log.events, "Status", function(e)
		return e.status == "Stun" and e.tick == 1
	end)
	Check.equal(#stuns, 2, "both swapped units are stunned")
	Check.equal(stuns[1].target, 3, "...the enemy (Previous) first")

	-- Link: damage on one linked enemy is shared (true damage) with every other one.
	local linker = caster(
		5,
		ability("Link", {
			{
				type = "Status",
				target = { kind = "TargetAndNearest", count = 3 },
				status = "Link",
				amount = 30,
				duration = 120,
			},
		}),
		{ range = 9 }
	)
	sim = prepare({ linker, sitter }, { at(5, 3, 0) }, { at(90, 3, 4), at(90, 4, 4), at(90, 0, 7), at(90, 6, 7) })
	CombatSimulator.Step(sim)
	local target = sim.units[sim.units[1].target :: number]
	Damage.Deal(sim, sim.units[1], target, 100, "True", "Spell")
	local linked = 0
	for _, u in sim.units do
		if u.side == "B" and u ~= target and u.hp == 970 then
			linked += 1
		end
	end
	Check.equal(linked, 2, "the two other linked enemies took 30% (true)")
	Check.equal(target.hp, 900, "the hit enemy took the hit once")

	-- Duel: more damage between the duellists, less to anyone else; the winner heals and keeps the AD.
	local duellist = caster(
		6,
		ability("Duel", {
			{
				type = "Duel",
				target = { kind = "CurrentTarget" },
				amount = 30,
				penalty = 50,
				duration = 300,
				winHealPercent = 25,
				winAttackDamage = 10,
			},
		}),
		{ ad = { 100, 100, 100 }, range = 9 }
	)
	sim = prepare({ duellist, sitter }, { at(6, 3, 0) }, { at(90, 3, 2), at(90, 0, 7) })
	CombatSimulator.Step(sim)
	local d, partner, other = sim.units[1], sim.units[2], sim.units[3]
	Check.equal(Damage.Deal(sim, d, partner, 100, "True", "Spell"), 130, "+30% on the duel partner")
	Check.equal(Damage.Deal(sim, d, other, 100, "True", "Spell"), 50, "-50% on anyone else")
	Check.equal(Damage.Deal(sim, partner, d, 100, "True", "Spell"), 130, "the partner hits back +30%")
	d.hp = 400
	Damage.Deal(sim, d, partner, 5000, "True", "Spell")
	CombatSimulator.Step(sim)
	Check.equal(d.ad, 110, "the partner died during the duel: +10 AD")
	Check.equal(Fixtures.find({ events = sim.events } :: any, "Passive", function(e)
		return e.name == "Duel won"
	end) ~= nil, true, "...logged")
	Check.equal(d.hp >= 650, true, "...and healed 25% of max Health")

	-- Mana steal: the target loses it, the ally closest to casting gets it.
	local thief = caster(
		7,
		ability("Siphon", { { type = "ManaSteal", target = { kind = "CurrentTarget" }, amount = 30 } }),
		{ range = 9 }
	)
	local manaUser = Fixtures.champion(92, { mana = { start = 50, max = 100 }, range = 1 })
	local low = Fixtures.champion(93, { mana = { start = 10, max = 100 }, attackSpeed = 10, range = 9 })
	local high = Fixtures.champion(94, { mana = { start = 60, max = 100 }, attackSpeed = 10, range = 9 })
	sim = prepare({ thief, manaUser, low, high }, { at(7, 3, 0), at(93, 0, 0), at(94, 6, 0) }, { at(92, 3, 7) })
	CombatSimulator.Step(sim)
	-- Read the mana right after the steal (the allies attack later in the same tick).
	local manaAfter: { [number]: number } = {}
	for _, e in sim.events do
		if e.t == "Attack" then
			break
		elseif e.t == "Mana" then
			manaAfter[e.unit] = e.mana
		end
	end
	Check.equal(manaAfter[4], 20, "the target lost 30 mana")
	Check.equal(manaAfter[3], 90, "the ally closest to casting got it")
	Check.equal(manaAfter[2], nil, "the other ally got nothing")

	-- Death ward: a killing blow leaves the holder at 1, untargetable, then healed.
	sim = prepare({ sitter }, { at(90, 0, 0) }, { at(90, 6, 7) })
	local warded = sim.units[1]
	Statuses.Apply(warded, "DeathWard", 30, 1000, 1, "ward")
	Damage.Deal(sim, sim.units[2], warded, 5000, "True", "Spell")
	Check.equal(warded.hp, 301, "saved at 1 Health, then healed 30% of 1000")
	Check.equal(Statuses.Has(warded, "Untargetable"), true, "...untargetable for a moment")
	Check.equal(Statuses.Has(warded, "DeathWard"), false, "...and the ward is spent")
	Damage.Deal(sim, sim.units[2], warded, 5000, "True", "Spell")
	Check.equal(warded.hp, 0, "a second blow kills")
	Statuses.Apply(sim.units[2], "DeathWard", 10, 1000, 2, "ward")
	Check.equal(Damage.Execute(sim, sim.units[1], sim.units[2]), false, "an execute is warded too")
	Check.equal(sim.units[2].hp, 101, "...the holder lives (1 + 10%)")

	-- Execute + a permanent gain for the roster unit.
	local biter = caster(
		8,
		ability("Bite", {
			{ type = "Damage", target = { kind = "CurrentTarget" }, damageType = "True", amount = 100 },
			{ type = "Execute", target = { kind = "Previous" }, amount = 50, growHealth = 20 },
		})
	)
	local morsel = Fixtures.champion(95, { hp = { 140, 140, 140 }, ad = { 1, 1, 1 }, attackSpeed = 10 })
	log = run({ biter, morsel }, { at(8, 3, 3) }, { at(95, 3, 4) })
	local executed = Fixtures.find(log, "Damage", function(e)
		return e.cause == "Execute"
	end)
	Check.truthy(executed, "the bite left it at 40/140 (below 50%): executed")
	local grow = Fixtures.find(log, "Grow")
	Check.truthy(grow, "...and the biter grew")
	if grow then
		Check.equal(grow.amount, 20, "+20 max Health")
		Check.equal(grow.unit, 1, "...for the biter")
	end
	local bonus = CombatSimulator.Prepare(Fixtures.setup(Fixtures.library({ sitter }), {
		{ champion = 90, star = 1, x = 0, y = 0, bonusHealth = 40 },
	}, { at(90, 6, 7) }))
	Check.equal(bonus.sim.units[1].maxHp, 1040, "earned bonus Health comes into the next fight")

	-- Armor pierce.
	local tank = Fixtures.champion(96, { armor = 100 })
	sim = prepare({ sitter, tank }, { at(90, 0, 0) }, { at(96, 6, 7) })
	Check.equal(
		Damage.Deal(sim, sim.units[1], sim.units[2], 160, "Physical", "Spell", false, 40),
		100,
		"40% of 100 Armor ignored"
	)
	Check.equal(Damage.Deal(sim, sim.units[1], sim.units[2], 200, "Physical", "Spell"), 100, "...none without it")

	-- Splash: every 2nd attack also hits the enemy nearest the target.
	local splasher = Fixtures.champion(9, { ad = { 100, 100, 100 }, passive = { splashEvery = 2, splashDamage = 50 } })
	sim = prepare({ splasher, sitter }, { at(9, 3, 3) }, { at(90, 3, 4), at(90, 6, 7) })
	while sim.units[1].attackCount < 2 and sim.tick < 200 do
		CombatSimulator.Step(sim)
	end
	local splashes = eventsOf(sim.events, "Damage", function(e)
		return e.cause == "Splash"
	end)
	Check.equal(#splashes, 1, "one splash after two attacks")
	if splashes[1] then
		Check.equal(splashes[1].target, 3, "...on the other enemy")
		Check.equal(splashes[1].amount, 50, "...for 50% of AD")
	end

	-- Strongest enemies: cost x star, then Health, then id.
	local cheap = Fixtures.champion(97, { cost = 1 })
	local pricey = Fixtures.champion(98, { cost = 3 })
	sim = prepare(
		{ sitter, cheap, pricey },
		{ at(90, 0, 0) },
		{ at(97, 1, 7, 2), at(98, 2, 7), at(97, 3, 7, 3), at(97, 4, 7) }
	)
	local strongest = Targeting.Select(sim, sim.units[1], { kind = "StrongestEnemies", count = 2 })
	Check.equal(
		`{strongest[1].id},{strongest[2].id}`,
		"4,3",
		"1-cost 3-star and 3-cost 1-star tie on 3: more Health first"
	)

	-- Validation of the new fields.
	local bad = caster(10, ability("Bad", { { type = "Execute", target = { kind = "Previous" }, amount = 10 } }))
	local errors = Validate.Champions(Fixtures.library({ bad }), {})
	Check.equal(#errors > 0, true, "Previous cannot be the first effect")
	local both =
		caster(11, ability("Both", { { type = "Heal", target = { kind = "Self" }, amount = 10, healthPercent = 10 } }))
	Check.equal(#Validate.Champions(Fixtures.library({ both }), {}) > 0, true, "a heal takes amount OR healthPercent")
	local good = caster(
		12,
		ability("Good", {
			{
				type = "Damage",
				target = { kind = "CurrentTarget" },
				damageType = "Physical",
				amount = 10,
				armorPen = 40,
			},
			{ type = "Execute", target = { kind = "Previous" }, amount = 20, growHealth = 20 },
			{ type = "Heal", target = { kind = "Self" }, healthPercent = 15 },
		})
	)
	errors = Validate.Champions(Fixtures.library({ good }), {})
	Check.equal(#errors, 0, `the new fields validate ({errors[1] or "ok"})`)
end

local skeleton = {
	name = "Skeleton",
	hp = { 300, 450, 600 },
	ad = { 30, 45, 68 },
	armor = 0,
	mr = 0,
	attackSpeed = 70,
	range = 1,
}

local function batch2()
	-- Summons: 1, then 2, then 3 on every cast after; they are no survivors for player damage.
	local raiser = caster(
		20,
		ability("Raise", { { type = "Summon", target = { kind = "Self" }, counts = { 1, 2, 3 }, summon = skeleton } })
	)
	local sim = prepare({ raiser, sitter }, { at(20, 3, 0) }, { at(90, 3, 7) })
	local r = sim.units[1]
	local sizes: { number } = {}
	for _ = 1, 4 do
		Ability.Cast(sim, r, r.ability :: Types.Ability, 0)
		table.insert(sizes, #sim.units)
	end
	Check.equal(table.concat(sizes, ","), "3,5,8,11", "1, then 2, then 3 skeletons per cast")
	Check.equal(
		sim.units[3].summon and sim.units[3].name == "Skeleton" and sim.units[3].side == "A",
		true,
		"a skeleton"
	)
	Check.equal(Hex.Distance(sim.units[3].x, sim.units[3].y, 3, 0), 1, "...next to the caster")
	local frail = Fixtures.champion(91, { hp = { 50, 50, 50 }, ad = { 1, 1, 1 }, attackSpeed = 10 })
	local log = run({ raiser, frail }, { at(20, 3, 3) }, { at(91, 3, 4) })
	Check.equal(log.winner, "A", "the raiser's side wins")
	Check.equal(log.survivors.A, 1, "...and its skeleton is no survivor")
	Check.truthy(Fixtures.find(log, "Spawn"), "spawns are logged")

	-- A draining DoT heals its source; a victim that dies under it rises as a Thrall for the other side.
	local lich = caster(
		21,
		ability("Harvest", {
			{
				type = "DoT",
				target = { kind = "CurrentTarget" },
				damageType = "True",
				amount = 600,
				duration = 60,
				healPercent = 100,
				convertPercent = 50,
			},
		}),
		{ range = 9, attackSpeed = 10 }
	)
	local victim = Fixtures.champion(95, { hp = { 200, 200, 200 }, ad = { 40, 40, 40 }, attackSpeed = 10 })
	sim = prepare({ lich, victim, sitter }, { at(21, 3, 0) }, { at(95, 3, 6), at(90, 6, 7) })
	sim.units[1].hp = 500
	for _ = 1, 40 do
		CombatSimulator.Step(sim)
	end
	local thrall = sim.units[4]
	Check.truthy(thrall, "the victim rose")
	if thrall then
		Check.equal(thrall.side, "A", "...for the drainer's side")
		Check.equal(thrall.maxHp, 100, "...with 50% of its max Health")
		Check.equal(thrall.ability, nil, "...and no ability")
		Check.equal(thrall.ad, 40, "...its own attack")
	end
	local drained = eventsOf(sim.events, "Damage", function(e)
		return e.cause == "DoT"
	end)[1]
	local healed = eventsOf(sim.events, "Heal", function(e)
		return e.target == 1
	end)[1]
	Check.equal(
		drained ~= nil and healed ~= nil and healed.amount == drained.amount,
		true,
		"the drainer healed what the DoT took"
	)
	log = run({ lich, victim, sitter }, { at(21, 3, 0) }, { at(95, 3, 6), at(90, 6, 7) })
	Check.truthy(
		Fixtures.find(log, "Passive", function(e)
			return e.name == "Thrall"
		end),
		"the thrall is logged and the log replays"
	)

	-- Banish: out of the fight, then back with damage and an execute.
	local banisher = caster(
		22,
		ability("Banish", {
			{
				type = "Banish",
				target = { kind = "StrongestEnemies", count = 1 },
				damageType = "True",
				amount = 100,
				duration = 30,
				executeBelow = 50,
			},
		}),
		{ range = 9, attackSpeed = 10 }
	)
	local tough =
		Fixtures.champion(96, { hp = { 150, 150, 150 }, cost = 3, ad = { 1, 1, 1 }, attackSpeed = 10, range = 9 })
	sim = prepare({ banisher, tough, sitter }, { at(22, 3, 0) }, { at(96, 3, 6), at(90, 6, 7) })
	CombatSimulator.Step(sim)
	local gone = sim.units[2]
	Check.equal(gone.outUntil, 31, "the strongest enemy is out until tick 31")
	Check.equal(sim.grid[6 * 7 + 3], nil, "...off the board")
	Check.equal(Damage.Deal(sim, sim.units[3], gone, 50, "True", "Spell"), 0, "...and cannot be hit")
	Check.equal(Targeting.Nearest(sim, sim.units[1]) ~= gone, true, "...or targeted")
	for _ = 1, 30 do
		CombatSimulator.Step(sim)
	end
	Check.equal(gone.dead or gone.hp == 0, true, "back at tick 31: 100 damage left it at 33%, executed")
	log = run({ banisher, tough, sitter }, { at(22, 3, 0) }, { at(96, 3, 6), at(90, 6, 7) })
	Check.truthy(Fixtures.find(log, "Return"), "the return is logged")

	-- Pilot: the ally behind climbs in; when the mech falls it ejects and the wreck stuns.
	local mech = Fixtures.champion(23, {
		ad = { 100, 100, 100 },
		passive = { pilotSeat = true },
		pilot = { healthPercent = 80, classes = { Duelist = { attackDamagePercent = { 20, 30, 40 } } }, wreckStun = 45 },
	})
	local duelistPilot = Fixtures.champion(24, { traits = { "Duelist" }, attackSpeed = 10 })
	sim = prepare({ mech, duelistPilot, sitter }, { at(23, 3, 2), at(24, 3, 1) }, { at(90, 3, 3), at(90, 6, 7) })
	local m, pilot = sim.units[1], sim.units[2]
	Check.equal(pilot.outUntil ~= nil, true, "the ally behind is out (piloting)")
	Check.equal(m.pilot, 2, "...in the mech")
	Check.equal(m.maxHp, 1800, "the mech gained 80% of the pilot's 1000 max Health")
	Check.equal(m.ad, 120, "...and the Duelist bonus (+20% AD at the pilot's 1 star)")
	Damage.Deal(sim, sim.units[3], m, 99999, "True", "Spell")
	CombatSimulator.Step(sim)
	Check.equal(pilot.outUntil, nil, "the mech fell: the pilot is back")
	Check.equal(`{pilot.x},{pilot.y}`, "3,2", "...on the mech's hex")
	Check.equal(Statuses.Has(sim.units[3], "Stun"), true, "the adjacent enemy is stunned by the wreck")
	Check.equal(sim.units[3].y, 4, "...and knocked back a hex")
	log = run({ mech, duelistPilot, sitter }, { at(23, 3, 2), at(24, 3, 1) }, { at(90, 3, 3), at(90, 6, 7) })

	-- Max Health for a while, healing from damage taken, crowd-control immunity.
	local wall = caster(
		25,
		ability("Wall", {
			{ type = "Status", target = { kind = "Self" }, status = "HealthPercent", amount = 50, duration = 30 },
			{ type = "Status", target = { kind = "Self" }, status = "DamageHeal", amount = 20, duration = 30 },
			{ type = "Status", target = { kind = "RowAllies" }, status = "CcImmune", duration = 30 },
		})
	)
	sim = prepare({ wall, sitter }, { at(25, 3, 0), at(90, 5, 0), at(90, 5, 1) }, { at(90, 3, 7) })
	CombatSimulator.Step(sim)
	local w = sim.units[1]
	Check.equal(`{w.maxHp}/{w.hp}`, "1500/1500", "+50% max Health, Health too")
	Damage.Deal(sim, sim.units[4], w, 100, "True", "Spell")
	Check.equal(w.hp, 1420, "took 100, healed 20% of it")
	Check.equal(Control.Shrugs(sim, sim.units[4], sim.units[2], "Stun"), true, "an ally in the row shrugs off a stun")
	Check.equal(Control.Shrugs(sim, sim.units[4], sim.units[3], "Stun"), false, "...an ally in another row does not")
	Check.equal(Control.Shrugs(sim, sim.units[4], sim.units[2], "AttackSpeed"), false, "...buffs are no crowd control")
	for _ = 1, 30 do
		CombatSimulator.Step(sim)
	end
	Check.equal(w.maxHp, 1000, "the bonus ran out")
	Check.equal(w.hp <= 1000, true, "...and Health fits again")
	w.hp = 0
	Check.equal(Control.Shrugs(sim, sim.units[4], sim.units[2], "Stun"), false, "immunity ends with its source")
	log = run({ wall, sitter }, { at(25, 3, 0), at(90, 5, 0) }, { at(90, 3, 7) })
	Check.truthy(Fixtures.find(log, "MaxHp"), "max Health changes are logged")

	-- Throw: the nearest ally with a listed trait lands by the densest enemies; they are hit and knocked up.
	local thrower = caster(
		26,
		ability("Hurl", {
			{
				type = "Throw",
				target = { kind = "DensestEnemyArea", radius = 1 },
				traits = { "Bastion" },
				damageType = "True",
				amount = 100,
				duration = 30,
			},
		}),
		{ range = 9 }
	)
	local bastion = Fixtures.champion(27, { traits = { "Bastion" }, attackSpeed = 10, range = 9 })
	sim = prepare(
		{ thrower, bastion, sitter },
		{ at(26, 3, 0), at(27, 0, 0) },
		{ at(90, 3, 6), at(90, 4, 6), at(90, 3, 7), at(90, 0, 4) }
	)
	CombatSimulator.Step(sim)
	local thrown = sim.units[2]
	Check.equal(Hex.Distance(thrown.x, thrown.y, 3, 6) <= 2, true, "the Bastion ally was thrown into the group")
	local hits = eventsOf(sim.events, "Damage", function(e)
		return e.cause == "Spell"
	end)
	Check.equal(#hits, 3, "the three enemies around the centre are hit")
	Check.equal(Statuses.Has(sim.units[3], "Stun") and Statuses.Has(sim.units[5], "Stun"), true, "...and knocked up")
	sim = prepare({ thrower, sitter }, { at(26, 3, 0) }, { at(90, 3, 6), at(90, 4, 6) })
	CombatSimulator.Step(sim)
	Check.equal(sim.units[1].y >= 5, true, "nobody to throw: the caster leaps in himself")

	-- Channel: waves stop when the caster dies, or (interruptible) when it is stunned.
	local channeler = caster(
		28,
		{
			name = "Channel",
			trigger = "Mana",
			castTicks = 60,
			channel = true,
			interruptible = true,
			effects = {
				{
					type = "Damage",
					target = { kind = "LowestHpEnemy" },
					damageType = "True",
					amount = 10,
					waves = 4,
					waveInterval = 15,
				},
			},
		} :: any,
		{ range = 9 }
	)
	sim = prepare({ channeler, sitter }, { at(28, 3, 0) }, { at(90, 3, 7) })
	CombatSimulator.Step(sim)
	Statuses.Apply(sim.units[1], "Stun", 0, 100, 2, "test")
	Control.Interrupt(sim, sim.units[1])
	for _ = 1, 60 do
		CombatSimulator.Step(sim)
	end
	Check.equal(sim.units[2].hp, 990, "interrupted after the first wave: one hit only")
	Check.truthy(
		Fixtures.find({ events = sim.events } :: any, "Passive", function(e)
			return e.name == "Interrupted"
		end),
		"...logged"
	)
	sim = prepare({ channeler, sitter }, { at(28, 3, 0) }, { at(90, 3, 7) })
	for _ = 1, 60 do
		CombatSimulator.Step(sim)
	end
	Check.equal(sim.units[2].hp, 960, "not interrupted: all four waves")

	-- Falloff along a line, damage amp, omnivamp.
	local laser = caster(
		29,
		ability("Laser", {
			{
				type = "Damage",
				target = { kind = "PierceLine", radius = 3 },
				damageType = "True",
				amount = 100,
				falloff = 30,
			},
		}),
		{ range = 4 }
	)
	local line = Hex.Ray(3, 0, 3, 2, 8)
	log = run({ laser, sitter }, { at(29, 3, 0) }, {
		at(90, line[2].x, line[2].y),
		at(90, line[3].x, line[3].y),
		at(90, line[6].x, line[6].y),
	})
	local beams = eventsOf(log.events, "Damage", function(e)
		return e.cause == "Spell" and e.tick == 1
	end)
	Check.equal(#beams, 2, "the line reaches 3 hexes behind the target, not further")
	if #beams == 2 then
		Check.equal(`{beams[1].amount}/{beams[2].amount}`, "100/30", "the target 100%, the rest 30%")
	end
	local vamp = Fixtures.champion(30, { passive = nil })
	sim = prepare({ vamp, sitter }, { at(30, 0, 0) }, { at(90, 6, 7) })
	sim.units[1].mods.damageAmp = 20
	sim.units[1].mods.omnivamp = 50
	sim.units[1].hp = 500
	Check.equal(Damage.Deal(sim, sim.units[1], sim.units[2], 100, "True", "Spell"), 120, "+20% damage amp")
	Check.equal(sim.units[1].hp, 560, "...and healed 50% of the 120 dealt")

	-- The new fields validate; bad ones do not.
	local good = caster(
		31,
		{
			name = "Good",
			trigger = "Mana",
			castTicks = 60,
			channel = true,
			effects = {
				{ type = "Summon", target = { kind = "Self" }, counts = { 1, 2, 3 }, summon = skeleton },
				{
					type = "Banish",
					target = { kind = "StrongestEnemies", count = 2 },
					damageType = "Magic",
					amount = { 10, 20, 30 },
					duration = 30,
					executeBelow = { 20, 25, 100 },
				},
				{
					type = "Throw",
					target = { kind = "DensestEnemyArea", radius = 1 },
					traits = { "Bastion" },
					damageType = "Magic",
					amount = 10,
					duration = 30,
				},
				{
					type = "DoT",
					target = { kind = "CurrentTarget" },
					damageType = "Magic",
					amount = 10,
					duration = 60,
					healPercent = 100,
					convertPercent = { 40, 50, 70 },
				},
			},
		} :: any
	)
	local errors = Validate.Champions(Fixtures.library({ good }), {})
	Check.equal(#errors, 0, `batch 2 fields validate ({errors[1] or "ok"})`)
	local noTraits = caster(
		32,
		ability("Bad", {
			{
				type = "Throw",
				target = { kind = "DensestEnemyArea", radius = 1 },
				damageType = "Magic",
				amount = 1,
				duration = 1,
			},
		})
	)
	Check.equal(#Validate.Champions(Fixtures.library({ noTraits }), {}) > 0, true, "a throw needs its traits")
	local lonelyInterrupt = caster(
		33,
		{
			name = "Bad",
			trigger = "Mana",
			castTicks = 15,
			interruptible = true,
			effects = { { type = "Shield", target = { kind = "Self" }, amount = 1, duration = 1 } },
		} :: any
	)
	Check.equal(
		#Validate.Champions(Fixtures.library({ lonelyInterrupt }), {}) > 0,
		true,
		"only a channel is interruptible"
	)
end

local function batch3()
	-- A cycle: each cast runs the next phase, then it loops.
	local seasons = caster(
		40,
		{
			name = "Seasons",
			trigger = "Mana",
			castTicks = 15,
			effects = {},
			cycle = {
				{
					name = "One",
					effects = { { type = "Shield", target = { kind = "Self" }, amount = 10, duration = 30 } },
				},
				{
					name = "Two",
					effects = {
						{ type = "Damage", target = { kind = "LowestHpEnemy" }, damageType = "True", amount = 10 },
					},
				},
			},
		} :: any,
		{ range = 9 }
	)
	local sim = prepare({ seasons, sitter }, { at(40, 3, 0) }, { at(90, 3, 7) })
	local u = sim.units[1]
	for _ = 1, 3 do
		Ability.Cast(sim, u, u.ability :: Types.Ability, 0)
	end
	local names: { string } = {}
	for _, e in eventsOf(sim.events, "SpellCast") do
		table.insert(names, e.ability)
	end
	Check.equal(table.concat(names, ","), "Seasons: One,Seasons: Two,Seasons: One", "phases in order, then the loop")
	Check.equal(sim.units[2].hp, 990, "the damage phase ran once")
	Check.equal(Ability.CanCast(sim, u, u.ability :: Types.Ability), true, "the next phase (Two) has a target")

	-- Echo: the next enemy cast in range is cast again by the listener, for its side, weaker.
	local listener = caster(
		41,
		ability("Echo", {
			{
				type = "Echo",
				target = { kind = "Self" },
				duration = 60,
				range = 4,
				strength = 50,
				fallback = { { type = "Heal", target = { kind = "Self" }, amount = 100 } },
			},
		}),
		{ range = 9, attackSpeed = 10 }
	)
	local bolt = caster(
		42,
		ability("Bolt", {
			{ type = "Damage", target = { kind = "CurrentTarget" }, damageType = "True", amount = 100 },
		}),
		{ range = 9, attackSpeed = 10 }
	)
	local log = run({ listener, bolt }, { at(41, 3, 2) }, { at(42, 3, 5) })
	local echoed = Fixtures.find(log, "Passive", function(e)
		return e.name == "Echo"
	end)
	Check.truthy(echoed, "the listener heard the enemy cast")
	local copies = eventsOf(log.events, "Damage", function(e)
		return e.cause == "Spell" and e.source == 1 and e.tick == 1
	end)
	Check.equal(#copies, 1, "...and cast it back")
	if copies[1] then
		Check.equal(copies[1].amount, 50, "...at 50%")
		Check.equal(copies[1].target, 2, "...on its own target")
	end
	sim = prepare({ listener, sitter }, { at(41, 3, 0) }, { at(90, 3, 7) })
	sim.units[1].hp = 500
	for _ = 1, 61 do
		CombatSimulator.Step(sim)
	end
	Check.equal(#sim.echoes, 0, "nobody cast: the echo ran out")
	Check.truthy(
		Fixtures.find({ events = sim.events } :: any, "Heal", function(e)
			return e.target == 1 and e.amount == 100
		end),
		"...and the fallback healed"
	)
	sim = prepare({ listener, bolt }, { at(41, 0, 0) }, { at(42, 6, 7) })
	CombatSimulator.Step(sim)
	Check.equal(#sim.echoes, 1, "an enemy cast out of range is not heard")

	-- An ability hit that can crit on its own; a partner that strikes along.
	local critter = caster(
		43,
		ability("Slash", {
			{
				type = "Damage",
				target = { kind = "CurrentTarget" },
				damageType = "True",
				amount = 100,
				canCrit = true,
				allyStrike = 44,
				allyStrikePercent = 120,
			},
		})
	)
	local partner = Fixtures.champion(44, { ad = { 50, 50, 50 }, attackSpeed = 10, range = 9 })
	sim = prepare({ critter, partner, sitter }, { at(43, 3, 3), at(44, 0, 0) }, { at(90, 3, 4) })
	sim.units[1].critChance = 100
	CombatSimulator.Step(sim)
	local slash = eventsOf(sim.events, "Damage", function(e)
		return e.cause == "Spell"
	end)[1]
	Check.equal(slash and slash.amount, 140, "the hit crit (140%) without abilityCrit")
	local strike = eventsOf(sim.events, "Damage", function(e)
		return e.cause == "AllyStrike"
	end)[1]
	Check.equal(strike and strike.amount, 60, "the partner struck for 120% of its 50 AD")
	Check.equal(Hex.Distance(sim.units[2].x, sim.units[2].y, 3, 4), 1, "...after blinking next to the target")

	-- Delayed: a zone that lands later; burn by % of max Health; shields for allies inside.
	local sun = caster(
		45,
		ability("Sun", {
			{
				type = "Delayed",
				target = { kind = "DensestEnemyArea", radius = 1 },
				delay = 30,
				effects = {
					{ type = "Damage", target = { kind = "ZoneEnemies" }, damageType = "True", amount = 100 },
					{
						type = "DoT",
						target = { kind = "ZoneEnemies" },
						damageType = "True",
						healthPercent = 10,
						duration = 60,
					},
					{ type = "Shield", target = { kind = "ZoneAllies" }, amount = 50, duration = 30 },
				},
			},
		}),
		{ range = 9, attackSpeed = 10 }
	)
	sim = prepare({ sun, sitter }, { at(45, 3, 0), at(90, 3, 5) }, { at(90, 3, 6), at(90, 4, 6), at(90, 0, 7) })
	CombatSimulator.Step(sim)
	Check.truthy(Fixtures.find({ events = sim.events } :: any, "Zone"), "the zone is marked")
	Check.equal(sim.units[3].hp >= 990, true, "nothing lands yet (only a sitter's 1-damage attack)")
	for _ = 1, 30 do
		CombatSimulator.Step(sim)
	end
	Check.equal(sim.units[3].hp <= 900 and sim.units[4].hp <= 900, true, "it landed on the enemies in the zone")
	Check.equal(sim.units[5].hp >= 990, true, "...not on the one outside")
	Check.equal(#sim.units[2].shields, 1, "the ally inside got the shield")
	local burn = eventsOf(sim.events, "Dot")[1]
	Check.equal(burn and burn.total, 200, "the burn is 10% of max Health per second for 2 s")

	-- A channel's Delayed effect is dropped when the channel breaks.
	local nova = caster(
		46,
		{
			name = "Nova",
			trigger = "Mana",
			castTicks = 60,
			channel = true,
			interruptible = true,
			effects = {
				{
					type = "Delayed",
					target = { kind = "Self" },
					delay = 60,
					effects = {
						{ type = "Damage", target = { kind = "AllEnemies" }, damageType = "True", amount = 500 },
					},
				},
			},
		} :: any,
		{ range = 9, attackSpeed = 10 }
	)
	sim = prepare({ nova, sitter }, { at(46, 3, 0) }, { at(90, 3, 7) })
	for _ = 1, 65 do
		CombatSimulator.Step(sim)
	end
	Check.equal(sim.units[2].hp <= 500, true, "the channel finished: the nova landed")
	sim = prepare({ nova, sitter }, { at(46, 3, 0) }, { at(90, 3, 7) })
	CombatSimulator.Step(sim)
	Statuses.Apply(sim.units[1], "Stun", 0, 40, 2, "test")
	Control.Interrupt(sim, sim.units[1])
	for _ = 1, 65 do
		CombatSimulator.Step(sim)
	end
	Check.equal(sim.units[2].hp > 900, true, "interrupted: no nova")

	-- Rally mana bonus.
	sim = prepare({ sitter }, { at(90, 0, 0), at(90, 1, 0) }, { at(90, 6, 7) })
	local r = sim.units[1]
	r.manaMax = 100
	r.mana = 0
	for _, unit in { sim.units[1], sim.units[2] } do
		unit.mods.rallyStep = 25
		unit.mods.rallyMax = 3
		unit.mods.rallyMana = 20
	end
	r.mods.rallyManaBonus = 30
	Damage.Deal(sim, sim.units[3], sim.units[2], 600, "True", "Spell")
	CombatSimulator.Step(sim)
	Check.equal(r.mana >= 50, true, "a rally gives the bonus mana on top")

	-- Validation.
	local function invalid(def: Types.ChampionDef): boolean
		return #Validate.Champions(Fixtures.library({ def }), {}) > 0
	end
	Check.equal(
		invalid(caster(
			47,
			ability("Bad", {
				{ type = "Damage", target = { kind = "ZoneEnemies" }, damageType = "True", amount = 1 },
			})
		)),
		true,
		"zone kinds only inside a Delayed effect"
	)
	Check.equal(
		invalid(caster(
			48,
			ability("Bad", {
				{
					type = "Echo",
					target = { kind = "Self" },
					duration = 30,
					fallback = { { type = "Heal", target = { kind = "Self" }, amount = 1 } },
				},
			})
		)),
		true,
		"an Echo needs a range and a strength"
	)
	Check.equal(
		invalid(caster(
			49,
			ability("Bad", {
				{
					type = "DoT",
					target = { kind = "CurrentTarget" },
					damageType = "True",
					amount = 1,
					healthPercent = 1,
					duration = 30,
				},
			})
		)),
		true,
		"a DoT takes amount OR healthPercent"
	)
	Check.equal(invalid(seasons), false, "a cycle validates")
end

return function()
	batch1()
	batch2()
	batch3()
end
