--!strict
-- R7 primitives (the other 21 champions), one small hand-made fight each (never the production roster).
local Check = require("./check")
local CombatLog = require("../src/Shared/Engine/CombatLog")
local CombatSimulator = require("../src/Shared/Engine/CombatSimulator")
local Damage = require("../src/Shared/Engine/Damage")
local Fixtures = require("./fixtures")
local Statuses = require("../src/Shared/Engine/Statuses")
local Targeting = require("../src/Shared/Engine/Targeting")
local Types = require("../src/Shared/Engine/Types")
local Unit = require("../src/Shared/Engine/Unit")
local Validate = require("../src/Shared/Data/Validate")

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

return function()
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
