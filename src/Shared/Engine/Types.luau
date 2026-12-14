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
	| "EnemiesWithin" -- every enemy within `radius` of the caster
	| "AroundTarget" -- every enemy within `radius` (default 1) of the current target, the target itself excluded
	| "DensestEnemyArea" -- the enemy with the most enemies within `radius` around it (ties: lowest id), and those enemies
	| "PierceLine" -- the current target, then every enemy on the straight line behind it (nearest first)
	| "Cone" -- every enemy in a cone `radius` hexes long toward the current target
	| "TopDamageAlly" -- the ally (not the caster) that dealt the most damage in the last RECENT_TICKS (ties: lowest id)
	| "TopDamageEnemy" -- the targetable enemy that dealt the most damage this fight (ties: lowest id)
	| "FarthestEnemy" -- the targetable enemy farthest from the caster (ties: lowest id)
	| "TargetAndNearest" -- the current target, then the `count` - 1 enemies nearest to IT (ties: lowest id)
	| "RandomEnemy" -- one targetable enemy picked from the fight's random stream
	| "StrongestEnemies" -- the `count` enemies with the highest cost x star (ties: more Health, then lowest id)
	| "Previous" -- the units the previous effect of this cast picked (the living ones)
	| "BestLine" -- the straight line from the caster through an enemy that crosses the most enemies (farthest first)
	| "DensestEnemyAreas" -- the `count` enemies with the most enemies within `radius`, and all of those enemies
	| "RowAllies" -- every living ally in the caster's row (not the caster)
	| "ZoneEnemies" -- inside a Delayed effect: every targetable enemy within the zone's radius of its centre
	| "ZoneAllies" -- inside a Delayed effect: every living ally within the zone's radius of its centre

export type TargetSpec = { kind: TargetKind, count: number?, radius: number? }

export type EffectType =
	"Damage"
	| "Shield"
	| "Heal"
	| "Status"
	| "DoT"
	| "Dash"
	| "Blink"
	| "Steal"
	| "Swap"
	| "ManaSteal"
	| "Duel"
	| "Trap"
	| "Execute"
	| "Summon"
	| "Banish"
	| "Throw"
	| "Echo"
	| "Delayed"
	| "Knockback"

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
	| "Tether" -- amount percent of the damage the holder takes goes to the status source instead
	| "Untargetable" -- enemies cannot pick it as a target (attacks and every effect)
	| "Taunt" -- must target the status source while it lives
	| "Reflect" -- amount percent of the basic-attack damage the holder takes goes back to the attacker as magic damage
	| "Link" -- amount percent of the damage a holder takes is dealt (true) to every other holder of the same link
	| "DeathWard" -- the holder would die: it stays at 1 Health, is untargetable for a moment and heals amount percent
	| "Duel" -- amount percent more damage to the duel partner (the source), `penalty` percent less to everyone else
	| "HealthPercent" -- amount percent more max Health (and Health) while it lasts
	| "DamageHeal" -- heals amount percent of the Health it loses
	| "CcImmune" -- enemy stuns, roots, taunts and displacements do nothing while the source lives
	| "Marked" -- every ally of the source except the source deals amount percent more damage to the holder
	| "Undying" -- the holder cannot drop below 1 Health
	| "AbilityPower" -- flat Ability Power

-- Fields by effect type:
--   Damage: damageType, amount          Shield: amount, duration (ticks)     Heal: amount
--   Status: status, duration (ticks), amount (Wound, AttackSpeed, AttackDamage, ArmorPercent, MagicResistPercent: percent;
--           Armor / MagicResist: flat)
--   DoT:    damageType, amount (total), duration (ticks), visual
-- Extras (docs/PORTING.md "R5 primitives"):
--   any effect: onKill (only after an earlier effect of this cast killed an enemy)
--   Damage: growth (percent more per enemy hit before, compounding), waves + waveInterval (ticks) + waveBonus (percent more
--           per wave in a row that hit the same enemy)
--   Shield: healthPercent (of the caster's max Health, instead of amount), burstDamage + burstRadius + burstType (when the
--           shield breaks or runs out: damage to enemies around its holder, plus everything it absorbed)
--   Heal: overhealShield (ticks): healing past max Health becomes a shield that lasts this long
--   Status: attacks (ends after the holder's next N attacks), stepDamage + stepDuration + maxDuration (longer by stepDuration
--           for every stepDamage the caster dealt to its current target in the last RECENT_TICKS), durationPercent
--   DoT: jumps (when the holder dies the DoT starts again, fresh, on the nearest ally of the holder)
--   Dash: to the hex behind the target (nearest free hex if taken)   Blink: next to the target, which becomes the current target
--   Steal: amount (percent) of each of `stats` ("AttackDamage", "Armor", "MagicResist") moves from the target to the caster
-- Extras (docs/PORTING.md "R7 primitives"):
--   Damage: armorPen (percent of the target's Armor / Magic Resist ignored)
--   Heal: healthPercent (of each target's max Health, instead of amount)
--   Swap: the caster and the (first) target trade hexes
--   ManaSteal: amount mana leaves each target; all of it goes to the caster's ally closest to casting
--   Duel: caster and target duel for `duration`: amount percent more damage to each other, `penalty` percent less to
--         anyone else; if the target dies during it the caster heals winHealPercent of max Health and gains
--         winAttackDamage AD for the rest of the fight
--   Trap: a trap on each target's hex (owned by the caster's side), armed after `delay`, gone `linger` after that; the
--         first enemy standing on an armed trap is rooted for `duration` and takes `amount` damageType damage
--   Execute: a target left below amount percent of max Health dies; growHealth: each execute is logged as a permanent
--         +growHealth max Health for the caster's roster unit (the match applies it after the fight)
--   Damage: falloff (every target after the first takes this percent)
--   DoT: healPercent (the source heals this percent of what each payout took), convertPercent (the holder dies while
--         the DoT runs: it rises for the source's side as a Thrall with this percent of its max Health, no ability)
--   Shield: amount AND healthPercent may be combined (they add up)
--   Summon: `counts` (per cast: the 1st cast raises counts[1], ...; the last repeats) units of `summon` on the free hexes
--         nearest the caster, at the caster's star
--   Banish: each target leaves the fight for `duration`; when it comes back it takes `amount` damageType damage from the
--         caster and dies if that leaves it below executeBelow percent
--   Damage: canCrit (each hit can crit at the caster's crit chance, Mods abilityCrit or not), allyStrike +
--         allyStrikePercent (on every hit the caster's ally of that champion id, if it fights, blinks next to the target
--         and strikes it for that percent of its AD)
--   DoT: healthPercent (per second, of each target's max Health, instead of amount; not scaled by AP)
--   Echo: for `duration` the caster listens: the next ability an enemy within `range` hexes casts is cast again by the
--         caster at `strength` percent, for its side; if none comes, `fallback` (a list of effects) runs when it ends
--   Delayed: a zone on the target area's centre (target radius); `delay` later its `effects` land, on ZoneEnemies /
--         ZoneAllies of that zone (a channel's Delayed is dropped if the channel broke)
--   Throw: the nearest ally with one of `traits` (else the caster) is hurled onto the target area's centre (landing on
--         the free hex nearest it); enemies within the radius of the centre take `amount` damageType damage and are
--         knocked up (stunned) for `duration`
--   Knockback: each target is pushed `range` hexes straight away from the caster (stops at the edge or a taken hex);
--         a displacement (Control: immune / unmovable targets stay)
export type Effect = {
	type: EffectType,
	target: TargetSpec,
	damageType: DamageType?,
	amount: Value?,
	duration: Value?,
	status: StatusKind?,
	visual: string?,
	onKill: boolean?,
	growth: number?,
	waves: number?,
	waveInterval: number?,
	waveBonus: number?,
	healthPercent: Value?,
	burstDamage: Value?,
	burstRadius: number?,
	burstType: DamageType?,
	overhealShield: number?,
	attacks: number?,
	stepDamage: number?,
	stepDuration: number?,
	maxDuration: number?,
	durationPercent: number?,
	jumps: boolean?,
	stats: { string }?,
	armorPen: number?,
	penalty: number?,
	winHealPercent: number?,
	winAttackDamage: Value?,
	delay: number?,
	linger: number?,
	growHealth: number?,
	falloff: number?,
	healPercent: number?,
	convertPercent: Value?,
	counts: { number }?,
	summon: SummonDef?,
	executeBelow: Value?,
	traits: { string }?,
	canCrit: boolean?,
	allyStrike: number?,
	allyStrikePercent: number?,
	effects: { Effect }?,
	fallback: { Effect }?,
	strength: number?,
	range: number?, -- Echo: listening range; Knockback: hexes pushed
	knockUp: boolean?, -- Status Stun: a knock-up (also a displacement: blocked by Mods unmovable)
}

-- One phase of a cycling ability.
export type Phase = { name: string, effects: { Effect } }

-- A unit an ability raises (it fights for the fight only, no mana, no ability).
export type SummonDef = {
	name: string,
	hp: { number },
	ad: { number },
	armor: number,
	mr: number,
	attackSpeed: number,
	range: number,
}

-- recastOnKill: a cast that kills an enemy casts again at once, up to this many extra times.
-- channel: its waves belong to the cast: they stop when the caster dies or leaves the fight. interruptible: an enemy
-- stun or displacement (swap, knock-back) ends the channel too.
export type Ability = {
	name: string,
	trigger: "Mana",
	castTicks: number,
	effects: { Effect },
	recastOnKill: number?,
	channel: boolean?,
	interruptible: boolean?,
	cycle: { Phase }?, -- each cast runs the next phase (then it loops); `effects` is unused then
}

-- A pilot (Hexa): at the start of the fight the ally behind climbs in (leaves the fight); the champion gains
-- healthPercent of the pilot's max Health and the bonus of the pilot's first listed class (per pilot star). When the
-- champion falls the pilot ejects onto its hex and every adjacent enemy is knocked back and stunned for wreckStun.
export type PilotDef = {
	healthPercent: number,
	classes: { [string]: { [string]: { number } } },
	wreckStun: number,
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
	passive: { [string]: Value }?, -- Engine/Mods keys, a value per star allowed (the champion's passive)
	pilot: PilotDef?,
	special: SpecialKind?, -- a unit that is never in the shop pool (plants, Vyolith, the Phaisa Queen)
	slots: number?, -- board slots it takes (default 1)
}

export type SpecialKind = "Plant" | "Reward"

-- What one breakpoint does: mods for the trait's members, for every ally, and for the allies WITHOUT the trait.
-- What one breakpoint does: mods for the trait's members, for every ally, and for the allies WITHOUT the trait; `roles`
-- adds mods to members by their role (Phaisa's mutations).
export type TraitTier = {
	members: { [string]: any }?,
	team: { [string]: any }?,
	others: { [string]: any }?,
	roles: { [string]: { [string]: any } }?,
}

-- unique: a trait only its own champion(s) can have (no emblem). modules: what the trait's Invention can fire (Hexagon).
export type TraitDef = {
	name: string,
	kind: "Origin" | "Class",
	breakpoints: { number },
	members: { string },
	tiers: { TraitTier }, -- one per breakpoint
	unique: boolean?,
	modules: { ModuleDef }?,
}

-- A Hexagon module: `id` says what it does (CombatSimulator.MODULES), the numbers how much.
export type ModuleDef = { id: string, name: string, amount: number, count: number?, duration: number? }

-- What the match knows about a side that the fight needs: the player's level, Selini path and the gold that path has
-- made, and the Hexagon modules installed. Monsters and test boards have none.
-- teamMods: Engine/Mods every unit of the side gets before the bake (signed combat contracts).
export type SideContext = {
	level: number,
	seliniPath: string?,
	seliniGold: number,
	modules: { string },
	teamMods: { [string]: number }?,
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

-- kind: "Component" | "Item" (two components) | "Emblem" (Seed / Orb + a component: gives `trait`, or an effect) |
-- "Prototype" (Najmi offer only) | "Consumable" (Item Remover).
export type ItemDef = {
	id: number,
	name: string,
	component: boolean, -- a component combines with another component; a finished item never combines again
	components: { number }?, -- finished items: the two components it is made of
	stats: ItemStats,
	effects: { [string]: any }?, -- finished items: Engine/Mods keys (what makes the item more than its stats)
	kind: string?,
	trait: string?, -- an emblem: the trait it gives
	tier: number?, -- a prototype: its tier (1..4)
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
-- `bonusHealth`: permanent max Health the roster unit earned in earlier fights (an execute with growHealth).
export type Placement = {
	champion: number,
	star: number,
	x: number,
	y: number,
	unit: number?,
	items: { number }?,
	bonusHealth: number?,
}

-- `traits` turns synergies on (nil = no trait does anything); `items` is needed when a placement carries items.
export type Setup = {
	boardA: { Placement },
	boardB: { Placement },
	seed: number,
	champions: { [number]: ChampionDef },
	traits: { [string]: TraitDef }?,
	items: { [number]: ItemDef }?,
	sides: { A: SideContext?, B: SideContext? }?,
}

-- attacks: the status also ends after the holder's next this-many attacks.
-- penalty (Duel): percent less damage to everyone but the partner; reward (Duel): what the winner gets if the holder dies.
export type DuelReward = { unit: number, healPercent: number, attackDamage: number }
export type Status = {
	kind: StatusKind,
	amount: number,
	expires: number,
	source: number,
	key: string,
	attacks: number?,
	penalty: number?,
	reward: DuelReward?,
	value: number?, -- HealthPercent: the max Health it added
}

-- key: a named shield (refills add to it, up to cap); burst: damage around the holder when it breaks or runs out.
export type Burst = { source: number, amount: number, radius: number, damageType: DamageType }
export type Shield = {
	amount: number,
	expires: number,
	key: string?,
	cap: number?,
	absorbed: number,
	burst: Burst?,
}

export type Dot = {
	key: string,
	source: number,
	damageType: DamageType,
	per: number,
	remainder: number,
	ticksLeft: number,
	nextTick: number,
	visual: string,
	total: number, -- for a jump: the DoT starts again with this total...
	duration: number, -- ...over this many ticks
	jumps: boolean,
	healPercent: number,
	convertPercent: number,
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
	dealt: { { tick: number, target: number, amount: number } }, -- damage dealt in the last RECENT_TICKS
	reviveAt: number?, -- down (0 Health, not dead) until this tick, then it gets up again (Mods revivePercent)
	revived: boolean,
	traits: { string }, -- its champion's traits (the ones the data kept)
	casts: number, -- abilities cast so far this fight
	adjacentBonus: number, -- Armor and Magic Resist it has now from adjacent allies (Mods adjacentAllyResist)
	def: ChampionDef, -- what it was made from (a Thrall copies it)
	summon: boolean, -- raised during the fight: keeps its side alive, but is no survivor for player damage
	outUntil: number?, -- out of the fight (banished, piloting) until this tick: no acting, no being hit, off the grid
	back: Return?, -- what happens when it comes back
	pilot: number?, -- the ally piloting it (out of the fight until it falls)
	flags: { [string]: boolean }, -- once-per-fight things that already happened (ccBreak, dive, heartbreak, lastBeat)
	stacks: { [string]: number }, -- stacking gains (unmovable, adjacentDeaths)
	attacksTaken: number, -- basic attacks that targeted it (Mods parryEvery)
	dodged: { [number]: boolean }, -- attackers whose first attack it already dodged (Mods dodgeFirst)
	rescued: { [number]: boolean }, -- allies it already rescued (Mods rescueBelow)
	marks: { [number]: number }, -- Void Marks on it, per wearer id (Mods markDetonate)
	charges: number, -- charged attacks left after a cast (Mods chargedAttacks)
	spellBonus: number, -- percent more damage on its next cast (Mods killSpellBonus)
	surfaceAt: number?, -- diving (Mods diveBelow) until this tick
	plant: boolean, -- a Nature plant: no survivor, no trait count, not in the team's starting Health
	totalDealt: number, -- damage dealt this fight (Hexagon's Nets pick the top dealers)
}

-- Coming back into the fight: a banish's damage and execute, or a pilot ejecting (wreck).
export type Return = { source: number, damage: number, damageType: DamageType, executeBelow: number }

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
	pending: { Pending }, -- effects that land on a later tick (waves), in the order they were scheduled
	defs: { [number]: ChampionDef }, -- every champion the fight may need (costs for StrongestEnemies)
	traps: { Trap }, -- traps on the board, in the order they were laid
	sanctuaries: { Sanctuary }, -- protected hexes (Mods sanctuaryTicks), in the order they were made
	recasts: { Recast }, -- casts that repeat later (Mods echoCastTicks), in the order they were scheduled
	inventions: { [string]: Invention }?, -- per side: the Hexagon modules its Invention fires
	echoes: { Echo }, -- units listening for an enemy cast, in the order they started
}

export type Trap = {
	x: number,
	y: number,
	side: Side, -- the side that laid it (it catches the other side)
	source: number,
	armAt: number,
	expires: number,
	damage: number,
	damageType: DamageType,
	root: number, -- ticks
}

-- A wave still to come: `bonus` = percent extra per enemy id (the waves in a row that already hit it).
export type Pending = {
	at: number,
	caster: Unit,
	ability: Ability,
	effect: Effect,
	strength: number,
	wave: number,
	bonus: { [number]: number },
	cast: number, -- the caster's cast count when it was scheduled (a channel's waves stop if that cast was broken)
	channel: boolean, -- part of a channel (a copied cast is not)
	zone: Zone?, -- a Delayed effect: where it lands
}

export type Zone = { x: number, y: number, radius: number }

export type Invention = { fires: number, modules: { ModuleDef } }

-- Allies on (x, y) or next to it take `reduction` percent less damage and heal `heal` percent of max Health a second.
export type Sanctuary = {
	x: number,
	y: number,
	side: Side,
	source: number,
	expires: number,
	reduction: number,
	heal: number,
}

-- A cast that repeats at `at` with these effects (a copy: never heard by an Echo, never repeats again).
export type Recast = { at: number, unit: Unit, ability: Ability, strength: number, name: string, effects: { Effect } }

-- A unit listening for an enemy cast (Echo).
export type Echo = {
	unit: Unit,
	expires: number,
	strength: number,
	range: number,
	fallback: { Effect },
	ability: Ability,
}

return {}
