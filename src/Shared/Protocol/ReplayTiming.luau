--!strict
-- When the replay shows what (presentation only; the log already decided everything). An event's tick is the tick of IMPACT,
-- so an Attack starts its windup `windup + flight` ticks earlier and launches its projectile `flight` ticks earlier, and a
-- SpellCast starts channelling `windup` ticks earlier. `Cues` turns a log's events into one list in play order: by start tick,
-- then by position in the log, so state changes that share a tick (damage, then the death) keep the log's order.

export type Cue = {
	at: number, -- tick the cue plays (never below 0)
	kind: string, -- "Windup" | "Launch" | "Impact" (Attack), "Channel" | "Cast" (SpellCast), else the event type
	event: { [string]: any },
	order: number, -- position in the list before sorting (tie-break)
}

local ReplayTiming = {}

function ReplayTiming.Cues(events: { { [string]: any } }): { Cue }
	local cues: { Cue } = {}
	local function add(at: number, kind: string, e: { [string]: any })
		table.insert(cues, { at = math.max(0, at), kind = kind, event = e, order = #cues + 1 })
	end
	for _, e in events do
		local t = e.t :: string
		if t == "Attack" then
			local windup = e.windup or 0
			local flight = e.flight or 0
			add(e.tick - windup - flight, "Windup", e)
			if flight > 0 then
				add(e.tick - flight, "Launch", e)
			end
			add(e.tick, "Impact", e)
		elseif t == "SpellCast" then
			add(e.tick - (e.windup or 0), "Channel", e)
			add(e.tick, "Cast", e)
		else
			add(e.tick, t, e)
		end
	end
	table.sort(cues, function(a: Cue, b: Cue): boolean
		if a.at ~= b.at then
			return a.at < b.at
		end
		return a.order < b.order
	end)
	return cues
end

-- How far along [start, start + duration] `now` is, from 0 to 1 (a zero duration is already done).
function ReplayTiming.Progress(now: number, start: number, duration: number): number
	if duration <= 0 then
		return 1
	end
	return math.clamp((now - start) / duration, 0, 1)
end

return ReplayTiming
