--!strict
-- The other 28 items (R7) in fights. Items come from Data.items, champions are fixtures.
local Check = require("./check")
local CombatLog = require("../src/Shared/Engine/CombatLog")
local CombatSimulator = require("../src/Shared/Engine/CombatSimulator")
local Control = require("../src/Shared/Engine/Control")
local Damage = require("../src/Shared/Engine/Damage")
local Data = require("../src/Shared/Data")
local Fixtures = require("./fixtures")
local Statuses = require("../src/Shared/Engine/Statuses")
local Types = require("../src/Shared/Engine/Types")
local Unit = require("../src/Shared/Engine/Unit")

local ID: { [string]: number } = {}
for _, id in Data.itemIds do
	ID[Data.items[id].name] = id
end

local function at(champion: number, x: number, y: number, items: { string }?): Types.Placement
	local p = Fixtures.at(champion, x, y)
	if items then
		local ids: { number } = {}
		for _, name in items do
			local id = assert(ID[name], name)
			table.insert(ids, id)
		end
		p.items = ids
	end
	return p
end

local function setup(defs: { Types.ChampionDef }, a: { Types.Placement }, b: { Types.Placement }): Types.Setup
	local s = Fixtures.setup(Fixtures.library(defs), a, b)
	s.items = Data.items
	return s
end

local function prepare(defs: { Types.ChampionDef }, a: { Types.Placement }, b: { Types.Placement }): Types.Sim
	return CombatSimulator.Prepare(setup(defs, a, b)).sim
end

local function run(defs: { Types.ChampionDef }, a: { Types.Placement }, b: { Types.Placement }): Types.CombatLog
	local log = CombatSimulator.Simulate(setup(defs, a, b))
	local errors = CombatLog.Validate(log)
	Check.equal(#errors, 0, `log replays cleanly ({errors[1] or "ok"})`)
	return log
end

local function count(events: { Types.Event }, t: string, pred: ((Types.Event) -> boolean)?): number
	local n = 0
	for _, e in events do
		if e.t == t and (pred == nil or pred(e)) then
			n += 1
		end
	end
	return n
end

local function step(sim: Types.Sim, n: number)
	for _ = 1, n do
		CombatSimulator.Step(sim)
	end
end

-- No mana, no resists, slow: a unit that only takes what the test does to it.
local dummy = Fixtures.champion(1, { ad = { 100, 100, 100 }, attackSpeed = 10, range = 9 })
local mage = Fixtures.champion(2, {
	mana = { start = 100, max = 100 },
	attackSpeed = 10,
	range = 9,
	ability = {
		name = "Bolt",
		trigger = "Mana",
		castTicks = 15,
		effects = { { type = "Damage", target = { kind = "CurrentTarget" }, damageType = "True", amount = 100 } },
	},
})
local manaUser = Fixtures.champion(3, { mana = { start = 0, max = 100 }, attackSpeed = 10, range = 9 })
local fighter = Fixtures.champion(4, { ad = { 100, 100, 100 }, attackSpeed = 100 })

return function()
	Check.equal(#Data.itemIds, 87, "components, Seed / Orb, 36 items, 16 emblems, 24 prototypes, the remover")

	-- Big Helmet: 30% less from abilities, 10 mana per ability hit.
	local sim = prepare({ dummy, manaUser }, { at(3, 3, 0, { "Big Helmet" }) }, { at(1, 3, 7) })
	local w, e = sim.units[1], sim.units[2]
	Check.equal(Damage.Deal(sim, e, w, 100, "True", "Spell"), 70, "Big Helmet: -30% from an ability")
	Check.equal(w.mana, 10, "...and 10 mana")
	Check.equal(Damage.Deal(sim, e, w, 100, "True", "Attack"), 100, "...attacks are not abilities")

	-- Soldiers' Soul: an adjacent ally dies, the wearer grows.
	sim = prepare({ dummy }, { at(1, 3, 0, { "Soldiers' Soul" }), at(1, 4, 0) }, { at(1, 3, 7) })
	w = sim.units[1]
	local baseAd = Unit.AttackDamage(w)
	Damage.Deal(sim, sim.units[3], sim.units[2], 99999, "True", "Spell")
	step(sim, 1)
	Check.equal(Unit.AttackDamage(w), baseAd + baseAd // 5, "Soldiers' Soul: +20% AD")
	Check.equal(Unit.Armor(w), 20, "...and +20 Armor")

	-- Guardians Armor: the ally directly behind takes 25% less.
	sim = prepare({ dummy }, { at(1, 3, 2, { "Guardians Armor" }), at(1, 3, 1), at(1, 6, 0) }, { at(1, 3, 7) })
	Check.equal(Damage.Deal(sim, sim.units[4], sim.units[2], 100, "True", "Spell"), 75, "Guardians Armor: -25% behind")
	Check.equal(Damage.Deal(sim, sim.units[4], sim.units[3], 100, "True", "Spell"), 100, "...not elsewhere")

	-- Gylachster: the first crowd control lands, then immunity and attack speed.
	sim = prepare({ dummy }, { at(1, 3, 0, { "Gylachster" }) }, { at(1, 3, 7) })
	w, e = sim.units[1], sim.units[2]
	Check.equal(Control.Apply(sim, e, w, "Stun", 30, "a"), true, "Gylachster: the first stun lands")
	Check.equal(Control.Apply(sim, e, w, "Root", 30, "b"), false, "...the next is shrugged off")
	Check.equal(Statuses.Sum(w, "AttackSpeed"), 25, "...+25% attack speed")

	-- Mage Shield: a shield of half the ability hit and +8 AP each time.
	sim = prepare({ dummy }, { at(1, 3, 0, { "Mage Shield" }) }, { at(1, 3, 7) })
	w = sim.units[1]
	local ap = w.ap
	Damage.Deal(sim, sim.units[2], w, 100, "True", "Spell")
	Check.equal(w.shields[1] and w.shields[1].amount, 50, "Mage Shield: half the hit as a shield")
	Check.equal(w.ap, ap + 8, "...and +8 AP")

	-- Head Shot: a crit interrupts a cast in progress; the victim keeps half its mana.
	sim = prepare({ dummy, mage }, { at(1, 3, 0, { "Head Shot" }) }, { at(2, 3, 7) })
	w, e = sim.units[1], sim.units[2]
	e.castUntil = 50
	e.mana = 0
	Damage.Deal(sim, w, e, 10, "True", "Attack", true)
	Check.equal(e.castUntil < sim.tick, true, "Head Shot: the cast is broken")
	Check.equal(e.mana, 50, "...the victim keeps half its mana")

	-- Mother's Hands: an ally within 3 hexes falls below 25%: pulled next to the wearer and shielded.
	sim = prepare({ dummy }, { at(1, 3, 0, { "Mother's Hands" }), at(1, 3, 3) }, { at(1, 6, 7) })
	w = sim.units[1]
	local ally = sim.units[2]
	Damage.Deal(sim, sim.units[3], ally, 800, "True", "Spell")
	Check.equal(
		math.abs(ally.y - w.y) <= 1 and ally.y <= 1,
		true,
		"Mother's Hands: the ally was pulled next to the wearer"
	)
	Check.equal(#ally.shields, 1, "...and shielded")
	Damage.Deal(sim, sim.units[3], ally, 50, "True", "Spell")
	Check.equal(#ally.shields, 1, "...once per ally")

	-- Tear Of Mother: each cast, the wearer and its adjacent ally closest to casting gain 15 mana.
	sim = prepare({ mage, manaUser }, { at(2, 3, 0, { "Tear Of Mother" }), at(3, 4, 0) }, { at(3, 3, 7) })
	step(sim, 1)
	Check.equal(sim.units[1].mana >= 15, true, "Tear Of Mother: the caster gets 15 back")
	Check.equal(sim.units[2].mana >= 15, true, "...and so does the adjacent ally")

	-- Unalive Sword: a kill gives 40 mana and +25% on the next cast.
	sim = prepare({ manaUser, dummy }, { at(3, 3, 0, { "Unalive Sword" }) }, { at(1, 3, 7) })
	w = sim.units[1]
	Damage.Deal(sim, w, sim.units[2], 99999, "True", "Attack")
	step(sim, 1)
	Check.equal(w.mana >= 40, true, "Unalive Sword: +40 mana on a kill")
	Check.equal(w.spellBonus, 25, "...and +25% on its next cast")

	-- Water Gun: every 3rd attack, a jet through the target that burns mana.
	local shooter = Fixtures.champion(5, { ad = { 10, 10, 10 }, attackSpeed = 300, range = 9 })
	sim = prepare({ shooter, manaUser }, { at(5, 3, 0, { "Water Gun" }) }, { at(3, 3, 4), at(3, 3, 5) })
	sim.units[2].mana, sim.units[3].mana = 50, 50
	while sim.units[1].attackCount < 3 and sim.tick < 200 do
		step(sim, 1)
	end
	Check.equal(count(sim.events, "Damage", function(ev)
		return ev.cause == "Jet"
	end) >= 1, true, "Water Gun: the 3rd attack fires a jet")
	local last: { [number]: number } = { [2] = 50, [3] = 50 }
	local burned = false
	for _, ev in sim.events do
		if ev.t == "Mana" and last[ev.unit] then
			burned = burned or ev.mana == last[ev.unit] - 15
			last[ev.unit] = ev.mana
		end
	end
	Check.equal(burned, true, "...and burns 15 mana")

	-- Divine Magic: 1.5 s after a cast it casts again at 30%.
	sim = prepare({ mage, dummy }, { at(2, 3, 0, { "Divine Magic" }) }, { at(1, 3, 7) })
	step(sim, 50)
	local bolts = {}
	for _, ev in sim.events do
		if ev.t == "Damage" and ev.cause == "Spell" then
			table.insert(bolts, ev.amount)
		end
	end
	Check.equal(table.concat(bolts, ","), "100,30", "Divine Magic: the cast, then its echo at 30%")

	-- Fishscale: the first attack of each enemy misses.
	sim = prepare({ dummy, fighter }, { at(1, 3, 3, { "Fishscale" }) }, { at(4, 3, 4) })
	step(sim, 1)
	Check.equal(
		count(sim.events, "Attack", function(ev)
			return ev.unit == 2 and ev.miss
		end),
		1,
		"Fishscale: the first attack missed"
	)
	step(sim, 30)
	Check.equal(count(sim.events, "Attack", function(ev)
		return ev.unit == 2 and not ev.miss
	end) >= 1, true, "...the next ones hit")

	-- Blue Whale: below 40% it dives (untargetable, heals 25%), then knocks up adjacent enemies.
	sim = prepare({ dummy }, { at(1, 3, 3, { "Blue Whale" }) }, { at(1, 3, 4) })
	w = sim.units[1]
	Damage.Deal(sim, sim.units[2], w, w.maxHp - 300, "True", "Spell")
	Check.equal(Statuses.Has(w, "Untargetable"), true, "Blue Whale: dives")
	Check.equal(w.hp, 300 + w.maxHp // 4, "...heals 25%")
	step(sim, 46)
	Check.equal(
		count(sim.events, "Status", function(ev)
			return ev.status == "Stun" and ev.target == 2
		end),
		1,
		"...and surfaces with a knock-up"
	)

	-- Deadbeat: the first killing blow leaves it at 1 for 3 s.
	sim = prepare({ dummy }, { at(1, 3, 0, { "Deadbeat" }) }, { at(1, 3, 7) })
	w = sim.units[1]
	Damage.Deal(sim, sim.units[2], w, 99999, "True", "Spell")
	Check.equal(w.hp, 1, "Deadbeat: holds on at 1")
	Damage.Deal(sim, sim.units[2], w, 99999, "True", "Spell")
	Check.equal(w.hp, 1, "...for the whole window")
	Check.equal(Damage.Execute(sim, sim.units[2], w), false, "...even against an execute")
	step(sim, 91)
	Damage.Deal(sim, sim.units[2], w, 99999, "True", "Spell")
	Check.equal(w.hp, 0, "...then a blow kills")

	-- Gunfire: +1 range, +20% on far attacks.
	sim = prepare({ fighter, dummy }, { at(4, 3, 0, { "Gunfire" }) }, { at(1, 3, 7) })
	w = sim.units[1]
	Check.equal(w.range, 2, "Gunfire: +1 range")
	w.range = 9
	Check.equal(Damage.Deal(sim, w, sim.units[2], 100, "True", "Attack"), 120, "...+20% at 3+ hexes")

	-- Electroblade: after a cast, the next attacks chain.
	local blade = Fixtures.champion(6, {
		mana = { start = 100, max = 100 },
		attackSpeed = 300,
		range = 9,
		ability = {
			name = "Zap",
			trigger = "Mana",
			castTicks = 1,
			effects = { { type = "Shield", target = { kind = "Self" }, amount = 1, duration = 30 } },
		},
	})
	sim = prepare({ blade, dummy }, { at(6, 3, 0, { "Electroblade" }) }, { at(1, 3, 5), at(1, 4, 5), at(1, 2, 5) })
	step(sim, 40)
	Check.equal(
		count(sim.events, "Damage", function(ev)
			return ev.cause == "Chain"
		end),
		6,
		"Electroblade: 3 charged attacks, 2 chains each"
	)

	-- HeartBroke: below 50% the heart breaks: ally heals stop working, its own still do.
	sim = prepare({ dummy }, { at(1, 3, 0, { "HeartBroke" }), at(1, 5, 0) }, { at(1, 3, 7) })
	w = sim.units[1]
	Damage.Deal(sim, sim.units[3], w, w.maxHp // 2 + 10, "True", "Spell")
	Check.equal(Statuses.Sum(w, "AttackSpeed"), 40, "HeartBroke: +40% attack speed")
	local hp = w.hp
	Damage.Heal(sim, sim.units[2], w, 100)
	Check.equal(w.hp, hp, "...an ally's heal does nothing")
	Damage.Heal(sim, w, w, 100)
	Check.equal(w.hp, hp + 100, "...its own heal works")

	-- Ironroot Plate: enemies cannot move it; each try gives +15 Armor and MR.
	sim = prepare({ dummy }, { at(1, 3, 0, { "Ironroot Plate" }) }, { at(1, 3, 7) })
	w = sim.units[1]
	Check.equal(Control.Displace(sim, sim.units[2], w), false, "Ironroot Plate: cannot be moved")
	Check.equal(Control.Apply(sim, sim.units[2], w, "Stun", 30, "k", true), false, "...or knocked up")
	Check.equal(Unit.Armor(w), 40 + 30, "...and grew +15 Armor per try")
	Check.equal(Control.Apply(sim, sim.units[2], w, "Stun", 30, "s"), true, "...a plain stun still lands")

	-- Riposte Guard: every 4th attack against it is parried and answered.
	sim = prepare({ dummy }, { at(1, 3, 0, { "Riposte Guard" }) }, { at(1, 3, 7) })
	w, e = sim.units[1], sim.units[2]
	local taken = {}
	for _ = 1, 4 do
		table.insert(taken, Damage.Deal(sim, e, w, 50, "True", "Attack"))
	end
	Check.equal(table.concat(taken, ","), "50,50,50,0", "Riposte Guard: the 4th attack is parried")
	Check.equal(e.hp < e.maxHp, true, "...and struck back")

	-- Sanctuary Stone: allies on or next to the starting hex take 15% less and heal 1% a second.
	sim = prepare({ dummy }, { at(1, 3, 0, { "Sanctuary Stone" }), at(1, 4, 0) }, { at(1, 3, 7) })
	Check.equal(Damage.Deal(sim, sim.units[3], sim.units[2], 100, "True", "Spell"), 85, "Sanctuary: -15% next to it")
	hp = sim.units[2].hp
	step(sim, 30)
	Check.equal(sim.units[2].hp > hp, true, "...and heals")

	-- Shatterguard: cannot be crit; its own crits shred Armor.
	sim = prepare({ dummy }, { at(1, 3, 0, { "Shatterguard" }) }, { at(1, 3, 7) })
	Check.equal(Unit.Critable(sim.units[1]), false, "Shatterguard: cannot be crit")
	Damage.Deal(sim, sim.units[1], sim.units[2], 10, "True", "Attack", true)
	Damage.Deal(sim, sim.units[1], sim.units[2], 10, "True", "Attack", true)
	Check.equal(Statuses.Sum(sim.units[2], "Armor"), -10, "...two crits: -10 Armor")

	-- Phaisa's Magic: 5 marks detonate.
	sim = prepare({ shooter, dummy }, { at(5, 3, 0, { "Phaisa's Magic" }) }, { at(1, 3, 6) })
	while sim.units[1].attackCount < 5 and sim.tick < 300 do
		step(sim, 1)
	end
	Check.equal(
		count(sim.events, "Damage", function(ev)
			return ev.cause == "Detonate"
		end),
		1,
		"Phaisa's Magic: 5 attacks, 1 detonation"
	)
	Check.equal(Statuses.Has(sim.units[2], "Wound"), true, "...which Wounds")

	-- Guardian Destroyer: damage skips shields.
	sim = prepare({ dummy }, { at(1, 3, 0, { "Guardian Destroyer" }) }, { at(1, 3, 7) })
	Damage.GrantShield(sim, sim.units[2], sim.units[2], 500, 1000)
	Check.equal(
		Damage.Deal(sim, sim.units[1], sim.units[2], 100, "True", "Attack"),
		100,
		"Guardian Destroyer: past shields"
	)
	Check.equal(sim.units[2].shields[1].amount, 500, "...the shield is untouched")

	-- Betrayed Heart: the killer takes 25% of the wearer's max Health as true damage.
	sim = prepare({ dummy }, { at(1, 3, 0, { "Betrayed Heart" }) }, { at(1, 3, 7) })
	w = sim.units[1]
	Damage.Deal(sim, sim.units[2], w, 99999, "True", "Spell")
	step(sim, 1)
	Check.equal(
		count(sim.events, "Damage", function(ev)
			return ev.cause == "Retribution" and ev.amount == w.maxHp // 4
		end),
		1,
		"Betrayed Heart: the killer pays 25%"
	)

	-- Resist Puncher: ability hits remove 4 MR (stacking); 0 MR targets take 15% more.
	local resisty = Fixtures.champion(7, { mr = 8 })
	sim = prepare({ dummy, resisty }, { at(1, 3, 0, { "Resist Puncher" }) }, { at(7, 3, 7) })
	Damage.Deal(sim, sim.units[1], sim.units[2], 10, "True", "Spell")
	Damage.Deal(sim, sim.units[1], sim.units[2], 10, "True", "Spell")
	Check.equal(Unit.MagicResist(sim.units[2]), 0, "Resist Puncher: two hits, -8 MR")
	Check.equal(Damage.Deal(sim, sim.units[1], sim.units[2], 100, "True", "Spell"), 115, "...then +15% on 0 MR")

	-- Omnilium's Book: every 3rd cast at double power.
	sim = prepare({ mage, dummy }, { at(2, 3, 0, { "Omnilium's Book" }) }, { at(1, 3, 7) })
	local caster = sim.units[1]
	for _ = 1, 3 do
		caster.mana = caster.manaMax
		step(sim, 16)
	end
	local casts = {}
	for _, ev in sim.events do
		if ev.t == "Damage" and ev.cause == "Spell" then
			table.insert(casts, ev.amount)
		end
	end
	Check.equal(table.concat(casts, ","), "100,100,200", "Omnilium's Book: the 3rd cast is doubled")

	-- Hunter's Grip: a crit marks; other allies deal 10% more to it.
	sim = prepare({ dummy }, { at(1, 3, 0, { "Hunter's Grip" }), at(1, 4, 0) }, { at(1, 3, 7) })
	Damage.Deal(sim, sim.units[1], sim.units[3], 10, "True", "Attack", true)
	Check.equal(Damage.Deal(sim, sim.units[2], sim.units[3], 100, "True", "Attack"), 110, "Hunter's Grip: allies +10%")
	Check.equal(Damage.Deal(sim, sim.units[1], sim.units[3], 100, "True", "Attack"), 100, "...not the marker itself")

	-- Fickle Heart: one bonus, from the fight's seed.
	local log = run({ dummy }, { at(1, 3, 0, { "Fickle Heart" }) }, { at(1, 3, 7) })
	Check.equal(
		count(log.events, "Passive", function(ev)
			return string.sub(ev.name, 1, 6) == "Fickle"
		end),
		1,
		"Fickle Heart: one roll"
	)
	local again = run({ dummy }, { at(1, 3, 0, { "Fickle Heart" }) }, { at(1, 3, 7) })
	Check.equal(again.checksum, log.checksum, "...the same roll for the same seed")

	-- Every item in a real fight: logs replay cleanly.
	local everyone: { Types.Placement } = {}
	local names: { string } = {}
	for _, id in Data.itemIds do
		if not Data.items[id].component then
			table.insert(names, Data.items[id].name)
		end
	end
	for i = 1, 12 do
		table.insert(everyone, at(4, (i - 1) % 7, (i - 1) // 7, { names[i], names[i + 12], names[i + 24] }))
	end
	run({ fighter, mage }, everyone, { at(2, 0, 7), at(2, 2, 7), at(4, 4, 6), at(4, 6, 6), at(2, 3, 5) })
end
