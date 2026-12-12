--!strict
-- Seats players, runs one Session at a time and moves messages between the remotes and the Session.
-- R3: the players present when a match starts get seats 1..n (join order), bots fill the rest; anyone who joins later
-- watches (seat 0). A match starts on the first command from a seated client (its `sync` at boot), and a new one starts
-- RESTART_SECONDS after the last one ended. All rules live in Shared/Protocol/Session; this file only does Roblox glue.

local HttpService = game:GetService("HttpService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Data = require(Shared:WaitForChild("Data"))
local RateLimiter = require(Shared:WaitForChild("Protocol"):WaitForChild("RateLimiter"))
local Session = require(Shared:WaitForChild("Protocol"):WaitForChild("Session"))

local MAX_SEATS = 8
local RESTART_SECONDS = 15
local LOG_SIZES = RunService:IsStudio()

local Lobby = {}

function Lobby.Start(command: RemoteEvent, message: RemoteEvent)
	local session: Session.Session? = nil
	local seatOf: { [Player]: number } = {}
	local joinOrder: { Player } = {}
	local spectatorLimiter = RateLimiter.new(5, 1)
	local endedAt: number? = nil

	local function newSession()
		local humans: { [number]: string } = {}
		seatOf = {}
		for i, player in joinOrder do
			if i <= MAX_SEATS then
				seatOf[player] = i
				humans[i] = player.DisplayName
			else
				seatOf[player] = 0
			end
		end
		local seed = Random.new():NextInteger(1, 2 ^ 31 - 1)
		session = Session.new({ seed = seed, data = Data, humans = humans })
		endedAt = nil
		print(`[W2F server] new match, seed {seed}, {#joinOrder} human(s)`)
	end

	local function send(seat: number, msg: any)
		if LOG_SIZES and msg.t == "combat" then
			print(`[W2F server] combat log {#msg.log.events} events, ~{#HttpService:JSONEncode(msg)} bytes as JSON`)
		end
		for player, s in seatOf do
			if s == seat then
				message:FireClient(player, msg)
			end
		end
	end

	Players.PlayerAdded:Connect(function(player)
		table.insert(joinOrder, player)
		if session == nil then
			newSession()
		else
			seatOf[player] = 0
		end
	end)

	Players.PlayerRemoving:Connect(function(player)
		local i = table.find(joinOrder, player)
		if i then
			table.remove(joinOrder, i)
		end
		local seat = seatOf[player]
		seatOf[player] = nil
		spectatorLimiter:Forget(player)
		local s = session
		if s and seat and seat > 0 then
			s:Leave(seat)
		end
		if #joinOrder == 0 and s then
			s:Close()
			session = nil
		end
	end)

	command.OnServerEvent:Connect(function(player, raw)
		local s = session
		local seat = seatOf[player]
		if s == nil or seat == nil then
			return
		end
		if seat == 0 then
			if spectatorLimiter:Allow(player, os.clock()) and type(raw) == "table" and rawget(raw, "t") == "sync" then
				message:FireClient(player, s:Welcome(0))
				s:Resend()
			end
			return
		end
		s:Handle(seat, raw)
		if s:Match():Phase() == "NotStarted" then
			s:Start()
		end
	end)

	RunService.Heartbeat:Connect(function(dt)
		local s = session
		if s == nil then
			return
		end
		s:Advance(dt)
		local recipients: { number } = {}
		for _, seat in seatOf do
			if not table.find(recipients, seat) then
				table.insert(recipients, seat)
			end
		end
		table.sort(recipients)
		for _, o in s:Drain(recipients) do
			send(o.seat, o.message)
		end
		if s:IsFinished() then
			local now = os.clock()
			if endedAt == nil then
				endedAt = now
			elseif now - (endedAt :: number) >= RESTART_SECONDS and #joinOrder > 0 then
				s:Close()
				newSession()
				for player, seat in seatOf do
					message:FireClient(player, (session :: Session.Session):Welcome(seat))
				end
			end
		end
	end)

	for _, player in Players:GetPlayers() do
		if not table.find(joinOrder, player) then
			table.insert(joinOrder, player)
		end
	end
	if #joinOrder > 0 and session == nil then
		newSession()
	end
end

return Lobby
