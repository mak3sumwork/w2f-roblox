--!strict
-- The HUD's style kit: one palette, two fonts, and the few building blocks every panel is made of (panels, text, buttons
-- with hover / press feedback, key caps, diamond badges, coins, bars). Sizes are in DESIGN pixels: the HUD is laid out for
-- a 1080-pixel-tall screen and a UIScale fits it to the real one (Hud/Root), so 20 here is 20 on a 1080p screen.
-- Our own look: deep ink panels, gold for money and rank, cool sky for experience. No images: every shape is GUI frames,
-- so nothing needs uploading and art (R6.5) can replace a shape by an image later without moving anything.
local TweenService = game:GetService("TweenService")

local Style = {}

export type Props = { [string]: any }

-- ---- Palette ----
Style.INK = Color3.fromRGB(6, 10, 14)
Style.PANEL = Color3.fromRGB(13, 22, 28)
Style.PANEL_HI = Color3.fromRGB(22, 35, 42)
Style.RAISED = Color3.fromRGB(28, 44, 52)
Style.LINE = Color3.fromRGB(120, 98, 58)
Style.LINE_HI = Color3.fromRGB(196, 160, 92)
Style.TEXT = Color3.fromRGB(238, 241, 248)
Style.DIM = Color3.fromRGB(156, 166, 190)
Style.FAINT = Color3.fromRGB(104, 114, 140)
Style.GOLD = Color3.fromRGB(244, 196, 82)
Style.GOLD_DEEP = Color3.fromRGB(176, 128, 44)
Style.XP = Color3.fromRGB(92, 196, 250)
Style.GOOD = Color3.fromRGB(96, 214, 150)
Style.BAD = Color3.fromRGB(255, 96, 110)
Style.MANA = Color3.fromRGB(86, 146, 255)
Style.SHIELD = Color3.fromRGB(236, 240, 255)
Style.MAGIC = Color3.fromRGB(150, 170, 255)
Style.PHYSICAL = Color3.fromRGB(255, 170, 110)

-- Cost colours (index = cost; 0 = monsters / specials). The colour-blind set changes hue AND keeps the number on every card.
-- The user's cost colours (2026-12-13): card plates and cost marks. Brighter versions (Style.CostLight) draw frames and text.
local COST_NORMAL: { [number]: Color3 } = {
	[0] = Color3.fromRGB(70, 66, 60),
	[1] = Color3.fromHex("948353"),
	[2] = Color3.fromHex("1e3d18"),
	[3] = Color3.fromHex("1d4d49"),
	[4] = Color3.fromHex("4a151e"),
	[5] = Color3.fromHex("35287a"),
}
local COST_ACCESSIBLE: { [number]: Color3 } = {
	[0] = Color3.fromRGB(70, 66, 60),
	[1] = Color3.fromRGB(120, 120, 120),
	[2] = Color3.fromRGB(20, 110, 100),
	[3] = Color3.fromRGB(30, 70, 170),
	[4] = Color3.fromRGB(150, 40, 110),
	[5] = Color3.fromRGB(190, 110, 10),
}
local accessible = false

function Style.SetAccessibleCosts(on: boolean)
	accessible = on
end

function Style.Cost(cost: number): Color3
	local set = if accessible then COST_ACCESSIBLE else COST_NORMAL
	return set[cost] or set[0]
end

-- The cost colour lifted for frames, borders and numbers on dark panels.
function Style.CostLight(cost: number): Color3
	local c = Style.Cost(cost)
	local _, _, v = c:ToHSV()
	return c:Lerp(Color3.new(1, 1, 1), if v < 0.4 then 0.45 else 0.2)
end

-- Trait tiers: inactive, bronze, silver, gold, radiant (the top breakpoint of a long trait).
Style.TIER = {
	[0] = Color3.fromRGB(52, 60, 84),
	[1] = Color3.fromRGB(184, 118, 66),
	[2] = Color3.fromRGB(176, 190, 208),
	[3] = Color3.fromRGB(236, 186, 74),
	[4] = Color3.fromRGB(120, 226, 240),
}
Style.RADIANT = ColorSequence.new({
	ColorSequenceKeypoint.new(0, Color3.fromRGB(110, 232, 240)),
	ColorSequenceKeypoint.new(0.5, Color3.fromRGB(196, 150, 255)),
	ColorSequenceKeypoint.new(1, Color3.fromRGB(255, 150, 200)),
})

-- Tier style (0..4) of a trait that reached breakpoint `reached` (0 = none) out of `count` breakpoints.
function Style.TierOf(reached: number, count: number): number
	if reached <= 0 then
		return 0
	end
	local ladders: { [number]: { number } } = {
		[1] = { 3 },
		[2] = { 1, 3 },
		[3] = { 1, 2, 3 },
		[4] = { 1, 2, 3, 4 },
	}
	local ladder = ladders[count] or { 1, 2, 2, 3, 4 }
	return ladder[math.min(reached, #ladder)] or 4
end

-- ---- Fonts ----
Style.BODY = Font.fromName("BuilderSans", Enum.FontWeight.Medium)
Style.BODY_BOLD = Font.fromName("BuilderSans", Enum.FontWeight.Bold)
Style.BODY_HEAVY = Font.fromName("BuilderSans", Enum.FontWeight.ExtraBold)
Style.DISPLAY = Font.fromName("Oswald", Enum.FontWeight.SemiBold)
Style.DISPLAY_BOLD = Font.fromName("Oswald", Enum.FontWeight.Bold)

-- ---- Building blocks ----
function Style.new(class: string, props: Props?, children: { any }?): any
	local inst = Instance.new(class)
	if inst:IsA("GuiObject") then
		inst.BorderSizePixel = 0
	end
	if props then
		local parent = props.Parent
		for k, v in props do
			if k ~= "Parent" then
				(inst :: any)[k] = v
			end
		end
		if children then
			for _, c in children do
				c.Parent = inst
			end
		end
		if parent then
			inst.Parent = parent
		end
	elseif children then
		for _, c in children do
			c.Parent = inst
		end
	end
	return inst
end

function Style.corner(radius: number?): any
	return Style.new("UICorner", { CornerRadius = UDim.new(0, radius or 8) })
end

function Style.round(): any
	return Style.new("UICorner", { CornerRadius = UDim.new(1, 0) })
end

function Style.stroke(color: Color3?, thickness: number?, transparency: number?): any
	return Style.new("UIStroke", {
		Color = color or Style.LINE,
		Thickness = thickness or 1,
		Transparency = transparency or 0,
		ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
		LineJoinMode = Enum.LineJoinMode.Round,
	})
end

function Style.textStroke(transparency: number?): any
	return Style.new("UIStroke", {
		Color = Style.INK,
		Thickness = 1.5,
		Transparency = transparency or 0.25,
		ApplyStrokeMode = Enum.ApplyStrokeMode.Contextual,
	})
end

function Style.gradient(top: Color3, bottom: Color3, rotation: number?): any
	return Style.new("UIGradient", { Color = ColorSequence.new(top, bottom), Rotation = rotation or 90 })
end

function Style.padding(left: number, right: number?, top: number?, bottom: number?): any
	return Style.new("UIPadding", {
		PaddingLeft = UDim.new(0, left),
		PaddingRight = UDim.new(0, right or left),
		PaddingTop = UDim.new(0, top or left),
		PaddingBottom = UDim.new(0, bottom or top or left),
	})
end

function Style.list(
	direction: Enum.FillDirection,
	pad: number,
	horizontal: Enum.HorizontalAlignment?,
	vertical: Enum.VerticalAlignment?
): any
	return Style.new("UIListLayout", {
		FillDirection = direction,
		Padding = UDim.new(0, pad),
		SortOrder = Enum.SortOrder.LayoutOrder,
		HorizontalAlignment = horizontal or Enum.HorizontalAlignment.Left,
		VerticalAlignment = vertical or Enum.VerticalAlignment.Top,
	})
end

-- A HUD panel: ink glass with a soft top light, a thin rim and rounded corners.
function Style.Panel(props: Props?, children: { any }?): Frame
	local f = Style.new("Frame", {
		BackgroundColor3 = Style.PANEL,
		BackgroundTransparency = 0.06,
	}, {
		Style.corner(10),
		Style.stroke(Style.LINE, 1, 0.15),
		Style.gradient(Color3.fromRGB(255, 255, 255), Color3.fromRGB(178, 182, 196)),
	})
	if props then
		for k, v in props do
			(f :: any)[k] = v
		end
	end
	if children then
		for _, c in children do
			c.Parent = f
		end
	end
	return f
end

-- A text label (rich text on, no background). `size` in design pixels.
function Style.Text(text: string, size: number, props: Props?, children: { any }?): TextLabel
	local l = Style.new("TextLabel", {
		BackgroundTransparency = 1,
		FontFace = Style.BODY,
		TextColor3 = Style.TEXT,
		TextSize = size,
		RichText = true,
		Text = text,
		TextXAlignment = Enum.TextXAlignment.Left,
		TextYAlignment = Enum.TextYAlignment.Center,
		Size = UDim2.new(1, 0, 0, size + 4),
	})
	if props then
		for k, v in props do
			(l :: any)[k] = v
		end
	end
	if children then
		for _, c in children do
			c.Parent = l
		end
	end
	return l
end

-- A wrapping paragraph that grows to fit (inside a list layout).
function Style.Paragraph(text: string, size: number, props: Props?): TextLabel
	local l = Style.Text(text, size, {
		TextWrapped = true,
		TextYAlignment = Enum.TextYAlignment.Top,
		AutomaticSize = Enum.AutomaticSize.Y,
		Size = UDim2.fromScale(1, 0),
		LineHeight = 1.08,
	})
	if props then
		for k, v in props do
			(l :: any)[k] = v
		end
	end
	return l
end

local QUICK = TweenInfo.new(0.12, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)

function Style.tween(inst: Instance, info: TweenInfo | number, goal: Props): Tween
	local t = TweenService:Create(
		inst,
		if typeof(info) == "number" then TweenInfo.new(info, Enum.EasingStyle.Quad, Enum.EasingDirection.Out) else info,
		goal
	)
	t:Play()
	return t
end

export type Button = {
	button: TextButton,
	scale: UIScale,
	stroke: UIStroke,
	setColor: (base: Color3) -> (),
	setEnabled: (on: boolean) -> (),
	enabled: () -> boolean,
}

-- A button with hover (lighter) and press (shrinks a little) feedback. `Activated` covers mouse and touch.
-- `onClick` runs only while the button is enabled.
function Style.Button(props: Props, onClick: () -> ()): Button
	local base: Color3 = props.BackgroundColor3 or Style.RAISED
	local on = true
	local hovering = false
	local b: TextButton = Style.new("TextButton", {
		AutoButtonColor = false,
		BackgroundColor3 = base,
		FontFace = Style.BODY_BOLD,
		TextColor3 = Style.TEXT,
		TextSize = 20,
		Text = "",
		RichText = true,
	})
	for k, v in props do
		(b :: any)[k] = v
	end
	local scale = Style.new("UIScale", { Parent = b }) :: UIScale
	local stroke = Style.stroke(Style.LINE_HI, 1, 0.3)
	stroke.Parent = b
	if b:FindFirstChildOfClass("UICorner") == nil then
		Style.corner(8).Parent = b
	end
	local function paint()
		local c = if not on
			then base:Lerp(Style.INK, 0.45)
			elseif hovering then base:Lerp(Color3.new(1, 1, 1), 0.12)
			else base
		Style.tween(b, QUICK, { BackgroundColor3 = c })
		b.TextTransparency = if on then 0 else 0.45
	end
	b.MouseEnter:Connect(function()
		hovering = true
		paint()
	end)
	b.MouseLeave:Connect(function()
		hovering = false
		paint()
		Style.tween(scale, QUICK, { Scale = 1 })
	end)
	b.MouseButton1Down:Connect(function()
		if on then
			Style.tween(scale, 0.06, { Scale = 0.95 })
		end
	end)
	b.MouseButton1Up:Connect(function()
		Style.tween(scale, QUICK, { Scale = 1 })
	end)
	b.Activated:Connect(function()
		if on then
			onClick()
		end
	end)
	return {
		button = b,
		scale = scale,
		stroke = stroke,
		setColor = function(c: Color3)
			base = c
			paint()
		end,
		setEnabled = function(v: boolean)
			if v ~= on then
				on = v
				paint()
			end
		end,
		enabled = function(): boolean
			return on
		end,
	}
end

-- A small key cap ("D") shown on buttons with a hotkey. Hidden on touch screens by the caller.
function Style.KeyCap(key: string, props: Props?): TextLabel
	local l = Style.Text(key, 13, {
		Name = "KeyCap",
		FontFace = Style.BODY_HEAVY,
		TextColor3 = Style.DIM,
		TextXAlignment = Enum.TextXAlignment.Center,
		BackgroundColor3 = Style.INK,
		BackgroundTransparency = 0.25,
		AutomaticSize = Enum.AutomaticSize.X,
		Size = UDim2.fromOffset(18, 18),
	})
	Style.corner(4).Parent = l
	Style.stroke(Style.LINE_HI, 1, 0.2).Parent = l
	Style.padding(5, 5, 0, 0).Parent = l
	if props then
		for k, v in props do
			(l :: any)[k] = v
		end
	end
	return l
end

-- A diamond badge (a rounded square turned 45 degrees) with a centred glyph: trait marks, round markers.
-- Returns the holder (unrotated, `size` x `size`), the diamond (to recolour) and the glyph label.
function Style.Diamond(size: number, color: Color3, glyph: string?): (Frame, Frame, TextLabel)
	local holder = Style.new("Frame", {
		BackgroundTransparency = 1,
		Size = UDim2.fromOffset(size, size),
	})
	local side = size / math.sqrt(2)
	local diamond = Style.new("Frame", {
		Name = "Diamond",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromOffset(side, side),
		Rotation = 45,
		BackgroundColor3 = color,
		Parent = holder,
	}, {
		Style.corner(math.max(2, math.floor(side * 0.18))),
		Style.stroke(Style.INK, 1.5, 0.1),
	})
	local label = Style.Text(glyph or "", math.floor(size * 0.46), {
		Name = "Glyph",
		FontFace = Style.DISPLAY_BOLD,
		TextXAlignment = Enum.TextXAlignment.Center,
		Size = UDim2.fromScale(1, 1),
		TextColor3 = Style.INK,
		Parent = holder,
	})
	return holder, diamond, label
end

-- A gold coin: a disc with a rim and a lighter inner face.
function Style.Coin(size: number): Frame
	local coin = Style.new("Frame", {
		Name = "Coin",
		BackgroundColor3 = Style.GOLD_DEEP,
		Size = UDim2.fromOffset(size, size),
	}, { Style.round() })
	Style.new("Frame", {
		Name = "Face",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromScale(0.74, 0.74),
		BackgroundColor3 = Style.GOLD,
		Parent = coin,
	}, {
		Style.round(),
		Style.gradient(Color3.fromRGB(255, 236, 170), Style.GOLD, 120),
	})
	return coin
end

export type Bar = { frame: Frame, fill: Frame, set: (fraction: number, animate: boolean?) -> () }

-- A horizontal bar with a fill that eases to its value.
function Style.Bar(height: number, fillColor: Color3, props: Props?): Bar
	local frame = Style.new("Frame", {
		BackgroundColor3 = Style.INK,
		BackgroundTransparency = 0.1,
		Size = UDim2.new(1, 0, 0, height),
		ClipsDescendants = true,
	}, { Style.round() })
	local fill = Style.new("Frame", {
		Name = "Fill",
		BackgroundColor3 = fillColor,
		Size = UDim2.fromScale(0, 1),
		Parent = frame,
	}, {
		Style.round(),
		Style.gradient(Color3.fromRGB(255, 255, 255), Color3.fromRGB(190, 190, 190)),
	})
	if props then
		for k, v in props do
			(frame :: any)[k] = v
		end
	end
	return {
		frame = frame,
		fill = fill,
		set = function(fraction: number, animate: boolean?)
			local goal = UDim2.fromScale(math.clamp(fraction, 0, 1), 1)
			if animate then
				Style.tween(fill, 0.35, { Size = goal })
			else
				fill.Size = goal
			end
		end,
	}
end

-- Rich-text colour tag.
function Style.Hex(c: Color3): string
	return string.format(
		"#%02X%02X%02X",
		math.floor(c.R * 255 + 0.5),
		math.floor(c.G * 255 + 0.5),
		math.floor(c.B * 255 + 0.5)
	)
end

function Style.Paint(text: string, c: Color3): string
	return `<font color="{Style.Hex(c)}">{text}</font>`
end

-- Initials for placeholder icons: "Sayona's Casket" -> "SC", "Bone" -> "BO".
function Style.Initials(name: string): string
	local letters: { string } = {}
	for word in string.gmatch(name, "[%a]+") do
		table.insert(letters, string.upper(string.sub(word, 1, 1)))
		if #letters == 2 then
			break
		end
	end
	if #letters == 1 then
		return string.upper(string.sub(name, 1, 2))
	end
	return table.concat(letters)
end

return Style
