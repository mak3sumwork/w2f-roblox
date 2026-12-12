--!strict
-- The debug client: one screen with the HUD, players, traits, arena + bench, bag, shop and a selection panel.
-- Everything shown comes from the server's last `state`; a click only sends a command (docs/PROTOCOL.md) and the screen
-- changes when the next `state` arrives. Tap a unit to select it, then tap a hex / bench slot to move it (swaps), or tap
-- a bag item and then a unit to equip it (another bag item = combine).
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")

local Arena = require(script.Parent:WaitForChild("Arena"))
local Data = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Data"))
local Net = require(script.Parent:WaitForChild("Net"))
local Ui = require(script.Parent:WaitForChild("Ui"))

local App = {}

type Selection = { kind: "none" } | { kind: "unit", id: number } | { kind: "item", index: number, id: number }

function App.Start(gui: ScreenGui)
	local seat = 0
	local rules: any = nil
	local match: any = nil
	local you: any = nil
	local stateAt = os.clock()
	local selection: Selection = { kind = "none" }

	-- ---- Layout ----
	Ui.Frame(gui, { Name = "Background", Size = UDim2.fromScale(1, 1), BackgroundColor3 = Ui.BACKGROUND })
	local root = Ui.Frame(gui, {
		Name = "Root",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
	})
	local aspect = Instance.new("UIAspectRatioConstraint")
	aspect.AspectRatio = 16 / 9
	aspect.Parent = root

	local function region(name: string, x: number, y: number, w: number, h: number, transparent: boolean?): Frame
		return Ui.Frame(root, {
			Name = name,
			Position = UDim2.fromScale(x, y),
			Size = UDim2.fromScale(w, h),
			BackgroundTransparency = if transparent then 1 else 0,
		})
	end

	local top = region("Top", 0, 0, 1, 0.06)
	local roundLabel = Ui.Label(top, "Waiting for the server...", {
		Size = UDim2.fromScale(0.4, 1),
		TextXAlignment = Enum.TextXAlignment.Left,
		Position = UDim2.fromScale(0.01, 0),
	})
	local statsLabel = Ui.Label(top, "", {
		Size = UDim2.fromScale(0.55, 1),
		Position = UDim2.fromScale(0.44, 0),
		TextXAlignment = Enum.TextXAlignment.Right,
	})

	local playersPanel = region("PlayersPanel", 0.005, 0.07, 0.18, 0.55)
	Ui.List(playersPanel, 0.01)
	local traitsPanel = region("TraitsPanel", 0.815, 0.07, 0.18, 0.33)
	Ui.List(traitsPanel, 0.01)
	local selectPanel = region("SelectPanel", 0.815, 0.41, 0.18, 0.3)
	local boardFrame = region("BoardFrame", 0.29, 0.07, 0.42, 0.56, true)
	local benchFrame = region("BenchFrame", 0.2, 0.64, 0.6, 0.08, true)
	local bagFrame = region("BagFrame", 0.2, 0.73, 0.6, 0.05, true)
	Ui.List(bagFrame, 0.005, true)
	local shopBar = region("ShopBar", 0.005, 0.8, 0.99, 0.19)
	local toast = Ui.Label(root, "", {
		Position = UDim2.fromScale(0.25, 0.075),
		Size = UDim2.fromScale(0.5, 0.05),
		ZIndex = 20,
		TextStrokeTransparency = 0,
		TextTransparency = 1,
		TextStrokeColor3 = Color3.new(0, 0, 0),
	})
	local overlay = Ui.Label(root, "", {
		Position = UDim2.fromScale(0.2, 0.35),
		Size = UDim2.fromScale(0.6, 0.15),
		ZIndex = 30,
		BackgroundTransparency = 0.2,
		BackgroundColor3 = Ui.PANEL,
		Visible = false,
	})

	local function say(text: string, color: Color3?)
		toast.Text = text
		toast.TextColor3 = color or Ui.TEXT
		toast.TextTransparency = 0
		toast.TextStrokeTransparency = 0
		TweenService:Create(
			toast,
			TweenInfo.new(2.5, Enum.EasingStyle.Quad, Enum.EasingDirection.In),
			{ TextTransparency = 1, TextStrokeTransparency = 1 }
		):Play()
	end

	-- ---- Lookups into the last state ----
	local function me(): any
		if match == nil then
			return nil
		end
		for _, p in match.players do
			if p.seat == seat then
				return p
			end
		end
		return nil
	end

	local function findUnit(id: number): any
		local p = me()
		if p then
			for _, u in p.board do
				if u.id == id then
					return u
				end
			end
		end
		if you then
			for _, u in you.bench do
				if u.id == id then
					return u
				end
			end
		end
		return nil
	end

	local function boardUnitAt(x: number, y: number): any
		local p = me()
		if p then
			for _, u in p.board do
				if u.x == x and u.y == y then
					return u
				end
			end
		end
		return nil
	end

	local function benchUnitAt(slot: number): any
		if you then
			for _, u in you.bench do
				if u.x == slot then
					return u
				end
			end
		end
		return nil
	end

	local render: () -> ()

	local function choose(s: Selection)
		selection = s
		render()
	end

	-- A unit (or empty spot) was tapped at `location` (x, y).
	local function tapSpot(unit: any, location: string, x: number, y: number)
		local s = selection
		if s.kind == "item" then
			if unit then
				Net.Send({ t = "equip", unit = unit.id, item = s.id })
			end
			choose({ kind = "none" })
		elseif s.kind == "unit" then
			if unit and unit.id == s.id then
				choose({ kind = "none" })
			else
				Net.Send({ t = "move", unit = s.id, location = location, x = x, y = y })
				choose({ kind = "none" })
			end
		elseif unit then
			choose({ kind = "unit", id = unit.id })
		end
	end

	local arena: Arena.Arena
	arena = Arena.new(boardFrame, benchFrame, function(x, y)
		if you == nil or arena:InReplay() or y > 3 then
			return
		end
		tapSpot(boardUnitAt(x, y), "Board", x, y)
	end, function(slot)
		if you == nil then
			return
		end
		tapSpot(benchUnitAt(slot), "Bench", slot, 0)
	end)

	-- ---- Shop bar ----
	local rerollButton = Ui.Button(shopBar, "Reroll", function()
		Net.Send({ t = "reroll" })
	end, { Name = "Reroll", Position = UDim2.fromScale(0.005, 0.05), Size = UDim2.fromScale(0.1, 0.27) })
	local xpButton = Ui.Button(shopBar, "Buy XP", function()
		Net.Send({ t = "buy_xp" })
	end, { Name = "BuyXp", Position = UDim2.fromScale(0.005, 0.36), Size = UDim2.fromScale(0.1, 0.27) })
	local lockButton = Ui.Button(shopBar, "Lock", function()
		if you then
			Net.Send({ t = "lock_shop", locked = not you.shopLocked })
		end
	end, { Name = "Lock", Position = UDim2.fromScale(0.005, 0.67), Size = UDim2.fromScale(0.1, 0.27) })
	local readyButton = Ui.Button(shopBar, "Ready", function()
		Net.Send({ t = "ready" })
	end, {
		Name = "Ready",
		Position = UDim2.fromScale(0.885, 0.1),
		Size = UDim2.fromScale(0.11, 0.8),
		BackgroundColor3 = Ui.GOOD,
	})
	local shopCards: { TextButton } = {}
	for i = 1, 5 do
		shopCards[i] = Ui.Button(shopBar, "", function()
			Net.Send({ t = "buy", slot = i })
		end, {
			Name = `Shop{i}`,
			Position = UDim2.fromScale(0.115 + (i - 1) * 0.154, 0.06),
			Size = UDim2.fromScale(0.148, 0.88),
		})
	end

	-- ---- Selection panel ----
	local function renderSelection()
		Ui.Clear(selectPanel)
		local s = selection
		if s.kind == "unit" then
			local u = findUnit(s.id)
			if u == nil then
				selection = { kind = "none" }
				return renderSelection()
			end
			local def = Data.champions[u.champion]
			Ui.Label(selectPanel, `{def.name} {Ui.Stars(u.star)}\n{table.concat(def.traits, ", ")}`, {
				Size = UDim2.fromScale(0.96, 0.25),
				Position = UDim2.fromScale(0.02, 0.02),
			})
			for i, item in u.items do
				Ui.Button(selectPanel, `x {Data.items[item].name}`, function()
					Net.Send({ t = "unequip", unit = u.id, slot = i })
				end, {
					Size = UDim2.fromScale(0.96, 0.14),
					Position = UDim2.fromScale(0.02, 0.28 + (i - 1) * 0.15),
					BackgroundColor3 = Ui.ITEM,
				})
			end
			Ui.Button(selectPanel, "Sell", function()
				Net.Send({ t = "sell", unit = u.id })
				choose({ kind = "none" })
			end, {
				Name = "Sell",
				Size = UDim2.fromScale(0.96, 0.15),
				Position = UDim2.fromScale(0.02, 0.83),
				BackgroundColor3 = Ui.BAD,
			})
		elseif s.kind == "item" then
			local def = Data.items[s.id]
			Ui.Label(selectPanel, `{def.name}\n\nTap a unit to equip,\nanother item to combine.`, {
				Size = UDim2.fromScale(0.96, 0.6),
				Position = UDim2.fromScale(0.02, 0.02),
				TextColor3 = Ui.ITEM,
			})
		else
			Ui.Label(selectPanel, "Tap a unit or an item.", { TextColor3 = Ui.DIM, Size = UDim2.fromScale(1, 0.2) })
		end
	end

	-- ---- Render the whole screen from the last state ----
	render = function()
		if match == nil then
			return
		end
		local mine = me()
		local opponent = 0
		for _, f in match.fights do
			if f.home == seat then
				opponent = if f.pve then -1 else f.away
			elseif f.away == seat then
				opponent = f.home
			end
		end

		Ui.Clear(playersPanel)
		for _, p in match.players do
			local tag = if p.seat == seat then "> " elseif p.seat == opponent then "vs " else ""
			local text = `{tag}{p.name}  {p.health} HP  Lv{p.level}`
			if not p.alive then
				text = `{p.name}  #{p.placement}`
			end
			Ui.Label(playersPanel, text, {
				Size = UDim2.fromScale(1, 0.1),
				LayoutOrder = p.seat,
				TextXAlignment = Enum.TextXAlignment.Left,
				TextColor3 = if not p.alive then Ui.DIM elseif p.seat == seat then Ui.SELECT else Ui.TEXT,
			})
		end

		Ui.Clear(traitsPanel)
		if mine then
			for i, tr in mine.traits do
				local def = Data.traits[tr.name]
				local steps = if def then table.concat(def.breakpoints, "/") else ""
				Ui.Label(traitsPanel, `{tr.name} {tr.count}  ({steps})`, {
					Size = UDim2.fromScale(1, 0.11),
					LayoutOrder = i,
					TextXAlignment = Enum.TextXAlignment.Left,
					TextColor3 = if tr.tier > 0 then Ui.GOOD else Ui.DIM,
				})
			end
		end

		local s = selection
		Ui.Clear(bagFrame)
		if you then
			for i, item in you.bag do
				local b = Ui.Button(bagFrame, Data.items[item].name, function()
					local cur = selection
					if cur.kind == "item" and cur.index ~= i then
						Net.Send({ t = "combine", a = cur.id, b = item })
						choose({ kind = "none" })
					elseif cur.kind == "item" then
						choose({ kind = "none" })
					else
						choose({ kind = "item", index = i, id = item })
					end
				end, {
					Name = `Bag{i}`,
					Size = UDim2.fromScale(0.11, 1),
					LayoutOrder = i,
					BackgroundColor3 = Ui.ITEM,
				})
				Ui.Stroke(b, Ui.SELECT, 3).Enabled = s.kind == "item" and s.index == i
			end
			for i, champion in you.shop do
				local card = shopCards[i]
				if card then
					local def = Data.champions[champion]
					if def then
						card.Text = `{def.name}  ({def.cost}g)\n{table.concat(def.traits, ", ")}`
						card.BackgroundColor3 = Ui.COST[def.cost]
					else
						card.Text = ""
						card.BackgroundColor3 = Ui.CELL
					end
				end
			end
			rerollButton.Text = `Reroll ({rules and rules.rerollCost or 2}g)`
			xpButton.Text = `Buy XP ({rules and rules.buyXpCost or 4}g)`
			lockButton.Text = if you.shopLocked then "Unlock" else "Lock"
		end
		readyButton.Visible = match.phase == "Planning" and you ~= nil and mine ~= nil and mine.alive

		local selected = if s.kind == "unit" then s.id else 0
		arena:ShowRoster(if mine then mine.board else {}, if you then you.bench else {}, selected)
		renderSelection()
	end

	-- The countdown and HUD numbers tick locally between states.
	local function renderHud()
		if match == nil then
			return
		end
		local left = math.max(0, match.ticksLeft - (os.clock() - stateAt) * (rules and rules.ticksPerSecond or 30))
		local secs = math.ceil(left / (rules and rules.ticksPerSecond or 30))
		roundLabel.Text = `Round {match.stage}-{match.inStage}   {match.phase}   {secs}s`
		local mine = me()
		if you and mine then
			statsLabel.Text =
				`HP {mine.health}    Gold {you.gold}    Level {you.level}  (XP {you.xp}/{you.xpToNext})    Board {#mine.board}/{you.level}`
		elseif seat == 0 then
			statsLabel.Text = "Watching"
		end
	end

	-- ---- Messages ----
	Net.OnMessage(function(msg: any)
		if type(msg) ~= "table" then
			return
		end
		if msg.t == "welcome" then
			seat = msg.seat
			rules = msg.rules
			overlay.Visible = false
			arena:Stop()
		elseif msg.t == "state" then
			match = msg.match
			you = msg.you
			stateAt = os.clock()
			if match.phase == "Planning" and arena:InReplay() then
				arena:Stop()
			end
			render()
		elseif msg.t == "combat" then
			arena:Play(msg.log, if msg.fight.home == seat then "A" else "B")
			render()
		elseif msg.t == "refused" then
			say(`Refused: {msg.command} ({msg.code})`, Ui.BAD)
		elseif msg.t == "notice" then
			local n = msg.notice
			if n.kind == "Damaged" then
				say(`You lost {n.amount} HP ({n.health} left)`, Ui.BAD)
			elseif n.kind == "Eliminated" then
				local who = if n.seat == seat then "You are" else `Seat {n.seat} is`
				say(`{who} out (#{n.placement})`, Ui.DIM)
			elseif n.kind == "Drop" then
				local parts: { string } = {}
				if n.gold > 0 then
					table.insert(parts, `{n.gold} gold`)
				end
				if n.champion > 0 then
					table.insert(parts, Data.champions[n.champion].name)
				end
				if n.item > 0 then
					table.insert(parts, Data.items[n.item].name)
				end
				say(`Loot: {table.concat(parts, ", ")}`, Ui.SELECT)
			elseif n.kind == "LevelUp" then
				say(`Level {n.level}!`, Ui.GOOD)
			elseif n.kind == "StarUp" then
				say(`{Data.champions[n.champion].name} is now {Ui.Stars(n.star)}`, Ui.SELECT)
			end
		elseif msg.t == "match_over" then
			overlay.Visible = true
			if msg.placement == 1 then
				overlay.Text = "YOU WIN!\nA new match starts in 15 s"
				overlay.TextColor3 = Ui.GOOD
			elseif msg.placement > 0 then
				overlay.Text = `You placed #{msg.placement}\nA new match starts in 15 s`
				overlay.TextColor3 = Ui.TEXT
			else
				overlay.Text = `Seat {msg.winner} won`
			end
		end
	end)

	RunService.RenderStepped:Connect(function()
		arena:Step()
		renderHud()
	end)

	Net.Send({ t = "sync" })
end

return App
