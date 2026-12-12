--!strict
local Bot = require("../src/Shared/Match/Bot")
local Check = require("./check")
local Config = require("../src/Shared/Match/Config")
local Data = require("../src/Shared/Data")
local MatchManager = require("../src/Shared/Match/MatchManager")
local PlayerState = require("../src/Shared/Match/PlayerState")
local Protocol = require("../src/Shared/Protocol")
local RateLimiter = require("../src/Shared/Protocol/RateLimiter")
local Rng = require("../src/Shared/Engine/Rng")

local function accepted(raw: any, label: string)
	local c, why = Protocol.Validate(raw)
	Check.truthy(c ~= nil and why == nil, `{label} is accepted`)
	if c then
		Check.truthy(c ~= raw, `{label}: a fresh table`)
		for k, v in raw do
			Check.equal((c :: any)[k], v, `{label}: field {k} kept`)
		end
	end
end

local function refused(raw: any, expected: Protocol.Refusal, label: string)
	local c, why = Protocol.Validate(raw)
	Check.equal(c, nil, `{label} is refused`)
	Check.equal(why, expected, `{label}: refusal code`)
end

local function validation()
	accepted({ t = "buy", slot = 1 }, "buy")
	accepted({ t = "reroll" }, "reroll")
	accepted({ t = "buy_xp" }, "buy_xp")
	accepted({ t = "sell", unit = 100001 }, "sell")
	accepted({ t = "move", unit = 100001, location = "Board", x = 3, y = 0 }, "move to the board")
	accepted({ t = "move", unit = 100001, location = "Bench", x = 8, y = 0 }, "move to the bench")
	accepted({ t = "equip", unit = 100001, item = 1 }, "equip")
	accepted({ t = "unequip", unit = 100001, slot = 3 }, "unequip")
	accepted({ t = "combine", a = 1, b = 2 }, "combine")
	accepted({ t = "lock_shop", locked = true }, "lock_shop")
	accepted({ t = "lock_shop", locked = false }, "unlock_shop")
	accepted({ t = "ready" }, "ready")
	accepted({ t = "sync" }, "sync")

	for _, raw in { nil :: any, 1, "buy", true, function() end, buffer.create(1) } do
		refused(raw, "NotATable", `a {type(raw)}`)
	end
	refused(setmetatable({ t = "reroll" }, {}), "NotATable", "a table with a metatable")
	refused({}, "UnknownCommand", "an empty table")
	refused({ "buy", 1 }, "UnknownCommand", "an array")
	refused({ t = "hack" }, "UnknownCommand", "an unknown kind")
	refused({ t = 1 }, "UnknownCommand", "a number kind")
	refused({ t = "__index" }, "UnknownCommand", "a metamethod name as kind")
	refused({ t = "buy" }, "BadField", "a missing field")
	refused({ t = "reroll", slot = 1 }, "BadField", "an extra field")
	refused({ t = "buy", slot = 1, [1] = 2 }, "BadField", "an extra array part")
	refused({ t = "buy", slots = 1 }, "BadField", "a misspelled field")
	for _, bad in { "1", 1.5, 0, -1, 65, 0 / 0, math.huge, -math.huge, true } :: { any } do
		refused({ t = "buy", slot = bad }, "BadField", `slot = {tostring(bad)}`)
	end
	refused({ t = "sell", unit = 2 ^ 31 }, "BadField", "a unit id past 2^31 - 1")
	refused({ t = "move", unit = 1, location = "board", x = 0, y = 0 }, "BadField", "a lower-case location")
	refused({ t = "move", unit = 1, location = "Board", x = 64, y = 0 }, "BadField", "x past the sanity bound")
	refused({ t = "move", unit = 1, location = "Board", x = 0, y = -1 }, "BadField", "a negative y")
	refused({ t = "lock_shop", locked = 1 }, "BadField", "a number as boolean")
	refused({ t = "lock_shop", locked = "true" }, "BadField", "a string as boolean")
	refused({ t = "equip", unit = 1, item = 10000 }, "BadField", "an item id past the bound")
end

local function apply()
	local m = MatchManager.new({ config = Config.new(), data = Data, seed = 3 })
	m:Start()
	local p = m:Player(1) :: PlayerState.PlayerState
	local function run(raw: any): string
		local c = Protocol.Validate(raw)
		assert(c, "a valid command")
		return Protocol.Apply(m, 1, c)
	end
	local gold = p.gold
	Check.equal(run({ t = "buy_xp" }), if gold >= 4 then "Ok" else "NotEnoughGold", "buy_xp reaches TryBuyXp")
	p.gold = 10
	Check.equal(run({ t = "reroll" }), "Ok", "reroll reaches TryReroll")
	Check.equal(p.gold, 8, "reroll paid")
	Check.equal(run({ t = "lock_shop", locked = true }), "Ok", "lock_shop reaches TrySetShopLock")
	Check.truthy(p.shopLocked, "the shop is locked")
	Check.equal(run({ t = "buy", slot = 1 }), "Ok", "buy reaches TryBuy")
	local unit = p.roster:Units()[1]
	Check.equal(run({ t = "move", unit = unit.id, location = "Board", x = 0, y = 3 }), "Ok", "move reaches TryMove")
	Check.equal(p.roster:Find(unit.id).location, "Board", "the unit moved to the board")
	Check.equal(run({ t = "sell", unit = 1 }), "InvalidUnit", "sell reaches TrySell (unknown unit)")
	Check.equal(run({ t = "equip", unit = unit.id, item = 1 }), "InvalidItem", "equip reaches TryEquip (empty bag)")
	Check.equal(run({ t = "unequip", unit = unit.id, slot = 1 }), "InvalidSlot", "unequip reaches TryUnequip")
	Check.equal(run({ t = "combine", a = 1, b = 2 }), "InvalidItem", "combine reaches TryCombineItems")
	Check.equal(run({ t = "ready" }), "Ok", "ready is not a match action")
	Check.equal(run({ t = "sync" }), "Ok", "sync is not a match action")
end

-- Hostile clients: random tables (mostly almost-right) through Validate + Apply for every seat while bots play.
-- Nothing may crash and the pool and rosters stay consistent.
local function fuzz()
	local rng = Rng.new(77)
	local m = MatchManager.new({ config = Config.new(), data = Data, seed = 77 })
	local bots: { Bot.Bot } = {}
	for seat = 1, 8 do
		bots[seat] = Bot.new(seat, 77)
	end
	m:Start()
	local shapes: { { string } } = {
		{ "buy", "slot" },
		{ "reroll" },
		{ "buy_xp" },
		{ "sell", "unit" },
		{ "move", "unit", "location", "x", "y" },
		{ "equip", "unit", "item" },
		{ "unequip", "unit", "slot" },
		{ "combine", "a", "b" },
		{ "lock_shop", "locked" },
		{ "nope" },
	}
	local keys = { "slot", "unit", "location", "x", "y", "item", "a", "b", "locked", "junk" }
	local function anyValue(p: PlayerState.PlayerState): any
		local roll = rng:Below(12)
		if roll == 0 then
			return "Board"
		elseif roll == 1 then
			return "Bench"
		elseif roll == 2 then
			return rng:Below(2) == 0
		elseif roll == 3 then
			return 0 / 0
		elseif roll == 4 then
			return -rng:Below(5)
		elseif roll == 5 then
			return rng:Below(9) + 0.5
		elseif roll <= 8 then
			local units = p.roster:Units()
			return if #units > 0 then units[rng:Below(#units) + 1].id else 100001
		elseif roll == 9 and #p.bag > 0 then
			return p.bag[rng:Below(#p.bag) + 1]
		end
		return rng:Below(10)
	end
	local commands, ok = 0, 0
	local problems = 0
	for _ = 1, 4000 do
		if m:IsFinished() then
			break
		end
		local seat = rng:Below(8) + 1
		local p = m:Player(seat) :: PlayerState.PlayerState
		local shape = shapes[rng:Below(#shapes) + 1]
		local raw: { [string]: any } = { t = shape[1] }
		for i = 2, #shape do
			raw[shape[i]] = anyValue(p)
		end
		if rng:Below(5) == 0 then
			raw[keys[rng:Below(#keys) + 1]] = anyValue(p) -- often one key too many
		end
		local c = Protocol.Validate(raw)
		if c then
			commands += 1
			if Protocol.Apply(m, seat, c) == "Ok" then
				ok += 1
			end
		end
		if rng:Below(40) == 0 then
			for _, b in bots do
				b:Tick(m)
			end
			m:SkipPhase()
		end
		local errors = m:VerifyPoolIntegrity()
		for _, e in m:VerifyRosters() do
			table.insert(errors, e)
		end
		if #errors > 0 then
			problems += 1
			if problems == 1 then
				Check.truthy(false, `fuzz: {errors[1]}`)
			end
		end
	end
	Check.equal(problems, 0, "fuzz: pool and rosters stay consistent")
	Check.truthy(commands > 300, `fuzz: enough commands got through validation ({commands})`)
	Check.truthy(ok > 30, `fuzz: some of them were accepted by the match ({ok})`)
end

local function wire()
	Check.equal(
		Protocol.WireProblem({ t = "x", list = { 1, 2, 3 }, nested = { a = { true, "s" } }, empty = {} }),
		nil,
		"a clean table"
	)
	Check.truthy(Protocol.WireProblem({ [1] = 1, [3] = 3 }) ~= nil, "an array with a hole")
	Check.truthy(Protocol.WireProblem({ [2] = 1 }) ~= nil, "an array that does not start at 1")
	local mixed: { [any]: any } = { a = 2 }
	mixed[1] = 1
	Check.truthy(Protocol.WireProblem(mixed) ~= nil, "mixed keys")
	Check.truthy(Protocol.WireProblem({ [10001] = true }) ~= nil, "a number-keyed dictionary")
	Check.truthy(Protocol.WireProblem({ [1.5] = true }) ~= nil, "a fractional key")
	Check.truthy(Protocol.WireProblem({ [true] = 1 } :: any) ~= nil, "a boolean key")
	Check.truthy(Protocol.WireProblem({ f = function() end }) ~= nil, "a function value")
	Check.truthy(Protocol.WireProblem({ n = 0 / 0 }) ~= nil, "NaN")
	Check.truthy(Protocol.WireProblem({ n = math.huge }) ~= nil, "infinity")
	Check.truthy(Protocol.WireProblem(setmetatable({}, {})) ~= nil, "a metatable")
	Check.equal(Protocol.WireProblem({ a = { { b = 1 } } }), nil, "arrays of dictionaries are fine")
	Check.equal(
		Protocol.WireProblem({ a = { { [2] = 1 } } }),
		"message.a.1: an array with holes or non-sequential keys",
		"the path of the problem"
	)
end

local function rateLimit()
	local r = RateLimiter.new(3, 2)
	Check.truthy(r:Allow("p", 0) and r:Allow("p", 0) and r:Allow("p", 0), "a full bucket allows `capacity` at once")
	Check.equal(r:Allow("p", 0), false, "then refuses")
	Check.truthy(r:Allow("q", 0), "other keys have their own bucket")
	Check.equal(r:Allow("p", 0.25), false, "half a token is not enough")
	Check.truthy(r:Allow("p", 0.5), "a token comes back after 1 / perSecond")
	Check.equal(r:Allow("p", 0.4), false, "a clock going backwards refills nothing")
	Check.truthy(r:Allow("p", 100) and r:Allow("p", 100) and r:Allow("p", 100), "a long wait refills to capacity only")
	Check.equal(r:Allow("p", 100), false, "never above capacity")
	r:Forget("p")
	Check.truthy(r:Allow("p", 100), "Forget starts a fresh bucket")
end

return function()
	validation()
	apply()
	fuzz()
	wire()
	rateLimit()
end
