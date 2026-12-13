--!strict
local Check = require("./check")
local Data = require("../src/Shared/Data")
local Roster = require("../tools/mvp_roster")

return function()
	Check.equal(#Data.championIds, #Roster.champions, "every champion on the allow-list is built")

	-- Texts (word for word from ROSTER_V2 / ITEMS.md): every ability, passive, trait and finished item has one.
	for _, id in Data.championIds do
		local c = Data.champions[id]
		local t = Data.texts.champions[id]
		Check.truthy(t ~= nil, `{c.name} has texts`)
		Check.equal(t.ability ~= nil, c.ability ~= nil, `{c.name}: ability text iff ability`)
		Check.equal(t.passive ~= nil, c.passive ~= nil or c.pilot ~= nil, `{c.name}: passive text iff passive`)
	end
	for _, name in Data.traitNames do
		Check.truthy(Data.texts.traits[name] ~= nil, `{name} has a text`)
	end
	for _, id in Data.itemIds do
		Check.equal(Data.texts.items[id] ~= nil, not Data.items[id].component, `item {id}: text iff finished`)
	end
	Check.equal(
		Data.texts.items[20],
		"Shields on the wearer are 40% stronger, from any source. Each time a shield on it breaks, it gains 20 Mana.",
		"Fishtank text from ITEMS.md"
	)
	Check.equal(#Data.traitNames, 17, "7 classes + 7 origins + 3 unique traits")

	-- Items: every pair of the 8 components makes exactly one of the 36 items.
	local kinds: { [string]: number } = {}
	for _, id in Data.itemIds do
		local kind = Data.items[id].kind or "?"
		kinds[kind] = (kinds[kind] or 0) + 1
	end
	Check.equal(kinds.Component, 8, "8 components")
	Check.equal(kinds.Catalyst, 2, "Seed + Orb")
	Check.equal(kinds.Item, 36, "36 items, one per pair of components")
	Check.equal(kinds.Emblem, 16, "16 emblems (Seed / Orb + a component)")
	Check.equal(kinds.Prototype, 24, "6 Najmi Prototypes x 4 tiers")
	Check.equal(kinds.Consumable, 1, "the Item Remover")
	local mvp = {
		[11] = "Sayona's Casket",
		[20] = "Fishtank",
		[25] = "Soul's Sword",
		[29] = "Full Kit",
		[35] = "Final Rampart",
		[36] = "Twin Snipers",
		[40] = "Overcharger",
		[45] = "Pulsing Heart",
	}
	for id, name in mvp do
		Check.equal(Data.items[id] and Data.items[id].name, name, `item {id} is {name}`)
	end
	for id = 1, 8 do
		Check.truthy(Data.items[id].component, `item {id} is a component`)
	end
	Check.equal(Data.items[25].stats.attackDamage, 30, "Soul's Sword: +30 AD (two swords)")
	Check.equal(Data.items[36].stats.attackSpeed, 24, "Twin Snipers: +24% AS")
	Check.equal(Data.items[35].stats.armor, 20, "Final Rampart: +20 Armor...")
	Check.equal(Data.items[35].stats.health, 180, "...+180 Health")
	Check.equal(Data.items[11].stats.manaRegen, 2, "Sayona's Casket: +2 mana per second...")
	Check.equal(Data.items[11].stats.magicResist, 20, "...+20 MR")
	Check.equal(Data.items[45].stats.health, 360, "Pulsing Heart: +360 Health")
	Check.equal(Data.items[29].stats.critChance, 15, "Full Kit: +15% crit")
	Check.equal(Data.items[40].stats.abilityPower, 24, "Overcharger: +24 AP")
	Check.equal(Data.items[20].stats.armor, 20, "Fishtank: +20 Armor")

	-- PvE: three stage-1 encounters on monsters that exist.
	Check.equal(#Data.encounterIds, 3, "three encounters (1-1, 1-2, 1-3)")
	for i, id in Data.encounterIds do
		local e = Data.encounters[id]
		Check.equal(e.stage, 1, `encounter {id} is in stage 1`)
		Check.equal(e.round, i, `encounter {id} is round {i}`)
		for _, u in e.units do
			Check.truthy(Data.monsters[u.monster] ~= nil, `encounter {id}: monster {u.monster} exists`)
			Check.truthy(Data.champions[u.monster] == nil, "monsters are never champions (not in the shop or pool)")
		end
	end
	Check.equal(Data.monsters[10001].name, "Gloop", "Gloop")
	Check.equal(Data.monsters[10001].ability and Data.monsters[10001].ability.castTicks, 10, "Regrow locks 10 ticks")
	Check.equal(Data.monsters[10002].role, nil, "Spitter has no role (as in C++)")
	Check.equal(#Data.defaultDrops, 4, "gold, champion, component, rare (Seed / Orb / Item Remover)")
	Check.equal(
		table.concat(Data.defaultDrops[4].items or {}, ","),
		"46,47,70",
		"the rare line: Seed, Orb, Item Remover"
	)

	local previous = 0
	local sorted = true
	for _, id in Data.championIds do
		if id <= previous then
			sorted = false
		end
		previous = id
		Check.truthy(Data.champions[id] ~= nil, `champion {id} exists`)
	end
	Check.truthy(sorted, "championIds are sorted")

	local alesk, baira = Data.champions[401], Data.champions[301]
	Check.equal(alesk.name, "Alesk", "Alesk is champion 401")
	Check.equal(baira.name, "Baira", "Baira is champion 301")

	-- Stats are stored exactly as written in ROSTER_V2.md.
	local bit = Data.champions[101]
	Check.equal(bit.hp[1], 600, "Bit 1-star Health")
	Check.equal(bit.hp[2], 1080, "Bit 2-star Health")
	Check.equal(bit.hp[3], 1940, "Bit 3-star Health (rounded to 10)")
	Check.equal(bit.ad[3], 135, "Bit 3-star AD")
	Check.equal(bit.attackSpeed, 75, "Bit AS 0.75 stored as 75")
	Check.equal(Data.champions[302].mana.max, 0, "Cyla has no mana")
	Check.equal(Data.champions[303].range, 2, "Faire range 2")

	-- Seconds became ticks.
	local bone = Data.champions[102].ability
	Check.equal(bone and bone.effects[2].duration, 45, "Skull Bash stun 1.5 s = 45 ticks")
	local nyx = Data.champions[104].ability
	local blind = nyx and nyx.effects[2].duration
	Check.equal(type(blind) == "table" and blind[1], 45, "Nightfall blind 1.5 s")
	Check.equal(type(blind) == "table" and blind[3], 75, "Nightfall blind 2.5 s")

	-- Every trait is built (R7): champions keep all of theirs.
	Check.equal(table.concat(Data.champions[105].traits, ","), "Helios,Marksman", "Pyra: Helios + Marksman")
	Check.equal(table.concat(Data.champions[101].traits, ","), "Hexagon,Duelist", "Bit: Hexagon + Duelist")
	for _, id in Data.championIds do
		for _, t in Data.champions[id].traits do
			Check.truthy(Data.traits[t] ~= nil, `{Data.champions[id].name}: trait {t} exists`)
		end
	end
end
