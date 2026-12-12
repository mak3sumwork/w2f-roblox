--!strict
-- The two remotes from the client's side. `Send` is the only way the client asks for anything; `OnMessage` hands every
-- server message to the store. The client never decides an outcome: it waits for the server's next `state`.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local remotes = ReplicatedStorage:WaitForChild("Remotes")
local command = remotes:WaitForChild("Command") :: RemoteEvent
local message = remotes:WaitForChild("Message") :: RemoteEvent

local Net = {}

function Net.Send(c: { [string]: any })
	command:FireServer(c)
end

function Net.OnMessage(handler: (msg: any) -> ())
	message.OnClientEvent:Connect(handler)
end

return Net
