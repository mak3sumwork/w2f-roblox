--!strict
-- Every data shape of the engine.

local Rng = require("./Rng")

export type Side = "A" | "B"
export type DamageType = "Physical" | "Magic" | "True"
export type Role = "Tank" | "Fighter" | "Assassin" | "Marksman" | "Caster" | "Support"

-- A value that can differ per star: a plain number, or { 1-star, 2-star, 3-star }.
export type Value = number | { number }

export type TargetKind =
	"Self"
	| "CurrentTarget"
	| "LowestHpEnemy"
	| "HighestHpEnemy"
	| "AllEnemies"
	| "AllAllies"
	| "LowestHpAllies"
	| "AdjacentEnemies"
	| "NearestEnemies"

export type TargetSpec = { kind: TargetKind, count: number? }

export type EffectType = "Damage" | "Shield" | "Heal" | "Status" | "DoT"

export type StatusKind =
	"Stun"
	| "Root"
	| "Blind"
	| "Wound"
	| "AttackSpeed"
	| "AttackDamage"
	| "Armor"
	| "MagicResist"
	| "ArmorPercent"
	| "MagicResistPercent"

-- Fields by effect type:
--   Damage: damageType, amount          Shield: amount, duration (ticks)     Heal: amount
--   Status: status, duration (ticks), amount (Wound, AttackSpeed, AttackDamage, ArmorPercent, MagicResistPercent: percent;
--           Armor / MagicResist: flat)
--   DoT:    damageType, amount (total), duration (ticks), visual
export type Effect = {
	type: EffectType,
	target: TargetSpec,
	damageType: DamageType?,
	amount: Value?,
	duration: Value?,
	status: StatusKind?,
	visual: string?,
}

export type Ability = {
	name: string,
	trigger: "Mana",
	castTicks: number,
	effects: { Effect },
}

export type ChampionDef = {
	id: number,
	name: string,
	cost: number,
	role: Role?, -- nil only for monsters
	traits: { string },
	hp: { number },
	ad: { number },
	armor: number,
	mr: number,
	attackSpeed: number, -- hundredths of an attack per second (75 = 0.75)
	range: number,
	mana: { start: number, max: number }, -- max 0 = no mana, never casts
	ability: Ability?,
}

-- What one breakpoint does: mods for the trait's members, for every ally, and for the allies WITHOUT the trait.
export type TraitTier = { members: { [string]: any }?, team: { [string]: any }?, others: { [string]: any }? }

export type TraitDef = {
	name: string,
	kind: "Origin" | "Class",
	breakpoints: { number },
	members: { string },
	tiers: { TraitTier }, -- one per breakpoint
}

-- What an item adds to its holder. Every field is present (0 when the item gives none of it).
export type ItemStats = {
	magicResist: number,
	manaRegen: number, -- mana per second
	attackDamage: number, -- flat
	armor: number,
	attackSpeed: number, -- percent
	abilityPower: number, -- added to AP (everyone starts at 100)
	critChance: number, -- percent
	health: number,
}

export type ItemDef = {
	id: number,
	name: string,
	component: boolean, -- a component combines with another component; a finished item never combines again
	components: { number }?, -- finished items: the two components it is made of
	stats: ItemStats,
	effects: { [string]: any }?, -- finished items: Engine/Mods keys (what makes the item more than its stats)
}

-- A drop-table line. Gold pays minGold..maxGold, Champion draws a copy of one of `costs` from the pool, Item one of `items`.
export type DropLine = {
	type: "Gold" | "Champion" | "Item",
	weight: number, -- random drops pick a line by weight; guaranteed drops ignore it
	count: number, -- guaranteed drops pay the line this many times
	minGold: number?,
	maxGold: number?,
	costs: { number }?,
	items: { number }?,
}

export type MonsterPlacement = { monster: number, star: number, x: number, y: number }

export type Encounter = {
	id: number,
	name: string,
	stage: number, -- 0 = any stage
	round: number, -- round within the stage, 0 = any
	units: { MonsterPlacement }, -- the player's board coordinates (x 0..6, y 0..3, y = 3 the front row)
	drops: { DropLine }?, -- nil = the default drop table
	guaranteedDrops: { DropLine },
}

-- `unit` is the owner's roster unit id (nil for monsters and test boards); it is copied to the log so a viewer can
-- tell which roster unit is which fighter.
export type Placement = { champion: number, star: number, x: number, y: number, unit: number?, items: { number }? }

-- `traits` turns synergies on (nil = no trait does anything); `items` is needed when a placement carries items.
export type Setup = {
	boardA: { Placement },
	boardB: { Placement },
	seed: number,
	champions: { [number]: ChampionDef },
	traits: { [string]: TraitDef }?,
	items: { [number]: ItemDef }?,
}

export type Status = { kind: StatusKind, amount: number, expires: number, source: number, key: string }

export type Shield = { amount: number, expires: number }

export type Dot = {
	key: string,
	source: number,
	damageType: DamageType,
	per: number,
	remainder: number,
	ticksLeft: number,
	nextTick: number,
	visual: string,
}

export type Unit = {
	id: number,
	side: Side,
	champion: number,
	name: string,
	star: number,
	x: number,
	y: number,
	hp: number,
	maxHp: number,
	ad: number, -- with bonuses (items, traits)
	baseAd: number, -- the star's AD: physical abilities scale with current AD / baseAd
	armor: number,
	mr: number,
	ap: number,
	attackSpeed: number,
	attackSpeedBonus: number, -- percent, from mods (added to statuses and stacks)
	range: number,
	mana: number,
	manaMax: number,
	manaRegen: number, -- per second
	manaFraction: number, -- regen carried between ticks (thirtieths of a mana)
	critChance: number,
	critDamage: number,
	mods: { [string]: number | boolean }, -- Engine/Mods: everything traits and items do
	startRow: number,
	attackCount: number,
	attackStacks: number,
	streakTarget: number?,
	streakCount: number,
	recentHits: { [number]: number }, -- enemy id -> last tick it damaged this unit (takedowns)
	lastStandingDone: boolean,
	ability: Ability?,
	target: number?,
	attackReady: number, -- tick of the next basic attack
	castUntil: number, -- locked in a cast animation while tick < castUntil (no acting, no mana)
	moveUntil: number, -- walking to the next hex while tick < moveUntil (no acting)
	pathRetry: number, -- no route was found: no new search before this tick
	damageTaken: number, -- PRE-mitigation damage taken this tick (turned into mana at the end of the resolve phase)
	shields: { Shield },
	statuses: { Status },
	dots: { Dot },
	dead: boolean,
	lastHitBy: number?,
}

-- An event of the combat log. `t` is the event type, `tick` the tick of impact.
export type Event = { [string]: any }

export type UnitInfo = {
	id: number,
	side: Side,
	champion: number,
	name: string,
	star: number,
	x: number,
	y: number,
	hp: number,
	maxHp: number,
	mana: number,
	manaMax: number,
	range: number,
	unit: number?, -- the owner's roster unit id (Placement.unit)
	items: { number }?, -- the items it fights with (Placement.items)
}

export type TraitCount = { name: string, count: number, tier: number }

export type CombatLog = {
	seed: number,
	units: { UnitInfo },
	events: { Event },
	winner: "A" | "B" | "Draw",
	reason: "Wipe" | "Limit",
	endTick: number,
	survivors: { A: number, B: number }, -- units alive at the end, per side (player damage counts the winner's)
	traits: { A: { TraitCount }, B: { TraitCount } }, -- every trait on each side, with its count and tier (0 = inactive)
	checksum: number,
}

export type Sim = {
	tick: number,
	units: { Unit },
	grid: { [number]: number },
	rng: Rng.Rng,
	events: { Event },
	overtime: boolean,
	deaths: { A: number, B: number }, -- units of each side that died so far
	teamMaxHp: { A: number, B: number }, -- each side's total max Health at the start
	rallies: { A: number, B: number }, -- team-Health-loss rallies fired so far
}

return {}
