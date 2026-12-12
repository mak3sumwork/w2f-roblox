--!strict
-- Fixed angled camera over one side of the arena. Side A looks from the +z end, side B from the -z end (the arena turned
-- 180 degrees), so every seat, home or away, and a spectator see their own side at the bottom of the screen.
local Camera = {}

local HEIGHT = 96
local BACK = 78 -- from the arena centre toward the viewer's end
local AIM = 13 -- look at this point on the viewer's half, so the bench clears the shop bar
local FOV = 40

function Camera.Point(side: string)
	local cam = workspace.CurrentCamera
	local sign = if side == "B" then -1 else 1
	cam.CameraType = Enum.CameraType.Scriptable
	cam.FieldOfView = FOV
	cam.CFrame = CFrame.lookAt(Vector3.new(0, HEIGHT, BACK * sign), Vector3.new(0, 0, AIM * sign))
end

return Camera
