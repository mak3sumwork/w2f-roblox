--!strict
-- One running match as the server sees it: the MatchManager, the bots, the message Feed, the rate limiter and the
-- `ready` votes. Pure Luau (the server passes real time in as `dt` seconds), so the whole server loop is tested in Lune;
-- `Server/Lobby` only moves remote arguments in and messages out.
--
-- Time: `Advance(dt)` adds real seconds to an accumulator and calls `MatchManager:Tick()` once per 1/30 s (at most one
-- second of backlog). Bots play right after the tick that opens a Planning phase. When every living human is ready the
-- Planning phase ends early; when no human is left alive the match runs one phase per Advance until it is over.

local Bot = require("../Match/Bot")
local Config = require("../Match/Config")
local Feed = require("./Feed")
local Fixed = require("../Engine/Fixed")
local MatchManager = require("../Match/MatchManager")
local Protocol = require("../Protocol")
local RateLimiter = require("./RateLimiter")
local Views = require("./Views")

export type Options = {
	seed: number,
	data: MatchManager.MatchData,
	humans: { [number]: string }, -- seat -> display name; every other seat is a bot
	config: Config.MatchConfig?,
}

type Fields = {
	match: MatchManager.MatchManager,
	feed: Feed.Feed,
	seed: number,
	humans: { [number]: string },
	bots: { [number]: Bot.Bot },
	limiter: RateLimiter.RateLimiter,
	direct: { Feed.Outgoing }, -- answers to one seat (refusals, welcome), sent before the feed
	ready: { [number]: boolean },
	readyRound: number,
	clock: number, -- seconds since the session was made (rate limiter clock)
	backlog: number, -- seconds not yet turned into ticks
}

local Session = {}
Session.__index = Session

export type Session = typeof(setmetatable({} :: Fields, Session))

local TICK = 1 / Fixed.TICKS_PER_SECOND
local MAX_BACKLOG = 1
local BURST, PER_SECOND = 20, 20
local MAX_ECHO = 24 -- longest command name echoed back in a refusal

function Session.new(o: Options): Session
	local config = o.config or Config.new()
	local match = MatchManager.new({ config = config, data = o.data, seed = o.seed })
	local names: { [number]: string } = {}
	local bots: { [number]: Bot.Bot } = {}
	for seat in match:Players() do
		local human = o.humans[seat]
		if human then
			names[seat] = human
		else
			names[seat] = `Bot {seat}`
			bots[seat] = Bot.new(seat, o.seed)
		end
	end
	for seat in o.humans do
		assert(match:Player(seat), `Session: seat {seat} does not exist`)
	end
	return setmetatable({
		match = match,
		feed = Feed.new(match, names),
		seed = o.seed,
		humans = table.clone(o.humans),
		bots = bots,
		limiter = RateLimiter.new(BURST, PER_SECOND),
		direct = {},
		ready = {},
		readyRound = 0,
		clock = 0,
		backlog = 0,
	}, Session)
end

-- Bot seats in ascending order (pairs order never decides who acts first).
local function runBots(self: Session)
	if self.match:Phase() ~= "Planning" then
		return
	end
	local seats: { number } = {}
	for seat in self.bots do
		table.insert(seats, seat)
	end
	table.sort(seats)
	for _, seat in seats do
		self.bots[seat]:Tick(self.match)
	end
end

local function livingHumans(self: Session): { number }
	local out: { number } = {}
	for _, seat in self.match:AliveSeats() do
		if self.humans[seat] then
			table.insert(out, seat)
		end
	end
	return out
end

-- Ends Planning early once every living human has voted this round.
local function checkReady(self: Session)
	local m = self.match
	if m:Phase() ~= "Planning" or self.readyRound ~= m:Round() then
		return
	end
	local humans = livingHumans(self)
	if #humans == 0 then
		return
	end
	for _, seat in humans do
		if not self.ready[seat] then
			return
		end
	end
	runBots(self)
	m:SkipPhase()
	runBots(self)
end

function Session.Start(self: Session)
	self.match:Start()
	runBots(self)
end

function Session.Advance(self: Session, dt: number)
	if dt ~= dt or dt <= 0 then
		return
	end
	self.clock += dt
	self.backlog = math.min(self.backlog + dt, MAX_BACKLOG)
	local m = self.match
	while self.backlog >= TICK do
		self.backlog -= TICK
		m:Tick()
		runBots(self)
	end
	if not m:IsFinished() and m:Phase() ~= "NotStarted" and #livingHumans(self) == 0 then
		m:SkipPhase()
		runBots(self)
	end
end

local function answer(self: Session, seat: number, message: Protocol.Message)
	table.insert(self.direct, { seat = seat, message = message })
end

function Session.Welcome(self: Session, seat: number): Protocol.Message
	return { t = "welcome", version = Protocol.VERSION, seat = seat, rules = Views.Rules(self.match.config) }
end

-- A full `state` goes to every recipient at the next Drain (a spectator joined or asked for a resync).
function Session.Resend(self: Session)
	self.feed:MarkDirty()
end

-- One raw remote argument from the human in `seat`. Anything can arrive here; a refused command changes nothing.
-- Over the rate limit = dropped without an answer.
function Session.Handle(self: Session, seat: number, raw: any)
	if self.humans[seat] == nil or not self.limiter:Allow(seat, self.clock) then
		return
	end
	local c, refusal = Protocol.Validate(raw)
	if c == nil then
		local name = if type(raw) == "table" and getmetatable(raw) == nil then rawget(raw, "t") else nil
		local echo = if type(name) == "string" then string.sub(name, 1, MAX_ECHO) else "?"
		answer(self, seat, { t = "refused", command = echo, code = refusal or "BadField" })
		return
	end
	if c.t == "sync" then
		answer(self, seat, self:Welcome(seat))
		self.feed:MarkDirty()
	elseif c.t == "ready" then
		local m = self.match
		if m:Phase() ~= "Planning" then
			answer(self, seat, { t = "refused", command = "ready", code = "WrongPhase" })
			return
		end
		if self.readyRound ~= m:Round() then
			self.readyRound = m:Round()
			self.ready = {}
		end
		self.ready[seat] = true
		checkReady(self)
	else
		local result = Protocol.Apply(self.match, seat, c)
		if result ~= "Ok" then
			answer(self, seat, { t = "refused", command = c.t :: string, code = result })
		else
			-- Some actions fire no match event (shop lock, contracts, origin picks): every accepted one resends the state.
			self.feed:MarkDirty()
		end
	end
end

-- The human in `seat` left: a bot plays the seat from now on (it keeps its board, gold and Health).
function Session.Leave(self: Session, seat: number)
	if self.humans[seat] == nil then
		return
	end
	self.humans[seat] = nil
	self.bots[seat] = Bot.new(seat, self.seed)
	self.limiter:Forget(seat)
	runBots(self)
	checkReady(self)
end

-- Everything to send now: direct answers first, then the feed (see Feed.Drain). `recipients` = the seats with a
-- connected client (0 = spectators).
function Session.Drain(self: Session, recipients: { number }): { Feed.Outgoing }
	local out: { Feed.Outgoing } = {}
	for _, o in self.direct do
		if table.find(recipients, o.seat) then
			table.insert(out, o)
		end
	end
	self.direct = {}
	for _, o in self.feed:Drain(recipients) do
		table.insert(out, o)
	end
	return out
end

function Session.Match(self: Session): MatchManager.MatchManager
	return self.match
end

function Session.IsFinished(self: Session): boolean
	return self.match:IsFinished()
end

function Session.Close(self: Session)
	self.feed:Close()
end

return Session
