--!strict
-- What a unit's stats are before a fight starts, for the HUD's unit tooltip. Pure: it asks the engine itself
-- (`CombatSimulator.Prepare` of the board against nobody), so traits, items, passives and origin context are baked
-- exactly as the fight would bake them, and the tooltip can never drift from the rules. A bench or shop unit is
-- prepared alone (no traits: it is not fielded), like the fight would see it if it stood there with its items.

local CombatSimulator = require("../Engine/CombatSimulator")
local Fixed = require("../Engine/Fixed")
local Statuses = require("../Engine/Statuses")
local Types = require("../Engine/Types")
local Unit = require("../Engine/Unit")

export type Stats = {
	maxHp: number,
	mana: number, -- starting mana
	manaMax: number, -- 0 = never casts
	manaRegen: number, -- per second
	ad: number,
	ap: number,
	armor: number,
	mr: number,
	attackSpeed: number, -- hundredths of an attack per second, bonuses in (75 = 0.75)
	critChance: number, -- percent
	critDamage: number, -- percent (140 = a crit deals 140%)
	range: number,
}

-- A unit the way the views carry it (roster id, champion, star, owner coordinates, items).
export type UnitLike = {
	id: number,
	champion: number,
	star: number,
	x: number,
	y: number,
	items: { number },
	bonusHealth: number?,
}

export type Library = {
	champions: { [number]: Types.ChampionDef },
	traits: { [string]: Types.TraitDef },
	items: { [number]: Types.ItemDef },
}

local UnitStats = {}

-- The simulator's champion library: champions + monsters + specials (ids never collide: Data validates it).
function UnitStats.Library(
	champions: { [number]: Types.ChampionDef },
	monsters: { [number]: Types.ChampionDef },
	specials: { [number]: Types.ChampionDef },
	traits: { [string]: Types.TraitDef },
	items: { [number]: Types.ItemDef }
): Library
	local all: { [number]: Types.ChampionDef } = table.clone(champions)
	for id, def in monsters do
		all[id] = def
	end
	for id, def in specials do
		all[id] = def
	end
	return { champions = all, traits = traits, items = items }
end

local function read(u: Types.Unit): Stats
	return {
		maxHp = u.maxHp,
		mana = u.mana,
		manaMax = u.manaMax,
		manaRegen = u.manaRegen,
		ad = Unit.AttackDamage(u),
		ap = Unit.AbilityPower(u),
		armor = Unit.Armor(u),
		mr = Unit.MagicResist(u),
		attackSpeed = Fixed.PercentOf(u.attackSpeed, 100 + u.attackSpeedBonus + Statuses.Sum(u, "AttackSpeed")),
		critChance = u.critChance,
		critDamage = u.critDamage,
		range = u.range,
	}
end

local function placement(u: UnitLike, x: number, y: number): Types.Placement
	return {
		champion = u.champion,
		star = u.star,
		x = x,
		y = y,
		unit = u.id,
		items = table.clone(u.items),
		bonusHealth = u.bonusHealth,
	}
end

-- Stats of every unit on a board (owner coordinates, rows 0..3), by roster unit id. `side` = the owner's level, Selini
-- path and modules when known (another player's private origin state is not: pass only their level).
function UnitStats.Board(lib: Library, board: { UnitLike }, side: Types.SideContext?): { [number]: Stats }
	local out: { [number]: Stats } = {}
	if #board == 0 then
		return out
	end
	local placements: { Types.Placement } = {}
	for _, u in board do
		if lib.champions[u.champion] then
			table.insert(placements, placement(u, u.x, u.y))
		end
	end
	local prepared = CombatSimulator.Prepare({
		boardA = placements,
		boardB = {},
		seed = 1,
		champions = lib.champions,
		traits = lib.traits,
		items = lib.items,
		sides = { A = side, B = nil },
	})
	for _, u in prepared.sim.units do
		local id = prepared.refs[u.id]
		if id and u.side == "A" and not u.summon then
			out[id] = read(u)
		end
	end
	return out
end

-- Stats of one unit on its own (bench, shop card): items count, traits do not.
function UnitStats.Alone(lib: Library, u: UnitLike): Stats?
	if lib.champions[u.champion] == nil then
		return nil
	end
	local prepared = CombatSimulator.Prepare({
		boardA = { placement(u, 3, 0) },
		boardB = {},
		seed = 1,
		champions = lib.champions,
		items = lib.items,
	})
	for _, unit in prepared.sim.units do
		if prepared.refs[unit.id] == u.id and not unit.summon then
			return read(unit)
		end
	end
	return nil
end

return UnitStats
