--!strict
-- The shop bar, laid out on the reference screenshot (design pixels, 1080 tall): a 1324 x 262 panel on the bottom edge.
-- Header row: level and XP, the shop odds per cost, gold on a coin (centre), streak, the shop lock and the timer box
-- (tap = Ready). Below: Buy XP and Refresh stacked on the left, then the five cards (art, traits, stars when buying makes
-- a 2-star / 3-star, name and cost; cost colours are the user's). Dragging a unit over the bar turns it into a sell
-- zone. Every press only SENDS a command.
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")

local Atoms = require(script.Parent:WaitForChild("Atoms"))
local Data = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Data"))
local Hotkeys = require(script.Parent:WaitForChild("Hotkeys"))
local Style = require(script.Parent:WaitForChild("Style"))
local Tooltip = require(script.Parent:WaitForChild("Tooltip"))

local ShopBar = {}

ShopBar.WIDTH = 1324
ShopBar.HEIGHT = 262
local HEADER = 46
local CARD = Vector2.new(211, 200)
local CARD_GAP = 6
local CARDS_X = 214
local BODY_Y = HEADER + 8
local HOLD_SECONDS = 0.35

type Card = {
	button: TextButton,
	scale: UIScale,
	stroke: UIStroke,
	art: Frame,
	traits: Frame,
	name: TextLabel,
	price: Frame,
	shade: Frame,
	stars: TextLabel,
	plan: TextLabel,
	empty: Frame,
	champion: number,
	pulse: Tween?,
}

export type ShopBar = {
	frame: Frame,
	Render: () -> (),
	SetSelling: (dragging: boolean, over: boolean, value: number?) -> (),
	Contains: (point: Vector2) -> boolean,
	Tick: (secondsLeft: number) -> (),
}

local function cap(action: string, parent: Instance)
	local c = Style.KeyCap(Hotkeys.KeyName(action), {
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, -6, 0, 6),
		ZIndex = 4,
		Parent = parent,
	})
	c:SetAttribute("Action", action)
end

-- `ctx`: the App's state and actions (you, me, rules, phase, send, tooltip, tips, planned, starUp, traitLit, onPrefs).
function ShopBar.new(root: Frame, ctx: any): ShopBar
	local frame = Style.new("Frame", {
		Name = "ShopBar",
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.fromScale(0.5, 1),
		Size = UDim2.fromOffset(ShopBar.WIDTH, ShopBar.HEIGHT),
		BackgroundColor3 = Style.PANEL,
		BackgroundTransparency = 0.04,
		Parent = root,
	}, {
		Style.new("UICorner", { CornerRadius = UDim.new(0, 6) }),
		Style.stroke(Style.LINE, 2, 0),
		Style.gradient(Color3.fromRGB(255, 255, 255), Color3.fromRGB(150, 160, 165)),
	})
	-- a bronze line under the header
	Style.new("Frame", {
		Position = UDim2.fromOffset(8, HEADER),
		Size = UDim2.new(1, -16, 0, 1),
		BackgroundColor3 = Style.LINE,
		Parent = frame,
	})

	-- ---- Header ----
	local levelText = Style.Text("Lv. 1", 26, {
		Name = "Level",
		FontFace = Style.DISPLAY_BOLD,
		TextColor3 = Style.GOLD,
		Position = UDim2.fromOffset(22, 0),
		Size = UDim2.fromOffset(90, HEADER),
		Parent = frame,
	})
	local xpText = Style.Text("0/2", 17, {
		Name = "Xp",
		FontFace = Style.BODY_BOLD,
		TextColor3 = Style.DIM,
		Position = UDim2.fromOffset(112, 0),
		Size = UDim2.fromOffset(70, HEADER),
		Parent = frame,
	})
	local odds = Style.new("Frame", {
		Name = "Odds",
		BackgroundTransparency = 1,
		Position = UDim2.fromOffset(190, 0),
		Size = UDim2.fromOffset(380, HEADER),
		Parent = frame,
	}, { Style.list(Enum.FillDirection.Horizontal, 18, nil, Enum.VerticalAlignment.Center) })
	local oddsLabels: { TextLabel } = {}
	for cost = 1, 5 do
		local cell = Style.new("Frame", {
			LayoutOrder = cost,
			BackgroundTransparency = 1,
			AutomaticSize = Enum.AutomaticSize.X,
			Size = UDim2.fromOffset(0, 20),
			Parent = odds,
		}, { Style.list(Enum.FillDirection.Horizontal, 5, nil, Enum.VerticalAlignment.Center) })
		Style.new("Frame", {
			LayoutOrder = 1,
			Size = UDim2.fromOffset(9, 9),
			BackgroundColor3 = Style.CostLight(cost),
			Parent = cell,
		}, { Style.round() })
		oddsLabels[cost] = Style.Text("0%", 16, {
			LayoutOrder = 2,
			FontFace = Style.BODY_BOLD,
			TextColor3 = Style.DIM,
			AutomaticSize = Enum.AutomaticSize.X,
			Size = UDim2.fromOffset(0, 20),
			Parent = cell,
		})
	end
	odds.MouseEnter:Connect(function()
		ctx.tooltip:Show("odds", ctx.tips.odds, Tooltip.Of(odds))
	end)
	odds.MouseLeave:Connect(function()
		ctx.tooltip:Hide("odds")
	end)

	local goldPill = Style.new("Frame", {
		Name = "Gold",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromOffset(694, HEADER / 2),
		Size = UDim2.fromOffset(118, 34),
		BackgroundColor3 = Style.INK,
		BackgroundTransparency = 0.1,
		Parent = frame,
	}, { Style.round(), Style.stroke(Style.LINE, 1, 0) })
	local coin = Style.Coin(24)
	coin.AnchorPoint = Vector2.new(0, 0.5)
	coin.Position = UDim2.new(0, 10, 0.5, 0)
	coin.Parent = goldPill
	local goldText = Style.Text("0", 26, {
		Name = "Amount",
		FontFace = Style.DISPLAY_BOLD,
		TextColor3 = Style.TEXT,
		TextXAlignment = Enum.TextXAlignment.Center,
		Position = UDim2.fromOffset(38, 0),
		Size = UDim2.new(1, -46, 1, 0),
		Parent = goldPill,
	})
	local streak = Style.new("Frame", {
		Name = "Streak",
		AnchorPoint = Vector2.new(0, 0.5),
		Position = UDim2.fromOffset(768, HEADER / 2),
		Size = UDim2.fromOffset(70, 30),
		BackgroundTransparency = 1,
		Parent = frame,
	})
	local flame = Style.new("Frame", {
		Name = "Flame",
		AnchorPoint = Vector2.new(0, 0.5),
		Position = UDim2.fromScale(0, 0.5),
		Size = UDim2.fromOffset(20, 20),
		Rotation = 45,
		BackgroundColor3 = Color3.fromRGB(240, 100, 50),
		Parent = streak,
	}, { Style.new("UICorner", { CornerRadius = UDim.new(0.5, 0) }) })
	local streakText = Style.Text("0", 22, {
		FontFace = Style.DISPLAY_BOLD,
		Position = UDim2.fromOffset(30, 0),
		Size = UDim2.new(1, -30, 1, 0),
		Parent = streak,
	})
	local goldPopups = Style.new("Frame", {
		Name = "Popups",
		BackgroundTransparency = 1,
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.fromOffset(694, -2),
		Size = UDim2.fromOffset(120, 30),
		Parent = frame,
	})

	-- Lock (padlock from frames) and the timer box (tap = Ready).
	local lockOn = false
	local lockButton: TextButton = Style.new("TextButton", {
		Name = "Lock",
		AutoButtonColor = false,
		Text = "",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromOffset(1183, HEADER / 2),
		Size = UDim2.fromOffset(38, 38),
		BackgroundColor3 = Style.INK,
		BackgroundTransparency = 0.2,
		Parent = frame,
	}, { Style.round(), Style.stroke(Style.LINE, 1, 0) })
	local shackle = Style.new("Frame", {
		BackgroundTransparency = 1,
		Position = UDim2.fromOffset(13, 7),
		Size = UDim2.fromOffset(12, 13),
		Parent = lockButton,
	}, { Style.new("UICorner", { CornerRadius = UDim.new(0.5, 0) }) })
	local shackleStroke = Style.stroke(Style.DIM, 2.5, 0)
	shackleStroke.Parent = shackle
	local lockBody = Style.new("Frame", {
		Position = UDim2.fromOffset(10, 16),
		Size = UDim2.fromOffset(18, 14),
		BackgroundColor3 = Style.DIM,
		Parent = lockButton,
	}, { Style.corner(3) })
	lockButton.Activated:Connect(function()
		ctx.send({ t = "lock_shop", locked = not lockOn })
	end)
	lockButton.MouseEnter:Connect(function()
		ctx.tooltip:Show("lock", function(body: Frame)
			Style.Paragraph(
				if lockOn
					then "Shop locked: it stays the same next round."
					else "Lock the shop: keep these cards next round.",
				16,
				{ Parent = body }
			)
		end, Tooltip.Of(lockButton))
	end)
	lockButton.MouseLeave:Connect(function()
		ctx.tooltip:Hide("lock")
	end)
	local timerBox: TextButton = Style.new("TextButton", {
		Name = "Timer",
		AutoButtonColor = false,
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, -6, 0, -24),
		Size = UDim2.fromOffset(77, 70),
		BackgroundColor3 = Style.PANEL,
		FontFace = Style.DISPLAY_BOLD,
		TextSize = 34,
		TextColor3 = Style.TEXT,
		Text = "",
		Parent = frame,
	}, { Style.corner(6), Style.stroke(Style.LINE_HI, 2, 0) })
	local timerCaption = Style.Text("", 11, {
		FontFace = Style.BODY_HEAVY,
		TextColor3 = Style.DIM,
		TextXAlignment = Enum.TextXAlignment.Center,
		AnchorPoint = Vector2.new(0, 1),
		Position = UDim2.new(0, 0, 1, -3),
		Size = UDim2.new(1, 0, 0, 14),
		Parent = timerBox,
	})
	timerBox.Activated:Connect(function()
		ctx.send({ t = "ready" })
	end)
	timerBox.MouseEnter:Connect(function()
		ctx.tooltip:Show("ready", function(body: Frame)
			Style.Paragraph(
				"Seconds left in this phase. Click when your board is set to be ready early.",
				16,
				{ Parent = body }
			)
		end, Tooltip.Of(timerBox))
	end)
	timerBox.MouseLeave:Connect(function()
		ctx.tooltip:Hide("ready")
	end)

	-- ---- Buy XP and Refresh ----
	local function sideButton(
		name: string,
		label: string,
		y: number,
		h: number,
		action: string,
		icon: string,
		onClick: () -> ()
	)
		local b = Style.Button({
			Name = name,
			Position = UDim2.fromOffset(13, y),
			Size = UDim2.fromOffset(193, h),
			BackgroundColor3 = Style.RAISED,
			Text = "",
			Parent = frame,
		}, onClick)
		b.stroke.Color = Style.LINE
		b.stroke.Transparency = 0
		Style.Text(label, 19, {
			FontFace = Style.BODY_HEAVY,
			Position = UDim2.fromOffset(14, 10),
			Size = UDim2.fromOffset(110, 24),
			Parent = b.button,
		})
		local price = Atoms.Price(0, 20, Style.GOLD, {
			Name = "Price",
			Position = UDim2.fromOffset(14, h - 36),
			Parent = b.button,
		})
		local iconBox = Style.new("Frame", {
			AnchorPoint = Vector2.new(1, 0.5),
			Position = UDim2.new(1, -10, 0.5, 0),
			Size = UDim2.fromOffset(52, 52),
			BackgroundColor3 = Style.INK,
			BackgroundTransparency = 0.2,
			Parent = b.button,
		}, { Style.corner(6), Style.stroke(Style.LINE_HI, 1.5, 0) })
		if icon == "refresh" then
			-- a circular arrow from shapes: a ring with a gap and an arrowhead
			local ring = Style.new("Frame", {
				AnchorPoint = Vector2.new(0.5, 0.5),
				Position = UDim2.fromScale(0.5, 0.5),
				Size = UDim2.fromOffset(26, 26),
				BackgroundTransparency = 1,
				Parent = iconBox,
			}, { Style.round(), Style.stroke(Style.GOLD, 3.5, 0) })
			Style.new("Frame", {
				AnchorPoint = Vector2.new(0.5, 0.5),
				Position = UDim2.new(1, -3, 0, 4),
				Size = UDim2.fromOffset(12, 10),
				BackgroundColor3 = Style.INK,
				Parent = ring,
			})
			Style.new("Frame", {
				AnchorPoint = Vector2.new(0.5, 0.5),
				Position = UDim2.new(1, 1, 0, 9),
				Size = UDim2.fromOffset(9, 9),
				Rotation = 45,
				BackgroundColor3 = Style.GOLD,
				Parent = ring,
			})
		else
			-- a chevron (level up) from two bars
			for side = -1, 1, 2 do
				Style.new("Frame", {
					AnchorPoint = Vector2.new(0.5, 0.5),
					Position = UDim2.new(0.5, side * 6, 0.5, -1),
					Size = UDim2.fromOffset(18, 5),
					Rotation = side * 40,
					BackgroundColor3 = Style.GOLD,
					Parent = iconBox,
				}, { Style.round() })
			end
		end
		cap(action, b.button)
		return b, price
	end
	local buyXp, buyXpPrice = sideButton("BuyXp", "Buy XP", BODY_Y, 94, "BuyXp", "chevron", function()
		ctx.send({ t = "buy_xp" })
	end)
	local reroll, rerollPrice = sideButton("Refresh", "Refresh", BODY_Y + 102, 98, "Reroll", "refresh", function()
		ctx.send({ t = "reroll" })
	end)
	for _, b in { buyXp, reroll } do
		local action = if b == buyXp then "BuyXp" else "Reroll"
		local name = if b == buyXp then "Buy XP" else "Refresh"
		local text = if b == buyXp then "Buy 4 experience." else "Refresh the shop with a new set of champions."
		b.button.MouseEnter:Connect(function()
			ctx.tooltip:Show(`btn:{action}`, function(body: Frame)
				Style.Text(`{name} [{Hotkeys.KeyName(action)}]`, 18, { FontFace = Style.BODY_HEAVY, Parent = body })
				Style.Paragraph(text, 15, { TextColor3 = Style.DIM, Parent = body })
			end, Tooltip.Of(b.button))
		end)
		b.button.MouseLeave:Connect(function()
			ctx.tooltip:Hide(`btn:{action}`)
		end)
	end

	-- ---- Cards ----
	local cards: { Card } = {}
	for i = 1, 5 do
		local held = false
		local holdToken = 0
		local button: TextButton = Style.new("TextButton", {
			Name = `Shop{i}`,
			AutoButtonColor = false,
			Text = "",
			Position = UDim2.fromOffset(CARDS_X + (i - 1) * (CARD.X + CARD_GAP), BODY_Y),
			Size = UDim2.fromOffset(CARD.X, CARD.Y),
			BackgroundColor3 = Style.INK,
			Parent = frame,
		}, { Style.corner(4) })
		local scale = Style.new("UIScale", { Parent = button }) :: UIScale
		local stroke = Style.stroke(Style.LINE, 2, 0)
		stroke.Parent = button
		local art = Style.new("Frame", {
			Name = "Art",
			BackgroundTransparency = 1,
			Size = UDim2.new(1, 0, 1, -38),
			ClipsDescendants = true,
			Parent = button,
		})
		local strip = Style.new("Frame", {
			Name = "Strip",
			AnchorPoint = Vector2.new(0, 1),
			Position = UDim2.fromScale(0, 1),
			Size = UDim2.new(1, 0, 0, 38),
			BackgroundColor3 = Style.INK,
			ZIndex = 3,
			Parent = button,
		})
		local name = Style.Text("", 20, {
			Name = "ChampName",
			FontFace = Style.BODY_HEAVY,
			Position = UDim2.fromOffset(10, 0),
			Size = UDim2.new(1, -60, 1, 0),
			TextTruncate = Enum.TextTruncate.AtEnd,
			ZIndex = 4,
			Parent = strip,
		})
		local price = Atoms.Price(1, 20, Style.TEXT, {
			AnchorPoint = Vector2.new(1, 0.5),
			Position = UDim2.new(1, -8, 0.5, 0),
			ZIndex = 4,
			Parent = strip,
		})
		local traits = Style.new("Frame", {
			Name = "Traits",
			BackgroundTransparency = 1,
			AnchorPoint = Vector2.new(0, 1),
			Position = UDim2.new(0, 8, 1, -44),
			Size = UDim2.new(1, -16, 0, 60),
			ZIndex = 3,
			Parent = button,
		}, { Style.list(Enum.FillDirection.Vertical, 2, nil, Enum.VerticalAlignment.Bottom) })
		local stars = Style.Text("", 16, {
			Name = "Stars",
			Position = UDim2.fromOffset(8, 6),
			Size = UDim2.fromOffset(80, 20),
			ZIndex = 4,
			Parent = button,
		})
		Style.textStroke(0.2).Parent = stars
		local plan = Style.Text("PLAN", 12, {
			Name = "Plan",
			FontFace = Style.BODY_HEAVY,
			TextColor3 = Style.INK,
			TextXAlignment = Enum.TextXAlignment.Center,
			AnchorPoint = Vector2.new(1, 0),
			Position = UDim2.new(1, -6, 0, 6),
			Size = UDim2.fromOffset(42, 18),
			BackgroundColor3 = Style.XP,
			Visible = false,
			ZIndex = 4,
			Parent = button,
		}, { Style.corner(9) })
		local shade = Style.new("Frame", {
			Name = "Shade",
			Size = UDim2.fromScale(1, 1),
			BackgroundColor3 = Style.INK,
			BackgroundTransparency = 0.45,
			Visible = false,
			ZIndex = 6,
			Parent = button,
		}, { Style.corner(4) })
		-- An empty slot: a dark plate with a faint diamond emblem.
		local empty = Style.new("Frame", {
			Name = "Empty",
			Size = UDim2.fromScale(1, 1),
			BackgroundColor3 = Style.PANEL_HI,
			Visible = false,
			ZIndex = 5,
			Parent = button,
		}, { Style.corner(4) })
		local emblem = Style.Diamond(64, Style.RAISED, "")
		emblem.AnchorPoint = Vector2.new(0.5, 0.5)
		emblem.Position = UDim2.fromScale(0.5, 0.45)
		emblem.ZIndex = 6
		emblem.Parent = empty
		local card: Card = {
			button = button,
			scale = scale,
			stroke = stroke,
			art = art,
			traits = traits,
			name = name,
			price = price,
			shade = shade,
			stars = stars,
			plan = plan,
			empty = empty,
			champion = 0,
			pulse = nil,
		}
		cards[i] = card

		local function showTip(pin: boolean?)
			if card.champion ~= 0 then
				ctx.tooltip:Show(`shop{i}`, function(body: Frame)
					ctx.tips.unit(body, { champion = card.champion, star = 1, items = {}, shop = true })
				end, Tooltip.Of(button), pin)
			end
		end
		local hoverToken = 0
		button.MouseEnter:Connect(function()
			if UserInputService.PreferredInput == Enum.PreferredInput.Touch or card.champion == 0 then
				return
			end
			Style.tween(scale, 0.1, { Scale = 1.03 })
			hoverToken += 1
			local token = hoverToken
			task.delay(0.3, function()
				if token == hoverToken then
					showTip()
				end
			end)
		end)
		button.MouseLeave:Connect(function()
			hoverToken += 1
			Style.tween(scale, 0.1, { Scale = 1 })
			ctx.tooltip:Hide(`shop{i}`)
		end)
		button.MouseButton2Click:Connect(function()
			showTip(true)
		end)
		button.Activated:Connect(function()
			if held then
				held = false
				return
			end
			if card.champion ~= 0 then
				Style.tween(scale, 0.06, { Scale = 0.96 }).Completed:Connect(function()
					Style.tween(scale, 0.1, { Scale = 1 })
				end)
				ctx.send({ t = "buy", slot = i })
			end
		end)
		button.InputBegan:Connect(function(input: InputObject)
			if input.UserInputType ~= Enum.UserInputType.Touch then
				return
			end
			held = false
			holdToken += 1
			local token = holdToken
			task.delay(HOLD_SECONDS, function()
				if token == holdToken then
					held = true
					showTip(true)
				end
			end)
		end)
		button.InputEnded:Connect(function(input: InputObject)
			if input.UserInputType == Enum.UserInputType.Touch then
				holdToken += 1
			end
		end)
	end

	-- ---- Sell zone ----
	local sell = Style.new("Frame", {
		Name = "SellZone",
		Size = UDim2.fromScale(1, 1),
		BackgroundColor3 = Color3.fromRGB(40, 12, 18),
		BackgroundTransparency = 0.06,
		Visible = false,
		ZIndex = 20,
		Parent = frame,
	}, { Style.corner(6) })
	local sellStroke = Style.stroke(Style.BAD, 2, 0.5)
	sellStroke.Parent = sell
	local sellText = Style.Text("", 34, {
		FontFace = Style.DISPLAY_BOLD,
		TextXAlignment = Enum.TextXAlignment.Center,
		Size = UDim2.fromScale(1, 1),
		ZIndex = 21,
		Parent = sell,
	})

	local function paintCard(card: Card, champion: number, gold: number)
		local changed = card.champion ~= champion
		card.champion = champion
		local def = Data.champions[champion]
		card.empty.Visible = def == nil
		if def == nil then
			card.stroke.Color = Style.LINE
			card.stroke.Transparency = 0.4
			card.shade.Visible = false
			card.plan.Visible = false
			card.stars.Text = ""
			if card.pulse then
				card.pulse:Cancel()
				card.pulse = nil
			end
			return
		end
		local base = Style.Cost(def.cost)
		local light = Style.CostLight(def.cost)
		if changed then
			for _, c in card.art:GetChildren() do
				c:Destroy()
			end
			local portrait = Atoms.Portrait(champion, Vector2.new(CARD.X, CARD.Y - 38), {
				Parent = card.art,
				Size = UDim2.fromScale(1, 1),
			})
			local corner = portrait:FindFirstChildOfClass("UICorner")
			if corner then
				corner:Destroy()
			end
			local initials = portrait:FindFirstChild("Initials") :: TextLabel?
			if initials then
				initials.TextSize = 80
			end
			for _, c in card.traits:GetChildren() do
				if not c:IsA("UIListLayout") then
					c:Destroy()
				end
			end
			for t, trait in def.traits do
				local chip = Atoms.TraitChip(trait, 16, { LayoutOrder = t, Parent = card.traits })
				for _, d in chip:GetDescendants() do
					if d:IsA("GuiObject") then
						d.ZIndex = 4
					end
					if d:IsA("TextLabel") and d.Name ~= "Glyph" then
						d.TextColor3 = Style.TEXT
						Style.textStroke(0.1).Parent = d
					end
				end
			end
			card.name.Text = def.name
		end
		card.button.BackgroundColor3 = base
		local amount = card.price:FindFirstChild("Amount") :: TextLabel
		amount.Text = tostring(def.cost)
		local affordable = gold >= def.cost
		amount.TextColor3 = if affordable then Style.TEXT else Style.BAD
		card.shade.Visible = not affordable
		local starUp: number = ctx.starUp(champion)
		card.stars.Text = if starUp > 0 then Atoms.Stars(starUp) else ""
		card.plan.Visible = ctx.planned(champion)
		local lit = ctx.traitLit and table.find(def.traits, ctx.traitLit) ~= nil
		if starUp > 0 then
			card.stroke.Color = Style.GOLD
			card.stroke.Thickness = 3
			if card.pulse == nil then
				card.stroke.Transparency = 0
				card.pulse = Style.tween(
					card.stroke,
					TweenInfo.new(0.7, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut, -1, true),
					{ Transparency = 0.55 }
				)
			end
		else
			if card.pulse then
				card.pulse:Cancel()
				card.pulse = nil
			end
			card.stroke.Color = if lit then Style.TEXT else light
			card.stroke.Thickness = if lit then 3 else 2
			card.stroke.Transparency = 0
		end
	end

	local lastGold: number? = nil
	local function popGold(delta: number)
		local label = Style.Text((if delta > 0 then "+" else "") .. tostring(delta), 24, {
			FontFace = Style.DISPLAY_BOLD,
			TextColor3 = if delta > 0 then Style.GOLD else Style.BAD,
			TextXAlignment = Enum.TextXAlignment.Center,
			Size = UDim2.fromScale(1, 1),
			Parent = goldPopups,
		})
		Style.textStroke(0.2).Parent = label
		Style.tween(label, TweenInfo.new(1.1, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
			Position = UDim2.fromOffset(0, -34),
			TextTransparency = 1,
		})
		task.delay(1.2, function()
			label:Destroy()
		end)
	end

	local function render()
		local you = ctx.you()
		local rules = ctx.rules()
		if you == nil or rules == nil then
			frame.Visible = false
			return
		end
		frame.Visible = true
		local maxed = you.level >= (rules.maxLevel or 10)
		levelText.Text = `Lv. {you.level}`
		xpText.Text = if maxed then "MAX" else `{you.xp}/{you.xpToNext}`
		local row: { number } = if rules.shopOdds then rules.shopOdds[you.level] or {} else {}
		for cost, label in oddsLabels do
			local v = row[cost] or 0
			label.Text = `{v}%`
			label.TextColor3 = if v > 0 then Style.TEXT else Style.FAINT
		end
		local xpCost = buyXpPrice:FindFirstChild("Amount") :: TextLabel
		xpCost.Text = tostring(rules.buyXpCost)
		local rerollCost = rerollPrice:FindFirstChild("Amount") :: TextLabel
		rerollCost.Text = tostring(rules.rerollCost)
		buyXp.setEnabled(not maxed and you.gold >= rules.buyXpCost)
		reroll.setEnabled(you.gold >= rules.rerollCost)
		for i, card in cards do
			paintCard(card, you.shop[i] or 0, you.gold)
		end
		lockOn = you.shopLocked
		local lockColor = if lockOn then Style.GOLD else Style.DIM
		shackleStroke.Color = lockColor
		lockBody.BackgroundColor3 = lockColor
		shackle.Position = UDim2.fromOffset(13, if lockOn then 7 else 3)

		goldText.Text = tostring(you.gold)
		if lastGold ~= nil and you.gold ~= lastGold then
			popGold(you.gold - lastGold)
		end
		lastGold = you.gold
		local mine = ctx.me()
		local s = if mine then mine.streak else 0
		streakText.Text = tostring(math.abs(s))
		flame.BackgroundColor3 = if s < 0 then Color3.fromRGB(90, 160, 255) else Color3.fromRGB(240, 100, 50)
		local planning = ctx.phase() == "Planning"
		timerCaption.Text = if planning and mine and mine.alive then "READY" else ""
	end

	local function refreshCaps()
		for _, d in frame:GetDescendants() do
			local action = d:GetAttribute("Action")
			if d:IsA("TextLabel") and type(action) == "string" then
				d.Text = Hotkeys.KeyName(action)
				d.Visible = UserInputService.PreferredInput ~= Enum.PreferredInput.Touch
			end
		end
	end
	refreshCaps()
	UserInputService:GetPropertyChangedSignal("PreferredInput"):Connect(refreshCaps)
	ctx.onPrefs(refreshCaps)

	return {
		frame = frame,
		Render = render,
		SetSelling = function(dragging: boolean, over: boolean, value: number?)
			sell.Visible = dragging
			sellStroke.Transparency = if over then 0 else 0.6
			sellStroke.Thickness = if over then 3 else 2
			sell.BackgroundColor3 = if over then Color3.fromRGB(70, 18, 28) else Color3.fromRGB(34, 12, 18)
			sellText.Text = if value
				then `SELL  <font color="{Style.Hex(Style.GOLD)}">+{value}</font>`
				else "Can't be sold"
		end,
		Contains = function(point: Vector2): boolean
			local at, size = frame.AbsolutePosition, frame.AbsoluteSize
			return point.X >= at.X and point.X <= at.X + size.X and point.Y >= at.Y - 30 and point.Y <= at.Y + size.Y
		end,
		Tick = function(secondsLeft: number)
			timerBox.Text = tostring(math.max(0, math.ceil(secondsLeft)))
			timerBox.TextColor3 = if secondsLeft <= 5 then Style.BAD else Style.TEXT
		end,
	}
end

return ShopBar
