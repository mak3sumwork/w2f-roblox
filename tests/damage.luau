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
	Damage.ExpireShields(b, 50)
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
	Check.equal(b.mana, 20, "overtime mana gain is 4x")
	sim.overtime = false
	local noMana = Fixtures.sim({ { def = Fixtures.champion(2), side = "A", x = 0, y = 0 } }).units[1]
	Damage.GainMana(sim, noMana, 50)
	Check.equal(noMana.mana, 0, "a unit with no mana gains none")

	sim, a, b = pair({ hp = { 1000, 1000, 1000 }, mana = { start = 0, max = 100 } })
	Damage.Deal(sim, a, b, 100, "True", "Attack")
	Check.equal(b.mana, 10, "1 mana per 10 damage taken, before mitigation")
	local armored = pair({ hp = { 1000, 1000, 1000 }, mana = { start = 0, max = 100 }, armor = 100 })
	local target = armored.units[2]
	Damage.Deal(armored, armored.units[1], target, 100, "Physical", "Attack")
	Check.equal(target.mana, 10, "mana uses pre-mitigation damage")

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
