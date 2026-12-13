--!strict
-- The hotkeys, on the Input Action System: one InputContext with a Bool InputAction per command, each with a keyboard
-- InputBinding whose key comes from Prefs (rebinding in Settings changes the binding's KeyCode). Defaults: D reroll,
-- F buy XP, E sell the unit under the pointer, W move it between bench and board, Space back to your own board.
-- Typing into a text box never triggers them (Roblox sinks keys while a TextBox has focus).
local Prefs = require(script.Parent.Parent:WaitForChild("Prefs"))

local Hotkeys = {}

export type Action = "Reroll" | "BuyXp" | "Sell" | "Move" | "Home"

local PREF: { [string]: Prefs.Key } = {
	Reroll = "keyReroll",
	BuyXp = "keyBuyXp",
	Sell = "keySell",
	Move = "keyMove",
	Home = "keyHome",
}

Hotkeys.ORDER = { "Reroll", "BuyXp", "Sell", "Move", "Home" }
Hotkeys.LABEL = {
	Reroll = "Reroll the shop",
	BuyXp = "Buy experience",
	Sell = "Sell the unit under the pointer",
	Move = "Move the unit under the pointer (bench / board)",
	Home = "Back to your own board",
}

local bindings: { [string]: InputBinding } = {}

-- Builds the context under `parent` and calls `handlers[action]()` when its key is pressed.
function Hotkeys.Start(parent: Instance, handlers: { [string]: () -> () })
	local context = Instance.new("InputContext")
	context.Name = "W2FHotkeys"
	context.Priority = 2000
	context.Sink = false
	for _, name in Hotkeys.ORDER do
		local action = Instance.new("InputAction")
		action.Name = name
		action.Type = Enum.InputActionType.Bool
		local binding = Instance.new("InputBinding")
		binding.Name = "Keyboard"
		binding.KeyCode = Prefs.Get(PREF[name])
		binding.Parent = action
		bindings[name] = binding
		action.Pressed:Connect(function()
			local handler = handlers[name]
			if handler then
				handler()
			end
		end)
		action.Parent = context
	end
	context.Parent = parent
	Prefs.Changed(function(key: string, value: any)
		for name, pref in PREF do
			if pref == key and bindings[name] then
				bindings[name].KeyCode = value
			end
		end
	end)
end

function Hotkeys.Pref(action: string): Prefs.Key
	return PREF[action]
end

-- The key's label for a key cap ("D", "Space").
function Hotkeys.KeyName(action: string): string
	local code: Enum.KeyCode = Prefs.Get(PREF[action])
	local UserInputService = game:GetService("UserInputService")
	local s = UserInputService:GetStringForKeyCode(code)
	if s == nil or s == "" or s == " " then
		return code.Name
	end
	return string.upper(s)
end

return Hotkeys
