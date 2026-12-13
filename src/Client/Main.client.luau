--!strict
-- Client boot: a full-screen ScreenGui with the game client (App). Roblox's player list and chat are hidden (they cover the HUD).
local Players = game:GetService("Players")
local StarterGui = game:GetService("StarterGui")
local TextChatService = game:GetService("TextChatService")

local App = require(script.Parent:WaitForChild("App"))

-- Roblox's chat and player list sit over the HUD (the place runs the legacy chat, which only SetCoreGuiEnabled hides,
-- and that call fails until the core scripts are up): retry until it sticks. The new chat is switched off too.
task.spawn(function()
	for _ = 1, 50 do
		local ok = pcall(function()
			StarterGui:SetCoreGuiEnabled(Enum.CoreGuiType.PlayerList, false)
			StarterGui:SetCoreGuiEnabled(Enum.CoreGuiType.Chat, false)
		end)
		if ok and not StarterGui:GetCoreGuiEnabled(Enum.CoreGuiType.Chat) then
			return
		end
		task.wait(0.2)
	end
end)
local chatWindow = TextChatService:FindFirstChildOfClass("ChatWindowConfiguration")
if chatWindow then
	chatWindow.Enabled = false
end
local chatInput = TextChatService:FindFirstChildOfClass("ChatInputBarConfiguration")
if chatInput then
	chatInput.Enabled = false
end

local gui = Instance.new("ScreenGui")
gui.Name = "W2F"
gui.IgnoreGuiInset = true
gui.ResetOnSpawn = false
gui.ScreenInsets = Enum.ScreenInsets.DeviceSafeInsets
gui.Parent = Players.LocalPlayer:WaitForChild("PlayerGui")

App.Start(gui)
print("[W2F client] ready")
