--!strict
-- The Settings panel (gear, top right): interface (UI scale, tips, colour-blind cost colours), the world (health bars,
-- damage numbers, a closer camera) and hotkeys (click a key, press the new one). Everything lives in Prefs; this panel only
-- edits it. Settings last for the session (no per-device storage on Roblox: keeping them needs a DataStore, R10).
local UserInputService = game:GetService("UserInputService")

local Hotkeys = require(script.Parent:WaitForChild("Hotkeys"))
local Prefs = require(script.Parent.Parent:WaitForChild("Prefs"))
local Style = require(script.Parent:WaitForChild("Style"))

local Settings = {}

export type Settings = {
	frame: Frame,
	Toggle: () -> (),
	Close: () -> (),
	IsOpen: () -> boolean,
	Capturing: () -> boolean,
}

local DEFAULT_KEYS: { [string]: Enum.KeyCode } = {
	keyReroll = Enum.KeyCode.D,
	keyBuyXp = Enum.KeyCode.F,
	keySell = Enum.KeyCode.E,
	keyMove = Enum.KeyCode.W,
	keyHome = Enum.KeyCode.Space,
}
-- Keys Roblox keeps for itself, or that would make the HUD unusable.
local RESERVED: { [Enum.KeyCode]: boolean } = {
	[Enum.KeyCode.Escape] = true,
	[Enum.KeyCode.F9] = true,
	[Enum.KeyCode.F11] = true,
	[Enum.KeyCode.F12] = true,
	[Enum.KeyCode.Slash] = true,
	[Enum.KeyCode.Tab] = true,
	[Enum.KeyCode.Backquote] = true,
	[Enum.KeyCode.Print] = true,
}

function Settings.new(root: Frame): Settings
	local frame = Style.Panel({
		Name = "Settings",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.47),
		Size = UDim2.fromOffset(720, 620),
		Visible = false,
		ZIndex = 40,
		Parent = root,
	})
	Style.Text("SETTINGS", 26, {
		FontFace = Style.DISPLAY_BOLD,
		Position = UDim2.fromOffset(22, 14),
		Size = UDim2.fromOffset(300, 32),
		Parent = frame,
	})
	Style.Button({
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, -16, 0, 16),
		Size = UDim2.fromOffset(32, 30),
		TextSize = 20,
		Text = "×",
		Parent = frame,
	}, function()
		frame.Visible = false
	end)
	local list = Style.new("ScrollingFrame", {
		BackgroundTransparency = 1,
		Position = UDim2.fromOffset(22, 60),
		Size = UDim2.new(1, -44, 1, -100),
		CanvasSize = UDim2.new(),
		AutomaticCanvasSize = Enum.AutomaticSize.Y,
		ScrollBarThickness = 3,
		ScrollBarImageColor3 = Style.LINE_HI,
		Parent = frame,
	}, { Style.list(Enum.FillDirection.Vertical, 8) })
	Style.Text("Settings last until you leave the game.", 13, {
		AnchorPoint = Vector2.new(0, 1),
		Position = UDim2.new(0, 22, 1, -12),
		Size = UDim2.new(1, -44, 0, 18),
		TextColor3 = Style.FAINT,
		Parent = frame,
	})

	local n = 0
	local function seq(): number
		n += 1
		return n
	end
	local function section(name: string)
		Style.Text(name, 14, {
			LayoutOrder = seq(),
			FontFace = Style.BODY_HEAVY,
			TextColor3 = Style.GOLD,
			Size = UDim2.new(1, 0, 0, 28),
			Parent = list,
		})
	end
	local function line(label: string): Frame
		local row = Style.new("Frame", {
			LayoutOrder = seq(),
			BackgroundColor3 = Style.PANEL_HI,
			BackgroundTransparency = 0.3,
			Size = UDim2.new(1, -8, 0, 44),
			Parent = list,
		}, { Style.corner(8) })
		Style.Text(label, 17, {
			Position = UDim2.fromOffset(14, 0),
			Size = UDim2.new(1, -200, 1, 0),
			Parent = row,
		})
		return row
	end

	-- A pill switch bound to a boolean pref.
	local function toggle(label: string, key: Prefs.Key)
		local row = line(label)
		local track: TextButton = Style.new("TextButton", {
			AutoButtonColor = false,
			Text = "",
			AnchorPoint = Vector2.new(1, 0.5),
			Position = UDim2.new(1, -14, 0.5, 0),
			Size = UDim2.fromOffset(52, 28),
			BackgroundColor3 = Style.INK,
			Parent = row,
		}, { Style.round(), Style.stroke(Style.LINE_HI, 1, 0.2) })
		local knob = Style.new("Frame", {
			AnchorPoint = Vector2.new(0, 0.5),
			Size = UDim2.fromOffset(22, 22),
			BackgroundColor3 = Style.DIM,
			Parent = track,
		}, { Style.round() })
		local function paint(animate: boolean)
			local on = Prefs.Get(key) == true
			local goal = { Position = UDim2.new(0, if on then 27 else 3, 0.5, 0) }
			if animate then
				Style.tween(knob, 0.15, goal)
			else
				knob.Position = goal.Position
			end
			Style.tween(track, 0.15, { BackgroundColor3 = if on then Color3.fromRGB(40, 110, 76) else Style.INK })
			Style.tween(knob, 0.15, { BackgroundColor3 = if on then Style.TEXT else Style.DIM })
		end
		paint(false)
		track.Activated:Connect(function()
			Prefs.Set(key, not Prefs.Get(key))
			paint(true)
		end)
	end

	section("INTERFACE")
	do
		local row = line("Interface size")
		local value = Style.Text("", 18, {
			FontFace = Style.BODY_HEAVY,
			TextXAlignment = Enum.TextXAlignment.Center,
			AnchorPoint = Vector2.new(1, 0.5),
			Position = UDim2.new(1, -56, 0.5, 0),
			Size = UDim2.fromOffset(70, 28),
			Parent = row,
		})
		local function paint()
			value.Text = `{math.floor(Prefs.Get("uiScale") * 100 + 0.5)}%`
		end
		local function step(delta: number)
			local v = math.clamp(math.floor((Prefs.Get("uiScale") + delta) * 20 + 0.5) / 20, 0.8, 1.3)
			Prefs.Set("uiScale", v)
			paint()
		end
		Style.Button({
			AnchorPoint = Vector2.new(1, 0.5),
			Position = UDim2.new(1, -130, 0.5, 0),
			Size = UDim2.fromOffset(36, 30),
			TextSize = 20,
			Text = "−",
			Parent = row,
		}, function()
			step(-0.05)
		end)
		Style.Button({
			AnchorPoint = Vector2.new(1, 0.5),
			Position = UDim2.new(1, -14, 0.5, 0),
			Size = UDim2.fromOffset(36, 30),
			TextSize = 20,
			Text = "+",
			Parent = row,
		}, function()
			step(0.05)
		end)
		paint()
	end
	toggle("Show tips", "tips")
	toggle("Colour-blind friendly cost colours", "accessibleCosts")

	section("WORLD")
	toggle("Health bars over units", "healthBars")
	toggle("Damage numbers", "damageNumbers")
	toggle("Closer camera", "cameraClose")

	section("HOTKEYS")
	local capturing: { action: string, label: TextButton }? = nil
	local keyButtons: { [string]: TextButton } = {}
	local function paintKeys()
		for action, b in keyButtons do
			b.Text = Hotkeys.KeyName(action)
		end
	end
	for _, action in Hotkeys.ORDER do
		local row = line(Hotkeys.LABEL[action])
		local b = Style.Button({
			AnchorPoint = Vector2.new(1, 0.5),
			Position = UDim2.new(1, -14, 0.5, 0),
			Size = UDim2.fromOffset(120, 30),
			TextSize = 16,
			Text = Hotkeys.KeyName(action),
			Parent = row,
		}, function()
			paintKeys()
			local key = keyButtons[action]
			key.Text = "Press a key…"
			capturing = { action = action, label = key }
		end)
		keyButtons[action] = b.button
	end
	Style.Button({
		LayoutOrder = seq(),
		Size = UDim2.fromOffset(200, 34),
		TextSize = 15,
		Text = "Reset hotkeys",
		Parent = list,
	}, function()
		for key, code in DEFAULT_KEYS do
			Prefs.Set(key :: any, code)
		end
		capturing = nil
		paintKeys()
	end)

	UserInputService.InputBegan:Connect(function(input: InputObject)
		local c = capturing
		if c == nil or input.UserInputType ~= Enum.UserInputType.Keyboard then
			return
		end
		capturing = nil
		local code = input.KeyCode
		if not RESERVED[code] then
			-- A key already used by another action swaps with it.
			local pref = Hotkeys.Pref(c.action)
			local old: Enum.KeyCode = Prefs.Get(pref)
			for _, other in Hotkeys.ORDER do
				local otherPref = Hotkeys.Pref(other)
				if other ~= c.action and Prefs.Get(otherPref) == code then
					Prefs.Set(otherPref, old)
				end
			end
			Prefs.Set(pref, code)
		end
		paintKeys()
	end)

	return {
		frame = frame,
		Toggle = function()
			frame.Visible = not frame.Visible
			capturing = nil
			paintKeys()
		end,
		Close = function()
			frame.Visible = false
			capturing = nil
		end,
		IsOpen = function(): boolean
			return frame.Visible
		end,
		Capturing = function(): boolean
			return capturing ~= nil
		end,
	}
end

return Settings
