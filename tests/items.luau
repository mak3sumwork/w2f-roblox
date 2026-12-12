--!strict
-- The 8 MVP items in fights (and component stats). Items come from Data.items, champions are fixtures.
local Check = require("./check")
local CombatLog = require("../src/Shared/Engine/CombatLog")
local CombatSimulator = require("../src/Shared/Engine/CombatSimulator")
local Damage = require("../src/Shared/Engine/Damage")
local Data = require("../src/Shared/Data")
local Fixtures = require("./fixtures")
local Items = require("../src/Shared/Engine/Items")
local Statuses = require("../src/Shared/Engine/Statuses")
local Types = require("../src/Shared/Engine/Types")
local Unit = require("../src/Shared/Engine/Unit")

local function at(champion: number, x: number, y: number, items: { number }?): Types.Placement
	local p = Fixtures.at(champion, x, y)
	p.items = items
	return p
end

local function setup(defs: { Types.ChampionDef }, a: { Types.Placement }, b: { Types.Placement }): Types.Setup
	local s = Fixtures.setup(Fixtures.library(defs), a, b)
	s.traits = Data.traits
	s.items = Data.items
	return s
end

local function run(defs: { Types.ChampionDef }, a: { Types.Placement }, b: { Types.Placement }): Types.CombatLog
	local log = CombatSimulator.Simulate(setup(defs, a, b))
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

local brute = Fixtures.champion(1)
local caster = Fixtures.champion(2, {
	mana = { start = 0, max = 50 },
	ability = {
		name = "Bolt",
		trigger = "Mana",
		castTicks = 15,
		effects = { { type = "Damage", target = { kind = "CurrentTarget" }, damageType = "Magic", amount = 100 } },
	},
})
local sponge = Fixtures.champion(90, { hp = { 100000, 100000, 100000 }, ad = { 0, 0, 0 } })
local SAYONA, FISHTANK, SOULS_SWORD, FULL_KIT, RAMPART, TWIN, OVERCHARGER, HEART = 11, 20, 25, 29, 35, 36, 40, 45

return function()
	-- An item's mods: its stats plus its effects.
	local souls = Items.Mods(Data.items[SOULS_SWORD])
	Check.equal(souls.attackDamage, 30, "Soul's Sword: +30 AD")
	Check.equal(souls.damagePerEnemyDeath, 6, "...and its effect")
	Check.equal(Items.Mods(Data.items[3]).attackDamage, 15, "a component is its stats")

	-- Stats are baked before the fight; several items add up.
	local prepared = CombatSimulator.Prepare(setup({ brute, caster, sponge }, {
		at(1, 0, 3, { SOULS_SWORD, RAMPART, TWIN }),
		at(2, 1, 3, { OVERCHARGER, 7 }),
	}, { at(90, 3, 7) }))
	local carrier, mage = prepared.sim.units[1], prepared.sim.units[2]
	Check.equal(carrier.ad, 80, "50 AD + 30")
	Check.equal(carrier.baseAd, 50, "the star's AD is kept for ability scaling")
	Check.equal(carrier.maxHp, 1180, "1000 + 180 Health")
	Check.equal(carrier.hp, 1180, "starts full")
	Check.equal(carrier.armor, 20, "+20 Armor")
	Check.equal(Unit.AttackInterval(carrier, false), 3000 // 124, "+24% Attack Speed")
	Check.equal(mage.ap, 124, "Overcharger: 100 + 24 AP")
	Check.equal(mage.manaMax, 70, "Overcharger: max mana 50 + 20")
	Check.equal(mage.critChance, 15, "Selini's Gloves: +15% crit")
	prepared = CombatSimulator.Prepare(setup({ brute, sponge }, { at(1, 0, 3, { OVERCHARGER }) }, { at(90, 3, 7) }))
	Check.equal(prepared.sim.units[1].manaMax, 0, "a unit that never casts gains no max mana")

	-- Sayona's Casket: every ally in the wearer's row (itself too) gains +2 mana per second and +20 MR.
	local manaUnit = Fixtures.champion(3, { mana = { start = 0, max = 1000 } })
	prepared = CombatSimulator.Prepare(setup({ manaUnit, sponge }, {
		at(3, 2, 3, { SAYONA }),
		at(3, 4, 3),
		at(3, 4, 2),
	}, { at(90, 3, 7), at(3, 0, 6, { SAYONA }) }))
	local holder, rowAlly, otherRow, enemy = table.unpack(prepared.sim.units, 1, 4)
	Check.equal(holder.mr, 40, "the wearer: 20 from the item + 20 from its own aura")
	Check.equal(holder.manaRegen, 4, "...and 2 + 2 mana per second")
	Check.equal(rowAlly.mr, 20, "an ally in the row: +20 MR")
	Check.equal(rowAlly.manaRegen, 2, "...+2 mana per second")
	Check.equal(otherRow.mr, 0, "an ally in another row: nothing")
	Check.equal(otherRow.manaRegen, 0, "...no regeneration")
	Check.equal(enemy.mr, 0, "the aura never reaches the enemy")
	-- Regeneration: 2 per second = 1 every 15 ticks; x4 in overtime; nothing while casting.
	for _, u in prepared.sim.units do
		Statuses.Apply(u, "Root", 0, 99999, u.id, "test")
	end
	for _ = 1, 30 do
		CombatSimulator.Step(prepared.sim)
	end
	Check.equal(rowAlly.mana, 2, "2 mana per second: 2 after 30 ticks")
	Check.equal(holder.mana, 4, "4 per second: 4 after 30 ticks")
	rowAlly.castUntil = 61
	for _ = 1, 30 do
		CombatSimulator.Step(prepared.sim)
	end
	Check.equal(rowAlly.mana, 2, "no regeneration while locked in a cast")
	prepared.sim.tick = 899
	rowAlly.mana = 0
	for _ = 1, 31 do
		CombatSimulator.Step(prepared.sim)
	end
	Check.truthy(prepared.sim.overtime, "in overtime")
	Check.equal(rowAlly.mana, 8, "overtime: 2 per second x4 = 8 a second")

	-- Fishtank: shields on the wearer are 40% stronger; each shield broken by damage gives 20 mana.
	prepared = CombatSimulator.Prepare(setup({ manaUnit, sponge }, { at(3, 0, 3, { FISHTANK }) }, { at(90, 3, 7) }))
	local tank, foe = prepared.sim.units[1], prepared.sim.units[2]
	Damage.GrantShield(prepared.sim, foe, tank, 100, 999)
	Check.equal(tank.shields[1].amount, 140, "a 100 shield holds 140")
	Damage.Deal(prepared.sim, foe, tank, 100, "True", "Spell")
	Check.equal(tank.mana, 0, "a dented shield gives nothing")
	Damage.Deal(prepared.sim, foe, tank, 100, "True", "Spell")
	Check.equal(tank.mana, 20, "a broken shield gives 20 mana at once")
	Damage.GrantShield(prepared.sim, foe, tank, 10, 999)
	Damage.GrantShield(prepared.sim, foe, tank, 10, 999)
	Damage.Deal(prepared.sim, foe, tank, 100, "True", "Spell")
	Check.equal(tank.mana, 60, "two shields broken by one hit: 40")

	-- Soul's Sword: 6% more damage for every enemy that died this fight.
	prepared = CombatSimulator.Prepare(setup({ brute, sponge }, { at(1, 0, 3, { SOULS_SWORD }) }, { at(90, 3, 7) }))
	local sword, target = prepared.sim.units[1], prepared.sim.units[2]
	Check.equal(Damage.Deal(prepared.sim, sword, target, 100, "True", "Attack"), 100, "no deaths yet: 100")
	prepared.sim.deaths.B = 3
	Check.equal(Damage.Deal(prepared.sim, sword, target, 100, "True", "Attack"), 118, "3 dead enemies: +18%")
	prepared.sim.deaths.A = 5
	Check.equal(
		Damage.Deal(prepared.sim, sword, target, 100, "True", "Attack"),
		118,
		"its own dead allies do not count"
	)
	local log = run({ brute, Fixtures.champion(4, { hp = { 60, 60, 60 }, ad = { 0, 0, 0 } }), sponge }, {
		at(1, 3, 3, { SOULS_SWORD }),
	}, { at(4, 3, 4), at(90, 2, 4) })
	local afterKill = events(log, "Damage", function(e)
		return e.source == 1 and e.target == 3 and e.cause == "Attack" and e.tick < 900
	end)
	Check.equal(afterKill[1].amount, 84, "after one kill its 80 AD hits for 84")

	-- Full Kit: abilities can crit; attacks and ability hits execute enemies left below 12% Health.
	prepared = CombatSimulator.Prepare(setup({ brute, sponge }, { at(1, 0, 3, { FULL_KIT }) }, { at(90, 3, 7) }))
	local killer, prey = prepared.sim.units[1], prepared.sim.units[2]
	prey.maxHp, prey.hp = 1000, 150
	Check.equal(Damage.Deal(prepared.sim, killer, prey, 20, "True", "Attack"), 20, "150 -> 130: above 12%")
	Check.equal(Damage.Deal(prepared.sim, killer, prey, 20, "True", "DoT"), 20, "a DoT never executes (110 left)")
	Check.equal(prey.hp, 110, "110 is below 12% but a DoT left it there")
	Check.equal(
		Damage.Deal(prepared.sim, killer, prey, 1, "True", "Spell"),
		110,
		"an ability hit leaves 109 < 120: executed (1 + 109)"
	)
	Check.equal(prey.hp, 0, "dead")
	local exec = prepared.sim.events[#prepared.sim.events]
	Check.equal(exec.cause, "Execute", "the execute is its own Damage event")
	Check.equal(exec.amount, 109, "for the Health that was left")
	local kitCaster = Fixtures.champion(5, {
		ad = { 0, 0, 0 },
		mana = { start = 10, max = 10 },
		ability = {
			name = "Stab",
			trigger = "Mana",
			castTicks = 1,
			effects = { { type = "Damage", target = { kind = "CurrentTarget" }, damageType = "True", amount = 100 } },
		},
	})
	log = run({ kitCaster, sponge }, { at(5, 3, 3, { FULL_KIT }) }, { at(90, 3, 4) })
	local stabs = events(log, "Damage", function(e)
		return e.cause == "Spell" and e.tick < 900
	end)
	local crits = 0
	for _, e in stabs do
		if e.crit then
			crits += 1
			Check.equal(e.amount, 140, "a spell crit deals +40%")
		end
	end
	Check.truthy(crits > 0 and crits < #stabs, `Full Kit spells crit sometimes ({crits} of {#stabs})`)

	-- Final Rampart: 20% less damage while another ally lives; the last one standing heals 25% and gains 60% AS once.
	prepared = CombatSimulator.Prepare(setup({ brute, sponge }, {
		at(1, 0, 3, { RAMPART }),
		at(1, 1, 3),
	}, { at(90, 3, 7) }))
	local wall, friend = prepared.sim.units[1], prepared.sim.units[2]
	Check.equal(Damage.Deal(prepared.sim, nil, wall, 100, "True", "Spell"), 80, "an ally lives: 20% less")
	friend.hp = 0
	Check.equal(Damage.Deal(prepared.sim, nil, wall, 100, "True", "Spell"), 100, "alone: full damage")
	-- The hammer kills the glass ally on its 3rd hit (tick 61) while a second enemy wears the wearer down.
	local glass = Fixtures.champion(6, { hp = { 700, 700, 700 }, ad = { 0, 0, 0 } })
	local hammer = Fixtures.champion(7, { ad = { 300, 300, 300 }, hp = { 100000, 100000, 100000 } })
	local biter = Fixtures.champion(8, { ad = { 100, 100, 100 }, hp = { 100000, 100000, 100000 } })
	log = run({ brute, glass, hammer, biter }, { at(1, 2, 2, { RAMPART }), at(6, 3, 3) }, { at(7, 3, 4), at(8, 2, 3) })
	local glassDeath = events(log, "Death", function(e)
		return e.unit == 2
	end)[1]
	local standHeal = events(log, "Heal", function(e)
		return e.target == 1 and e.tick == glassDeath.tick
	end)
	Check.equal(#standHeal, 1, "the last one standing heals once, the tick its ally died")
	local healed = standHeal[1]
	Check.truthy(healed.amount > 0 and healed.amount <= 295, `up to 25% of 1180 ({healed.amount})`)
	Check.equal(glassDeath.tick, 61, "the ally fell on the hammer's 3rd hit")
	local haste = events(log, "Status", function(e)
		return e.target == 1 and e.status == "AttackSpeed"
	end)
	Check.equal(#haste, 1, "+60% Attack Speed, once")
	Check.equal(haste[1].amount, 60, "60%")

	-- Twin Snipers: every 2nd attack a second bullet for 60%; every bullet Wounds 33% for 3 s.
	log = run({ brute, sponge }, { at(1, 3, 3, { TWIN }) }, { at(90, 3, 4) })
	local bullets = events(log, "Damage", function(e)
		return e.source == 1 and e.tick < 300
	end)
	Check.equal(bullets[1].cause, "Attack", "attack 1: one bullet")
	Check.equal(bullets[2].cause, "Attack", "attack 2...")
	Check.equal(bullets[3].cause, "TwinShot", "...fires a twin")
	Check.equal(bullets[3].tick, bullets[2].tick, "on the same tick")
	Check.equal(bullets[3].amount, 30, "60% of 50")
	Check.equal(bullets[4].cause, "Attack", "attack 3: one bullet")
	local wounds = events(log, "Status", function(e)
		return e.source == 1 and e.status == "Wound" and e.tick == bullets[2].tick
	end)
	Check.equal(#wounds, 2, "both bullets Wound")
	Check.equal(wounds[1].amount, 33, "-33% healing")
	Check.equal(wounds[1].duration, 90, "for 3 s")

	-- Overcharger: +40% ability damage on top of its 24 AP: 100 -> 124 -> 173.
	log = run({ caster, sponge }, { at(2, 3, 3, { OVERCHARGER }) }, { at(90, 3, 4) })
	local bolt = events(log, "Damage", function(e)
		return e.cause == "Spell"
	end)[1]
	Check.equal(bolt.amount, 173, "100 magic x 124 AP x 140%")

	-- Pulsing Heart: every 4 s heal 3% of max Health and hit every adjacent enemy for 3% of max Health (magic).
	local farSponge = Fixtures.champion(91, { hp = { 100000, 100000, 100000 }, ad = { 0, 0, 0 }, range = 9 })
	log = run({ brute, sponge, farSponge }, { at(1, 3, 3, { HEART }) }, { at(90, 3, 4), at(90, 4, 4), at(91, 6, 7) })
	Check.equal(log.units[1].maxHp, 1360, "1000 + 360 Health")
	local pulses = events(log, "Damage", function(e)
		return e.cause == "Pulse" and e.tick == 120
	end)
	Check.equal(#pulses, 2, "the first pulse at 4 s hits the 2 adjacent enemies (not the far one)")
	Check.equal(pulses[1].amount, 40, "3% of 1360")
	Check.equal(#events(log, "Damage", function(e)
		return e.cause == "Pulse" and e.tick == 240
	end), 2, "and again at 8 s")
end
