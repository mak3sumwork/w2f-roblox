--!strict
local Bot = require("../src/Shared/Match/Bot")
local Check = require("./check")
local Config = require("../src/Shared/Match/Config")
local Data = require("../src/Shared/Data")
local Feed = require("../src/Shared/Protocol/Feed")
local MatchManager = require("../src/Shared/Match/MatchManager")
local PlayerState = require("../src/Shared/Match/PlayerState")
local Protocol = require("../src/Shared/Protocol")
local Views = require("../src/Shared/Protocol/Views")

local PUBLIC_KEYS = { "alive", "board", "health", "interest", "level", "name", "placement", "seat", "streak", "traits" }

local function keysOf(t: { [string]: any }): string
	local keys: { string } = {}
	for k in t do
		table.insert(keys, k)
	end
	table.sort(keys)
	return table.concat(keys, ",")
end

local function views()
	local m = MatchManager.new({ config = Config.new(), data = Data, seed = 5 })
	m:Start()
	local p = m:Player(1) :: PlayerState.PlayerState
	Check.equal(Views.Private(m, 9), nil, "no private view for a seat that does not exist")
	local mine = Views.Private(m, 1) :: Protocol.PrivateView
	Check.equal(mine.gold, p.gold, "private: gold")
	Check.equal(mine.level, p.level, "private: level")
	Check.equal(#mine.shop, 5, "private: 5 shop slots")
	mine.shop[1] = -1
	Check.truthy(p.shop:Slots()[1] ~= -1, "private: the shop is a copy")
	Check.equal(#mine.bench, 1, "private: the opening unit is on the bench")
	Check.equal(Protocol.WireProblem(mine), nil, "private: wire-safe")

	-- Four copies = a 2-star and a 1-star of the same champion. Both on the board count the champion once.
	p.level = 5
	p.roster:SetBoardCapacity(5)
	local champion = Data.championIds[1]
	for _ = 1, 4 do
		Check.equal(p:AcquireUnit(champion, 0, false), "Ok", "a copy joins")
	end
	local x = 0
	for _, u in table.clone(p.roster:Units()) do
		if u.champion == champion and u.location == "Bench" then
			Check.equal(m:TryMove(1, u.id, "Board", x, 3), "Ok", "onto the board")
			x += 1
		end
	end
	local public = Views.Player(m, 1, "Me")
	Check.equal(keysOf(public :: any), table.concat(PUBLIC_KEYS, ","), "public: no gold, shop, bench or bag")
	-- Interest coins are public: one per 10 gold, capped, never negative.
	for _, case in { { 0, 0 }, { 9, 0 }, { 10, 1 }, { 37, 3 }, { 50, 5 }, { 99, 5 } } do
		p.gold = case[1]
		Check.equal(Views.Player(m, 1, "x").interest, case[2], `interest at {case[1]} gold`)
	end
	Check.equal(public.name, "Me", "public: the name")
	p.health = -7
	Check.equal(Views.Player(m, 1, "Me").health, 0, "public: Health below 0 is shown as 0")
	p.health = 100
	local onBoard = 0
	for _, u in p.roster:Units() do
		if u.location == "Board" then
			onBoard += 1
		end
	end
	Check.equal(#public.board, onBoard, "public: every board unit")
	Check.truthy(onBoard >= 2, "public: two copies of the champion are on the board")
	for _, name in Data.champions[champion].traits do
		for _, t in public.traits do
			if t.name == name then
				Check.equal(t.count, 1, `public: {name} counts the champion once`)
			end
		end
	end
	local view = Views.Match(m, { [1] = "Me" })
	Check.equal(view.players[2].name, "Seat 2", "public: default names")
	Check.equal(view.phase, "Planning", "public: the phase")
	Check.equal(view.stage * 10 + view.inStage, 11, "public: stage 1-1")
	Check.equal(view.ticksLeft, m:TicksRemaining(), "public: ticks left")
	Check.equal(Protocol.WireProblem(view), nil, "public: wire-safe")
	Check.equal(Protocol.WireProblem(Views.Rules(m.config)), nil, "rules: wire-safe")
end

-- A whole bot match through a Feed with two seated recipients and a spectator.
local function feed()
	local m = MatchManager.new({ config = Config.new(), data = Data, seed = 21 })
	local f = Feed.new(m, { [1] = "Alice", [3] = "Bob" })
	local recipients = { 1, 3, 0 }
	local bots: { Bot.Bot } = {}
	for seat = 1, 8 do
		bots[seat] = Bot.new(seat, 21)
	end
	local damaged: { [number]: number } = {}
	m:AddListener({
		OnPlayerDamaged = function(seat: number)
			damaged[seat] = (damaged[seat] or 0) + 1
		end,
	})

	local problems: { string } = {}
	local function problem(text: string)
		if #problems < 5 then
			table.insert(problems, text)
		end
	end
	local combats: { [string]: number } = {}
	local damagedNotices: { [number]: number } = {}
	local eliminations: { [number]: number } = {}
	local overs: { [number]: Protocol.Message } = {}
	local states = 0
	local function drain()
		for _, o in f:Drain(recipients) do
			local msg = o.message
			local wire = Protocol.WireProblem(msg)
			if wire then
				problem(`{msg.t}: {wire}`)
			end
			if msg.t == "state" then
				states += 1
				if o.seat == 0 and msg.you ~= nil then
					problem("a spectator got a private view")
				elseif o.seat > 0 and (msg.you == nil or msg.you.seat ~= o.seat) then
					problem(`seat {o.seat} did not get its own private view`)
				end
			elseif msg.t == "combat" then
				local fight = msg.fight
				local participant = o.seat == fight.home or (o.seat == fight.away and not fight.pve and not fight.ghost)
				if not participant then
					problem(`seat {o.seat} got someone else's fight`)
				end
				local key = `{msg.round}:{o.seat}`
				combats[key] = (combats[key] or 0) + 1
			elseif msg.t == "notice" then
				local n = msg.notice
				if n.kind == "Damaged" then
					damagedNotices[o.seat] = (damagedNotices[o.seat] or 0) + 1
				elseif n.kind == "Eliminated" then
					eliminations[o.seat] = (eliminations[o.seat] or 0) + 1
				end
			elseif msg.t == "match_over" then
				if overs[o.seat] then
					problem(`seat {o.seat} got match_over twice`)
				end
				overs[o.seat] = msg
			end
		end
	end

	m:Start()
	drain()
	Check.equal(states, 3, "a state for every recipient after Start")
	Check.equal(#f:Drain(recipients), 0, "nothing to send when nothing changed")
	f:MarkDirty()
	Check.equal(#f:Drain(recipients), 3, "MarkDirty resends the state")
	while not m:IsFinished() do
		for _, b in bots do
			b:Tick(m)
		end
		drain()
		m:SkipPhase()
		drain()
	end

	Check.equal(problems[1], nil, "feed: no problem")
	for key, n in combats do
		Check.equal(n, 1, `one combat message per round and seat ({key})`)
	end
	Check.equal(combats["1:1"], 1, "seat 1 watched its round 1 fight")
	Check.equal(combats["1:0"], nil, "the spectator gets no fight")
	for _, seat in { 1, 3 } do
		Check.equal(damagedNotices[seat], damaged[seat], `seat {seat} got a notice for each of its losses only`)
	end
	Check.equal(damagedNotices[0], nil, "the spectator gets no damage notices")
	for _, seat in recipients do
		Check.equal(eliminations[seat], 7, `seat {seat} saw all 7 eliminations`)
		local over = overs[seat]
		Check.truthy(over ~= nil and over.t == "match_over", `seat {seat} got match_over`)
		if over and over.t == "match_over" then
			Check.equal(over.winner, m:Winner(), `seat {seat}: the winner`)
			local p = m:Player(seat)
			Check.equal(over.placement, if p then p.placement else 0, `seat {seat}: its placement`)
		end
	end
	f:Close()
	m:Fire("OnPhaseChanged", "Planning", "Combat", 99)
	Check.equal(#f:Drain(recipients), 0, "a closed feed no longer listens")
end

return function()
	views()
	feed()
end
