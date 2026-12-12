--!strict
-- Server boot: no avatars (the game is all UI for now), the two remotes in ReplicatedStorage.Remotes, then the lobby.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Lobby = require(script.Parent:WaitForChild("Lobby"))

Players.CharacterAutoLoads = false

local remotes = Instance.new("Folder")
remotes.Name = "Remotes"
local command = Instance.new("RemoteEvent")
command.Name = "Command"
command.Parent = remotes
local message = Instance.new("RemoteEvent")
message.Name = "Message"
message.Parent = remotes
remotes.Parent = ReplicatedStorage

Lobby.Start(command, message)
print("[W2F server] ready")
