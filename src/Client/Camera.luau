--!strict
-- The fixed, angled board camera. It is not placed by hand: for the screen's shape it solves where to stand so that your
-- bench sits just above the shop bar, the enemy's back row just under the top HUD, and the bench never runs under the side
-- panels. So the board fills the screen on a wide monitor, a laptop or a phone alike, and the framing never drifts when
-- the HUD changes. Side A looks from the +z end, side B from the -z end (the arena turned 180 degrees), so every seat,
-- home or away, sees its own side at the bottom. It re-fits when the window changes size.
local Arena = require(script.Parent:WaitForChild("Board"):WaitForChild("Arena"))

local Camera = {}

local PITCH = math.rad(54) -- looking down from the horizon
local FOV = 30 -- vertical, degrees: low for little distortion, like a strategy camera
-- Screen space the board may use (fractions of the viewport): the HUD owns the rest (Hud sets it from its real layout).
Camera.SAFE = { top = 0.085, bottom = 0.19, side = 0.15 }
local close = false -- the "closer camera" setting: the enemy's back rows may slide under the top HUD

local side = "A"
local watching: RBXScriptConnection? = nil

type Frame = { cf: CFrame, aspect: number }

local function frameFor(sign: number, aimZ: number, distance: number, aspect: number): Frame
	local aim = Vector3.new(0, 0, aimZ * sign)
	local back = Vector3.new(0, math.sin(PITCH), math.cos(PITCH) * sign)
	return { cf = CFrame.lookAt(aim + back * distance, aim), aspect = aspect }
end

-- Screen position (0..1 from the top-left) of a world point.
local function project(f: Frame, p: Vector3): Vector2
	local c = f.cf:PointToObjectSpace(p)
	local t = math.tan(math.rad(FOV) / 2)
	local depth = -c.Z
	return Vector2.new(0.5 + c.X / (depth * t * f.aspect) / 2, 0.5 - c.Y / (depth * t) / 2)
end

-- Aim z that puts the near edge (bench) at `y` for this distance (bisection: aiming nearer the viewer moves the edge up).
local function aimFor(sign: number, distance: number, aspect: number, nearZ: number, y: number): number
	local lo, hi = -80, 80
	for _ = 1, 40 do
		local mid = (lo + hi) / 2
		local f = frameFor(sign, mid, distance, aspect)
		if project(f, Vector3.new(0, 0, nearZ * sign)).Y > y then
			lo = mid -- the edge is too low on screen: aim nearer the viewer (the aim is the screen centre)
		else
			hi = mid
		end
	end
	return (lo + hi) / 2
end

-- The camera frame for `viewer`'s side on a viewport of `size` pixels.
function Camera.Solve(viewer: string, size: Vector2): CFrame
	local sign = if viewer == "B" then -1 else 1
	local aspect = math.max(0.5, size.X / math.max(1, size.Y))
	local e = Arena.Extents()
	local safe = Camera.SAFE
	local nearY, farY = 1 - safe.bottom, if close then safe.top - 0.1 else safe.top
	local function fits(distance: number): (boolean, number)
		local aim = aimFor(sign, distance, aspect, e.benchEdge, nearY)
		local f = frameFor(sign, aim, distance, aspect)
		local far = project(f, Vector3.new(0, 0, e.farEdge * sign))
		local corner = project(f, Vector3.new(e.halfWidth + 3, 0, e.benchEdge * sign))
		local wide = math.abs(corner.X - 0.5) <= 0.5 - safe.side
		return far.Y >= farY and wide, aim
	end
	local lo, hi = 20, 600
	for _ = 1, 40 do
		local mid = (lo + hi) / 2
		if fits(mid) then
			hi = mid
		else
			lo = mid
		end
	end
	local _, aim = fits(hi)
	return frameFor(sign, aim, hi, aspect).cf
end

local function apply()
	local cam = workspace.CurrentCamera
	cam.CameraType = Enum.CameraType.Scriptable
	cam.FieldOfView = FOV
	cam.CFrame = Camera.Solve(side, cam.ViewportSize)
end

-- The HUD's footprint (fractions of the viewport) and the closer-camera setting; re-fits at once.
function Camera.SetSafe(top: number, bottom: number, sideFraction: number, closer: boolean)
	Camera.SAFE = { top = top, bottom = bottom, side = sideFraction }
	close = closer
	if watching then
		apply()
	end
end

function Camera.Point(viewer: string)
	side = viewer
	apply()
	if watching == nil then
		watching = workspace.CurrentCamera:GetPropertyChangedSignal("ViewportSize"):Connect(apply)
	end
end

return Camera
