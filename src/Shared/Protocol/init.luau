--!strict
-- The wire format between client and server (docs/PROTOCOL.md). Pure Luau: shared by both sides and tested in Lune.
--
-- Client -> server: one table per command, `t` = its kind. `Validate` turns ANY remote argument into a fresh, clean Command
-- or a refusal code; the server never looks at the raw argument again. Ranges here are only sanity bounds: the match
-- (`MatchManager.Try*`) still checks phase, ownership, gold and the real limits.
-- Server -> client: the Message union below. Everything sent must pass `WireProblem` (Roblox remotes silently drop
-- dictionary keys that are not strings, cut arrays at the first hole and refuse mixed tables).

local MatchManager = require("./Match/MatchManager")
local Types = require("./Engine/Types")

export type Command =
	{ t: "buy", slot: number }
	| { t: "reroll" }
	| { t: "buy_xp" }
	| { t: "sell", unit: number }
	| { t: "move", unit: number, location: "Bench" | "Board", x: number, y: number }
	| { t: "equip", unit: number, item: number }
	| { t: "unequip", unit: number, slot: number }
	| { t: "combine", a: number, b: number }
	| { t: "lock_shop", locked: boolean }
	| { t: "ready" }
	| { t: "sync" }
	| { t: "pick_module", index: number }
	| { t: "pick_prototype", index: number }
	| { t: "save_dust" }
	| { t: "buy_special" }
	| { t: "sign_contract", index: number }

export type Refusal = "NotATable" | "UnknownCommand" | "BadField"

-- ---- Views (what the server tells a client about the match) ----

-- bonusHealth: permanent max Health it earned in fights (nil when 0).
export type UnitView = {
	id: number,
	champion: number,
	star: number,
	x: number,
	y: number,
	items: { number },
	bonusHealth: number?,
	plant: boolean?, -- a Nature plant (never benched or sold)
	slots: number?, -- board slots it takes when more than 1
}

-- The player's origin state (Match/Origins): only the owner sees it.
export type OriginView = {
	seliniPath: string,
	seliniGold: number,
	starDust: number,
	dustTier: number, -- the tier of the next prototype offer (1..4)
	prototypeOffer: { number }, -- item ids, empty = no offer
	modules: { string }, -- Hexagon modules installed
	moduleOffer: { string }, -- module ids, empty = no offer
	specialOffer: number, -- champion id in the special shop slot, 0 = none
	specialCost: number,
}

-- The player's contracts (Match/Contracts): only the owner sees them. Tiers: 1 Coal, 2 Ruby, 3 Diamond.
export type ContractView = {
	offer: { string }, -- contract ids, empty = no offer
	offerTier: number, -- 0 = no offer
	signed: { { id: string, tier: number } },
}

-- Only for the player who owns it: gold, shop, bench and bag never go to anyone else.
export type PrivateView = {
	seat: number,
	gold: number,
	level: number,
	xp: number,
	xpToNext: number,
	shop: { number }, -- champion ids, 0 = empty slot
	shopLocked: boolean,
	bench: { UnitView }, -- x = bench slot
	bag: { number }, -- item ids
	origins: OriginView,
	contracts: ContractView,
}

-- Everyone may see these.
export type PlayerView = {
	seat: number,
	name: string,
	health: number,
	interest: number, -- gold coins on the board's side, 0..interestCap (public; the gold stays private)
	level: number,
	streak: number,
	alive: boolean,
	placement: number, -- 0 while alive
	board: { UnitView },
	traits: { Types.TraitCount }, -- of the board units, sorted by name
}

export type FightView = { home: number, away: number, ghost: boolean, pve: boolean, encounter: number }

export type MatchView = {
	round: number,
	stage: number,
	inStage: number,
	phase: MatchManager.Phase,
	phaseTicks: number,
	ticksLeft: number,
	winner: number,
	players: { PlayerView },
	fights: { FightView }, -- this round's pairings (empty before the first Combat)
}

-- The rules a client needs to draw and price things (the match config can differ from the defaults).
export type RulesView = {
	ticksPerSecond: number,
	boardColumns: number,
	boardRows: number,
	benchSlots: number,
	shopSlots: number,
	maxItemsPerUnit: number,
	rerollCost: number,
	buyXpCost: number,
	maxLevel: number,
	startingHealth: number,
	-- The HUD's stage tracker and economy hints (never rules on the client: the server still decides everything).
	firstStageRounds: number,
	roundsPerStage: number,
	firstStagePveRounds: number,
	pveRoundInLaterStages: number,
	interestStepGold: number,
	interestCap: number,
	shopOdds: { { number } }, -- percent per cost (1..5), per level
}

export type Notice =
	{ kind: "Damaged", amount: number, health: number }
	| { kind: "Eliminated", seat: number, placement: number }
	| { kind: "Drop", gold: number, champion: number, item: number } -- 0 = not this kind
	| { kind: "LevelUp", level: number }
	| { kind: "StarUp", champion: number, star: number }

export type Message =
	{ t: "welcome", version: number, seat: number, rules: RulesView } -- seat 0 = spectator
	| { t: "state", match: MatchView, you: PrivateView? }
	| { t: "combat", round: number, fight: FightView, log: Types.CombatLog }
	| { t: "refused", command: string, code: string }
	| { t: "notice", notice: Notice }
	| { t: "match_over", winner: number, placement: number }

local Protocol = {}

Protocol.VERSION = 1

-- Sanity bounds (the match checks the real ones).
local MAX_SLOT = 64
local MAX_UNIT = 2 ^ 31 - 1
local MAX_COORD = 63
local MAX_ITEM = 9999

type Field = { name: string, kind: "int" | "bool" | "location", lo: number, hi: number }

local function int(name: string, lo: number, hi: number): Field
	return { name = name, kind = "int", lo = lo, hi = hi }
end

local SHAPES: { [string]: { Field } } = {
	buy = { int("slot", 1, MAX_SLOT) },
	reroll = {},
	buy_xp = {},
	sell = { int("unit", 1, MAX_UNIT) },
	move = {
		int("unit", 1, MAX_UNIT),
		{ name = "location", kind = "location", lo = 0, hi = 0 },
		int("x", 0, MAX_COORD),
		int("y", 0, MAX_COORD),
	},
	equip = { int("unit", 1, MAX_UNIT), int("item", 1, MAX_ITEM) },
	unequip = { int("unit", 1, MAX_UNIT), int("slot", 1, MAX_SLOT) },
	combine = { int("a", 1, MAX_ITEM), int("b", 1, MAX_ITEM) },
	lock_shop = { { name = "locked", kind = "bool", lo = 0, hi = 0 } },
	ready = {},
	sync = {},
	pick_module = { int("index", 1, 3) },
	pick_prototype = { int("index", 1, 3) },
	save_dust = {},
	buy_special = {},
	sign_contract = { int("index", 1, 3) },
}

local function fieldOk(f: Field, v: any): boolean
	if f.kind == "bool" then
		return type(v) == "boolean"
	elseif f.kind == "location" then
		return v == "Bench" or v == "Board"
	end
	return type(v) == "number" and v == v // 1 and v >= f.lo and v <= f.hi
end

-- A fresh Command built from `raw`, or why it was refused. Extra keys, metatables and wrong types are all refused.
function Protocol.Validate(raw: any): (Command?, Refusal?)
	if type(raw) ~= "table" or getmetatable(raw) ~= nil then
		return nil, "NotATable"
	end
	local t = rawget(raw, "t")
	local shape = if type(t) == "string" then SHAPES[t] else nil
	if shape == nil then
		return nil, "UnknownCommand"
	end
	local keys = 0
	for _ in raw do
		keys += 1
	end
	if keys ~= #shape + 1 then
		return nil, "BadField"
	end
	local out: { [string]: any } = { t = t }
	for _, f in shape do
		local v = rawget(raw, f.name)
		if not fieldOk(f, v) then
			return nil, "BadField"
		end
		out[f.name] = v
	end
	return out :: any, nil
end

-- Runs a validated command for `seat`. `ready` and `sync` are not match actions: the server handles them (always "Ok" here).
function Protocol.Apply(match: MatchManager.MatchManager, seat: number, c: Command): MatchManager.Result
	if c.t == "buy" then
		return match:TryBuy(seat, c.slot)
	elseif c.t == "reroll" then
		return match:TryReroll(seat)
	elseif c.t == "buy_xp" then
		return match:TryBuyXp(seat)
	elseif c.t == "sell" then
		return match:TrySell(seat, c.unit)
	elseif c.t == "move" then
		return match:TryMove(seat, c.unit, c.location, c.x, c.y)
	elseif c.t == "equip" then
		return match:TryEquip(seat, c.unit, c.item)
	elseif c.t == "unequip" then
		return match:TryUnequip(seat, c.unit, c.slot)
	elseif c.t == "combine" then
		return match:TryCombineItems(seat, c.a, c.b)
	elseif c.t == "lock_shop" then
		return match:TrySetShopLock(seat, c.locked)
	elseif c.t == "pick_module" then
		return match:TryPickModule(seat, c.index)
	elseif c.t == "pick_prototype" then
		return match:TryPickPrototype(seat, c.index)
	elseif c.t == "save_dust" then
		return match:TrySaveDust(seat)
	elseif c.t == "buy_special" then
		return match:TryBuySpecial(seat)
	elseif c.t == "sign_contract" then
		return match:TrySignContract(seat, c.index)
	end
	return "Ok"
end

-- The first reason `value` would not survive a Roblox remote unchanged (nil = it would). Tables must be arrays (keys 1..n,
-- no holes) or dictionaries with string keys only; values are numbers (finite), strings, booleans or such tables.
function Protocol.WireProblem(value: any, path: string?): string?
	local here = path or "message"
	local kind = type(value)
	if kind == "number" then
		if value ~= value or value == math.huge or value == -math.huge then
			return `{here}: not a finite number`
		end
		return nil
	elseif kind == "string" or kind == "boolean" then
		return nil
	elseif kind ~= "table" then
		return `{here}: a {kind} cannot be sent`
	elseif getmetatable(value) ~= nil then
		return `{here}: has a metatable`
	end
	local count, stringKeys = 0, 0
	for k in value do
		count += 1
		if type(k) == "string" then
			stringKeys += 1
		elseif type(k) ~= "number" then
			return `{here}: a {type(k)} key`
		end
	end
	if stringKeys > 0 and stringKeys < count then
		return `{here}: mixes string and number keys`
	elseif stringKeys == 0 and #value ~= count then
		return `{here}: an array with holes or non-sequential keys`
	end
	for k, v in value do
		local problem = Protocol.WireProblem(v, `{here}.{k}`)
		if problem then
			return problem
		end
	end
	return nil
end

return Protocol
