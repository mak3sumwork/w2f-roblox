--!strict
-- Modifiers: what traits and items do to a unit in a fight, as data. Every key is one general primitive the simulator
-- implements once (never "if item == X"). A unit collects mods from its items, its traits' tiers and auras, then the
-- simulator bakes the stats and runs the behaviours.
--
-- How two sources combine: "sum" adds, "max" keeps the larger (timers, intervals, caps), "any" is true if one says so.

export type Mods = { [string]: number | boolean }

local Mods = {}

-- key -> how it merges, what it means. Ticks fields are written in seconds in the JSON (`xSeconds`) and converted.
Mods.KEYS = {
	-- Stats, baked at the start of the fight (flat first, then percent).
	armor = "sum", -- flat Armor
	magicResist = "sum", -- flat Magic Resist
	health = "sum", -- flat max Health
	healthPercent = "sum", -- percent of (base + flat) max Health
	attackDamage = "sum", -- flat AD
	attackDamagePercent = "sum", -- percent of (base + flat) AD
	attackSpeed = "sum", -- percent, added to every other attack speed bonus
	abilityPower = "sum", -- added to AP (everyone starts at 100)
	critChance = "sum", -- percent
	critDamage = "sum", -- percent added to the +40% of a crit
	manaRegen = "sum", -- mana per second (x4 in overtime, none while casting)
	maxMana = "sum", -- added to max mana (units that never cast stay at 0)

	-- Behaviours.
	earlyResist = "sum", -- extra Armor AND Magic Resist until earlyResistTicks
	earlyResistTicks = "max",
	abilityCrit = "any", -- ability damage can crit (rolled per hit)
	abilityDamage = "sum", -- percent more ability damage (Damage and DoT effects)
	damagePerEnemyDeath = "sum", -- percent more damage dealt per enemy that died this fight
	executeBelow = "max", -- its attacks and ability hits kill an enemy left below this percent of max Health
	manaOnTakedown = "sum", -- mana when an enemy it damaged in the last 3 s dies
	attackSpeedPerAttack = "sum", -- percent attack speed per attack (stacks)...
	attackStacksMax = "max", -- ...up to this many attacks
	fullStacksDamageReduction = "sum", -- percent less damage taken while the attack stacks are full
	sameTargetDamage = "sum", -- percent more attack damage per previous attack in a row on the same target...
	sameTargetMax = "max", -- ...up to this many
	healingReceived = "sum", -- percent stronger heals received
	shieldingReceived = "sum", -- percent stronger shields received
	rallyHeal = "max", -- team lost another rallyStep percent of its starting Health: heal this percent of max Health...
	rallyMana = "max", -- ...and gain this much mana...
	rallySmite = "max", -- ...and every enemy takes this percent of ITS max Health as true damage (once per rally)
	rallyStep = "max",
	rallyMax = "max", -- at most this many rallies per fight
	manaOnShieldBreak = "sum", -- mana each time a shield on it is broken by damage
	damageReductionWithAllies = "sum", -- percent less damage taken while another ally lives
	lastStandingHeal = "sum", -- when it is the last ally alive (once): heal this percent of max Health...
	lastStandingAttackSpeed = "sum", -- ...and gain this much attack speed for the rest of the fight
	twinShotEvery = "max", -- every Nth attack fires a second bullet at the same target...
	twinShotDamage = "sum", -- ...for this percent of the first bullet's damage
	attackWound = "max", -- every bullet it fires Wounds (percent less healing)...
	attackWoundTicks = "max", -- ...for this long
	pulseTicks = "max", -- every pulseTicks: ...
	pulseHeal = "sum", -- ...heal this percent of max Health...
	pulseDamage = "sum", -- ...and deal this percent of max Health as magic damage to every adjacent enemy
	rowManaRegen = "sum", -- at the start of the fight every ally in its row (itself too) gains this mana per second...
	rowMagicResist = "sum", -- ...and this much Magic Resist

	-- Champion passives (a champion's `passive`; a value may be per star).
	revivePercent = "max", -- the first time it drops to 0 Health it is down, not dead, then gets up with this percent...
	reviveTicks = "max", -- ...after this long, on the same hex
	castOnDeath = "any", -- casts its ability the moment it dies
	rallyRecast = "max", -- every rally of its team casts its ability again at this percent strength
	openingLeap = "any", -- at the start of the fight jumps behind the farthest enemy...
	openingUntargetableTicks = "max", -- ...and is untargetable this long
	startShieldPercent = "max", -- starts with a shield of this percent of max Health that never runs out...
	attackShieldPercent = "max", -- ...and each of its attacks refills it by this percent (up to the starting size)
	noHeal = "any", -- cannot be healed
	rocketAfter = "max", -- after this many attacks every attack fires rocketCount rockets instead...
	rocketCount = "max",
	rocketDamage = "max", -- ...of this much physical damage each, at random enemies (each can crit)
	adjacentAllyResist = "max", -- this much Armor AND Magic Resist per adjacent living ally...
	adjacentAllyMax = "max", -- ...counting at most this many allies (checked every tick)
	splashEvery = "max", -- every Nth attack also hits the enemy nearest its target...
	splashDamage = "max", -- ...for this percent of its Attack Damage (physical)
	omnivamp = "sum", -- heals this percent of all damage it deals (after mitigation)
	damageAmp = "sum", -- percent more damage dealt
	rallyManaBonus = "sum", -- its team rallies: this much more mana (on top of rallyMana)

	-- Items (docs/design/ITEMS.md; each is one behaviour, implemented once).
	spellReduction = "sum", -- percent less damage from enemy abilities (spells, DoTs, bursts, traps)
	manaWhenHitBySpell = "sum", -- mana each time an enemy ability hits it
	spellShieldPercent = "sum", -- an enemy ability hits it: a shield of this percent of the hit...
	spellShieldTicks = "max", -- ...for this long...
	apWhenHitBySpell = "sum", -- ...and this much Ability Power for the rest of the fight (stacks)
	adjacentDeathAttackDamage = "sum", -- an adjacent ally dies: this percent more AD for the fight (stacks)...
	adjacentDeathResist = "sum", -- ...and this much Armor and Magic Resist
	guardBehind = "max", -- while it lives, an ally on a hex directly behind it takes this percent less damage
	ccBreakAttackSpeed = "max", -- first enemy crowd control: immune for the fight and this much attack speed
	critInterrupt = "any", -- its crits interrupt a cast in progress (the victim keeps half its mana)
	rescueBelow = "max", -- once per ally: an ally within rescueRange drops below this percent of max Health...
	rescueRange = "max",
	rescueShieldPercent = "max", -- ...it is pulled next to the holder and shielded for this percent of the holder's max Health...
	rescueShieldTicks = "max", -- ...for this long
	castManaShare = "sum", -- each cast: it and its adjacent ally closest to casting gain this much mana
	killMana = "sum", -- it kills an enemy: this much mana...
	killSpellBonus = "max", -- ...and its next cast deals this percent more damage
	jetEvery = "max", -- every Nth attack a jet through the target and jetReach hexes behind it...
	jetReach = "max",
	jetDamage = "sum", -- ...for this much magic damage...
	jetManaBurn = "sum", -- ...and every enemy hit loses this much mana
	echoCastTicks = "max", -- this long after each cast it casts again...
	echoCastStrength = "max", -- ...at this percent strength
	dodgeFirst = "any", -- the first basic attack of each enemy against it misses
	diveBelow = "max", -- once, below this percent of max Health: untargetable for diveTicks...
	diveTicks = "max",
	diveHeal = "max", -- ...heals this percent of max Health...
	diveKnockTicks = "max", -- ...then knocks up adjacent enemies this long
	lastBeatTicks = "max", -- once, a killing blow leaves it at 1 Health and it cannot drop lower for this long...
	lastBeatAttackSpeed = "max", -- ...with this much attack speed
	rangeBonus = "max", -- added to attack range
	farDistance = "max", -- attacks on enemies at least this far away...
	farDamage = "sum", -- ...deal this percent more
	chargedAttacks = "max", -- after each cast its next N attacks...
	chainCount = "max", -- ...also hit this many enemies nearest the target...
	chainDamage = "sum", -- ...for this much magic damage
	heartbreakBelow = "max", -- once, below this percent of max Health: heals and shields from allies stop working...
	heartbreakAttackSpeed = "max", -- ...and it gains this much attack speed...
	heartbreakOmnivamp = "max", -- ...and this much omnivamp for the rest of the fight
	unmovable = "sum", -- enemies cannot move or knock it up; each try gives this much Armor and Magic Resist (stacks)
	parryEvery = "max", -- every Nth basic attack against it does nothing, and it strikes back for 100% of its AD
	sanctuaryTicks = "max", -- its starting hex is a sanctuary this long: allies on it or next to it...
	sanctuaryReduction = "max", -- ...take this percent less damage...
	sanctuaryHeal = "max", -- ...and heal this percent of max Health per second
	critImmune = "any", -- cannot be critically struck
	critShred = "sum", -- its crits remove this much Armor from the target for the fight (stacks)
	markDetonate = "max", -- every attack marks the target; at this many marks they detonate...
	markDamage = "sum", -- ...for this much magic damage...
	markWound = "max", -- ...and Wound this percent...
	markWoundTicks = "max", -- ...for this long
	ignoreShields = "any", -- its damage skips shields
	deathRetribution = "sum", -- when it dies its killer takes this percent of its max Health as true damage
	spellShred = "sum", -- each of its ability hits removes this much Magic Resist (stacks)...
	spellShredMax = "max", -- ...up to this many times
	zeroResistBonus = "sum", -- percent more ability damage to targets with 0 Magic Resist
	bookEvery = "max", -- every Nth cast is at double strength
	critMarkTicks = "max", -- its crits mark the target this long: every other ally deals...
	critMarkAmp = "max", -- ...this percent more damage to it
	fickle = "any", -- rolls one random bonus at the start of each fight

	-- Origins (docs/design/ROSTER_V2.md "Traits"). Keys marked (match) are read by the match, not by the fight.
	armorPercent = "sum", -- percent more Armor (baked after flat bonuses)
	magicResistPercent = "sum", -- percent more Magic Resist
	soulEcho = "sum", -- percent of the damage it deals echoes as magic damage on the same target (Lost Souls)
	enemyManaTax = "max", -- enemies need this much more mana to cast (Soul Zone)
	regenPercent = "sum", -- heals this percent of max Health every second
	trueDamagePercent = "sum", -- this percent of the damage it deals is dealt again as true damage
	spellMrShred = "max", -- its ability hits take this percent of the target's Magic Resist...
	spellMrShredTicks = "max", -- ...for this long
	seliniBase = "max", -- Selini: percent more AD and AP...
	seliniPerLevel = "max", -- ...plus this percent per player level (Enlightenment path)...
	seliniPerGoldTenths = "max", -- ...or this many tenths of a percent per gold the path made (Prosperity path)
	seliniXp = "max", -- (match) XP after every player combat (Enlightenment)
	seliniTakedowns = "max", -- (match) Selini takedowns per gold (Prosperity)
	starDustPercent = "max", -- (match) Najmi star dust gain, percent
	moduleSlots = "max", -- (match) Hexagon modules the player may install
	inventionFires = "max", -- the Invention fires its modules this many times (at 8 s, then 16 s)
	plantKinds = "max", -- (match) Nature plants on the board: 1 Stonebark, 2 + Blossom, 3 + Protector
	plantHealthPercent = "max", -- the side's plants get this percent more max Health
	phaisaReward = "max", -- (match) 1: Vyolith joins after 2 player combats; 2: the Phaisa Queen is offered at level 9+
	allyTakedownMana = "max", -- mana when an ally of champion allyTakedownFrom gets a takedown...
	allyTakedownFrom = "max",
	allyCastFrom = "max", -- an ally of this champion id casts: this unit gets...
	allyCastShieldPercent = "max", -- ...a shield of this percent of its max Health...
	allyCastShieldTicks = "max", -- ...for this long (written in seconds)...
	allyCastMana = "max", -- ...and this much mana
	pilotSeat = "any", -- its pilot seat works (champion `pilot`)

	-- Special units.
	tauntAdjacent = "any", -- adjacent enemies must attack it
	deathStunCount = "max", -- when it dies it stuns this many nearest enemies...
	deathStunTicks = "max", -- ...for this long
	noAttack = "any", -- never attacks, moves or casts on its own
	bloomTicks = "max", -- every bloomTicks while it lives, allies with the Nature trait gain AD and AP: first bloomBase...
	bloomBase = "max",
	bloomStep = "max", -- ...then this much more each time
	natureDeathAttackSpeed = "max", -- a Nature ally dies: this much attack speed...
	natureDeathTicks = "max", -- ...for this long
	healthPerLevel = "max", -- percent more max Health per player level
	intervalCastTicks = "max", -- casts its ability every this many ticks (no mana)
	cleave = "max", -- its attacks also hit enemies adjacent to the target for this percent
	attackCastEvery = "max", -- every Nth attack it casts its ability (no mana)
	startCcImmune = "any", -- immune to crowd control the whole fight
	classCountsTwice = "any", -- counts twice for each of its class traits (Orb of Echoes)
	extraBoardSlot = "sum", -- (match) on a board unit: the player may field this many more units (Crown of the Seed)

	-- Najmi Prototypes.
	pulseAttackEvery = "max", -- every Nth attack a pulse: pulseAttackDamage magic damage to enemies within...
	pulseAttackDamage = "sum",
	pulseAttackRadius = "max", -- ...this many hexes of the holder
	startUntargetableTicks = "max", -- untargetable this long at the start...
	ambushCritBonus = "max", -- ...and its first attack after that is a crit for this percent more
	spellPullRadius = "max", -- its ability hits pull enemies within this many hexes of the target one hex toward it
	columnAmp = "sum", -- it and every ally that starts in its column deal this percent more damage
	deathExplosion = "max", -- when it dies: this percent of its max Health as magic damage to enemies within...
	deathExplosionRadius = "max", -- ...this many hexes
	startManaPercent = "max", -- starts the fight with this percent of its max mana
}

function Mods.new(): Mods
	return {}
end

-- Adds `from` into `into` following each key's merge rule.
function Mods.Add(into: Mods, from: Mods)
	for key, value in from do
		local rule = Mods.KEYS[key]
		assert(rule ~= nil, `Mods: unknown key {key}`)
		local old = into[key]
		if rule == "any" then
			into[key] = old == true or value == true
		elseif old == nil then
			into[key] = value
		elseif rule == "sum" then
			into[key] = (old :: number) + (value :: number)
		else
			into[key] = math.max(old :: number, value :: number)
		end
	end
end

function Mods.Get(m: Mods, key: string): number
	local v = m[key]
	return if type(v) == "number" then v else 0
end

function Mods.Has(m: Mods, key: string): boolean
	return m[key] == true
end

-- A champion passive at one star level: per-star lists become that star's value.
function Mods.AtStar(passive: { [string]: any }, star: number): Mods
	local out: Mods = {}
	for k, v in passive do
		out[k] = if type(v) == "table" then v[star] else v
	end
	return out
end

-- Every problem with a mods table, with its path (empty = valid). `perStar` allows { 1-star, 2-star, 3-star } values.
function Mods.Validate(m: any, path: string, perStar: boolean?): { string }
	local errors: { string } = {}
	if type(m) ~= "table" then
		return { `{path}: must be a table` }
	end
	local keys: { string } = {}
	for k in m do
		table.insert(keys, tostring(k))
	end
	table.sort(keys)
	for _, key in keys do
		local rule = Mods.KEYS[key]
		local v = m[key]
		if rule == nil then
			table.insert(errors, `{path}.{key}: unknown modifier`)
		elseif rule == "any" then
			if v ~= true then
				table.insert(errors, `{path}.{key}: must be true`)
			end
		elseif perStar and type(v) == "table" then
			if #v ~= 3 then
				table.insert(errors, `{path}.{key}: per-star list needs exactly 3 values`)
			end
			for i, n in ipairs(v) do
				if type(n) ~= "number" or n ~= n // 1 or n <= 0 then
					table.insert(errors, `{path}.{key}[{i}]: must be a positive integer`)
				end
			end
		elseif type(v) ~= "number" or v ~= v // 1 or v <= 0 then
			table.insert(errors, `{path}.{key}: must be a positive integer`)
		end
	end
	local function pair(a: string, b: string)
		if (m[a] == nil) ~= (m[b] == nil) then
			table.insert(errors, `{path}: {a} and {b} go together`)
		end
	end
	pair("earlyResist", "earlyResistTicks")
	pair("attackSpeedPerAttack", "attackStacksMax")
	pair("sameTargetDamage", "sameTargetMax")
	pair("twinShotEvery", "twinShotDamage")
	pair("attackWound", "attackWoundTicks")
	pair("rallyStep", "rallyMax")
	pair("revivePercent", "reviveTicks")
	pair("openingLeap", "openingUntargetableTicks")
	pair("rocketAfter", "rocketDamage")
	pair("rocketAfter", "rocketCount")
	pair("adjacentAllyResist", "adjacentAllyMax")
	pair("spellShieldPercent", "spellShieldTicks")
	pair("adjacentDeathAttackDamage", "adjacentDeathResist")
	pair("rescueBelow", "rescueRange")
	pair("rescueBelow", "rescueShieldPercent")
	pair("rescueBelow", "rescueShieldTicks")
	pair("killMana", "killSpellBonus")
	pair("jetEvery", "jetDamage")
	pair("jetEvery", "jetReach")
	pair("echoCastTicks", "echoCastStrength")
	pair("diveBelow", "diveTicks")
	pair("diveBelow", "diveHeal")
	pair("diveBelow", "diveKnockTicks")
	pair("lastBeatTicks", "lastBeatAttackSpeed")
	pair("farDistance", "farDamage")
	pair("chargedAttacks", "chainCount")
	pair("chargedAttacks", "chainDamage")
	pair("heartbreakBelow", "heartbreakAttackSpeed")
	pair("heartbreakBelow", "heartbreakOmnivamp")
	pair("sanctuaryTicks", "sanctuaryReduction")
	pair("sanctuaryTicks", "sanctuaryHeal")
	pair("markDetonate", "markDamage")
	pair("markDetonate", "markWound")
	pair("markDetonate", "markWoundTicks")
	pair("spellShred", "spellShredMax")
	pair("critMarkTicks", "critMarkAmp")
	pair("spellMrShred", "spellMrShredTicks")
	pair("allyTakedownMana", "allyTakedownFrom")
	pair("allyCastFrom", "allyCastShieldPercent")
	pair("allyCastFrom", "allyCastShieldTicks")
	pair("allyCastFrom", "allyCastMana")
	pair("deathStunCount", "deathStunTicks")
	pair("bloomTicks", "bloomBase")
	pair("bloomTicks", "bloomStep")
	pair("natureDeathAttackSpeed", "natureDeathTicks")
	pair("pulseAttackEvery", "pulseAttackDamage")
	pair("pulseAttackEvery", "pulseAttackRadius")
	pair("startUntargetableTicks", "ambushCritBonus")
	pair("deathExplosion", "deathExplosionRadius")
	pair("splashEvery", "splashDamage")
	if m.attackShieldPercent ~= nil and m.startShieldPercent == nil then
		table.insert(errors, `{path}: attackShieldPercent refills the startShieldPercent shield`)
	end
	if m.pulseTicks == nil and (m.pulseHeal ~= nil or m.pulseDamage ~= nil) then
		table.insert(errors, `{path}: pulseHeal / pulseDamage need pulseTicks`)
	end
	if m.rallyStep == nil and (m.rallyHeal ~= nil or m.rallyMana ~= nil or m.rallySmite ~= nil) then
		table.insert(errors, `{path}: rally effects need rallyStep and rallyMax`)
	end
	if m.fullStacksDamageReduction ~= nil and m.attackStacksMax == nil then
		table.insert(errors, `{path}: fullStacksDamageReduction needs attack stacks`)
	end
	return errors
end

return Mods
