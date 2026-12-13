--!strict
local Check = require("./check")
local Data = require("../src/Shared/Data")
local Feed = require("../src/Shared/Protocol/Feed")
local PlayerState = require("../src/Shared/Match/PlayerState")
local Protocol = require("../src/Shared/Protocol")
local Session = require("../src/Shared/Protocol/Session")

local FRAME = 1 / 60

local function new(seed: number, humans: { [number]: string }?): Session.Session
	local s = Session.new({ seed = seed, data = Data, humans = humans or { [1] = "Me" } })
	s:Start()
	return s
end

local function refusals(out: { Feed.Outgoing }): { string }
	local codes: { string } = {}
	for _, o in out do
		local m = o.message
		if m.t == "refused" then
			table.insert(codes, `{m.command}:{m.code}`)
		end
	end
	return codes
end

-- Hostile input: every malformed argument is answered with `refused` and changes nothing.
local function hostile()
	local s = new(11)
	local p = s:Match():Player(1) :: PlayerState.PlayerState
	s:Drain({ 1 })
	local gold, shop = p.gold, table.concat(p.shop:Slots(), ",")
	local cyclic: { [string]: any } = { t = "buy" }
	cyclic.slot = cyclic
	local junk: { any } = {
		nil,
		42,
		"buy",
		{},
		{ t = "buy" },
		{ t = "buy", slot = 0 },
		{ t = "buy", slot = 1.5 },
		{ t = "buy", slot = 0 / 0 },
		{ t = "buy", slot = 1, extra = true },
		{ t = string.rep("x", 1000) },
		cyclic,
		setmetatable({ t = "reroll" }, {}),
	}
	for i = 1, 12 do
		s:Handle(1, junk[i])
	end
	local codes = refusals(s:Drain({ 1 }))
	Check.equal(#codes, 12, "every malformed command gets one answer")
	Check.equal(codes[1], "?:NotATable", "nil")
	Check.equal(codes[6], "buy:BadField", "slot 0")
	Check.equal(#codes[10], #"UnknownCommand" + 1 + 24, "a long command name is cut before it is echoed")
	Check.equal(p.gold, gold, "no gold moved")
	Check.equal(table.concat(p.shop:Slots(), ","), shop, "the shop did not change")

	-- A valid command the match refuses: the match's result code comes back.
	p.gold = 0
	s:Handle(1, { t = "reroll" })
	Check.equal(refusals(s:Drain({ 1 }))[1], "reroll:NotEnoughGold", "the match's refusal is passed on")

	-- Commands for a bot seat or a seat nobody holds are ignored without an answer.
	s:Handle(2, { t = "reroll" })
	s:Handle(9, { t = "reroll" })
	Check.equal(#refusals(s:Drain({ 1, 2, 9 })), 0, "bot and empty seats are ignored")
end

-- 20 commands at once, then 20 per second; extra commands vanish without an answer.
local function rateLimit()
	local s = new(12)
	s:Drain({ 1 })
	for _ = 1, 30 do
		s:Handle(1, { t = "bogus" })
	end
	Check.equal(#refusals(s:Drain({ 1 })), 20, "a burst of 30 gets 20 answers")
	s:Advance(0.5)
	for _ = 1, 30 do
		s:Handle(1, { t = "bogus" })
	end
	Check.equal(#refusals(s:Drain({ 1 })), 10, "half a second later: 10 more")
end

-- `ready` from every living human ends Planning early, after the bots played their round.
local function ready()
	local s = new(13, { [1] = "A", [2] = "B" })
	local m = s:Match()
	Check.equal(m:Phase(), "Planning", "planning after Start")
	local bot = m:Player(3) :: PlayerState.PlayerState
	local fielded = false
	for _, u in bot.roster:Units() do
		fielded = fielded or u.location == "Board"
	end
	Check.truthy(fielded, "bots played at Start (a unit is on their board)")
	s:Handle(1, { t = "ready" })
	s:Advance(FRAME)
	Check.equal(m:Phase(), "Planning", "one vote of two: still planning")
	s:Handle(2, { t = "ready" })
	Check.equal(m:Phase(), "Combat", "both voted: combat")
	s:Handle(1, { t = "ready" })
	Check.equal(refusals(s:Drain({ 1, 2 }))[1], "ready:WrongPhase", "ready outside Planning is refused")
	while m:Phase() ~= "Planning" do
		s:Advance(FRAME)
	end
	s:Handle(1, { t = "ready" })
	Check.equal(m:Phase(), "Planning", "votes do not carry over to the next round")
	s:Leave(2)
	Check.equal(m:Phase(), "Combat", "the other human left: the remaining vote is enough")
	s:Leave(2)
	Check.equal(m:Phase(), "Combat", "leaving twice does nothing")
end

-- Time comes in as real seconds: 30 ticks per second, at most one second of backlog, junk dt ignored.
local function clock()
	local s = new(14)
	local m = s:Match()
	local left = m:TicksRemaining()
	s:Advance(1)
	Check.equal(m:TicksRemaining(), left - 30, "one second = 30 ticks")
	for _ = 1, 60 do
		s:Advance(FRAME)
	end
	Check.equal(m:TicksRemaining(), left - 60, "60 frames of 1/60 s = 30 more ticks (within one tick)")
	s:Advance(10)
	Check.truthy(m:TicksRemaining() >= left - 91, "a 10 s stall only catches up one second")
	local before = m:TicksRemaining()
	s:Advance(0 / 0)
	s:Advance(-5)
	Check.equal(m:TicksRemaining(), before, "NaN and negative dt are ignored")
end

-- A whole match with one human who only votes ready, driven frame by frame like the server. Every message is wire-safe,
-- private views and combat logs reach only their owners, and the match ends once the human is out.
local function wholeMatch()
	local s = new(15)
	local m = s:Match()
	local recipients = { 1, 0 }
	local combats, states, frames = 0, 0, 0
	local lastRound = 0
	local over: Protocol.Message? = nil
	while not s:IsFinished() do
		frames += 1
		assert(frames < 200000, "the match did not end")
		if m:Phase() == "Planning" and m:Round() ~= lastRound then
			lastRound = m:Round()
			s:Handle(1, { t = "ready" })
		end
		s:Advance(FRAME)
		for _, o in s:Drain(recipients) do
			local msg = o.message
			local problem = Protocol.WireProblem(msg)
			if problem then
				Check.equal(problem, nil, "every message is wire-safe")
			end
			if msg.t == "state" then
				states += 1
				Check.equal(msg.you ~= nil, o.seat == 1, "only the seated human gets a private view")
			elseif msg.t == "combat" then
				combats += 1
				Check.equal(o.seat, 1, "combat logs only to the fighter")
				Check.truthy(msg.fight.home == 1 or msg.fight.away == 1, "the human is in the fight it receives")
			elseif msg.t == "match_over" and o.seat == 1 then
				over = msg
			end
		end
	end
	local me = m:Player(1) :: PlayerState.PlayerState
	Check.truthy(combats >= 3, "the human saw its fights")
	Check.truthy(states < frames, "at most one state per frame, none when nothing changed")
	Check.truthy(over ~= nil, "match_over arrives")
	if over and over.t == "match_over" then
		Check.equal(over.placement, me.placement, "match_over carries the human's placement")
		Check.equal(over.winner, m:Winner(), "and the winner")
	end
	Check.equal(#m:VerifyPoolIntegrity(), 0, "pool intact at the end")
end

-- `sync` resends welcome + state; Leave hands the seat to a bot that keeps playing.
local function syncAndLeave()
	local s = new(16)
	s:Drain({ 1 })
	s:Handle(1, { t = "sync" })
	local out = s:Drain({ 1 })
	Check.equal(out[1].message.t, "welcome", "sync: welcome first")
	Check.equal(out[2].message.t, "state", "then the state")
	local w = s:Welcome(1)
	if w.t == "welcome" then
		Check.equal(w.seat, 1, "welcome: the seat")
		Check.equal(w.rules.shopSlots, 5, "welcome: the rules")
	end
	s:Leave(1)
	s:Handle(1, { t = "sync" })
	Check.equal(#refusals(s:Drain({ 1 })), 0, "a left seat is a bot: its commands are ignored")
	local m = s:Match()
	while not s:IsFinished() do
		s:Advance(1)
	end
	Check.truthy(m:Winner() > 0, "with no human left the match runs to the end")
end

return function()
	hostile()
	rateLimit()
	ready()
	clock()
	wholeMatch()
	syncAndLeave()
end
