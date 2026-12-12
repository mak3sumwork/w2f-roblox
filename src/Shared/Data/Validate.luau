--!strict
-- Checks data tables and reports every problem with its exact path, like `champions[104].ability.effects[2].target.kind`.

local Ability = require("../Engine/Ability")
local Statuses = require("../Engine/Statuses")
local Targeting = require("../Engine/Targeting")
local Types = require("../Engine/Types")

local Validate = {}

local ROLES = { Tank = true, Fighter = true, Assassin = true, Marksman = true, Caster = true, Support = true }
local DAMAGE_TYPES = { Physical = true, Magic = true, True = true }
local TRAIT_KINDS = { Origin = true, Class = true }

local CHAMPION_FIELDS =
	{ "id", "name", "cost", "role", "traits", "hp", "ad", "armor", "mr", "attackSpeed", "range", "mana", "ability" }
local ABILITY_FIELDS = { "name", "trigger", "castTicks", "effects" }
local EFFECT_FIELDS = { "type", "target", "damageType", "amount", "duration", "status", "visual" }
local TARGET_FIELDS = { "kind", "count" }
local TRAIT_FIELDS = { "name", "kind", "breakpoints", "members" }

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

local function checkEffect(e: any, path: string, errors: { string })
	if type(e) ~= "table" then
		table.insert(errors, `{path}: must be a table`)
		return
	end
	checkFields(e, EFFECT_FIELDS, path, errors)
	if Ability.EFFECT_TYPES[e.type] == nil then
		table.insert(errors, `{path}.type: unknown effect type '{tostring(e.type)}'`)
		return
	end

	local target = e.target
	if type(target) ~= "table" then
		table.insert(errors, `{path}.target: missing`)
	else
		checkFields(target, TARGET_FIELDS, `{path}.target`, errors)
		local needsCount = Targeting.KINDS[target.kind]
		if needsCount == nil then
			table.insert(errors, `{path}.target.kind: unknown target kind '{tostring(target.kind)}'`)
		elseif needsCount and (not isInt(target.count) or target.count < 1) then
			table.insert(errors, `{path}.target.count: '{target.kind}' needs a count of 1 or more`)
		elseif not needsCount and target.count ~= nil then
			table.insert(errors, `{path}.target.count: '{target.kind}' takes no count`)
		end
	end

	local t = e.type
	if t == "Damage" or t == "DoT" then
		if DAMAGE_TYPES[e.damageType] == nil then
			table.insert(errors, `{path}.damageType: must be Physical, Magic or True`)
		end
		checkValue(e.amount, `{path}.amount`, true, errors)
	elseif t == "Shield" or t == "Heal" then
		checkValue(e.amount, `{path}.amount`, true, errors)
	elseif t == "Status" then
		if Statuses.KINDS[e.status] == nil then
			table.insert(errors, `{path}.status: unknown status '{tostring(e.status)}'`)
		else
			local kind = e.status
			local needsAmount = kind == "Wound"
				or kind == "AttackSpeed"
				or kind == "AttackDamage"
				or kind == "Armor"
				or kind == "MagicResist"
			if needsAmount then
				checkValue(e.amount, `{path}.amount`, false, errors)
			elseif e.amount ~= nil then
				table.insert(errors, `{path}.amount: '{kind}' takes no amount`)
			end
		end
	end
	if t == "Shield" or t == "Status" or t == "DoT" then
		checkValue(e.duration, `{path}.duration`, true, errors)
	elseif e.duration ~= nil then
		table.insert(errors, `{path}.duration: '{t}' takes no duration`)
	end
	if t ~= "DoT" and e.visual ~= nil then
		table.insert(errors, `{path}.visual: only DoT has a visual`)
	end
	if t ~= "Damage" and t ~= "DoT" and e.damageType ~= nil then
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
	if type(a.effects) ~= "table" or #a.effects == 0 then
		table.insert(errors, `{path}.effects: needs at least one effect`)
		return
	end
	for i, e in ipairs(a.effects) do
		checkEffect(e, `{path}.effects[{i}]`, errors)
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
	end
	return errors
end

function Validate.Champions(
	champions: { [number]: Types.ChampionDef },
	traits: { [string]: Types.TraitDef }
): { string }
	local errors: { string } = {}
	local names: { [string]: number } = {}
	for _, id in sortedKeys(champions) do
		local c: any = champions[id]
		local path = `champions[{id}]`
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
		if not isInt(c.cost) or c.cost < 1 or c.cost > 5 then
			table.insert(errors, `{path}.cost: must be 1 to 5`)
		end
		if ROLES[c.role] == nil then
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
		elseif mana.max == 0 and c.ability ~= nil then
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
	end
	return errors
end

return Validate
