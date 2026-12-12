--!strict
-- The 8 MVP traits in fights. Fixture champions carry the real trait names, so the numbers come from Data.traits.
local Check = require("./check")
local CombatLog = require("../src/Shared/Engine/CombatLog")
local CombatSimulator = require("../src/Shared/Engine/CombatSimulator")
local Damage = require("../src/Shared/Engine/Damage")
local Data = require("../src/Shared/Data")
local Fixtures = require("./fixtures")
local Statuses = require("../src/Shared/Engine/Statuses")
local Traits = require("../src/Shared/Engine/Traits")
local Types = require("../src/Shared/Engine/Types")
local Unit = require("../src/Shared/Engine/Unit")

local at = Fixtures.at

local function setup(
	defs: { Types.ChampionDef },
	a: { Types.Placement },
	b: { Types.Placement },
	seed: number?
): Types.Setup
	local s = Fixtures.setup(Fixtures.library(defs), a, b, seed)
	s.traits = Data.traits
	s.items = Data.items
	return s
end

local function run(
	defs: { Types.ChampionDef },
	a: { Types.Placement },
	b: { Types.Placement },
	seed: number?
): Types.CombatLog
	local log = CombatSimulator.Simulate(setup(defs, a, b, seed))
	local errors = CombatLog.Validate(log)
	Check.equal(#errors, 0, `log replays cleanly ({errors[1] or "ok"})`)
	return log
end

local function events(log: Types.CombatLog, t: string, pred: (Types.Event) -> boolean): { Types.Event }
	local out = {}
	for _, e in log.events do
		if e.t == t and pred(e) then
			table.insert(out, e)
		end
	end
	return out
end

-- Fixture champion `id` with the given traits (and overrides).
local function with(id: number, traits: { string }, overrides: { [string]: any }?): Types.ChampionDef
	local o: { [string]: any } = overrides and table.clone(overrides) or {}
	o.traits = traits
	return Fixtures.champion(id, o)
end

local sponge = Fixtures.champion(90, { hp = { 100000, 100000, 100000 }, ad = { 0, 0, 0 } })

return function()
	-- Tiers and distinct counting.
	local bastion = Data.traits.Bastion
	Check.equal(Traits.Tier(bastion, 1), 0, "1 Bastion: inactive")
	Check.equal(Traits.Tier(bastion, 2), 1, "2: tier 1")
	Check.equal(Traits.Tier(bastion, 5), 2, "5: tier 2")
	Check.equal(Traits.Tier(bastion, 9), 3, "9: the top tier")
	local b1, b2 = with(1, { "Bastion" }), with(2, { "Bastion" })
	local prepared = CombatSimulator.Prepare(setup({ b1, b2, sponge }, { at(1, 0, 0), at(1, 1, 0) }, { at(90, 3, 7) }))
	Check.equal(prepared.traits.A[1].count, 1, "two copies of one champion count once")
	Check.equal(prepared.traits.A[1].tier, 0, "...so Bastion is inactive")
	Check.equal(Unit.Armor(prepared.sim.units[1]), 0, "an inactive trait gives nothing")
	prepared = CombatSimulator.Prepare(setup({ b1, b2, sponge }, { at(1, 0, 0), at(2, 1, 0) }, { at(1, 3, 7) }))
	Check.equal(prepared.traits.A[1].tier, 1, "two different Bastions: tier 1")
	Check.equal(#prepared.traits.B, 1, "side B counts its own Bastion")
	Check.equal(prepared.traits.B[1].tier, 0, "...alone: inactive (sides never count together)")
	local noTraits = Fixtures.setup(
		Fixtures.library({ b1, b2, sponge }),
		{ at(1, 0, 0), at(2, 1, 0) },
		{ at(90, 3, 7) }
	)
	Check.equal(Unit.Armor(CombatSimulator.Prepare(noTraits).sim.units[1]), 0, "a setup without traits: no synergies")

	-- Bastion: +20 Armor and MR, doubled for the first 10 s; at 6 every other ally gains +25.
	local u = prepared.sim.units[1]
	Check.equal(Unit.Armor(u), 40, "Bastion (2): 20 + 20 during the first 10 s")
	Check.equal(Unit.MagicResist(u), 40, "...Magic Resist too")
	Statuses.Expire(u, 300)
	Check.equal(Unit.Armor(u), 20, "after 10 s: 20")
	local six: { Types.ChampionDef } = {}
	local sixBoard: { Types.Placement } = {}
	for i = 1, 6 do
		table.insert(six, with(i, { "Bastion" }))
		table.insert(sixBoard, at(i, i - 1, 0))
	end
	table.insert(six, with(7, {}))
	table.insert(sixBoard, at(7, 0, 1))
	table.insert(six, sponge)
	prepared = CombatSimulator.Prepare(setup(six, sixBoard, { at(90, 3, 7) }))
	Check.equal(Unit.Armor(prepared.sim.units[1]), 160, "Bastion (6): 80 + 80 early")
	Check.equal(Unit.Armor(prepared.sim.units[7]), 25, "every other ally: +25")
	Check.equal(Unit.MagicResist(prepared.sim.units[7]), 25, "...Magic Resist too, not doubled")
	-- In a fight: 50 AD into 40 Armor = 35 until tick 300, then 50 into 20 = 41.
	local log = run({ b1, b2, Fixtures.champion(3) }, { at(1, 3, 3), at(2, 4, 2) }, { at(3, 3, 4) })
	local hits = events(log, "Damage", function(e)
		return e.source == 3 and e.target == 1
	end)
	Check.equal(hits[1].amount, 35, "early hits on a Bastion deal 35")
	local late = events(log, "Damage", function(e)
		return e.source == 3 and e.target == 1 and e.tick >= 300 and e.tick < 900
	end)
	Check.equal(late[1].amount, 41, "after 10 s they deal 41")

	-- Bruiser: the team gains 100 max Health, Bruisers also +20%.
	log = run(
		{ with(1, { "Bruiser" }), with(2, { "Bruiser" }), with(3, {}), sponge },
		{ at(1, 0, 0), at(2, 1, 0), at(3, 2, 0) },
		{ at(90, 3, 7) }
	)
	Check.equal(log.units[1].maxHp, 1320, "Bruiser: (1000 + 100) x 120%")
	Check.equal(log.units[3].maxHp, 1100, "an ally: 1000 + 100")
	Check.equal(log.units[1].hp, 1320, "units start at full (baked) Health")

	-- Sorcerer: the team gains 10 AP, Sorcerers 20 in all. A 100 magic spell.
	local function spellCaster(id: number, traits: { string }): Types.ChampionDef
		return with(id, traits, {
			mana = { start = 50, max = 50 },
			ability = {
				name = "Bolt",
				trigger = "Mana",
				castTicks = 15,
				effects = {
					{ type = "Damage", target = { kind = "CurrentTarget" }, damageType = "Magic", amount = 100 },
				},
			},
		})
	end
	log = run({ spellCaster(1, { "Sorcerer" }), with(2, { "Sorcerer" }), spellCaster(3, {}), sponge }, {
		at(1, 2, 3),
		at(2, 0, 0),
		at(3, 4, 3),
	}, { at(90, 2, 4), at(90, 4, 4) })
	local bolts = events(log, "Damage", function(e)
		return e.cause == "Spell" and e.tick == 1
	end)
	Check.equal(bolts[1].amount, 120, "a Sorcerer's spell: 100 x 120 AP")
	Check.equal(bolts[2].amount, 110, "an ally's spell: 100 x 110 AP")

	-- Mystic: the team gains 20 MR; at 4, heals and shields on the team are 20% stronger.
	local mystics: { Types.ChampionDef } = {}
	local mysticBoard: { Types.Placement } = {}
	for i = 1, 4 do
		table.insert(mystics, with(i, { "Mystic" }))
		table.insert(mysticBoard, at(i, i - 1, 0))
	end
	table.insert(mystics, sponge)
	prepared = CombatSimulator.Prepare(setup(mystics, mysticBoard, { at(90, 3, 7) }))
	local m1 = prepared.sim.units[1]
	Check.equal(Unit.MagicResist(m1), 50, "Mystic (4): +50 MR")
	m1.hp = 500
	Check.equal(Damage.Heal(prepared.sim, m1, m1, 100), 120, "Mystic (4): heals 20% stronger")
	Damage.GrantShield(prepared.sim, m1, m1, 100, 99)
	Check.equal(m1.shields[1].amount, 120, "...and shields")
	prepared = CombatSimulator.Prepare(setup({ with(1, { "Mystic" }), with(2, { "Mystic" }), sponge }, {
		at(1, 0, 0),
		at(2, 1, 0),
	}, { at(90, 3, 7) }))
	Check.equal(Unit.MagicResist(prepared.sim.units[1]), 20, "Mystic (2): +20 MR")
	prepared.sim.units[1].hp = 500
	Check.equal(
		Damage.Heal(prepared.sim, prepared.sim.units[1], prepared.sim.units[1], 100),
		100,
		"Mystic (2): no heal bonus"
	)

	-- Helios: +15 Armor and MR; every 25% of starting team Health lost (3 times at most) every Helios unit heals 8% and gains 20 mana.
	local sun = with(1, { "Helios" }, { mana = { start = 0, max = 1000 } })
	local sun2 = with(2, { "Helios" }, { mana = { start = 0, max = 1000 } })
	local hammer = Fixtures.champion(3, { ad = { 200, 200, 200 }, hp = { 100000, 100000, 100000 } })
	prepared = CombatSimulator.Prepare(setup({ sun, sun2, hammer }, { at(1, 3, 3), at(2, 4, 3) }, { at(3, 3, 4) }))
	Check.equal(Unit.Armor(prepared.sim.units[1]), 15, "Helios (2): +15 Armor")
	Check.equal(prepared.sim.teamMaxHp.A, 2000, "team Health at the start: 2000")
	log = run({ sun, sun2, hammer }, { at(1, 3, 3), at(2, 4, 3) }, { at(3, 3, 4) })
	local rallies = events(log, "Rally", function(e)
		return e.side == "A"
	end)
	Check.truthy(#rallies >= 1 and #rallies <= 3, `Helios rallies 1 to 3 times ({#rallies})`)
	local first = rallies[1]
	local rallyHeals = events(log, "Heal", function(e)
		return e.tick == first.tick
	end)
	Check.truthy(#rallyHeals >= 1, "the rally heals")
	Check.equal(rallyHeals[1].amount, 80, "8% of 1000 max Health")
	local rallyMana = events(log, "Mana", function(e)
		return e.tick == first.tick and e.unit == rallyHeals[1].target
	end)
	Check.truthy(#rallyMana >= 1, "the rally gives mana")
	-- Smite at 5: every enemy takes 6% of its max Health (true damage), once per rally.
	local five: { Types.ChampionDef } = {}
	local fiveBoard: { Types.Placement } = {}
	for i = 1, 5 do
		table.insert(five, with(i, { "Helios" }, { hp = { 400, 400, 400 }, ad = { 0, 0, 0 } }))
		table.insert(fiveBoard, at(i, i, 3))
	end
	table.insert(five, Fixtures.champion(9, { ad = { 300, 300, 300 }, hp = { 50000, 50000, 50000 } }))
	log = run(five, fiveBoard, { at(9, 3, 4) })
	local smites = events(log, "Damage", function(e)
		return e.cause == "Rally"
	end)
	Check.truthy(#smites >= 1, "Helios (5) smites")
	Check.equal(smites[1].amount, 3000, "6% of the enemy's 50000 max Health")
	Check.equal(#smites, #events(log, "Rally", function(e)
		return e.side == "A"
	end), "one smite per rally (one enemy)")

	-- Duelist: every attack +4% Attack Speed, up to 12 stacks.
	local duelist = with(1, { "Duelist" })
	log = run({ duelist, with(2, { "Duelist" }), sponge }, { at(1, 3, 3), at(2, 0, 0) }, { at(90, 3, 4) })
	local swings = events(log, "Attack", function(e)
		return e.unit == 1 and e.tick < 900
	end)
	local gapsOk = true
	for k = 1, 15 do
		local expected = 3000 // (100 + 4 * math.min(k - 1, 12))
		if swings[k + 1].tick - swings[k].tick ~= expected then
			gapsOk = false
			print(`duelist gap {k}: expected {expected}, got {swings[k + 1].tick - swings[k].tick}`)
		end
	end
	Check.truthy(gapsOk, "attack gaps shrink with each stack: 30, 28, 27 ... then stay at 20")
	-- Duelist (4): 15% less damage taken while the stacks are full.
	local duelists: { Types.ChampionDef } = {}
	local duelBoard: { Types.Placement } = {}
	for i = 1, 4 do
		table.insert(duelists, with(i, { "Duelist" }))
		table.insert(duelBoard, at(i, i - 1, 0))
	end
	table.insert(duelists, sponge)
	prepared = CombatSimulator.Prepare(setup(duelists, duelBoard, { at(90, 3, 7) }))
	local d1 = prepared.sim.units[1]
	Check.equal(Damage.Deal(prepared.sim, nil, d1, 100, "True", "Spell"), 100, "stacks not full: full damage")
	d1.attackStacks = 12
	Check.equal(Damage.Deal(prepared.sim, nil, d1, 100, "True", "Spell"), 85, "full stacks: 15% less")

	-- Marksman: +12% AD, +5% per attack in a row on the same target (6 stacks).
	log = run(
		{ with(1, { "Marksman" }), with(2, { "Marksman" }), sponge },
		{ at(1, 3, 3), at(2, 0, 0) },
		{ at(90, 3, 4) }
	)
	local shots = events(log, "Damage", function(e)
		return e.source == 1 and e.cause == "Attack"
	end)
	local amounts = {}
	for i = 1, 8 do
		amounts[i] = shots[i].amount
	end
	Check.equal(table.concat(amounts, ","), "56,58,61,64,67,70,72,72", "56 AD, then +5% a hit up to +30%")

	-- Assassin: +15% crit chance and damage, ability crits, 15 mana per takedown.
	prepared = CombatSimulator.Prepare(setup({ with(1, { "Assassin" }), with(2, { "Assassin" }), sponge }, {
		at(1, 0, 0),
		at(2, 1, 0),
	}, { at(90, 3, 7) }))
	Check.equal(prepared.sim.units[1].critChance, 15, "Assassin (2): 15% crit chance")
	Check.equal(prepared.sim.units[1].critDamage, 155, "...crits deal 155%")
	local blade = with(1, { "Assassin" }, { mana = { start = 0, max = 100 } })
	local victim = Fixtures.champion(3, { hp = { 40, 40, 40 }, ad = { 0, 0, 0 } })
	log = run(
		{ blade, with(2, { "Assassin" }), victim, sponge },
		{ at(1, 3, 3), at(2, 0, 0) },
		{ at(3, 3, 4), at(90, 6, 7) }
	)
	local manaAtKill = events(log, "Mana", function(e)
		return e.unit == 1 and e.tick == 1
	end)
	Check.equal(manaAtKill[#manaAtKill].mana, 25, "10 for the attack + 15 for the takedown")
	-- Ability crits: Assassin spells can crit (155%), an ally's cannot.
	local function striker(id: number, traits: { string }): Types.ChampionDef
		return with(id, traits, {
			ad = { 0, 0, 0 },
			mana = { start = 10, max = 10 },
			ability = {
				name = "Stab",
				trigger = "Mana",
				castTicks = 1,
				effects = {
					{ type = "Damage", target = { kind = "CurrentTarget" }, damageType = "True", amount = 100 },
				},
			},
		})
	end
	log = run({ striker(1, { "Assassin" }), striker(2, { "Assassin" }), striker(3, {}), sponge }, {
		at(1, 2, 3),
		at(2, 3, 3),
		at(3, 4, 3),
	}, { at(90, 2, 4), at(90, 3, 4), at(90, 4, 4) })
	local critSeen, plainSeen, allyCrit = false, false, false
	for _, e in log.events do
		if e.t == "Damage" and e.cause == "Spell" and e.tick < 900 then
			if e.source == 3 and e.crit then
				allyCrit = true
			elseif e.source == 1 and e.crit then
				critSeen = true
				Check.equal(e.amount, 155, "an Assassin's spell crit deals 155%")
			elseif e.source == 1 then
				plainSeen = true
			end
		end
	end
	Check.truthy(critSeen and plainSeen, "Assassin spells sometimes crit")
	Check.truthy(not allyCrit, "a non-Assassin's spells never crit")
end
