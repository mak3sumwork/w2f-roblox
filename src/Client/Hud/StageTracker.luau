--!strict
-- The top strip (reference layout: 591 x 46, top centre): the stage-round, one round marker per round of the stage
-- (player fights as round badges, creep rounds in green with an "M"; past ones dim, the current one lit and larger), and
-- how many players are still in. A thin timer line drains under it in the phase's colour.
local Style = require(script.Parent:WaitForChild("Style"))

local StageTracker = {}

StageTracker.HEIGHT = 46
local WIDTH = 591

local PHASE_COLOR: { [string]: Color3 } = {
	Planning = Style.XP,
	Combat = Style.BAD,
	Resolution = Style.GOLD,
}
local CREEP = Color3.fromRGB(110, 200, 120)

export type StageTracker = { frame: Frame, Render: () -> (), Tick: (secondsLeft: number, fraction: number) -> () }

local function isCreep(rules: any, stage: number, inStage: number): boolean
	if stage <= 1 then
		return inStage <= (rules.firstStagePveRounds or 0)
	end
	local x = rules.pveRoundInLaterStages or 0
	return x > 0 and inStage == x
end

function StageTracker.new(root: Frame, ctx: any): StageTracker
	local frame = Style.new("Frame", {
		Name = "Stage",
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.fromScale(0.5, 0),
		Size = UDim2.fromOffset(WIDTH, StageTracker.HEIGHT),
		BackgroundColor3 = Style.PANEL,
		BackgroundTransparency = 0.05,
		Parent = root,
	}, {
		Style.new("UICorner", { CornerRadius = UDim.new(0, 6) }),
		Style.stroke(Style.LINE, 1.5, 0),
	})
	local stageText = Style.Text("1-1", 24, {
		Name = "StageRound",
		FontFace = Style.DISPLAY_BOLD,
		TextColor3 = Style.GOLD,
		Position = UDim2.fromOffset(16, 0),
		Size = UDim2.fromOffset(64, StageTracker.HEIGHT),
		Parent = frame,
	})
	local markers = Style.new("Frame", {
		Name = "Rounds",
		BackgroundTransparency = 1,
		Position = UDim2.fromOffset(84, 0),
		Size = UDim2.new(1, -84 - 76, 1, 0),
		Parent = frame,
	}, {
		Style.list(Enum.FillDirection.Horizontal, 10, Enum.HorizontalAlignment.Center, Enum.VerticalAlignment.Center),
	})
	local alive = Style.Text("8", 24, {
		Name = "Alive",
		FontFace = Style.DISPLAY_BOLD,
		TextXAlignment = Enum.TextXAlignment.Right,
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, -16, 0, 0),
		Size = UDim2.fromOffset(56, StageTracker.HEIGHT),
		Parent = frame,
	})
	local timer = Style.new("Frame", {
		Name = "Timer",
		AnchorPoint = Vector2.new(0, 1),
		Position = UDim2.new(0, 6, 1, 0),
		Size = UDim2.new(1, -12, 0, 3),
		BackgroundColor3 = Style.XP,
		Parent = frame,
	})
	local lastKey = ""

	local function render()
		local match = ctx.match()
		local rules = ctx.rules()
		if match == nil or rules == nil then
			return
		end
		local stage, inStage = match.stage, match.inStage
		stageText.Text = if stage > 0 then `{stage}-{inStage}` else "—"
		timer.BackgroundColor3 = PHASE_COLOR[match.phase] or Style.DIM
		local living = 0
		for _, p in match.players do
			if p.alive then
				living += 1
			end
		end
		alive.Text = tostring(living)
		local rounds = if stage <= 1 then rules.firstStageRounds or 3 else rules.roundsPerStage or 7
		local key = `{stage}:{inStage}:{rounds}`
		if key == lastKey then
			return
		end
		lastKey = key
		for _, c in markers:GetChildren() do
			if not c:IsA("UIListLayout") then
				c:Destroy()
			end
		end
		for r = 1, rounds do
			local creep = isCreep(rules, stage, r)
			local current = r == inStage
			local past = r < inStage
			local size = if current then 34 else 26
			local ring = if creep then CREEP else Style.LINE_HI
			local badge = Style.new("Frame", {
				LayoutOrder = r,
				Size = UDim2.fromOffset(size, size),
				BackgroundColor3 = if current then ring:Lerp(Style.INK, 0.35) else Style.INK,
				BackgroundTransparency = if past then 0.5 else 0,
				Parent = markers,
			}, { Style.round() })
			local stroke = Style.stroke(ring, if current then 2.5 else 1.5, if past then 0.6 else 0)
			stroke.Parent = badge
			Style.Text(if creep then "M" else "⚔", if current then 17 else 13, {
				FontFace = Style.BODY_HEAVY,
				TextColor3 = if past then Style.FAINT else ring:Lerp(Color3.new(1, 1, 1), 0.3),
				TextXAlignment = Enum.TextXAlignment.Center,
				Size = UDim2.fromScale(1, 1),
				Parent = badge,
			})
		end
	end

	return {
		frame = frame,
		Render = render,
		Tick = function(_secondsLeft: number, fraction: number)
			timer.Size = UDim2.new(math.clamp(fraction, 0, 1), -12, 0, 3)
		end,
	}
end

return StageTracker
