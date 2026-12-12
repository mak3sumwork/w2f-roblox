--!strict
-- Integer helpers for the rules. Every value that matters is an integer; never round with `/`.

local TICKS_PER_SECOND = 30

local Fixed = {}

Fixed.TICKS_PER_SECOND = TICKS_PER_SECOND

function Fixed.Clamp(x: number, lo: number, hi: number): number
	if x < lo then
		return lo
	elseif x > hi then
		return hi
	end
	return x
end

-- x * p / 100, rounded toward negative infinity.
function Fixed.PercentOf(x: number, p: number): number
	return (x * p) // 100
end

-- a * b / c, rounded toward negative infinity.
function Fixed.MulDiv(a: number, b: number, c: number): number
	return (a * b) // c
end

-- Integer division that truncates toward zero (what C++ `/` does on ints).
function Fixed.TruncDiv(a: number, b: number): number
	local q = a // b
	if q < 0 and q * b ~= a then
		q += 1
	end
	return q
end

-- Seconds to ticks, halves round up (same as the C++ data loader). Data conversion only.
function Fixed.SecondsToTicks(seconds: number): number
	return math.floor(seconds * TICKS_PER_SECOND + 0.5)
end

return Fixed
