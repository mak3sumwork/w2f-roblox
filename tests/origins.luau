--!strict
-- R7 origins and special units in fights, with the production champions, specials and traits.
local Check = require("./check")
local CombatLog = require("../src/Shared/Engine/CombatLog")
local Ability = require("../src/Shared/Engine/Ability")
local CombatSimulator = require("../src/Shared/Engine/CombatSimulator")
local Control = require("../src/Shared/Engine/Control")
local Damage = require("../src/Shared/Engine/Damage")
local Data = require("../src/Shared/Data")
local Mods = require("../src/Shared/Engine/Mods")
local Statuses = require("../src/Shared/Engine/Statuses")
local Types = require("../src/Shared/Engine/Types")
local Unit = require("../src/Shared/Engine/Unit")

local library: { [number]: Types.ChampionDef } = table.clone(Data.champions)
for id, def in Data.specials do
	library[id] = def
end
local ID: { [string]: number } = {}
for id, def in library do
	ID[def.name] = id
end

local function at(name: string, x: number, y: number, star: number?): Types.Placement
	return { champion = assert(ID[name], name), star = star or 1, x = x, y = y }
end

local function setup(a: { Types.Placement }, b: { Types.Placement }, sides: any?): Types.Setup
	return {
		boardA = a,
		boardB = b,
		seed = 5,
		champions = library,
		traits = Data.traits,
		items = Data.items,
		sides = sides,
	}
end

local function prepare(a: { Types.Placement }, b: { Types.Placement }, sides: any?): Types.Sim
	return CombatSimulator.Prepare(setup(a, b, sides)).sim
end

local function step(sim: Types.Sim, n: number)
	for _ = 1, n do
		CombatSimulator.Step(sim)
	end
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

local function unitNamed(sim: Types.Sim, name: string, side: Types.Side?): Types.Unit
	for _, u in sim.units do
		if u.name == name and (side == nil or u.side == side) then
			return u
		end
	end
	error(`no {name}`)
end

return function()
	-- Omnilium (1) TEMPTED: a lone Protector takes the power: +15% max Health, 6% damage amp; no team bonus.
	local sim = prepare({ at("Les", 3, 3), at("Syra", 3, 0) }, { at("Bit", 3, 7) })
	local les, syra = unitNamed(sim, "Les"), unitNamed(sim, "Syra")
	Check.equal(les.maxHp, library[ID.Les].hp[1] * 115 // 100, "Omnilium (1): Les +15% max Health")
	Check.equal(Mods.Get(les.mods, "damageAmp"), 6, "...and 6% damage amp")
	Check.equal(Mods.Get(syra.mods, "damageAmp"), 0, "...the team gets nothing")
	Check.equal(syra.armor, library[ID.Syra].armor, "...no team Armor")

	-- Omnilium (2) THE OATH: team 6% amp and 8% Armor & MR; Les and Lum 6% more; no TEMPTED Health.
	sim = prepare({ at("Les", 3, 3), at("Lum", 2, 3), at("Syra", 3, 0) }, { at("Bit", 3, 7) })
	les, syra = unitNamed(sim, "Les"), unitNamed(sim, "Syra")
	local lum = unitNamed(sim, "Lum")
	Check.equal(Mods.Get(syra.mods, "damageAmp"), 6, "Omnilium (2): team 6% damage amp")
	Check.equal(syra.armor, library[ID.Syra].armor * 108 // 100, "...team +8% Armor")
	Check.equal(Mods.Get(lum.mods, "damageAmp"), 12, "...Lum 6% more")
	Check.equal(Mods.Get(les.mods, "armorPercent"), 14, "...Les 14% Armor")
	Check.equal(les.maxHp, library[ID.Les].hp[1], "...and no TEMPTED Health at (2)")
	Check.equal(Mods.Get(lum.mods, "allyCastFrom"), ID.Les, "Lum answers Les's casts")

	-- Lum's Guardian's Punch: next to the enemy that dealt the most damage this fight, a physical punch, knocked 2 hexes
	-- straight back, stunned; Lum shields himself.
	sim = prepare({ at("Lum", 3, 2) }, { at("Bit", 1, 5), at("Syra", 3, 4), at("Rot", 5, 6) })
	lum = unitNamed(sim, "Lum")
	local hitter, idle = unitNamed(sim, "Syra", "B"), unitNamed(sim, "Bit", "B")
	hitter.totalDealt, idle.totalDealt = 300, 100
	local hitterHp, fromY = hitter.hp, hitter.y
	Ability.Cast(sim, lum, lum.ability :: Types.Ability, 0)
	Check.equal(lum.target, hitter.id, "Lum went for the top damage dealer")
	Check.truthy(hitter.hp < hitterHp, "...punched it")
	Check.equal(math.abs(hitter.y - fromY) >= 2 or hitter.y == 7, true, "...knocked it back 2 hexes (or to the edge)")
	Check.truthy(Statuses.Has(hitter, "Stun"), "...stunned it")
	Check.equal(lum.shields[#lum.shields].amount, 200, "Lum: a 200 shield at 1 star")
	Check.equal(idle.hp, idle.maxHp, "the other enemy is untouched")

	-- Knockback stops at a taken hex: an enemy right behind the target keeps it at 1 hex (or 0).
	sim = prepare({ at("Lum", 3, 2) }, { at("Syra", 3, 3), at("Rot", 3, 5) })
	lum = unitNamed(sim, "Lum")
	local front = unitNamed(sim, "Syra", "B")
	front.totalDealt = 50
	Ability.Cast(sim, lum, lum.ability :: Types.Ability, 0)
	Check.truthy(sim.grid[front.y * 7 + front.x] == front.id, "the grid follows the pushed unit")
	Check.truthy(not (front.x == 3 and front.y == 5), "never pushed onto a taken hex")

	-- Omnilium (2): Les casts (Wall Mode) -> Lum gets a 15% max Health shield and 30 mana; Les gets nothing from it.
	sim = prepare({ at("Les", 3, 2), at("Lum", 4, 2) }, { at("Bit", 3, 6) })
	les, lum = unitNamed(sim, "Les"), unitNamed(sim, "Lum")
	lum.mana = 0
	local lesShields = #les.shields
	Ability.Cast(sim, les, les.ability :: Types.Ability, 0)
	Check.equal(lum.mana, 30, "Lum gains 30 mana when Les casts")
	Check.equal(lum.shields[#lum.shields].amount, lum.maxHp * 15 // 100, "...and a 15% max Health shield")
	Check.equal(#les.shields, lesShields, "Les does not shield himself through the link")
	lum.mana = 0
	Ability.Cast(sim, lum, lum.ability :: Types.Ability, 0)
	Check.equal(les.mana >= 0 and #les.shields == lesShields, true, "Lum's cast gives Les nothing")

	-- Phaisa: attack speed and a mutation by role.
	sim = prepare({ at("Null", 3, 3), at("Xul", 3, 0) }, { at("Bit", 3, 7) })
	local null, xul = unitNamed(sim, "Null"), unitNamed(sim, "Xul")
	Check.equal(null.attackSpeedBonus, 10, "Phaisa (2): +10% attack speed")
	Check.equal(null.maxHp, library[ID.Null].hp[1] + 200, "...Tank mutation: +200 Health")
	Check.equal(Mods.Get(xul.mods, "spellMrShred"), 15, "...Caster mutation: spells shred Magic Resist")

	-- Coregons: omnivamp for members, Lost Souls echo the team's damage.
	sim = prepare({ at("Bone", 3, 3), at("Rot", 2, 0), at("Grave", 4, 0), at("Syra", 6, 0) }, { at("Bit", 3, 7) })
	local enemy = unitNamed(sim, "Bit")
	Damage.Deal(sim, unitNamed(sim, "Syra"), enemy, 100, "True", "Spell")
	Check.equal(
		count(sim.events, "Damage", function(e)
			return e.cause == "Soul"
		end),
		1,
		"Coregons (3): Lost Souls echo a non-member's damage too"
	)
	Check.equal(Mods.Get(unitNamed(sim, "Bone").mods, "omnivamp"), 15, "...members heal 15% of their damage")
	sim = prepare({
		at("Bone", 3, 3),
		at("Rot", 2, 0),
		at("Grave", 4, 0),
		at("Soul", 2, 3),
		at("Lich", 5, 0),
	}, { at("Xul", 3, 7) })
	Check.equal(unitNamed(sim, "Xul").manaMax, 80 + 15, "Coregons (5): enemies need 15 more mana")

	-- Selini: AD and AP from the side's path.
	local selini = { at("Nyx", 3, 3), at("Lunis", 2, 3) }
	local base = prepare(selini, { at("Bit", 3, 7) })
	local enlightened = prepare(selini, { at("Bit", 3, 7) }, {
		A = { level = 5, seliniPath = "Enlightenment", seliniGold = 0, modules = {} },
	})
	local prosperous = prepare(selini, { at("Bit", 3, 7) }, {
		A = { level = 5, seliniPath = "Prosperity", seliniGold = 30, modules = {} },
	})
	local nyxAd = library[ID.Nyx].ad[1]
	Check.equal(unitNamed(base, "Nyx").ad, nyxAd * 108 // 100, "Selini (2): +8% AD with no path yet")
	Check.equal(unitNamed(enlightened, "Nyx").ad, nyxAd * 113 // 100, "...Enlightenment at level 5: +13%")
	Check.equal(unitNamed(prosperous, "Nyx").ad, nyxAd * 138 // 100, "...Prosperity with 30 gold: +38%")
	Check.equal(unitNamed(enlightened, "Nyx").ap, 113, "...AP too")

	-- Hexagon: the Invention fires the installed modules at 8 s (and 16 s at 5).
	local hexagon = { at("Bit", 3, 3), at("Cyla", 3, 0) }
	sim = prepare(hexagon, { at("Nyx", 3, 7) }, { A = { level = 3, seliniGold = 0, modules = { "Overload" } } })
	local nyx = unitNamed(sim, "Nyx")
	local hp: number = 0
	step(sim, 239)
	hp = nyx.hp
	step(sim, 1)
	Check.equal(
		count(sim.events, "Area", function(e)
			return e.name == "Invention: Overload"
		end),
		1,
		"Hexagon (2): the Invention fires at 8 s"
	)
	Check.equal(hp - nyx.hp >= nyx.maxHp * 8 // 100, true, "...Overload: 8% of max Health as true damage")
	sim = prepare(hexagon, { at("Nyx", 3, 7) })
	step(sim, 240)
	Check.equal(
		count(sim.events, "Area", function(e)
			return string.find(e.name, "Invention", 1, true) ~= nil
		end),
		0,
		"...nothing without installed modules"
	)

	-- Najmi (4): members deal 15% more.
	sim = prepare({ at("Mira", 3, 3), at("Orion", 2, 0), at("Myna", 4, 0), at("Vega", 6, 0) }, { at("Bit", 3, 7) })
	Check.equal(Mods.Get(unitNamed(sim, "Vega").mods, "damageAmp"), 15, "Najmi (4): +15% damage")

	-- Blade Brothers: a Lunis takedown gives Sola 20 mana.
	sim = prepare({ at("Lunis", 3, 3), at("Sola", 0, 0) }, { at("Bit", 3, 7), at("Nyx", 6, 7) })
	local lunis, sola = unitNamed(sim, "Lunis"), unitNamed(sim, "Sola")
	sola.mana = 0
	Damage.Deal(sim, lunis, unitNamed(sim, "Bit"), 99999, "True", "Attack")
	step(sim, 1)
	Check.equal(sola.mana >= 20, true, "Blade Brothers: Lunis's takedown gave Sola 20 mana")

	-- Hexa's pilot seat comes from the Hexa trait.
	sim = prepare({ at("Hexa", 3, 2), at("Bit", 3, 1) }, { at("Nyx", 3, 7) })
	Check.equal(unitNamed(sim, "Hexa").pilot ~= nil, true, "Hexa: the ally behind climbs in")

	-- Nature plants: Stonebark taunts its neighbours and stuns as it dies; plants are no survivors.
	sim = prepare({ at("Stonebark", 3, 3), at("Moss", 0, 0) }, { at("Bit", 3, 4), at("Nyx", 4, 7) })
	step(sim, 1)
	Check.equal(unitNamed(sim, "Bit").target, unitNamed(sim, "Stonebark").id, "Stonebark: its neighbour must attack it")
	local stump = unitNamed(sim, "Stonebark")
	Damage.Deal(sim, unitNamed(sim, "Bit"), stump, 99999, "True", "Spell")
	step(sim, 1)
	Check.equal(Statuses.Has(unitNamed(sim, "Bit"), "Stun"), true, "...and stuns the nearest enemies as it dies")
	local log = CombatSimulator.Simulate(setup({ at("Stonebark", 3, 3), at("Syra", 3, 0, 3) }, { at("Bit", 0, 7) }))
	Check.equal(#CombatLog.Validate(log), 0, "a fight with a plant replays cleanly")
	if log.winner == "A" then
		Check.equal(log.survivors.A <= 1, true, "...the plant is no survivor")
	end
	-- Blossom never acts; it makes Nature allies stronger every 4 s.
	sim = prepare({ at("Blossom", 3, 0), at("Moss", 3, 3) }, { at("Bit", 3, 7) })
	local moss = unitNamed(sim, "Moss")
	step(sim, 120)
	Check.equal(Statuses.Sum(moss, "AttackDamage"), 8, "Blossom: +8% AD after 4 s")
	Check.equal(Unit.AbilityPower(moss), 108, "...and +8 AP")
	step(sim, 120)
	Check.equal(Statuses.Sum(moss, "AttackDamage"), 10, "...+10% after 8 s")
	Check.equal(
		count(sim.events, "Attack", function(e)
			return e.unit == unitNamed(sim, "Blossom").id
		end),
		0,
		"...and never attacks"
	)
	-- Nature (6): plants +100% Health, members heal 2% a second.
	sim = prepare({
		at("Moss", 0, 3),
		at("Thorn", 1, 0),
		at("Fern", 2, 0),
		at("Gorse", 3, 3),
		at("Oakheart", 4, 3),
		at("Sylva", 5, 0),
		at("Stonebark", 6, 3),
	}, { at("Bit", 3, 7) })
	-- Gorse + Oakheart are also Bruiser (2): the team (plants too) has +100 Health first.
	Check.equal(
		unitNamed(sim, "Stonebark").maxHp,
		(library[ID.Stonebark].hp[1] + 100) * 2,
		"Nature (6): plants double their Health"
	)
	Check.equal(Mods.Get(unitNamed(sim, "Moss").mods, "regenPercent"), 2, "...members heal 2% a second")

	-- Vyolith: Health per player level, charges down the best line every 8 s.
	sim = prepare({ at("Vyolith", 3, 2) }, { at("Bit", 3, 4), at("Nyx", 3, 6), at("Syra", 0, 7) }, {
		A = { level = 4, seliniGold = 0, modules = {} },
	})
	local vyolith = unitNamed(sim, "Vyolith")
	Check.equal(vyolith.maxHp, library[ID.Vyolith].hp[1] * 160 // 100, "Vyolith: +15% Health per level (4)")
	step(sim, 240)
	Check.equal(
		count(sim.events, "SpellCast", function(e)
			return e.unit == vyolith.id
		end),
		1,
		"...casts at 8 s without mana"
	)

	-- Phaisa Queen: crowd-control immune, cleaves, spits acid every 3rd attack.
	sim = prepare({ at("Phaisa Queen", 3, 3) }, { at("Bit", 3, 4), at("Nyx", 4, 4), at("Syra", 0, 7) })
	local queen = unitNamed(sim, "Phaisa Queen")
	Check.equal(
		Control.Apply(sim, unitNamed(sim, "Bit"), queen, "Stun", 30, "t"),
		false,
		"Queen: immune to crowd control"
	)
	while queen.attackCount < 3 and sim.tick < 400 do
		step(sim, 1)
	end
	Check.equal(count(sim.events, "Damage", function(e)
		return e.cause == "Cleave"
	end) >= 1, true, "...her attacks cleave")
	Check.equal(
		count(sim.events, "SpellCast", function(e)
			return e.unit == queen.id
		end),
		1,
		"...the 3rd attack spits acid"
	)

	-- Every origin and special in one fight: the log replays cleanly.
	log = CombatSimulator.Simulate(setup({
		at("Hexa", 3, 2),
		at("Bit", 3, 1),
		at("Les", 1, 3),
		at("Lunis", 5, 3),
		at("Sola", 6, 2),
		at("Stonebark", 0, 3),
		at("Blossom", 0, 0),
		at("Protector", 2, 2),
		at("Vyolith", 4, 2),
	}, {
		at("Phaisa Queen", 3, 4),
		at("Bone", 1, 4),
		at("Rot", 2, 6),
		at("Grave", 4, 6),
		at("Lich", 5, 7),
		at("Myna", 6, 7),
		at("Vega", 0, 7),
	}, {
		A = { level = 8, seliniPath = "Enlightenment", seliniGold = 0, modules = { "Nets", "Overclock" } },
		B = { level = 8, seliniPath = "Prosperity", seliniGold = 12, modules = {} },
	}))
	local errors = CombatLog.Validate(log)
	Check.equal(#errors, 0, `every origin in one fight replays cleanly ({errors[1] or "ok"})`)
end
