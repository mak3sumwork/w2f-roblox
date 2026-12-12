--!strict
-- R5 primitives, one small hand-made fight each (never the production roster).
local Check = require("./check")
local CombatLog = require("../src/Shared/Engine/CombatLog")
local CombatSimulator = require("../src/Shared/Engine/CombatSimulator")
local Damage = require("../src/Shared/Engine/Damage")
local Fixtures = require("./fixtures")
local Hex = require("../src/Shared/Engine/Hex")
local Statuses = require("../src/Shared/Engine/Statuses")
local Types = require("../src/Shared/Engine/Types")

local at = Fixtures.at

local function run(
	defs: { Types.ChampionDef },
	a: { Types.Placement },
	b: { Types.Placement },
	seed: number?
): Types.CombatLog
	local log = CombatSimulator.Simulate(Fixtures.setup(Fixtures.library(defs), a, b, seed))
	local errors = CombatLog.Validate(log)
	Check.equal(#errors, 0, `log replays cleanly ({errors[1] or "ok"})`)
	return log
end

local function prepare(defs: { Types.ChampionDef }, a: { Types.Placement }, b: { Types.Placement }): Types.Sim
	return CombatSimulator.Prepare(Fixtures.setup(Fixtures.library(defs), a, b)).sim
end

local function ability(name: string, effects: { any }, extra: { [string]: any }?): Types.Ability
	local out: { [string]: any } = { name = name, trigger = "Mana", castTicks = 15, effects = effects }
	for k, v in extra or {} do
		out[k] = v
	end
	return out :: any
end

-- A caster that casts on tick 1 (full mana).
local function caster(id: number, a: Types.Ability, overrides: { [string]: any }?): Types.ChampionDef
	local o: { [string]: any } = { mana = { start = 100, max = 100 }, ability = a }
	for k, v in overrides or {} do
		o[k] = v
	end
	return Fixtures.champion(id, o)
end

local function eventsOf(log: Types.CombatLog, t: string, pred: ((Types.Event) -> boolean)?): { Types.Event }
	local out = {}
	for _, e in log.events do
		if e.t == t and (pred == nil or pred(e)) then
			table.insert(out, e)
		end
	end
	return out
end

local dummy = Fixtures.champion(90, { ad = { 1, 1, 1 }, attackSpeed = 10 })
local frail = Fixtures.champion(91, { hp = { 100, 100, 100 }, ad = { 1, 1, 1 }, attackSpeed = 10 })

return function()
	-- Hex rays and cones.
	local ray = Hex.Ray(3, 1, 3, 3, 3)
	Check.equal(ray[2].x == 3 and ray[2].y == 3, true, "a ray passes through its target at step = distance")
	local behind = Hex.Behind(2, 3, 3, 3)
	Check.equal(behind.x == 4 and behind.y == 3, true, "behind a target along a row is the next hex of that row")
	Check.equal(#Hex.Cone(3, 3, 3, 4, 2), 4, "a cone 2 long covers 1 + 3 hexes")
	Check.equal(#Hex.Cone(3, 3, 3, 4, 1), 1, "a cone 1 long is the hex toward the target")

	-- Dash + a buff that lasts 3 attacks.
	local dasher = caster(
		1,
		ability("Dash", {
			{ type = "Damage", target = { kind = "CurrentTarget" }, damageType = "Physical", amount = 10 },
			{ type = "Dash", target = { kind = "CurrentTarget" } },
			{ type = "Status", target = { kind = "Self" }, status = "AttackSpeed", amount = 50, attacks = 3 },
		})
	)
	local sim = prepare({ dasher, dummy }, { at(1, 2, 3) }, { at(90, 3, 3) })
	CombatSimulator.Step(sim)
	local d = sim.units[1]
	Check.equal(d.x == 4 and d.y == 3, true, "Dash lands on the hex behind the target")
	Check.equal(Statuses.Has(d, "AttackSpeed"), true, "the attack speed buff is on")
	local attacks = 0
	while attacks < 3 and sim.tick < 300 do
		local before = d.attackCount
		CombatSimulator.Step(sim)
		attacks += d.attackCount - before
	end
	Check.equal(Statuses.Has(d, "AttackSpeed"), false, "...and ends after 3 attacks")
	local blocked = prepare({ dasher, dummy }, { at(1, 2, 3) }, { at(90, 3, 3), at(90, 4, 3) })
	CombatSimulator.Step(blocked)
	local b1 = blocked.units[1]
	Check.equal(Hex.Distance(b1.x, b1.y, 4, 3), 1, "a taken hex behind: the nearest free hex instead")

	-- Pierce line with growth: each enemy further along takes 25% more than the one before.
	local archer = caster(
		2,
		ability("Pierce", {
			{ type = "Damage", target = { kind = "PierceLine" }, damageType = "Physical", amount = 100, growth = 25 },
		}),
		{ range = 4 }
	)
	local line = Hex.Ray(3, 0, 3, 2, 5)
	local log = run({ archer, dummy }, { at(2, 3, 0) }, {
		at(90, line[2].x, line[2].y),
		at(90, line[3].x, line[3].y),
		at(90, line[4].x, line[4].y),
	})
	local spells = eventsOf(log, "Damage", function(e)
		return e.cause == "Spell" and e.tick == 1
	end)
	Check.equal(#spells, 3, "the arrow hits the target and both enemies behind it")
	Check.equal(spells[1].amount .. "/" .. spells[2].amount .. "/" .. spells[3].amount, "100/125/156", "+25% per enemy")

	-- Cone 2 long: the target, and the three hexes behind it; nothing else.
	local slasher = caster(
		3,
		ability("Cone", {
			{ type = "Damage", target = { kind = "Cone", radius = 2 }, damageType = "True", amount = 10 },
		})
	)
	log = run({ slasher, dummy }, { at(3, 3, 3) }, { at(90, 3, 4), at(90, 2, 5), at(90, 5, 4) })
	local hit: { [number]: boolean } = {}
	for _, e in
		eventsOf(log, "Damage", function(ev)
			return ev.cause == "Spell" and ev.tick == 1
		end)
	do
		hit[e.target] = true
	end
	Check.equal(
		hit[2] == true and hit[3] == true and hit[4] == nil,
		true,
		"the cone hits the target and behind it, not the side"
	)

	-- Waves on the densest group: 3 waves, 12 ticks apart, +25% per wave in a row on the same enemy.
	local tide = caster(
		4,
		ability("Tide", {
			{
				type = "Damage",
				target = { kind = "DensestEnemyArea", radius = 1 },
				damageType = "True",
				amount = 100,
				waves = 3,
				waveInterval = 12,
				waveBonus = 25,
			},
		}),
		{ range = 9 }
	)
	log = run({ tide, dummy }, { at(4, 3, 0) }, { at(90, 3, 6), at(90, 4, 6), at(90, 3, 7), at(90, 0, 4) })
	local areas = eventsOf(log, "Area", function(e)
		return e.tick <= 25
	end)
	Check.equal(#areas, 3, "three waves")
	Check.equal(areas[2].tick - areas[1].tick, 12, "waves land 12 ticks apart")
	local onTwo = eventsOf(log, "Damage", function(e)
		return e.cause == "Spell" and e.target == 2 and e.tick <= 25
	end)
	Check.equal(
		onTwo[1].amount .. "/" .. onTwo[2].amount .. "/" .. onTwo[3].amount,
		"100/125/150",
		"+25% per wave in a row"
	)
	Check.equal(#eventsOf(log, "Damage", function(e)
		return e.cause == "Spell" and e.target == 5 and e.tick <= 25
	end), 0, "the lone enemy is not in the densest group")

	-- Tether to the ally that dealt the most damage: 30% of what it takes goes to the tether's source.
	local guard = caster(
		5,
		ability("Tether", {
			{ type = "Status", target = { kind = "TopDamageAlly" }, status = "Tether", amount = 30, duration = 150 },
		}),
		{ mana = { start = 0, max = 10 }, range = 9, ad = { 1, 1, 1 } }
	)
	local carry = Fixtures.champion(6, { ad = { 80, 80, 80 } })
	local quiet = Fixtures.champion(7, { ad = { 1, 1, 1 }, attackSpeed = 10 })
	local hitter = Fixtures.champion(8, { ad = { 100, 100, 100 } })
	log = run({ guard, carry, quiet, hitter }, { at(5, 3, 0), at(6, 2, 3), at(7, 4, 3) }, { at(8, 2, 4) })
	local tether = eventsOf(log, "Status", function(e)
		return e.status == "Tether"
	end)[1]
	Check.equal(tether and tether.target, 2, "the tether goes to the ally that dealt the most damage")
	local shared = eventsOf(log, "Damage", function(e)
		return e.cause == "Tether"
	end)
	Check.equal(
		#shared > 0 and shared[1].target == 1 and shared[1].amount == 30,
		true,
		"30 of a 100 hit goes to the guard"
	)

	-- Blink to the lowest-Health enemy and recast on kill (2 extra casts): three kills on tick 1.
	local culler = caster(
		9,
		ability("Cull", {
			{ type = "Blink", target = { kind = "LowestHpEnemy" } },
			{ type = "Damage", target = { kind = "CurrentTarget" }, damageType = "True", amount = 500 },
		}, { recastOnKill = 2 })
	)
	log = run({ culler, frail, dummy }, { at(9, 3, 0) }, { at(91, 0, 7), at(91, 6, 7), at(91, 3, 5), at(91, 0, 5) })
	Check.equal(#eventsOf(log, "SpellCast", function(e)
		return e.tick == 1
	end), 3, "a kill recasts, at most 2 extra times")
	Check.equal(#eventsOf(log, "Death", function(e)
		return e.tick == 1
	end), 3, "three kills on tick 1")
	Check.equal(#eventsOf(log, "Dash", function(e)
		return e.tick == 1
	end), 3, "each cast blinks next to its target")

	-- Steal: a permanent share of the target's AD and Armor moves to the caster.
	local thief = caster(
		10,
		ability("Rend", {
			{ type = "Steal", target = { kind = "CurrentTarget" }, amount = 20, stats = { "AttackDamage", "Armor" } },
		})
	)
	local victim = Fixtures.champion(11, { ad = { 100, 100, 100 }, armor = 50 })
	sim = prepare({ thief, victim }, { at(10, 3, 3) }, { at(11, 3, 4) })
	CombatSimulator.Step(sim)
	Check.equal(sim.units[2].ad .. "/" .. sim.units[2].armor, "80/40", "the target loses 20% AD and Armor")
	Check.equal(sim.units[1].ad .. "/" .. sim.units[1].armor, "70/10", "the caster gains them")

	-- onKill: the second effect runs only if the first killed.
	local reaper = caster(
		12,
		ability("Slash", {
			{ type = "Damage", target = { kind = "CurrentTarget" }, damageType = "True", amount = 150 },
			{ type = "Status", target = { kind = "Self" }, status = "Untargetable", duration = 45, onKill = true },
		})
	)
	log = run({ reaper, frail, dummy }, { at(12, 3, 3) }, { at(91, 3, 4), at(90, 5, 6) })
	Check.equal(#eventsOf(log, "Status", function(e)
		return e.status == "Untargetable" and e.tick == 1
	end), 1, "a kill makes the caster untargetable")
	log = run({ reaper, dummy }, { at(12, 3, 3) }, { at(90, 3, 4) })
	Check.equal(#eventsOf(log, "Status", function(e)
		return e.status == "Untargetable" and e.tick == 1
	end), 0, "no kill on the first cast: no untargetable then")

	-- Revive: down (not dead) for reviveTicks, then up with a share of max Health; the second death is final.
	local bones = Fixtures.champion(13, { passive = { revivePercent = 50, reviveTicks = 60 }, hp = { 400, 400, 400 } })
	local smasher = Fixtures.champion(14, { ad = { 150, 150, 150 } })
	log = run({ bones, smasher }, { at(13, 3, 3) }, { at(14, 3, 4) })
	local down = eventsOf(log, "Passive", function(e)
		return e.name == "Revive"
	end)[1]
	local up = eventsOf(log, "Revive")[1]
	Check.equal(down ~= nil and up ~= nil and up.tick - down.tick == 60, true, "gets up 60 ticks after going down")
	Check.equal(up and up.hp, 200, "with 50% of max Health")
	Check.equal(#eventsOf(log, "Death"), 1, "dies for real only once")
	Check.equal(log.winner, "B", "the fight goes on until the real death")

	-- DoT jump: the poison starts again, fresh, on the nearest ally of the holder that died.
	local plague = caster(
		15,
		ability("Plague", {
			{
				type = "DoT",
				target = { kind = "CurrentTarget" },
				damageType = "True",
				amount = 300,
				duration = 90,
				visual = "Poison",
				jumps = true,
			},
		}),
		{ range = 9 }
	)
	log = run({ plague, frail, dummy }, { at(15, 3, 0) }, { at(91, 3, 4), at(90, 4, 6), at(90, 0, 7) })
	local dots = eventsOf(log, "Dot")
	Check.equal(
		#dots >= 2 and dots[2].target == 3 and dots[2].total == 300,
		true,
		"the plague jumps to the nearest ally"
	)

	-- Overheal becomes a shield; noHeal blocks healing.
	sim = Fixtures.sim({ { def = dummy, side = "A", x = 0, y = 0 }, { def = dummy, side = "A", x = 1, y = 0 } })
	local healer, patient = sim.units[1], sim.units[2]
	patient.hp -= 40
	local healed, overheal = Damage.Heal(sim, healer, patient, 100)
	Check.equal(healed .. "/" .. overheal, "40/60", "a heal reports what it had left past max Health")
	patient.mods.noHeal = true
	patient.hp -= 40
	Check.equal(Damage.Heal(sim, healer, patient, 100), 0, "noHeal: never healed")
	local fern = caster(
		16,
		ability("Bloom", {
			{ type = "Heal", target = { kind = "Self" }, amount = 100, overhealShield = 120 },
		})
	)
	log = run({ fern, dummy }, { at(16, 3, 3) }, { at(90, 3, 4) })
	local overShield = eventsOf(log, "Shield")[1]
	Check.equal(
		overShield and overShield.amount .. "/" .. (overShield.expires - overShield.tick),
		"100/120",
		"full Health: all of it becomes a shield"
	)

	-- A shell shield from the start that attacks refill, never past its starting size.
	local shell = Fixtures.champion(17, { passive = { startShieldPercent = 40, attackShieldPercent = 3 } })
	sim = prepare({ shell, dummy }, { at(17, 3, 3) }, { at(90, 3, 4) })
	Check.equal(
		#sim.units[1].shields == 1 and sim.units[1].shields[1].amount == 400,
		true,
		"starts with 40% of max Health as a shield"
	)
	sim.units[1].shields[1].amount = 390
	CombatSimulator.Step(sim)
	local chip = 0
	for _, e in sim.events do
		if e.t == "Damage" and e.target == 1 then
			chip += e.absorbed
		end
	end
	Check.equal(sim.units[1].shields[1].amount + chip, 400, "an attack refills it up to its starting size")

	-- Rockets: after N attacks every attack fires rockets at random enemies instead.
	local gunner =
		Fixtures.champion(18, { passive = { rocketAfter = 2, rocketCount = 3, rocketDamage = 20 }, range = 9 })
	log = run({ gunner, dummy }, { at(18, 3, 0) }, { at(90, 3, 7), at(90, 0, 7) })
	Check.equal(#eventsOf(log, "Passive", function(e)
		return e.name == "Rockets"
	end), 1, "the form switch is logged once")
	local rocketsFired = eventsOf(log, "Damage", function(e)
		return e.cause == "Rocket"
	end)
	local thirdAttack = eventsOf(log, "Attack", function(e)
		return e.unit == 1
	end)[3]
	Check.equal(#eventsOf(log, "Damage", function(e)
		return e.cause == "Rocket" and e.tick == thirdAttack.tick
	end), 3, "the third attack fires 3 rockets")
	Check.equal(rocketsFired[1].tick, thirdAttack.tick, "no rockets before the switch")

	-- Taunt: enemies around must attack the taunter. Burst: the shield bursts for its damage + what it absorbed.
	local aegis = caster(
		19,
		ability("Aegis", {
			{
				type = "Shield",
				target = { kind = "Self" },
				amount = 100,
				duration = 60,
				burstDamage = 50,
				burstRadius = 2,
				burstType = "True",
			},
			{ type = "Status", target = { kind = "EnemiesWithin", radius = 2 }, status = "Taunt", duration = 60 },
		}),
		{ hp = { 5000, 5000, 5000 } }
	)
	local bystander = Fixtures.champion(20, { hp = { 5000, 5000, 5000 } })
	local bruiser = Fixtures.champion(21, { ad = { 30, 30, 30 } })
	log = run({ aegis, bystander, bruiser }, { at(19, 2, 3), at(20, 4, 3) }, { at(21, 4, 4) })
	local early = eventsOf(log, "Attack", function(e)
		return e.unit == 3 and e.tick > 1 and e.tick < 60
	end)
	local allOnTaunter = #early > 0
	for _, e in early do
		if e.target ~= 1 then
			allOnTaunter = false
		end
	end
	Check.equal(allOnTaunter, true, "a taunted enemy attacks the taunter")
	local burst = eventsOf(log, "Damage", function(e)
		return e.cause == "Burst"
	end)[1]
	local absorbed = 0
	for _, e in
		eventsOf(log, "Damage", function(ev)
			return ev.target == 1 and ev.tick <= (burst and burst.tick or 0)
		end)
	do
		absorbed += e.absorbed
	end
	Check.equal(burst and burst.amount, 50 + absorbed, "the burst deals its damage plus everything the shield absorbed")

	-- Two burst shields that break each other (each burst lands on the other's shield) still resolve cleanly.
	log = run({ aegis }, { at(19, 3, 3) }, { at(19, 3, 4) })
	Check.equal(#eventsOf(log, "Area") >= 2, true, "both shields burst")

	-- Cast on death.
	local martyr = caster(
		22,
		ability("Last Word", {
			{ type = "Damage", target = { kind = "CurrentTarget" }, damageType = "True", amount = 77 },
		}),
		{ mana = { start = 0, max = 1000 }, hp = { 100, 100, 100 }, passive = { castOnDeath = true } }
	)
	log = run({ martyr, smasher }, { at(22, 3, 3) }, { at(14, 3, 4) })
	local death = eventsOf(log, "Death")[1]
	local last = eventsOf(log, "SpellCast")[1]
	Check.equal(last ~= nil and last.tick == death.tick, true, "casts the moment it dies")

	-- A stun that grows with the damage the caster dealt its target in the last 5 s (+1 s per 400, at most 3 s).
	local chrono = caster(
		23,
		ability("Stun", {
			{ type = "Damage", target = { kind = "CurrentTarget" }, damageType = "True", amount = 850 },
			{
				type = "Status",
				target = { kind = "CurrentTarget" },
				status = "Stun",
				duration = 30,
				stepDamage = 400,
				stepDuration = 30,
				maxDuration = 90,
			},
			{
				type = "Status",
				target = { kind = "AroundTarget" },
				status = "Stun",
				duration = 30,
				stepDamage = 400,
				stepDuration = 30,
				maxDuration = 90,
				durationPercent = 60,
			},
		})
	)
	log = run({ chrono, dummy }, { at(23, 3, 3) }, { at(90, 3, 4), at(90, 2, 4) })
	local stuns = eventsOf(log, "Status", function(e)
		return e.status == "Stun" and e.tick == 1
	end)
	Check.equal(stuns[1].duration .. "/" .. stuns[2].duration, "90/54", "850 damage: 1 s + 2 s = 3 s; adjacent 60%")

	-- Opening leap: behind the farthest enemy on tick 1, untargetable for a while.
	local diver = Fixtures.champion(24, { passive = { openingLeap = true, openingUntargetableTicks = 45 } })
	log = run({ diver, dummy }, { at(24, 3, 0) }, { at(90, 3, 4), at(90, 3, 7) })
	local leap = eventsOf(log, "Dash")[1]
	Check.equal(leap and leap.tick, 1, "leaps on tick 1")
	Check.equal(#eventsOf(log, "Attack", function(e)
		return e.target == 1 and e.tick < 46
	end), 0, "nobody attacks it while it is untargetable")

	-- Rally recast at 50% strength.
	local sun = caster(
		25,
		ability("Sun Shield", {
			{ type = "Shield", target = { kind = "Self" }, amount = 200, duration = 60 },
		}),
		{
			mana = { start = 0, max = 1000 },
			hp = { 1000, 1000, 1000 },
			passive = { rallyStep = 25, rallyMax = 3, rallyRecast = 50 },
		}
	)
	log = run({ sun, smasher }, { at(25, 3, 3) }, { at(14, 3, 4) })
	local recastShield = eventsOf(log, "Shield")[1]
	Check.equal(recastShield and recastShield.amount, 100, "a rally recasts the ability at 50%")
end
