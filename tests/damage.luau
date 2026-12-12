--!strict
local Check = require("./check")
local Damage = require("../src/Shared/Engine/Damage")
local Fixtures = require("./fixtures")
local Statuses = require("../src/Shared/Engine/Statuses")

local function pair(overrides: { [string]: any }?)
	local def = Fixtures.champion(1, overrides)
	local sim = Fixtures.sim({
		{ def = def, side = "A", x = 0, y = 0 },
		{ def = def, side = "B", x = 1, y = 0 },
	})
	return sim, sim.units[1], sim.units[2]
end

return function()
	local sim, a, b = pair({ hp = { 1000, 1000, 1000 }, armor = 100, mr = 100 })
	Check.equal(Damage.Deal(sim, a, b, 100, "Physical", "Attack"), 50, "100 armor halves physical damage")
	Check.equal(b.hp, 950, "Health after physical hit")
	Check.equal(Damage.Deal(sim, a, b, 100, "Magic", "Spell"), 50, "100 magic resist halves magic damage")
	Check.equal(Damage.Deal(sim, a, b, 100, "True", "Spell"), 100, "true damage ignores resists")
	Check.equal(b.hp, 800, "Health after all three")
	Check.equal(Damage.Deal(sim, a, b, 1, "Physical", "Attack"), 1, "damage never drops below 1")
	Check.equal(Damage.Deal(sim, a, b, 0, "True", "Spell"), 0, "0 damage does nothing")
	Check.equal(b.lastHitBy, 1, "lastHitBy remembers the attacker")
	Check.equal(#sim.events, 4, "one Damage event per hit that landed")
	Check.equal(sim.events[1].t, "Damage", "event type")
	Check.equal(sim.events[1].hp, 950, "event carries Health afterwards")

	sim, a, b = pair({ hp = { 100, 100, 100 } })
	Check.equal(Damage.Deal(sim, a, b, 500, "True", "Attack"), 100, "overkill is capped at the Health that was there")
	Check.equal(b.hp, 0, "Health bottoms out at 0")
	Check.equal(Damage.Deal(sim, a, b, 50, "True", "Attack"), 0, "a unit at 0 Health takes nothing more")
	Check.equal(#sim.events, 1, "no event for hits on a unit at 0 Health")

	-- Shields absorb before Health, oldest first.
	sim, a, b = pair({ hp = { 1000, 1000, 1000 } })
	Damage.GrantShield(sim, a, b, 30, 100)
	Damage.GrantShield(sim, a, b, 50, 200)
	Check.equal(Damage.Deal(sim, a, b, 20, "True", "Spell"), 0, "a shield soaks a small hit")
	Check.equal(b.hp, 1000, "Health untouched")
	Check.equal(b.shields[1].amount, 10, "first shield has 10 left")
	local lost = Damage.Deal(sim, a, b, 70, "True", "Spell")
	Check.equal(lost, 10, "10 gets through 10 + 50 of shield")
	Check.equal(#b.shields, 0, "both shields are used up")
	local damageEvent = sim.events[#sim.events]
	Check.equal(damageEvent.absorbed, 60, "event reports what shields absorbed")
	Check.equal(damageEvent.amount, 10, "event reports Health lost")

	Damage.GrantShield(sim, a, b, 40, 50)
	Damage.GrantShield(sim, a, b, 40, 150)
	sim.tick = 50
	Damage.ExpireShields(sim, b)
	Check.equal(#b.shields, 1, "shield expires at its tick")
	Check.equal(b.shields[1].expires, 150, "the later shield stays")
	Damage.GrantShield(sim, a, b, 0, 999)
	Check.equal(#b.shields, 1, "a 0 shield is not added")

	-- Mana.
	sim, a, b = pair({ mana = { start = 0, max = 50 } })
	Damage.GainMana(sim, a, 10)
	Check.equal(a.mana, 10, "gain mana")
	Damage.GainMana(sim, a, 100)
	Check.equal(a.mana, 50, "mana is capped at max")
	local before = #sim.events
	Damage.GainMana(sim, a, 5)
	Check.equal(#sim.events, before, "no event when mana did not change")
	sim.overtime = true
	b.mana = 0
	Damage.GainMana(sim, b, 5)
	Check.equal(b.mana, 5, "overtime does not multiply mana gains (only regeneration, which runs on a timer)")
	sim.overtime = false
	local noMana = Fixtures.sim({ { def = Fixtures.champion(2), side = "A", x = 0, y = 0 } }).units[1]
	Damage.GainMana(sim, noMana, 50)
	Check.equal(noMana.mana, 0, "a unit with no mana gains none")

	-- Mana from damage: pooled over the tick, paid at the end of the resolve phase, capped per tick.
	sim, a, b = pair({ hp = { 1000, 1000, 1000 }, mana = { start = 0, max = 100 } })
	Damage.Deal(sim, a, b, 100, "True", "Attack")
	Check.equal(b.mana, 0, "mana from damage is not paid during the hits")
	Check.equal(b.damageTaken, 100, "the tick's pre-mitigation damage is pooled")
	Damage.ApplyDamageMana(sim)
	Check.equal(b.mana, 10, "1 mana per 10 damage taken")
	Check.equal(b.damageTaken, 0, "the pool empties every tick")
	local armored = pair({ hp = { 1000, 1000, 1000 }, mana = { start = 0, max = 100 }, armor = 100 })
	local target = armored.units[2]
	Damage.Deal(armored, armored.units[1], target, 100, "Physical", "Attack")
	Damage.ApplyDamageMana(armored)
	Check.equal(target.mana, 10, "mana uses pre-mitigation damage")
	sim, a, b = pair({ hp = { 5000, 5000, 5000 }, mana = { start = 0, max = 100 } })
	Damage.Deal(sim, a, b, 150, "True", "Attack")
	Damage.Deal(sim, a, b, 199, "True", "Spell")
	Damage.ApplyDamageMana(sim)
	Check.equal(b.mana, 20, "at most 20 mana from damage per tick (349 damage would give 34)")
	Damage.Deal(sim, a, b, 19, "True", "Attack")
	Damage.Deal(sim, a, b, 9, "True", "Attack")
	Damage.ApplyDamageMana(sim)
	Check.equal(b.mana, 22, "hits are summed before dividing: 19 + 9 = 28 gives 2")
	b.castUntil = 10
	Damage.Deal(sim, a, b, 100, "True", "Attack")
	Damage.ApplyDamageMana(sim)
	Check.equal(b.mana, 22, "no mana from damage while locked in a cast")
	Check.equal(b.damageTaken, 0, "...and the damage is not saved for later")
	local noManaPair = pair({ hp = { 1000, 1000, 1000 } })
	Damage.Deal(noManaPair, noManaPair.units[1], noManaPair.units[2], 100, "True", "Attack")
	Check.equal(noManaPair.units[2].damageTaken, 0, "units without mana pool nothing")

	-- Sudden death: every hit grows +10% per whole second of overtime.
	sim, a, b = pair({ hp = { 5000, 5000, 5000 }, mana = { start = 0, max = 1000 } })
	sim.overtime = true
	sim.tick = 900
	Check.equal(Damage.SuddenDeathRamp(sim), 0, "no ramp on the first tick of overtime")
	sim.tick = 929
	Check.equal(Damage.SuddenDeathRamp(sim), 0, "no ramp before a whole second")
	sim.tick = 930
	Check.equal(Damage.SuddenDeathRamp(sim), 10, "+10% after 1 s")
	sim.tick = 1200
	Check.equal(Damage.SuddenDeathRamp(sim), 100, "hits are doubled after 10 s")
	Check.equal(Damage.Deal(sim, a, b, 100, "True", "Attack"), 200, "a 100 hit lands for 200 after 10 s of overtime")
	Check.equal(b.damageTaken, 200, "the ramp counts toward mana from damage (it is pre-mitigation)")
	sim.overtime = false
	Check.equal(Damage.SuddenDeathRamp(sim), 0, "no ramp in regulation")
	sim.overtime = true
	sim.tick = 1200
	local armoredLate = pair({ hp = { 5000, 5000, 5000 }, armor = 100 })
	armoredLate.overtime, armoredLate.tick = true, 1200
	Check.equal(
		Damage.Deal(armoredLate, armoredLate.units[1], armoredLate.units[2], 100, "Physical", "Attack"),
		100,
		"the ramp applies before armor: 100 -> 200 -> 100 after 100 armor"
	)

	-- Sudden death: heals and shields received in overtime are cut by 50%.
	b.hp = 1000
	Check.equal(Damage.Heal(sim, a, b, 100), 50, "an overtime heal restores half")
	Statuses.Apply(b, "Wound", 50, 99999, 1, "w")
	Check.equal(Damage.Heal(sim, a, b, 100), 25, "the cut comes before Wound: 100 -> 50 -> 25")
	Damage.GrantShield(sim, a, b, 120, 99999)
	Check.equal(b.shields[1].amount, 60, "an overtime shield is half as strong")
	Check.equal(sim.events[#sim.events].amount, 60, "the Shield event reports the cut amount")
	Damage.GrantShield(sim, a, b, 1, 99999)
	Check.equal(#b.shields, 1, "a shield cut to 0 is not added")

	-- Healing.
	sim, a, b = pair({ hp = { 1000, 1000, 1000 } })
	b.hp = 400
	Check.equal(Damage.Heal(sim, a, b, 100), 100, "heal restores Health")
	Check.equal(b.hp, 500, "Health after heal")
	Check.equal(Damage.Heal(sim, a, b, 9999), 500, "heal is capped at max Health")
	Check.equal(Damage.Heal(sim, a, b, 100), 0, "healing a full unit does nothing")
	b.hp = 100
	Statuses.Apply(b, "Wound", 33, 999, 1, "w")
	Check.equal(Damage.Heal(sim, a, b, 100), 67, "Wound cuts healing by 33%")
	Statuses.Apply(b, "Wound", 100, 999, 1, "w2")
	Check.equal(Damage.Heal(sim, a, b, 100), 0, "Wound 100 stops healing")
	b.hp = 0
	Check.equal(Damage.Heal(sim, a, b, 100), 0, "the dead cannot be healed")
end
