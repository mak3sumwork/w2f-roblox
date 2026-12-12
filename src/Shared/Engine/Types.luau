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

export type StatusKind = "Stun" | "Root" | "Blind" | "Wound" | "AttackSpeed" | "AttackDamage" | "Armor" | "MagicResist"

-- Fields by effect type:
--   Damage: damageType, amount          Shield: amount, duration (ticks)     Heal: amount
--   Status: status, duration (ticks), amount (Wound: percent; AttackSpeed / AttackDamage: percent; Armor / MagicResist: flat)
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
	role: Role,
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

export type TraitDef = {
	name: string,
	kind: "Origin" | "Class",
	breakpoints: { number },
	members: { string },
}

export type Placement = { champion: number, star: number, x: number, y: number }

export type Setup = {
	boardA: { Placement },
	boardB: { Placement },
	seed: number,
	champions: { [number]: ChampionDef },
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
	ad: number,
	armor: number,
	mr: number,
	ap: number,
	attackSpeed: number,
	range: number,
	mana: number,
	manaMax: number,
	critChance: number,
	critDamage: number,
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
}

export type CombatLog = {
	seed: number,
	units: { UnitInfo },
	events: { Event },
	winner: "A" | "B" | "Draw",
	reason: "Wipe" | "Limit",
	endTick: number,
	checksum: number,
}

export type Sim = {
	tick: number,
	units: { Unit },
	grid: { [number]: number },
	rng: Rng.Rng,
	events: { Event },
	overtime: boolean,
}

return {}
