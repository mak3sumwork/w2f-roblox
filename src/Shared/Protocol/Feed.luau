--!strict
-- Decides which message goes to whom (the privacy rule, docs/PROTOCOL.md). It listens to a MatchManager, queues messages
-- and remembers that the state changed; the server calls `Drain(recipients)` once per frame and sends what comes back.
-- A recipient is a seat (its owner gets its private view) or 0 (a spectator: public view only). Seats not listed (bots)
-- get nothing; messages queued for them are dropped at the next Drain.

local MatchManager = require("../Match/MatchManager")
local Protocol = require("../Protocol")
local Pve = require("../Match/Pve")
local Roster = require("../Match/Roster")
local Views = require("./Views")

export type Outgoing = { seat: number, message: Protocol.Message }

-- `to` nil = every recipient. `build` makes the message for one recipient seat.
type Entry = { to: number?, build: (seat: number) -> Protocol.Message }

type Fields = {
	match: MatchManager.MatchManager,
	names: { [number]: string },
	queue: { Entry },
	dirty: boolean,
	listener: { [string]: any },
}

local Feed = {}
Feed.__index = Feed

export type Feed = typeof(setmetatable({} :: Fields, Feed))

local function constant(message: Protocol.Message): (seat: number) -> Protocol.Message
	return function()
		return message
	end
end

local function push(self: Feed, to: number?, message: Protocol.Message)
	table.insert(self.queue, { to = to, build = constant(message) })
end

local function notice(self: Feed, to: number?, n: Protocol.Notice)
	push(self, to, { t = "notice", notice = n })
end

-- Every MatchManager event marks the state as changed; some also queue a message.
local EVENTS = {
	"OnPhaseChanged",
	"OnCombatSimulated",
	"OnPlayerDamaged",
	"OnPlayerEliminated",
	"OnMatchEnded",
	"OnPveDrop",
	"OnShopChanged",
	"OnIncomeGranted",
	"OnLevelUp",
	"OnUnitBought",
	"OnUnitSold",
	"OnUnitMoved",
	"OnUnitMerged",
	"OnItemEquipped",
	"OnItemUnequipped",
	"OnBagItemsCombined",
}

function Feed.new(match: MatchManager.MatchManager, names: { [number]: string }): Feed
	local self = setmetatable({ match = match, names = names, queue = {}, dirty = true, listener = {} }, Feed)
	local messages: { [string]: (...any) -> () } = {
		OnCombatSimulated = function(round: number, o: MatchManager.Outcome)
			local log = o.log
			if log == nil then
				return
			end
			local m = o.matchup
			local fight: Protocol.FightView =
				{ home = m.home, away = m.away, ghost = m.ghost, pve = m.pve, encounter = m.encounter }
			local message: Protocol.Message = { t = "combat", round = round, fight = fight, log = log }
			push(self, m.home, message)
			if not m.pve and not m.ghost then
				push(self, m.away, message)
			end
		end,
		OnPlayerDamaged = function(seat: number, damage: number, health: number)
			notice(self, seat, { kind = "Damaged", amount = damage, health = math.max(0, health) })
		end,
		OnPlayerEliminated = function(seat: number, placement: number)
			notice(self, nil, { kind = "Eliminated", seat = seat, placement = placement })
		end,
		OnPveDrop = function(seat: number, drop: Pve.Drop)
			notice(
				self,
				seat,
				{ kind = "Drop", gold = drop.gold or 0, champion = drop.champion or 0, item = drop.item or 0 }
			)
		end,
		OnLevelUp = function(seat: number, level: number)
			notice(self, seat, { kind = "LevelUp", level = level })
		end,
		OnUnitMerged = function(seat: number, merge: Roster.Merge)
			notice(self, seat, { kind = "StarUp", champion = merge.upgraded.champion, star = merge.upgraded.star })
		end,
		OnMatchEnded = function(winner: number)
			table.insert(self.queue, {
				to = nil,
				build = function(seat: number): Protocol.Message
					local p = if seat > 0 then match:Player(seat) else nil
					return { t = "match_over", winner = winner, placement = if p then p.placement else 0 }
				end,
			})
		end,
	}
	for _, name in EVENTS do
		local handler = messages[name]
		self.listener[name] = function(...: any)
			self.dirty = true
			if handler then
				handler(...)
			end
		end
	end
	match:AddListener(self.listener)
	return self
end

-- The state changed without a match event (e.g. the shop lock), or a client asked for a full resend.
function Feed.MarkDirty(self: Feed)
	self.dirty = true
end

-- Everything to send now, in order: the queued messages, then a fresh `state` per recipient if anything changed.
function Feed.Drain(self: Feed, recipients: { number }): { Outgoing }
	local out: { Outgoing } = {}
	for _, e in self.queue do
		for _, seat in recipients do
			if e.to == nil or e.to == seat then
				table.insert(out, { seat = seat, message = e.build(seat) })
			end
		end
	end
	self.queue = {}
	if self.dirty then
		self.dirty = false
		local view = Views.Match(self.match, self.names)
		for _, seat in recipients do
			local you = if seat > 0 then Views.Private(self.match, seat) else nil
			table.insert(out, { seat = seat, message = { t = "state", match = view, you = you } })
		end
	end
	return out
end

-- Stops listening (the match is over and the server drops it).
function Feed.Close(self: Feed)
	self.match:RemoveListener(self.listener)
end

return Feed
