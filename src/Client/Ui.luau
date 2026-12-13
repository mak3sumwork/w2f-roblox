--!strict
-- Small helpers for the debug UI: plain Instances built in code, positions in Scale so it fits any screen.
local Ui = {}

Ui.BACKGROUND = Color3.fromRGB(18, 20, 26)
Ui.PANEL = Color3.fromRGB(32, 36, 46)
Ui.CELL = Color3.fromRGB(48, 54, 68)
Ui.CELL_ENEMY = Color3.fromRGB(58, 44, 50)
Ui.TEXT = Color3.fromRGB(235, 238, 245)
Ui.DIM = Color3.fromRGB(130, 136, 150)
Ui.SELECT = Color3.fromRGB(255, 220, 90)
Ui.GOOD = Color3.fromRGB(110, 220, 120)
Ui.BAD = Color3.fromRGB(240, 90, 90)
Ui.MAGIC = Color3.fromRGB(110, 160, 255)
-- Smallest text the HUD draws (points). Scaled labels shrink to fit, but never below this: on a phone (~380 points tall) the side
-- panels are ~135 points wide and anything smaller cannot be read.
Ui.MIN_TEXT = 11
Ui.ITEM = Color3.fromRGB(200, 140, 255)

-- Unit colour by cost (monsters are cost 0).
Ui.COST = {
	[0] = Color3.fromRGB(120, 100, 80),
	[1] = Color3.fromRGB(140, 145, 155),
	[2] = Color3.fromRGB(60, 160, 90),
	[3] = Color3.fromRGB(60, 120, 210),
	[4] = Color3.fromRGB(160, 80, 200),
	[5] = Color3.fromRGB(220, 170, 50),
}

export type Props = { [string]: any }

local function apply(inst: Instance, props: Props?)
	if props then
		for k, v in props do
			(inst :: any)[k] = v
		end
	end
end

function Ui.Frame(parent: Instance, props: Props?): Frame
	local f = Instance.new("Frame")
	f.BorderSizePixel = 0
	f.BackgroundColor3 = Ui.PANEL
	apply(f, props)
	f.Parent = parent
	return f
end

function Ui.Label(parent: Instance, text: string, props: Props?): TextLabel
	local l = Instance.new("TextLabel")
	l.BackgroundTransparency = 1
	l.Font = Enum.Font.GothamMedium
	l.TextColor3 = Ui.TEXT
	l.TextScaled = true
	l.Text = text
	l.Size = UDim2.fromScale(1, 1)
	apply(l, props)
	local limit = Instance.new("UITextSizeConstraint")
	limit.MaxTextSize = 22
	limit.MinTextSize = Ui.MIN_TEXT
	limit.Parent = l
	l.Parent = parent
	return l
end

-- `Activated` fires for mouse clicks and touch taps alike.
function Ui.Button(parent: Instance, text: string, onClick: () -> (), props: Props?): TextButton
	local b = Instance.new("TextButton")
	b.BorderSizePixel = 0
	b.AutoButtonColor = true
	b.BackgroundColor3 = Ui.CELL
	b.Font = Enum.Font.GothamMedium
	b.TextColor3 = Ui.TEXT
	b.TextScaled = true
	b.TextWrapped = true
	b.Text = text
	apply(b, props)
	local limit = Instance.new("UITextSizeConstraint")
	limit.MaxTextSize = 20
	limit.MinTextSize = Ui.MIN_TEXT
	limit.Parent = b
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0.15, 0)
	corner.Parent = b
	b.Activated:Connect(onClick)
	b.Parent = parent
	return b
end

-- A highlight ring (shown while selected).
function Ui.Stroke(parent: Instance, color: Color3, thickness: number): UIStroke
	local s = Instance.new("UIStroke")
	s.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	s.Color = color
	s.Thickness = thickness
	s.Enabled = false
	s.Parent = parent
	return s
end

function Ui.List(parent: Instance, padding: number, horizontal: boolean?): UIListLayout
	local l = Instance.new("UIListLayout")
	l.Padding = UDim.new(padding, 0)
	l.SortOrder = Enum.SortOrder.LayoutOrder
	l.FillDirection = if horizontal then Enum.FillDirection.Horizontal else Enum.FillDirection.Vertical
	l.Parent = parent
	return l
end

function Ui.Clear(parent: Instance)
	for _, child in parent:GetChildren() do
		if not child:IsA("UIListLayout") then
			child:Destroy()
		end
	end
end

function Ui.Stars(star: number): string
	return string.rep("*", star)
end

return Ui
