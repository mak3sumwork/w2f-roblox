--!strict
-- Checks data tables and reports every problem with its exact path, like `champions[104].ability.effects[2].target.kind`.

local Ability = require("../Engine/Ability")
local Mods = require("../Engine/Mods")
local Statuses = require("../Engine/Statuses")
local Targeting = require("../Engine/Targeting")
local Types = require("../Engine/Types")

local Validate = {}

local ROLES = { Tank = true, Fighter = true, Assassin = true, Marksman = true, Caster = true, Support = true }
local DAMAGE_TYPES = { Physical = true, Magic = true, True = true }
local TRAIT_KINDS = { Origin = true, Class = true }

local CHAMPION_FIELDS = {
	"id",
	"name",
	"cost",
	"role",
	"traits",
	"hp",
	"ad",
	"armor",
	"mr",
	"attackSpeed",
	"range",
	"mana",
	"ability",
	"passive",
	"pilot",
	"special",
	"slots",
}
local ABILITY_FIELDS =
	{ "name", "trigger", "castTicks", "effects", "recastOnKill", "channel", "interruptible", "cycle" }
local EFFECT_FIELDS = {
	"type",
	"target",
	"damageType",
	"amount",
	"duration",
	"status",
	"visual",
	"onKill",
	"growth",
	"waves",
	"waveInterval",
	"waveBonus",
	"healthPercent",
	"burstDamage",
	"burstRadius",
	"burstType",
	"overhealShield",
	"attacks",
	"stepDamage",
	"stepDuration",
	"maxDuration",
	"durationPercent",
	"jumps",
	"stats",
	"armorPen",
	"penalty",
	"winHealPercent",
	"winAttackDamage",
	"delay",
	"linger",
	"growHealth",
	"falloff",
	"healPercent",
	"convertPercent",
	"counts",
	"summon",
	"executeBelow",
	"traits",
	"canCrit",
	"allyStrike",
	"allyStrikePercent",
	"effects",
	"fallback",
	"strength",
	"range",
	"knockUp",
}
local TARGET_FIELDS = { "kind", "count", "radius" }

-- Extra effect fields and the effect types that may use them.
local ONLY_FOR: { [string]: { [string]: boolean } } = {
	growth = { Damage = true },
	waves = { Damage = true },
	waveInterval = { Damage = true },
	waveBonus = { Damage = true },
	healthPercent = { Shield = true, Heal = true, DoT = true },
	burstDamage = { Shield = true },
	burstRadius = { Shield = true },
	burstType = { Shield = true },
	overhealShield = { Heal = true },
	attacks = { Status = true },
	stepDamage = { Status = true },
	stepDuration = { Status = true },
	maxDuration = { Status = true },
	durationPercent = { Status = true },
	jumps = { DoT = true },
	stats = { Steal = true },
	armorPen = { Damage = true },
	penalty = { Duel = true },
	winHealPercent = { Duel = true },
	winAttackDamage = { Duel = true },
	delay = { Trap = true, Delayed = true },
	linger = { Trap = true },
	growHealth = { Execute = true },
	falloff = { Damage = true },
	healPercent = { DoT = true },
	canCrit = { Damage = true },
	allyStrike = { Damage = true },
	allyStrikePercent = { Damage = true },
	effects = { Delayed = true },
	fallback = { Echo = true },
	strength = { Echo = true },
	range = { Echo = true, Knockback = true },
	knockUp = { Status = true },
	convertPercent = { DoT = true },
	counts = { Summon = true },
	summon = { Summon = true },
	executeBelow = { Banish = true },
	traits = { Throw = true },
}

-- Optional positive integers (when present).
local POSITIVE = {
	"growth",
	"waveInterval",
	"waveBonus",
	"burstRadius",
	"overhealShield",
	"attacks",
	"stepDamage",
	"stepDuration",
	"maxDuration",
	"durationPercent",
	"penalty",
	"winHealPercent",
	"linger",
	"growHealth",
	"falloff",
	"healPercent",
	"allyStrike",
	"allyStrikePercent",
	"strength",
	"range",
}
local TRAIT_FIELDS = { "name", "kind", "breakpoints", "members", "tiers", "unique", "modules" }
local MODULE_FIELDS = { "id", "name", "amount", "count", "duration" }
-- The module ids CombatSimulator.MODULES implements.
Validate.MODULE_IDS =
	{ Overload = true, BlastShield = true, Nets = true, EMP = true, Overclock = true, Oscillator = true }
local SUMMON_FIELDS = { "name", "hp", "ad", "armor", "mr", "attackSpeed", "range" }
local PILOT_FIELDS = { "healthPercent", "classes", "wreckStun" }
-- What a pilot's class may give (CombatSimulator.PILOT_BONUS implements each).
local PILOT_BONUSES =
	{ omnivamp = true, damageAmp = true, critChance = true, manaRegen = true, attackDamagePercent = true }
local TIER_FIELDS = { "members", "team", "others", "roles" }

local function isInt(v: any): boolean
	return type(v) == "number" and v == math.floor(v)
end

local function setOf(list: { string }): { [string]: boolean }
	local s: { [string]: boolean } = {}
	for _, v in list do
		s[v] = true
	end
	return s
end

local function sortedKeys(t: { [any]: any }): { any }
	local keys: { any } = {}
	for k in t do
		table.insert(keys, k)
	end
	table.sort(keys, function(a, b)
		if type(a) == type(b) then
			return a < b
		end
		return tostring(a) < tostring(b)
	end)
	return keys
end

local function checkFields(t: { [any]: any }, allowed: { string }, path: string, errors: { string })
	local ok = setOf(allowed)
	for _, k in sortedKeys(t) do
		if not ok[k] then
			table.insert(errors, `{path}.{k}: unknown field`)
		end
	end
end

-- A number, or { 1-star, 2-star, 3-star }, of integers; `positive` forbids zero and negatives.
local function checkValue(v: any, path: string, positive: boolean, errors: { string })
	local function checkNumber(n: any, at: string)
		if not isInt(n) then
			table.insert(errors, `{at}: must be an integer`)
		elseif positive and n <= 0 then
			table.insert(errors, `{at}: must be greater than 0`)
		end
	end
	if type(v) == "number" then
		checkNumber(v, path)
	elseif type(v) == "table" then
		if #v ~= 3 then
			table.insert(errors, `{path}: per-star list needs exactly 3 values, has {#v}`)
		end
		for i, n in ipairs(v) do
			checkNumber(n, `{path}[{i}]`)
		end
	else
		table.insert(errors, `{path}: missing or not a number / per-star list`)
	end
end

local function checkStarList(v: any, path: string, errors: { string })
	if type(v) ~= "table" or #v ~= 3 then
		table.insert(errors, `{path}: needs exactly 3 values (1, 2, 3 star)`)
		return
	end
	for i, n in ipairs(v) do
		if not isInt(n) or n <= 0 then
			table.insert(errors, `{path}[{i}]: must be a positive integer`)
		end
	end
end

local checkEffects: (list: any, path: string, errors: { string }, inDelayed: boolean) -> ()

-- `inDelayed`: inside a Delayed effect (the only place the zone kinds mean something).
local function checkEffect(e: any, path: string, errors: { string }, inDelayed: boolean)
	if type(e) ~= "table" then
		table.insert(errors, `{path}: must be a table`)
		return
	end
	checkFields(e, EFFECT_FIELDS, path, errors)
	if Ability.EFFECT_TYPES[e.type] == nil then
		table.insert(errors, `{path}.type: unknown effect type '{tostring(e.type)}'`)
		return
	end
	local t = e.type

	local target = e.target
	if type(target) ~= "table" then
		table.insert(errors, `{path}.target: missing`)
	else
		checkFields(target, TARGET_FIELDS, `{path}.target`, errors)
		local kind = target.kind
		if Targeting.ZONE[kind] and not inDelayed then
			table.insert(errors, `{path}.target.kind: '{kind}' only works inside a Delayed effect`)
		end
		local needsCount = Targeting.KINDS[kind]
		if needsCount == nil then
			table.insert(errors, `{path}.target.kind: unknown target kind '{tostring(kind)}'`)
		else
			if needsCount and (not isInt(target.count) or target.count < 1) then
				table.insert(errors, `{path}.target.count: '{kind}' needs a count of 1 or more`)
			elseif not needsCount and target.count ~= nil then
				table.insert(errors, `{path}.target.count: '{kind}' takes no count`)
			end
			if not Targeting.RADIUS[kind] and target.radius ~= nil then
				table.insert(errors, `{path}.target.radius: '{kind}' takes no radius`)
			elseif target.radius ~= nil and (not isInt(target.radius) or target.radius < 1) then
				table.insert(errors, `{path}.target.radius: must be an integer of 1 or more`)
			elseif Targeting.RADIUS[kind] and not Targeting.OPTIONAL_RADIUS[kind] and target.radius == nil then
				table.insert(errors, `{path}.target.radius: '{kind}' needs a radius`)
			end
		end
	end

	for _, field in sortedKeys(ONLY_FOR) do
		if e[field] ~= nil and not ONLY_FOR[field][t] then
			table.insert(errors, `{path}.{field}: '{t}' takes no {field}`)
		end
	end
	for _, field in POSITIVE do
		if e[field] ~= nil and (not isInt(e[field]) or e[field] <= 0) then
			table.insert(errors, `{path}.{field}: must be a positive integer`)
		end
	end
	if t == "Delayed" then
		if e.delay == nil then
			table.insert(errors, `{path}.delay: a Delayed effect needs a delay`)
		end
		checkEffects(e.effects, `{path}.effects`, errors, true)
	elseif t == "Echo" then
		checkEffects(e.fallback, `{path}.fallback`, errors, false)
		if e.range == nil or e.strength == nil then
			table.insert(errors, `{path}: an Echo needs a range and a strength`)
		end
	end
	if e.allyStrike ~= nil and e.allyStrikePercent == nil then
		table.insert(errors, `{path}.allyStrikePercent: an ally strike needs its percent`)
	end
	for _, field in { "onKill", "jumps", "canCrit" } do
		if e[field] ~= nil and e[field] ~= true then
			table.insert(errors, `{path}.{field}: must be true when present`)
		end
	end

	if e.armorPen ~= nil and (not isInt(e.armorPen) or e.armorPen < 1 or e.armorPen > 100) then
		table.insert(errors, `{path}.armorPen: must be 1 to 100`)
	end
	if e.delay ~= nil and (not isInt(e.delay) or e.delay < 0) then
		table.insert(errors, `{path}.delay: must be an integer of 0 or more`)
	end
	if e.convertPercent ~= nil then
		checkValue(e.convertPercent, `{path}.convertPercent`, true, errors)
	end
	if t == "Summon" then
		local d = e.summon
		if type(d) ~= "table" then
			table.insert(errors, `{path}.summon: needs the summoned unit`)
		else
			checkFields(d, SUMMON_FIELDS, `{path}.summon`, errors)
			if type(d.name) ~= "string" or d.name == "" then
				table.insert(errors, `{path}.summon.name: missing`)
			end
			checkStarList(d.hp, `{path}.summon.hp`, errors)
			checkStarList(d.ad, `{path}.summon.ad`, errors)
			for _, field in { "armor", "mr" } do
				if not isInt(d[field]) or d[field] < 0 then
					table.insert(errors, `{path}.summon.{field}: must be an integer of 0 or more`)
				end
			end
			if not isInt(d.attackSpeed) or d.attackSpeed < 10 then
				table.insert(errors, `{path}.summon.attackSpeed: must be 10 or more`)
			end
			if not isInt(d.range) or d.range < 1 then
				table.insert(errors, `{path}.summon.range: must be 1 or more`)
			end
		end
		if type(e.counts) ~= "table" or #e.counts == 0 then
			table.insert(errors, `{path}.counts: needs at least one count`)
		else
			for i, n in ipairs(e.counts) do
				if not isInt(n) or n < 1 then
					table.insert(errors, `{path}.counts[{i}]: must be 1 or more`)
				end
			end
		end
	end
	if t == "Throw" and (type(e.traits) ~= "table" or #e.traits == 0) then
		table.insert(errors, `{path}.traits: a throw needs the traits it may throw`)
	end
	if e.executeBelow ~= nil then
		checkValue(e.executeBelow, `{path}.executeBelow`, true, errors)
	end
	if t == "Damage" or t == "DoT" or t == "Trap" or t == "Banish" or t == "Throw" then
		if DAMAGE_TYPES[e.damageType] == nil then
			table.insert(errors, `{path}.damageType: must be Physical, Magic or True`)
		end
		if t == "DoT" and e.healthPercent ~= nil then
			if e.amount ~= nil then
				table.insert(errors, `{path}: a DoT takes amount OR healthPercent`)
			end
			checkValue(e.healthPercent, `{path}.healthPercent`, true, errors)
		else
			checkValue(e.amount, `{path}.amount`, true, errors)
		end
		if e.waves ~= nil then
			if not isInt(e.waves) or e.waves < 2 then
				table.insert(errors, `{path}.waves: must be an integer of 2 or more`)
			elseif e.waveInterval == nil then
				table.insert(errors, `{path}.waveInterval: waves need an interval`)
			end
		elseif e.waveInterval ~= nil or e.waveBonus ~= nil then
			table.insert(errors, `{path}: waveInterval / waveBonus need waves`)
		end
	elseif t == "Shield" then
		if e.amount == nil and e.healthPercent == nil then
			table.insert(errors, `{path}: a shield needs an amount, a healthPercent or both`)
		end
		if e.amount ~= nil then
			checkValue(e.amount, `{path}.amount`, true, errors)
		end
		if e.healthPercent ~= nil then
			checkValue(e.healthPercent, `{path}.healthPercent`, true, errors)
		end
		if e.burstDamage ~= nil then
			checkValue(e.burstDamage, `{path}.burstDamage`, true, errors)
			if e.burstRadius == nil then
				table.insert(errors, `{path}.burstRadius: a burst needs a radius`)
			end
			if e.burstType ~= nil and DAMAGE_TYPES[e.burstType] == nil then
				table.insert(errors, `{path}.burstType: must be Physical, Magic or True`)
			end
		elseif e.burstRadius ~= nil or e.burstType ~= nil then
			table.insert(errors, `{path}: burstRadius / burstType need burstDamage`)
		end
	elseif t == "Heal" then
		if (e.amount == nil) == (e.healthPercent == nil) then
			table.insert(errors, `{path}: a heal needs exactly one of amount and healthPercent`)
		elseif e.amount ~= nil then
			checkValue(e.amount, `{path}.amount`, true, errors)
		else
			checkValue(e.healthPercent, `{path}.healthPercent`, true, errors)
		end
	elseif t == "Duel" then
		checkValue(e.amount, `{path}.amount`, true, errors)
		if e.winAttackDamage ~= nil then
			checkValue(e.winAttackDamage, `{path}.winAttackDamage`, true, errors)
		end
	elseif t == "Steal" or t == "ManaSteal" or t == "Execute" then
		checkValue(e.amount, `{path}.amount`, true, errors)
		if t == "Steal" then
			if type(e.stats) ~= "table" or #e.stats == 0 then
				table.insert(errors, `{path}.stats: needs at least one stat`)
			else
				for i, stat in ipairs(e.stats) do
					if Ability.STEAL_STATS[stat] == nil then
						table.insert(errors, `{path}.stats[{i}]: unknown stat '{tostring(stat)}'`)
					end
				end
			end
		end
	elseif t == "Status" then
		if Statuses.KINDS[e.status] == nil then
			table.insert(errors, `{path}.status: unknown status '{tostring(e.status)}'`)
		elseif Statuses.TAKES_AMOUNT[e.status] then
			checkValue(e.amount, `{path}.amount`, false, errors)
		elseif e.amount ~= nil then
			table.insert(errors, `{path}.amount: '{e.status}' takes no amount`)
		end
		if (e.stepDamage == nil) ~= (e.stepDuration == nil) then
			table.insert(errors, `{path}: stepDamage and stepDuration go together`)
		end
	elseif e.amount ~= nil then
		table.insert(errors, `{path}.amount: '{t}' takes no amount`)
	end
	if
		t == "Shield"
		or t == "DoT"
		or t == "Duel"
		or t == "Trap"
		or t == "Banish"
		or t == "Throw"
		or t == "Echo"
		or (t == "Status" and (e.attacks == nil or e.duration ~= nil))
	then
		checkValue(e.duration, `{path}.duration`, true, errors)
	elseif t ~= "Status" and e.duration ~= nil then
		table.insert(errors, `{path}.duration: '{t}' takes no duration`)
	end
	if t ~= "DoT" and e.visual ~= nil then
		table.insert(errors, `{path}.visual: only DoT has a visual`)
	end
	if t ~= "Damage" and t ~= "DoT" and t ~= "Trap" and t ~= "Banish" and t ~= "Throw" and e.damageType ~= nil then
		table.insert(errors, `{path}.damageType: '{t}' takes no damage type`)
	end
end

local function checkAbility(a: any, path: string, errors: { string })
	if type(a) ~= "table" then
		table.insert(errors, `{path}: must be a table`)
		return
	end
	checkFields(a, ABILITY_FIELDS, path, errors)
	if type(a.name) ~= "string" or a.name == "" then
		table.insert(errors, `{path}.name: missing`)
	end
	if a.trigger ~= "Mana" then
		table.insert(errors, `{path}.trigger: only 'Mana' is supported`)
	end
	if not isInt(a.castTicks) or a.castTicks < 0 then
		table.insert(errors, `{path}.castTicks: must be an integer of 0 or more`)
	end
	for _, flag in { "channel", "interruptible" } do
		if a[flag] ~= nil and a[flag] ~= true then
			table.insert(errors, `{path}.{flag}: must be true when present`)
		end
	end
	if a.interruptible and not a.channel then
		table.insert(errors, `{path}.interruptible: only a channel can be interrupted`)
	end
	if a.recastOnKill ~= nil and (not isInt(a.recastOnKill) or a.recastOnKill < 1) then
		table.insert(errors, `{path}.recastOnKill: must be an integer of 1 or more`)
	end
	if a.cycle ~= nil then
		if type(a.cycle) ~= "table" or #a.cycle < 2 then
			table.insert(errors, `{path}.cycle: a cycle needs at least two phases`)
			return
		end
		if type(a.effects) == "table" and #a.effects > 0 then
			table.insert(errors, `{path}.effects: a cycling ability keeps its effects in its phases`)
		end
		for i, phase in ipairs(a.cycle) do
			local at = `{path}.cycle[{i}]`
			checkFields(phase, { "name", "effects" }, at, errors)
			if type(phase.name) ~= "string" or phase.name == "" then
				table.insert(errors, `{at}.name: missing`)
			end
			checkEffects(phase.effects, `{at}.effects`, errors, false)
		end
		return
	end
	checkEffects(a.effects, `{path}.effects`, errors, false)
end

-- A list of effects: at least one, each valid, and the first cannot use Previous.
checkEffects = function(list: any, path: string, errors: { string }, inDelayed: boolean)
	if type(list) ~= "table" or #list == 0 then
		table.insert(errors, `{path}: needs at least one effect`)
		return
	end
	for i, e in ipairs(list) do
		checkEffect(e, `{path}[{i}]`, errors, inDelayed)
	end
	local first = list[1]
	if type(first) == "table" and type(first.target) == "table" and first.target.kind == "Previous" then
		table.insert(errors, `{path}[1].target.kind: the first effect has no previous effect`)
	end
end

function Validate.Traits(traits: { [string]: Types.TraitDef }): { string }
	local errors: { string } = {}
	for _, name in sortedKeys(traits) do
		local t: any = traits[name]
		local path = `traits[{name}]`
		checkFields(t, TRAIT_FIELDS, path, errors)
		if t.name ~= name then
			table.insert(errors, `{path}.name: '{tostring(t.name)}' does not match its key`)
		end
		if TRAIT_KINDS[t.kind] == nil then
			table.insert(errors, `{path}.kind: must be Origin or Class`)
		end
		if type(t.breakpoints) ~= "table" or #t.breakpoints == 0 then
			table.insert(errors, `{path}.breakpoints: needs at least one`)
		else
			local last = 0
			for i, b in ipairs(t.breakpoints) do
				if not isInt(b) or b <= last then
					table.insert(errors, `{path}.breakpoints[{i}]: must be an integer larger than the one before`)
				else
					last = b
				end
			end
		end
		if type(t.members) ~= "table" or #t.members == 0 then
			table.insert(errors, `{path}.members: needs at least one`)
		end
		if t.unique ~= nil and t.unique ~= true then
			table.insert(errors, `{path}.unique: must be true when present`)
		end
		if t.modules ~= nil then
			for i, m in ipairs(t.modules) do
				local at = `{path}.modules[{i}]`
				checkFields(m, MODULE_FIELDS, at, errors)
				if not Validate.MODULE_IDS[m.id] then
					table.insert(errors, `{at}.id: unknown module '{tostring(m.id)}'`)
				end
				if type(m.name) ~= "string" or m.name == "" then
					table.insert(errors, `{at}.name: missing`)
				end
				if not isInt(m.amount) or m.amount < 0 then
					table.insert(errors, `{at}.amount: must be an integer of 0 or more`)
				end
			end
		end
		if type(t.tiers) ~= "table" or type(t.breakpoints) ~= "table" or #t.tiers ~= #t.breakpoints then
			table.insert(errors, `{path}.tiers: needs one tier per breakpoint`)
		else
			for i, tier in ipairs(t.tiers) do
				checkFields(tier, TIER_FIELDS, `{path}.tiers[{i}]`, errors)
				local any = false
				if tier.roles ~= nil then
					for _, role in sortedKeys(tier.roles) do
						if ROLES[role] == nil then
							table.insert(errors, `{path}.tiers[{i}].roles.{role}: unknown role`)
						end
						any = true
						for _, e in Mods.Validate(tier.roles[role], `{path}.tiers[{i}].roles.{role}`) do
							table.insert(errors, e)
						end
					end
				end
				for _, scope in { "members", "team", "others" } do
					if tier[scope] ~= nil then
						any = true
						for _, e in Mods.Validate(tier[scope], `{path}.tiers[{i}].{scope}`) do
							table.insert(errors, e)
						end
					end
				end
				if not any then
					table.insert(errors, `{path}.tiers[{i}]: does nothing`)
				end
			end
		end
	end
	return errors
end

-- Champions and monsters share one shape. Monsters (ids 10000+) have cost 0, no traits and may have no role.
local function checkUnits(
	defs: { [number]: Types.ChampionDef },
	traits: { [string]: Types.TraitDef },
	monsters: boolean
): { string }
	local errors: { string } = {}
	local names: { [string]: number } = {}
	local label = if monsters then "monsters" else "champions"
	for _, id in sortedKeys(defs) do
		local c: any = defs[id]
		local path = `{label}[{id}]`
		checkFields(c, CHAMPION_FIELDS, path, errors)
		if c.id ~= id then
			table.insert(errors, `{path}.id: {tostring(c.id)} does not match its key`)
		end
		if type(c.name) ~= "string" or c.name == "" then
			table.insert(errors, `{path}.name: missing`)
		elseif names[c.name] ~= nil then
			table.insert(errors, `{path}.name: '{c.name}' is already used by champion {names[c.name]}`)
		else
			names[c.name] = id
		end
		if monsters then
			if not isInt(id) or id < 10000 then
				table.insert(errors, `{path}.id: monster ids start at 10000`)
			end
			if c.cost ~= 0 then
				table.insert(errors, `{path}.cost: monsters cost 0 (they are never sold)`)
			end
			if type(c.traits) == "table" and #c.traits > 0 then
				table.insert(errors, `{path}.traits: monsters have no traits`)
			end
		else
			if not isInt(id) or id >= 10000 then
				table.insert(errors, `{path}.id: champion ids are below 10000`)
			end
			if not isInt(c.cost) or c.cost < 1 or c.cost > 5 then
				table.insert(errors, `{path}.cost: must be 1 to 5`)
			end
		end
		if (c.role ~= nil or not monsters) and ROLES[c.role] == nil then
			table.insert(errors, `{path}.role: unknown role '{tostring(c.role)}'`)
		end
		checkStarList(c.hp, `{path}.hp`, errors)
		checkStarList(c.ad, `{path}.ad`, errors)
		for _, field in { "armor", "mr" } do
			if not isInt(c[field]) or c[field] < 0 then
				table.insert(errors, `{path}.{field}: must be an integer of 0 or more`)
			end
		end
		if not isInt(c.attackSpeed) or c.attackSpeed < 10 or c.attackSpeed > 300 then
			table.insert(errors, `{path}.attackSpeed: must be 10 to 300 (hundredths of an attack per second)`)
		end
		if not isInt(c.range) or c.range < 1 or c.range > 9 then
			table.insert(errors, `{path}.range: must be 1 to 9`)
		end
		local mana = c.mana
		if type(mana) ~= "table" or not isInt(mana.start) or not isInt(mana.max) then
			table.insert(errors, `{path}.mana: needs integer start and max`)
		elseif mana.start < 0 or mana.start > mana.max then
			table.insert(errors, `{path}.mana: start must be between 0 and max`)
		elseif
			mana.max == 0
			and c.ability ~= nil
			and not (type(c.passive) == "table" and (c.passive.intervalCastTicks or c.passive.attackCastEvery))
		then
			table.insert(errors, `{path}.ability: a champion with no mana can never cast`)
		end
		if type(c.traits) ~= "table" then
			table.insert(errors, `{path}.traits: missing`)
		else
			for i, traitName in ipairs(c.traits) do
				local trait = traits[traitName]
				if trait == nil then
					table.insert(errors, `{path}.traits[{i}]: unknown trait '{traitName}'`)
				elseif not table.find(trait.members, c.name) then
					table.insert(
						errors,
						`{path}.traits[{i}]: '{traitName}' does not list {tostring(c.name)} as a member`
					)
				end
			end
		end
		if c.ability ~= nil then
			checkAbility(c.ability, `{path}.ability`, errors)
		end
		if c.pilot ~= nil then
			local pilot = c.pilot
			checkFields(pilot, PILOT_FIELDS, `{path}.pilot`, errors)
			if not isInt(pilot.healthPercent) or pilot.healthPercent < 0 then
				table.insert(errors, `{path}.pilot.healthPercent: must be an integer of 0 or more`)
			end
			if not isInt(pilot.wreckStun) or pilot.wreckStun < 1 then
				table.insert(errors, `{path}.pilot.wreckStun: must be 1 tick or more`)
			end
			if type(pilot.classes) ~= "table" then
				table.insert(errors, `{path}.pilot.classes: missing`)
			else
				for _, class in sortedKeys(pilot.classes) do
					local bonus = pilot.classes[class]
					if traits[class] == nil then
						table.insert(errors, `{path}.pilot.classes.{class}: unknown trait`)
					end
					for _, name in sortedKeys(bonus) do
						if not PILOT_BONUSES[name] then
							table.insert(errors, `{path}.pilot.classes.{class}.{name}: unknown pilot bonus`)
						end
						checkStarList(bonus[name], `{path}.pilot.classes.{class}.{name}`, errors)
					end
				end
			end
		end
		if c.passive ~= nil then
			for _, e in Mods.Validate(c.passive, `{path}.passive`, true) do
				table.insert(errors, e)
			end
			if c.passive.castOnDeath and c.ability == nil then
				table.insert(errors, `{path}.passive.castOnDeath: needs an ability`)
			end
			if c.passive.rallyRecast and c.ability == nil then
				table.insert(errors, `{path}.passive.rallyRecast: needs an ability`)
			end
		end
	end
	return errors
end

function Validate.Champions(
	champions: { [number]: Types.ChampionDef },
	traits: { [string]: Types.TraitDef }
): { string }
	return checkUnits(champions, traits, false)
end

-- Special units: champions that are never in the pool (ids 900..999, cost 0, no traits, a `special` kind).
function Validate.Specials(specials: { [number]: Types.ChampionDef }): { string }
	local errors: { string } = {}
	for _, id in sortedKeys(specials) do
		local c: any = specials[id]
		local path = `specials[{id}]`
		if not isInt(id) or id < 900 or id > 999 then
			table.insert(errors, `{path}.id: special ids are 900..999`)
		end
		if c.special ~= "Plant" and c.special ~= "Reward" then
			table.insert(errors, `{path}.special: must be Plant or Reward`)
		end
		if c.slots ~= nil and (not isInt(c.slots) or c.slots < 1 or c.slots > 2) then
			table.insert(errors, `{path}.slots: must be 1 or 2`)
		end
		local copy = table.clone(c)
		copy.special, copy.slots = nil, nil
		for _, e in checkUnits({ [id] = copy }, {}, true) do
			local fixed = string.gsub(e, "^monsters", "specials")
			if not string.find(fixed, "monster ids start at", 1, true) then
				table.insert(errors, fixed)
			end
		end
	end
	return errors
end

function Validate.Monsters(monsters: { [number]: Types.ChampionDef }): { string }
	return checkUnits(monsters, {}, true)
end

local ITEM_FIELDS = { "id", "name", "component", "components", "stats", "effects", "kind", "trait", "tier" }
Validate.ITEM_STATS =
	{ "magicResist", "manaRegen", "attackDamage", "armor", "attackSpeed", "abilityPower", "critChance", "health" }
local ITEM_KINDS =
	{ Component = true, Catalyst = true, Item = true, Emblem = true, Prototype = true, Consumable = true }

-- Every kind of item (Types.ItemDef `kind`): components and catalysts (Seed, Orb) combine; an Item is two components,
-- its stats exactly their sum, and identified by its effect; an Emblem is a catalyst + a component, no stats, a trait
-- or an effect; a Prototype (tier 1..4) and a Consumable are never crafted. Unique names; no two recipes alike.
function Validate.Items(items: { [number]: Types.ItemDef }): { string }
	local errors: { string } = {}
	local names: { [string]: number } = {}
	local recipes: { [string]: number } = {}
	for _, id in sortedKeys(items) do
		local item: any = items[id]
		local path = `items[{id}]`
		checkFields(item, ITEM_FIELDS, path, errors)
		local kind = item.kind or (if item.component then "Component" else "Item")
		if ITEM_KINDS[kind] == nil then
			table.insert(errors, `{path}.kind: unknown kind '{tostring(kind)}'`)
		end
		if item.id ~= id or not isInt(id) or id < 1 then
			table.insert(errors, `{path}.id: must be a positive integer matching its key`)
		end
		if type(item.name) ~= "string" or item.name == "" then
			table.insert(errors, `{path}.name: missing`)
		elseif names[item.name] ~= nil then
			table.insert(errors, `{path}.name: '{item.name}' is already used by item {names[item.name]}`)
		else
			names[item.name] = id
		end
		if type(item.stats) ~= "table" then
			table.insert(errors, `{path}.stats: missing`)
		else
			checkFields(item.stats, Validate.ITEM_STATS, `{path}.stats`, errors)
			for _, stat in Validate.ITEM_STATS do
				local v = item.stats[stat]
				if not isInt(v) or v < 0 then
					table.insert(errors, `{path}.stats.{stat}: must be an integer of 0 or more`)
				end
			end
		end
		if item.effects ~= nil then
			if item.component == true then
				table.insert(errors, `{path}.effects: a component is only its stats`)
			end
			for _, e in Mods.Validate(item.effects, `{path}.effects`) do
				table.insert(errors, e)
			end
		elseif kind == "Item" or kind == "Prototype" or (kind == "Emblem" and item.trait == nil) then
			table.insert(errors, `{path}.effects: its identity is its effect`)
		end
		if (item.component == true) ~= (kind == "Component" or kind == "Catalyst") then
			table.insert(errors, `{path}.component: only components and catalysts combine`)
		end
		if kind == "Prototype" and (not isInt(item.tier) or item.tier < 1 or item.tier > 4) then
			table.insert(errors, `{path}.tier: a prototype is tier 1 to 4`)
		end
		if item.trait ~= nil and kind ~= "Emblem" then
			table.insert(errors, `{path}.trait: only an emblem gives a trait`)
		end
		local parts = item.components
		if kind == "Item" or kind == "Emblem" then
			if type(parts) ~= "table" or #parts ~= 2 then
				table.insert(errors, `{path}.components: needs exactly 2 components`)
			else
				local a, b = items[parts[1]], items[parts[2]]
				if a == nil or b == nil or not a.component or not b.component then
					table.insert(errors, `{path}.components: both must be components`)
				else
					local catalysts = (if a.kind == "Catalyst" then 1 else 0) + (if b.kind == "Catalyst" then 1 else 0)
					if (kind == "Emblem") ~= (catalysts == 1) then
						table.insert(
							errors,
							`{path}.components: an emblem is one catalyst + one component, an item two components`
						)
					end
					local key = `{math.min(parts[1], parts[2])}+{math.max(parts[1], parts[2])}`
					if recipes[key] ~= nil then
						table.insert(errors, `{path}.components: recipe {key} already makes item {recipes[key]}`)
					end
					recipes[key] = id
					if type(item.stats) == "table" then
						for _, stat in Validate.ITEM_STATS do
							local expected = if kind == "Emblem" then 0 else a.stats[stat] + b.stats[stat]
							if item.stats[stat] ~= expected then
								table.insert(
									errors,
									`{path}.stats.{stat}: must be {if kind == "Emblem"
										then "0"
										else "the sum of its components"}`
								)
							end
						end
					end
				end
			end
		elseif parts ~= nil then
			table.insert(errors, `{path}.components: a {kind} is not made of anything`)
		end
	end
	return errors
end

local DROP_FIELDS = { "type", "weight", "count", "minGold", "maxGold", "costs", "items" }
local ENCOUNTER_FIELDS = { "id", "name", "stage", "round", "units", "drops", "guaranteedDrops" }

local function checkDrops(
	lines: any,
	path: string,
	items: { [number]: Types.ItemDef },
	guaranteed: boolean,
	errors: { string }
)
	if type(lines) ~= "table" then
		table.insert(errors, `{path}: must be a list`)
		return
	end
	for i, d in ipairs(lines) do
		local at = `{path}[{i}]`
		if not guaranteed and d.type == "Item" then
			-- Items only come from guaranteed drops: every player gets the same number in a round.
			table.insert(errors, `{at}.type: a random drop never pays items (use guaranteedDrops)`)
		end
		checkFields(d, DROP_FIELDS, at, errors)
		if guaranteed then
			if not isInt(d.count) or d.count < 1 then
				table.insert(errors, `{at}.count: a guaranteed drop needs a count of 1 or more`)
			end
		elseif not isInt(d.weight) or d.weight < 1 then
			table.insert(errors, `{at}.weight: needs a weight of 1 or more`)
		end
		if d.type == "Gold" then
			if not isInt(d.minGold) or not isInt(d.maxGold) or d.minGold < 0 or d.maxGold < d.minGold then
				table.insert(errors, `{at}: Gold needs 0 <= minGold <= maxGold`)
			end
		elseif d.type == "Champion" then
			if type(d.costs) ~= "table" or #d.costs == 0 then
				table.insert(errors, `{at}.costs: Champion needs at least one cost`)
			else
				for j, cost in ipairs(d.costs) do
					if not isInt(cost) or cost < 1 or cost > 5 then
						table.insert(errors, `{at}.costs[{j}]: must be 1 to 5`)
					end
				end
			end
		elseif d.type == "Item" then
			if type(d.items) ~= "table" or #d.items == 0 then
				table.insert(errors, `{at}.items: Item needs at least one item`)
			else
				for j, item in ipairs(d.items) do
					if items[item] == nil then
						table.insert(errors, `{at}.items[{j}]: unknown item {tostring(item)}`)
					end
				end
			end
		else
			table.insert(errors, `{at}.type: must be Gold, Champion or Item`)
		end
	end
end

-- Encounters: monsters exist, boards are on the player's 7 x 4 board with no shared hex, drop lines are sound,
-- and no two encounters claim the same stage + round.
function Validate.Pve(
	encounters: { [number]: Types.Encounter },
	defaultDrops: { Types.DropLine },
	monsters: { [number]: Types.ChampionDef },
	items: { [number]: Types.ItemDef }
): { string }
	local errors: { string } = {}
	checkDrops(defaultDrops, "defaultDrops", items, false, errors)
	local slots: { [string]: number } = {}
	for _, id in sortedKeys(encounters) do
		local e: any = encounters[id]
		local path = `encounters[{id}]`
		checkFields(e, ENCOUNTER_FIELDS, path, errors)
		if e.id ~= id then
			table.insert(errors, `{path}.id: does not match its key`)
		end
		if type(e.name) ~= "string" or e.name == "" then
			table.insert(errors, `{path}.name: missing`)
		end
		if not isInt(e.stage) or e.stage < 0 or not isInt(e.round) or e.round < 0 then
			table.insert(errors, `{path}: stage and round must be integers of 0 (any) or more`)
		else
			local slot = `{e.stage}-{e.round}`
			if slots[slot] ~= nil then
				table.insert(errors, `{path}: stage-round {slot} is already encounter {slots[slot]}`)
			end
			slots[slot] = id
		end
		if type(e.units) ~= "table" or #e.units == 0 then
			table.insert(errors, `{path}.units: needs at least one monster`)
		else
			local taken: { [number]: boolean } = {}
			for i, u in ipairs(e.units) do
				local at = `{path}.units[{i}]`
				if monsters[u.monster] == nil then
					table.insert(errors, `{at}.monster: unknown monster {tostring(u.monster)}`)
				end
				if not isInt(u.star) or u.star < 1 or u.star > 3 then
					table.insert(errors, `{at}.star: must be 1, 2 or 3`)
				end
				if not isInt(u.x) or not isInt(u.y) or u.x < 0 or u.x > 6 or u.y < 0 or u.y > 3 then
					table.insert(errors, `{at}: ({tostring(u.x)}, {tostring(u.y)}) is off the 7 x 4 board`)
				elseif taken[u.y * 7 + u.x] then
					table.insert(errors, `{at}: hex ({u.x}, {u.y}) is already taken`)
				else
					taken[u.y * 7 + u.x] = true
				end
			end
		end
		if e.drops ~= nil then
			checkDrops(e.drops, `{path}.drops`, items, false, errors)
		end
		checkDrops(e.guaranteedDrops, `{path}.guaranteedDrops`, items, true, errors)
	end
	return errors
end

return Validate
