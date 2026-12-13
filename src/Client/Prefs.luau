--!strict
-- The player's client settings (look and controls only, never rules): UI scale, what the world draws, colour-blind
-- costs, tips, camera framing and hotkeys. Anything can read a value and listen for changes. Roblox has no per-device
-- storage a client can write, so settings last for the session; keeping them across visits needs the server's
-- DataStore (R10, ask the user first).
local Prefs = {}

export type Key =
	"uiScale"
	| "healthBars"
	| "damageNumbers"
	| "accessibleCosts"
	| "tips"
	| "cameraClose"
	| "keyReroll"
	| "keyBuyXp"
	| "keySell"
	| "keyMove"
	| "keyHome"

local values: { [string]: any } = {
	uiScale = 1,
	healthBars = true,
	damageNumbers = true,
	accessibleCosts = false,
	tips = true,
	cameraClose = false,
	keyReroll = Enum.KeyCode.D,
	keyBuyXp = Enum.KeyCode.F,
	keySell = Enum.KeyCode.E,
	keyMove = Enum.KeyCode.W,
	keyHome = Enum.KeyCode.Space,
}

local listeners: { (key: string, value: any) -> () } = {}

function Prefs.Get(key: Key | string): any
	return values[key]
end

function Prefs.Set(key: Key | string, value: any)
	if values[key] == value then
		return
	end
	values[key] = value
	for _, listener in table.clone(listeners) do
		task.spawn(listener, key, value)
	end
end

-- Calls `listener(key, value)` after every change.
function Prefs.Changed(listener: (key: string, value: any) -> ())
	table.insert(listeners, listener)
end

return Prefs
