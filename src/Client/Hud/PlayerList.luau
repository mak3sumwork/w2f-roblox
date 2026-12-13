--!strict
-- The player list on the right (reference layout): you on top with your level beside a big round portrait, then every other
-- player as a row: name, Health under it, a round portrait at the edge. Sorted by Health (rows glide to their new place);
-- the current opponent is ringed red during a fight, the eliminated are greyed with their placement. Click a player to
-- scout their board (boards are public); click yourself or press Space to come back.
local Style = require(script.Parent:WaitForChild("Style"))

local PlayerList = {}

local WIDTH = 230
local ROW = 74
local SELF = 96

export type PlayerList = { frame: Frame, Render: () -> () }

type Row = {
	button: TextButton,
	avatar: Frame,
	avatarStroke: UIStroke,
	initial: TextLabel,
	name: TextLabel,
	hp: TextLabel,
	level: TextLabel?,
	placed: boolean,
}

function PlayerList.new(root: Frame, ctx: any): PlayerList
	local frame = Style.new("Frame", {
		Name = "Players",
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, -16, 0, 84),
		Size = UDim2.fromOffset(WIDTH, SELF + 7 * ROW),
		BackgroundTransparency = 1,
		Parent = root,
	})
	local rows: { [number]: Row } = {}

	local function makeRow(seat: number, isYou: boolean): Row
		local h = if isYou then SELF else ROW
		local d = if isYou then 80 else 58
		local button: TextButton = Style.new("TextButton", {
			Name = `Player{seat}`,
			AutoButtonColor = false,
			Text = "",
			BackgroundTransparency = 1,
			Size = UDim2.fromOffset(WIDTH, h),
			Parent = frame,
		})
		local avatar = Style.new("Frame", {
			Name = "Avatar",
			AnchorPoint = Vector2.new(1, 0.5),
			Position = UDim2.fromScale(1, 0.5),
			Size = UDim2.fromOffset(d, d),
			BackgroundColor3 = Style.RAISED,
			Parent = button,
		}, { Style.round(), Style.gradient(Color3.new(1, 1, 1), Color3.fromRGB(150, 150, 160)) })
		local avatarStroke = Style.stroke(Style.LINE_HI, if isYou then 3 else 2, 0)
		avatarStroke.Parent = avatar
		local initial = Style.Text("", if isYou then 34 else 24, {
			FontFace = Style.DISPLAY_BOLD,
			TextXAlignment = Enum.TextXAlignment.Center,
			Size = UDim2.fromScale(1, 1),
			Parent = avatar,
		})
		local name = Style.Text("", 16, {
			Name = "PlayerName",
			FontFace = Style.BODY_HEAVY,
			TextXAlignment = Enum.TextXAlignment.Right,
			AnchorPoint = Vector2.new(1, 0),
			Position = UDim2.new(1, -(d + 10), 0, if isYou then 18 else 12),
			Size = UDim2.new(1, -(d + 10), 0, 20),
			TextTruncate = Enum.TextTruncate.AtEnd,
			Parent = button,
		})
		Style.textStroke(0.25).Parent = name
		local hp = Style.Text("", if isYou then 30 else 20, {
			Name = "Health",
			FontFace = Style.DISPLAY_BOLD,
			TextXAlignment = Enum.TextXAlignment.Right,
			AnchorPoint = Vector2.new(1, 0),
			Position = UDim2.new(1, -(d + 10), 0, if isYou then 40 else 32),
			Size = UDim2.new(1, -(d + 10), 0, if isYou then 34 else 24),
			Parent = button,
		})
		Style.textStroke(0.25).Parent = hp
		local level: TextLabel? = nil
		if isYou then
			level = Style.Text("", 13, {
				Name = "Level",
				FontFace = Style.BODY_HEAVY,
				TextXAlignment = Enum.TextXAlignment.Center,
				AnchorPoint = Vector2.new(0.5, 0.5),
				Position = UDim2.new(0.5, 0, 1, -4),
				Size = UDim2.fromOffset(36, 18),
				BackgroundColor3 = Style.INK,
				Parent = avatar,
			}, { Style.corner(9), Style.stroke(Style.GOLD, 1.5, 0) })
		end
		button.MouseEnter:Connect(function()
			Style.tween(avatarStroke, 0.12, { Color = Style.TEXT })
		end)
		button.MouseLeave:Connect(function()
			ctx.repaintPlayers()
		end)
		button.Activated:Connect(function()
			ctx.scout(seat)
		end)
		return {
			button = button,
			avatar = avatar,
			avatarStroke = avatarStroke,
			initial = initial,
			name = name,
			hp = hp,
			level = level,
			placed = false,
		}
	end

	local function render()
		local match = ctx.match()
		if match == nil then
			return
		end
		local you: number = ctx.seat()
		local opponent: number = ctx.opponent()
		local scouting: number = ctx.scouting()
		local players: { any } = table.clone(match.players)
		table.sort(players, function(a: any, b: any): boolean
			if (a.seat == you) ~= (b.seat == you) then
				return a.seat == you
			end
			if a.alive ~= b.alive then
				return a.alive
			end
			if not a.alive then
				return a.placement < b.placement
			end
			if a.health ~= b.health then
				return a.health > b.health
			end
			return a.seat < b.seat
		end)
		local y = 0
		for _, p in players do
			local isYou = p.seat == you
			local r = rows[p.seat] or makeRow(p.seat, isYou)
			rows[p.seat] = r
			local goal = UDim2.fromOffset(0, y)
			y += if isYou then SELF else ROW
			if r.placed then
				if r.button.Position ~= goal then
					Style.tween(r.button, TweenInfo.new(0.35, Enum.EasingStyle.Quint, Enum.EasingDirection.Out), {
						Position = goal,
					})
				end
			else
				r.button.Position = goal
				r.placed = true
			end
			r.name.Text = p.name
			r.initial.Text = string.upper(string.sub(p.name, 1, 1))
			local level = r.level
			if level then
				level.Text = tostring(p.level)
			end
			if p.alive then
				r.hp.Text = tostring(p.health)
				r.hp.TextColor3 = if p.health <= 20 then Style.BAD elseif isYou then Style.GOLD else Style.TEXT
				r.name.TextColor3 = Style.TEXT
				r.avatar.BackgroundTransparency = 0
			else
				r.hp.Text = `#{p.placement}`
				r.hp.TextColor3 = Style.FAINT
				r.name.TextColor3 = Style.FAINT
				r.avatar.BackgroundTransparency = 0.6
			end
			local scouted = scouting ~= 0 and p.seat == scouting
			r.avatarStroke.Color = if scouted
				then Style.XP
				elseif p.seat == opponent and p.alive then Style.BAD
				elseif isYou then Style.GOLD
				else Style.LINE_HI
			r.avatar.BackgroundColor3 = if isYou then Color3.fromRGB(70, 56, 26) else Style.RAISED
		end
		frame.Size = UDim2.fromOffset(WIDTH, y)
	end

	return { frame = frame, Render = render }
end

return PlayerList
