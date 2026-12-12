--!strict
-- Client boot: a full-screen ScreenGui with the debug client (App). The core player list and chat are hidden (R3: they cover the debug panels).
local Players = game:GetService("Players")
local StarterGui = game:GetService("StarterGui")

local App = require(script.Parent:WaitForChild("App"))

pcall(function()
	StarterGui:SetCoreGuiEnabled(Enum.CoreGuiType.PlayerList, false)
	StarterGui:SetCoreGuiEnabled(Enum.CoreGuiType.Chat, false)
end)

local gui = Instance.new("ScreenGui")
gui.Name = "W2F"
gui.IgnoreGuiInset = true
gui.ResetOnSpawn = false
gui.ScreenInsets = Enum.ScreenInsets.DeviceSafeInsets
gui.Parent = Players.LocalPlayer:WaitForChild("PlayerGui")

App.Start(gui)
print("[W2F client] ready")
