--!strict
local Check = require("./check")
local CombatSimulator = require("../src/Shared/Engine/CombatSimulator")
local Data = require("../src/Shared/Data")
local ReplayTiming = require("../src/Shared/Protocol/ReplayTiming")
local Types = require("../src/Shared/Engine/Types")

local boardA: { Types.Placement } = {
	{ champion = 102, star = 2, x = 2, y = 3 },
	{ champion = 104, star = 1, x = 4, y = 3 },
	{ champion = 105, star = 1, x = 1, y = 1 },
	{ champion = 106, star = 1, x = 3, y = 1 },
	{ champion = 201, star = 1, x = 5, y = 0 },
}
local boardB: { Types.Placement } = {
	{ champion = 305, star = 1, x = 3, y = 4 },
	{ champion = 303, star = 1, x = 5, y = 4 },
	{ champion = 301, star = 1, x = 2, y = 6 },
	{ champion = 302, star = 1, x = 4, y = 7 },
	{ champion = 101, star = 1, x = 1, y = 5 },
}

return function()
	local cues = ReplayTiming.Cues({
		{ t = "Damage", tick = 40 },
		{ t = "Attack", tick = 40, windup = 6, flight = 5 },
		{ t = "SpellCast", tick = 50, windup = 9 },
		{ t = "Attack", tick = 3, windup = 6, flight = 0 },
		{ t = "Death", tick = 40 },
	})
	local kinds: { string } = {}
	for _, c in cues do
		table.insert(kinds, `{c.kind}@{c.at}`)
	end
	Check.equal(
		table.concat(kinds, " "),
		"Windup@0 Impact@3 Windup@29 Launch@35 Damage@40 Impact@40 Death@40 Channel@41 Cast@50",
		"cues sorted by start tick, log order on ties, starts clamped at 0, no Launch without flight"
	)

	local log = CombatSimulator.Simulate({ boardA = boardA, boardB = boardB, seed = 7, champions = Data.champions })
	local all = ReplayTiming.Cues(log.events)
	local ordered, impactsOnTick, counted = true, true, 0
	for i, c in all do
		if i > 1 and (all[i - 1].at > c.at or (all[i - 1].at == c.at and all[i - 1].order > c.order)) then
			ordered = false
		end
		if c.kind ~= "Windup" and c.kind ~= "Launch" and c.kind ~= "Channel" then
			counted += 1
			if c.at ~= c.event.tick then
				impactsOnTick = false
			end
		end
	end
	Check.truthy(ordered, "a real log's cues are in play order")
	Check.truthy(impactsOnTick, "every state change and impact plays on its own tick")
	Check.equal(counted, #log.events, "one impact / state cue per event")

	Check.equal(ReplayTiming.Progress(5, 10, 6), 0, "progress before the start")
	Check.equal(ReplayTiming.Progress(13, 10, 6), 0.5, "progress halfway")
	Check.equal(ReplayTiming.Progress(99, 10, 6), 1, "progress after the end")
	Check.equal(ReplayTiming.Progress(10, 10, 0), 1, "zero duration is done")
end
