--!strict
local Check = require("./check")
local Data = require("../src/Shared/Data")
local Fixtures = require("./fixtures")
local Types = require("../src/Shared/Engine/Types")
local Validate = require("../src/Shared/Data/Validate")

local function clone(value: any): any
	if type(value) ~= "table" then
		return value
	end
	local out = {}
	for k, v in value do
		out[k] = clone(v)
	end
	return out
end

local function firstError(champions: { [number]: Types.ChampionDef }): string
	return Validate.Champions(champions, Data.traits)[1] or ""
end

local function mutated(change: (any) -> ()): { [number]: Types.ChampionDef }
	local copy = clone(Data.champions)
	change(copy)
	return copy
end

return function()
	Check.equal(#Validate.Champions(Data.champions, Data.traits), 0, "production champions are valid")
	Check.equal(#Validate.Traits(Data.traits), 0, "production traits are valid")
	Check.equal(#Validate.Items(Data.items), 0, "production items are valid")
	Check.equal(#Validate.Monsters(Data.monsters), 0, "production monsters are valid")
	Check.equal(
		#Validate.Pve(Data.encounters, Data.defaultDrops, Data.monsters, Data.items),
		0,
		"production encounters are valid"
	)

	-- R5 fields: each rule names the exact path.
	Check.equal(
		firstError(mutated(function(c)
			c[401].ability.effects[1].healthPercent = nil
		end)),
		"champions[401].ability.effects[1]: a shield needs an amount, a healthPercent or both",
		"a shield needs an amount, a healthPercent or both"
	)
	Check.equal(
		firstError(mutated(function(c)
			c[301].ability.effects[1].waveInterval = nil
		end)),
		"champions[301].ability.effects[1].waveInterval: waves need an interval",
		"waves need an interval"
	)
	Check.equal(
		firstError(mutated(function(c)
			c[101].ability.effects[1].target.radius = 2
		end)),
		"champions[101].ability.effects[1].target.radius: 'CurrentTarget' takes no radius",
		"radius only on kinds that use it"
	)
	Check.equal(
		firstError(mutated(function(c)
			c[202].ability.effects[1].target.radius = nil
		end)),
		"champions[202].ability.effects[1].target.radius: 'Cone' needs a radius",
		"a cone needs its length"
	)
	Check.equal(
		firstError(mutated(function(c)
			c[305].ability.effects[2].stats = { "Speed" }
		end)),
		"champions[305].ability.effects[2].stats[1]: unknown stat 'Speed'",
		"steal only known stats"
	)
	Check.equal(
		firstError(mutated(function(c)
			c[102].passive.reviveTicks = nil
		end)),
		"champions[102].passive: revivePercent and reviveTicks go together",
		"passive pairs are checked"
	)
	Check.equal(
		firstError(mutated(function(c)
			c[302].passive.rocketDamage = { 1, 2 }
		end)),
		"champions[302].passive.rocketDamage: per-star list needs exactly 3 values",
		"per-star passive values need 3 entries"
	)
	Check.equal(
		firstError(mutated(function(c)
			c[201].ability.effects[1].growth = 25
		end)),
		"champions[201].ability.effects[1].growth: 'Heal' takes no growth",
		"growth only on Damage"
	)

	-- Items.
	local function itemError(change: (any) -> ()): string
		local copy = clone(Data.items)
		change(copy)
		return Validate.Items(copy)[1] or ""
	end
	Check.equal(
		itemError(function(i)
			i[25].stats.attackDamage = 31
		end),
		"items[25].stats.attackDamage: must be the sum of its components",
		"item stats must add up"
	)
	Check.equal(
		itemError(function(i)
			i[25].components = { 3, 29 }
		end),
		"items[25].components: both must be components",
		"a finished item cannot be a component"
	)
	Check.equal(
		itemError(function(i)
			i[36].components = { 3, 3 }
			i[36].stats = clone(i[25].stats)
		end),
		"items[36].components: recipe 3+3 already makes item 25",
		"two items cannot share a recipe"
	)
	Check.equal(
		itemError(function(i)
			i[3].stats.speed = 1
		end),
		"items[3].stats.speed: unknown field",
		"unknown stats are caught"
	)
	Check.equal(
		itemError(function(i)
			i[40].name = "Fishtank"
		end),
		"items[40].name: 'Fishtank' is already used by item 20",
		"duplicate names are caught"
	)

	-- Trait tiers and item effects are Engine/Mods tables.
	local function traitError(change: (any) -> ()): string
		local copy = clone(Data.traits)
		change(copy)
		return Validate.Traits(copy)[1] or ""
	end
	Check.equal(
		traitError(function(t)
			t.Bastion.tiers[1].members.shine = 5
		end),
		"traits[Bastion].tiers[1].members.shine: unknown modifier",
		"unknown modifiers are caught"
	)
	Check.equal(
		traitError(function(t)
			t.Bastion.tiers[1].members.armor = 2.5
		end),
		"traits[Bastion].tiers[1].members.armor: must be a positive integer",
		"modifier values are positive integers"
	)
	Check.equal(
		traitError(function(t)
			t.Mystic.tiers[2] = nil
		end),
		"traits[Mystic].tiers: needs one tier per breakpoint",
		"one tier per breakpoint"
	)
	Check.equal(
		traitError(function(t)
			t.Duelist.tiers[1].members.attackStacksMax = nil
		end),
		"traits[Duelist].tiers[1].members: attackSpeedPerAttack and attackStacksMax go together",
		"paired modifiers"
	)
	Check.equal(
		traitError(function(t)
			t.Bruiser.tiers[1] = {}
		end),
		"traits[Bruiser].tiers[1]: does nothing",
		"an empty tier"
	)
	Check.equal(
		itemError(function(i)
			i[3].effects = { armor = 5 }
		end),
		"items[3].effects: a component is only its stats",
		"components have no effects"
	)
	Check.equal(
		itemError(function(i)
			i[40].effects = nil
		end),
		"items[40].effects: its identity is its effect",
		"finished items need an effect"
	)
	Check.equal(
		itemError(function(i)
			i[45].effects.pulseTicks = nil
		end),
		"items[45].effects: pulseHeal / pulseDamage need pulseTicks",
		"a pulse needs its interval"
	)

	-- Monsters and encounters.
	local monsters = clone(Data.monsters)
	monsters[10001].cost = 1
	Check.equal(
		Validate.Monsters(monsters)[1],
		"monsters[10001].cost: monsters cost 0 (they are never sold)",
		"monster cost"
	)
	local function pveError(change: (any, any) -> ()): string
		local encounters, drops = clone(Data.encounters), clone(Data.defaultDrops)
		change(encounters, drops)
		return Validate.Pve(encounters, drops, Data.monsters, Data.items)[1] or ""
	end
	Check.equal(
		pveError(function(e)
			e[1].units[2].x = 2
		end),
		"encounters[1].units[2]: hex (2, 3) is already taken",
		"monsters cannot share a hex"
	)
	Check.equal(
		pveError(function(e)
			e[1].units[1].y = 4
		end),
		"encounters[1].units[1]: (2, 4) is off the 7 x 4 board",
		"monsters stand on the 7 x 4 board"
	)
	Check.equal(
		pveError(function(e)
			e[2].round = 1
		end),
		"encounters[2]: stage-round 1-1 is already encounter 1",
		"one encounter per stage-round"
	)
	Check.equal(
		pveError(function(e)
			e[2].guaranteedDrops[1].items = { 99 }
		end),
		"encounters[2].guaranteedDrops[1].items[1]: unknown item 99",
		"drops name real items"
	)
	Check.equal(
		pveError(function(e)
			e[2].guaranteedDrops[1].count = 0
		end),
		"encounters[2].guaranteedDrops[1].count: a guaranteed drop needs a count of 1 or more",
		"guaranteed counts"
	)
	Check.equal(
		pveError(function(_, d)
			d[1].maxGold = 1
		end),
		"defaultDrops[1]: Gold needs 0 <= minGold <= maxGold",
		"gold range"
	)

	Check.equal(
		firstError(mutated(function(c)
			c[102].ability.effects[2].type = "Teleport"
		end)),
		"champions[102].ability.effects[2].type: unknown effect type 'Teleport'",
		"unknown effect type, exact path"
	)
	Check.equal(
		firstError(mutated(function(c)
			c[104].ability.effects[2].target.kind = "Everyone"
		end)),
		"champions[104].ability.effects[2].target.kind: unknown target kind 'Everyone'",
		"unknown target kind, exact path"
	)
	Check.equal(
		firstError(mutated(function(c)
			c[201].ability.effects[1].target.count = nil
		end)),
		"champions[201].ability.effects[1].target.count: 'LowestHpAllies' needs a count of 1 or more",
		"missing count"
	)
	Check.equal(
		firstError(mutated(function(c)
			c[101].traits = { "Gunslinger" }
		end)),
		"champions[101].traits[1]: unknown trait 'Gunslinger'",
		"unknown trait"
	)
	Check.equal(
		firstError(mutated(function(c)
			c[101].traits = { "Bastion" }
		end)),
		"champions[101].traits[1]: 'Bastion' does not list Bit as a member",
		"trait membership is cross-checked"
	)
	Check.equal(
		firstError(mutated(function(c)
			c[105].hp = { 500, 900 }
		end)),
		"champions[105].hp: needs exactly 3 values (1, 2, 3 star)",
		"per-star list length"
	)
	Check.equal(
		firstError(mutated(function(c)
			c[105].hp[2] = 900.5
		end)),
		"champions[105].hp[2]: must be a positive integer",
		"non-integer stat"
	)
	Check.equal(
		firstError(mutated(function(c)
			c[105].role = "Wizard"
		end)),
		"champions[105].role: unknown role 'Wizard'",
		"unknown role"
	)
	Check.equal(
		firstError(mutated(function(c)
			c[102].dps = 5
		end)),
		"champions[102].dps: unknown field",
		"typo'd field names are caught"
	)
	Check.equal(
		firstError(mutated(function(c)
			c[302].ability = c[102].ability
		end)),
		"champions[302].ability: a champion with no mana can never cast",
		"ability without mana"
	)
	Check.equal(
		firstError(mutated(function(c)
			c[102].ability.effects[2].duration = nil
		end)),
		"champions[102].ability.effects[2].duration: missing or not a number / per-star list",
		"missing duration"
	)
	Check.equal(
		firstError(mutated(function(c)
			c[106].ability.effects[2].amount = nil
		end)),
		"champions[106].ability.effects[2].amount: missing or not a number / per-star list",
		"Wound needs an amount"
	)
	Check.equal(
		firstError(mutated(function(c)
			c[102].id = 999
		end)),
		"champions[102].id: 999 does not match its key",
		"id must match key"
	)
	Check.equal(
		firstError(mutated(function(c)
			c[103].name = "Bit"
		end)),
		"champions[103].name: 'Bit' is already used by champion 101",
		"duplicate names"
	)

	local errors = Validate.Champions(
		mutated(function(c)
			c[102].cost = 9
			c[104].range = 0
		end),
		Data.traits
	)
	Check.equal(#errors, 2, "every problem is reported, not just the first")

	local badTraits = clone(Data.traits)
	badTraits.Bastion.breakpoints = { 4, 2 }
	Check.equal(
		Validate.Traits(badTraits)[1],
		"traits[Bastion].breakpoints[2]: must be an integer larger than the one before",
		"breakpoints must ascend"
	)

	Check.equal(#Validate.Champions(Fixtures.library({ Fixtures.champion(1) }), {}), 0, "fixtures are valid data")
end
